//! Task: orders-api - JSON REST service for orders with a status workflow and an append-only
//! journal that is replayed on start-up.
//!
//! Approach: Rust's standard library has TCP but no HTTP server and no JSON, so both are written
//! by hand. `TcpListener` accepts connections and each one is served on its own thread: the
//! request line, the headers (only Content-Length is used) and the body are read, the request is
//! routed, and one response with Content-Length and `Connection: close` is written. JSON is
//! parsed by a small recursive-descent parser into a `Json` tree that keeps each number's text, so
//! "is an integer" means "no fraction and no exponent" (`2.0` and `2e0` are rejected); responses
//! and journal lines are formatted by hand in the contract's field order.
//!
//! One Mutex guards the orders, the id counter and the journal: a change takes the lock, applies
//! the change, appends its journal line with one `write_all` on the unbuffered `File` (so it has
//! reached the OS) and releases the lock before the response is sent. So ids are dense and the
//! journal order is the order of the changes. `GET /shutdown` answers and exits the process.
//!
//! Rust notes: std only, no `unsafe`. Thread per connection (`std::thread::spawn`).

use std::collections::{HashMap, HashSet};
use std::env;
use std::fs::{self, File, OpenOptions};
use std::io::{self, BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::{Arc, Mutex};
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

// ---------------------------------------------------------------- orders

#[derive(Clone, Copy, PartialEq)]
enum Status {
    New,
    Paid,
    Shipped,
    Cancelled,
}

impl Status {
    fn parse(s: &str) -> Option<Status> {
        match s {
            "new" => Some(Status::New),
            "paid" => Some(Status::Paid),
            "shipped" => Some(Status::Shipped),
            "cancelled" => Some(Status::Cancelled),
            _ => None,
        }
    }

    fn name(self) -> &'static str {
        match self {
            Status::New => "new",
            Status::Paid => "paid",
            Status::Shipped => "shipped",
            Status::Cancelled => "cancelled",
        }
    }

    fn can_become(self, to: Status) -> bool {
        matches!((self, to), (Status::New, Status::Paid) | (Status::Paid, Status::Shipped) | (Status::New, Status::Cancelled))
    }
}

struct Order {
    id: i64,
    customer_id: i64,
    status: Status,
    lines: Vec<(String, i64)>, // (sku, qty)
}

impl Order {
    fn write_json(&self, out: &mut String) {
        out.push_str(&format!("{{\"id\":{},\"customer_id\":{},\"status\":\"{}\",\"lines\":[", self.id, self.customer_id, self.status.name()));
        for (i, (sku, qty)) in self.lines.iter().enumerate() {
            if i > 0 {
                out.push(',');
            }
            out.push_str("{\"sku\":");
            json_str(out, sku);
            out.push_str(&format!(",\"qty\":{qty}}}"));
        }
        let total: i64 = self.lines.iter().map(|l| l.1).sum();
        out.push_str(&format!("],\"total_qty\":{total}}}"));
    }

    fn to_json(&self) -> String {
        let mut s = String::new();
        self.write_json(&mut s);
        s
    }

    /// Reads an order back from its JSON (journal replay).
    fn from_json(v: &Json) -> Option<Order> {
        let mut lines = Vec::new();
        let Some(Json::Arr(items)) = v.get("lines") else { return None };
        for l in items {
            lines.push((l.get("sku")?.as_str()?.to_string(), l.get("qty")?.as_int()?));
        }
        Some(Order {
            id: v.get("id")?.as_int()?,
            customer_id: v.get("customer_id")?.as_int()?,
            status: Status::parse(v.get("status")?.as_str()?)?,
            lines,
        })
    }
}

/// Everything the lock guards: orders by id (index id - 1), per-customer ids, the journal.
struct State {
    orders: Vec<Order>,
    by_customer: HashMap<i64, Vec<usize>>, // customer id -> order indices, ascending
    journal: File,
}

impl State {
    fn add(&mut self, order: Order) {
        self.by_customer.entry(order.customer_id).or_default().push(self.orders.len());
        self.orders.push(order);
    }

    fn get(&self, id: i64) -> Option<usize> {
        (id >= 1 && id as u64 <= self.orders.len() as u64).then(|| (id - 1) as usize)
    }

    fn append(&mut self, line: &str) -> io::Result<()> {
        self.journal.write_all(format!("{line}\n").as_bytes()) // File is unbuffered: one write(2)
    }
}

struct App {
    customers: HashSet<i64>,
    state: Mutex<State>,
}

