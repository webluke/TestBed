# Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
#
# Approach: base R's directory API does the walk: list.files(recursive = TRUE,
# include.dirs = TRUE, all.files = TRUE) returns every file and folder below the root as a path
# relative to it (with / separators), and one vectorised file.info() call returns the sizes and
# the directory flags. Everything after that is vector arithmetic: depth = number of "/" + 1,
# a folder is empty when it is nobody's parent (dirname of an entry), extensions come from one
# regex. list.files() does not descend into symbolic links to directories on Windows, and the
# tree has none anyway.
#
# R notes: file names are UTF-8 (R >= 4.2 uses UTF-8 as the native encoding on Windows, and the
# wide-character Win32 API underneath), so non-ASCII names work on every OS. Sizes are doubles
# (exact below 2^53); order(method = "radix") sorts in byte order.

root <- commandArgs(trailingOnly = TRUE)[1]

rel <- list.files(root, recursive = TRUE, include.dirs = TRUE, all.files = TRUE, no.. = TRUE)
info <- file.info(file.path(root, rel), extra_cols = FALSE)
is_dir <- info$isdir
size <- ifelse(is_dir, 0, info$size)
name <- basename(rel)

depth <- lengths(regmatches(rel, gregexpr("/", rel, fixed = TRUE))) + 1L
parents <- unique(dirname(rel))                         # "." for entries directly in the root
empty <- is_dir & !(rel %in% parents)
non_ascii <- grepl("[^\001-\177]", name, useBytes = TRUE)

# Extension: text after the last dot; none if there is no dot, the only dot is first, or the
# name ends with a dot.
ext <- ifelse(grepl("^.+\\.[^.]+$", name), tolower(sub("^.*\\.", "", name)), "(none)")

files <- !is_dir
fsize <- size[files]
largest <- which(files)[which.max(fsize)]
ext_n <- tapply(fsize, ext[files], length)
ext_b <- tapply(fsize, ext[files], sum)
top <- head(order(-ext_b, names(ext_b), method = "radix"), 10)

out <- c(
  sprintf("dirs=%d", sum(is_dir)),
  sprintf("files=%d", sum(files)),
  sprintf("bytes=%.0f", sum(fsize)),
  sprintf("empty_dirs=%d", sum(empty)),
  sprintf("non_ascii=%d", sum(non_ascii)),
  sprintf("max_depth=%d", max(depth)),
  sprintf("largest=%s %.0f", rel[largest], size[largest]),
  sprintf("ext=%s %d %.0f", names(ext_b)[top], as.vector(ext_n)[top], as.vector(ext_b)[top]))
writeLines(enc2utf8(out), useBytes = TRUE)
