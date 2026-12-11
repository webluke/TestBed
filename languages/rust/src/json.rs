//! Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
//!
//! Approach: Rust's standard library has no JSON support (serde_json is a crate), so this file
//! contains a small recursive-descent parser for all of RFC 8259 into a `Value` tree, and a
//! writer for the output. The aggregation then walks `doc["records"]`.
//!
//! Rust notes: the parser works on the raw bytes. Strings are copied in runs up to the next `"`
//! or `\`, escapes (including `😀` surrogate pairs) are decoded to UTF-8, and the
//! result is checked with `String::from_utf8`. A Rust `String` is UTF-8, so the code-point count
//! of a note is `chars().count()`, not `len()`. Numbers are parsed with `str::parse::<f64>`,
//! which rounds correctly. Objects keep their members in a `Vec` (they are small; lookup is a
//! linear scan). String comparison of `&str` is byte order = code-point order.

use std::collections::{HashMap, HashSet};
use std::env;
use std::fmt::Write as _;
use std::fs;
use std::io::{self, BufWriter, Write};

#[derive(Debug)]
enum Value {
    Null,
    Bool(bool),
    Number(f64),
    Str(String),
    Array(Vec<Value>),
    Object(Vec<(String, Value)>),
}

static NULL: Value = Value::Null;

impl Value {
    /// Member lookup; a missing key (or a non-object) yields `null`.
    fn get(&self, key: &str) -> &Value {
        match self {
            Value::Object(members) => members.iter().find(|(k, _)| k == key).map_or(&NULL, |(_, v)| v),
            _ => &NULL,
        }
    }
    fn as_f64(&self) -> f64 {
        match self {
            Value::Number(n) => *n,
            _ => 0.0,
        }
    }
    fn as_str(&self) -> Option<&str> {
        match self {
            Value::Str(s) => Some(s),
            _ => None,
        }
    }
    fn as_array(&self) -> &[Value] {
        match self {
            Value::Array(items) => items,
            _ => &[],
        }
    }
    fn is_true(&self) -> bool {
        matches!(self, Value::Bool(true))
    }
}

struct Parser<'a> {
    s: &'a [u8],
    pos: usize,
}

type Result<T> = std::result::Result<T, String>;

impl<'a> Parser<'a> {
    fn error<T>(&self, what: &str) -> Result<T> {
        Err(format!("JSON error at byte {}: {}", self.pos, what))
    }

    fn skip_ws(&mut self) {
        while let Some(b' ' | b'\t' | b'\n' | b'\r') = self.s.get(self.pos) {
            self.pos += 1;
        }
    }

    fn expect(&mut self, lit: &[u8]) -> Result<()> {
        if self.s[self.pos..].starts_with(lit) {
            self.pos += lit.len();
            Ok(())
        } else {
            self.error("invalid literal")
        }
    }

    fn parse_document(&mut self) -> Result<Value> {
        let v = self.parse_value()?;
        self.skip_ws();
        if self.pos != self.s.len() {
            return self.error("trailing characters");
        }
        Ok(v)
    }

    fn parse_value(&mut self) -> Result<Value> {
        self.skip_ws();
        match self.s.get(self.pos) {
            Some(b'{') => self.parse_object(),
            Some(b'[') => self.parse_array(),
            Some(b'"') => Ok(Value::Str(self.parse_string()?)),
            Some(b't') => self.expect(b"true").map(|_| Value::Bool(true)),
            Some(b'f') => self.expect(b"false").map(|_| Value::Bool(false)),
            Some(b'n') => self.expect(b"null").map(|_| Value::Null),
            Some(b'-' | b'0'..=b'9') => self.parse_number(),
            _ => self.error("unexpected character"),
        }
    }

