//! Task: ui-list - fill the platform's standard list control with every line of a file, select and
//! show the middle item, wait for the paint, read the control back and exit.
//!
//! Approach (GUI tier 3): Rust's standard library has no GUI and every Rust GUI toolkit is a
//! crate, so the OS API is declared by hand, as in ui-window.
//!
//! * Windows: a Win32 LISTBOX (user32, `extern "system"`). The items are added the normal Win32
//!   way for a bulk load: LB_INITSTORAGE to pre-allocate, WM_SETREDRAW off, LB_ADDSTRING in a
//!   loop, WM_SETREDRAW on. LB_SETCURSEL selects index N/2 and scrolls it into view. After
//!   ShowWindow + UpdateWindow (and RedrawWindow with RDW_UPDATENOW|RDW_ALLCHILDREN for the list
//!   itself) the count, texts and selection are read back with LB_GETCOUNT, LB_GETTEXTLEN /
//!   LB_GETTEXT and LB_GETCURSEL.
//! * macOS: an AppKit NSTableView in an NSScrollView through the Objective-C runtime (libobjc).
//!   A data source is NSTableView's standard way to show a long list, so a small class is built at
//!   run time (objc_allocateClassPair + class_addMethod) whose two methods are Rust `extern "C"`
//!   functions answering from the lines in memory. `display` + `displayIfNeeded` draw the window;
//!   `numberOfRows`, `selectedRow` and `preparedCellAtColumn:row:` read the table back.
//! * Linux: not supported. Xlib has no list control (or any widget); a list box would need Xt with
//!   Athena or Motif, which are separate libraries, or a hand-written widget, which the task forbids.
//!
//! Rust notes: on Windows one reusable UTF-16 buffer holds each line while it is sent (the list box
//! copies the string).

#[cfg(not(any(windows, target_os = "macos")))]
compile_error!("ui-list is implemented for Windows (Win32 LISTBOX) and macOS (NSTableView) only");

use std::io::{self, Write};

#[cfg(windows)]
mod gui {
    use std::ffi::c_void;
    use std::io;
    use std::ptr::null_mut;
    use std::sync::atomic::{AtomicBool, Ordering};

    type Hwnd = *mut c_void;

    #[repr(C)]
    struct WndClassExW {
        size: u32,
        style: u32,
        wnd_proc: extern "system" fn(Hwnd, u32, usize, isize) -> isize,
        cls_extra: i32,
        wnd_extra: i32,
        instance: *mut c_void,
        icon: *mut c_void,
        cursor: *mut c_void,
        background: *mut c_void,
        menu_name: *const u16,
        class_name: *const u16,
        icon_sm: *mut c_void,
    }

    #[repr(C)]
    struct Rect {
        left: i32,
        top: i32,
        right: i32,
        bottom: i32,
    }

    #[repr(C)]
    struct Msg {
        hwnd: Hwnd,
        message: u32,
        wparam: usize,
        lparam: isize,
        time: u32,
        pt: [i32; 2],
        private: u32,
    }

