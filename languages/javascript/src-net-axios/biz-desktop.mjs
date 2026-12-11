// Task: biz-desktop - customer records desktop client: load customers from the records server,
// show them in a list and an edit form, validate and save two edits, read the widgets back.
// Third-party variant: axios 1.22.0 (npm, MIT, 26 packages with its dependencies) is the HTTP
// client for customer A instead of fetch. Everything else (GUI, raw socket, JSON) is the
// standard-library source unchanged.
//
// GUI (tier 3, the OS toolkit through the runtime's built-in FFI, as in ui-window and ui-list:
// node:ffi with --experimental-ffi, Deno.dlopen with --allow-ffi, bun:ffi). Each backend offers
// the same small widget interface (list items, form fields, id label, title) to the program:
//   - Windows, Win32 user32: a LISTBOX (bulk-filled with LB_INITSTORAGE + LB_ADDSTRING while
//     WM_SETREDRAW is off; an item is renamed by delete + insert at its index), a STATIC id
//     label, four single-line EDIT controls (ES_AUTOHSCROLL, so long text is kept whole), an
//     auto check box, a multi-line EDIT for the notes ("\r\n" line breaks inside: "\n" is
//     converted on the way in and back on the way out) and a Save button. Values go in with
//     SetWindowTextW / BM_SETCHECK and come back with GetWindowTextW / BM_GETCHECK.
//   - macOS, AppKit through objc_msgSend: an NSTableView whose column is bound to an
//     NSArrayController (renaming = remove + insert at the arranged index), NSTextFields, an
//     NSButton check box, an NSTextView in an NSScrollView for the notes and a Save button.
//   - Linux: not supported. Xlib, the only windowing library reachable through FFI without a
//     third-party toolkit, has no list or text-entry controls (as in ui-list).
// The save step is what the Save button would run, called directly (as a UI test driver would),
// so no input events are synthesised; no callback into JavaScript is needed.
//
// HTTP: customer A uses an axios instance (baseURL = the records server) for GET /customers, whose
// JSON body axios parses, and for the PUT, whose body is an object literal with its keys in
// contract order that axios serialises with JSON.stringify and sends with Content-Type
// application/json and a Content-Length. In Node.js (and Deno's and Bun's Node compatibility)
// axios uses its node:http adapter. Customer B is loaded and saved with hand-written HTTP/1.1
// requests over node:net TCP sockets, as in the standard-library source; its PUT body is the
// same object, serialised with JSON.stringify and sent as UTF-8 bytes.
// BENCH_HOLD_MS keeps the window up for screenshots (see the end).

import { Buffer } from "node:buffer";
import { readFileSync, writeSync } from "node:fs";
import { connect } from "node:net";
import process from "node:process";
import axios from "axios";

// ---- data, validation, HTTP ---------------------------------------------------------------------
/** Number of Unicode code points (a surrogate pair counts once). */
function codePoints(s) {
  let n = 0;
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    if (c < 0xdc00 || c > 0xdfff || i === 0 || (s.charCodeAt(i - 1) & 0xfc00) !== 0xd800) n++;
  }
  return n;
}

/** The shared rules of biz-desktop and biz-web; returns the failing fields in order. */
function validate(v) {
  const errors = [];
  const len = codePoints(v.name);
  if (len < 1 || len > 100) errors.push("name");
  const at = v.email.indexOf("@");
  const domain = v.email.slice(at + 1);
  if (at < 1 || v.email.indexOf("@", at + 1) >= 0 || !domain.slice(1, -1).includes(".")) errors.push("email");
  if (!/^[0-9]{1,7}$/.test(v.credit_limit) || Number(v.credit_limit) > 1000000) errors.push("credit_limit");
  return errors;
}

/** The PUT record: the seven fields in contract order, credit_limit as a JSON integer. */
const record = (id, v) => ({
  id, name: v.name, email: v.email, phone: v.phone, credit_limit: Number(v.credit_limit), active: v.active, notes: v.notes,
});
/** The same record as UTF-8 JSON bytes, for the hand-written request. */
const putBody = (id, v) => new TextEncoder().encode(JSON.stringify(record(id, v)));

