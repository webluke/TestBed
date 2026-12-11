// Task: primes - Sieve of Eratosthenes up to N.
//
// Approach: a Uint8Array of N+1 flags (1 = prime). Typed arrays are zero-filled, so we fill
// with 1 and clear 0 and 1. Multiples of each prime i are cleared from i*i in steps of i.
//
// JavaScript notes: every number is an IEEE-754 double, but V8 keeps small integers as int32
// ("Smis") in tight loops. The prime sum for N = 20,000,000 is about 1.2e13, well below 2^53,
// so a plain number accumulates it exactly (no BigInt needed).

import process from "node:process";

const n = Number(process.argv[2]);

const sieve = new Uint8Array(n + 1).fill(1);
sieve[0] = 0;
if (n >= 1) sieve[1] = 0;

for (let i = 2; i * i <= n; i++) {
  if (sieve[i] === 1) {
    for (let j = i * i; j <= n; j += i) sieve[j] = 0;
  }
}

let count = 0;
let sum = 0;
let last = 0;
for (let p = 2; p <= n; p++) {
  if (sieve[p] === 1) {
    count++;
    sum += p;
    last = p;
  }
}

console.log(`count=${count}\nsum=${sum}\nlast=${last}`);