    #[link(name = "user32")]
    unsafe extern "system" {
        fn RegisterClassExW(wc: *const WndClassExW) -> u16;
        fn CreateWindowExW(ex_style: u32, class: *const u16, title: *const u16, style: u32, x: i32, y: i32, w: i32, h: i32,
                           parent: Hwnd, menu: *mut c_void, instance: *mut c_void, param: *mut c_void) -> Hwnd;
        fn DefWindowProcW(hwnd: Hwnd, msg: u32, wparam: usize, lparam: isize) -> isize;
        fn SendMessageW(hwnd: Hwnd, msg: u32, wparam: usize, lparam: isize) -> isize;
        fn ShowWindow(hwnd: Hwnd, cmd: i32) -> i32;
        fn UpdateWindow(hwnd: Hwnd) -> i32;
        fn RedrawWindow(hwnd: Hwnd, rect: *const Rect, region: *mut c_void, flags: u32) -> i32;
        fn DestroyWindow(hwnd: Hwnd) -> i32;
        fn PeekMessageW(msg: *mut Msg, hwnd: Hwnd, min: u32, max: u32, remove: u32) -> i32;
        fn GetMessageW(msg: *mut Msg, hwnd: Hwnd, min: u32, max: u32) -> i32;
        fn SetTimer(hwnd: Hwnd, id: usize, ms: u32, func: *const c_void) -> usize;
        fn KillTimer(hwnd: Hwnd, id: usize) -> i32;
        fn TranslateMessage(msg: *const Msg) -> i32;
        fn DispatchMessageW(msg: *const Msg) -> isize;
        fn LoadCursorW(instance: *mut c_void, name: *const u16) -> *mut c_void;
        fn AdjustWindowRect(rect: *mut Rect, style: u32, menu: i32) -> i32;
    }
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetModuleHandleW(name: *const u16) -> *mut c_void;
    }

    const WS_OVERLAPPEDWINDOW: u32 = 0x00CF_0000;
    const WS_CHILD: u32 = 0x4000_0000;
    const WS_VISIBLE: u32 = 0x1000_0000;
    const WS_VSCROLL: u32 = 0x0020_0000;
    const WS_BORDER: u32 = 0x0080_0000;
    const LBS_NOTIFY: u32 = 0x0001;
    const LBS_NOINTEGRALHEIGHT: u32 = 0x0100;
    const CW_USEDEFAULT: i32 = i32::MIN;
    const SW_SHOW: i32 = 5;
    const WM_PAINT: u32 = 0x000F;
    const WM_SETREDRAW: u32 = 0x000B;
    const WM_TIMER: u32 = 0x0113;
    const LB_ADDSTRING: u32 = 0x0180;
    const LB_SETCURSEL: u32 = 0x0186;
    const LB_GETCURSEL: u32 = 0x0188;
    const LB_GETTEXT: u32 = 0x0189;
    const LB_GETTEXTLEN: u32 = 0x018A;
    const LB_GETCOUNT: u32 = 0x018B;
    const LB_INITSTORAGE: u32 = 0x01A8;
    const PM_REMOVE: u32 = 1;
    const RDW_INVALIDATE: u32 = 0x0001;
    const RDW_ALLCHILDREN: u32 = 0x0080;
    const RDW_UPDATENOW: u32 = 0x0100;
    const IDC_ARROW: usize = 32512;
    const COLOR_WINDOW: usize = 5;

    static PAINTED: AtomicBool = AtomicBool::new(false);

    extern "system" fn wnd_proc(hwnd: Hwnd, msg: u32, wparam: usize, lparam: isize) -> isize {
        if msg == WM_PAINT {
            PAINTED.store(true, Ordering::Relaxed);
        }
        unsafe { DefWindowProcW(hwnd, msg, wparam, lparam) }
    }

    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(Some(0)).collect()
    }

    fn create(class: &str, text: &str, style: u32, x: i32, y: i32, w: i32, h: i32, parent: Hwnd, instance: *mut c_void) -> Result<Hwnd, String> {
        let (class, text) = (wide(class), wide(text));
        let hwnd = unsafe { CreateWindowExW(0, class.as_ptr(), text.as_ptr(), style, x, y, w, h, parent, null_mut(), instance, null_mut()) };
        if hwnd.is_null() { Err(format!("CreateWindowExW failed: {}", io::Error::last_os_error())) } else { Ok(hwnd) }
    }

    fn send(hwnd: Hwnd, msg: u32, wparam: usize, lparam: isize) -> isize {
        unsafe { SendMessageW(hwnd, msg, wparam, lparam) }
    }

    /// Reads item `i` back from the list box.
    fn item_text(list: Hwnd, i: usize) -> String {
        let len = send(list, LB_GETTEXTLEN, i, 0).max(0) as usize;
        let mut buf = vec![0u16; len + 1];
        let n = send(list, LB_GETTEXT, i, buf.as_mut_ptr() as isize).max(0) as usize;
        String::from_utf16_lossy(&buf[..n])
    }

    fn pump_messages() {
        let mut msg: Msg = unsafe { std::mem::zeroed() };
        while unsafe { PeekMessageW(&mut msg, null_mut(), 0, 0, PM_REMOVE) } != 0 {
            unsafe {
                TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
        }
    }

    pub fn run(path: &str) -> Result<(), String> {
        let text = std::fs::read_to_string(path).map_err(|e| e.to_string())?;
        let lines: Vec<&str> = text.lines().collect();

        let instance = unsafe { GetModuleHandleW(std::ptr::null()) };
        let class_name = wide("BenchListWindow");
        let wc = WndClassExW {
            size: size_of::<WndClassExW>() as u32,
            style: 0,
            wnd_proc,
            cls_extra: 0,
            wnd_extra: 0,
            instance,
            icon: null_mut(),
            cursor: unsafe { LoadCursorW(null_mut(), IDC_ARROW as *const u16) },
            background: (COLOR_WINDOW + 1) as *mut c_void,
            menu_name: std::ptr::null(),
            class_name: class_name.as_ptr(),
            icon_sm: null_mut(),
        };
        if unsafe { RegisterClassExW(&wc) } == 0 {
            return Err("RegisterClassExW failed".into());
        }
        let mut r = Rect { left: 0, top: 0, right: 480, bottom: 640 };
        unsafe { AdjustWindowRect(&mut r, WS_OVERLAPPEDWINDOW, 0) };
        let hwnd = create("BenchListWindow", "Bench List", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT, r.right - r.left, r.bottom - r.top, null_mut(), instance)?;
        let list = create("LISTBOX", "", WS_CHILD | WS_VISIBLE | WS_VSCROLL | WS_BORDER | LBS_NOTIFY | LBS_NOINTEGRALHEIGHT, 0, 0, 480, 640, hwnd, instance)?;

        // Bulk load: pre-allocate, turn redraw off, add every line, turn redraw back on.
        send(list, LB_INITSTORAGE, lines.len(), (text.len() * 2) as isize);
        send(list, WM_SETREDRAW, 0, 0);
        let mut buf: Vec<u16> = Vec::with_capacity(64);
        for line in &lines {
            buf.clear();
            buf.extend(line.encode_utf16());
            buf.push(0);
            send(list, LB_ADDSTRING, 0, buf.as_ptr() as isize);
        }
        send(list, WM_SETREDRAW, 1, 0);
        send(list, LB_SETCURSEL, lines.len() / 2, 0); // selects and scrolls the item into view

        unsafe {
            ShowWindow(hwnd, SW_SHOW);
            UpdateWindow(hwnd);
            RedrawWindow(hwnd, std::ptr::null(), null_mut(), RDW_INVALIDATE | RDW_UPDATENOW | RDW_ALLCHILDREN);
        }
        pump_messages();
        if !PAINTED.load(Ordering::Relaxed) {
            return Err("window was not painted".into());
        }

        let count = send(list, LB_GETCOUNT, 0, 0).max(0) as usize;
        let selected = send(list, LB_GETCURSEL, 0, 0).max(0) as usize;
        crate::report(&format!(
            "items={count}\nfirst={}\nlast={}\nselected={}\n",
            item_text(list, 0),
            item_text(list, count.saturating_sub(1)),
            item_text(list, selected)
        ));
        // Screenshots only (bench shots): keep the window up with the message loop running.
        if let Some(ms) = crate::hold_ms() {
            unsafe {
                SetTimer(hwnd, 1, ms, std::ptr::null());
                let mut msg: Msg = std::mem::zeroed();
                while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 && !(msg.message == WM_TIMER && msg.hwnd == hwnd) {
                    TranslateMessage(&msg);
                    DispatchMessageW(&msg);
                }
                KillTimer(hwnd, 1);
            }
        }
        unsafe { DestroyWindow(hwnd) };
        pump_messages();
        Ok(())
    }
}