/** One hand-written HTTP/1.1 exchange on a new TCP connection: resolves to { status, body }. */
function rawRequest(port, method, path, body = null) {
  return new Promise((resolve, reject) => {
    const head = `${method} ${path} HTTP/1.1\r\nHost: 127.0.0.1:${port}\r\n` +
      (body === null ? "" : `Content-Type: application/json\r\nContent-Length: ${body.length}\r\n`) +
      "Connection: close\r\n\r\n";
    const chunks = [];
    const sock = connect(port, "127.0.0.1", () => {
      sock.write(head);
      if (body !== null) sock.write(body);
    });
    sock.on("data", (c) => chunks.push(c));
    sock.on("error", reject);
    sock.on("end", () => {
      const data = Buffer.concat(chunks);
      const end = data.indexOf("\r\n\r\n");
      if (end < 0) return reject(new Error(`${method} ${path}: no response header`));
      const lines = data.toString("latin1", 0, end).split("\r\n");
      const status = Number(lines[0].split(" ")[1]);
      let length = data.length - end - 4; // until the server closes, unless Content-Length says
      for (const line of lines.slice(1)) {
        const colon = line.indexOf(":");
        if (line.slice(0, colon).trim().toLowerCase() === "content-length") length = Number(line.slice(colon + 1).trim());
      }
      resolve({ status, body: data.subarray(end + 4, end + 4 + length).toString("utf8") });
    });
  });
}

const esc = (s) => s.replaceAll("\\", "\\\\").replaceAll("\n", "\\n").replaceAll("\t", "\\t");

// ---- a minimal portable FFI layer (as in ui-window) -------------------------------------------
const rt = globalThis.Deno ? "deno" : globalThis.Bun ? "bun" : "node";
const ffi = rt === "node" ? await import("node:ffi") : rt === "bun" ? await import("bun:ffi") : null;
const TYPES = {
  node: { i32: "int32", u32: "uint32", u16: "uint16", i64: "int64", u64: "uint64", f64: "double", ptr: "pointer", buf: "buffer", void: "void" },
  deno: { i32: "i32", u32: "u32", u16: "u16", i64: "i64", u64: "u64", f64: "f64", ptr: "pointer", buf: "buffer", void: "void" },
  bun: { i32: "i32", u32: "u32", u16: "u16", i64: "i64", u64: "u64", f64: "f64", ptr: "ptr", buf: "ptr", void: "void" },
}[rt];

/** Binds the C functions `sigs` = { name: [[argTypes], resultType] } exported by `lib`. */
function bind(lib, sigs) {
  const defs = {};
  for (const [name, [args, ret]] of Object.entries(sigs)) {
    const a = args.map((t) => TYPES[t]), r = TYPES[ret];
    defs[name] = rt === "node" ? { arguments: a, return: r } : rt === "deno" ? { parameters: a, result: r } : { args: a, returns: r };
  }
  if (rt === "node") return ffi.dlopen(lib, defs).functions;
  if (rt === "deno") return Deno.dlopen(lib, defs).symbols;
  return ffi.dlopen(lib, defs).symbols;
}

const NULL = rt === "node" ? 0n : null;
const ptrFrom = (n) => (rt === "node" ? BigInt(n) : rt === "deno" ? Deno.UnsafePointer.create(BigInt(n)) : Number(n));
const addrOf = (p) => (rt === "node" ? p : rt === "deno" ? Deno.UnsafePointer.value(p) : BigInt(p ?? 0));
const addrOfBuf = (b) =>
  rt === "node" ? ffi.getRawPointer(b) : rt === "deno" ? Deno.UnsafePointer.value(Deno.UnsafePointer.of(b)) : BigInt(ffi.ptr(b));
const readCString = (p) => (rt === "node" ? ffi.toString(p) : rt === "deno" ? Deno.UnsafePointerView.getCString(p) : String(new ffi.CString(p)));
/** NUL-terminated UTF-16 and UTF-8 copies of a string (explicit ArrayBuffers: off the GC heap). */
function wide(s) {
  const w = new Uint16Array(new ArrayBuffer(2 * (s.length + 1)));
  for (let i = 0; i < s.length; i++) w[i] = s.charCodeAt(i);
  return w;
}
const utf8z = (s) => new TextEncoder().encode(`${s}\0`);
/** A UTF-16 buffer filled by Win32 back to a string (fromCharCode in slices: long texts). */
function fromWide(buf, len) {
  let s = "";
  for (let i = 0; i < len; i += 4096) s += String.fromCharCode(...buf.subarray(i, Math.min(len, i + 4096)));
  return s;
}

