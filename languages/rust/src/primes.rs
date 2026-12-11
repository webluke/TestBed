//! Task: primes - Sieve of Eratosthenes up to N; print the count, sum and largest prime.
//!
//! Approach: a `Vec<bool>` of N+1 flags, the classic sieve that starts crossing out at i*i
//! (`step_by` over a range), then one iterator pass that counts, sums and remembers the last
//! prime.
//!
//! Rust notes: `vec![true; n + 1]` allocates and fills in one step. Indexing is bounds-checked;
//! the optimiser removes most checks in these simple loops. The sum is a u64.

use std::env;
use std::io::{self, BufWriter, Write};

fn main() -> io::Result<()> {
    let n: usize = env::args()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .expect("usage: primes N");

    let mut is_prime = vec![true; n + 1];
    is_prime[0] = false;
    if n >= 1 {
        is_prime[1] = false;
    }
    let mut i = 2;
    while i * i <= n {
        if is_prime[i] {
            for j in (i * i..=n).step_by(i) {
                is_prime[j] = false;
            }
        }
        i += 1;
    }

    let (mut count, mut sum, mut last) = (0u64, 0u64, 0usize);
    for (p, _) in is_prime.iter().enumerate().filter(|&(_, &prime)| prime) {
        count += 1;
        sum += p as u64;
        last = p;
    }

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "count={count}")?;
    writeln!(out, "sum={sum}")?;
    writeln!(out, "last={last}")?;
    out.flush()
}
