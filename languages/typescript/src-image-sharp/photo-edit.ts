// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a
// window; one pixel read back from the displayed image object; the result saved as PPM.
// Third-party variant: sharp 0.35.6 (npm, Apache-2.0; its prebuilt libvips 8.18.8 is LGPL-3.0,
// loaded as a Node-API addon).
//
// sharp's libvips is built without the PPM loader and saver, so the PPM is parsed and written by
// hand, and sharp works on raw RGB buffers ({ raw: { width, height, channels: 3 } }). It does two
// steps with exact bytes: brightness +20 with linear(1, 20) (libvips clips the result to 0..255,
// and with a = 1 and an integer b there is nothing to round), and the crop with extract(). The
// contrast step is a 256-entry table in JavaScript (sharp's linear() rounds, the contrast floors);
// the blur stays the standard-library source's separable integer pass, because sharp's
// convolve() works in floating point. Every step runs on the whole image, then the crop is cut
// out of the blurred image.
//
// GUI (tier 3, the OS windowing API through the runtime's built-in FFI, as in ui-window:
// node:ffi with --experimental-ffi, Deno.dlopen with --allow-ffi, bun:ffi):
//   - Windows, Win32: the cropped image goes into a 24-bit DIB section (gdi32 CreateDIBSection +
//     SetDIBits, BGR rows), shown by a system STATIC control with SS_BITMAP (STM_SETIMAGE), so
//     the control paints the bitmap itself and no window procedure in TypeScript is needed.
//     UpdateWindow returns after WM_PAINT. The centre pixel is read with GetPixel from the bitmap
//     the control reports (STM_GETIMAGE), selected into a memory DC.
//   - Linux, Xlib: an XImage (XCreateImage, ZPixmap, 32 bits per pixel, data in malloc'ed memory)
//     is drawn with XPutImage on the window's first Expose; the centre pixel is read back with
//     XGetPixel from that XImage. Pixels are composed with the default visual's channel masks.
//   - macOS, AppKit: an NSBitmapImageRep (24-bit RGB) in an NSImage, shown by an NSImageView at
//     1:1; display + displayIfNeeded paint it; the centre pixel is read back with
//     getPixel:atX:y: from the rep.
//
// TypeScript notes: pointers are bigint (Node), opaque objects (Deno) or numbers (Bun); the
// FFI layer (as in ui-window) types each bound function from its C signature. Native memory is
// filled with exportArrayBufferView (Node) or through an ArrayBuffer view of the native memory
// (Deno, Bun). Each backend returns the same small interface. BENCH_HOLD_MS keeps the window up
// for screenshots (see the end).

import { readFileSync, writeFileSync, writeSync } from "node:fs";
import process from "node:process";
import sharp from "sharp";

// ---- image maths --------------------------------------------------------------------------------
interface Image {
  w: number;
  h: number;
  px: Uint8Array;
}

function readPpm(path: string): Image {
  const data = readFileSync(path);
  const fields: string[] = [];
  let pos = 0;
  const isSpace = (b: number | undefined): boolean => b === 0x20 || b === 0x09 || b === 0x0a || b === 0x0d;
  while (fields.length < 4) { // magic, width, height, maxval
    while (isSpace(data[pos])) pos++;
    const start = pos;
    while (!isSpace(data[pos])) pos++;
    fields.push(data.toString("latin1", start, pos));
  }
  if (fields[0] !== "P6" || fields[3] !== "255") throw new Error("not a P6 PPM with maxval 255");
  const w = Number(fields[1]), h = Number(fields[2]);
  pos++; // exactly one whitespace byte
  return { w, h, px: new Uint8Array(data.buffer, data.byteOffset + pos, w * h * 3) };
}

/** Contrast x1.2 around 128 (floor), as a table; brightness is sharp's linear(1, 20). */
function contrastCurve(): Uint8Array {
  const lut = new Uint8Array(256);
  for (let v = 0; v < 256; v++) {
    const t = 6 * v - 128;
    lut[v] = t <= 0 ? 0 : Math.min(255, Math.floor(t / 5));
  }
  return lut;
}