/// Minimal Objective-C runtime access (libobjc ships with macOS): classes, selectors and a typed
/// `objc_msgSend`. Each call site states the method's real C signature, which arm64 requires.
#[cfg(target_os = "macos")]
mod objc {
    use std::ffi::{CStr, CString, c_char, c_void};

    pub type Id = *mut c_void;
    pub type Sel = *const c_void;

    #[link(name = "objc")]
    unsafe extern "C" {
        fn objc_getClass(name: *const c_char) -> Id;
        fn sel_registerName(name: *const c_char) -> Sel;
        pub fn objc_msgSend();
        pub fn objc_getProtocol(name: *const c_char) -> *mut c_void;
        pub fn objc_allocateClassPair(superclass: Id, name: *const c_char, extra_bytes: usize) -> Id;
        pub fn class_addMethod(cls: Id, name: Sel, imp: *const c_void, types: *const c_char) -> i8;
        pub fn class_addProtocol(cls: Id, protocol: *mut c_void) -> i8;
        pub fn objc_registerClassPair(cls: Id);
    }
    // Links AppKit (and with it Foundation) so that objc_getClass finds NSApplication & co.
    #[link(name = "AppKit", kind = "framework")]
    unsafe extern "C" {
        pub fn NSApplicationLoad() -> i8;
    }

