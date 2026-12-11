// Task: ui-list - fill the platform's standard list control with every line of a file, select
// and show the middle item, wait for the paint, read the control back and exit.
//
// Approach (GUI tier 3, as in ui-window.ts: the OS windowing API through the runtime's built-in
// FFI, node:ffi / Deno.dlopen / bun:ffi), one backend per OS:
//   - Windows, Win32 LISTBOX: the standard bulk load is LB_INITSTORAGE to reserve memory,
//     WM_SETREDRAW off, one LB_ADDSTRING per line, redraw on. LB_SETCURSEL selects item N/2 and
//     scrolls it into view; ShowWindow + UpdateWindow wait for the paint; LB_GETCOUNT,
//     LB_GETTEXT and LB_GETCURSEL read the control back.
//   - macOS, AppKit NSTableView (through objc_msgSend): the lines become an NSArray of NSStrings
//     behind an NSArrayController, and the table column's value is bound to its arrangedObjects
//     (Cocoa bindings, the standard no-code alternative to a data-source object, which would need
//     FFI callbacks). selectRowIndexes + scrollRowToVisible, `display` to paint; numberOfRows,
//     selectedRow and preparedCellAtColumn:row: read the table back.
//   - Linux: not supported. Xlib has no list control, and the spec rules out a hand-made one.
//
// TypeScript notes: on Windows all lines are copied once into a single UTF-16 buffer with a NUL
// after each line, and LB_ADDSTRING gets a subarray view that starts at the line (the listbox
// copies the text). Passing the view, not a raw address computed from the buffer, matters: V8
// (Node, Deno) may free a buffer whose last JavaScript use is behind it, while the FFI keeps an
// argument alive for the duration of the call. WPARAM/LPARAM/LRESULT are 64-bit, passed as
// bigint. The FFI layer, with its signature-derived parameter types, is the same as in
// ui-window.ts (one self-contained file per task).
// Each backend hands its results to `report` (a synchronous stdout write) before it closes, so
// with BENCH_HOLD_MS (screenshots only) the window can stay up in between, its event loop running.

import { readFileSync, writeSync } from "node:fs";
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

interface ListResult {
  count: number;
  first: string;
  last: string;
  selected: string;
}