// ---- Windows: Win32 controls -----------------------------------------------------------------------
function win32() {
  const kernel32 = bind("kernel32.dll", { GetModuleHandleW: [["buf"], "ptr"], GetProcAddress: [["ptr", "buf"], "ptr"] });
  const kernel32Null = bind("kernel32.dll", { GetModuleHandleW: [["ptr"], "ptr"] });
  const user32 = bind("user32.dll", {
    RegisterClassExW: [["buf"], "u16"],
    UnregisterClassW: [["buf", "ptr"], "i32"],
    AdjustWindowRectEx: [["buf", "u32", "i32", "u32"], "i32"],
    CreateWindowExW: [["u32", "buf", "buf", "u32", "i32", "i32", "i32", "i32", "ptr", "ptr", "ptr", "ptr"], "ptr"],
    DestroyWindow: [["ptr"], "i32"],
    ShowWindow: [["ptr", "i32"], "i32"],
    UpdateWindow: [["ptr"], "i32"],
    RedrawWindow: [["ptr", "ptr", "ptr", "u32"], "i32"],
    SendMessageW: [["ptr", "u32", "i64", "i64"], "i64"],
    SetWindowTextW: [["ptr", "buf"], "i32"],
    GetWindowTextLengthW: [["ptr"], "i32"],
    GetWindowTextW: [["ptr", "buf", "i32"], "i32"],
    PeekMessageW: [["buf", "ptr", "u32", "u32", "u32"], "i32"],
    GetMessageW: [["buf", "ptr", "u32", "u32"], "i32"],
    TranslateMessage: [["buf"], "i32"],
    DispatchMessageW: [["buf"], "i64"],
    SetTimer: [["ptr", "u64", "u32", "ptr"], "u64"],
    KillTimer: [["ptr", "u64"], "i32"],
    LoadCursorW: [["ptr", "ptr"], "ptr"],
  });
  // The same function once more, with LPARAM declared as a buffer (for strings in and out).
  const user32Buf = bind("user32.dll", { SendMessageW: [["ptr", "u32", "i64", "buf"], "i64"] });
  const gdi32 = bind("gdi32.dll", { GetStockObject: [["i32"], "ptr"] });

  const WS_OVERLAPPEDWINDOW = 0x00cf0000, WS_CHILD = 0x40000000, WS_VISIBLE = 0x10000000, WS_BORDER = 0x00800000;
  const WS_VSCROLL = 0x00200000, WS_TABSTOP = 0x00010000, ES_MULTILINE = 0x4, ES_AUTOVSCROLL = 0x40, ES_AUTOHSCROLL = 0x80;
  const ES_WANTRETURN = 0x1000, BS_PUSHBUTTON = 0, BS_AUTOCHECKBOX = 3, LBS_NOTIFY = 1, LBS_NOINTEGRALHEIGHT = 0x100;
  const CW_USEDEFAULT = -0x80000000, SW_SHOW = 5, PM_REMOVE = 1, IDC_ARROW = 32512, COLOR_BTNFACE = 15, DEFAULT_GUI_FONT = 17;
  const WM_SETFONT = 0x30, WM_SETREDRAW = 0x0b, WM_TIMER = 0x113, BM_GETCHECK = 0xf0, BM_SETCHECK = 0xf1;
  const LB_ADDSTRING = 0x180, LB_INSERTSTRING = 0x181, LB_DELETESTRING = 0x182, LB_SETCURSEL = 0x186;
  const LB_GETTEXT = 0x189, LB_GETTEXTLEN = 0x18a, LB_GETCOUNT = 0x18b, LB_INITSTORAGE = 0x1a8;
  const RDW_INVALIDATE = 0x1, RDW_ALLCHILDREN = 0x80, RDW_UPDATENOW = 0x100;

  const msg = new Uint8Array(48); // MSG
  function pumpMessages() {
    while (user32.PeekMessageW(msg, NULL, 0, 0, PM_REMOVE) !== 0) {
      user32.TranslateMessage(msg);
      user32.DispatchMessageW(msg);
    }
  }
  const send = (hwnd, m, wParam, lParam) => Number(user32.SendMessageW(hwnd, m, BigInt(wParam), BigInt(lParam)));
  function getText(hwnd) {
    const len = user32.GetWindowTextLengthW(hwnd);
    const buf = new Uint16Array(len + 1);
    return fromWide(buf, user32.GetWindowTextW(hwnd, buf, len + 1));
  }
  const setText = (hwnd, s) => user32.SetWindowTextW(hwnd, wide(s));

  const hInstance = kernel32Null.GetModuleHandleW(NULL);
  const className = wide("BenchCustomers");
  const defWindowProc = kernel32.GetProcAddress(kernel32.GetModuleHandleW(wide("user32.dll")), utf8z("DefWindowProcW"));
  const wc = new DataView(new ArrayBuffer(80)); // WNDCLASSEXW, x64 layout (see ui-window)
  wc.setUint32(0, 80, true);
  wc.setBigUint64(8, addrOf(defWindowProc), true);
  wc.setBigUint64(24, addrOf(hInstance), true);
  wc.setBigUint64(40, addrOf(user32.LoadCursorW(NULL, ptrFrom(IDC_ARROW))), true);
  wc.setBigUint64(48, BigInt(COLOR_BTNFACE + 1), true);
  wc.setBigUint64(64, addrOfBuf(className), true);
  if (user32.RegisterClassExW(new Uint8Array(wc.buffer)) === 0) throw new Error("RegisterClassExW failed");

  const rect = new Int32Array([0, 0, 800, 600]);
  user32.AdjustWindowRectEx(rect, WS_OVERLAPPEDWINDOW, 0, 0);
  const hwnd = user32.CreateWindowExW(0, className, wide("Customers"), WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
    rect[2] - rect[0], rect[3] - rect[1], NULL, NULL, hInstance, NULL);
  if (!hwnd) throw new Error("CreateWindowExW failed");
  const font = addrOf(gdi32.GetStockObject(DEFAULT_GUI_FONT));
  let nextId = 1;
  function child(cls, text, style, x, y, w, h) {
    const c = user32.CreateWindowExW(0, wide(cls), wide(text), WS_CHILD | WS_VISIBLE | style, x, y, w, h, hwnd, ptrFrom(nextId++), hInstance, NULL);
    if (!c) throw new Error(`CreateWindowExW ${cls} failed`);
    send(c, WM_SETFONT, font, 0);
    return c;
  }
  const list = child("LISTBOX", "", WS_BORDER | WS_VSCROLL | LBS_NOTIFY | LBS_NOINTEGRALHEIGHT, 10, 10, 300, 580);
  ["Id", "Name", "Email", "Phone", "Credit limit", "Notes"].forEach((t, i) => child("STATIC", t, 0, 330, 14 + i * 36, 100, 20));
  const idLabel = child("STATIC", "", 0, 440, 14, 200, 20);
  const edit = WS_BORDER | WS_TABSTOP | ES_AUTOHSCROLL;
  const fields = {
    name: child("EDIT", "", edit, 440, 46, 340, 24),
    email: child("EDIT", "", edit, 440, 82, 340, 24),
    phone: child("EDIT", "", edit, 440, 118, 340, 24),
    credit_limit: child("EDIT", "", edit, 440, 154, 340, 24),
    notes: child("EDIT", "", WS_BORDER | WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN, 440, 190, 340, 200),
  };
  const active = child("BUTTON", "Active", WS_TABSTOP | BS_AUTOCHECKBOX, 440, 400, 200, 24);
  child("BUTTON", "Save", WS_TABSTOP | BS_PUSHBUTTON, 440, 440, 100, 32);

  return {
    fillList(items) { // the bulk-load way: reserve storage, no redraws while adding
      send(list, WM_SETREDRAW, 0, 0);
      send(list, LB_INITSTORAGE, items.length, items.reduce((n, s) => n + 2 * (s.length + 1), 0));
      for (const s of items) user32Buf.SendMessageW(list, LB_ADDSTRING, 0n, wide(s));
      send(list, WM_SETREDRAW, 1, 0);
    },
    show() { // UpdateWindow / RedrawWindow(RDW_UPDATENOW) return after WM_PAINT has been handled
      user32.ShowWindow(hwnd, SW_SHOW);
      user32.UpdateWindow(hwnd);
      user32.RedrawWindow(hwnd, NULL, NULL, RDW_INVALIDATE | RDW_UPDATENOW | RDW_ALLCHILDREN);
      pumpMessages();
    },
    select: (index) => send(list, LB_SETCURSEL, index, 0),
    count: () => send(list, LB_GETCOUNT, 0, 0),
    itemText(index) {
      const buf = new Uint16Array(send(list, LB_GETTEXTLEN, index, 0) + 1);
      return fromWide(buf, Number(user32Buf.SendMessageW(list, LB_GETTEXT, BigInt(index), buf)));
    },
    setItemText(index, s) { // a list box has no "set text": delete + insert at the index
      send(list, LB_DELETESTRING, index, 0);
      user32Buf.SendMessageW(list, LB_INSERTSTRING, BigInt(index), wide(s));
      send(list, LB_SETCURSEL, index, 0);
    },
    setId: (s) => setText(idLabel, s),
    getId: () => getText(idLabel),
    set(field, value) {
      if (field === "active") send(active, BM_SETCHECK, value ? 1 : 0, 0);
      else if (field === "notes") setText(fields.notes, value.replaceAll("\n", "\r\n"));
      else setText(fields[field], value);
    },
    get(field) {
      if (field === "active") return send(active, BM_GETCHECK, 0, 0) === 1;
      if (field === "notes") return getText(fields.notes).replaceAll("\r\n", "\n");
      return getText(fields[field]);
    },
    title: () => getText(hwnd),
    refresh: pumpMessages,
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
      user32.DestroyWindow(hwnd); // also destroys the child controls
      pumpMessages();
      user32.UnregisterClassW(className, hInstance);
    },
  };
}

