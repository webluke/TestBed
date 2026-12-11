//! Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, the result shown
//! in a window with the toolkit's image facility, one pixel read back from that image, saved as PPM.
//!
//! Pixel maths (std only, no `unsafe`): brightness +20 and contrast x1.2 are one 256-entry lookup
//! table applied to every channel value of the whole image; the blur is separable with exact
//! intermediate sums: a horizontal pass per row into u16 sums (at most 4080, edge pixels clamped)
//! and a vertical pass over five rows of sums (row indices clamped), rounding only at the end:
//! (sum + 128) >> 8. Both passes cover the whole image; the crop is taken afterwards.
//!
//! GUI (tier 3, as in ui-window): Rust's standard library has no GUI and every GUI toolkit is a
//! crate, so the OS API is declared by hand in `extern` blocks:
//! * Windows: Win32 + GDI. The image is a 32-bit top-down DIB section (`CreateDIBSection`) that
//!   the window procedure `BitBlt`s in WM_PAINT; the centre pixel is read from the DIB's bits.
//! * Linux: Xlib. The image is an `XImage` (ZPixmap in the default visual) filled with `XPutPixel`
//!   and drawn with `XPutImage` on Expose; the centre pixel is read with `XGetPixel` from it.
//! * macOS: AppKit through the Objective-C runtime: an `NSBitmapImageRep` in an `NSImage` shown by
//!   an `NSImageView`; the centre pixel is read with `getPixel:atX:y:` from the image view's rep.
//! The window title is read back from the window. Output is printed while the window is still up.

use std::env;
use std::fs;
use std::io::{self, Write};

// ---------------------------------------------------------------- image maths

/// Parses a binary P6 PPM with maxval 255: (width, height, RGB bytes).
fn read_ppm(data: &[u8]) -> Result<(usize, usize, &[u8]), String> {
    let mut fields = Vec::new();
    let mut pos = 0;
    while fields.len() < 4 {
        while pos < data.len() && data[pos].is_ascii_whitespace() {
            pos += 1;
        }
        let start = pos;
        while pos < data.len() && !data[pos].is_ascii_whitespace() {
            pos += 1;
        }
        fields.push(std::str::from_utf8(&data[start..pos]).map_err(|e| e.to_string())?);
    }
    if fields[0] != "P6" || fields[3] != "255" {
        return Err("not a P6 PPM with maxval 255".into());
    }
    let (w, h): (usize, usize) = (fields[1].parse().map_err(|_| "bad width")?, fields[2].parse().map_err(|_| "bad height")?);
    pos += 1; // exactly one whitespace byte
    let px = data.get(pos..pos + w * h * 3).ok_or("truncated pixel data")?;
    Ok((w, h, px))
}

/// Brightness +20 (clamped), then contrast x1.2 around 128, as one table.
fn build_lut() -> [u8; 256] {
    let mut lut = [0u8; 256];
    for (v, slot) in lut.iter_mut().enumerate() {
        let b = (v as i32 + 20).min(255);
        let t = 6 * b - 128;
        *slot = if t <= 0 { 0 } else { (t / 5).min(255) as u8 };
    }
    lut
}

/// 5x5 Gaussian ([1 4 6 4 1] x [1 4 6 4 1], sum 256) with edge clamping, per channel.
fn blur(w: usize, h: usize, px: &[u8]) -> Vec<u8> {
    let stride = w * 3;
    let mut hsum = vec![0u16; h * stride];
    for y in 0..h {
        let row = &px[y * stride..(y + 1) * stride];
        let out = &mut hsum[y * stride..(y + 1) * stride];
        for x in 0..w {
            let xs = [x.saturating_sub(2), x.saturating_sub(1), x, (x + 1).min(w - 1), (x + 2).min(w - 1)];
            for c in 0..3 {
                let v = |i: usize| u16::from(row[xs[i] * 3 + c]);
                out[x * 3 + c] = v(0) + 4 * (v(1) + v(3)) + 6 * v(2) + v(4);
            }
        }
    }
    let mut out = vec![0u8; h * stride];
    for y in 0..h {
        let r = |dy: isize| {
            let yy = (y as isize + dy).clamp(0, h as isize - 1) as usize;
            &hsum[yy * stride..(yy + 1) * stride]
        };
        let (r0, r1, r2, r3, r4) = (r(-2), r(-1), r(0), r(1), r(2));
        for (i, o) in out[y * stride..(y + 1) * stride].iter_mut().enumerate() {
            let s = u32::from(r0[i]) + 4 * (u32::from(r1[i]) + u32::from(r3[i])) + 6 * u32::from(r2[i]) + u32::from(r4[i]);
            *o = ((s + 128) >> 8) as u8;
        }
    }
    out
}