    pub fn class(name: &str) -> Id {
        let c = CString::new(name).unwrap();
        unsafe { objc_getClass(c.as_ptr()) }
    }

    pub fn sel(name: &str) -> Sel {
        let c = CString::new(name).unwrap();
        unsafe { sel_registerName(c.as_ptr()) }
    }

    /// `send!(ReturnType, receiver, "selector:with:", arg => ArgType, ...)`
    macro_rules! send {
        ($ret:ty, $obj:expr, $sel:expr $(, $arg:expr => $t:ty)*) => {{
            let f: unsafe extern "C" fn($crate::objc::Id, $crate::objc::Sel $(, $t)*) -> $ret =
                std::mem::transmute($crate::objc::objc_msgSend as unsafe extern "C" fn());
            f($obj, $crate::objc::sel($sel) $(, $arg)*)
        }};
    }
    pub(crate) use send;

    /// An autoreleased NSString with the given UTF-8 text.
    pub unsafe fn nsstring(s: &str) -> Id {
        unsafe {
            let obj = send!(Id, class("NSString"), "alloc");
            let obj = send!(Id, obj, "initWithBytes:length:encoding:", s.as_ptr().cast::<c_void>() => *const c_void, s.len() => usize, 4 => usize);
            send!(Id, obj, "autorelease")
        }
    }

    /// Copies an NSString's text into a Rust String.
    pub unsafe fn to_string(s: Id) -> String {
        if s.is_null() {
            return String::new();
        }
        unsafe { CStr::from_ptr(send!(*const c_char, s, "UTF8String")) }.to_string_lossy().into_owned()
    }

    #[repr(C)]
    #[derive(Clone, Copy)]
    pub struct NSRect {
        pub x: f64,
        pub y: f64,
        pub w: f64,
        pub h: f64,
    }
}

#[cfg(target_os = "macos")]
mod gui {
    use crate::objc::*;
    use std::ffi::c_void;
    use std::ptr::null_mut;
    use std::sync::OnceLock;

    /// The file's lines, read by the data source callbacks.
    static LINES: OnceLock<Vec<String>> = OnceLock::new();

    extern "C" fn rows_in_table(_this: Id, _cmd: Sel, _table: Id) -> isize {
        LINES.get().map_or(0, |l| l.len() as isize)
    }

    extern "C" fn value_for_row(_this: Id, _cmd: Sel, _table: Id, _column: Id, row: isize) -> Id {
        match LINES.get().and_then(|l| l.get(row as usize)) {
            Some(line) => unsafe { nsstring(line) },
            None => null_mut(),
        }
    }

    /// The text the table would draw for `row`: its prepared cell, filled from the data source.
    unsafe fn row_text(table: Id, row: isize) -> String {
        unsafe {
            let cell = send!(Id, table, "preparedCellAtColumn:row:", 0 => isize, row => isize);
            if cell.is_null() { String::new() } else { to_string(send!(Id, cell, "stringValue")) }
        }
    }