fn is_sku(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 8 && b[..3].iter().all(u8::is_ascii_uppercase) && b[3] == b'-' && b[4..].iter().all(u8::is_ascii_digit)
}

/// A decimal integer path segment (ASCII digits only), saturated.
fn path_id(s: &str) -> Option<i64> {
    if s.is_empty() || !s.bytes().all(|c| c.is_ascii_digit()) {
        return None;
    }
    Some(s.bytes().fold(0i64, |n, c| n.saturating_mul(10).saturating_add(i64::from(c - b'0'))))
}

/// Percent-decoding of a query component ('+' is a space), as browsers encode it.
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

/// The value of `key` in a query string (the last one if repeated).
fn query_value(query: &str, key: &str) -> Option<String> {
    query
        .split('&')
        .filter(|p| !p.is_empty())
        .map(|p| p.split_once('=').unwrap_or((p, "")))
        .filter(|(k, _)| url_decode(k) == key)
        .last()
        .map(|(_, v)| url_decode(v))
}

type Reply = (u16, String, Option<String>); // status, JSON body, Location

fn error(status: u16, code: &str) -> Reply {
    (status, format!("{{\"error\":\"{code}\"}}"), None)
}

/// POST /orders: validation in the contract's order, then the change under the lock.
fn create(app: &App, body: &[u8]) -> io::Result<Reply> {
    let Some(req) = Json::parse(body) else { return Ok(error(400, "bad_request")) };
    let (Json::Obj(_), Some(customer_id), Some(Json::Arr(items))) = (&req, req.get("customer_id").and_then(Json::as_int), req.get("lines")) else {
        return Ok(error(400, "bad_request"));
    };
    let mut lines = Vec::with_capacity(items.len());
    for item in items {
        let (Json::Obj(_), Some(sku), Some(qty)) = (item, item.get("sku").and_then(Json::as_str), item.get("qty").and_then(Json::as_int)) else {
            return Ok(error(400, "bad_request"));
        };
        lines.push((sku.to_string(), qty));
    }
    if !app.customers.contains(&customer_id) {
        return Ok(error(422, "unknown_customer"));
    }
    if lines.is_empty() || lines.len() > 50 {
        return Ok(error(422, "invalid_lines"));
    }
    for (sku, qty) in &lines {
        if !is_sku(sku) {
            return Ok(error(422, "invalid_sku"));
        }
        if !(1..=999).contains(qty) {
            return Ok(error(422, "invalid_qty"));
        }
    }
    let mut st = app.state.lock().unwrap();
    let order = Order { id: st.orders.len() as i64 + 1, customer_id, status: Status::New, lines };
    let text = order.to_json();
    st.append(&format!("{{\"op\":\"create\",\"order\":{text}}}"))?;
    let id = order.id;
    st.add(order);
    Ok((201, text, Some(format!("/orders/{id}"))))
}

/// PATCH /orders/<id>
fn patch(app: &App, id: Option<i64>, body: &[u8]) -> io::Result<Reply> {
    let mut st = app.state.lock().unwrap();
    let Some(k) = id.and_then(|id| st.get(id)) else { return Ok(error(404, "not_found")) };
    let to = Json::parse(body).as_ref().and_then(|v| v.get("status")).and_then(Json::as_str).and_then(Status::parse);
    let Some(to) = to else { return Ok(error(400, "bad_request")) };
    if !st.orders[k].status.can_become(to) {
        return Ok(error(409, "invalid_transition"));
    }
    st.orders[k].status = to;
    st.append(&format!("{{\"op\":\"status\",\"id\":{},\"status\":\"{}\"}}", k + 1, to.name()))?;
    Ok((200, st.orders[k].to_json(), None))
}

/// GET /customers/<id>/orders?limit=N
fn list(app: &App, id: Option<i64>, query: &str) -> Reply {
    let Some(cid) = id.filter(|c| app.customers.contains(c)) else { return error(404, "not_found") };
    let limit = query_value(query, "limit").unwrap_or_else(|| "10".into());
    let Some(limit) = path_id(&limit).filter(|n| (1..=100).contains(n)) else { return error(400, "bad_request") };
    let st = app.state.lock().unwrap();
    let mut text = format!("{{\"customer_id\":{cid},\"orders\":[");
    if let Some(ids) = st.by_customer.get(&cid) {
        for (n, &k) in ids.iter().rev().take(limit as usize).enumerate() {
            if n > 0 {
                text.push(',');
            }
            st.orders[k].write_json(&mut text);
        }
    }
    text.push_str("]}");
    (200, text, None)
}