    fn parse_object(&mut self) -> Result<Value> {
        self.pos += 1; // '{'
        let mut members = Vec::new();
        self.skip_ws();
        if self.s.get(self.pos) == Some(&b'}') {
            self.pos += 1;
            return Ok(Value::Object(members));
        }
        loop {
            self.skip_ws();
            if self.s.get(self.pos) != Some(&b'"') {
                return self.error("expected a member name");
            }
            let key = self.parse_string()?;
            self.skip_ws();
            if self.s.get(self.pos) != Some(&b':') {
                return self.error("expected ':'");
            }
            self.pos += 1;
            members.push((key, self.parse_value()?));
            self.skip_ws();
            match self.s.get(self.pos) {
                Some(b',') => self.pos += 1,
                Some(b'}') => {
                    self.pos += 1;
                    return Ok(Value::Object(members));
                }
                _ => return self.error("expected ',' or '}'"),
            }
        }
    }

    fn parse_array(&mut self) -> Result<Value> {
        self.pos += 1; // '['
        let mut items = Vec::new();
        self.skip_ws();
        if self.s.get(self.pos) == Some(&b']') {
            self.pos += 1;
            return Ok(Value::Array(items));
        }
        loop {
            items.push(self.parse_value()?);
            self.skip_ws();
            match self.s.get(self.pos) {
                Some(b',') => self.pos += 1,
                Some(b']') => {
                    self.pos += 1;
                    return Ok(Value::Array(items));
                }
                _ => return self.error("expected ',' or ']'"),
            }
        }
    }

    fn parse_number(&mut self) -> Result<Value> {
        let start = self.pos;
        let digits = |p: &mut Self| {
            let from = p.pos;
            while p.s.get(p.pos).is_some_and(u8::is_ascii_digit) {
                p.pos += 1;
            }
            p.pos - from
        };
        if self.s[self.pos] == b'-' {
            self.pos += 1;
        }
        if self.s.get(self.pos) == Some(&b'0') {
            self.pos += 1; // no leading zeros
        } else if digits(self) == 0 {
            return self.error("expected digits");
        }
        if self.s.get(self.pos) == Some(&b'.') {
            self.pos += 1;
            if digits(self) == 0 {
                return self.error("expected fraction digits");
            }
        }
        if let Some(b'e' | b'E') = self.s.get(self.pos) {
            self.pos += 1;
            if let Some(b'+' | b'-') = self.s.get(self.pos) {
                self.pos += 1;
            }
            if digits(self) == 0 {
                return self.error("expected exponent digits");
            }
        }
        // The slice is ASCII, so from_utf8 cannot fail.
        let text = std::str::from_utf8(&self.s[start..self.pos]).unwrap();
        text.parse::<f64>().map(Value::Number).or_else(|_| self.error("bad number"))
    }

    fn hex4(&mut self) -> Result<u32> {
        let Some(h) = self.s.get(self.pos..self.pos + 4) else { return self.error("short \\u escape") };
        if !h.iter().all(u8::is_ascii_hexdigit) {
            return self.error("bad \\u escape"); // from_str_radix alone would also take a sign ("+04F")
        }
        let text = std::str::from_utf8(h).map_err(|e| e.to_string())?;
        let v = u32::from_str_radix(text, 16).or_else(|_| self.error("bad \\u escape"))?;
        self.pos += 4;
        Ok(v)
    }

    fn parse_string(&mut self) -> Result<String> {
        self.pos += 1; // opening quote
        let mut out = Vec::new();
        loop {
            // Copy the run of plain bytes up to the next quote or backslash in one go.
            let run = self.s[self.pos..].iter().position(|&b| b == b'"' || b == b'\\' || b < 0x20);
            let Some(n) = run else { return self.error("unterminated string") };
            out.extend_from_slice(&self.s[self.pos..self.pos + n]);
            self.pos += n;
            match self.s[self.pos] {
                b'"' => {
                    self.pos += 1;
                    return String::from_utf8(out).or_else(|_| self.error("invalid UTF-8"));
                }
                b'\\' => {
                    self.pos += 1;
                    let Some(&esc) = self.s.get(self.pos) else { return self.error("bad escape") };
                    self.pos += 1;
                    let c = match esc {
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
                            let mut cp = hi;
                            if (0xD800..0xDC00).contains(&hi) && self.s[self.pos..].starts_with(b"\\u") {
                                let save = self.pos;
                                self.pos += 2;
                                let lo = self.hex4()?;
                                if (0xDC00..0xE000).contains(&lo) {
                                    cp = 0x10000 + ((hi - 0xD800) << 10) + (lo - 0xDC00);
                                } else {
                                    self.pos = save; // not a pair: the high half stays lone
                                }
                            }
                            // A lone surrogate is not a scalar value; replace it like most decoders.
                            char::from_u32(cp).unwrap_or('\u{FFFD}')
                        }
                        _ => return self.error("bad escape"),
                    };
                    let mut buf = [0u8; 4];
                    out.extend_from_slice(c.encode_utf8(&mut buf).as_bytes());
                }
                _ => return self.error("control character in string"),
            }
        }
    }
}