// ---- Windows: Win32 LISTBOX -------------------------------------------------------------------
function win32(lines: string[], report: (r: ListResult) => void): void {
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
    LoadCursorW: [["ptr", "ptr"], "ptr"],
  } as const);
  // The same function once more, with LPARAM declared as a buffer (for strings in and out).
  const user32Buf = bind("user32.dll", { SendMessageW: [["ptr", "u32", "i64", "buf"], "i64"] } as const);
  const gdi32 = bind("gdi32.dll", { GetStockObject: [["i32"], "ptr"] } as const);

  const WS_OVERLAPPEDWINDOW = 0x00cf0000, WS_CHILD = 0x40000000, WS_VISIBLE = 0x10000000;
  const WS_VSCROLL = 0x00200000, WS_BORDER = 0x00800000, LBS_NOTIFY = 0x1, LBS_NOINTEGRALHEIGHT = 0x100;
  const CW_USEDEFAULT = -0x80000000, SW_SHOW = 5, PM_REMOVE = 1, IDC_ARROW = 32512, COLOR_WINDOW = 5, DEFAULT_GUI_FONT = 17;
  const WM_SETREDRAW = 0x000b, WM_SETFONT = 0x0030, LB_ADDSTRING = 0x0180, LB_SETCURSEL = 0x0186, LB_GETCURSEL = 0x0188;
  const LB_GETTEXT = 0x0189, LB_GETTEXTLEN = 0x018a, LB_GETCOUNT = 0x018b, LB_INITSTORAGE = 0x01a8;

  /** Handles every queued message (activation, focus, the paints of the controls). */
  function pumpMessages(): void {
    const msg = new Uint8Array(48); // MSG
    while (user32.PeekMessageW(msg, NULL, 0, 0, PM_REMOVE) !== 0) {
      user32.TranslateMessage(msg);
      user32.DispatchMessageW(msg);
    }
  }
  function send(hwnd: Ptr, msg: number, wParam: number | bigint, lParam: number | bigint): number {
    return Number(user32.SendMessageW(hwnd, msg, BigInt(wParam), BigInt(lParam)));
  }
  /** Reads item `index` back from the listbox. */
  function itemText(list: Ptr, index: number): string {
    const buf = new Uint16Array(send(list, LB_GETTEXTLEN, index, 0) + 1);
    const len = Number(user32Buf.SendMessageW(list, LB_GETTEXT, BigInt(index), buf));
    return String.fromCharCode(...buf.subarray(0, len));
  }

  // All lines in one UTF-16 buffer, each followed by a NUL; starts[i] = offset of line i.
  const starts: number[] = new Array(lines.length);
  let total = 0;
  for (let i = 0; i < lines.length; i++) {
    starts[i] = total;
    total += lines[i].length + 1;
  }
  const text = new Uint16Array(total);
  for (let i = 0; i < lines.length; i++) {
    const s = lines[i], at = starts[i];
    for (let k = 0; k < s.length; k++) text[at + k] = s.charCodeAt(k);
  }

  const hInstance = kernel32Null.GetModuleHandleW(NULL);
  const className = wide("BenchListWindow");
  const defWindowProc = kernel32.GetProcAddress(kernel32.GetModuleHandleW(wide("user32.dll")), utf8z("DefWindowProcW"));

  // WNDCLASSEXW, x64 layout: cbSize, style, lpfnWndProc, cbClsExtra, cbWndExtra, hInstance,
  // hIcon, hCursor, hbrBackground, lpszMenuName, lpszClassName, hIconSm.
  const wc = new DataView(new ArrayBuffer(80));
  wc.setUint32(0, 80, true);
  wc.setBigUint64(8, addrOf(defWindowProc), true);
  wc.setBigUint64(24, addrOf(hInstance), true);
  wc.setBigUint64(40, addrOf(user32.LoadCursorW(NULL, ptrFrom(IDC_ARROW))), true);
  wc.setBigUint64(48, BigInt(COLOR_WINDOW + 1), true);
  wc.setBigUint64(64, addrOfBuf(className), true);
  if (user32.RegisterClassExW(new Uint8Array(wc.buffer)) === 0) throw new Error("RegisterClassExW failed");

  const rect = new Int32Array([0, 0, 480, 640]);
  user32.AdjustWindowRectEx(rect, WS_OVERLAPPEDWINDOW, 0, 0);
  const hwnd = user32.CreateWindowExW(0, className, wide("Bench List"), WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
    rect[2] - rect[0], rect[3] - rect[1], NULL, NULL, hInstance, NULL);
  if (!hwnd) throw new Error("CreateWindowExW failed");
  const list = user32.CreateWindowExW(0, wide("LISTBOX"), wide(""),
    WS_CHILD | WS_VISIBLE | WS_VSCROLL | WS_BORDER | LBS_NOTIFY | LBS_NOINTEGRALHEIGHT,
    0, 0, 480, 640, hwnd, ptrFrom(1), hInstance, NULL);
  send(list, WM_SETFONT, addrOf(gdi32.GetStockObject(DEFAULT_GUI_FONT)), 0);

  // Bulk load: reserve storage, no redraws while adding.
  send(list, LB_INITSTORAGE, lines.length, total * 2);
  send(list, WM_SETREDRAW, 0, 0);
  for (let i = 0; i < lines.length; i++) user32Buf.SendMessageW(list, LB_ADDSTRING, 0n, text.subarray(starts[i]));
  send(list, WM_SETREDRAW, 1, 0);
  send(list, LB_SETCURSEL, lines.length >> 1, 0); // selects and scrolls into view

  user32.ShowWindow(hwnd, SW_SHOW);
  user32.UpdateWindow(hwnd);
  user32.UpdateWindow(list); // returns after the listbox's WM_PAINT
  pumpMessages();

  const count = send(list, LB_GETCOUNT, 0, 0);
  report({
    count,
    first: itemText(list, 0),
    last: itemText(list, count - 1),
    selected: itemText(list, send(list, LB_GETCURSEL, 0, 0)),
  });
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

// ---- macOS: AppKit NSTableView through the Objective-C runtime --------------------------------
const LIBOBJC = "/usr/lib/libobjc.A.dylib";

/** objc_msgSend cast to (id, SEL, ...args) -> ret, as a C caller would cast it. */
function msgSend<const A extends readonly CType[], const R extends CType>(args: A, ret: R): Bound<readonly [readonly ["ptr", "ptr", ...A], R]> {
  const sig = [["ptr", "ptr", ...args], ret] as const;
  return bind(LIBOBJC, { objc_msgSend: sig }).objc_msgSend;
}

