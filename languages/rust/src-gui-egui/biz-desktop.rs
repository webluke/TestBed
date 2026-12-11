//! Task: biz-desktop - customer records desktop client: load customers from the records server,
//! show them in a list and an edit form, validate and save two edits, read the widgets back.
//!
//! GUI (third-party variant gui-egui): eframe/egui in an 800x600 window titled "Customers". The
//! list is egui's standard long list, a vertical `ScrollArea` with `show_rows` of
//! `selectable_label`s over the item texts (only the visible rows are laid out); the form is a
//! `Grid` with an id label, four single-line `TextEdit`s, a check box, a multi-line `TextEdit` and
//! a Save button. egui is immediate mode, so the program runs as a small state machine, one step
//! per frame, starting with the second frame (the first has been painted by then):
//! * values go into the text fields the way an accessibility client sets them: an AccessKit
//!   `SetValue` action request per field, injected into the next frame's input
//!   (`raw_input_hook`), which the `TextEdit` itself applies to its buffer; the check box state and
//!   the id label are set directly;
//! * values are read back from the widgets' AccessKit nodes after they were laid out (text field
//!   value, check box toggled state, label text), and the window title from the OS window;
//! * the item count comes from the list's content height (total rows x row pitch), and the item
//!   texts from the rows' data source (rows outside the view have no node).
//! The Save step is the function the Save button would run, called directly.
//!
//! HTTP: Rust's standard library has no HTTP client, so all four requests are hand-written
//! HTTP/1.1 over `std::net::TcpStream` with `Connection: close`, as in the std row (the net-reqwest
//! variant uses a client library for customer A). JSON: the std row's hand-written parser.

use eframe::egui;
use egui::accesskit;
use std::env;
use std::fmt::Write as _;
use std::fs;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::TcpStream;
use std::time::{Duration, Instant};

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

// ---------------------------------------------------------------- the window

const FIELDS: [&str; 5] = ["name", "email", "phone", "credit_limit", "notes"];

/// What the form widgets reported in their AccessKit nodes this frame.
#[derive(Default)]
struct Readback {
    values: Values,
    id_label: String,
}

struct App {
    // widget state
    items: Vec<String>,
    selected: Option<usize>,
    scroll_to: Option<usize>,
    id_label: String,
    buffers: [String; 5], // the TextEdits' buffers, in FIELDS order
    active: bool,
    pending: Vec<(usize, String)>, // SetValue requests for the next frame: (field, text)
    text_ids: [egui::Id; 5],       // the text fields' widget ids, from the last frame
    // the script
    addr: String,
    edits: Json,
    customers: Json,
    a: i64,
    b: i64,
    step: u32,
    frame: u32,
    a_errors: Vec<&'static str>,
    a_status: u16,
    b_status: u16,
    hold_until: Option<Instant>,
    failed: Option<String>,
}

fn node_text(ctx: &egui::Context, id: egui::Id) -> String {
    ctx.accesskit_node_builder(id, |n| n.value().or(n.label()).unwrap_or_default().to_owned()).unwrap_or_default()
}

impl App {
    /// Queues SetValue requests for the text fields (the check box is set directly).
    fn set_values(&mut self, v: &Values) {
        for (i, text) in [&v.name, &v.email, &v.phone, &v.credit_limit, &v.notes].into_iter().enumerate() {
            self.pending.push((i, text.clone()));
        }
        self.active = v.active;
    }

    /// Queues the fields of an edit from the edits file.
    fn set_fields(&mut self, fields: Option<&Json>) -> Result<(), String> {
        let Some(Json::Obj(members)) = fields else { return Err("edit is not an object".into()) };
        for (k, v) in members {
            if k == "active" {
                let Json::Bool(on) = v else { return Err("active is not a boolean".into()) };
                self.active = *on;
                continue;
            }
            let i = FIELDS.iter().position(|f| f == k).ok_or_else(|| format!("unknown field {k}"))?;
            self.pending.push((i, v.as_str().ok_or_else(|| format!("{k} is not a string"))?.to_string()));
        }
        Ok(())
    }

    /// Selects item id-1 (scrolled into view) and fills the form from a record.
    fn fill(&mut self, id: i64, v: &Values) {
        self.select(id);
        self.id_label = id.to_string();
        self.set_values(v);
    }

    fn select(&mut self, id: i64) {
        self.selected = Some((id - 1) as usize);
        self.scroll_to = self.selected;
    }