/// Prints the report and flushes stdout (the harness waits for it).
fn emit(text: &str) {
    let mut out = io::stdout().lock();
    out.write_all(text.as_bytes()).and_then(|_| out.flush()).expect("write stdout");
}

/// Screenshots only (`bench shots`): BENCH_HOLD_MS keeps the window up that many milliseconds.
fn hold_ms() -> Option<u32> {
    env::var("BENCH_HOLD_MS").ok()?.trim().parse().ok()
}

// ---------------------------------------------------------------- Windows: Win32 + GDI

#[cfg(windows)]
mod gui {
    use std::ffi::c_void;
    use std::ptr::{null, null_mut};
    use std::sync::atomic::{AtomicBool, AtomicIsize, AtomicPtr, Ordering};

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

    #[repr(C)]
    struct PaintStruct {
        hdc: *mut c_void,
        erase: i32,
        rc: Rect,
        restore: i32,
        inc_update: i32,
        reserved: [u8; 32],
    }

    #[repr(C)]
    struct BitmapInfoHeader {
        size: u32,
        width: i32,
        height: i32,
        planes: u16,
        bit_count: u16,
        compression: u32,
        size_image: u32,
        x_ppm: i32,
        y_ppm: i32,
        clr_used: u32,
        clr_important: u32,
    }

