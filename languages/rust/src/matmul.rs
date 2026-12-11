//! Task: matmul - multiply two n x n matrices of LCG doubles with a naive triple loop.
//!
//! Approach: matrices are flat `Vec<f64>` in row-major order (index i*n+j). The loop order is
//! i-k-j: the innermost loop zips a row of B with a row of C, which walks both sequentially and
//! lets the compiler drop bounds checks (and vectorise the loop with SSE2).
//!
//! Rust notes: the shared LCG implements `Iterator`, so filling a matrix is `take(n*n)` +
//! `map` + `collect`. Rust never contracts a*b+c into an FMA on its own, so results are plain
//! IEEE-754 multiply-then-add.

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

/// Fills an n x n matrix in row-major order with next() / 2147483647.
fn random_matrix(rng: &mut Lcg, n: usize) -> Vec<f64> {
    rng.take(n * n)
        .map(|v| v as f64 / 2_147_483_647.0)
        .collect()
}

fn main() -> io::Result<()> {
    let n: usize = env::args()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .expect("usage: matmul n");

    let mut rng = Lcg { state: 42 };
    let a = random_matrix(&mut rng, n);
    let b = random_matrix(&mut rng, n); // same generator, continues where A stopped

    let mut c = vec![0.0f64; n * n];
    for (a_row, c_row) in a.chunks_exact(n).zip(c.chunks_exact_mut(n)) {
        for (&aik, b_row) in a_row.iter().zip(b.chunks_exact(n)) {
            for (cij, &bkj) in c_row.iter_mut().zip(b_row) {
                *cij += aik * bkj;
            }
        }
    }

    let trace: f64 = (0..n).map(|i| c[i * n + i]).sum();
    let sum: f64 = c.iter().sum();

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "trace={trace:.6}")?;
    writeln!(out, "sum={sum:.6}")?;
    out.flush()
}
