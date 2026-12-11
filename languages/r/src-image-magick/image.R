# Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
#
# Third-party variant "image-magick": magick 2.9.1 (CRAN, ImageMagick bindings) decodes the PPM
# (image_read) and encodes the PGM (image_write, format "pgm", depth 8); its PNM writer emits
# exactly "P5\n<w> <h>\n255\n" (a "#" line appears only when an image has a comment, and these
# have none). Grayscale and the blur stay vectorised R, as in the stdlib row: ImageMagick's
# grayscale and convolution work in floating point and round differently from the spec.
#   * image_data(channels = "rgb") gives a raw array of dim (3, width, height), the file's order;
#     gray = (299R + 587G + 114B) %/% 1000 over the three planes;
#   * the blur is separable: a horizontal 3-tap sum with clamped x-1 / x+1 index vectors, then a
#     vertical 3-tap sum, then %/% 9 (integer division), equal to summing the 9 neighbours;
#   * the result goes back as a raw "bitmap" array of dim (1, width, height) through image_read.
suppressPackageStartupMessages(library(magick))

args <- commandArgs(trailingOnly = TRUE)

src <- image_read(args[1])
rgb <- unclass(image_data(src, channels = "rgb"))   # raw, dim c(3, w, h); unclass: as.integer()
                                                     # of a magick "bitmap" transposes it
w <- dim(rgb)[2]
h <- dim(rgb)[3]
npix <- w * h
rm(src)

gray <- (299L * as.integer(rgb[1, , ]) + 587L * as.integer(rgb[2, , ]) + 114L * as.integer(rgb[3, , ])) %/% 1000L
img <- matrix(gray, nrow = w, ncol = h)        # img[x, y]

# Clamped neighbour indexes along each axis.
left  <- pmax(seq_len(w) - 1L, 1L)
right <- pmin(seq_len(w) + 1L, w)
up    <- pmax(seq_len(h) - 1L, 1L)
down  <- pmin(seq_len(h) + 1L, h)

hsum <- img[left, , drop = FALSE] + img + img[right, , drop = FALSE]
vsum <- hsum[, up, drop = FALSE] + hsum + hsum[, down, drop = FALSE]
out <- as.vector(vsum %/% 9L)

# class "bitmap": magick reads the array channel-first, like the one image_data() returns
image_write(image_read(structure(array(as.raw(out), c(1L, w, h)), class = c("bitmap", "gray"))), args[2],
            format = "pgm", depth = 8)

weights <- (seq_len(npix) - 1) %% 251 + 1
cat(sprintf("width=%d\n", w))
cat(sprintf("height=%d\n", h))
cat(sprintf("sum=%.0f\n", sum(as.numeric(out))))
cat(sprintf("weighted=%.0f\n", sum(as.numeric(out) * weights)))