/** 5x5 Gaussian ([1 4 6 4 1] x [1 4 6 4 1], sum 256) with edge clamping, on interleaved RGB. */
function blur(w: number, h: number, src: Uint8Array): Uint8Array {
  const stride = w * 3;
  const hsum = new Uint16Array(w * h * 3);
  for (let y = 0; y < h; y++) {
    const row = y * stride;
    for (let x = 0; x < w; x++) {
      const x0 = row + Math.max(x - 2, 0) * 3, x1 = row + Math.max(x - 1, 0) * 3, x2 = row + x * 3;
      const x3 = row + Math.min(x + 1, w - 1) * 3, x4 = row + Math.min(x + 2, w - 1) * 3;
      for (let c = 0; c < 3; c++) {
        hsum[x2 + c] = src[x0 + c] + 4 * (src[x1 + c] + src[x3 + c]) + 6 * src[x2 + c] + src[x4 + c];
      }
    }
  }
  const out = new Uint8Array(w * h * 3);
  for (let y = 0; y < h; y++) {
    const r0 = Math.max(y - 2, 0) * stride, r1 = Math.max(y - 1, 0) * stride, r2 = y * stride;
    const r3 = Math.min(y + 1, h - 1) * stride, r4 = Math.min(y + 2, h - 1) * stride;
    for (let i = 0; i < stride; i++) {
      out[r2 + i] = (hsum[r0 + i] + 4 * (hsum[r1 + i] + hsum[r3 + i]) + 6 * hsum[r2 + i] + hsum[r4 + i] + 128) >> 8;
    }
  }
  return out;
}

// ---- a minimal portable FFI layer (as in ui-window) -------------------------------------------
type CType = "i32" | "u32" | "u16" | "i64" | "u64" | "f64" | "ptr" | "buf" | "void";
type Signature = readonly [args: readonly CType[], result: CType];
/** A C pointer as the runtime represents it: bigint (Node), object or null (Deno), number or null (Bun). */
type Ptr = bigint | number | object | null;
type ArgOf<T> = T extends "ptr" ? Ptr : T extends "buf" ? ArrayBufferView : T extends "i64" | "u64" ? bigint : number;
type ResultOf<T> = T extends "ptr" ? Ptr : T extends "i64" | "u64" ? bigint | number : T extends "void" ? void : number;
type ArgsOf<A extends readonly CType[]> = { -readonly [K in keyof A]: ArgOf<A[K]> };
type Bound<S extends Signature> = (...args: ArgsOf<S[0]>) => ResultOf<S[1]>;
type Library<T extends Record<string, Signature>> = { [K in keyof T]: Bound<T[K]> };
type NativeFn = (...args: unknown[]) => unknown;

interface NodeFfi {
  dlopen(path: string, defs: object): { functions: Record<string, NativeFn> };
  getRawPointer(buffer: ArrayBufferView): bigint;
  toString(pointer: Ptr): string;
  exportArrayBufferView(source: ArrayBufferView, pointer: Ptr, length: number): void;
  getUint64(pointer: Ptr, offset: number): bigint;
}
interface BunFfi {
  dlopen(path: string, defs: object): { symbols: Record<string, NativeFn> };
  ptr(buffer: ArrayBufferView): number;
  CString: new (pointer: Ptr) => string;
  toArrayBuffer(pointer: Ptr, byteOffset: number, byteLength: number): ArrayBuffer;
  read: { u64(pointer: Ptr, offset: number): bigint };
}

const rt: "node" | "deno" | "bun" = "Deno" in globalThis ? "deno" : "Bun" in globalThis ? "bun" : "node";
const nodeFfiModule = "node:ffi", bunFfiModule = "bun:ffi";
const nodeFfi: NodeFfi | null = rt === "node" ? await import(nodeFfiModule) : null;
const bunFfi: BunFfi | null = rt === "bun" ? await import(bunFfiModule) : null;
const TYPES: Record<CType, string> = {
  node: { i32: "int32", u32: "uint32", u16: "uint16", i64: "int64", u64: "uint64", f64: "double", ptr: "pointer", buf: "buffer", void: "void" },
  deno: { i32: "i32", u32: "u32", u16: "u16", i64: "i64", u64: "u64", f64: "f64", ptr: "pointer", buf: "buffer", void: "void" },
  bun: { i32: "i32", u32: "u32", u16: "u16", i64: "i64", u64: "u64", f64: "f64", ptr: "ptr", buf: "ptr", void: "void" },
}[rt];

