//! Task: ui-window - open a window with a label and a button, wait for the first paint, read the
//! widgets back and exit.
//!
//! Approach (GUI tier 3): Rust's standard library has no GUI, and every Rust GUI toolkit is a crate,
//! so this calls the operating system's windowing API through `extern` declarations written in this
//! file and linked against the system libraries that ship with the OS / toolchain:
//!
//! * Windows: Win32 (`user32.dll`, import library from the Windows SDK that the MSVC linker
//!   uses anyway). The label is a STATIC control and the button a BUTTON control. `UpdateWindow`
//!   sends WM_PAINT to the window procedure before it returns; `RedrawWindow` with
//!   RDW_UPDATENOW | RDW_ALLCHILDREN does the same for the controls. `GetWindowTextW` reads the
//!   three texts back from the windows themselves.
//! * Linux: Xlib (`libX11`). Xlib has no widgets, so the label and the button are child windows
//!   whose WM_NAME property holds their text; the program draws that text when a window gets its
//!   Expose event, waits until all three windows have been exposed, and reads the texts back with
//!   `XFetchName`.
//! * macOS: AppKit through the Objective-C runtime's C API (libobjc), since Rust has no
//!   Objective-C support: `objc_getClass`, `sel_registerName` and `objc_msgSend` cast to the
//!   exact signature of each method. An NSWindow holds an NSTextField label and an NSButton;
//!   `display` + `displayIfNeeded` draw it synchronously, then `title`/`stringValue` read back.
//!
//! Rust notes: calling C is `unsafe`; the unsafe blocks are kept to the FFI calls. The structs
//! passed to the OS are `#[repr(C)]` copies of the C declarations. Strings go to Win32 as
//! NUL-terminated UTF-16 (`encode_utf16`) and to Xlib as `CString`.

use std::io::{self, Write};

#[cfg(windows)]
mod gui {
    use std::ffi::c_void;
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
        fn ShowWindow(hwnd: Hwnd, cmd: i32) -> i32;
        fn UpdateWindow(hwnd: Hwnd) -> i32;
        fn RedrawWindow(hwnd: Hwnd, rect: *const Rect, region: *mut c_void, flags: u32) -> i32;
        fn GetWindowTextLengthW(hwnd: Hwnd) -> i32;
        fn GetWindowTextW(hwnd: Hwnd, buf: *mut u16, max: i32) -> i32;
        fn DestroyWindow(hwnd: Hwnd) -> i32;
        fn PeekMessageW(msg: *mut Msg, hwnd: Hwnd, min: u32, max: u32, remove: u32) -> i32;
        fn GetMessageW(msg: *mut Msg, hwnd: Hwnd, min: u32, max: u32) -> i32;
        fn TranslateMessage(msg: *const Msg) -> i32;
        fn DispatchMessageW(msg: *const Msg) -> isize;
        fn LoadCursorW(instance: *mut c_void, name: *const u16) -> *mut c_void;
        fn AdjustWindowRect(rect: *mut Rect, style: u32, menu: i32) -> i32;
        fn SetTimer(hwnd: Hwnd, id: usize, ms: u32, func: *const c_void) -> usize;
        fn KillTimer(hwnd: Hwnd, id: usize) -> i32;
    }
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetModuleHandleW(name: *const u16) -> *mut c_void;
    }

    const WS_OVERLAPPEDWINDOW: u32 = 0x00CF_0000;
    const WS_CHILD: u32 = 0x4000_0000;
    const WS_VISIBLE: u32 = 0x1000_0000;
    const BS_PUSHBUTTON: u32 = 0;
    const CW_USEDEFAULT: i32 = i32::MIN;
    const SW_SHOW: i32 = 5;
    const WM_PAINT: u32 = 0x000F;
    const WM_TIMER: u32 = 0x0113;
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
        if hwnd.is_null() { Err(format!("CreateWindowExW failed: {}", std::io::Error::last_os_error())) } else { Ok(hwnd) }
    }

    fn window_text(hwnd: Hwnd) -> String {
        let mut buf = vec![0u16; unsafe { GetWindowTextLengthW(hwnd) } as usize + 1];
        let n = unsafe { GetWindowTextW(hwnd, buf.as_mut_ptr(), buf.len() as i32) };
        String::from_utf16_lossy(&buf[..n as usize])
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

    /// Shows the window, waits for its first paint and reports (title, label, button).
    pub fn run() -> Result<(), String> {
        let instance = unsafe { GetModuleHandleW(std::ptr::null()) };
        let class_name = wide("BenchWindow");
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
        let mut r = Rect { left: 0, top: 0, right: 480, bottom: 320 }; // client area
        unsafe { AdjustWindowRect(&mut r, WS_OVERLAPPEDWINDOW, 0) };
        let hwnd = create("BenchWindow", "Bench", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT, r.right - r.left, r.bottom - r.top, null_mut(), instance)?;
        let label = create("STATIC", "Hello, World!", WS_CHILD | WS_VISIBLE, 20, 40, 440, 24, hwnd, instance)?;
        let button = create("BUTTON", "Quit", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON, 190, 100, 100, 32, hwnd, instance)?;

        unsafe {
            ShowWindow(hwnd, SW_SHOW);
            UpdateWindow(hwnd); // WM_PAINT is handled before this returns
            RedrawWindow(hwnd, std::ptr::null(), null_mut(), RDW_INVALIDATE | RDW_UPDATENOW | RDW_ALLCHILDREN);
        }
        pump_messages();
        if !PAINTED.load(Ordering::Relaxed) {
            return Err("window was not painted".into());
        }
        crate::report(&[window_text(hwnd), window_text(label), window_text(button)]);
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
        unsafe { DestroyWindow(hwnd) }; // destroys the child controls too
        pump_messages();
        Ok(())
    }
}

