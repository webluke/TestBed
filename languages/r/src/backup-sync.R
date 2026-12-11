# Task: backup-sync - hash two folder trees with SHA-256, print a sync plan, copy what changed.
#
# Approach: base R only. list.files(recursive = TRUE, all.files = TRUE) lists every regular file
# below each root as a relative path with "/" separators (the walk itself happens in C; folders
# are not listed). tools::sha256sum() hashes them: the tools package ships with R, and the
# function exists from R 4.5.0 on (older R has md5sum() only; a SHA-256 written in R would take
# hours for 97 MB, so on R < 4.5 the program stops with a message). The plan is computed with
# vector operations (union, match, comparison of the hashes); order(method = "radix") sorts the
# paths in C-locale order, which for UTF-8 strings is byte order. file.copy() copies the content
# of every COPY file after dir.create() has made the folders it needs. Unicode names work on
# Windows because R >= 4.2 runs in UTF-8 there.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 3) stop("usage: backup-sync.R src dst out")
src_root <- args[1]; dst_root <- args[2]; out_root <- args[3]
if (!exists("sha256sum", envir = asNamespace("tools"))) {
  stop("backup-sync needs tools::sha256sum(), which is in R >= 4.5.0 (this is ", R.version.string, ")")
}

# Relative path -> SHA-256 hex of every regular file under root (a named character vector).
scan_tree <- function(root) {
  rel <- list.files(root, recursive = TRUE, all.files = TRUE, no.. = TRUE)
  hashes <- unname(tools::sha256sum(file.path(root, rel)))
  setNames(hashes, rel)
}

src <- scan_tree(src_root)
dst <- scan_tree(dst_root)

paths <- union(names(src), names(dst))
paths <- paths[order(paths, method = "radix")]
s <- src[match(paths, names(src))]
d <- dst[match(paths, names(dst))]
action <- ifelse(is.na(s), "DELETE", ifelse(!is.na(d) & s == d, "SAME", "COPY"))
hash <- ifelse(is.na(s), d, s)

copy <- paths[action == "COPY"]
targets <- file.path(out_root, copy)
dir.create(out_root, recursive = TRUE, showWarnings = FALSE)   # exists even if nothing is copied
for (dir in unique(dirname(targets))) dir.create(dir, recursive = TRUE, showWarnings = FALSE)
if (!all(file.copy(file.path(src_root, copy), targets, overwrite = TRUE))) stop("copy failed")

out <- c(sprintf("src_files=%d", length(src)),
         sprintf("dst_files=%d", length(dst)),
         sprintf("copy=%d", sum(action == "COPY")),
         sprintf("delete=%d", sum(action == "DELETE")),
         sprintf("same=%d", sum(action == "SAME")),
         sprintf("copied_bytes=%.0f", sum(file.size(targets))),
         paste(action, paths, hash, sep = "\t"))
writeLines(enc2utf8(out), useBytes = TRUE)
