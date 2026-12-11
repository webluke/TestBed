//! Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
//!
//! Approach: Rust's standard library has no CSV reader (the `csv` crate is third-party), so this
//! file has a small RFC 4180 state machine. It reads the whole file into memory and returns one
//! record at a time: the unescaped field bytes are appended to a reused buffer and the end of each
//! field is recorded, so a record costs no allocation. Quoted fields may contain commas, doubled
//! quotes and line breaks; records end with CRLF (a bare LF is accepted too). Money is kept in
//! integer cents: "642.68" is split at the dot and parsed as two integers, never as a float.
//!
//! Rust notes: fields are handed out as `&str` borrowed from the record buffer after a UTF-8
//! check; map keys are only turned into owned `String`s the first time a name is seen. `&str`
//! ordering is byte order, which is what the spec asks for.

use std::collections::HashMap;
use std::env;
use std::fs;
use std::io::{self, BufWriter, Write};

/// A minimal RFC 4180 reader over an in-memory byte slice.
struct CsvReader<'a> {
    data: &'a [u8],
    pos: usize,
    buf: Vec<u8>,     // the current record's field contents, unescaped and concatenated
    ends: Vec<usize>, // end offset in `buf` of each field
}

impl<'a> CsvReader<'a> {
    fn new(data: &'a [u8]) -> Self {
        CsvReader { data, pos: 0, buf: Vec::new(), ends: Vec::new() }
    }

    /// Reads the next record; returns false at the end of the input.
    fn next_record(&mut self) -> io::Result<bool> {
        self.buf.clear();
        self.ends.clear();
        let d = self.data;
        if self.pos >= d.len() {
            return Ok(false);
        }
        loop {
            // One field starts here.
            if d.get(self.pos) == Some(&b'"') {
                self.pos += 1;
                loop {
                    let Some(n) = d[self.pos..].iter().position(|&b| b == b'"') else {
                        return Err(io::Error::new(io::ErrorKind::InvalidData, "unterminated quoted field"));
                    };
                    self.buf.extend_from_slice(&d[self.pos..self.pos + n]);
                    self.pos += n + 1;
                    if d.get(self.pos) == Some(&b'"') {
                        self.buf.push(b'"'); // "" is an escaped quote
                        self.pos += 1;
                    } else {
                        break;
                    }
                }
            } else {
                let n = d[self.pos..].iter().position(|&b| matches!(b, b',' | b'\r' | b'\n')).unwrap_or(d.len() - self.pos);
                self.buf.extend_from_slice(&d[self.pos..self.pos + n]);
                self.pos += n;
            }
            self.ends.push(self.buf.len());
            match d.get(self.pos) {
                Some(b',') => self.pos += 1,
                Some(b'\r') if d.get(self.pos + 1) == Some(&b'\n') => {
                    self.pos += 2;
                    return Ok(true);
                }
                Some(b'\n') => {
                    self.pos += 1;
                    return Ok(true);
                }
                None => return Ok(true),
                Some(_) => return Err(io::Error::new(io::ErrorKind::InvalidData, "unexpected character after field")),
            }
        }
    }

    fn field(&self, i: usize) -> io::Result<&str> {
        let start = if i == 0 { 0 } else { self.ends[i - 1] };
        std::str::from_utf8(&self.buf[start..self.ends[i]]).map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))
    }

    fn len(&self) -> usize {
        self.ends.len()
    }
}

fn bad(what: &str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, what.to_string())
}

/// Parses a price with exactly two decimals ("642.68") as integer cents.
fn cents(price: &str) -> io::Result<i64> {
    let (whole, frac) = price.split_once('.').ok_or_else(|| bad("price without '.'"))?;
    if frac.len() != 2 {
        return Err(bad("price must have 2 decimals"));
    }
    let w: i64 = whole.parse().map_err(|_| bad("bad price"))?;
    let f: i64 = frac.parse().map_err(|_| bad("bad price"))?;
    Ok(w * 100 + f)
}

fn money(c: i64) -> String {
    format!("{}.{:02}", c / 100, c % 100)
}

#[derive(Default)]
struct Totals {
    rows: u64,
    quantity: i64,
    revenue: i64,
}

fn main() -> io::Result<()> {
    let path = env::args().nth(1).expect("usage: csv input-path");
    let data = fs::read(path)?;
    let mut reader = CsvReader::new(&data);

    if !reader.next_record()? {
        return Err(bad("empty file"));
    }
    let header: Vec<String> = (0..reader.len()).map(|i| reader.field(i).map(str::to_owned)).collect::<io::Result<_>>()?;
    let col = |name: &str| header.iter().position(|h| h == name).ok_or_else(|| bad("missing column"));
    let (ci, qi, pi, ui, mi) = (col("category")?, col("quantity")?, col("unit_price")?, col("customer")?, col("comment")?);

    let mut rows = 0u64;
    let mut multiline = 0u64;
    let mut by_cat: HashMap<String, Totals> = HashMap::new();
    let mut by_customer: HashMap<String, i64> = HashMap::new();
    while reader.next_record()? {
        if reader.len() != header.len() {
            return Err(bad("wrong number of fields"));
        }
        rows += 1;
        if reader.field(mi)?.contains(['\n', '\r']) {
            multiline += 1;
        }
        let qty: i64 = reader.field(qi)?.parse().map_err(|_| bad("bad quantity"))?;
        let revenue = qty * cents(reader.field(pi)?)?;

        let cat = reader.field(ci)?;
        if !by_cat.contains_key(cat) {
            by_cat.insert(cat.to_owned(), Totals::default());
        }
        let t = by_cat.get_mut(cat).unwrap();
        t.rows += 1;
        t.quantity += qty;
        t.revenue += revenue;

        let customer = reader.field(ui)?;
        match by_customer.get_mut(customer) {
            Some(total) => *total += revenue,
            None => {
                by_customer.insert(customer.to_owned(), revenue);
            }
        }
    }

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "rows={rows}")?;
    writeln!(out, "multiline={multiline}")?;
    let mut cats: Vec<(&String, &Totals)> = by_cat.iter().collect();
    cats.sort_unstable_by(|a, b| a.0.cmp(b.0));
    for (name, t) in cats {
        writeln!(out, "{}|{}|{}|{}", name, t.rows, t.quantity, money(t.revenue))?;
    }
    let (best, best_rev) = by_customer
        .iter()
        .min_by(|a, b| b.1.cmp(a.1).then(a.0.cmp(b.0)))
        .ok_or_else(|| bad("no rows"))?;
    writeln!(out, "top_customer={}|{}", best, money(*best_rev))?;
    out.flush()
}
