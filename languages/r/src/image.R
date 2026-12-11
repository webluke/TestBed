# Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
#
# Approach: the whole file is read as a raw vector. The header is parsed by walking the
# first bytes; the pixels are then handled fully vectorised:
#   * every third byte gives the R, G and B planes; gray = (299R + 587G + 114B) %/% 1000;
#   * the gray image becomes a w x h matrix (column x = image x), so matrix(gray, w, h)
#     matches the row-major pixel order without copying;
#   * the blur is separable: a horizontal 3-tap sum (rows indexed with clamped x-1 / x+1
#     index vectors), then a vertical 3-tap sum of those, then %/% 9 (integer division).
#     This gives exactly the same result as summing the 9 neighbours directly.
# as.vector() of the result is again row-major, ready to write as PGM bytes.

args <- commandArgs(trailingOnly = TRUE)

data <- readBin(args[1], "raw", file.size(args[1]))

# Header: "P6" <ws> width <ws> height <ws> maxval <single ws> pixels
is_space <- function(byte) byte %in% as.raw(c(0x20, 0x09, 0x0a, 0x0d, 0x0b, 0x0c))
fields <- character(0)
pos <- 1
while (length(fields) < 4) {
  while (is_space(data[pos])) pos <- pos + 1
  start <- pos
  while (!is_space(data[pos])) pos <- pos + 1
  fields <- c(fields, rawToChar(data[start:(pos - 1)]))
}
pos <- pos + 1                               # the single whitespace byte after maxval
if (fields[1] != "P6") stop("not a binary PPM")
w <- as.integer(fields[2])
h <- as.integer(fields[3])
npix <- w * h

rgb <- as.integer(data[pos:(pos + 3 * npix - 1)])
gray <- (299L * rgb[seq.int(1, by = 3, length.out = npix)] +
         587L * rgb[seq.int(2, by = 3, length.out = npix)] +
         114L * rgb[seq.int(3, by = 3, length.out = npix)]) %/% 1000L
img <- matrix(gray, nrow = w, ncol = h)     # img[x, y]

# Clamped neighbour indexes along each axis.
left  <- pmax(seq_len(w) - 1L, 1L)
right <- pmin(seq_len(w) + 1L, w)
up    <- pmax(seq_len(h) - 1L, 1L)
down  <- pmin(seq_len(h) + 1L, h)

hsum <- img[left, , drop = FALSE] + img + img[right, , drop = FALSE]
vsum <- hsum[, up, drop = FALSE] + hsum + hsum[, down, drop = FALSE]
out <- as.vector(vsum %/% 9L)

con <- file(args[2], "wb")
writeBin(charToRaw(sprintf("P5\n%d %d\n255\n", w, h)), con)
writeBin(as.raw(out), con)
close(con)

weights <- (seq_len(npix) - 1) %% 251 + 1
cat(sprintf("width=%d\n", w))
cat(sprintf("height=%d\n", h))
cat(sprintf("sum=%.0f\n", sum(as.numeric(out))))
cat(sprintf("weighted=%.0f\n", sum(as.numeric(out) * weights)))