    #[link(name = "user32")]
    unsafe extern "system" {
        fn RegisterClassExW(wc: *const WndClassExW) -> u16;
        fn CreateWindowExW(ex_style: u32, class: *const u16, title: *const u16, style: u32, x: i32, y: i32, w: i32, h: i32,
                           parent: Hwnd, menu: *mut c_void, instance: *mut c_void, param: *mut c_void) -> Hwnd;
        fn DefWindowProcW(hwnd: Hwnd, msg: u32, wparam: usize, lparam: isize) -> isize;
        fn ShowWindow(hwnd: Hwnd, cmd: i32) -> i32;
        fn UpdateWindow(hwnd: Hwnd) -> i32;
        fn DestroyWindow(hwnd: Hwnd) -> i32;
        fn PeekMessageW(msg: *mut Msg, hwnd: Hwnd, min: u32, max: u32, remove: u32) -> i32;
        fn GetMessageW(msg: *mut Msg, hwnd: Hwnd, min: u32, max: u32) -> i32;
        fn TranslateMessage(msg: *const Msg) -> i32;
        fn DispatchMessageW(msg: *const Msg) -> isize;
        fn LoadCursorW(instance: *mut c_void, name: *const u16) -> *mut c_void;
        fn AdjustWindowRect(rect: *mut Rect, style: u32, menu: i32) -> i32;
        fn BeginPaint(hwnd: Hwnd, ps: *mut PaintStruct) -> *mut c_void;
        fn EndPaint(hwnd: Hwnd, ps: *const PaintStruct) -> i32;
        fn GetWindowTextW(hwnd: Hwnd, buf: *mut u16, max: i32) -> i32;
        fn SetTimer(hwnd: Hwnd, id: usize, ms: u32, func: *const c_void) -> usize;
        fn KillTimer(hwnd: Hwnd, id: usize) -> i32;
    }
    #[link(name = "gdi32")]
    unsafe extern "system" {
        fn CreateDIBSection(hdc: *mut c_void, bmi: *const BitmapInfoHeader, usage: u32, bits: *mut *mut c_void,
                            section: *mut c_void, offset: u32) -> *mut c_void;
        fn CreateCompatibleDC(hdc: *mut c_void) -> *mut c_void;
        fn SelectObject(hdc: *mut c_void, obj: *mut c_void) -> *mut c_void;
        fn BitBlt(dst: *mut c_void, x: i32, y: i32, w: i32, h: i32, src: *mut c_void, sx: i32, sy: i32, rop: u32) -> i32;
        fn DeleteDC(hdc: *mut c_void) -> i32;
        fn DeleteObject(obj: *mut c_void) -> i32;
    }
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetModuleHandleW(name: *const u16) -> *mut c_void;
    }

    const WS_OVERLAPPEDWINDOW: u32 = 0x00CF_0000;
    const CW_USEDEFAULT: i32 = i32::MIN;
    const SW_SHOW: i32 = 5;
    const WM_PAINT: u32 = 0x000F;
    const WM_TIMER: u32 = 0x0113;
    const PM_REMOVE: u32 = 1;
    const IDC_ARROW: usize = 32512;
    const COLOR_WINDOW: usize = 5;
    const SRCCOPY: u32 = 0x00CC_0020;

    // What the window procedure paints: the DIB section and its size.
    static BITMAP: AtomicPtr<c_void> = AtomicPtr::new(null_mut());
    static SIZE: [AtomicIsize; 2] = [AtomicIsize::new(0), AtomicIsize::new(0)];
    static PAINTED: AtomicBool = AtomicBool::new(false);

    extern "system" fn wnd_proc(hwnd: Hwnd, msg: u32, wparam: usize, lparam: isize) -> isize {
        if msg != WM_PAINT {
            return unsafe { DefWindowProcW(hwnd, msg, wparam, lparam) };
        }
        unsafe {
            let mut ps: PaintStruct = std::mem::zeroed();
            let hdc = BeginPaint(hwnd, &mut ps);
            let mem = CreateCompatibleDC(hdc);
            let old = SelectObject(mem, BITMAP.load(Ordering::Relaxed));
            let (w, h) = (SIZE[0].load(Ordering::Relaxed) as i32, SIZE[1].load(Ordering::Relaxed) as i32);
            BitBlt(hdc, 0, 0, w, h, mem, 0, 0, SRCCOPY);
            SelectObject(mem, old);
            DeleteDC(mem);
            EndPaint(hwnd, &ps);
        }
        PAINTED.store(true, Ordering::Relaxed);
        0
    }

    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(Some(0)).collect()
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

    /// Shows the image, then calls `report(title, centre pixel)` while the window is up.
    pub fn show(w: usize, h: usize, rgb: &[u8], report: &dyn Fn(&str, [u8; 3])) -> Result<(), String> {
        unsafe {
            let instance = GetModuleHandleW(null());
            let class_name = wide("BenchPhoto");
            let wc = WndClassExW {
                size: size_of::<WndClassExW>() as u32,
                style: 0,
                wnd_proc,
                cls_extra: 0,
                wnd_extra: 0,
                instance,
                icon: null_mut(),
                cursor: LoadCursorW(null_mut(), IDC_ARROW as *const u16),
                background: (COLOR_WINDOW + 1) as *mut c_void,
                menu_name: null(),
                class_name: class_name.as_ptr(),
                icon_sm: null_mut(),
            };
            if RegisterClassExW(&wc) == 0 {
                return Err("RegisterClassExW failed".into());
            }

            // A 32-bit top-down DIB section (negative height) holding the image as BGRX.
            let bmi = BitmapInfoHeader {
                size: size_of::<BitmapInfoHeader>() as u32,
                width: w as i32,
                height: -(h as i32),
                planes: 1,
                bit_count: 32,
                compression: 0, // BI_RGB
                size_image: 0,
                x_ppm: 0,
                y_ppm: 0,
                clr_used: 0,
                clr_important: 0,
            };
            let mut bits: *mut c_void = null_mut();
            let bitmap = CreateDIBSection(null_mut(), &bmi, 0, &mut bits, null_mut(), 0);
            if bitmap.is_null() || bits.is_null() {
                return Err("CreateDIBSection failed".into());
            }
            let dib = std::slice::from_raw_parts_mut(bits.cast::<u8>(), w * h * 4);
            for (d, s) in dib.chunks_exact_mut(4).zip(rgb.chunks_exact(3)) {
                d.copy_from_slice(&[s[2], s[1], s[0], 0]);
            }
            BITMAP.store(bitmap, Ordering::Relaxed);
            SIZE[0].store(w as isize, Ordering::Relaxed);
            SIZE[1].store(h as isize, Ordering::Relaxed);

            let mut r = Rect { left: 0, top: 0, right: w as i32, bottom: h as i32 };
            AdjustWindowRect(&mut r, WS_OVERLAPPEDWINDOW, 0);
            let hwnd = CreateWindowExW(0, class_name.as_ptr(), wide("Photo").as_ptr(), WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
                                       r.right - r.left, r.bottom - r.top, null_mut(), null_mut(), instance, null_mut());
            if hwnd.is_null() {
                return Err("CreateWindowExW failed".into());
            }
            ShowWindow(hwnd, SW_SHOW);
            UpdateWindow(hwnd); // sends WM_PAINT and returns after it was handled
            pump_messages();
            if !PAINTED.load(Ordering::Relaxed) {
                return Err("window was not painted".into());
            }

            let mut title = [0u16; 64];
            let n = GetWindowTextW(hwnd, title.as_mut_ptr(), title.len() as i32).max(0) as usize;
            let k = ((h / 2) * w + w / 2) * 4; // the centre pixel in the DIB's own bits (BGRX)
            report(&String::from_utf16_lossy(&title[..n]), [dib[k + 2], dib[k + 1], dib[k]]);

            // Screenshots only: keep the window up with the message loop running.
            if let Some(ms) = crate::hold_ms() {
                SetTimer(hwnd, 1, ms, null());
                let mut msg: Msg = std::mem::zeroed();
                while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 && !(msg.message == WM_TIMER && msg.hwnd == hwnd) {
                    TranslateMessage(&msg);
                    DispatchMessageW(&msg);
                }
                KillTimer(hwnd, 1);
            }
            DestroyWindow(hwnd);
            pump_messages();
            DeleteObject(bitmap);
        }
        Ok(())
    }
}

