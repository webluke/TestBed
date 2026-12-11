//! Task: biz-web - server-rendered customer records web app: a paged HTML table, an edit form,
//! urlencoded form posts with validation, 303 after a save, 422 with the error list.
//!
//! Approach: Rust's standard library has TCP but no HTTP server, templates or JSON, so all three
//! are written by hand. `TcpListener` accepts connections and each one is served on its own
//! thread: request line, headers (only Content-Length is used) and body are read, the request is
//! routed on the exact path, and one response with Content-Length and `Connection: close` is
//! written. The customers file is parsed once by a small recursive-descent JSON parser. Pages are
//! built with `format!`/`push_str`; every text from the data goes through `escape` (& < > " ').
//! Form bodies and query strings are decoded the way browsers encode them (pairs on '&', key and
//! value on the first '=', '+' is a space, %XX is a byte, then UTF-8; the last repeated key wins).
//!
//! Customers live in a Vec (ids are 1..N in file order) behind one RwLock; a save replaces the
//! whole record under the write lock, so a page always shows either the old or the new version.
//!
//! Rust notes: std only, no `unsafe`. Names are counted in code points with `chars().count()`.

use std::collections::HashMap;
use std::env;
use std::fs;
use std::io::{self, BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::{Arc, RwLock};
use std::thread;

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

// ---------------------------------------------------------------- customers and validation

#[derive(Clone)]
struct Customer {
    id: i64,
    name: String,
    email: String,
    phone: String,
    credit_limit: i64,
    active: bool,
    notes: String,
}

/// The six editable values as a form holds them (credit limit as text).
struct Form {
    name: String,
    email: String,
    phone: String,
    credit_limit: String,
    active: bool,
    notes: String,
}

impl From<&Customer> for Form {
    fn from(c: &Customer) -> Form {
        Form {
            name: c.name.clone(),
            email: c.email.clone(),
            phone: c.phone.clone(),
            credit_limit: c.credit_limit.to_string(),
            active: c.active,
            notes: c.notes.clone(),
        }
    }
}

/// The rules shared with biz-desktop; returns the failing fields in order.
fn validate(f: &Form) -> Vec<&'static str> {
    let mut errors = Vec::new();
    let n = f.name.chars().count();
    if !(1..=100).contains(&n) {
        errors.push("name");
    }
    let ok_email = match f.email.split_once('@') {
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
    let c = &f.credit_limit;
    if !((1..=7).contains(&c.len()) && c.bytes().all(|b| b.is_ascii_digit()) && c.parse::<u32>().is_ok_and(|v| v <= 1_000_000)) {
        errors.push("credit_limit");
    }
    errors
}

fn message(field: &str) -> &'static str {
    match field {
        "name" => "Name must be 1 to 100 characters.",
        "email" => "Email must look like name@example.com.",
        _ => "Credit limit must be a whole number from 0 to 1000000.",
    }
}

// ---------------------------------------------------------------- HTML

/// HTML-escapes text for element content and attribute values.
fn escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 16);
    for c in s.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#x27;"),
            c => out.push(c),
        }
    }
    out
}

const PAGE_SIZE: usize = 50;

fn list_page(customers: &[Customer], page: usize, pages: usize) -> String {
    let mut s = format!(
        "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customers</title></head><body>\n<h1>Customers</h1>\n\
         <table data-page=\"{page}\" data-pages=\"{pages}\" data-total=\"{}\">\n\
         <tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n",
        customers.len()
    );
    let end = (page * PAGE_SIZE).min(customers.len());
    for c in &customers[(page - 1) * PAGE_SIZE..end] {
        s.push_str(&format!(
            "<tr data-id=\"{id}\"><td data-field=\"name\">{}</td><td data-field=\"email\">{}</td>\
             <td data-field=\"credit_limit\">{}</td><td data-field=\"active\">{}</td>\
             <td><a href=\"/customers/{id}/edit\">Edit</a></td></tr>\n",
            escape(&c.name),
            escape(&c.email),
            c.credit_limit,
            if c.active { "yes" } else { "no" },
            id = c.id
        ));
    }
    s.push_str("</table>\n<p>");
    if page > 1 {
        s.push_str(&format!("<a href=\"/?page={}\">Previous</a> ", page - 1));
    }
    if page < pages {
        s.push_str(&format!("<a href=\"/?page={}\">Next</a>", page + 1));
    }
    s.push_str("</p>\n</body></html>\n");
    s
}