// ---- macOS: AppKit through the Objective-C runtime -------------------------------------------------
function appkit() {
  const LIBOBJC = "/usr/lib/libobjc.A.dylib";
  bind("/System/Library/Frameworks/AppKit.framework/AppKit", { NSApplicationLoad: [[], "i32"] });
  const objc = bind(LIBOBJC, { objc_getClass: [["buf"], "ptr"], sel_registerName: [["buf"], "ptr"] });
  /** objc_msgSend cast to (id, SEL, ...args) -> ret, as a C caller would cast it. */
  const msgSend = (args, ret) => bind(LIBOBJC, { objc_msgSend: [["ptr", "ptr", ...args], ret] }).objc_msgSend;
  const send = msgSend([], "ptr");
  const sendPtr = msgSend(["ptr"], "ptr");
  const sendBuf = msgSend(["buf"], "ptr");
  const sendInt = msgSend(["i64"], "ptr");
  const sendDouble = msgSend(["f64"], "ptr");
  const sendRect = msgSend(["f64", "f64", "f64", "f64"], "ptr");
  const sendRectStyle = msgSend(["f64", "f64", "f64", "f64", "i64", "i64", "i32"], "ptr");
  const sendPtrInt = msgSend(["ptr", "i64"], "ptr");
  const sendIntInt = msgSend(["i64", "i64"], "ptr");
  const send3Ptr = msgSend(["ptr", "ptr", "ptr"], "ptr");
  const send4Ptr = msgSend(["ptr", "ptr", "ptr", "ptr"], "ptr");
  const getInt = msgSend([], "i64");
  const cls = (name) => objc.objc_getClass(utf8z(name));
  const sel = (name) => objc.sel_registerName(utf8z(name));
  const nsString = (s) => sendBuf(cls("NSString"), sel("stringWithUTF8String:"), utf8z(s));
  const jsString = (nsstr) => readCString(send(nsstr, sel("UTF8String")));
  const alloc = (name) => send(cls(name), sel("alloc"));
  const NS_TITLED_CLOSABLE_MINI_RESIZE = 15n, NS_BACKING_STORE_BUFFERED = 2n, NS_ACTIVATION_POLICY_REGULAR = 0n;

  const pool = send(alloc("NSAutoreleasePool"), sel("init"));
  const app = send(cls("NSApplication"), sel("sharedApplication"));
  sendInt(app, sel("setActivationPolicy:"), NS_ACTIVATION_POLICY_REGULAR);
  // AppKit's y axis points up: y = 600 - top - height for a layout written top-down.
  const win = sendRectStyle(alloc("NSWindow"), sel("initWithContentRect:styleMask:backing:defer:"),
    100, 100, 800, 600, NS_TITLED_CLOSABLE_MINI_RESIZE, NS_BACKING_STORE_BUFFERED, 0);
  sendPtr(win, sel("setTitle:"), nsString("Customers"));
  const content = send(win, sel("contentView"));
  const place = (view, x, top, w, h) => {
    sendRect(view, sel("setFrame:"), x, 600 - top - h, w, h);
    sendPtr(content, sel("addSubview:"), view);
    return view;
  };

  // The list: an NSTableView whose only column is bound to an NSArrayController's strings.
  const controller = sendPtr(alloc("NSArrayController"), sel("initWithContent:"), send(cls("NSMutableArray"), sel("array")));
  const table = sendRect(alloc("NSTableView"), sel("initWithFrame:"), 0, 0, 300, 580);
  const column = sendPtr(alloc("NSTableColumn"), sel("initWithIdentifier:"), nsString("item"));
  sendDouble(column, sel("setWidth:"), 280);
  sendPtr(table, sel("addTableColumn:"), column);
  sendPtr(table, sel("setHeaderView:"), NULL);
  send4Ptr(column, sel("bind:toObject:withKeyPath:options:"), nsString("value"), controller, nsString("arrangedObjects.self"), NULL);
  const scroll = sendRect(alloc("NSScrollView"), sel("initWithFrame:"), 0, 0, 300, 580);
  sendInt(scroll, sel("setHasVerticalScroller:"), 1n);
  sendPtr(scroll, sel("setDocumentView:"), table);
  place(scroll, 10, 10, 300, 580);

  ["Id", "Name", "Email", "Phone", "Credit limit", "Notes"].forEach((t, i) =>
    place(sendPtr(cls("NSTextField"), sel("labelWithString:"), nsString(t)), 330, 14 + i * 36, 100, 20));
  const idLabel = place(sendPtr(cls("NSTextField"), sel("labelWithString:"), nsString("")), 440, 14, 200, 20);
  const textField = (top) => place(sendRect(alloc("NSTextField"), sel("initWithFrame:"), 0, 0, 340, 24), 440, top, 340, 24);
  const fields = { name: textField(46), email: textField(82), phone: textField(118), credit_limit: textField(154) };
  const notesScroll = sendRect(alloc("NSScrollView"), sel("initWithFrame:"), 0, 0, 340, 200);
  const notes = sendRect(alloc("NSTextView"), sel("initWithFrame:"), 0, 0, 340, 200);
  sendInt(notesScroll, sel("setHasVerticalScroller:"), 1n);
  sendPtr(notesScroll, sel("setDocumentView:"), notes);
  place(notesScroll, 440, 190, 340, 200);
  const active = place(send3Ptr(cls("NSButton"), sel("checkboxWithTitle:target:action:"), nsString("Active"), NULL, NULL), 440, 400, 200, 24);
  place(send3Ptr(cls("NSButton"), sel("buttonWithTitle:target:action:"), nsString("Save"), NULL, NULL), 440, 440, 100, 32);

  const preparedCell = sel("preparedCellAtColumn:row:"), stringValue = sel("stringValue");
  const display = () => {
    send(win, sel("display"));
    send(win, sel("displayIfNeeded"));
  };
  return {
    fillList(items) {
      const array = sendInt(cls("NSMutableArray"), sel("arrayWithCapacity:"), BigInt(items.length));
      for (const s of items) sendPtr(array, sel("addObject:"), nsString(s));
      sendPtr(controller, sel("setContent:"), array);
    },
    show() {
      sendPtr(win, sel("makeKeyAndOrderFront:"), NULL);
      display(); // draws the window and its views now
    },
    select(index) {
      sendPtrInt(table, sel("selectRowIndexes:byExtendingSelection:"), sendInt(cls("NSIndexSet"), sel("indexSetWithIndex:"), BigInt(index)), 0n);
      sendInt(table, sel("scrollRowToVisible:"), BigInt(index));
    },
    count: () => Number(getInt(table, sel("numberOfRows"))),
    itemText: (index) => jsString(send(sendIntInt(table, preparedCell, 0n, BigInt(index)), stringValue)),
    setItemText(index, s) { // through the controller, so the bound table sees the change
      sendInt(controller, sel("removeObjectAtArrangedObjectIndex:"), BigInt(index));
      sendPtrInt(controller, sel("insertObject:atArrangedObjectIndex:"), nsString(s), BigInt(index));
      this.select(index);
    },
    setId: (s) => sendPtr(idLabel, sel("setStringValue:"), nsString(s)),
    getId: () => jsString(send(idLabel, stringValue)),
    set(field, value) {
      if (field === "active") sendInt(active, sel("setState:"), value ? 1n : 0n);
      else if (field === "notes") sendPtr(notes, sel("setString:"), nsString(value));
      else sendPtr(fields[field], sel("setStringValue:"), nsString(value));
    },
    get(field) {
      if (field === "active") return getInt(active, sel("state")) === 1n;
      if (field === "notes") return jsString(send(notes, sel("string")));
      return jsString(send(fields[field], stringValue));
    },
    title: () => jsString(send(win, sel("title"))),
    refresh: display,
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

// ---- the program --------------------------------------------------------------------------------
const FIELDS = ["name", "email", "phone", "credit_limit", "active", "notes"];
const port = Number(process.argv[2]);
const edits = JSON.parse(readFileSync(process.argv[3], "utf8"));
const http = axios.create({ baseURL: `http://127.0.0.1:${port}` });

const backend = { win32, darwin: appkit }[process.platform];
if (backend === undefined) throw new Error(`no GUI toolkit for ${process.platform} (see the header comment)`);

// 1. Load with the HTTP client API.
const listResponse = await http.get("/customers"); // axios rejects a non-2xx status
const customers = listResponse.data.customers;

// 2. The window.
const ui = backend();
ui.fillList(customers.map((c) => `${c.id} ${c.name}`));
ui.show();

const fill = (c) => {
  ui.setId(String(c.id));
  for (const f of FIELDS) ui.set(f, f === "credit_limit" ? String(c.credit_limit) : c[f]);
};
const setFields = (values) => {
  for (const [f, v] of Object.entries(values)) ui.set(f, v);
};
const readForm = () => Object.fromEntries(FIELDS.map((f) => [f, ui.get(f)]));

// 3. Customer A over the HTTP client API.
const a = edits.a.id;
ui.select(a - 1);
fill(customers[a - 1]);
setFields(edits.a.invalid);
const aErrors = validate(readForm());
if (aErrors.length === 0) throw new Error("customer A: the invalid edit passed validation");
setFields(edits.a.valid);
const va = readForm();
if (validate(va).length > 0) throw new Error(`customer A: valid edit rejected: ${validate(va)}`);
const putA = await http.put(`/customers/${a}`, record(a, va));
ui.setItemText(a - 1, `${a} ${va.name}`);

// 4. Customer B over hand-written HTTP/1.1 on raw sockets.
const b = edits.b.id;
ui.select(b - 1);
const got = await rawRequest(port, "GET", `/customers/${b}`);
if (got.status !== 200) throw new Error(`GET /customers/${b}: status ${got.status}`);
fill(JSON.parse(got.body));
setFields(edits.b.valid);
const vb = readForm();
if (validate(vb).length > 0) throw new Error(`customer B: valid edit rejected: ${validate(vb)}`);
const putB = await rawRequest(port, "PUT", `/customers/${b}`, putBody(b, vb));
ui.setItemText(b - 1, `${b} ${vb.name}`);
ui.refresh();

// 5. Read everything back from the widgets (a synchronous write: complete before the hold).
const form = readForm();
const out = [
  `window=${ui.title()}`,
  `customers=${ui.count()}`,
  `a.id=${a}`,
  `a.errors=${aErrors.join(",")}`,
  `a.status=${putA.status}`,
  `b.id=${b}`,
  `b.status=${putB.status}`,
  `list.a=${ui.itemText(a - 1)}`,
  `list.b=${ui.itemText(b - 1)}`,
  `form.id=${ui.getId()}`,
  ...FIELDS.map((f) => `form.${f}=${form[f]}`),
];
writeSync(1, out.map((line) => `${esc(line)}\n`).join(""));

// Screenshots only: with BENCH_HOLD_MS set, keep the window up (event loop running) after printing.
const holdMs = Number(process.env.BENCH_HOLD_MS || 0);
if (holdMs > 0) ui.hold(holdMs);
ui.close();
process.exit(0); // the HTTP agent may keep an idle keep-alive connection open
