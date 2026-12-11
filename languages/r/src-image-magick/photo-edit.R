# Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a Tk
# window; one pixel read back from the displayed photo image; the result saved as PPM.
#
# Third-party variant "image-magick": magick 2.9.1 (CRAN, ImageMagick bindings) decodes the PPM
# (image_read + image_data), crops (image_crop, then image_repage so no page offset is kept) and
# encodes the crop as PPM bytes (image_write, format "ppm", depth 8: exactly "P6\n<w> <h>\n255\n"
# + pixels). Those bytes are both the output file and the data handed to the Tk photo image. The
# tone curve and the blur stay vectorised R integer maths, as in the stdlib row: ImageMagick's
# level and convolution work in floating point and round differently from the spec.
#
# Toolkit: tcltk (base R, GUI tier 1), see ui-window.R. The cropped PPM is handed to Tk
# (`image create photo -data`, Tk's own PPM reader), shown in a label at 1:1, and the centre
# pixel is read back with `<image> get x y`.
#
# Pixel maths: the decoded image is an integer array of dim (3, width, height). Brightness and
# contrast are one 256-entry lookup table indexed by value. The blur is separable with exact
# intermediate sums: five shifted copies along x (clamped column indices) weighted 1 4 6 4 1,
# then the same along y, rounding only at the end: (sum + 128) %/% 256.
# The code sits in main() so that Rscript does not auto-print the Tcl results at top level.

library(tcltk)
suppressPackageStartupMessages(library(magick))

# Brightness +20 (clamped), then contrast x1.2 around 128, as one table for the values 0..255.
build_lut <- function() {
  b <- pmin(255L, 0:255 + 20L)
  t <- 6L * b - 128L
  ifelse(t <= 0L, 0L, pmin(255L, t %/% 5L))
}

blur <- function(img) {
  w <- dim(img)[2L]
  h <- dim(img)[3L]
  kernel <- c(1L, 4L, 6L, 4L, 1L)
  across <- 0L
  for (i in 1:5) {                             # horizontal sums, up to 4080
    cols <- pmin(pmax(seq_len(w) + i - 3L, 1L), w)
    across <- across + kernel[i] * img[, cols, , drop = FALSE]
  }
  total <- 0L
  for (i in 1:5) {                             # vertical sums of those, up to 65280
    rows <- pmin(pmax(seq_len(h) + i - 3L, 1L), h)
    total <- total + kernel[i] * across[, , rows, drop = FALSE]
  }
  (total + 128L) %/% 256L
}

main <- function() {
  args <- commandArgs(trailingOnly = TRUE)
  dst <- args[2L]
  cx <- as.integer(args[3L]); cy <- as.integer(args[4L])
  cw <- as.integer(args[5L]); ch <- as.integer(args[6L])

  raw_in <- image_data(image_read(args[1L]), channels = "rgb")   # raw, dim c(3, w, h)
  img <- array(as.integer(unclass(raw_in)), dim(raw_in))   # unclass: as.integer() of a magick
                                                           # "bitmap" would transpose it to (h, w, 3)
  rm(raw_in)
  img[] <- build_lut()[img + 1L]               # brightness and contrast
  img <- blur(img)
  # class "bitmap": magick reads the array channel-first, like the one image_data() returns
  edited <- image_read(structure(array(as.raw(img), dim(img)), class = c("bitmap", "rgb")))
  crop <- image_repage(image_crop(edited, geometry_area(cw, ch, cx, cy)))
  ppm <- image_write(crop, format = "ppm", depth = 8)          # raw PPM bytes
  cropped <- image_data(crop, channels = "rgb")

  root <- tktoplevel()
  tkwm.title(root, "Photo")
  tkwm.geometry(root, sprintf("%dx%d", cw, ch))
  image <- tclvalue(tcl("image", "create", "photo", data = as.tclObj(ppm), format = "ppm"))
  label <- tklabel(root, image = image, borderwidth = 0, highlightthickness = 0)
  tkpack(label)

  painted <- FALSE
  tcl("update")                                # map the window and handle the first paint
  tcl("after", "idle", function() painted <<- TRUE)
  while (!painted) tcl("update")

  px <- cw %/% 2L
  py <- ch %/% 2L
  rgb <- as.integer(tcl(image, "get", px, py))   # from the photo image the window shows
  con <- file(dst, "wb")
  writeBin(ppm, con)
  close(con)
  sums <- rowSums(matrix(as.integer(unclass(cropped)), nrow = 3L))
  cat(sprintf("window=%s\nwidth=%d\nheight=%d\nsum_r=%.0f\nsum_g=%.0f\nsum_b=%.0f\ncenter=%d,%d:%d,%d,%d\n",
              tclvalue(tkwm.title(root)), cw, ch, sums[1L], sums[2L], sums[3L], px, py,
              rgb[1L], rgb[2L], rgb[3L]))

  # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with Tk's event loop running.
  hold <- suppressWarnings(as.integer(Sys.getenv("BENCH_HOLD_MS")))
  if (!is.na(hold)) {
    flush(stdout())
    tcl("after", hold, "set ::bench_hold 1")
    tcl("vwait", "::bench_hold")
  }
  tkdestroy(root)
  invisible()
}

main()