/** Binds the C functions `sigs` = { name: [[argTypes], resultType] } exported by `lib`. */
function bind<T extends Record<string, Signature>>(lib: string, sigs: T): Library<T> {
  const defs: Record<string, object> = {};
  for (const [name, [args, ret]] of Object.entries(sigs)) {
    const a = args.map((t) => TYPES[t]), r = TYPES[ret];
    defs[name] = rt === "node" ? { arguments: a, return: r } : rt === "deno" ? { parameters: a, result: r } : { args: a, returns: r };
  }
  let fns: Record<string, NativeFn>;
  if (nodeFfi) fns = nodeFfi.dlopen(lib, defs).functions;
  else if (bunFfi) fns = bunFfi.dlopen(lib, defs).symbols;
  else fns = Deno.dlopen(lib, defs as Deno.ForeignLibraryInterface).symbols as Record<string, NativeFn>;
  return fns as Library<T>;
}

const NULL: Ptr = rt === "node" ? 0n : null;
/** A pointer value made from an integer address. */
function ptrFrom(n: number | bigint): Ptr {
  return rt === "node" ? BigInt(n) : rt === "deno" ? Deno.UnsafePointer.create(BigInt(n)) : Number(n);
}
/** The integer address of a pointer value (for struct fields and comparisons). */
function addrOf(p: Ptr): bigint {
  if (rt === "deno") return BigInt(Deno.UnsafePointer.value(p as Deno.PointerValue));
  return BigInt(p === null || typeof p === "object" ? 0 : p);
}
/** The address of a typed array's memory. */
function addrOfBuf(b: ArrayBufferView): bigint {
  if (nodeFfi) return nodeFfi.getRawPointer(b);
  if (bunFfi) return BigInt(bunFfi.ptr(b));
  return BigInt(Deno.UnsafePointer.value(Deno.UnsafePointer.of(b as Uint8Array<ArrayBuffer>)));
}
/** Copies `bytes` into native memory at pointer `p`. */
function copyToNative(p: Ptr, bytes: Uint8Array): void {
  if (nodeFfi) nodeFfi.exportArrayBufferView(bytes, p, bytes.length);
  else if (bunFfi) new Uint8Array(bunFfi.toArrayBuffer(p, 0, bytes.length)).set(bytes);
  else new Uint8Array(Deno.UnsafePointerView.getArrayBuffer(p as Deno.PointerObject, bytes.length)).set(bytes);
}
/** A 64-bit unsigned value read from native memory at `p + offset`. */
function readU64(p: Ptr, offset: number): bigint {
  if (nodeFfi) return nodeFfi.getUint64(p, offset);
  if (bunFfi) return BigInt(bunFfi.read.u64(p, offset));
  return new Deno.UnsafePointerView(p as Deno.PointerObject).getBigUint64(offset);
}
/** The NUL-terminated UTF-8 string at pointer `p`. */
function readCString(p: Ptr): string {
  if (nodeFfi) return nodeFfi.toString(p);
  if (bunFfi) return String(new bunFfi.CString(p));
  return Deno.UnsafePointerView.getCString(p as Deno.PointerObject);
}
/** A NUL-terminated UTF-16 copy of `s` (explicit ArrayBuffer: off the garbage-collected heap). */
function wide(s: string): Uint16Array {
  const w = new Uint16Array(new ArrayBuffer(2 * (s.length + 1)));
  for (let i = 0; i < s.length; i++) w[i] = s.charCodeAt(i);
  return w;
}
/** A NUL-terminated UTF-8 copy of `s`. */
function utf8z(s: string): Uint8Array {
  return new TextEncoder().encode(`${s}\0`);
}

/** What every backend offers the program: the texts read back, a hold for screenshots, close. */
interface Shown {
  title: string;
  center: [r: number, g: number, b: number];
  hold(ms: number): void;
  close(): void;
}

