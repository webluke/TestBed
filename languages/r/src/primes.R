# Task: primes - Sieve of Eratosthenes up to N.
#
# Approach: a logical vector where sieve[k] says whether k is prime (R vectors are 1-based,
# so the number 0 needs no slot). Multiples are cleared with a vectorised index assignment,
# sieve[seq.int(i*i, n, by = i)] <- FALSE, the idiomatic R form of the inner loop.
# which() then returns the primes. Their sum (~1.2e13 for the default size) overflows R's
# 32-bit integers, so it is summed as doubles, which are exact below 2^53.

n <- as.integer(commandArgs(trailingOnly = TRUE)[1])

sieve <- rep(TRUE, n)
sieve[1] <- FALSE
i <- 2L
while (i * i <= n) {
  if (sieve[i]) sieve[seq.int(i * i, n, by = i)] <- FALSE
  i <- i + 1L
}

primes <- which(sieve)
last <- if (length(primes) > 0) primes[length(primes)] else 0
cat(sprintf("count=%d\n", length(primes)))
cat(sprintf("sum=%.0f\n", sum(as.numeric(primes))))
cat(sprintf("last=%d\n", last))
