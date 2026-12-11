// Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices.
//
// Approach: each matrix is one flat row-major Float64Array (element [i][j] at i*n + j), which
// is contiguous and unboxed, unlike an array of arrays. The loop order is i-k-j: the innermost
// loop walks a row of B and a row of C sequentially, which is cache-friendly.
//
// JavaScript notes: the LCG product state * 48271 is below 2^47, so it is exact in a double
// and `%` gives the exact remainder. toFixed(6) formats like C's "%.6f".

import process from "node:process";

const MOD = 2147483647;
const n = Number(process.argv[2]);

let state = 42;

/** Returns an n x n matrix filled row-major with next() / MOD. */
function fill() {
  const m = new Float64Array(n * n);
  for (let i = 0; i < m.length; i++) {
    state = (state * 48271) % MOD;
    m[i] = state / MOD;
  }
  return m;
}

const a = fill();
const b = fill();
const c = new Float64Array(n * n);

for (let i = 0; i < n; i++) {
  const ci = i * n;
  for (let k = 0; k < n; k++) {
    const aik = a[ci + k];
    const bk = k * n;
    for (let j = 0; j < n; j++) c[ci + j] += aik * b[bk + j];
  }
}

let trace = 0;
let sum = 0;
for (let i = 0; i < n; i++) trace += c[i * n + i];
for (let i = 0; i < c.length; i++) sum += c[i];

console.log(`trace=${trace.toFixed(6)}\nsum=${sum.toFixed(6)}`);