// ---- Windows: a DIB section in a STATIC control ---------------------------------------------------
function win32(img: Uint8Array, w: number, h: number): Shown {
  const kernel32 = bind("kernel32.dll", { GetModuleHandleW: [["buf"], "ptr"], GetProcAddress: [["ptr", "buf"], "ptr"] } as const);
  const kernel32Null = bind("kernel32.dll", { GetModuleHandleW: [["ptr"], "ptr"] } as const);
  const user32 = bind("user32.dll", {
    RegisterClassExW: [["buf"], "u16"],
    UnregisterClassW: [["buf", "ptr"], "i32"],
    AdjustWindowRectEx: [["buf", "u32", "i32", "u32"], "i32"],
    CreateWindowExW: [["u32", "buf", "buf", "u32", "i32", "i32", "i32", "i32", "ptr", "ptr", "ptr", "ptr"], "ptr"],
    DestroyWindow: [["ptr"], "i32"],
    ShowWindow: [["ptr", "i32"], "i32"],
    UpdateWindow: [["ptr"], "i32"],
    SendMessageW: [["ptr", "u32", "u64", "ptr"], "ptr"],
    PeekMessageW: [["buf", "ptr", "u32", "u32", "u32"], "i32"],
    GetMessageW: [["buf", "ptr", "u32", "u32"], "i32"],
    TranslateMessage: [["buf"], "i32"],
    DispatchMessageW: [["buf"], "i64"],
    SetTimer: [["ptr", "u64", "u32", "ptr"], "u64"],
    KillTimer: [["ptr", "u64"], "i32"],
    GetWindowTextLengthW: [["ptr"], "i32"],
    GetWindowTextW: [["ptr", "buf", "i32"], "i32"],
    LoadCursorW: [["ptr", "ptr"], "ptr"],
  } as const);
  const gdi32 = bind("gdi32.dll", {
    CreateDIBSection: [["ptr", "buf", "u32", "buf", "ptr", "u32"], "ptr"],
    SetDIBits: [["ptr", "ptr", "u32", "u32", "buf", "buf", "u32"], "i32"],
    CreateCompatibleDC: [["ptr"], "ptr"],
    SelectObject: [["ptr", "ptr"], "ptr"],
    GetPixel: [["ptr", "i32", "i32"], "u32"],
    DeleteDC: [["ptr"], "i32"],
    DeleteObject: [["ptr"], "i32"],
  } as const);
  const WS_OVERLAPPEDWINDOW = 0x00cf0000, WS_CHILD = 0x40000000, WS_VISIBLE = 0x10000000, SS_BITMAP = 0x0e;
  const CW_USEDEFAULT = -0x80000000, SW_SHOW = 5, PM_REMOVE = 1, IDC_ARROW = 32512, COLOR_WINDOW = 5;
  const STM_SETIMAGE = 0x0172, STM_GETIMAGE = 0x0173, IMAGE_BITMAP = 0n, DIB_RGB_COLORS = 0, WM_TIMER = 0x0113;

  const msg = new Uint8Array(48); // MSG
  function pumpMessages(): void {
    while (user32.PeekMessageW(msg, NULL, 0, 0, PM_REMOVE) !== 0) {
      user32.TranslateMessage(msg);
      user32.DispatchMessageW(msg);
    }
  }
  function windowText(hwnd: Ptr): string {
    const len = user32.GetWindowTextLengthW(hwnd);
    const buf = new Uint16Array(len + 1);
    return String.fromCharCode(...buf.subarray(0, user32.GetWindowTextW(hwnd, buf, len + 1)));
  }

  const hInstance = kernel32Null.GetModuleHandleW(NULL);
  const className = wide("BenchPhotoWindow");
  const defWindowProc = kernel32.GetProcAddress(kernel32.GetModuleHandleW(wide("user32.dll")), utf8z("DefWindowProcW"));
  const wc = new DataView(new ArrayBuffer(80)); // WNDCLASSEXW, x64 layout (see ui-window)
  wc.setUint32(0, 80, true);
  wc.setBigUint64(8, addrOf(defWindowProc), true);
  wc.setBigUint64(24, addrOf(hInstance), true);
  wc.setBigUint64(40, addrOf(user32.LoadCursorW(NULL, ptrFrom(IDC_ARROW))), true);
  wc.setBigUint64(48, BigInt(COLOR_WINDOW + 1), true);
  wc.setBigUint64(64, addrOfBuf(className), true);
  if (user32.RegisterClassExW(new Uint8Array(wc.buffer)) === 0) throw new Error("RegisterClassExW failed");

  // BITMAPINFOHEADER for a top-down 24-bit DIB; DIB rows are BGR, padded to 4 bytes.
  const bmi = new DataView(new ArrayBuffer(44));
  bmi.setUint32(0, 40, true); // biSize
  bmi.setInt32(4, w, true);
  bmi.setInt32(8, -h, true); // negative height: top-down rows
  bmi.setUint16(12, 1, true); // biPlanes
  bmi.setUint16(14, 24, true); // biBitCount
  const bmiBytes = new Uint8Array(bmi.buffer);
  const rowBytes = (w * 3 + 3) & ~3;
  const dib = new Uint8Array(rowBytes * h);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const s = (y * w + x) * 3, d = y * rowBytes + x * 3;
      dib[d] = img[s + 2];
      dib[d + 1] = img[s + 1];
      dib[d + 2] = img[s];
    }
  }
  const bitsOut = new BigUint64Array(1);
  const bitmap = gdi32.CreateDIBSection(NULL, bmiBytes, DIB_RGB_COLORS, new Uint8Array(bitsOut.buffer), NULL, 0);
  if (!bitmap) throw new Error("CreateDIBSection failed");
  if (gdi32.SetDIBits(NULL, bitmap, 0, h, dib, bmiBytes, DIB_RGB_COLORS) !== h) throw new Error("SetDIBits failed");

  const rect = new Int32Array([0, 0, w, h]);
  user32.AdjustWindowRectEx(rect, WS_OVERLAPPEDWINDOW, 0, 0);
  const hwnd = user32.CreateWindowExW(0, className, wide("Photo"), WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
    rect[2] - rect[0], rect[3] - rect[1], NULL, NULL, hInstance, NULL);
  if (!hwnd) throw new Error("CreateWindowExW failed");
  const view = user32.CreateWindowExW(0, wide("STATIC"), wide(""), WS_CHILD | WS_VISIBLE | SS_BITMAP, 0, 0, w, h, hwnd, ptrFrom(1), hInstance, NULL);
  user32.SendMessageW(view, STM_SETIMAGE, IMAGE_BITMAP, bitmap);
  user32.ShowWindow(hwnd, SW_SHOW);
  user32.UpdateWindow(hwnd);
  user32.UpdateWindow(view); // returns after the control has painted the bitmap
  pumpMessages();

  // Read the centre pixel from the bitmap the control shows (COLORREF = 0x00BBGGRR).
  const shown = user32.SendMessageW(view, STM_GETIMAGE, IMAGE_BITMAP, NULL);
  const dc = gdi32.CreateCompatibleDC(NULL);
  const old = gdi32.SelectObject(dc, shown);
  const ref = gdi32.GetPixel(dc, w >> 1, h >> 1);
  gdi32.SelectObject(dc, old);
  gdi32.DeleteDC(dc);

  return {
    title: windowText(hwnd),
    center: [ref & 0xff, (ref >> 8) & 0xff, (ref >> 16) & 0xff],
    hold(ms) { // a WM_TIMER for our window ends a GetMessage loop that keeps dispatching paints
      user32.SetTimer(hwnd, 1n, ms, NULL);
      const m = new DataView(msg.buffer); // MSG: hwnd @0, message @8, wParam @16
      while (user32.GetMessageW(msg, NULL, 0, 0) > 0) {
        if (m.getUint32(8, true) === WM_TIMER && m.getBigUint64(0, true) === addrOf(hwnd) && m.getBigUint64(16, true) === 1n) break;
        user32.TranslateMessage(msg);
        user32.DispatchMessageW(msg);
      }
      user32.KillTimer(hwnd, 1n);
    },
    close() {
      user32.DestroyWindow(hwnd);
      pumpMessages();
      gdi32.DeleteObject(bitmap);
      user32.UnregisterClassW(className, hInstance);
    },
  };
}

