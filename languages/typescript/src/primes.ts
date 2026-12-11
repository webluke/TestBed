// Task: primes - Sieve of Eratosthenes up to N.
//
// Approach: a Uint8Array of N+1 flags (1 = prime). Typed arrays are zero-filled, so we fill
// with 1 and clear 0 and 1. Multiples of each prime i are cleared from i*i in steps of i.
//
// TypeScript notes: `number` is an IEEE-754 double at run time (V8 keeps small integers as
// int32 internally). The prime sum for N = 20,000,000 is about 1.2e13, well below 2^53
// (Number.MAX_SAFE_INTEGER), so a plain number accumulates it exactly.

import process from "node:process";

interface SieveResult {
  count: number;
  sum: number;
  last: number;
}

function sieve(n: number): SieveResult {
  const isPrime = new Uint8Array(n + 1).fill(1);
  isPrime[0] = 0;
  if (n >= 1) isPrime[1] = 0;

  for (let i = 2; i * i <= n; i++) {
    if (isPrime[i] === 1) {
      for (let j = i * i; j <= n; j += i) isPrime[j] = 0;
    }
  }

  const result: SieveResult = { count: 0, sum: 0, last: 0 };
  for (let p = 2; p <= n; p++) {
    if (isPrime[p] === 1) {
      result.count++;
      result.sum += p;
      result.last = p;
    }
  }
  return result;
}

const { count, sum, last } = sieve(Number(process.argv[2]));
console.log(`count=${count}\nsum=${sum}\nlast=${last}`);
