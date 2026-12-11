# Task: sort - generate N LCG integers, sort them with sort(), print statistics.
#
# R has no separate growable list type for numbers: the standard container is an atomic
# vector, and growing one element at a time copies it, so the idiomatic form is to
# preallocate numeric(n) and fill it (the spec's "plain array of size N" case). The values
# are kept as doubles because state * 48271 exceeds R's 32-bit integer range.
# sort() on a double vector uses R's default method (radix sort for n < 2^31).
# The checksum is computed vectorised; it stays below 2^53, so double arithmetic is exact.

n <- as.integer(commandArgs(trailingOnly = TRUE)[1])
MOD <- 2147483647

values <- numeric(n)
state <- 12345
for (i in seq_len(n)) {
  state <- (state * 48271) %% MOD
  values[i] <- state
}
values <- sort(values)

idx <- seq_len(n) - 1                      # zero-based indexes, as in the spec
checksum <- sum((values %% 1000) * (idx %% 1000))

cat(sprintf("min=%.0f\n", values[1]))
cat(sprintf("max=%.0f\n", values[n]))
cat(sprintf("median=%.0f\n", values[n %/% 2 + 1]))
cat(sprintf("checksum=%.0f\n", checksum))
