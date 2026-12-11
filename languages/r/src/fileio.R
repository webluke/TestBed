# Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
#
# Approach: readBin(con, "raw", 65536) / writeBin() in a loop. The CRC update is inherently
# sequential (each byte depends on the previous CRC), so it cannot be vectorised; it runs
# as an interpreted per-byte loop and is the slow part of this program.
#
# R-specific detail: R integers are 32-bit *signed* and the bit pattern 0x80000000 is
# NA_integer_, so a CRC (0 .. 2^32-1) cannot live in an R integer. The CRC is therefore a
# double holding the unsigned value, and the update is rewritten exactly:
#   (crc ^ b) & 0xFF   ->  bitwXor(crc %% 256, b)              (both fit in 8 bits)
#   crc >> 8           ->  crc %/% 256                         (fits in 24 bits)
#   table[x] ^ shifted ->  table_hi[x] + bitwXor(table_lo[x], shifted)
# where table_hi is the table entry's top byte (as a double, value * 2^24) and table_lo its
# low 24 bits; since `shifted` < 2^24 the XOR never touches the top byte.

args <- commandArgs(trailingOnly = TRUE)
CHUNK <- 65536L

# The standard 256-entry table, computed with the same split representation.
make_table <- function() {
  tbl <- numeric(256)
  for (n in 0:255) {
    c <- n
    for (k in 1:8) {
      if (c %% 2 == 1) {
        # 0xEDB88320 ^ (c >> 1): split into top byte (0xED) and low 24 bits (0xB88320)
        s <- c %/% 2
        c <- (bitwXor(0xED, s %/% 2^24) * 2^24) + bitwXor(0xB88320, s %% 2^24)
      } else {
        c <- c %/% 2
      }
    }
    tbl[n + 1] <- c
  }
  tbl
}

tbl <- make_table()
table_hi <- (tbl %/% 2^24) * 2^24          # top byte, kept in place
table_lo <- as.integer(tbl %% 2^24)         # low 24 bits, safe as an R integer

crc <- 4294967295                           # 0xFFFFFFFF
total <- 0
fin <- file(args[1], "rb")
fout <- file(args[2], "wb")
repeat {
  chunk <- readBin(fin, "raw", CHUNK)
  if (length(chunk) == 0) break
  for (b in as.integer(chunk)) {
    x <- bitwXor(as.integer(crc %% 256), b) + 1L
    crc <- table_hi[x] + bitwXor(table_lo[x], as.integer(crc %/% 256))
  }
  writeBin(chunk, fout)
  total <- total + length(chunk)
}
close(fin)
close(fout)
crc <- 4294967295 - crc                     # crc ^ 0xFFFFFFFF for a 32-bit value

cat(sprintf("bytes=%.0f\n", total))
# sprintf("%x") needs an R integer, so print the two 16-bit halves.
cat(sprintf("crc32=%04x%04x\n", as.integer(crc %/% 65536), as.integer(crc %% 65536)))
