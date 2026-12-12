//! Task: biz-desktop - customer records desktop client: load customers from the records server,
//! show them in a list and an edit form, validate and save two edits, read the widgets back.
//!
//! GUI (third-party variant gui-iced): iced in an 800x600 window titled "Customers". The list is
//! iced's standard long list, a `scrollable` around a `Column` of text-styled `button` rows (iced
//! has no virtualized list, so every row is laid out); the form has an id label, four single-line
//! `text_input`s, a check box, a multi-line `text_editor` and a Save button. iced follows the Elm
//! architecture: the program state is the widgets' model and `view()` builds the widgets from it.
//! The script runs one step per frame (`window::frames()`), starting after the first frame has
//! been presented:
//! * values go into the form the way the widgets' own events would put them: the same handlers
//!   the text inputs' `on_input`, the check box's `on_toggle` and the editor's `on_action` messages
//!   run (the editor gets its new text as a fresh `text_editor::Content`);
//! * after each step a widget `Operation` (readback.rs) walks the rebuilt widget tree and reads
//!   back the text inputs' current texts, the id label and the list row texts. iced keeps the
//!   check box state and the editor text only in the program state (the check box has no state of
//!   its own; `text_editor::Content` is the editor's buffer), so those two are read from there, and
//!   iced has no getter for a window title, so the title printed is the one the program hands iced.
//! The Save step is the function the Save button would run, called directly.
//!
//! HTTP: Rust's standard library has no HTTP client, so all four requests are hand-written
//! HTTP/1.1 over `std::net::TcpStream` with `Connection: close`, as in the std row (the net-reqwest
//! variant uses a client library for customer A). JSON: the std row's hand-written parser.

mod readback;

use iced::advanced::widget::{Id, operate};
use iced::widget::operation::{AbsoluteOffset, scroll_to};
use iced::widget::{Column, button, checkbox, column, container, row, scrollable, text, text_editor, text_input};
use iced::{Element, Fill, Size, Subscription, Task, window};
use readback::{Collect, Tree};
use std::env;
use std::fmt::Write as _;
use std::fs;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::TcpStream;
use std::time::Instant;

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

// ---------------------------------------------------------------- the window

const TITLE: &str = "Customers";
const ROW: f32 = 24.0;
static LIST: Id = Id::new("list");
static FORM_ID: Id = Id::new("form-id");
/// The single-line text inputs, in form order.
static INPUTS: [Id; 4] = [Id::new("name"), Id::new("email"), Id::new("phone"), Id::new("credit_limit")];
const FIELDS: [&str; 5] = ["name", "email", "phone", "credit_limit", "notes"];

#[derive(Debug, Clone)]
enum Message {
    Frame,
    Read(Tree),
    Select(usize),
    Input(usize, String),
    Active(bool),
    Notes(text_editor::Action),
    Save,
}

/// What the form showed after the last step, read back from the widgets.
#[derive(Default)]
struct Readback {
    values: Values,
    id_label: String,
    count: usize,
    list_a: String,
    list_b: String,
}

struct App {
    // the widgets' model
    items: Vec<String>,
    selected: Option<usize>,
    id_label: String,
    inputs: [String; 4],
    active: bool,
    notes: text_editor::Content,
    // the script
    addr: String,
    edits: Json,
    customers: Json,
    a: i64,
    b: i64,
    frames: u32,
    step: u32,
    busy: bool,
    form: Readback,
    a_errors: Vec<&'static str>,
    a_status: u16,
    b_status: u16,
    close_at: Option<Instant>,
}

impl App {
    /// The handlers the form widgets' messages run.
    fn on_input(&mut self, field: usize, text: String) {
        if field == 4 {
            self.notes = text_editor::Content::with_text(&text);
        } else {
            self.inputs[field] = text;
        }
    }

    /// Puts a record's values into the form.
    fn set_values(&mut self, v: &Values) {
        for (i, text) in [&v.name, &v.email, &v.phone, &v.credit_limit, &v.notes].into_iter().enumerate() {
            self.on_input(i, text.clone());
        }
        self.active = v.active;
    }