    /// Lays out the list and the form; returns what the form's widgets report.
    fn draw(&mut self, ui: &mut egui::Ui) -> (Readback, usize) {
        let ctx = ui.ctx().clone();
        let row_height = ui.text_style_height(&egui::TextStyle::Body).max(ui.spacing().interact_size.y); // a selectable_label row
        let pitch = row_height + ui.spacing().item_spacing.y;
        let mut count = 0;
        egui::Panel::left("list").exact_size(300.0).show(ui, |ui| {
            let mut area = egui::ScrollArea::vertical().auto_shrink(false);
            if let Some(i) = self.scroll_to.take() {
                area = area.vertical_scroll_offset((i as f32 * pitch - 200.0).max(0.0));
            }
            let out = area.show_rows(ui, row_height, self.items.len(), |ui, rows| {
                for i in rows {
                    if ui.selectable_label(self.selected == Some(i), &self.items[i]).clicked() {
                        self.selected = Some(i);
                    }
                }
            });
            count = ((out.content_size.y + ui.spacing().item_spacing.y) / pitch).round() as usize;
        });
        let mut back = Readback::default();
        egui::CentralPanel::default().show(ui, |ui| {
            egui::Grid::new("form").num_columns(2).spacing([12.0, 8.0]).show(ui, |ui| {
                ui.label("Customer");
                let id_label = ui.label(&self.id_label);
                back.id_label = node_text(&ctx, id_label.id);
                ui.end_row();
                let labels = ["Name", "Email", "Phone", "Credit limit", "Notes"];
                let mut texts: [String; 5] = Default::default();
                for i in 0..5 {
                    if i == 4 {
                        ui.label("Active");
                        let check = ui.checkbox(&mut self.active, "");
                        back.values.active = ctx
                            .accesskit_node_builder(check.id, |n| n.toggled() == Some(accesskit::Toggled::True))
                            .unwrap_or(false);
                        ui.end_row();
                    }
                    ui.label(labels[i]);
                    let edit = if i == 4 {
                        egui::TextEdit::multiline(&mut self.buffers[i]).desired_rows(6)
                    } else {
                        egui::TextEdit::singleline(&mut self.buffers[i])
                    };
                    let r = ui.add(edit.id_salt(FIELDS[i]).desired_width(400.0));
                    self.text_ids[i] = r.id;
                    texts[i] = node_text(&ctx, r.id);
                    ui.end_row();
                }
                let [name, email, phone, credit_limit, notes] = texts;
                back.values = Values { name, email, phone, credit_limit, notes, active: back.values.active };
                ui.label("");
                let _ = ui.button("Save");
                ui.end_row();
            });
        });
        (back, count)
    }

    /// One step of the script; `form` is what the widgets reported this frame.
    fn script(&mut self, ctx: &egui::Context, form: Readback, count: usize) -> Result<(), String> {
        let io_err = |e: io::Error| e.to_string();
        let (a, b) = (self.a, self.b);
        match self.step {
            0 => {
                // 3.1 Customer A: select it and fill the form from the loaded record.
                let Some(Json::Arr(customers)) = self.customers.get("customers") else { return Err("no customers".into()) };
                let record = customers.get((a - 1) as usize).and_then(Values::from_record).ok_or("customer A not loaded")?;
                self.fill(a, &record);
            }
            1 => {
                // 3.2 The invalid edit.
                let edits = std::mem::replace(&mut self.edits, Json::Null);
                self.set_fields(edits.get("a").and_then(|e| e.get("invalid")))?;
                self.edits = edits;
            }
            2 => {
                self.a_errors = validate(&form.values);
                if self.a_errors.is_empty() {
                    return Err("customer A: the invalid edit passed validation".into());
                }
                // 3.3 The valid edit.
                let edits = std::mem::replace(&mut self.edits, Json::Null);
                self.set_fields(edits.get("a").and_then(|e| e.get("valid")))?;
                self.edits = edits;
            }
            3 => {
                let va = form.values;
                if !validate(&va).is_empty() {
                    return Err("customer A: the valid edit was rejected".into());
                }
                self.a_status = http(&self.addr, "PUT", &format!("/customers/{a}"), Some(&va.put_body(a))).map_err(io_err)?.0;
                self.items[(a - 1) as usize] = format!("{a} {}", va.name);
                // 4.1 Customer B: select it, load it over a raw socket, fill the form.
                self.select(b);
                let (status, body) = http(&self.addr, "GET", &format!("/customers/{b}"), None).map_err(io_err)?;
                if status != 200 {
                    return Err(format!("GET /customers/{b}: status {status}"));
                }
                let record = Json::parse(&body).as_ref().and_then(Values::from_record).ok_or("customer B: bad record")?;
                self.fill(b, &record);
            }
            4 => {
                // 4.2 B's valid edit.
                let edits = std::mem::replace(&mut self.edits, Json::Null);
                self.set_fields(edits.get("b").and_then(|e| e.get("valid")))?;
                self.edits = edits;
            }
            5 => {
                let vb = form.values;
                if !validate(&vb).is_empty() {
                    return Err("customer B: the valid edit was rejected".into());
                }
                self.b_status = http(&self.addr, "PUT", &format!("/customers/{b}"), Some(&vb.put_body(b))).map_err(io_err)?.0;
                self.items[(b - 1) as usize] = format!("{b} {}", vb.name);
            }
            6 => {
                // 5. Read everything back from the widgets.
                let title = ctx.input(|i| i.viewport().title.clone()).unwrap_or_default();
                let v = &form.values;
                let mut out = String::new();
                writeln!(out, "window={}\ncustomers={count}", esc(&title)).unwrap();
                writeln!(out, "a.id={a}\na.errors={}\na.status={}\nb.id={b}\nb.status={}", self.a_errors.join(","), self.a_status, self.b_status).unwrap();
                writeln!(out, "list.a={}\nlist.b={}\nform.id={}", esc(&self.items[(a - 1) as usize]), esc(&self.items[(b - 1) as usize]), esc(&form.id_label)).unwrap();
                writeln!(out, "form.name={}\nform.email={}\nform.phone={}\nform.credit_limit={}\nform.active={}\nform.notes={}",
                         esc(&v.name), esc(&v.email), esc(&v.phone), esc(&v.credit_limit), v.active, esc(&v.notes)).unwrap();
                emit(&out);
                // Screenshots only (bench shots): keep the window up with the event loop running.
                self.hold_until = hold_ms().map(|ms| Instant::now() + Duration::from_millis(u64::from(ms)));
            }
            _ => {}
        }
        self.step += 1;
        Ok(())
    }
}

