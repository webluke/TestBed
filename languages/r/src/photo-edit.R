# Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a Tk
# window; one pixel read back from the displayed photo image; the result saved as PPM.
#
# Toolkit: tcltk (base R, GUI tier 1), see ui-window.R. The cropped image is handed to Tk as PPM
# bytes (`image create photo -data`, Tk's own PPM reader; a raw vector becomes a Tcl byte array),
# shown in a label at 1:1, and the centre pixel is read back with `<image> get x y`.
#
# Pixel maths: vectorised integer arithmetic over the whole image (every operation runs over all
# 1920*1080*3 values at once in C). The bytes become an integer array of dim (3, width, height),
# the file's own layout. Brightness and contrast are one 256-entry lookup table indexed by value.
# The blur is separable with exact intermediate sums: five shifted copies of the image along x
# (clamped column indices) weighted 1 4 6 4 1, then the same along y, rounding only at the end:
# (sum + 128) %/% 256. The largest sum is 65280, far inside R's 32-bit integers.
# The code sits in main() so that Rscript does not auto-print the Tcl results at top level.

library(tcltk)

read_ppm <- function(path) {
  data <- readBin(path, "raw", file.size(path))
  space <- data %in% charToRaw(" \t\r\n")
  fields <- character()
  pos <- 1L
  while (length(fields) < 4L) {                # magic, width, height, maxval
    while (space[pos]) pos <- pos + 1L
    start <- pos
    while (!space[pos]) pos <- pos + 1L
    fields <- c(fields, rawToChar(data[start:(pos - 1L)]))
  }
  if (fields[1L] != "P6" || fields[4L] != "255") stop("not a P6 PPM with maxval 255")
  w <- as.integer(fields[2L])
  h <- as.integer(fields[3L])
  pos <- pos + 1L                              # exactly one whitespace byte
  list(w = w, h = h, pixels = array(as.integer(data[pos:(pos + w * h * 3L - 1L)]), c(3L, w, h)))
}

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

  ppm_in <- read_ppm(args[1L])
  img <- ppm_in$pixels
  img[] <- build_lut()[img + 1L]               # brightness and contrast
  img <- blur(img)
  cropped <- img[, (cx + 1L):(cx + cw), (cy + 1L):(cy + ch), drop = FALSE]
  ppm <- c(charToRaw(sprintf("P6\n%d %d\n255\n", cw, ch)), as.raw(cropped))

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
  sums <- rowSums(matrix(cropped, nrow = 3L))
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