    /// Puts the fields of an edit from the edits file into the form.
    fn set_fields(&mut self, who: &str, which: &str) -> Result<(), String> {
        let edits = std::mem::replace(&mut self.edits, Json::Null);
        let result = (|| {
            let Some(Json::Obj(members)) = edits.get(who).and_then(|e| e.get(which)) else { return Err("edit is not an object".to_string()) };
            for (k, v) in members {
                if k == "active" {
                    let Json::Bool(on) = v else { return Err("active is not a boolean".into()) };
                    self.active = *on;
                    continue;
                }
                let i = FIELDS.iter().position(|f| f == k).ok_or_else(|| format!("unknown field {k}"))?;
                self.on_input(i, v.as_str().ok_or_else(|| format!("{k} is not a string"))?.to_string());
            }
            Ok(())
        })();
        self.edits = edits;
        result
    }

    /// Selects item id-1, scrolls it into view and fills the form from a record.
    fn fill(&mut self, id: i64, v: &Values) -> Task<Message> {
        let scroll = self.select(id);
        self.id_label = id.to_string();
        self.set_values(v);
        scroll
    }

    fn select(&mut self, id: i64) -> Task<Message> {
        let i = (id - 1) as usize;
        self.selected = Some(i);
        scroll_to(LIST.clone(), AbsoluteOffset { x: None, y: Some((i as f32 * ROW - 200.0).max(0.0)) })
    }

    /// Reads the form and the list back from the widget tree.
    fn read_back(&self, tree: &Tree) -> Readback {
        let list: Vec<&str> = tree.texts_in(&LIST).collect();
        let row = |id: i64| list.get((id - 1) as usize).copied().unwrap_or_default().to_owned();
        let [name, email, phone, credit_limit] = [0, 1, 2, 3].map(|i| tree.input(&INPUTS[i]));
        Readback {
            values: Values { name, email, phone, credit_limit, active: self.active, notes: self.notes.text() },
            id_label: tree.text_in(&FORM_ID),
            count: list.len(),
            list_a: row(self.a),
            list_b: row(self.b),
        }
    }

    /// One step of the script; `self.form` is what the widgets showed after the previous one.
    fn script(&mut self) -> Result<Task<Message>, String> {
        let io_err = |e: io::Error| e.to_string();
        let (a, b) = (self.a, self.b);
        let mut task = Task::none();
        match self.step {
            0 => {
                // 3.1 Customer A: select it and fill the form from the loaded record.
                let Some(Json::Arr(customers)) = self.customers.get("customers") else { return Err("no customers".into()) };
                let record = customers.get((a - 1) as usize).and_then(Values::from_record).ok_or("customer A not loaded")?;
                task = self.fill(a, &record);
            }
            1 => self.set_fields("a", "invalid")?, // 3.2 The invalid edit.
            2 => {
                self.a_errors = validate(&self.form.values);
                if self.a_errors.is_empty() {
                    return Err("customer A: the invalid edit passed validation".into());
                }
                self.set_fields("a", "valid")?; // 3.3 The valid edit.
            }
            3 => {
                let va = std::mem::take(&mut self.form.values);
                if !validate(&va).is_empty() {
                    return Err("customer A: the valid edit was rejected".into());
                }
                self.a_status = http(&self.addr, "PUT", &format!("/customers/{a}"), Some(&va.put_body(a))).map_err(io_err)?.0;
                self.items[(a - 1) as usize] = format!("{a} {}", va.name);
                // 4.1 Customer B: select it, load it over a raw socket, fill the form.
                let (status, body) = http(&self.addr, "GET", &format!("/customers/{b}"), None).map_err(io_err)?;
                if status != 200 {
                    return Err(format!("GET /customers/{b}: status {status}"));
                }
                let record = Json::parse(&body).as_ref().and_then(Values::from_record).ok_or("customer B: bad record")?;
                task = self.fill(b, &record);
            }
            4 => self.set_fields("b", "valid")?, // 4.2 B's valid edit.
            5 => {
                let vb = std::mem::take(&mut self.form.values);
                if !validate(&vb).is_empty() {
                    return Err("customer B: the valid edit was rejected".into());
                }
                self.b_status = http(&self.addr, "PUT", &format!("/customers/{b}"), Some(&vb.put_body(b))).map_err(io_err)?.0;
                self.items[(b - 1) as usize] = format!("{b} {}", vb.name);
            }
            _ => {
                // 5. Read everything back from the widgets.
                let f = &self.form;
                let v = &f.values;
                let mut out = String::new();
                writeln!(out, "window={}\ncustomers={}", esc(TITLE), f.count).unwrap();
                writeln!(out, "a.id={a}\na.errors={}\na.status={}\nb.id={b}\nb.status={}", self.a_errors.join(","), self.a_status, self.b_status).unwrap();
                writeln!(out, "list.a={}\nlist.b={}\nform.id={}", esc(&f.list_a), esc(&f.list_b), esc(&f.id_label)).unwrap();
                writeln!(out, "form.name={}\nform.email={}\nform.phone={}\nform.credit_limit={}\nform.active={}\nform.notes={}",
                         esc(&v.name), esc(&v.email), esc(&v.phone), esc(&v.credit_limit), v.active, esc(&v.notes)).unwrap();
                emit(&out);
                self.step += 1;
                return Ok(match readback::hold() {
                    Some(d) => {
                        self.close_at = Some(Instant::now() + d);
                        Task::none()
                    }
                    None => iced::exit(),
                });
            }
        }
        self.step += 1;
        // Read the form back once iced has rebuilt the widgets from the new state.
        self.busy = true;
        Ok(Task::batch([task, operate(Collect::default()).map(Message::Read)]))
    }
}

