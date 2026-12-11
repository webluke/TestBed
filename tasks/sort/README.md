# Task 4: `sort` (collections and sorting)

**Arguments:** `N` (count; small = 1000, default = 2000000)

1. Create the LCG with **seed 12345**.
2. Append `N` values of `next()` to the language's standard growable list / dynamic array
   (`ArrayList`, `vector`, `[]`, slice, ...). If the language has no growable list, use a plain
   array of size `N`.
3. Sort ascending using the **standard library's sort**. If the language has none (Fortran,
   assembly), implement a quicksort, heapsort or merge sort and say so in the header comment.
4. Compute:
   * `min` = first element, `max` = last element
   * `median` = element at zero-based index `N / 2` (integer division)
   * `checksum` = sum over every zero-based index `i` of `(v[i] mod 1000) * (i mod 1000)`.
     The total stays below 2^53, so a double accumulator is exact.

**Output** (exactly four lines):

```
min=<min>
max=<max>
median=<median>
checksum=<checksum>
```