// ---------------------------------------------------------------- Linux: Xlib

#[cfg(target_os = "linux")]
mod gui {
    use std::ffi::{CStr, CString, c_char, c_int, c_long, c_short, c_uint, c_ulong, c_void};
    use std::time::{Duration, Instant};

    type Display = c_void;
    type Window = c_ulong;
    type Gc = *mut c_void;
    type XImage = c_void;

    #[repr(C)]
    struct Visual {
        ext_data: *mut c_void,
        visualid: c_ulong,
        class: c_int,
        red_mask: c_ulong,
        green_mask: c_ulong,
        blue_mask: c_ulong,
        bits_per_rgb: c_int,
        map_entries: c_int,
    }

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

    #[repr(C)]
    struct PollFd {
        fd: c_int,
        events: c_short,
        revents: c_short,
    }

    #[link(name = "X11")]
    unsafe extern "C" {
        fn XOpenDisplay(name: *const c_char) -> *mut Display;
        fn XDefaultScreen(d: *mut Display) -> c_int;
        fn XRootWindow(d: *mut Display, screen: c_int) -> Window;
        fn XDefaultVisual(d: *mut Display, screen: c_int) -> *mut Visual;
        fn XDefaultDepth(d: *mut Display, screen: c_int) -> c_int;
        fn XBlackPixel(d: *mut Display, screen: c_int) -> c_ulong;
        fn XDefaultGC(d: *mut Display, screen: c_int) -> Gc;
        fn XCreateSimpleWindow(d: *mut Display, parent: Window, x: c_int, y: c_int, w: c_uint, h: c_uint, border_width: c_uint,
                               border: c_ulong, background: c_ulong) -> Window;
        fn XStoreName(d: *mut Display, w: Window, name: *const c_char) -> c_int;
        fn XFetchName(d: *mut Display, w: Window, name: *mut *mut c_char) -> c_int;
        fn XFree(data: *mut c_void) -> c_int;
        fn XSelectInput(d: *mut Display, w: Window, mask: c_long) -> c_int;
        fn XMapWindow(d: *mut Display, w: Window) -> c_int;
        fn XNextEvent(d: *mut Display, event: *mut XEvent) -> c_int;
        fn XPending(d: *mut Display) -> c_int;
        fn XConnectionNumber(d: *mut Display) -> c_int;
        fn XCreateImage(d: *mut Display, visual: *mut Visual, depth: c_uint, format: c_int, offset: c_int, data: *mut c_char,
                        w: c_uint, h: c_uint, bitmap_pad: c_int, bytes_per_line: c_int) -> *mut XImage;
        fn XPutPixel(image: *mut XImage, x: c_int, y: c_int, pixel: c_ulong) -> c_int;
        fn XGetPixel(image: *mut XImage, x: c_int, y: c_int) -> c_ulong;
        fn XPutImage(d: *mut Display, w: Window, gc: Gc, image: *mut XImage, sx: c_int, sy: c_int, dx: c_int, dy: c_int,
                     w: c_uint, h: c_uint) -> c_int;
        fn XDestroyWindow(d: *mut Display, w: Window) -> c_int;
        fn XCloseDisplay(d: *mut Display) -> c_int;
    }
    unsafe extern "C" {
        fn poll(fds: *mut PollFd, n: c_ulong, timeout: c_int) -> c_int;
    }