fn edit_page(id: i64, v: &Form, saved: bool, errors: &[&str]) -> String {
    let mut s = format!("<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Edit customer {id}</title></head><body>\n<h1>Customer {id}</h1>\n");
    if saved {
        s.push_str("<p data-saved=\"1\">Saved</p>\n");
    }
    if !errors.is_empty() {
        s.push_str(&format!("<ul data-errors=\"{}\">\n", errors.len()));
        for f in errors {
            s.push_str(&format!("<li data-error=\"{f}\">{}</li>\n", message(f)));
        }
        s.push_str("</ul>\n");
    }
    s.push_str(&format!(
        "<form method=\"post\" action=\"/customers/{id}\">\n\
         <label>Name <input type=\"text\" name=\"name\" value=\"{}\"></label><br>\n\
         <label>Email <input type=\"text\" name=\"email\" value=\"{}\"></label><br>\n\
         <label>Phone <input type=\"text\" name=\"phone\" value=\"{}\"></label><br>\n\
         <label>Credit limit <input type=\"text\" name=\"credit_limit\" value=\"{}\"></label><br>\n\
         <label><input type=\"checkbox\" name=\"active\" value=\"1\"{}> Active</label><br>\n\
         <label>Notes <textarea name=\"notes\">{}</textarea></label><br>\n\
         <button type=\"submit\">Save</button>\n</form>\n<p><a href=\"/\">Back to the list</a></p>\n</body></html>\n",
        escape(&v.name),
        escape(&v.email),
        escape(&v.phone),
        escape(&v.credit_limit),
        if v.active { " checked" } else { "" },
        escape(&v.notes)
    ));
    s
}

// ---------------------------------------------------------------- HTTP

