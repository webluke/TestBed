//! Task: sort - generate N LCG values into a Vec, sort it, print min/max/median/checksum.
//!
//! Approach: push N values into a `Vec<u64>` (Rust's growable array), sort it with the standard
//! library's `sort_unstable`, then one pass for the checksum.
//!
//! Rust notes: `Vec::with_capacity(n)` reserves the final size up front, as a Rust developer
//! does when the length is known. `sort_unstable` (an introsort-style pattern-defeating
//! quicksort) is the idiomatic choice for plain integers, where stability is meaningless; the
//! stable `sort` (a merge sort) would also be allowed.

use std::env;
use std::io::{self, BufWriter, Write};

/// The Park-Miller "minimal standard" generator shared by all languages.
struct Lcg {
    state: u64,
}

impl Iterator for Lcg {
    type Item = u64;

    fn next(&mut self) -> Option<u64> {
        self.state = self.state * 48271 % 2_147_483_647;
        Some(self.state)
    }
}

fn main() -> io::Result<()> {
    let n: usize = env::args()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .expect("usage: sort N");

    let mut rng = Lcg { state: 12345 };
    let mut values: Vec<u64> = Vec::with_capacity(n);
    for _ in 0..n {
        values.push(rng.next().unwrap());
    }

    values.sort_unstable();

    let checksum: u64 = values
        .iter()
        .enumerate()
        .map(|(i, &v)| (v % 1000) * (i as u64 % 1000))
        .sum();

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "min={}", values[0])?;
    writeln!(out, "max={}", values[n - 1])?;
    writeln!(out, "median={}", values[n / 2])?;
    writeln!(out, "checksum={checksum}")?;
    out.flush()
}