impl eframe::App for App {
    /// Hands the queued SetValue requests to the text fields in this frame's input.
    fn raw_input_hook(&mut self, _ctx: &egui::Context, raw_input: &mut egui::RawInput) {
        for (field, text) in self.pending.drain(..) {
            raw_input.events.push(egui::Event::AccessKitActionRequest(accesskit::ActionRequest {
                action: accesskit::Action::SetValue,
                target_tree: accesskit::TreeId::ROOT,
                target_node: self.text_ids[field].accesskit_id(),
                data: Some(accesskit::ActionData::Value(text.into())),
            }));
        }
    }

    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        let ctx = ui.ctx().clone();
        let (form, count) = self.draw(ui);
        self.frame += 1;
        if self.frame >= 2 && self.step <= 6 && self.failed.is_none() {
            if let Err(e) = self.script(&ctx, form, count) {
                self.failed = Some(e);
            }
        }
        if self.failed.is_some() || (self.step > 6 && self.hold_until.is_none_or(|t| Instant::now() >= t)) {
            ctx.send_viewport_cmd(egui::ViewportCommand::Close);
        } else {
            ctx.request_repaint_after(Duration::from_millis(if self.step > 6 { 15 } else { 1 }));
        }
    }
}

fn run(port: &str, edits_path: &str) -> Result<(), String> {
    let edits = Json::parse(&fs::read(edits_path).map_err(|e| format!("{edits_path}: {e}"))?).ok_or("edits file is not JSON")?;
    let edit_id = |who: &str| edits.get(who).and_then(|e| e.get("id")).and_then(Json::as_int).ok_or(format!("edits: {who}.id"));
    let (a, b) = (edit_id("a")?, edit_id("b")?);
    let addr = format!("127.0.0.1:{port}");

    // 1. Load the customers.
    let (status, body) = http(&addr, "GET", "/customers", None).map_err(|e| e.to_string())?;
    if status != 200 {
        return Err(format!("GET /customers: status {status}"));
    }
    let customers = Json::parse(&body).ok_or("GET /customers: not JSON")?;
    let Some(Json::Arr(list)) = customers.get("customers") else { return Err("GET /customers: no customers array".into()) };
    let mut items = Vec::with_capacity(list.len());
    for c in list {
        let id = c.get("id").and_then(Json::as_int).ok_or("customer id")?;
        items.push(format!("{id} {}", c.get("name").and_then(Json::as_str).ok_or("customer name")?));
    }

    // 2. The window; the rest runs frame by frame in App::ui.
    let app = App {
        items, selected: None, scroll_to: None, id_label: String::new(), buffers: Default::default(), active: false,
        pending: Vec::new(), text_ids: [egui::Id::NULL; 5], addr, edits, customers, a, b, step: 0, frame: 0, a_errors: Vec::new(), a_status: 0,
        b_status: 0, hold_until: None, failed: None,
    };
    let failed = std::rc::Rc::new(std::cell::RefCell::new(None::<String>));
    let failed_out = std::rc::Rc::clone(&failed);
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default().with_title("Customers").with_inner_size([800.0, 600.0]),
        ..Default::default()
    };
    eframe::run_native(
        "Customers",
        options,
        Box::new(move |cc| {
            cc.egui_ctx.enable_accesskit();
            Ok(Box::new(Reporter { app, failed: failed_out }))
        }),
    )
    .map_err(|e| e.to_string())?;
    match failed.borrow_mut().take() {
        Some(e) => Err(e),
        None => Ok(()),
    }
}

/// Passes a script failure out of the event loop.
struct Reporter {
    app: App,
    failed: std::rc::Rc<std::cell::RefCell<Option<String>>>,
}

impl eframe::App for Reporter {
    fn raw_input_hook(&mut self, ctx: &egui::Context, raw_input: &mut egui::RawInput) {
        self.app.raw_input_hook(ctx, raw_input);
    }

    fn ui(&mut self, ui: &mut egui::Ui, frame: &mut eframe::Frame) {
        self.app.ui(ui, frame);
        if let Some(e) = &self.app.failed {
            *self.failed.borrow_mut() = Some(e.clone());
        }
    }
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
