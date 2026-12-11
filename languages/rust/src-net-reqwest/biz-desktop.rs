//! Task: biz-desktop - customer records desktop client: load customers from the records server,
//! show them in a list and an edit form, validate and save two edits, read the widgets back.
//!
//! GUI (tier 3, as in ui-window and ui-list): Rust's standard library has no GUI and every GUI
//! toolkit is a crate, so the OS API is declared by hand in `extern` blocks.
//! * Windows: Win32. A LISTBOX (bulk-filled with LB_INITSTORAGE + LB_ADDSTRING while WM_SETREDRAW
//!   is off), a STATIC label for the id, four single-line EDIT controls (ES_AUTOHSCROLL), an auto
//!   check box, a multi-line EDIT for the notes ("\n" <-> "\r\n" on the way in and out) and a
//!   Save button. Values go in with SetWindowTextW / BM_SETCHECK and come back with
//!   GetWindowTextW / BM_GETCHECK. A list item is renamed by deleting and re-inserting it.
//! * macOS: AppKit through the Objective-C runtime (libobjc): an NSTableView fed by a data source
//!   class built at run time (as in ui-list), NSTextField labels and fields, an NSButton check
//!   box, an NSTextView in an NSScrollView for the notes and a Save button.
//! * Linux: not supported. Xlib, the only windowing API that ships there, has no list control or
//!   any other widget (see ui-list).
//! The Save step is the function the Save button would run, called directly (as a UI test would),
//! so no input events are synthesised.
//!
//! HTTP (third-party variant net-reqwest): customer A's requests (GET /customers and PUT A) go
//! through reqwest's blocking client, built without TLS (the records server is plain HTTP); it
//! keeps the connection alive, so the PUT reuses the GET's connection. Customer B stays the
//! hand-written HTTP/1.1 exchange over `std::net::TcpStream` with `Connection: close`, as the task
//! asks. JSON: the std row's small hand-written recursive-descent parser and string escaper. The GUI
//! code is the std row's, unchanged.

use std::env;
use std::fmt::Write as _;
use std::fs;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::TcpStream;

// ---------------------------------------------------------------- JSON

/// A parsed JSON value; numbers keep their text, objects their member order.
#[derive(Debug)]
enum Json {
    Null,
    Bool(bool),
    Num(String),
    Str(String),
    Arr(Vec<Json>),
    Obj(Vec<(String, Json)>),
}

impl Json {
    fn parse(text: &[u8]) -> Option<Json> {
        let mut p = JsonParser { s: text, i: 0 };
        p.ws();
        let v = p.value()?;
        p.ws();
        if p.i == text.len() { Some(v) } else { None }
    }

    /// The member `key` of an object (the last one if repeated).
    fn get(&self, key: &str) -> Option<&Json> {
        match self {
            Json::Obj(members) => members.iter().rev().find(|(k, _)| k == key).map(|(_, v)| v),
            _ => None,
        }
    }

    /// An integer: a number without fraction or exponent (saturated to the i64 range).
    fn as_int(&self) -> Option<i64> {
        match self {
            Json::Num(t) if !t.contains(['.', 'e', 'E']) => Some(t.parse().unwrap_or(if t.starts_with('-') { i64::MIN } else { i64::MAX })),
            _ => None,
        }
    }

    fn as_str(&self) -> Option<&str> {
        match self {
            Json::Str(s) => Some(s),
            _ => None,
        }
    }
}

struct JsonParser<'a> {
    s: &'a [u8],
    i: usize,
}

