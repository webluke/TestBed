# Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices.
#
# Approach: the LCG fills a numeric vector (an explicit loop: each value depends on the
# previous one), which becomes a matrix with byrow = TRUE because the spec fills row-major
# and R matrices are column-major. C[i, j] is computed by two loops around a vectorised dot
# product, sum(A[i, ] * B[, j]): the k-loop runs inside R's vector arithmetic, which is how
# an R programmer writes an inner product without a library multiply. The spec forbids the
# BLAS-backed %*% / crossprod(), so they are not used.

n <- as.integer(commandArgs(trailingOnly = TRUE)[1])
MOD <- 2147483647
state <- 42

# Next n*n values of the Park-Miller LCG, scaled to (0, 1). state * 48271 < 2^47, so the
# double arithmetic is exact.
lcg_matrix <- function() {
  v <- numeric(n * n)
  for (k in seq_along(v)) {
    state <<- (state * 48271) %% MOD
    v[k] <- state / MOD
  }
  matrix(v, nrow = n, ncol = n, byrow = TRUE)
}

a <- lcg_matrix()
b <- lcg_matrix()

c_mat <- matrix(0, nrow = n, ncol = n)
for (i in seq_len(n)) {
  a_row <- a[i, ]
  for (j in seq_len(n)) {
    c_mat[i, j] <- sum(a_row * b[, j])
  }
}

cat(sprintf("trace=%.6f\n", sum(diag(c_mat))))
cat(sprintf("sum=%.6f\n", sum(c_mat)))