// ---- Linux: an XImage drawn with XPutImage ----------------------------------------------------------
function xlib(img: Uint8Array, w: number, h: number): Shown {
  // Window ids (XID) and pixel values are C `unsigned long`: 64-bit, passed as bigint.
  const X = bind("libX11.so.6", {
    XOpenDisplay: [["ptr"], "ptr"],
    XDefaultScreen: [["ptr"], "i32"],
    XRootWindow: [["ptr", "i32"], "u64"],
    XDefaultVisual: [["ptr", "i32"], "ptr"],
    XDefaultDepth: [["ptr", "i32"], "i32"],
    XDefaultGC: [["ptr", "i32"], "ptr"],
    XBlackPixel: [["ptr", "i32"], "u64"],
    XCreateSimpleWindow: [["ptr", "u64", "i32", "i32", "u32", "u32", "u32", "u64", "u64"], "u64"],
    XStoreName: [["ptr", "u64", "buf"], "i32"],
    XFetchName: [["ptr", "u64", "buf"], "i32"],
    XSelectInput: [["ptr", "u64", "i64"], "i32"],
    XMapWindow: [["ptr", "u64"], "i32"],
    XNextEvent: [["ptr", "buf"], "i32"],
    XPending: [["ptr"], "i32"],
    XConnectionNumber: [["ptr"], "i32"],
    XCreateImage: [["ptr", "ptr", "u32", "i32", "i32", "ptr", "u32", "u32", "i32", "i32"], "ptr"],
    XPutImage: [["ptr", "u64", "ptr", "ptr", "i32", "i32", "i32", "i32", "u32", "u32"], "i32"],
    XGetPixel: [["ptr", "i32", "i32"], "u64"],
    XDestroyImage: [["ptr"], "i32"],
    XSync: [["ptr", "i32"], "i32"],
    XFree: [["ptr"], "i32"],
    XDestroyWindow: [["ptr", "u64"], "i32"],
    XCloseDisplay: [["ptr"], "i32"],
  } as const);
  const libc = bind("libc.so.6", { malloc: [["u64"], "ptr"], poll: [["buf", "u64", "i32"], "i32"] } as const);
  const EXPOSE = 12, EXPOSURE_MASK = 1n << 15n, Z_PIXMAP = 2;

  const dpy = X.XOpenDisplay(NULL);
  if (!dpy) throw new Error("cannot open the X display");
  const screen = X.XDefaultScreen(dpy);
  const visual = X.XDefaultVisual(dpy, screen);
  // Visual (x86-64/arm64): ext_data @0, visualid @8, class @16, red_mask @24, green_mask @32, blue_mask @40.
  const masks = [readU64(visual, 24), readU64(visual, 32), readU64(visual, 40)];
  const shifts = masks.map((mask) => {
    let s = 0n;
    for (let m = mask; m !== 0n && (m & 1n) === 0n; m >>= 1n) s++;
    return s;
  });
  // 32 bits per pixel, little-endian: each pixel is the channel values shifted into their masks.
  const pixels = new Uint32Array(w * h);
  for (let i = 0, s = 0; i < w * h; i++, s += 3) {
    pixels[i] = Number((BigInt(img[s]) << shifts[0]) | (BigInt(img[s + 1]) << shifts[1]) | (BigInt(img[s + 2]) << shifts[2]));
  }
  const data = libc.malloc(BigInt(pixels.byteLength)); // freed by XDestroyImage
  copyToNative(data, new Uint8Array(pixels.buffer));
  const image = X.XCreateImage(dpy, visual, X.XDefaultDepth(dpy, screen), Z_PIXMAP, 0, data, w, h, 32, w * 4);
  if (!image) throw new Error("XCreateImage failed");

  const black = BigInt(X.XBlackPixel(dpy, screen));
  const win = BigInt(X.XCreateSimpleWindow(dpy, BigInt(X.XRootWindow(dpy, screen)), 0, 0, w, h, 0, black, black));
  X.XStoreName(dpy, win, utf8z("Photo"));
  X.XSelectInput(dpy, win, EXPOSURE_MASK);
  X.XMapWindow(dpy, win);
  const gc = X.XDefaultGC(dpy, screen);
  const event = new Uint8Array(192), ev = new DataView(event.buffer);
  /** Handles one event: every Expose (re)draws the image. Returns true for an Expose. */
  function handle(): boolean {
    X.XNextEvent(dpy, event);
    if (ev.getInt32(0, true) !== EXPOSE) return false;
    X.XPutImage(dpy, win, gc, image, 0, 0, 0, 0, w, h);
    return true;
  }
  while (!handle()); // the first Expose: the window is mapped and the image drawn
  X.XSync(dpy, 0); // the drawing requests have reached the server

  const name = new BigUint64Array(1);
  X.XFetchName(dpy, win, name);
  const title = readCString(ptrFrom(name[0]));
  X.XFree(ptrFrom(name[0]));
  const p = BigInt(X.XGetPixel(image, w >> 1, h >> 1));
  const channel = (c: number): number => Number((p & masks[c]) >> shifts[c]);
  return {
    title,
    center: [channel(0), channel(1), channel(2)],
    hold(ms) { // Xlib has no timers: poll() on the connection with a timeout is its event loop
      const fds = new Int32Array([X.XConnectionNumber(dpy), 1]); // struct pollfd { fd; events = POLLIN }
      const end = Date.now() + ms;
      for (let left = ms; left > 0; left = end - Date.now()) {
        while (X.XPending(dpy) > 0) handle();
        libc.poll(new Uint8Array(fds.buffer), 1n, Math.min(left, 50));
      }
    },
    close() {
      X.XDestroyImage(image);
      X.XDestroyWindow(dpy, win);
      X.XCloseDisplay(dpy);
    },
  };
}

