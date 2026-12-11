// Task: ui-window - open a native window with a label and a button, wait for the first paint,
// read the widgets back and exit.
//
// Approach (GUI tier 3: the OS windowing API through the runtime's built-in FFI): none of the
// three runtimes ships a GUI toolkit, but each has a foreign-function interface in its standard
// distribution: node:ffi (Node.js 26+, experimental, needs --experimental-ffi), Deno.dlopen
// (needs --allow-ffi) and bun:ffi. A small layer hides the three FFI dialects, and one backend
// per OS calls the system's own windowing library:
//   - Windows, Win32 user32: RegisterClassExW + CreateWindowExW for the window, the system STATIC
//     and BUTTON controls, ShowWindow + UpdateWindow (returns after WM_PAINT has been handled)
//     for the window and each control, GetWindowTextW to read the texts back.
//   - Linux, Xlib (libX11): Xlib has windows but no widgets, so the label and the button are
//     child windows whose name (XStoreName) is the text they draw on Expose. The program waits
//     for the first Expose event of all three windows and reads the names back with XFetchName.
//   - macOS, AppKit through the Objective-C runtime (objc_msgSend): NSWindow, an NSTextField
//     label and an NSButton, `display` + `displayIfNeeded` to paint, then title/stringValue.
//
// TypeScript notes: no callback into TypeScript is needed anywhere. The Win32 window class uses
// DefWindowProcW itself (its address from GetProcAddress), Xlib is polled with XNextEvent and
// AppKit draws synchronously in `display`. The FFI layer's main job is pointers: Node represents
// them as bigint, Deno as opaque objects, Bun as numbers. objc_msgSend is bound once per
// distinct signature, as a C caller would cast it. Strings go to Win32 as NUL-terminated UTF-16
// (what JS strings are) and to Xlib/Objective-C as NUL-terminated UTF-8. Each bound function's
// parameter types are derived from its C signature with a mapped type; the FFI modules are loaded
// with a dynamic import of a non-literal specifier, so each runtime only resolves its own, and
// their small API surface is declared here (no @types needed).
// Each backend hands the texts to `report` (a synchronous stdout write) before it closes, so
// with BENCH_HOLD_MS (screenshots only) the window can stay up in between, its event loop running.

import { writeSync } from "node:fs";
import process from "node:process";

// ---- a minimal portable FFI layer -------------------------------------------------------------
type CType = "i32" | "u32" | "u16" | "i64" | "f64" | "ptr" | "buf" | "void";
type Signature = readonly [args: readonly CType[], result: CType];
/** A C pointer as the runtime represents it: bigint (Node), object or null (Deno), number or null (Bun). */
type Ptr = bigint | number | object | null;
type ArgOf<T> = T extends "ptr" ? Ptr : T extends "buf" ? ArrayBufferView : T extends "i64" ? bigint : number;
type ResultOf<T> = T extends "ptr" ? Ptr : T extends "i64" ? bigint | number : T extends "void" ? void : number;
type ArgsOf<A extends readonly CType[]> = { -readonly [K in keyof A]: ArgOf<A[K]> };
type Bound<S extends Signature> = (...args: ArgsOf<S[0]>) => ResultOf<S[1]>;
type Library<T extends Record<string, Signature>> = { [K in keyof T]: Bound<T[K]> };
type NativeFn = (...args: unknown[]) => unknown;

interface NodeFfi {
  dlopen(path: string, defs: object): { functions: Record<string, NativeFn> };
  getRawPointer(buffer: ArrayBufferView): bigint;
  toString(pointer: Ptr): string;
}
interface BunFfi {
  dlopen(path: string, defs: object): { symbols: Record<string, NativeFn> };
  ptr(buffer: ArrayBufferView): number;
  CString: new (pointer: Ptr) => string;
}