    const EXPOSURE_MASK: c_long = 1 << 15;
    const EXPOSE: c_int = 12;
    const ZPIXMAP: c_int = 2;

    /// An 8-bit channel value placed into a TrueColor pixel field with the given mask, and back.
    fn to_field(v: u8, mask: c_ulong) -> c_ulong {
        let bits = mask.count_ones();
        (c_ulong::from(v) >> (8 - bits.min(8))) << mask.trailing_zeros()
    }

    fn from_field(pixel: c_ulong, mask: c_ulong) -> u8 {
        let bits = mask.count_ones();
        (((pixel & mask) >> mask.trailing_zeros()) << (8 - bits.min(8))) as u8
    }

    pub fn show(w: usize, h: usize, rgb: &[u8], report: &dyn Fn(&str, [u8; 3])) -> Result<(), String> {
        let d = unsafe { XOpenDisplay(std::ptr::null()) };
        if d.is_null() {
            return Err("cannot open X display (is DISPLAY set?)".into());
        }
        unsafe {
            let screen = XDefaultScreen(d);
            let visual = XDefaultVisual(d, screen);
            let depth = XDefaultDepth(d, screen);
            if (*visual).class != 4 && (*visual).class != 5 {
                return Err("the default visual is not TrueColor/DirectColor".into());
            }
            let (rm, gm, bm) = ((*visual).red_mask, (*visual).green_mask, (*visual).blue_mask);

            // The XImage owns a client-side copy of the picture in the server's pixel format.
            let mut data = vec![0u8; w * h * 4].into_boxed_slice(); // 32 bits per pixel at depth 24
            let image = XCreateImage(d, visual, depth as c_uint, ZPIXMAP, 0, data.as_mut_ptr().cast(), w as c_uint, h as c_uint, 32, 0);
            if image.is_null() {
                return Err("XCreateImage failed".into());
            }
            for y in 0..h {
                for x in 0..w {
                    let p = &rgb[(y * w + x) * 3..];
                    XPutPixel(image, x as c_int, y as c_int, to_field(p[0], rm) | to_field(p[1], gm) | to_field(p[2], bm));
                }
            }

            let win = XCreateSimpleWindow(d, XRootWindow(d, screen), 0, 0, w as c_uint, h as c_uint, 0, XBlackPixel(d, screen), XBlackPixel(d, screen));
            let gc = XDefaultGC(d, screen);
            let title = CString::new("Photo").unwrap();
            XStoreName(d, win, title.as_ptr());
            XSelectInput(d, win, EXPOSURE_MASK);
            XMapWindow(d, win);

            // Wait for the first Expose and draw the image in it.
            let mut ev = XEvent { pad: [0; 24] };
            let draw = |ev: &XEvent| {
                if ev.any.kind == EXPOSE && ev.any.window == win {
                    XPutImage(d, win, gc, image, 0, 0, 0, 0, w as c_uint, h as c_uint);
                    true
                } else {
                    false
                }
            };
            loop {
                XNextEvent(d, &mut ev);
                if draw(&ev) {
                    break;
                }
            }

            let mut name: *mut c_char = std::ptr::null_mut();
            let title = if XFetchName(d, win, &mut name) != 0 && !name.is_null() {
                let s = CStr::from_ptr(name).to_string_lossy().into_owned();
                XFree(name.cast());
                s
            } else {
                String::new()
            };
            let pixel = XGetPixel(image, (w / 2) as c_int, (h / 2) as c_int); // from the XImage shown
            report(&title, [from_field(pixel, rm), from_field(pixel, gm), from_field(pixel, bm)]);

            // Screenshots only: keep the window up, still answering Expose, until the deadline.
            if let Some(ms) = crate::hold_ms() {
                let deadline = Instant::now() + Duration::from_millis(u64::from(ms));
                let mut fd = PollFd { fd: XConnectionNumber(d), events: 1, revents: 0 };
                loop {
                    while XPending(d) > 0 {
                        XNextEvent(d, &mut ev);
                        draw(&ev);
                    }
                    let left = deadline.saturating_duration_since(Instant::now());
                    if left.is_zero() {
                        break;
                    }
                    poll(&mut fd, 1, left.as_millis().max(1) as c_int);
                }
            }
            XDestroyWindow(d, win);
            XCloseDisplay(d);
            drop(data); // the XImage is not destroyed with XDestroyImage, which would free() this buffer
        }
        Ok(())
    }
}