    pub fn run(path: &str) -> Result<(), String> {
        let text = std::fs::read_to_string(path).map_err(|e| e.to_string())?;
        let n = LINES.get_or_init(|| text.lines().map(str::to_owned).collect()).len() as isize;
        unsafe {
            NSApplicationLoad();
            let pool = send!(Id, send!(Id, class("NSAutoreleasePool"), "alloc"), "init");
            let app = send!(Id, class("NSApplication"), "sharedApplication");
            send!(i8, app, "setActivationPolicy:", 0 => isize);
            send!((), app, "finishLaunching");

            // A data source class built at run time: NSTableView's standard way to show a long list.
            let source_class = objc_allocateClassPair(class("NSObject"), c"BenchListSource".as_ptr(), 0);
            class_addMethod(source_class, sel("numberOfRowsInTableView:"),
                            rows_in_table as extern "C" fn(Id, Sel, Id) -> isize as *const c_void, c"q@:@".as_ptr());
            class_addMethod(source_class, sel("tableView:objectValueForTableColumn:row:"),
                            value_for_row as extern "C" fn(Id, Sel, Id, Id, isize) -> Id as *const c_void, c"@@:@@q".as_ptr());
            let protocol = objc_getProtocol(c"NSTableViewDataSource".as_ptr());
            if !protocol.is_null() {
                class_addProtocol(source_class, protocol);
            }
            objc_registerClassPair(source_class);
            let source = send!(Id, send!(Id, source_class, "alloc"), "init");

            let frame = NSRect { x: 0.0, y: 0.0, w: 480.0, h: 640.0 };
            let win = send!(Id, class("NSWindow"), "alloc");
            let win = send!(Id, win, "initWithContentRect:styleMask:backing:defer:", frame => NSRect, 1 | 2 | 4 => usize, 2 => usize, 0 => i8);
            send!((), win, "setTitle:", nsstring("Bench List") => Id);

            let table = send!(Id, send!(Id, class("NSTableView"), "alloc"), "initWithFrame:", frame => NSRect);
            let column = send!(Id, send!(Id, class("NSTableColumn"), "alloc"), "initWithIdentifier:", nsstring("line") => Id);
            send!((), column, "setWidth:", 460.0 => f64);
            send!((), table, "addTableColumn:", column => Id);
            send!((), table, "setHeaderView:", null_mut() => Id);
            send!((), table, "setDataSource:", source => Id);
            let scroll = send!(Id, send!(Id, class("NSScrollView"), "alloc"), "initWithFrame:", frame => NSRect);
            send!((), scroll, "setHasVerticalScroller:", 1 => i8);
            send!((), scroll, "setDocumentView:", table => Id);
            send!((), win, "setContentView:", scroll => Id);

            send!((), table, "reloadData");
            let mid = n / 2;
            let index = send!(Id, class("NSIndexSet"), "indexSetWithIndex:", mid as usize => usize);
            send!((), table, "selectRowIndexes:byExtendingSelection:", index => Id, 0 => i8);
            send!((), table, "scrollRowToVisible:", mid => isize);

            send!((), win, "center");
            send!((), win, "makeKeyAndOrderFront:", null_mut() => Id);
            send!((), app, "activateIgnoringOtherApps:", 1 => i8);
            send!((), win, "display");
            send!((), win, "displayIfNeeded");
            let past = send!(Id, class("NSDate"), "distantPast");
            let mode = nsstring("kCFRunLoopDefaultMode");
            loop {
                let ev = send!(Id, app, "nextEventMatchingMask:untilDate:inMode:dequeue:", u64::MAX => u64, past => Id, mode => Id, 1 => i8);
                if ev.is_null() {
                    break;
                }
                send!((), app, "sendEvent:", ev => Id);
            }

            let count = send!(isize, table, "numberOfRows");
            let selected = send!(isize, table, "selectedRow");
            crate::report(&format!(
                "items={count}\nfirst={}\nlast={}\nselected={}\n",
                row_text(table, 0),
                row_text(table, count - 1),
                row_text(table, selected)
            ));
            // Screenshots only (bench shots): keep the window up with the event loop running.
            if let Some(ms) = crate::hold_ms() {
                let until = send!(Id, class("NSDate"), "dateWithTimeIntervalSinceNow:", f64::from(ms) / 1000.0 => f64);
                loop {
                    let ev = send!(Id, app, "nextEventMatchingMask:untilDate:inMode:dequeue:", u64::MAX => u64, until => Id, mode => Id, 1 => i8);
                    if ev.is_null() {
                        break;
                    }
                    send!((), app, "sendEvent:", ev => Id);
                }
            }
            send!((), win, "close");
            send!((), pool, "drain");
            Ok(())
        }
    }
}

/// Prints the read-back lines and flushes stdout; called while the window is still open.
fn report(text: &str) {
    let mut out = io::stdout().lock();
    out.write_all(text.as_bytes()).and_then(|_| out.flush()).expect("write stdout");
}

/// Screenshots only (`bench shots`): BENCH_HOLD_MS keeps the window up that many milliseconds.
fn hold_ms() -> Option<u32> {
    std::env::var("BENCH_HOLD_MS").ok()?.trim().parse().ok()
}

fn main() {
    let path = std::env::args().nth(1).expect("usage: ui-list list-path");
    if let Err(e) = gui::run(&path) {
        eprintln!("ui-list: {e}");
        std::process::exit(1);
    }
}
