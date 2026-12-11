# Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
#
# Approach: the file is read into a raw vector. The gzip header is parsed by hand (base R's
# decompressors do not expose the FNAME field), then memDecompress(type = "gzip") inflates the
# whole member in memory. memDecompress checks the CRC-32 in the trailer itself and stops with an
# error on a mismatch (with either of its back ends, libdeflate or zlib), which the spec accepts
# as the CRC verification; the size field is compared here as well.
# Newlines are counted with one vectorised comparison over the raw vector.
#
# R notes: R integers are 32-bit signed, so the little-endian trailer words are assembled as
# doubles. sprintf("%x") needs an R integer, hence the CRC is printed as two 16-bit halves.

path <- commandArgs(trailingOnly = TRUE)[1]
data <- readBin(path, "raw", file.size(path))
n <- length(data)

FEXTRA <- 4L; FNAME <- 8L
if (n < 18 || !identical(data[1:3], as.raw(c(0x1f, 0x8b, 0x08)))) stop("not a gzip/deflate file")
flags <- as.integer(data[4])
pos <- 11                                    # 1-based index of the first byte after the header

# Returns the index of the 0 byte that ends the string starting at `from`.
cstring_end <- function(from) {
  z <- which(data[from:n] == as.raw(0))[1]
  if (is.na(z)) stop("unterminated header string")
  from + z - 1
}
if (bitwAnd(flags, FEXTRA)) pos <- pos + 2 + as.integer(data[pos]) + 256 * as.integer(data[pos + 1])
name <- ""
if (bitwAnd(flags, FNAME)) {
  end <- cstring_end(pos)
  name <- if (end > pos) rawToChar(data[pos:(end - 1)]) else ""
}
# FCOMMENT and FHCRC would follow here; memDecompress skips the whole header itself.

le32 <- function(b) sum(as.numeric(b) * 256^(0:3))
want_crc <- le32(data[(n - 7):(n - 4)])
want_size <- le32(data[(n - 3):n])

out <- memDecompress(data, type = "gzip")   # stops with an error if the CRC-32 does not match
size <- length(out)
if (size %% 2^32 != want_size) stop("gzip trailer mismatch: size")
lines <- sum(out == as.raw(10))

cat(sprintf("name=%s\n", name))
cat(sprintf("bytes=%.0f\n", size))
cat(sprintf("lines=%d\n", lines))
cat(sprintf("crc32=%04x%04x\n", as.integer(want_crc %/% 65536), as.integer(want_crc %% 65536)))