// ---------------------------------------------------------------- HTTP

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

fn write_response(mut stream: &TcpStream, status: u16, content_type: &str, body: &str, location: Option<&str>) -> io::Result<()> {
    let reason = match status {
        200 => "OK",
        201 => "Created",
        400 => "Bad Request",
        404 => "Not Found",
        409 => "Conflict",
        _ => "Unprocessable Entity",
    };
    let mut head = format!("HTTP/1.1 {status} {reason}\r\nContent-Type: {content_type}\r\nContent-Length: {}\r\n", body.len());
    if let Some(loc) = location {
        head.push_str(&format!("Location: {loc}\r\n"));
    }
    head.push_str("Connection: close\r\n\r\n");
    head.push_str(body);
    stream.write_all(head.as_bytes())
}

fn handle(app: &App, stream: TcpStream) -> io::Result<()> {
    let req = read_request(&mut BufReader::new(&stream))?;
    let segs: Vec<&str> = req.path.split('/').collect();
    let (status, body, location) = match (req.method.as_str(), segs.as_slice()) {
        ("GET", ["", "shutdown"]) => {
            write_response(&stream, 200, "text/plain", "bye", None)?;
            let _ = stream.shutdown(std::net::Shutdown::Write);
            std::process::exit(0);
        }
        ("POST", ["", "orders"]) => create(app, &req.body)?,
        ("GET", ["", "orders", id]) => {
            let st = app.state.lock().unwrap();
            match path_id(id).and_then(|id| st.get(id)) {
                Some(k) => (200, st.orders[k].to_json(), None),
                None => error(404, "not_found"),
            }
        }
        ("PATCH", ["", "orders", id]) => patch(app, path_id(id), &req.body)?,
        ("GET", ["", "customers", id, "orders"]) => list(app, path_id(id), &req.query),
        _ => error(404, "not_found"), // unknown path or method (its body was read above)
    };
    write_response(&stream, status, "application/json", &body, location.as_deref())
}

/// Replays the journal: every complete line, in order (a last line without '\n' is ignored).
fn replay(path: &str, st: &mut State) -> Result<(), String> {
    let data = match fs::read(path) {
        Ok(d) => d,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(()),
        Err(e) => return Err(e.to_string()),
    };
    let mut lines: Vec<&[u8]> = data.split(|&c| c == b'\n').collect();
    lines.pop(); // the part after the last '\n'
    for line in lines {
        let bad = || format!("bad journal line: {}", String::from_utf8_lossy(line));
        let entry = Json::parse(line).ok_or_else(bad)?;
        match entry.get("op").and_then(Json::as_str) {
            Some("create") => {
                let order = entry.get("order").and_then(Order::from_json).ok_or_else(bad)?;
                if order.id != st.orders.len() as i64 + 1 {
                    return Err(bad());
                }
                st.add(order);
            }
            Some("status") => {
                let k = entry.get("id").and_then(Json::as_int).and_then(|id| st.get(id)).ok_or_else(bad)?;
                st.orders[k].status = entry.get("status").and_then(Json::as_str).and_then(Status::parse).ok_or_else(bad)?;
            }
            _ => return Err(bad()),
        }
    }
    Ok(())
}

fn main() -> Result<(), String> {
    let args: Vec<String> = env::args().collect();
    if args.len() < 4 {
        return Err("usage: orders-api port customers-path journal-path".into());
    }
    let port: u16 = args[1].parse().map_err(|_| "bad port")?;
    let text = fs::read(&args[2]).map_err(|e| format!("{}: {e}", args[2]))?;
    let file = Json::parse(&text).ok_or("customers file is not JSON")?;
    let Some(Json::Arr(list)) = file.get("customers") else { return Err("no customers array".into()) };
    let customers: HashSet<i64> = list.iter().filter_map(|c| c.get("id").and_then(Json::as_int)).collect();

    let journal = OpenOptions::new().create(true).append(true).open(&args[3]).map_err(|e| e.to_string())?;
    let mut state = State { orders: Vec::new(), by_customer: HashMap::new(), journal };
    replay(&args[3], &mut state)?;
    let app = Arc::new(App { customers, state: Mutex::new(state) });

    let listener = TcpListener::bind(("127.0.0.1", port)).map_err(|e| e.to_string())?;
    for stream in listener.incoming() {
        let Ok(stream) = stream else { continue };
        let app = Arc::clone(&app);
        thread::spawn(move || {
            if let Err(e) = handle(&app, stream) {
                eprintln!("connection error: {e}");
            }
        });
    }
    Ok(())
}
