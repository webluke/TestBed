# Task 3: `matmul` (floating-point matrix multiply)

**Arguments:** `n` (matrix size; small = 40, default = 300)

1. Create the LCG (see [tasks/README](../README.md)) with **seed 42**.
2. Fill `A` (n x n doubles) in row-major order with `next() / 2147483647.0`.
3. Continue with the **same generator** and fill `B` the same way.
4. Compute `C = A x B` with a naive triple loop (any loop order: `i-j-k`, `i-k-j`, or
   transposing `B` first are all fine). **No** library matrix multiply (BLAS, `%*%`, numpy, etc.).
5. Compute `trace = sum of C[i][i]` and `sum = sum of all C[i][j]`.

**Output** (exactly two lines, 6 decimals):

```
trace=<trace>
sum=<sum>
```

The harness compares these numbers with a relative tolerance of 1e-9, so different summation
orders are fine.
