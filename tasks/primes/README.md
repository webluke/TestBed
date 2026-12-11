# Task 2: `primes` (Sieve of Eratosthenes)

**Arguments:** `N` (integer; small = 100000, default = 20000000)

Algorithm (required):

1. Allocate an array of `N + 1` flags (bytes or booleans), all "prime" except 0 and 1.
2. For each `i` from 2 while `i * i <= N`: if `i` is still marked prime, mark every multiple
   `i*i, i*i + i, ...` up to `N` as composite.
3. Walk the array and collect the count, the sum and the largest prime `<= N`.

Vectorised forms of step 2 (Python slice assignment, R index vectors) are allowed. Bit-packing
is allowed but not required.

**Output** (exactly three lines):

```
count=<number of primes <= N>
sum=<sum of all primes <= N>
last=<largest prime <= N>
```

For N = 100000:

```
count=9592
sum=454396537
last=99991
```

The sum for the default size is about 1.2e13: it needs a 64-bit integer, but it is still exact
in a double.