impl JsonParser<'_> {
    fn ws(&mut self) {
        while matches!(self.s.get(self.i), Some(b' ' | b'\t' | b'\n' | b'\r')) {
            self.i += 1;
        }
    }

    fn eat(&mut self, c: u8) -> bool {
        if self.s.get(self.i) == Some(&c) {
            self.i += 1;
            true
        } else {
            false
        }
    }

    fn value(&mut self) -> Option<Json> {
        match *self.s.get(self.i)? {
            b'{' => {
                self.i += 1;
                let mut members = Vec::new();
                self.ws();
                if !self.eat(b'}') {
                    loop {
                        self.ws();
                        let key = self.string()?;
                        self.ws();
                        if !self.eat(b':') {
                            return None;
                        }
                        self.ws();
                        members.push((key, self.value()?));
                        self.ws();
                        if self.eat(b'}') {
                            break;
                        }
                        if !self.eat(b',') {
                            return None;
                        }
                    }
                }
                Some(Json::Obj(members))
            }
            b'[' => {
                self.i += 1;
                let mut items = Vec::new();
                self.ws();
                if !self.eat(b']') {
                    loop {
                        self.ws();
                        items.push(self.value()?);
                        self.ws();
                        if self.eat(b']') {
                            break;
                        }
                        if !self.eat(b',') {
                            return None;
                        }
                    }
                }
                Some(Json::Arr(items))
            }
            b'"' => Some(Json::Str(self.string()?)),
            b't' => self.word(b"true", Json::Bool(true)),
            b'f' => self.word(b"false", Json::Bool(false)),
            b'n' => self.word(b"null", Json::Null),
            _ => self.number(),
        }
    }

    fn word(&mut self, w: &[u8], v: Json) -> Option<Json> {
        if self.s[self.i..].starts_with(w) {
            self.i += w.len();
            Some(v)
        } else {
            None
        }
    }

    fn digits(&mut self) -> usize {
        let start = self.i;
        while self.s.get(self.i).is_some_and(u8::is_ascii_digit) {
            self.i += 1;
        }
        self.i - start
    }

    /// -?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?
    fn number(&mut self) -> Option<Json> {
        let start = self.i;
        self.eat(b'-');
        let int_start = self.i;
        let n = self.digits();
        if n == 0 || (n > 1 && self.s[int_start] == b'0') {
            return None;
        }
        if self.eat(b'.') && self.digits() == 0 {
            return None;
        }
        if self.eat(b'e') || self.eat(b'E') {
            if !self.eat(b'+') {
                self.eat(b'-');
            }
            if self.digits() == 0 {
                return None;
            }
        }
        Some(Json::Num(String::from_utf8(self.s[start..self.i].to_vec()).ok()?))
    }

    fn hex4(&mut self) -> Option<u32> {
        let h = self.s.get(self.i..self.i + 4)?;
        if !h.iter().all(u8::is_ascii_hexdigit) {
            return None; // from_str_radix alone would also take a sign ("+abc")
        }
        self.i += 4;
        u32::from_str_radix(std::str::from_utf8(h).ok()?, 16).ok()
    }

    fn string(&mut self) -> Option<String> {
        if !self.eat(b'"') {
            return None;
        }
        let mut out: Vec<u8> = Vec::new();
        loop {
            let start = self.i;
            while self.s.get(self.i).is_some_and(|&c| c != b'"' && c != b'\\' && c >= 0x20) {
                self.i += 1;
            }
            out.extend_from_slice(&self.s[start..self.i]);
            match *self.s.get(self.i)? {
                b'"' => {
                    self.i += 1;
                    return String::from_utf8(out).ok();
                }
                b'\\' => {
                    self.i += 1;
                    let c = *self.s.get(self.i)?;
                    self.i += 1;
                    let ch = match c {
                        b'"' => '"',
                        b'\\' => '\\',
                        b'/' => '/',
                        b'b' => '\u{8}',
                        b'f' => '\u{c}',
                        b'n' => '\n',
                        b'r' => '\r',
                        b't' => '\t',
                        b'u' => {
                            let hi = self.hex4()?;
                            let cp = if (0xD800..0xDC00).contains(&hi) && self.s[self.i..].starts_with(b"\\u") {
                                self.i += 2;
                                let lo = self.hex4()?;
                                if !(0xDC00..0xE000).contains(&lo) {
                                    return None;
                                }
                                0x10000 + ((hi - 0xD800) << 10) + (lo - 0xDC00)
                            } else {
                                hi
                            };
                            char::from_u32(cp)? // a lone surrogate is rejected
                        }
                        _ => return None,
                    };
                    let mut tmp = [0u8; 4];
                    out.extend_from_slice(ch.encode_utf8(&mut tmp).as_bytes());
                }
                _ => return None, // a raw control character
            }
        }
    }
}

/// Appends `s` as a JSON string literal.
fn json_str(out: &mut String, s: &str) {
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
}

// ---------------------------------------------------------------- HTTP client (reqwest)

/// One request through reqwest's blocking client; returns the status and the body.
fn client_request(client: &reqwest::blocking::Client, addr: &str, method: reqwest::Method, path: &str, body: Option<Vec<u8>>) -> reqwest::Result<(u16, Vec<u8>)> {
    let mut req = client.request(method, format!("http://{addr}{path}"));
    if let Some(b) = body {
        req = req.header(reqwest::header::CONTENT_TYPE, "application/json").body(b);
    }
    let resp = req.send()?;
    let status = resp.status().as_u16();
    Ok((status, resp.bytes()?.to_vec()))
}

// ---------------------------------------------------------------- HTTP over a raw socket

/// Sends one HTTP/1.1 request on a new connection; returns the status and the body.
fn http(addr: &str, method: &str, path: &str, body: Option<&[u8]>) -> io::Result<(u16, Vec<u8>)> {
    let mut stream = TcpStream::connect(addr)?;
    let mut req = format!("{method} {path} HTTP/1.1\r\nHost: {addr}\r\n");
    if let Some(b) = body {
        write!(req, "Content-Type: application/json\r\nContent-Length: {}\r\n", b.len()).unwrap();
    }
    req.push_str("Connection: close\r\n\r\n");
    let mut bytes = req.into_bytes();
    bytes.extend_from_slice(body.unwrap_or_default());
    stream.write_all(&bytes)?;

    let mut reader = BufReader::new(stream);
    let mut line = String::new();
    reader.read_line(&mut line)?; // "HTTP/1.1 200 OK"
    let bad = || io::Error::new(io::ErrorKind::InvalidData, "bad HTTP response");
    let status: u16 = line.split_whitespace().nth(1).and_then(|s| s.parse().ok()).ok_or_else(bad)?;
    let mut length: Option<usize> = None;
    loop {
        line.clear();
        if reader.read_line(&mut line)? == 0 || line.trim_end().is_empty() {
            break;
        }
        if let Some((name, value)) = line.split_once(':') {
            if name.trim().eq_ignore_ascii_case("content-length") {
                length = Some(value.trim().parse().map_err(|_| bad())?);
            }
        }
    }
    let mut out = Vec::new();
    match length {
        Some(n) => {
            out.resize(n, 0);
            reader.read_exact(&mut out)?;
        }
        None => {
            reader.read_to_end(&mut out)?;
        }
    }
    Ok((status, out))
}