/// Percent-decoding as browsers encode forms: '+' is a space, %XX a byte, then UTF-8.
fn url_decode(s: &str) -> String {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        match b[i] {
            b'+' => out.push(b' '),
            b'%' if i + 2 < b.len() && b[i + 1].is_ascii_hexdigit() && b[i + 2].is_ascii_hexdigit() => {
                out.push(u8::from_str_radix(&s[i + 1..i + 3], 16).unwrap());
                i += 2;
            }
            c => out.push(c),
        }
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// Decodes `k=v&k=v...` into a map; a repeated key keeps its last value.
fn parse_pairs(text: &str) -> HashMap<String, String> {
    text.split('&')
        .filter(|p| !p.is_empty())
        .map(|p| {
            let (k, v) = p.split_once('=').unwrap_or((p, ""));
            (url_decode(k), url_decode(v))
        })
        .collect() // later pairs overwrite earlier ones
}

/// A decimal integer (ASCII digits only), saturated; None for anything else.
fn decimal(s: &str) -> Option<usize> {
    if s.is_empty() || !s.bytes().all(|c| c.is_ascii_digit()) {
        return None;
    }
    Some(s.bytes().fold(0usize, |n, c| n.saturating_mul(10).saturating_add(usize::from(c - b'0'))))
}

struct Request {
    method: String,
    path: String,
    query: String,
    body: Vec<u8>,
}

/// Reads the request line, the headers and a Content-Length body.
fn read_request(reader: &mut impl BufRead) -> io::Result<Request> {
    let mut line = Vec::new();
    reader.read_until(b'\n', &mut line)?;
    let text = String::from_utf8_lossy(&line).into_owned();
    let mut parts = text.split_whitespace();
    let method = parts.next().unwrap_or("").to_string();
    let target = parts.next().unwrap_or("/");
    let (path, query) = target.split_once('?').unwrap_or((target, ""));
    let mut length = 0usize;
    loop {
        line.clear();
        if reader.read_until(b'\n', &mut line)? == 0 || line == b"\r\n" || line == b"\n" {
            break;
        }
        let header = String::from_utf8_lossy(&line);
        if let Some((name, value)) = header.split_once(':') {
            if name.trim().eq_ignore_ascii_case("content-length") {
                length = value.trim().parse().map_err(|_| io::Error::new(io::ErrorKind::InvalidData, "bad Content-Length"))?;
            }
        }
    }
    let mut body = vec![0u8; length];
    reader.read_exact(&mut body)?;
    Ok(Request { method, path: path.to_string(), query: query.to_string(), body })
}

struct Response {
    status: &'static str,
    content_type: &'static str,
    location: Option<String>,
    body: String,
}

fn html(status: &'static str, body: String) -> Response {
    Response { status, content_type: "text/html; charset=utf-8", location: None, body }
}

fn not_found() -> Response {
    Response { status: "404 Not Found", content_type: "text/plain", location: None, body: "Not Found".into() }
}

fn write_response(mut stream: &TcpStream, r: &Response) -> io::Result<()> {
    let mut head = format!("HTTP/1.1 {}\r\n", r.status);
    if !r.content_type.is_empty() {
        head.push_str(&format!("Content-Type: {}\r\n", r.content_type));
    }
    if let Some(loc) = &r.location {
        head.push_str(&format!("Location: {loc}\r\n"));
    }
    head.push_str(&format!("Content-Length: {}\r\nConnection: close\r\n\r\n", r.body.len()));
    head.push_str(&r.body);
    stream.write_all(head.as_bytes())
}

type Store = RwLock<Vec<Customer>>;

/// The customer index for a path segment, if it names an existing customer.
fn find(store: &Store, seg: &str) -> Option<usize> {
    let id = decimal(seg)?;
    (1..=store.read().unwrap().len()).contains(&id).then(|| id - 1)
}

fn route(store: &Store, req: &Request) -> Response {
    let segs: Vec<&str> = req.path.split('/').collect();
    match (req.method.as_str(), segs.as_slice()) {
        ("GET", ["", ""]) => {
            let customers = store.read().unwrap();
            let pages = customers.len().div_ceil(PAGE_SIZE);
            let page = parse_pairs(&req.query).remove("page").unwrap_or_else(|| "1".into());
            match decimal(&page) {
                Some(p) if (1..=pages).contains(&p) => html("200 OK", list_page(&customers, p, pages)),
                _ => not_found(),
            }
        }
        ("GET", ["", "customers", id, "edit"]) => match find(store, id) {
            Some(k) => {
                let saved = parse_pairs(&req.query).get("saved").is_some_and(|v| v == "1");
                let c = store.read().unwrap()[k].clone();
                html("200 OK", edit_page(c.id, &Form::from(&c), saved, &[]))
            }
            None => not_found(),
        },
        ("POST", ["", "customers", id]) => match find(store, id) {
            Some(k) => {
                let mut form = parse_pairs(&String::from_utf8_lossy(&req.body));
                let mut take = |key: &str| form.remove(key).unwrap_or_default();
                let v = Form {
                    name: take("name"),
                    email: take("email"),
                    phone: take("phone"),
                    credit_limit: take("credit_limit"),
                    notes: take("notes"),
                    active: form.contains_key("active"),
                };
                let id = k as i64 + 1;
                let errors = validate(&v);
                if !errors.is_empty() {
                    return html("422 Unprocessable Entity", edit_page(id, &v, false, &errors));
                }
                let record = Customer {
                    id,
                    credit_limit: v.credit_limit.parse().unwrap(),
                    name: v.name,
                    email: v.email,
                    phone: v.phone,
                    active: v.active,
                    notes: v.notes,
                };
                store.write().unwrap()[k] = record;
                Response { status: "303 See Other", content_type: "", location: Some(format!("/customers/{id}/edit?saved=1")), body: String::new() }
            }
            None => not_found(),
        },
        _ => not_found(), // unknown path or method (its body was read already)
    }
}

fn handle(store: &Store, stream: TcpStream) -> io::Result<()> {
    let req = read_request(&mut BufReader::new(&stream))?;
    if req.method == "GET" && req.path == "/shutdown" {
        write_response(&stream, &Response { status: "200 OK", content_type: "text/plain", location: None, body: "bye".into() })?;
        let _ = stream.shutdown(std::net::Shutdown::Write);
        std::process::exit(0);
    }
    write_response(&stream, &route(store, &req))
}

/// Reads the customers file into records (ids 1..N in file order).
fn load(path: &str) -> Result<Vec<Customer>, String> {
    let text = fs::read(path).map_err(|e| format!("{path}: {e}"))?;
    let file = Json::parse(&text).ok_or("customers file is not JSON")?;
    let Some(Json::Arr(list)) = file.get("customers") else { return Err("no customers array".into()) };
    let mut out = Vec::with_capacity(list.len());
    for c in list {
        let s = |k: &str| c.get(k).and_then(Json::as_str).map(str::to_string).ok_or(format!("customer field {k}"));
        let customer = Customer {
            id: c.get("id").and_then(Json::as_int).ok_or("customer id")?,
            name: s("name")?,
            email: s("email")?,
            phone: s("phone")?,
            credit_limit: c.get("credit_limit").and_then(Json::as_int).ok_or("credit_limit")?,
            active: matches!(c.get("active"), Some(Json::Bool(true))),
            notes: s("notes")?,
        };
        if customer.id != out.len() as i64 + 1 {
            return Err("ids are not 1..N in file order".into());
        }
        out.push(customer);
    }
    Ok(out)
}

fn main() -> Result<(), String> {
    let args: Vec<String> = env::args().collect();
    if args.len() < 3 {
        return Err("usage: biz-web port customers-path".into());
    }
    let port: u16 = args[1].parse().map_err(|_| "bad port")?;
    let store: Arc<Store> = Arc::new(RwLock::new(load(&args[2])?));
    let listener = TcpListener::bind(("127.0.0.1", port)).map_err(|e| e.to_string())?;
    for stream in listener.incoming() {
        let Ok(stream) = stream else { continue };
        let store = Arc::clone(&store);
        thread::spawn(move || {
            if let Err(e) = handle(&store, stream) {
                eprintln!("connection error: {e}");
            }
        });
    }
    Ok(())
}