// ---------------------------------------------------------------- macOS: AppKit via libobjc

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
        pub static NSDeviceRGBColorSpace: Id;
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

    #[repr(C)]
    #[derive(Clone, Copy)]
    pub struct NSSize {
        pub w: f64,
        pub h: f64,
    }

    /// Runs the AppKit event loop until `seconds` have passed (0: only what is queued now).
    pub unsafe fn run_events(app: Id, seconds: f64) {
        unsafe {
            let until = send!(Id, class("NSDate"), "dateWithTimeIntervalSinceNow:", seconds => f64);
            let mode = nsstring("kCFRunLoopDefaultMode");
            loop {
                let ev = send!(Id, app, "nextEventMatchingMask:untilDate:inMode:dequeue:", u64::MAX => u64, until => Id, mode => Id, 1 => i8);
                if ev.is_null() {
                    break;
                }
                send!((), app, "sendEvent:", ev => Id);
            }
        }
    }
}

#[cfg(target_os = "macos")]
mod gui {
    use crate::objc::*;
    use std::ffi::c_void;
    use std::ptr::null_mut;

    pub fn show(w: usize, h: usize, rgb: &[u8], report: &dyn Fn(&str, [u8; 3])) -> Result<(), String> {
        unsafe {
            NSApplicationLoad();
            let pool = send!(Id, send!(Id, class("NSAutoreleasePool"), "alloc"), "init");
            let app = send!(Id, class("NSApplication"), "sharedApplication");
            send!(i8, app, "setActivationPolicy:", 0 => isize);
            send!((), app, "finishLaunching");

            // An 8-bit RGB bitmap (no alpha, meshed) that AppKit allocates; the pixels are copied in.
            let rep = send!(Id, class("NSBitmapImageRep"), "alloc");
            let rep = send!(Id, rep, "initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:colorSpaceName:bytesPerRow:bitsPerPixel:",
                            null_mut::<*mut u8>() => *mut *mut u8, w as isize => isize, h as isize => isize, 8 => isize, 3 => isize,
                            0 => i8, 0 => i8, NSDeviceRGBColorSpace => Id, (w * 3) as isize => isize, 24 => isize);
            if rep.is_null() {
                return Err("NSBitmapImageRep init failed".into());
            }
            let bits = send!(*mut u8, rep, "bitmapData");
            std::ptr::copy_nonoverlapping(rgb.as_ptr(), bits, w * h * 3);
            let image = send!(Id, send!(Id, class("NSImage"), "alloc"), "initWithSize:", NSSize { w: w as f64, h: h as f64 } => NSSize);
            send!((), image, "addRepresentation:", rep => Id);

            let frame = NSRect { x: 0.0, y: 0.0, w: w as f64, h: h as f64 };
            let win = send!(Id, class("NSWindow"), "alloc");
            let win = send!(Id, win, "initWithContentRect:styleMask:backing:defer:", frame => NSRect, 1 | 2 | 4 => usize, 2 => usize, 0 => i8);
            send!((), win, "setReleasedWhenClosed:", 0 => i8);
            send!((), win, "setTitle:", nsstring("Photo") => Id);
            let view = send!(Id, send!(Id, class("NSImageView"), "alloc"), "initWithFrame:", frame => NSRect);
            send!((), view, "setImageScaling:", 2 => usize); // NSImageScaleNone: 1:1
            send!((), view, "setImage:", image => Id);
            send!((), win, "setContentView:", view => Id);

            send!((), win, "center");
            send!((), win, "makeKeyAndOrderFront:", null_mut::<c_void>() => Id);
            send!((), app, "activateIgnoringOtherApps:", 1 => i8);
            send!((), win, "display"); // draws the window and the image view now
            send!((), win, "displayIfNeeded");
            run_events(app, 0.0);

            // The centre pixel from the bitmap rep of the image the view shows.
            let shown = send!(Id, send!(Id, view, "image"), "representations");
            let shown_rep = send!(Id, shown, "objectAtIndex:", 0usize => usize);
            let mut px = [0usize; 4];
            send!((), shown_rep, "getPixel:atX:y:", px.as_mut_ptr() => *mut usize, (w / 2) as isize => isize, (h / 2) as isize => isize);
            report(&to_string(send!(Id, win, "title")), [px[0] as u8, px[1] as u8, px[2] as u8]);

            // Screenshots only: keep the window up with the event loop running.
            if let Some(ms) = crate::hold_ms() {
                run_events(app, f64::from(ms) / 1000.0);
            }
            send!((), win, "close");
            send!((), pool, "drain");
        }
        Ok(())
    }
}

