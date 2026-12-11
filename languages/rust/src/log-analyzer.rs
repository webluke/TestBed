//! Task: log-analyzer - web access log statistics (combined log format + response time).
//!
//! Approach: Rust's standard library has no regular expression engine (`regex` is a crate), so
//! every line is checked by a hand-written left-to-right scanner that accepts exactly the lines
//! the spec's expression matches. Every part of the expression is deterministic (each `\S+` and
//! `[^"]*` runs to the next space or quote, the digit groups have fixed or bounded lengths), so a
//! single pass with no backtracking gives the same answer as the regex. The file is streamed
//! line by line through a 1 MiB BufReader into one reused buffer.
//!
//! Aggregates: distinct client IPs in a HashSet, requests per hour in a BTreeMap keyed by the
//! "YYYY-MM-DDTHH" text (so it iterates in order), and per URL a Vec of response times, sorted at
//! the end for the nearest-rank p95. Percentages are rounded half-up in integer arithmetic.
//!
//! Rust notes: std only, no `unsafe`. Keys are byte slices copied only when first seen.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::fs::File;
use std::io::{self, BufRead, BufReader, BufWriter, Write};

const MONTHS: [&[u8; 3]; 12] = [b"Jan", b"Feb", b"Mar", b"Apr", b"May", b"Jun", b"Jul", b"Aug", b"Sep", b"Oct", b"Nov", b"Dec"];
const MIN_P95_REQUESTS: usize = 20;

/// The fields of a well-formed line that the statistics need (slices of the line).
struct Entry<'a> {
    ip: &'a [u8],
    hour_key: [u8; 13], // "YYYY-MM-DDTHH"
    target: &'a [u8],
    status_class: usize,
    bytes: u64,
    micros: u64,
}

/// A cursor over one line; each method consumes one part of the pattern or fails.
struct Scan<'a> {
    s: &'a [u8],
    i: usize,
}

impl<'a> Scan<'a> {
    fn lit(&mut self, text: &[u8]) -> Option<()> {
        if self.s[self.i..].starts_with(text) {
            self.i += text.len();
            Some(())
        } else {
            None
        }
    }

    /// `\d{min,max}`, greedy; returns the digits.
    fn digits(&mut self, min: usize, max: usize) -> Option<&'a [u8]> {
        let start = self.i;
        while self.i < self.s.len() && self.i - start < max && self.s[self.i].is_ascii_digit() {
            self.i += 1;
        }
        if self.i - start >= min { Some(&self.s[start..self.i]) } else { None }
    }

    /// One character satisfying `ok`.
    fn one(&mut self, ok: impl Fn(u8) -> bool) -> Option<u8> {
        let c = *self.s.get(self.i)?;
        if ok(c) {
            self.i += 1;
            Some(c)
        } else {
            None
        }
    }

    /// `[^stop]*` (min 0) or `[^stop]+` (min 1): everything up to the next `stop` byte.
    fn until(&mut self, stop: u8, min: usize) -> Option<&'a [u8]> {
        let start = self.i;
        while self.i < self.s.len() && self.s[self.i] != stop {
            self.i += 1;
        }
        if self.i - start >= min { Some(&self.s[start..self.i]) } else { None }
    }
}

fn number(digits: &[u8]) -> u64 {
    digits.iter().fold(0u64, |n, &d| n.wrapping_mul(10).wrapping_add(u64::from(d - b'0')))
}

/// Matches one line (without its '\n') against the spec's expression; None if malformed.
fn parse(line: &[u8]) -> Option<Entry<'_>> {
    let mut p = Scan { s: line, i: 0 };
    // 1: client IP, then " - ", 2: user
    let ip_start = p.i;
    p.digits(1, 3)?;
    for _ in 0..3 {
        p.lit(b".")?;
        p.digits(1, 3)?;
    }
    let ip = &line[ip_start..p.i];
    p.lit(b" - ")?;
    p.until(b' ', 1)?;
    // 3-9: [DD/Mon/YYYY:HH:MM:SS +ZZZZ]
    p.lit(b" [")?;
    let dd = p.digits(2, 2)?;
    p.lit(b"/")?;
    let mon_start = p.i;
    p.one(|c| c.is_ascii_uppercase())?;
    p.one(|c| c.is_ascii_lowercase())?;
    p.one(|c| c.is_ascii_lowercase())?;
    let mon = &line[mon_start..p.i];
    p.lit(b"/")?;
    let yyyy = p.digits(4, 4)?;
    p.lit(b":")?;
    let hh = p.digits(2, 2)?;
    p.lit(b":")?;
    p.digits(2, 2)?;
    p.lit(b":")?;
    p.digits(2, 2)?;
    p.lit(b" ")?;
    p.one(|c| c == b'+' || c == b'-')?;
    p.digits(4, 4)?;
    // 10-12: "METHOD target HTTP/d.d"
    p.lit(b"] \"")?;
    p.until(b' ', 1).filter(|m| m.iter().all(u8::is_ascii_uppercase))?;
    p.lit(b" ")?;
    let target = p.until(b' ', 1)?;
    p.lit(b" HTTP/")?;
    p.digits(1, 1)?;
    p.lit(b".")?;
    p.digits(1, 1)?;
    p.lit(b"\" ")?;
    // 13: status, 14: bytes
    let status = p.one(|c| (b'1'..=b'5').contains(&c))?;
    p.digits(2, 2)?;
    p.lit(b" ")?;
    let bytes = if p.lit(b"-").is_some() { 0 } else { number(p.digits(1, usize::MAX)?) };
    // 15, 16: "referer" "user agent", 17: response time, then the end of the line
    p.lit(b" \"")?;
    p.until(b'"', 0)?;
    p.lit(b"\" \"")?;
    p.until(b'"', 0)?;
    p.lit(b"\" ")?;
    let micros = number(p.digits(1, usize::MAX)?);
    if p.i != line.len() {
        return None;
    }

    let month = MONTHS.iter().position(|m| m.as_slice() == mon)? + 1;
    let mut hour_key = *b"YYYY-MM-DDTHH";
    hour_key[0..4].copy_from_slice(yyyy);
    hour_key[5] = b'0' + (month / 10) as u8;
    hour_key[6] = b'0' + (month % 10) as u8;
    hour_key[8..10].copy_from_slice(dd);
    hour_key[11..13].copy_from_slice(hh);
    Some(Entry { ip, hour_key, target, status_class: usize::from(status - b'0'), bytes, micros })
}