// ---------------------------------------------------------------- data and validation

/// The six editable values as the widgets hold them.
#[derive(Clone, Default)]
struct Values {
    name: String,
    email: String,
    phone: String,
    credit_limit: String,
    active: bool,
    notes: String,
}

impl Values {
    fn from_record(c: &Json) -> Option<Values> {
        let s = |k: &str| c.get(k).and_then(Json::as_str).map(str::to_string);
        Some(Values {
            name: s("name")?,
            email: s("email")?,
            phone: s("phone")?,
            credit_limit: c.get("credit_limit")?.as_int()?.to_string(),
            active: matches!(c.get("active")?, Json::Bool(true)),
            notes: s("notes")?,
        })
    }

    /// The PUT body: the seven fields in contract order, credit_limit as a JSON integer.
    fn put_body(&self, id: i64) -> Vec<u8> {
        let mut s = format!("{{\"id\":{id},\"name\":");
        json_str(&mut s, &self.name);
        s.push_str(",\"email\":");
        json_str(&mut s, &self.email);
        s.push_str(",\"phone\":");
        json_str(&mut s, &self.phone);
        let limit: i64 = self.credit_limit.parse().unwrap_or(0);
        write!(s, ",\"credit_limit\":{limit},\"active\":{},\"notes\":", self.active).unwrap();
        json_str(&mut s, &self.notes);
        s.push('}');
        s.into_bytes()
    }
}

/// The rules shared with biz-web; returns the failing fields in order.
fn validate(v: &Values) -> Vec<&'static str> {
    let mut errors = Vec::new();
    if !(1..=100).contains(&v.name.chars().count()) {
        errors.push("name");
    }
    let ok_email = match v.email.split_once('@') {
        Some((local, domain)) if !local.is_empty() && !domain.contains('@') => {
            let mut inner = domain.chars();
            inner.next();
            inner.next_back();
            inner.as_str().contains('.')
        }
        _ => false,
    };
    if !ok_email {
        errors.push("email");
    }
    let c = &v.credit_limit;
    if !((1..=7).contains(&c.len()) && c.bytes().all(|b| b.is_ascii_digit()) && c.parse::<u32>().is_ok_and(|n| n <= 1_000_000)) {
        errors.push("credit_limit");
    }
    errors
}