#[cfg(target_os = "linux")]
mod gui {
    use std::ffi::{CStr, CString, c_char, c_int, c_long, c_short, c_uint, c_ulong, c_void};
    use std::time::{Duration, Instant};

    type Display = c_void;
    type Window = c_ulong;
    type Gc = *mut c_void;

    #[repr(C)]
    #[derive(Clone, Copy)]
    struct XAnyEvent {
        kind: c_int,
        serial: c_ulong,
        send_event: c_int,
        display: *mut Display,
        window: Window,
    }

    /// Xlib's XEvent union is 24 longs; only the common header is read here.
    #[repr(C)]
    union XEvent {
        any: XAnyEvent,
        pad: [c_long; 24],
    }

    #[link(name = "X11")]
    unsafe extern "C" {
        fn XOpenDisplay(name: *const c_char) -> *mut Display;
        fn XDefaultScreen(d: *mut Display) -> c_int;
        fn XRootWindow(d: *mut Display, screen: c_int) -> Window;
        fn XBlackPixel(d: *mut Display, screen: c_int) -> c_ulong;
        fn XWhitePixel(d: *mut Display, screen: c_int) -> c_ulong;
        fn XDefaultGC(d: *mut Display, screen: c_int) -> Gc;
        fn XCreateSimpleWindow(d: *mut Display, parent: Window, x: c_int, y: c_int, w: c_uint, h: c_uint, border_width: c_uint,
                               border: c_ulong, background: c_ulong) -> Window;
        fn XStoreName(d: *mut Display, w: Window, name: *const c_char) -> c_int;
        fn XFetchName(d: *mut Display, w: Window, name: *mut *mut c_char) -> c_int;
        fn XFree(data: *mut c_void) -> c_int;
        fn XSelectInput(d: *mut Display, w: Window, mask: c_long) -> c_int;
        fn XMapSubwindows(d: *mut Display, w: Window) -> c_int;
        fn XMapWindow(d: *mut Display, w: Window) -> c_int;
        fn XNextEvent(d: *mut Display, event: *mut XEvent) -> c_int;
        fn XPending(d: *mut Display) -> c_int;
        fn XConnectionNumber(d: *mut Display) -> c_int;
        fn XDrawString(d: *mut Display, w: Window, gc: Gc, x: c_int, y: c_int, s: *const c_char, len: c_int) -> c_int;
        fn XDestroyWindow(d: *mut Display, w: Window) -> c_int;
        fn XCloseDisplay(d: *mut Display) -> c_int;
    }
    unsafe extern "C" {
        fn poll(fds: *mut PollFd, n: c_ulong, timeout: c_int) -> c_int;
    }

