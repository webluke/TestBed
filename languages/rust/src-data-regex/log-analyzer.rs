//! Task: log-analyzer - web access log statistics (combined log format + response time).
//!
//! Third-party variant: the `regex` crate (`regex::bytes::Regex`, a lazy DFA / one-pass engine
//! with no backtracking) matches every line against the spec's expression unchanged, and the
//! capture groups give the fields. The month is then checked against the twelve names. The rest is
//! the std row: the file is streamed through a 1 MiB BufReader into one reused buffer; distinct
//! IPs in a HashSet, requests per hour in a BTreeMap keyed by "YYYY-MM-DDTHH", per URL a Vec of
//! response times sorted at the end for the nearest-rank p95.
//!
//! Rust notes: `(?-u)` makes `\d` and `\S` byte classes (the file is ASCII, so the matches are the
//! same as with Unicode classes, and the DFA is smaller).

use regex::bytes::Regex;
use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::fs::File;
use std::io::{self, BufRead, BufReader, BufWriter, Write};

const MONTHS: [&[u8]; 12] = [b"Jan", b"Feb", b"Mar", b"Apr", b"May", b"Jun", b"Jul", b"Aug", b"Sep", b"Oct", b"Nov", b"Dec"];
const MIN_P95_REQUESTS: usize = 20;
const LINE_RE: &str = r#"(?-u)^(\d{1,3}(?:\.\d{1,3}){3}) - (\S+) \[(\d{2})/([A-Z][a-z]{2})/(\d{4}):(\d{2}):(\d{2}):(\d{2}) ([+-]\d{4})\] "([A-Z]+) (\S+) (HTTP/\d\.\d)" ([1-5]\d\d) (\d+|-) "([^"]*)" "([^"]*)" (\d+)$"#;

/// Integer half-up percentage with two decimals: h = (count*20000 + total) div (2*total).
fn pct(count: u64, total: u64) -> String {
    if total == 0 {
        return "0.00".to_string();
    }
    let h = (count * 20000 + total) / (2 * total);
    format!("{}.{:02}", h / 100, h % 100)
}

fn num(digits: &[u8]) -> u64 {
    digits.iter().fold(0u64, |n, &d| n * 10 + u64::from(d - b'0'))
}

fn main() -> io::Result<()> {
    let path = env::args().nth(1).expect("usage: log-analyzer log-path");
    let re = Regex::new(LINE_RE).expect("valid expression");
    let mut caps = re.capture_locations();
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
        let g = |caps: &regex::bytes::CaptureLocations, i: usize| caps.get(i).map_or(&line[0..0], |(s, e)| &line[s..e]);
        let month = if re.captures_read(&mut caps, line).is_some() { MONTHS.iter().position(|m| *m == g(&caps, 4)) } else { None };
        let Some(month) = month else {
            malformed += 1;
            continue;
        };
        let ip = g(&caps, 1);
        if !ips.contains(ip) {
            ips.insert(ip.to_vec());
        }
        status_class[usize::from(g(&caps, 13)[0] - b'0')] += 1;
        let bytes = g(&caps, 14);
        if bytes != b"-" {
            total_bytes += num(bytes);
        }
        // "YYYY-MM-DDTHH" from the timestamp text as written.
        let mut key = [0u8; 13];
        key[..4].copy_from_slice(g(&caps, 5));
        key[4] = b'-';
        key[5] = b'0' + (month as u8 + 1) / 10;
        key[6] = b'0' + (month as u8 + 1) % 10;
        key[7] = b'-';
        key[8..10].copy_from_slice(g(&caps, 3));
        key[10] = b'T';
        key[11..13].copy_from_slice(g(&caps, 6));
        *hours.entry(key).or_insert(0) += 1;
        let target = g(&caps, 11);
        let url = match target.iter().position(|&c| c == b'?') {
            Some(q) => &target[..q],
            None => target,
        };
        let micros = num(g(&caps, 17));
        match times.get_mut(url) {
            Some(v) => v.push(micros),
            None => {
                times.insert(url.to_vec(), vec![micros]);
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