function appkit(lines: string[], report: (r: ListResult) => void): void {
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
  const sendPtrInt = msgSend(["ptr", "i64"], "ptr");
  const sendIntInt = msgSend(["i64", "i64"], "ptr");
  const send4Ptr = msgSend(["ptr", "ptr", "ptr", "ptr"], "ptr");
  const getInt = msgSend([], "i64");

  const cls = (name: string): Ptr => objc.objc_getClass(utf8z(name));
  const sel = (name: string): Ptr => objc.sel_registerName(utf8z(name));
  const NSString = cls("NSString"), stringWithUTF8String = sel("stringWithUTF8String:");
  const nsString = (s: string): Ptr => sendBuf(NSString, stringWithUTF8String, utf8z(s));
  const jsString = (nsstr: Ptr): string => readCString(send(nsstr, sel("UTF8String")));
  const alloc = (name: string): Ptr => send(cls(name), sel("alloc"));
  const NS_TITLED_CLOSABLE_MINI_RESIZE = 15n, NS_BACKING_STORE_BUFFERED = 2n, NS_ACTIVATION_POLICY_REGULAR = 0n;
  const NS_VIEW_WIDTH_HEIGHT_SIZABLE = 18n;

  const pool = send(alloc("NSAutoreleasePool"), sel("init"));
  const app = send(cls("NSApplication"), sel("sharedApplication"));
  sendInt(app, sel("setActivationPolicy:"), NS_ACTIVATION_POLICY_REGULAR);
  // NSRect arguments are four doubles, passed in floating-point registers like four doubles.
  const win = sendRectStyle(alloc("NSWindow"), sel("initWithContentRect:styleMask:backing:defer:"),
    200, 100, 480, 640, NS_TITLED_CLOSABLE_MINI_RESIZE, NS_BACKING_STORE_BUFFERED, 0);
  sendPtr(win, sel("setTitle:"), nsString("Bench List"));

  // The items: an NSMutableArray of NSStrings, presented by an NSArrayController.
  const items = sendInt(cls("NSMutableArray"), sel("arrayWithCapacity:"), BigInt(lines.length));
  const addObject = sel("addObject:");
  for (const line of lines) sendPtr(items, addObject, nsString(line));
  const controller = sendPtr(alloc("NSArrayController"), sel("initWithContent:"), items);

  const table = sendRect(alloc("NSTableView"), sel("initWithFrame:"), 0, 0, 480, 640);
  const column = sendPtr(alloc("NSTableColumn"), sel("initWithIdentifier:"), nsString("item"));
  sendDouble(column, sel("setWidth:"), 460);
  sendPtr(table, sel("addTableColumn:"), column);
  sendPtr(table, sel("setHeaderView:"), NULL);
  send4Ptr(column, sel("bind:toObject:withKeyPath:options:"), nsString("value"), controller, nsString("arrangedObjects.self"), NULL);

  const scroll = sendRect(alloc("NSScrollView"), sel("initWithFrame:"), 0, 0, 480, 640);
  sendInt(scroll, sel("setHasVerticalScroller:"), 1n);
  sendInt(scroll, sel("setAutoresizingMask:"), NS_VIEW_WIDTH_HEIGHT_SIZABLE);
  sendPtr(scroll, sel("setDocumentView:"), table);
  sendPtr(win, sel("setContentView:"), scroll);
  sendPtr(win, sel("makeKeyAndOrderFront:"), NULL);

  const mid = BigInt(lines.length >> 1);
  sendPtrInt(table, sel("selectRowIndexes:byExtendingSelection:"), sendInt(cls("NSIndexSet"), sel("indexSetWithIndex:"), mid), 0n);
  sendInt(table, sel("scrollRowToVisible:"), mid);
  send(win, sel("display")); // draws the window and the visible rows now
  send(win, sel("displayIfNeeded"));

  const count = Number(getInt(table, sel("numberOfRows")));
  const preparedCell = sel("preparedCellAtColumn:row:"), stringValue = sel("stringValue");
  const rowText = (row: number): string => jsString(send(sendIntInt(table, preparedCell, 0n, BigInt(row)), stringValue));
  report({ count, first: rowText(0), last: rowText(count - 1), selected: rowText(Number(getInt(table, sel("selectedRow")))) });
  if (holdMs > 0) { // screenshots only: run the run loop until the date
    const until = sendDouble(cls("NSDate"), sel("dateWithTimeIntervalSinceNow:"), holdMs / 1000);
    sendPtr(send(cls("NSRunLoop"), sel("currentRunLoop")), sel("runUntilDate:"), until);
  }
  send(win, sel("close"));
  send(pool, sel("drain"));
}

const backends: Partial<Record<string, (lines: string[], report: (r: ListResult) => void) => void>> = { win32, darwin: appkit };
const backend = backends[process.platform];
if (backend === undefined) throw new Error(`no list control backend for ${process.platform}`);
const lines: string[] = readFileSync(process.argv[2], "latin1").split("\n").map((s) => (s.endsWith("\r") ? s.slice(0, -1) : s));
if (lines.at(-1) === "") lines.pop();
// A synchronous write: stdout is complete before a (blocking) screenshot hold.
backend(lines, (r) => writeSync(1, `items=${r.count}\nfirst=${r.first}\nlast=${r.last}\nselected=${r.selected}\n`));