/// Escapes a printed value: backslash, newline and tab become two characters each.
fn esc(s: &str) -> String {
    s.replace('\\', "\\\\").replace('\n', "\\n").replace('\t', "\\t")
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

// ---------------------------------------------------------------- Windows: Win32

#[cfg(windows)]
mod gui {
    use crate::Values;
    use std::ffi::c_void;
    use std::ptr::{null, null_mut};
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
        fn TranslateMessage(msg: *const Msg) -> i32;
        fn DispatchMessageW(msg: *const Msg) -> isize;
        fn LoadCursorW(instance: *mut c_void, name: *const u16) -> *mut c_void;
        fn AdjustWindowRect(rect: *mut Rect, style: u32, menu: i32) -> i32;
        fn SetWindowTextW(hwnd: Hwnd, text: *const u16) -> i32;
        fn GetWindowTextW(hwnd: Hwnd, buf: *mut u16, max: i32) -> i32;
        fn GetWindowTextLengthW(hwnd: Hwnd) -> i32;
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
    const WS_BORDER: u32 = 0x0080_0000;
    const WS_VSCROLL: u32 = 0x0020_0000;
    const WS_TABSTOP: u32 = 0x0001_0000;
    const ES_MULTILINE: u32 = 0x0004;
    const ES_AUTOVSCROLL: u32 = 0x0040;
    const ES_AUTOHSCROLL: u32 = 0x0080;
    const ES_WANTRETURN: u32 = 0x1000;
    const BS_AUTOCHECKBOX: u32 = 0x0003;
    const LBS_NOTIFY: u32 = 0x0001;
    const CW_USEDEFAULT: i32 = i32::MIN;
    const SW_SHOW: i32 = 5;
    const WM_PAINT: u32 = 0x000F;
    const WM_SETREDRAW: u32 = 0x000B;
    const WM_TIMER: u32 = 0x0113;
    const PM_REMOVE: u32 = 1;
    const RDW_INVALIDATE: u32 = 0x0001;
    const RDW_ALLCHILDREN: u32 = 0x0080;
    const RDW_UPDATENOW: u32 = 0x0100;
    const IDC_ARROW: usize = 32512;
    const COLOR_WINDOW: usize = 5;
    const BM_GETCHECK: u32 = 0x00F0;
    const BM_SETCHECK: u32 = 0x00F1;
    const LB_ADDSTRING: u32 = 0x0180;
    const LB_INSERTSTRING: u32 = 0x0181;
    const LB_DELETESTRING: u32 = 0x0182;
    const LB_SETCURSEL: u32 = 0x0186;
    const LB_GETTEXT: u32 = 0x0189;
    const LB_GETTEXTLEN: u32 = 0x018A;
    const LB_GETCOUNT: u32 = 0x018B;
    const LB_INITSTORAGE: u32 = 0x01A8;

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

    fn send(hwnd: Hwnd, msg: u32, wparam: usize, lparam: isize) -> isize {
        unsafe { SendMessageW(hwnd, msg, wparam, lparam) }
    }

    fn set_text(hwnd: Hwnd, s: &str) {
        unsafe { SetWindowTextW(hwnd, wide(s).as_ptr()) };
    }

    fn get_text(hwnd: Hwnd) -> String {
        let n = unsafe { GetWindowTextLengthW(hwnd) }.max(0) as usize;
        let mut buf = vec![0u16; n + 1];
        let got = unsafe { GetWindowTextW(hwnd, buf.as_mut_ptr(), buf.len() as i32) }.max(0) as usize;
        String::from_utf16_lossy(&buf[..got])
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

    /// The main window and its controls.
    pub struct Window {
        hwnd: Hwnd,
        list: Hwnd,
        id_label: Hwnd,
        name: Hwnd,
        email: Hwnd,
        phone: Hwnd,
        credit: Hwnd,
        notes: Hwnd,
        active: Hwnd,
    }

    impl Window {
        fn child(hwnd: Hwnd, instance: *mut c_void, class: &str, text: &str, style: u32, x: i32, y: i32, w: i32, h: i32) -> Result<Hwnd, String> {
            let h = unsafe {
                CreateWindowExW(0, wide(class).as_ptr(), wide(text).as_ptr(), style | WS_CHILD | WS_VISIBLE, x, y, w, h, hwnd, null_mut(), instance, null_mut())
            };
            if h.is_null() { Err(format!("CreateWindowExW {class} failed")) } else { Ok(h) }
        }

        /// Creates the "Customers" window (800x600 client area) with the list and the form.
        pub fn new(items: &[String]) -> Result<Window, String> {
            let instance = unsafe { GetModuleHandleW(null()) };
            let class_name = wide("BenchCustomers");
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
                menu_name: null(),
                class_name: class_name.as_ptr(),
                icon_sm: null_mut(),
            };
            if unsafe { RegisterClassExW(&wc) } == 0 {
                return Err("RegisterClassExW failed".into());
            }
            let mut r = Rect { left: 0, top: 0, right: 800, bottom: 600 };
            unsafe { AdjustWindowRect(&mut r, WS_OVERLAPPEDWINDOW, 0) };
            let hwnd = unsafe {
                CreateWindowExW(0, class_name.as_ptr(), wide("Customers").as_ptr(), WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
                                r.right - r.left, r.bottom - r.top, null_mut(), null_mut(), instance, null_mut())
            };
            if hwnd.is_null() {
                return Err("CreateWindowExW failed".into());
            }
            let c = |class: &str, text: &str, style: u32, x: i32, y: i32, w: i32, h: i32| Window::child(hwnd, instance, class, text, style, x, y, w, h);
            let list = c("LISTBOX", "", WS_BORDER | WS_VSCROLL | LBS_NOTIFY, 10, 10, 300, 580)?;
            for (i, label) in ["Id", "Name", "Email", "Phone", "Credit limit", "Notes"].iter().enumerate() {
                c("STATIC", label, 0, 330, 14 + i as i32 * 36, 100, 20)?;
            }
            let edit = WS_BORDER | WS_TABSTOP | ES_AUTOHSCROLL;
            let w = Window {
                hwnd,
                list,
                id_label: c("STATIC", "", 0, 440, 14, 200, 20)?,
                name: c("EDIT", "", edit, 440, 46, 340, 24)?,
                email: c("EDIT", "", edit, 440, 82, 340, 24)?,
                phone: c("EDIT", "", edit, 440, 118, 340, 24)?,
                credit: c("EDIT", "", edit, 440, 154, 340, 24)?,
                notes: c("EDIT", "", WS_BORDER | WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN, 440, 190, 340, 200)?,
                active: c("BUTTON", "Active", WS_TABSTOP | BS_AUTOCHECKBOX, 440, 400, 200, 24)?,
            };
            c("BUTTON", "Save", WS_TABSTOP, 440, 440, 100, 32)?;

            // Bulk load: no redraw until the end.
            let total: usize = items.iter().map(|s| s.encode_utf16().count() + 1).sum();
            send(list, WM_SETREDRAW, 0, 0);
            send(list, LB_INITSTORAGE, items.len(), (total * 2) as isize);
            for s in items {
                send(list, LB_ADDSTRING, 0, wide(s).as_ptr() as isize);
            }
            send(list, WM_SETREDRAW, 1, 0);
            Ok(w)
        }

        /// Shows the window and waits until it has been painted.
        pub fn show(&self) -> Result<(), String> {
            unsafe {
                ShowWindow(self.hwnd, SW_SHOW);
                UpdateWindow(self.hwnd);
                RedrawWindow(self.hwnd, null(), null_mut(), RDW_INVALIDATE | RDW_UPDATENOW | RDW_ALLCHILDREN);
            }
            pump_messages();
            if PAINTED.load(Ordering::Relaxed) { Ok(()) } else { Err("window was not painted".into()) }
        }

        pub fn select(&self, index: usize) {
            send(self.list, LB_SETCURSEL, index, 0);
        }

        pub fn set_id_label(&self, text: &str) {
            set_text(self.id_label, text);
        }

        pub fn set_name(&self, s: &str) {
            set_text(self.name, s);
        }
        pub fn set_email(&self, s: &str) {
            set_text(self.email, s);
        }
        pub fn set_phone(&self, s: &str) {
            set_text(self.phone, s);
        }
        pub fn set_credit(&self, s: &str) {
            set_text(self.credit, s);
        }
        pub fn set_active(&self, on: bool) {
            send(self.active, BM_SETCHECK, usize::from(on), 0);
        }
        /// The multi-line edit uses "\r\n" line breaks.
        pub fn set_notes(&self, s: &str) {
            set_text(self.notes, &s.replace('\n', "\r\n"));
        }

        /// The six values, read back from the widgets.
        pub fn read(&self) -> Values {
            Values {
                name: get_text(self.name),
                email: get_text(self.email),
                phone: get_text(self.phone),
                credit_limit: get_text(self.credit),
                active: send(self.active, BM_GETCHECK, 0, 0) == 1,
                notes: get_text(self.notes).replace("\r\n", "\n"),
            }
        }

        /// Replaces the text of list item `i` (a list box has no "set text": delete + insert).
        pub fn set_item(&self, i: usize, s: &str) {
            send(self.list, LB_DELETESTRING, i, 0);
            send(self.list, LB_INSERTSTRING, i, wide(s).as_ptr() as isize);
            send(self.list, LB_SETCURSEL, i, 0);
        }

        pub fn item(&self, i: usize) -> String {
            let n = send(self.list, LB_GETTEXTLEN, i, 0).max(0) as usize;
            let mut buf = vec![0u16; n + 1];
            let got = send(self.list, LB_GETTEXT, i, buf.as_mut_ptr() as isize).max(0) as usize;
            String::from_utf16_lossy(&buf[..got])
        }

        pub fn count(&self) -> usize {
            send(self.list, LB_GETCOUNT, 0, 0).max(0) as usize
        }

        pub fn title(&self) -> String {
            get_text(self.hwnd)
        }

        pub fn id_label(&self) -> String {
            get_text(self.id_label)
        }

        pub fn settle(&self) {
            pump_messages();
        }

        /// Screenshots only: keeps the window up with the message loop running for `ms`.
        pub fn hold(&self, ms: u32) {
            unsafe {
                SetTimer(self.hwnd, 1, ms, null());
                let mut msg: Msg = std::mem::zeroed();
                while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 && !(msg.message == WM_TIMER && msg.hwnd == self.hwnd) {
                    TranslateMessage(&msg);
                    DispatchMessageW(&msg);
                }
                KillTimer(self.hwnd, 1);
            }
        }

        pub fn close(self) {
            unsafe { DestroyWindow(self.hwnd) }; // also destroys the child controls
            pump_messages();
        }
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

    pub fn rect(x: f64, y: f64, w: f64, h: f64) -> NSRect {
        NSRect { x, y, w, h }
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
    use crate::Values;
    use crate::objc::*;
    use std::ffi::c_void;
    use std::ptr::null_mut;
    use std::sync::Mutex;

    /// The list items, read by the table's data source.
    static ITEMS: Mutex<Vec<String>> = Mutex::new(Vec::new());

    extern "C" fn rows_in_table(_this: Id, _cmd: Sel, _table: Id) -> isize {
        ITEMS.lock().unwrap().len() as isize
    }

    extern "C" fn value_for_row(_this: Id, _cmd: Sel, _table: Id, _column: Id, row: isize) -> Id {
        match ITEMS.lock().unwrap().get(row as usize) {
            Some(text) => unsafe { nsstring(text) },
            None => null_mut(),
        }
    }

    pub struct Window {
        app: Id,
        pool: Id,
        win: Id,
        table: Id,
        id_label: Id,
        name: Id,
        email: Id,
        phone: Id,
        credit: Id,
        active: Id,
        notes: Id,
    }

    unsafe fn label(content: Id, text: &str, frame: NSRect) -> Id {
        unsafe {
            let l = send!(Id, class("NSTextField"), "labelWithString:", nsstring(text) => Id);
            send!((), l, "setFrame:", frame => NSRect);
            send!((), content, "addSubview:", l => Id);
            l
        }
    }

    unsafe fn field(content: Id, frame: NSRect) -> Id {
        unsafe {
            let f = send!(Id, send!(Id, class("NSTextField"), "alloc"), "initWithFrame:", frame => NSRect);
            send!((), content, "addSubview:", f => Id);
            f
        }
    }

    impl Window {
        pub fn new(items: &[String]) -> Result<Window, String> {
            *ITEMS.lock().unwrap() = items.to_vec();
            unsafe {
                NSApplicationLoad();
                let pool = send!(Id, send!(Id, class("NSAutoreleasePool"), "alloc"), "init");
                let app = send!(Id, class("NSApplication"), "sharedApplication");
                send!(i8, app, "setActivationPolicy:", 0 => isize);
                send!((), app, "finishLaunching");

                // A data source class built at run time: NSTableView's standard model for a list.
                let source_class = objc_allocateClassPair(class("NSObject"), c"BenchCustomerSource".as_ptr(), 0);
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

                let win = send!(Id, class("NSWindow"), "alloc");
                let win = send!(Id, win, "initWithContentRect:styleMask:backing:defer:", rect(0.0, 0.0, 800.0, 600.0) => NSRect, 1 | 2 | 4 => usize, 2 => usize, 0 => i8);
                send!((), win, "setReleasedWhenClosed:", 0 => i8);
                send!((), win, "setTitle:", nsstring("Customers") => Id);
                let content = send!(Id, win, "contentView");

                // The list: an NSTableView in an NSScrollView (AppKit's y axis points up).
                let list_frame = rect(10.0, 10.0, 300.0, 580.0);
                let table = send!(Id, send!(Id, class("NSTableView"), "alloc"), "initWithFrame:", list_frame => NSRect);
                let column = send!(Id, send!(Id, class("NSTableColumn"), "alloc"), "initWithIdentifier:", nsstring("item") => Id);
                send!((), column, "setWidth:", 280.0 => f64);
                send!((), table, "addTableColumn:", column => Id);
                send!((), table, "setHeaderView:", null_mut::<c_void>() => Id);
                send!((), table, "setDataSource:", source => Id);
                let scroll = send!(Id, send!(Id, class("NSScrollView"), "alloc"), "initWithFrame:", list_frame => NSRect);
                send!((), scroll, "setHasVerticalScroller:", 1 => i8);
                send!((), scroll, "setDocumentView:", table => Id);
                send!((), content, "addSubview:", scroll => Id);
                send!((), table, "reloadData");

                // The form: labels on the left, fields on the right, top to bottom.
                let row_y = |i: usize| 600.0 - 40.0 - 36.0 * i as f64;
                for (i, text) in ["Id", "Name", "Email", "Phone", "Credit limit", "Notes"].iter().enumerate() {
                    label(content, text, rect(330.0, row_y(i), 100.0, 22.0));
                }
                let id_label = label(content, "", rect(440.0, row_y(0), 200.0, 22.0));
                let name = field(content, rect(440.0, row_y(1), 340.0, 24.0));
                let email = field(content, rect(440.0, row_y(2), 340.0, 24.0));
                let phone = field(content, rect(440.0, row_y(3), 340.0, 24.0));
                let credit = field(content, rect(440.0, row_y(4), 340.0, 24.0));
                let notes_frame = rect(440.0, row_y(5) - 176.0, 340.0, 200.0);
                let notes = send!(Id, send!(Id, class("NSTextView"), "alloc"), "initWithFrame:", notes_frame => NSRect);
                let notes_scroll = send!(Id, send!(Id, class("NSScrollView"), "alloc"), "initWithFrame:", notes_frame => NSRect);
                send!((), notes_scroll, "setHasVerticalScroller:", 1 => i8);
                send!((), notes_scroll, "setDocumentView:", notes => Id);
                send!((), content, "addSubview:", notes_scroll => Id);
                let no_sel: Sel = std::ptr::null();
                let active = send!(Id, class("NSButton"), "checkboxWithTitle:target:action:", nsstring("Active") => Id, null_mut::<c_void>() => Id, no_sel => Sel);
                send!((), active, "setFrame:", rect(440.0, 130.0, 200.0, 24.0) => NSRect);
                send!((), content, "addSubview:", active => Id);
                let save = send!(Id, class("NSButton"), "buttonWithTitle:target:action:", nsstring("Save") => Id, null_mut::<c_void>() => Id, no_sel => Sel);
                send!((), save, "setFrame:", rect(440.0, 80.0, 100.0, 32.0) => NSRect);
                send!((), content, "addSubview:", save => Id);

                Ok(Window { app, pool, win, table, id_label, name, email, phone, credit, active, notes })
            }
        }

        pub fn show(&self) -> Result<(), String> {
            unsafe {
                send!((), self.win, "center");
                send!((), self.win, "makeKeyAndOrderFront:", null_mut::<c_void>() => Id);
                send!((), self.app, "activateIgnoringOtherApps:", 1 => i8);
                send!((), self.win, "display"); // draws the window and its views now
                send!((), self.win, "displayIfNeeded");
                run_events(self.app, 0.0);
            }
            Ok(())
        }

        pub fn select(&self, index: usize) {
            unsafe {
                let set = send!(Id, class("NSIndexSet"), "indexSetWithIndex:", index => usize);
                send!((), self.table, "selectRowIndexes:byExtendingSelection:", set => Id, 0 => i8);
                send!((), self.table, "scrollRowToVisible:", index as isize => isize);
            }
        }

        fn set(&self, f: Id, s: &str) {
            unsafe { send!((), f, "setStringValue:", nsstring(s) => Id) };
        }

        fn get(&self, f: Id) -> String {
            unsafe { to_string(send!(Id, f, "stringValue")) }
        }

        pub fn set_id_label(&self, s: &str) {
            self.set(self.id_label, s);
        }
        pub fn set_name(&self, s: &str) {
            self.set(self.name, s);
        }
        pub fn set_email(&self, s: &str) {
            self.set(self.email, s);
        }
        pub fn set_phone(&self, s: &str) {
            self.set(self.phone, s);
        }
        pub fn set_credit(&self, s: &str) {
            self.set(self.credit, s);
        }
        pub fn set_active(&self, on: bool) {
            unsafe { send!((), self.active, "setState:", isize::from(on) => isize) };
        }
        pub fn set_notes(&self, s: &str) {
            unsafe { send!((), self.notes, "setString:", nsstring(s) => Id) };
        }

        pub fn read(&self) -> Values {
            unsafe {
                Values {
                    name: self.get(self.name),
                    email: self.get(self.email),
                    phone: self.get(self.phone),
                    credit_limit: self.get(self.credit),
                    active: send!(isize, self.active, "state") == 1,
                    notes: to_string(send!(Id, self.notes, "string")),
                }
            }
        }

        pub fn set_item(&self, i: usize, s: &str) {
            ITEMS.lock().unwrap()[i] = s.to_string();
            unsafe {
                let rows = send!(Id, class("NSIndexSet"), "indexSetWithIndex:", i => usize);
                let cols = send!(Id, class("NSIndexSet"), "indexSetWithIndex:", 0usize => usize);
                send!((), self.table, "reloadDataForRowIndexes:columnIndexes:", rows => Id, cols => Id);
            }
            self.select(i);
        }

        /// The text the table shows for row `i`: its prepared cell, filled from the data source.
        pub fn item(&self, i: usize) -> String {
            unsafe {
                let cell = send!(Id, self.table, "preparedCellAtColumn:row:", 0 => isize, i as isize => isize);
                if cell.is_null() { String::new() } else { to_string(send!(Id, cell, "stringValue")) }
            }
        }

        pub fn count(&self) -> usize {
            unsafe { send!(isize, self.table, "numberOfRows") as usize }
        }

        pub fn title(&self) -> String {
            unsafe { to_string(send!(Id, self.win, "title")) }
        }

        pub fn id_label(&self) -> String {
            self.get(self.id_label)
        }

        pub fn settle(&self) {
            unsafe {
                send!((), self.win, "displayIfNeeded");
                run_events(self.app, 0.0);
            }
        }

        /// Screenshots only: keeps the window up with the event loop running for `ms`.
        pub fn hold(&self, ms: u32) {
            unsafe { run_events(self.app, f64::from(ms) / 1000.0) };
        }

        pub fn close(self) {
            unsafe {
                send!((), self.win, "close");
                send!((), self.pool, "drain");
            }
        }
    }
}

#[cfg(not(any(windows, target_os = "macos")))]
compile_error!("biz-desktop is implemented for Windows (Win32) and macOS (AppKit) only: Xlib has no list control");

// ---------------------------------------------------------------- the program

/// Puts one value from the edits file into its widget.
fn set_field(w: &gui::Window, field: &str, value: &Json) -> Result<(), String> {
    if field == "active" {
        let Json::Bool(on) = value else { return Err("active is not a boolean".into()) };
        w.set_active(*on);
        return Ok(());
    }
    let s = value.as_str().ok_or_else(|| format!("{field} is not a string"))?;
    match field {
        "name" => w.set_name(s),
        "email" => w.set_email(s),
        "phone" => w.set_phone(s),
        "credit_limit" => w.set_credit(s),
        "notes" => w.set_notes(s),
        _ => return Err(format!("unknown field {field}")),
    }
    Ok(())
}

fn set_fields(w: &gui::Window, fields: Option<&Json>) -> Result<(), String> {
    let Some(Json::Obj(members)) = fields else { return Err("edit is not an object".into()) };
    members.iter().try_for_each(|(k, v)| set_field(w, k, v))
}

/// Selects item id-1 and fills the form from a record.
fn fill(w: &gui::Window, id: i64, v: &Values) {
    w.select((id - 1) as usize);
    w.set_id_label(&id.to_string());
    w.set_name(&v.name);
    w.set_email(&v.email);
    w.set_phone(&v.phone);
    w.set_credit(&v.credit_limit);
    w.set_active(v.active);
    w.set_notes(&v.notes);
}

fn run(port: &str, edits_path: &str) -> Result<(), String> {
    let edits = Json::parse(&fs::read(edits_path).map_err(|e| format!("{edits_path}: {e}"))?).ok_or("edits file is not JSON")?;
    let edit_id = |who: &str| edits.get(who).and_then(|e| e.get("id")).and_then(Json::as_int).ok_or(format!("edits: {who}.id"));
    let (a, b) = (edit_id("a")?, edit_id("b")?);
    let addr = format!("127.0.0.1:{port}");
    let io_err = |e: io::Error| e.to_string();
    let client = reqwest::blocking::Client::new();
    let req_err = |e: reqwest::Error| e.to_string();

    // 1. Load the customers (HTTP client API).
    let (status, body) = client_request(&client, &addr, reqwest::Method::GET, "/customers", None).map_err(req_err)?;
    if status != 200 {
        return Err(format!("GET /customers: status {status}"));
    }
    let file = Json::parse(&body).ok_or("GET /customers: not JSON")?;
    let Some(Json::Arr(customers)) = file.get("customers") else { return Err("GET /customers: no customers array".into()) };
    let mut items = Vec::with_capacity(customers.len());
    for c in customers {
        let id = c.get("id").and_then(Json::as_int).ok_or("customer id")?;
        items.push(format!("{id} {}", c.get("name").and_then(Json::as_str).ok_or("customer name")?));
    }

    // 2. The window.
    let w = gui::Window::new(&items)?;
    w.show()?;

    // 3. Customer A.
    let record_a = customers.get((a - 1) as usize).and_then(Values::from_record).ok_or("customer A not loaded")?;
    fill(&w, a, &record_a);
    set_fields(&w, edits.get("a").and_then(|e| e.get("invalid")))?;
    let a_errors = validate(&w.read());
    if a_errors.is_empty() {
        return Err("customer A: the invalid edit passed validation".into());
    }
    set_fields(&w, edits.get("a").and_then(|e| e.get("valid")))?;
    let va = w.read();
    if !validate(&va).is_empty() {
        return Err("customer A: the valid edit was rejected".into());
    }
    let (a_status, _) = client_request(&client, &addr, reqwest::Method::PUT, &format!("/customers/{a}"), Some(va.put_body(a))).map_err(req_err)?;
    w.set_item((a - 1) as usize, &format!("{a} {}", va.name));

    // 4. Customer B (raw socket).
    w.select((b - 1) as usize);
    let (status, body) = http(&addr, "GET", &format!("/customers/{b}"), None).map_err(io_err)?;
    if status != 200 {
        return Err(format!("GET /customers/{b}: status {status}"));
    }
    let record_b = Json::parse(&body).as_ref().and_then(Values::from_record).ok_or("customer B: bad record")?;
    fill(&w, b, &record_b);
    set_fields(&w, edits.get("b").and_then(|e| e.get("valid")))?;
    let vb = w.read();
    if !validate(&vb).is_empty() {
        return Err("customer B: the valid edit was rejected".into());
    }
    let (b_status, _) = http(&addr, "PUT", &format!("/customers/{b}"), Some(&vb.put_body(b))).map_err(io_err)?;
    w.set_item((b - 1) as usize, &format!("{b} {}", vb.name));
    w.settle();

    // 5. Read everything back from the widgets.
    let form = w.read();
    let mut out = String::new();
    writeln!(out, "window={}\ncustomers={}", esc(&w.title()), w.count()).unwrap();
    writeln!(out, "a.id={a}\na.errors={}\na.status={a_status}\nb.id={b}\nb.status={b_status}", a_errors.join(",")).unwrap();
    writeln!(out, "list.a={}\nlist.b={}\nform.id={}", esc(&w.item((a - 1) as usize)), esc(&w.item((b - 1) as usize)), esc(&w.id_label())).unwrap();
    writeln!(out, "form.name={}\nform.email={}\nform.phone={}\nform.credit_limit={}\nform.active={}\nform.notes={}",
             esc(&form.name), esc(&form.email), esc(&form.phone), esc(&form.credit_limit), form.active, esc(&form.notes)).unwrap();
    emit(&out);

    // Screenshots only (bench shots): keep the window up with the event loop running.
    if let Some(ms) = hold_ms() {
        w.hold(ms);
    }
    w.close();
    Ok(())
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 3 {
        eprintln!("usage: biz-desktop port edits-path");
        std::process::exit(2);
    }
    if let Err(e) = run(&args[1], &args[2]) {
        eprintln!("biz-desktop: {e}");
        std::process::exit(1);
    }
}