/// count/total in percent, two decimals, rounded half-up in integers.
fn pct(count: u64, total: u64) -> String {
    let h = if total == 0 { 0 } else { (count * 20000 + total) / (2 * total) };
    format!("{}.{:02}", h / 100, h % 100)
}

fn main() -> io::Result<()> {
    let path = env::args().nth(1).expect("usage: log-analyzer log-path");
    let mut reader = BufReader::with_capacity(1 << 20, File::open(&path)?);

    let (mut lines, mut malformed, mut total_bytes) = (0u64, 0u64, 0u64);
    let mut ips: HashSet<Vec<u8>> = HashSet::new();
    let mut status_class = [0u64; 6];
    let mut hours: BTreeMap<[u8; 13], u64> = BTreeMap::new();
    let mut times: HashMap<Vec<u8>, Vec<u64>> = HashMap::new();

    let mut buf: Vec<u8> = Vec::with_capacity(512);
    loop {
        buf.clear();
        if reader.read_until(b'\n', &mut buf)? == 0 {
            break;
        }
        lines += 1;
        let line = buf.strip_suffix(b"\n").unwrap_or(&buf);
        let Some(e) = parse(line) else {
            malformed += 1;
            continue;
        };
        if !ips.contains(e.ip) {
            ips.insert(e.ip.to_vec());
        }
        status_class[e.status_class] += 1;
        total_bytes += e.bytes;
        *hours.entry(e.hour_key).or_insert(0) += 1;
        let url = match e.target.iter().position(|&c| c == b'?') {
            Some(q) => &e.target[..q],
            None => e.target,
        };
        match times.get_mut(url) {
            Some(v) => v.push(e.micros),
            None => {
                times.insert(url.to_vec(), vec![e.micros]);
            }
        }
    }

    let requests = lines - malformed;
    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "lines={lines}\nrequests={requests}\nmalformed={malformed}\nunique_ips={}\nbytes={total_bytes}", ips.len())?;
    for c in 1..=5 {
        writeln!(out, "status {c}xx {} {}", status_class[c], pct(status_class[c], requests))?;
    }
    for (key, n) in &hours {
        writeln!(out, "hour {} {n}", String::from_utf8_lossy(key))?;
    }

    let mut by_count: Vec<(&Vec<u8>, &mut Vec<u64>)> = times.iter_mut().collect();
    by_count.sort_unstable_by(|a, b| b.1.len().cmp(&a.1.len()).then_with(|| a.0.cmp(b.0)));
    for (rank, (url, ts)) in by_count.iter().take(10).enumerate() {
        writeln!(out, "top_count {} {} {}", rank + 1, ts.len(), String::from_utf8_lossy(url))?;
    }
    // Nearest-rank p95 for URLs with enough requests: the value at 1-based rank ceil(0.95 n).
    let mut p95: Vec<(u64, usize, &Vec<u8>)> = Vec::new();
    for (url, ts) in by_count {
        if ts.len() >= MIN_P95_REQUESTS {
            ts.sort_unstable();
            p95.push((ts[(95 * ts.len() + 99) / 100 - 1], ts.len(), url));
        }
    }
    p95.sort_unstable_by(|a, b| b.0.cmp(&a.0).then_with(|| a.2.cmp(b.2)));
    for (rank, (p, n, url)) in p95.iter().take(10).enumerate() {
        writeln!(out, "top_p95 {} {p} {n} {}", rank + 1, String::from_utf8_lossy(url))?;
    }
    out.flush()
}