    #[repr(C)]
    struct PollFd {
        fd: c_int,
        events: c_short,
        revents: c_short,
    }

    const EXPOSURE_MASK: c_long = 1 << 15;
    const EXPOSE: c_int = 12;

    /// Reads a window's WM_NAME back from the X server.
    fn fetch_name(d: *mut Display, w: Window) -> String {
        let mut p: *mut c_char = std::ptr::null_mut();
        if unsafe { XFetchName(d, w, &mut p) } == 0 || p.is_null() {
            return String::new();
        }
        let s = unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned();
        unsafe { XFree(p.cast()) };
        s
    }

    pub fn run() -> Result<(), String> {
        let d = unsafe { XOpenDisplay(std::ptr::null()) };
        if d.is_null() {
            return Err("cannot open X display (is DISPLAY set?)".into());
        }
        unsafe {
            let screen = XDefaultScreen(d);
            let (black, white) = (XBlackPixel(d, screen), XWhitePixel(d, screen));
            let gc = XDefaultGC(d, screen);
            let top = XCreateSimpleWindow(d, XRootWindow(d, screen), 0, 0, 480, 320, 0, black, white);
            let label = XCreateSimpleWindow(d, top, 20, 40, 440, 24, 0, black, white);
            let button = XCreateSimpleWindow(d, top, 190, 100, 100, 32, 1, black, white);
            let texts = [(top, "Bench"), (label, "Hello, World!"), (button, "Quit")];
            for (w, text) in texts {
                let c = CString::new(text).unwrap();
                XStoreName(d, w, c.as_ptr());
                XSelectInput(d, w, EXPOSURE_MASK);
            }
            XMapSubwindows(d, top);
            XMapWindow(d, top);

            // Wait until every window has had its first Expose, drawing the texts as they come.
            let mut exposed = [false; 3];
            let mut ev = XEvent { pad: [0; 24] };
            let handle = |ev: &XEvent, exposed: &mut [bool; 3]| {
                if ev.any.kind != EXPOSE {
                    return;
                }
                let w = ev.any.window;
                if let Some(i) = texts.iter().position(|&(win, _)| win == w) {
                    exposed[i] = true;
                    if i > 0 {
                        let s = texts[i].1;
                        let x = if i == 2 { 34 } else { 4 };
                        XDrawString(d, w, gc, x, 20, s.as_ptr().cast(), s.len() as c_int);
                    }
                }
            };
            while !exposed.iter().all(|&e| e) {
                XNextEvent(d, &mut ev);
                handle(&ev, &mut exposed);
            }
            crate::report(&[fetch_name(d, top), fetch_name(d, label), fetch_name(d, button)]);
            // Screenshots only (bench shots): keep the window up, still answering Expose.
            if let Some(ms) = crate::hold_ms() {
                let deadline = Instant::now() + Duration::from_millis(u64::from(ms));
                let mut fd = PollFd { fd: XConnectionNumber(d), events: 1, revents: 0 };
                loop {
                    while XPending(d) > 0 {
                        XNextEvent(d, &mut ev);
                        handle(&ev, &mut exposed);
                    }
                    let left = deadline.saturating_duration_since(Instant::now());
                    if left.is_zero() {
                        break;
                    }
                    poll(&mut fd, 1, left.as_millis().max(1) as c_int);
                }
            }
            XDestroyWindow(d, top);
            XCloseDisplay(d);
            Ok(())
        }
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
    use crate::objc::{Id, NSRect, NSApplicationLoad, class, nsstring, send, to_string};
    use std::ptr::null_mut;

    pub fn run() -> Result<(), String> {
        unsafe {
            NSApplicationLoad();
            let pool = send!(Id, send!(Id, class("NSAutoreleasePool"), "alloc"), "init");
            let app = send!(Id, class("NSApplication"), "sharedApplication");
            send!(i8, app, "setActivationPolicy:", 0 => isize); // NSApplicationActivationPolicyRegular
            send!((), app, "finishLaunching");

            // Titled | closable | miniaturizable, buffered backing store.
            let frame = NSRect { x: 0.0, y: 0.0, w: 480.0, h: 320.0 };
            let win = send!(Id, class("NSWindow"), "alloc");
            let win = send!(Id, win, "initWithContentRect:styleMask:backing:defer:", frame => NSRect, 1 | 2 | 4 => usize, 2 => usize, 0 => i8);
            send!((), win, "setTitle:", nsstring("Bench") => Id);

            let label = send!(Id, class("NSTextField"), "labelWithString:", nsstring("Hello, World!") => Id);
            send!((), label, "setFrame:", NSRect { x: 20.0, y: 256.0, w: 440.0, h: 24.0 } => NSRect);
            let quit = crate::objc::sel("terminate:");
            let button = send!(Id, class("NSButton"), "buttonWithTitle:target:action:", nsstring("Quit") => Id, app => Id, quit => crate::objc::Sel);
            send!((), button, "setFrame:", NSRect { x: 190.0, y: 180.0, w: 100.0, h: 32.0 } => NSRect);
            let content = send!(Id, win, "contentView");
            send!((), content, "addSubview:", label => Id);
            send!((), content, "addSubview:", button => Id);

            send!((), win, "center");
            send!((), win, "makeKeyAndOrderFront:", null_mut() => Id);
            send!((), app, "activateIgnoringOtherApps:", 1 => i8);
            send!((), win, "display"); // draws the window and its views now
            send!((), win, "displayIfNeeded");
            // Hand the queued window-server events to AppKit, without waiting for more.
            let past = send!(Id, class("NSDate"), "distantPast");
            let mode = nsstring("kCFRunLoopDefaultMode");
            loop {
                let ev = send!(Id, app, "nextEventMatchingMask:untilDate:inMode:dequeue:", u64::MAX => u64, past => Id, mode => Id, 1 => i8);
                if ev.is_null() {
                    break;
                }
                send!((), app, "sendEvent:", ev => Id);
            }

            crate::report(&[
                to_string(send!(Id, win, "title")),
                to_string(send!(Id, label, "stringValue")),
                to_string(send!(Id, button, "title")),
            ]);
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

#[cfg(not(any(windows, target_os = "linux", target_os = "macos")))]
compile_error!("ui-window is implemented for Windows (Win32), Linux (Xlib) and macOS (AppKit) only");

/// Prints (window title, label, button) read back from the widgets and flushes stdout; called
/// while the window is still open.
fn report([window, label, button]: &[String; 3]) {
    let mut out = io::stdout().lock();
    write!(out, "window={window}\nlabel={label}\nbutton={button}\n").and_then(|_| out.flush()).expect("write stdout");
}

/// Screenshots only (`bench shots`): BENCH_HOLD_MS keeps the window up that many milliseconds.
fn hold_ms() -> Option<u32> {
    std::env::var("BENCH_HOLD_MS").ok()?.trim().parse().ok()
}

fn main() {
    if let Err(e) = gui::run() {
        eprintln!("ui-window: {e}");
        std::process::exit(1);
    }
}