// ---- macOS: NSBitmapImageRep in an NSImageView ------------------------------------------------------
const LIBOBJC = "/usr/lib/libobjc.A.dylib";

/** objc_msgSend cast to (id, SEL, ...args) -> ret, as a C caller would cast it. */
function msgSend<const A extends readonly CType[], const R extends CType>(args: A, ret: R): Bound<readonly [readonly ["ptr", "ptr", ...A], R]> {
  const sig = [["ptr", "ptr", ...args], ret] as const;
  return bind(LIBOBJC, { objc_msgSend: sig }).objc_msgSend;
}

function appkit(img: Uint8Array, w: number, h: number): Shown {
  bind("/System/Library/Frameworks/AppKit.framework/AppKit", { NSApplicationLoad: [[], "i32"] } as const);
  const objc = bind(LIBOBJC, { objc_getClass: [["buf"], "ptr"], sel_registerName: [["buf"], "ptr"] } as const);
  const send = msgSend([], "ptr");
  const sendPtr = msgSend(["ptr"], "ptr");
  const sendBuf = msgSend(["buf"], "ptr");
  const sendInt = msgSend(["i64"], "ptr");
  const sendDouble = msgSend(["f64"], "ptr");
  const sendSize = msgSend(["f64", "f64"], "ptr");
  const sendRect = msgSend(["f64", "f64", "f64", "f64"], "ptr");
  const sendRectStyle = msgSend(["f64", "f64", "f64", "f64", "i64", "i64", "i32"], "ptr");
  // initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:
  // colorSpaceName:bytesPerRow:bitsPerPixel: (the BOOLs are passed as ints: the same slots).
  const sendRepInit = msgSend(["ptr", "i64", "i64", "i64", "i64", "i32", "i32", "ptr", "i64", "i64"], "ptr");
  const sendGetPixel = msgSend(["buf", "i64", "i64"], "void");
  const getInt = msgSend([], "i64");
  const cls = (name: string): Ptr => objc.objc_getClass(utf8z(name));
  const sel = (name: string): Ptr => objc.sel_registerName(utf8z(name));
  const nsString = (s: string): Ptr => sendBuf(cls("NSString"), sel("stringWithUTF8String:"), utf8z(s));
  const jsString = (nsstr: Ptr): string => readCString(send(nsstr, sel("UTF8String")));
  const alloc = (name: string): Ptr => send(cls(name), sel("alloc"));
  const NS_TITLED_CLOSABLE_MINI = 7n, NS_BACKING_STORE_BUFFERED = 2n, NS_ACTIVATION_POLICY_REGULAR = 0n, NS_IMAGE_SCALE_NONE = 2n;

  const pool = send(alloc("NSAutoreleasePool"), sel("init"));
  const app = send(cls("NSApplication"), sel("sharedApplication"));
  sendInt(app, sel("setActivationPolicy:"), NS_ACTIVATION_POLICY_REGULAR);

  // The rep allocates its own pixel buffer (planes = NULL); the rows are copied into it.
  const rep = sendRepInit(alloc("NSBitmapImageRep"), sel("initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:colorSpaceName:bytesPerRow:bitsPerPixel:"),
    NULL, BigInt(w), BigInt(h), 8n, 3n, 0, 0, nsString("NSDeviceRGBColorSpace"), 0n, 24n);
  const rowBytes = Number(getInt(rep, sel("bytesPerRow")));
  const planes = send(rep, sel("bitmapData"));
  const rows = new Uint8Array(rowBytes * h);
  for (let y = 0; y < h; y++) rows.set(img.subarray(y * w * 3, (y + 1) * w * 3), y * rowBytes);
  copyToNative(planes, rows);
  const image = sendSize(alloc("NSImage"), sel("initWithSize:"), w, h);
  sendPtr(image, sel("addRepresentation:"), rep);

  const win = sendRectStyle(alloc("NSWindow"), sel("initWithContentRect:styleMask:backing:defer:"),
    100, 100, w, h, NS_TITLED_CLOSABLE_MINI, NS_BACKING_STORE_BUFFERED, 0);
  sendPtr(win, sel("setTitle:"), nsString("Photo"));
  const view = sendRect(alloc("NSImageView"), sel("initWithFrame:"), 0, 0, w, h);
  sendInt(view, sel("setImageScaling:"), NS_IMAGE_SCALE_NONE);
  sendPtr(view, sel("setImage:"), image);
  sendPtr(win, sel("setContentView:"), view);
  sendPtr(win, sel("makeKeyAndOrderFront:"), NULL);
  send(win, sel("display")); // draws the window and the image view now
  send(win, sel("displayIfNeeded"));

  // Read the centre pixel back from the image the view shows (its first representation).
  const shownRep = send(send(send(view, sel("image")), sel("representations")), sel("firstObject"));
  const px = new BigUint64Array(4);
  sendGetPixel(shownRep, sel("getPixel:atX:y:"), new Uint8Array(px.buffer), BigInt(w >> 1), BigInt(h >> 1));
  return {
    title: jsString(send(win, sel("title"))),
    center: [Number(px[0]), Number(px[1]), Number(px[2])],
    hold(ms) { // the run loop keeps the window live until the date
      const until = sendDouble(cls("NSDate"), sel("dateWithTimeIntervalSinceNow:"), ms / 1000);
      sendPtr(send(cls("NSRunLoop"), sel("currentRunLoop")), sel("runUntilDate:"), until);
    },
    close() {
      send(win, sel("close"));
      send(pool, sel("drain"));
    },
  };
}

