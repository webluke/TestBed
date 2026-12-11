// Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices.
//
// Approach: each matrix is one flat row-major Float64Array (element [i][j] at i*n + j), which
// is contiguous and unboxed, unlike an array of arrays. The loop order is i-k-j: the innermost
// loop walks a row of B and a row of C sequentially, which is cache-friendly.
//
// TypeScript notes: the LCG is a small class-free closure typed as `() => number`. The product
// state * 48271 is below 2^47, so it is exact in a double. toFixed(6) formats like "%.6f".

import process from "node:process";

const MOD = 2147483647;

/** Park-Miller "minimal standard" generator: returns next() as a function. */
function lcg(seed: number): () => number {
  let state = seed;
  return (): number => {
    state = (state * 48271) % MOD;
    return state;
  };
}

/** Returns an n x n matrix filled row-major with next() / MOD. */
function fill(n: number, next: () => number): Float64Array {
  const m = new Float64Array(n * n);
  for (let i = 0; i < m.length; i++) m[i] = next() / MOD;
  return m;
}

function multiply(a: Float64Array, b: Float64Array, n: number): Float64Array {
  const c = new Float64Array(n * n);
  for (let i = 0; i < n; i++) {
    const ci = i * n;
    for (let k = 0; k < n; k++) {
      const aik = a[ci + k];
      const bk = k * n;
      for (let j = 0; j < n; j++) c[ci + j] += aik * b[bk + j];
    }
  }
  return c;
}

const n = Number(process.argv[2]);
const next = lcg(42);
const a = fill(n, next);
const b = fill(n, next);
const c = multiply(a, b, n);

let trace = 0;
let sum = 0;
for (let i = 0; i < n; i++) trace += c[i * n + i];
for (let i = 0; i < c.length; i++) sum += c[i];

console.log(`trace=${trace.toFixed(6)}\nsum=${sum.toFixed(6)}`);