const rt: "node" | "deno" | "bun" = "Deno" in globalThis ? "deno" : "Bun" in globalThis ? "bun" : "node";
const nodeFfiModule = "node:ffi", bunFfiModule = "bun:ffi";
const nodeFfi: NodeFfi | null = rt === "node" ? await import(nodeFfiModule) : null;
const bunFfi: BunFfi | null = rt === "bun" ? await import(bunFfiModule) : null;
const TYPES: Record<CType, string> = {
  node: { i32: "int32", u32: "uint32", u16: "uint16", i64: "int64", f64: "double", ptr: "pointer", buf: "buffer", void: "void" },
  deno: { i32: "i32", u32: "u32", u16: "u16", i64: "i64", f64: "f64", ptr: "pointer", buf: "buffer", void: "void" },
  bun: { i32: "i32", u32: "u32", u16: "u16", i64: "i64", f64: "f64", ptr: "ptr", buf: "ptr", void: "void" },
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
/** The integer address of a pointer value (for struct fields and WPARAM). */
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
/** The NUL-terminated UTF-8 string at pointer `p`. */
function readCString(p: Ptr): string {
  if (nodeFfi) return nodeFfi.toString(p);
  if (bunFfi) return String(new bunFfi.CString(p));
  return Deno.UnsafePointerView.getCString(p as Deno.PointerObject);
}

/** A NUL-terminated UTF-16 copy of `s`. The explicit ArrayBuffer keeps the memory off the
 *  garbage-collected heap, so an address taken from it stays valid while `w` is alive. */
function wide(s: string): Uint16Array {
  const w = new Uint16Array(new ArrayBuffer(2 * (s.length + 1)));
  for (let i = 0; i < s.length; i++) w[i] = s.charCodeAt(i);
  return w;
}
/** A NUL-terminated UTF-8 copy of `s`. */
function utf8z(s: string): Uint8Array {
  return new TextEncoder().encode(`${s}\0`);
}

/** BENCH_HOLD_MS, for screenshots only: how long to keep the window open after printing. */
const holdMs = Number(process.env.BENCH_HOLD_MS || 0);

type Texts = [window: string, label: string, button: string];

// ---- Windows: Win32 user32 --------------------------------------------------------------------
function win32(report: (texts: Texts) => void): void {
  const kernel32 = bind("kernel32.dll", {
    GetModuleHandleW: [["buf"], "ptr"],
    GetProcAddress: [["ptr", "buf"], "ptr"],
  } as const);
  // GetModuleHandleW(NULL) needs a pointer-typed parameter; the "buf" binding above takes the DLL name.
  const kernel32Null = bind("kernel32.dll", { GetModuleHandleW: [["ptr"], "ptr"] } as const);
  const user32 = bind("user32.dll", {
    RegisterClassExW: [["buf"], "u16"],
    UnregisterClassW: [["buf", "ptr"], "i32"],
    AdjustWindowRectEx: [["buf", "u32", "i32", "u32"], "i32"],
    CreateWindowExW: [["u32", "buf", "buf", "u32", "i32", "i32", "i32", "i32", "ptr", "ptr", "ptr", "ptr"], "ptr"],
    DestroyWindow: [["ptr"], "i32"],
    ShowWindow: [["ptr", "i32"], "i32"],
    UpdateWindow: [["ptr"], "i32"],
    SendMessageW: [["ptr", "u32", "i64", "i64"], "i64"],
    PeekMessageW: [["buf", "ptr", "u32", "u32", "u32"], "i32"],
    GetMessageW: [["buf", "ptr", "u32", "u32"], "i32"],
    TranslateMessage: [["buf"], "i32"],
    DispatchMessageW: [["buf"], "i64"],
    SetTimer: [["ptr", "i64", "u32", "ptr"], "i64"],
    KillTimer: [["ptr", "i64"], "i32"],
    GetWindowTextLengthW: [["ptr"], "i32"],
    GetWindowTextW: [["ptr", "buf", "i32"], "i32"],
    LoadCursorW: [["ptr", "ptr"], "ptr"],
  } as const);
  const gdi32 = bind("gdi32.dll", { GetStockObject: [["i32"], "ptr"] } as const);

  const WS_OVERLAPPEDWINDOW = 0x00cf0000, WS_CHILD = 0x40000000, WS_VISIBLE = 0x10000000, WS_TABSTOP = 0x00010000;
  const CW_USEDEFAULT = -0x80000000, SS_CENTER = 0x1, BS_PUSHBUTTON = 0x0, SW_SHOW = 5;
  const WM_SETFONT = 0x0030, PM_REMOVE = 1, IDC_ARROW = 32512, COLOR_BTNFACE = 15, DEFAULT_GUI_FONT = 17;

  /** Handles every queued message (activation, focus, the paints of the controls). */
  function pumpMessages(): void {
    const msg = new Uint8Array(48); // MSG
    while (user32.PeekMessageW(msg, NULL, 0, 0, PM_REMOVE) !== 0) {
      user32.TranslateMessage(msg);
      user32.DispatchMessageW(msg);
    }
  }

  /** Reads a control's text back from the control (WM_GETTEXT under the hood). */
  function windowText(hwnd: Ptr): string {
    const len = user32.GetWindowTextLengthW(hwnd);
    const buf = new Uint16Array(len + 1);
    const got = user32.GetWindowTextW(hwnd, buf, len + 1);
    return String.fromCharCode(...buf.subarray(0, got));
  }

  const hInstance = kernel32Null.GetModuleHandleW(NULL);
  const className = wide("BenchWindow");
  const defWindowProc = kernel32.GetProcAddress(kernel32.GetModuleHandleW(wide("user32.dll")), utf8z("DefWindowProcW"));

  // WNDCLASSEXW, x64 layout: cbSize, style, lpfnWndProc, cbClsExtra, cbWndExtra, hInstance,
  // hIcon, hCursor, hbrBackground, lpszMenuName, lpszClassName, hIconSm.
  const wc = new DataView(new ArrayBuffer(80));
  wc.setUint32(0, 80, true);
  wc.setBigUint64(8, addrOf(defWindowProc), true);
  wc.setBigUint64(24, addrOf(hInstance), true);
  wc.setBigUint64(40, addrOf(user32.LoadCursorW(NULL, ptrFrom(IDC_ARROW))), true);
  wc.setBigUint64(48, BigInt(COLOR_BTNFACE + 1), true);
  wc.setBigUint64(64, addrOfBuf(className), true);
  if (user32.RegisterClassExW(new Uint8Array(wc.buffer)) === 0) throw new Error("RegisterClassExW failed");

  // Outer size for a 480x320 client area.
  const rect = new Int32Array([0, 0, 480, 320]);
  user32.AdjustWindowRectEx(rect, WS_OVERLAPPEDWINDOW, 0, 0);
  const hwnd = user32.CreateWindowExW(0, className, wide("Bench"), WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
    rect[2] - rect[0], rect[3] - rect[1], NULL, NULL, hInstance, NULL);
  if (!hwnd) throw new Error("CreateWindowExW failed");

  const font = addrOf(gdi32.GetStockObject(DEFAULT_GUI_FONT));
  function child(cls: string, text: string, style: number, x: number, y: number, w: number, h: number, id: number): Ptr {
    const c = user32.CreateWindowExW(0, wide(cls), wide(text), WS_CHILD | WS_VISIBLE | style, x, y, w, h, hwnd, ptrFrom(id), hInstance, NULL);
    user32.SendMessageW(c, WM_SETFONT, font, 0n);
    return c;
  }
  const label = child("STATIC", "Hello, World!", SS_CENTER, 40, 100, 400, 24, 1);
  const button = child("BUTTON", "Quit", WS_TABSTOP | BS_PUSHBUTTON, 190, 160, 100, 30, 2);

  user32.ShowWindow(hwnd, SW_SHOW);
  for (const h of [hwnd, label, button]) user32.UpdateWindow(h); // each returns after its WM_PAINT
  pumpMessages();

  report([windowText(hwnd), windowText(label), windowText(button)]);
  if (holdMs > 0) { // screenshots only: a GetMessage loop until our window's WM_TIMER
    const WM_TIMER = 0x0113, msg = new Uint8Array(48), m = new DataView(msg.buffer); // MSG: hwnd @0, message @8, wParam @16
    user32.SetTimer(hwnd, 1n, holdMs, NULL);
    while (user32.GetMessageW(msg, NULL, 0, 0) > 0) {
      if (m.getUint32(8, true) === WM_TIMER && m.getBigUint64(0, true) === addrOf(hwnd) && m.getBigUint64(16, true) === 1n) break;
      user32.TranslateMessage(msg);
      user32.DispatchMessageW(msg);
    }
    user32.KillTimer(hwnd, 1n);
  }
  user32.DestroyWindow(hwnd);
  pumpMessages();
  user32.UnregisterClassW(className, hInstance);
}

// ---- Linux: Xlib ------------------------------------------------------------------------------
function xlib(report: (texts: Texts) => void): void {
  // Window ids (XID) and pixel values are C `unsigned long`: 64-bit, passed as bigint.
  const X = bind("libX11.so.6", {
    XOpenDisplay: [["ptr"], "ptr"],
    XDefaultScreen: [["ptr"], "i32"],
    XRootWindow: [["ptr", "i32"], "i64"],
    XBlackPixel: [["ptr", "i32"], "i64"],
    XWhitePixel: [["ptr", "i32"], "i64"],
    XDefaultGC: [["ptr", "i32"], "ptr"],
    XCreateSimpleWindow: [["ptr", "i64", "i32", "i32", "u32", "u32", "u32", "i64", "i64"], "i64"],
    XStoreName: [["ptr", "i64", "buf"], "i32"],
    XFetchName: [["ptr", "i64", "buf"], "i32"],
    XSelectInput: [["ptr", "i64", "i64"], "i32"],
    XMapWindow: [["ptr", "i64"], "i32"],
    XMapSubwindows: [["ptr", "i64"], "i32"],
    XNextEvent: [["ptr", "buf"], "i32"],
    XPending: [["ptr"], "i32"],
    XConnectionNumber: [["ptr"], "i32"],
    XDrawString: [["ptr", "i64", "ptr", "i32", "i32", "buf", "i32"], "i32"],
    XSync: [["ptr", "i32"], "i32"],
    XFree: [["ptr"], "i32"],
    XDestroyWindow: [["ptr", "i64"], "i32"],
    XCloseDisplay: [["ptr"], "i32"],
  } as const);
  const EXPOSE = 12, EXPOSURE_MASK = 1n << 15n;

  const dpy = X.XOpenDisplay(NULL);
  if (!dpy) throw new Error("cannot open the X display");
  const screen = X.XDefaultScreen(dpy);
  const black = BigInt(X.XBlackPixel(dpy, screen)), white = BigInt(X.XWhitePixel(dpy, screen));
  const gc = X.XDefaultGC(dpy, screen);

  /** Reads a window's name (WM_NAME) back from the X server. */
  function fetchName(w: bigint): string {
    const out = new BigUint64Array(1); // char **
    if (X.XFetchName(dpy, w, out) === 0 || out[0] === 0n) return "";
    const p = ptrFrom(out[0]);
    const name = readCString(p);
    X.XFree(p);
    return name;
  }
  function create(parent: bigint, name: string, x: number, y: number, w: number, h: number, border: number): bigint {
    const win = BigInt(X.XCreateSimpleWindow(dpy, parent, x, y, w, h, border, black, white));
    X.XStoreName(dpy, win, utf8z(name));
    X.XSelectInput(dpy, win, EXPOSURE_MASK);
    return win;
  }
  const win = create(BigInt(X.XRootWindow(dpy, screen)), "Bench", 0, 0, 480, 320, 0);
  const label = create(win, "Hello, World!", 40, 100, 400, 24, 0);
  const button = create(win, "Quit", 190, 160, 100, 30, 1);
  X.XMapSubwindows(dpy, win);
  X.XMapWindow(dpy, win);

  // Wait for the first Expose of each window; the label and the button draw their name then.
  // XExposeEvent (x86-64/arm64): type @0, window @32, count @56.
  const event = new Uint8Array(192), ev = new DataView(event.buffer);
  /** Handles one event; the last Expose of a burst (count 0) draws the window's text. Returns that window. */
  function handle(): bigint {
    X.XNextEvent(dpy, event);
    if (ev.getInt32(0, true) !== EXPOSE || ev.getInt32(56, true) !== 0) return 0n;
    const w = ev.getBigUint64(32, true);
    if (w === label || w === button) {
      const text = utf8z(fetchName(w));
      X.XDrawString(dpy, w, gc, w === label ? 160 : 36, w === label ? 16 : 19, text, text.length - 1);
    }
    return w;
  }
  const unpainted = new Set<bigint>([win, label, button]);
  while (unpainted.size > 0) unpainted.delete(handle());
  X.XSync(dpy, 0); // the drawing requests have reached the server

  report([fetchName(win), fetchName(label), fetchName(button)]);
  if (holdMs > 0) { // screenshots only: Xlib has no timers, so poll() on the connection is the loop
    const libc = bind("libc.so.6", { poll: [["buf", "i64", "i32"], "i32"] } as const);
    const fds = new Int32Array([X.XConnectionNumber(dpy), 1]); // struct pollfd { fd; events = POLLIN }
    const end = Date.now() + holdMs;
    for (let left = holdMs; left > 0; left = end - Date.now()) {
      while (X.XPending(dpy) > 0) handle();
      libc.poll(new Uint8Array(fds.buffer), 1n, Math.min(left, 50));
    }
  }
  X.XDestroyWindow(dpy, win);
  X.XCloseDisplay(dpy);
}

// ---- macOS: AppKit through the Objective-C runtime ---------------------------------------------
const LIBOBJC = "/usr/lib/libobjc.A.dylib";

/** objc_msgSend cast to (id, SEL, ...args) -> ret, as a C caller would cast it. */
function msgSend<const A extends readonly CType[], const R extends CType>(args: A, ret: R): Bound<readonly [readonly ["ptr", "ptr", ...A], R]> {
  const sig = [["ptr", "ptr", ...args], ret] as const;
  return bind(LIBOBJC, { objc_msgSend: sig }).objc_msgSend;
}

function appkit(report: (texts: Texts) => void): void {
  // Loading AppKit registers its classes with the runtime; any one symbol will do for dlopen.
  bind("/System/Library/Frameworks/AppKit.framework/AppKit", { NSApplicationLoad: [[], "i32"] } as const);
  const objc = bind(LIBOBJC, { objc_getClass: [["buf"], "ptr"], sel_registerName: [["buf"], "ptr"] } as const);
  const send = msgSend([], "ptr");
  const sendPtr = msgSend(["ptr"], "ptr");
  const sendBuf = msgSend(["buf"], "ptr");
  const sendInt = msgSend(["i64"], "ptr");
  const sendDouble = msgSend(["f64"], "ptr");
  const sendRect = msgSend(["f64", "f64", "f64", "f64"], "ptr");
  const sendRectStyle = msgSend(["f64", "f64", "f64", "f64", "i64", "i64", "i32"], "ptr");
  const send3Ptr = msgSend(["ptr", "ptr", "ptr"], "ptr");

  const cls = (name: string): Ptr => objc.objc_getClass(utf8z(name));
  const sel = (name: string): Ptr => objc.sel_registerName(utf8z(name));
  const nsString = (s: string): Ptr => sendBuf(cls("NSString"), sel("stringWithUTF8String:"), utf8z(s));
  const jsString = (nsstr: Ptr): string => readCString(send(nsstr, sel("UTF8String")));
  const NS_TITLED_CLOSABLE_MINI_RESIZE = 15n, NS_BACKING_STORE_BUFFERED = 2n, NS_ACTIVATION_POLICY_REGULAR = 0n;

  const pool = send(send(cls("NSAutoreleasePool"), sel("alloc")), sel("init"));
  const app = send(cls("NSApplication"), sel("sharedApplication"));
  sendInt(app, sel("setActivationPolicy:"), NS_ACTIVATION_POLICY_REGULAR);
  // NSRect arguments are four doubles, passed in floating-point registers like four doubles.
  const win = sendRectStyle(send(cls("NSWindow"), sel("alloc")), sel("initWithContentRect:styleMask:backing:defer:"),
    200, 200, 480, 320, NS_TITLED_CLOSABLE_MINI_RESIZE, NS_BACKING_STORE_BUFFERED, 0);
  sendPtr(win, sel("setTitle:"), nsString("Bench"));
  const label = sendPtr(cls("NSTextField"), sel("labelWithString:"), nsString("Hello, World!"));
  sendRect(label, sel("setFrame:"), 40, 180, 400, 24);
  const button = send3Ptr(cls("NSButton"), sel("buttonWithTitle:target:action:"), nsString("Quit"), NULL, NULL);
  sendRect(button, sel("setFrame:"), 190, 120, 100, 32);
  const content = send(win, sel("contentView"));
  sendPtr(content, sel("addSubview:"), label);
  sendPtr(content, sel("addSubview:"), button);
  sendPtr(win, sel("makeKeyAndOrderFront:"), NULL);
  send(win, sel("display")); // draws the window and its views now
  send(win, sel("displayIfNeeded"));

  report([jsString(send(win, sel("title"))), jsString(send(label, sel("stringValue"))), jsString(send(button, sel("title")))]);
  if (holdMs > 0) { // screenshots only: run the run loop until the date
    const until = sendDouble(cls("NSDate"), sel("dateWithTimeIntervalSinceNow:"), holdMs / 1000);
    sendPtr(send(cls("NSRunLoop"), sel("currentRunLoop")), sel("runUntilDate:"), until);
  }
  send(win, sel("close"));
  send(pool, sel("drain"));
}

const backends: Partial<Record<string, (report: (texts: Texts) => void) => void>> = { win32, linux: xlib, darwin: appkit };
const backend = backends[process.platform];
if (backend === undefined) throw new Error(`no windowing backend for ${process.platform}`);
// A synchronous write: stdout is complete before a (blocking) screenshot hold.
backend(([window, label, button]) => writeSync(1, `window=${window}\nlabel=${label}\nbutton=${button}\n`));