// ---- the program -------------------------------------------------------------------------------
const [src, dst, cxText, cyText, cwText, chText] = process.argv.slice(2, 8);
const [cx, cy, cw, ch] = [cxText, cyText, cwText, chText].map(Number);
const { w, h, px } = readPpm(src);

const raw = (width: number, height: number) => ({ raw: { width, height, channels: 3 as const } });
const bright = await sharp(px, raw(w, h)).linear(1, 20).raw().toBuffer(); // step 2 on the whole image
const lut = contrastCurve();
const toned = new Uint8Array(bright.length);
for (let i = 0; i < bright.length; i++) toned[i] = lut[bright[i]]; // step 3 on the whole image
const blurred = blur(w, h, toned); // step 4 on the whole image
const cut = await sharp(blurred, raw(w, h)).extract({ left: cx, top: cy, width: cw, height: ch }).raw().toBuffer(); // step 5
const cropped = new Uint8Array(cut.buffer, cut.byteOffset, cut.length);

const backends: Partial<Record<string, (img: Uint8Array, w: number, h: number) => Shown>> = { win32, linux: xlib, darwin: appkit };
const backend = backends[process.platform];
if (backend === undefined) throw new Error(`no windowing backend for ${process.platform}`);
const shown = backend(cropped, cw, ch);

const header = new TextEncoder().encode(`P6\n${cw} ${ch}\n255\n`);
const ppm = new Uint8Array(header.length + cropped.length);
ppm.set(header);
ppm.set(cropped, header.length);
writeFileSync(dst, ppm);
const sums = [0, 0, 0];
for (let i = 0; i < cropped.length; i += 3) {
  sums[0] += cropped[i];
  sums[1] += cropped[i + 1];
  sums[2] += cropped[i + 2];
}
// A synchronous write: stdout is complete before the (blocking) hold below.
writeSync(1, `window=${shown.title}\nwidth=${cw}\nheight=${ch}\nsum_r=${sums[0]}\nsum_g=${sums[1]}\nsum_b=${sums[2]}\n` +
  `center=${cw >> 1},${ch >> 1}:${shown.center.join(",")}\n`);

// Screenshots only: with BENCH_HOLD_MS set, keep the window up (event loop running) after printing.
const holdMs = Number(process.env.BENCH_HOLD_MS || 0);
if (holdMs > 0) shown.hold(holdMs);
shown.close();