/// Appends `s` as a JSON string literal (UTF-8 is written as is).
fn write_json_string(out: &mut String, s: &str) {
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => write!(out, "\\u{:04x}", c as u32).unwrap(),
            c => out.push(c),
        }
    }
    out.push('"');
}

/// Appends a number: integral values without a fraction, others in Rust's shortest
/// round-trip form (`{}` on f64 never uses exponent notation, which JSON allows anyway).
fn write_json_number(out: &mut String, n: f64) {
    if n.fract() == 0.0 && n.abs() < 1e15 {
        write!(out, "{}", n as i64).unwrap();
    } else {
        write!(out, "{n}").unwrap();
    }
}

fn main() -> io::Result<()> {
    let args: Vec<String> = env::args().collect();
    assert!(args.len() >= 3, "usage: json input-path output-path");
    let bytes = fs::read(&args[1])?;
    let doc = Parser { s: &bytes, pos: 0 }
        .parse_document()
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))?;
    drop(bytes);
    let records = doc.get("records").as_array();

    let mut active = 0usize;
    let mut score_sum = 0.0f64;
    let mut tags: HashSet<&str> = HashSet::new();
    let mut note_cp = 0usize;
    let mut cities: HashMap<&str, usize> = HashMap::new();
    let mut picked: Vec<(f64, f64, &str, &str)> = Vec::new(); // (score, id, name, city)
    for r in records {
        let score = r.get("score").as_f64();
        let city = r.get("address").get("city").as_str().unwrap_or("");
        score_sum += score;
        if r.get("active").is_true() {
            active += 1;
            if score >= 90.0 {
                picked.push((score, r.get("id").as_f64(), r.get("name").as_str().unwrap_or(""), city));
            }
        }
        tags.extend(r.get("tags").as_array().iter().filter_map(Value::as_str));
        if let Some(note) = r.get("notes").as_str() {
            note_cp += note.chars().count();
        }
        *cities.entry(city).or_insert(0) += 1;
    }

    let mut top: Vec<(&str, usize)> = cities.into_iter().collect();
    top.sort_unstable_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(b.0)));
    top.truncate(5);

    picked.sort_by(|a, b| b.0.total_cmp(&a.0).then(a.1.total_cmp(&b.1)));
    let mut json = String::from("[");
    for (i, (score, id, name, city)) in picked.iter().enumerate() {
        if i > 0 {
            json.push(',');
        }
        json.push_str("{\"id\":");
        write_json_number(&mut json, *id);
        json.push_str(",\"name\":");
        write_json_string(&mut json, name);
        json.push_str(",\"city\":");
        write_json_string(&mut json, city);
        json.push_str(",\"score\":");
        write_json_number(&mut json, *score);
        json.push('}');
    }
    json.push(']');
    fs::write(&args[2], json)?;

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "records={}", records.len())?;
    writeln!(out, "active={active}")?;
    writeln!(out, "score_sum={score_sum:.2}")?;
    writeln!(out, "unique_tags={}", tags.len())?;
    writeln!(out, "note_codepoints={note_cp}")?;
    for (name, count) in top {
        writeln!(out, "city={name} {count}")?;
    }
    out.flush()
}