fn update(app: &mut App, message: Message) -> Task<Message> {
    match message {
        Message::Frame => {
            app.frames += 1;
            if app.close_at.is_some_and(|t| Instant::now() >= t) {
                return iced::exit();
            }
            if app.frames < 2 || app.busy || app.step > 6 {
                return Task::none();
            }
            match app.script() {
                Ok(task) => task,
                Err(e) => {
                    eprintln!("biz-desktop: {e}");
                    std::process::exit(1);
                }
            }
        }
        Message::Read(tree) => {
            app.form = app.read_back(&tree);
            app.busy = false;
            Task::none()
        }
        Message::Select(i) => {
            app.selected = Some(i);
            Task::none()
        }
        Message::Input(i, text) => {
            app.on_input(i, text);
            Task::none()
        }
        Message::Active(on) => {
            app.active = on;
            Task::none()
        }
        Message::Notes(action) => {
            app.notes.perform(action);
            Task::none()
        }
        Message::Save => Task::none(), // the script calls the save steps itself
    }
}

fn view(app: &App) -> Element<'_, Message> {
    let rows = app.items.iter().enumerate().map(|(i, item)| {
        button(text(item.as_str()))
            .width(Fill)
            .height(ROW)
            .padding([2, 6])
            .style(if app.selected == Some(i) { button::primary } else { button::text })
            .on_press(Message::Select(i))
            .into()
    });
    let list = scrollable(Column::<Message>::with_children(rows)).id(LIST.clone()).width(300).height(Fill);
    let label = |s: &'static str| text(s).width(110);
    let labels = ["Name", "Email", "Phone", "Credit limit"];
    let mut form = column![row![label("Customer"), container(text(app.id_label.as_str())).id(FORM_ID.clone())].spacing(12)].spacing(8);
    for (i, l) in labels.into_iter().enumerate() {
        let input = text_input("", &app.inputs[i]).id(INPUTS[i].clone()).on_input(move |s| Message::Input(i, s)).width(400);
        form = form.push(row![label(l), input].spacing(12));
    }
    form = form
        .push(row![label("Active"), checkbox(app.active).on_toggle(Message::Active)].spacing(12))
        .push(row![label("Notes"), text_editor(&app.notes).on_action(Message::Notes).height(130).width(400)].spacing(12))
        .push(row![label(""), button("Save").on_press(Message::Save)].spacing(12));
    row![list, container(form).padding(12)].height(Fill).into()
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

    // 2. The window; the rest runs frame by frame in update().
    let app = App {
        items, selected: None, id_label: String::new(), inputs: Default::default(), active: false, notes: text_editor::Content::new(),
        addr, edits, customers, a, b, frames: 0, step: 0, busy: false, form: Readback::default(), a_errors: Vec::new(), a_status: 0,
        b_status: 0, close_at: None,
    };
    let state = std::cell::Cell::new(Some(app)); // boot runs once
    iced::application(move || state.take().expect("boot runs once"), update, view)
        .title(TITLE)
        .window_size(Size::new(800.0, 600.0))
        .subscription(|_: &App| -> Subscription<Message> { window::frames().map(|_| Message::Frame) })
        .run()
        .map_err(|e| e.to_string())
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