#[cfg(not(any(windows, target_os = "linux", target_os = "macos")))]
compile_error!("photo-edit is implemented for Windows (Win32), Linux (Xlib) and macOS (AppKit) only");

fn run(args: &[String]) -> Result<(), String> {
    if args.len() < 7 {
        return Err("usage: photo-edit input.ppm output.ppm x y w h".into());
    }
    let num = |s: &str| s.parse::<usize>().map_err(|_| format!("bad number {s}"));
    let (cx, cy, cw, ch) = (num(&args[3])?, num(&args[4])?, num(&args[5])?, num(&args[6])?);
    let data = fs::read(&args[1]).map_err(|e| format!("{}: {e}", args[1]))?;
    let (w, h, px) = read_ppm(&data)?;

    let lut = build_lut();
    let adjusted: Vec<u8> = px.iter().map(|&v| lut[usize::from(v)]).collect(); // steps 2 and 3
    let blurred = blur(w, h, &adjusted); // step 4, whole image
    let mut cropped = Vec::with_capacity(cw * ch * 3); // step 5
    for y in cy..cy + ch {
        cropped.extend_from_slice(&blurred[(y * w + cx) * 3..(y * w + cx + cw) * 3]);
    }

    gui::show(cw, ch, &cropped, &|title, [r, g, b]| {
        let mut ppm = format!("P6\n{cw} {ch}\n255\n").into_bytes();
        ppm.extend_from_slice(&cropped);
        if let Err(e) = fs::write(&args[2], &ppm) {
            eprintln!("photo-edit: {}: {e}", args[2]);
            std::process::exit(1);
        }
        let mut sums = [0u64; 3];
        for p in cropped.chunks_exact(3) {
            for c in 0..3 {
                sums[c] += u64::from(p[c]);
            }
        }
        emit(&format!(
            "window={title}\nwidth={cw}\nheight={ch}\nsum_r={}\nsum_g={}\nsum_b={}\ncenter={},{}:{r},{g},{b}\n",
            sums[0], sums[1], sums[2], cw / 2, ch / 2
        ));
    })
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if let Err(e) = run(&args) {
        eprintln!("photo-edit: {e}");
        std::process::exit(1);
    }
}
