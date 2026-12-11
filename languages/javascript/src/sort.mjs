// Task: sort - generate N LCG integers into a growable array, sort them, print statistics.
//
// Approach: a plain Array grown with push() (the language's standard growable list), sorted
// with Array.prototype.sort and a numeric comparator. The comparator is required: without
// one, sort() compares elements as strings. V8 implements Array.prototype.sort as TimSort.
//
// JavaScript notes: copying into a Float64Array/Int32Array and calling its sort() (numeric by
// default, no comparator calls) is typically several times faster; we stay with Array because
// the task asks for the standard growable list. All values and the checksum (< 2^53) are exact
// in doubles.

import process from "node:process";

const MOD = 2147483647;
const n = Number(process.argv[2]);

let state = 12345;
const values = [];
for (let i = 0; i < n; i++) {
  state = (state * 48271) % MOD;
  values.push(state);
}

values.sort((x, y) => x - y);

let checksum = 0;
for (let i = 0; i < n; i++) checksum += (values[i] % 1000) * (i % 1000);

console.log(
  `min=${values[0]}\nmax=${values[n - 1]}\nmedian=${values[Math.floor(n / 2)]}\nchecksum=${checksum}`,
);
