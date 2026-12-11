//! Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
//!
//! Approach: read the whole file with `fs::read`, lower-case it in place, split it on every
//! non-letter byte, and count the non-empty pieces in a `HashMap<&[u8], u64>`. The distinct
//! words are then sorted by count descending, word ascending.
//!
//! Rust notes: the map keys borrow slices of the file buffer, so no word is ever copied.
//! `HashMap` uses the standard SipHash-1-3 hasher (DoS-resistant, not the fastest); a faster
//! hasher would need a crate or a hand-written one, so the default is kept. Byte slices
//! compare byte-wise, as the spec requires.

use std::collections::HashMap;
use std::env;
use std::fs;
use std::io::{self, BufWriter, Write};

fn main() -> io::Result<()> {
    let path = env::args().nth(1).expect("usage: wordfreq path");
    let mut data = fs::read(path)?;
    data.make_ascii_lowercase();

    let mut counts: HashMap<&[u8], u64> = HashMap::new();
    let mut total = 0u64;
    for word in data
        .split(|b| !b.is_ascii_alphabetic())
        .filter(|w| !w.is_empty())
    {
        *counts.entry(word).or_insert(0) += 1;
        total += 1;
    }

    let mut entries: Vec<(&[u8], u64)> = counts.iter().map(|(&w, &c)| (w, c)).collect();
    entries.sort_unstable_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(b.0)));

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "total={total}")?;
    writeln!(out, "unique={}", counts.len())?;
    for (word, count) in entries.iter().take(10) {
        out.write_all(word)?;
        writeln!(out, " {count}")?;
    }
    out.flush()
}
