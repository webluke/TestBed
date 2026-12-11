# R

**Tested with:** R 4.6.2 (`Rscript`) on Windows 11 x64, macOS (Apple silicon, Homebrew) and
Ubuntu 24.04 (from CRAN's apt repository; Ubuntu's own `r-base` is 4.3.3). Needs R >= 4.0 (`serverSocket`,
`paste0(recycle0 = TRUE)`).

## Install

| OS | Command |
|----|---------|
| Windows | `scoop install r` or `winget install RProject.R` |
| macOS | `brew install r` (or the CRAN installer) |
| Linux (Debian/Ubuntu) | `sudo apt install r-base-core` |

No build step: the harness runs `Rscript --vanilla src/<task>.R <args>` (`--vanilla` skips
site/user profiles so the measurement is reproducible). On Windows `Rscript.exe` starts
`Rterm.exe` as a child process; the harness measures the whole process tree.

## Design notes

* **Base R only** (no `library()` calls at all). Idiomatic R is vectorised, so loops are used
  only where each step depends on the previous one (the LCG and the CRC).
* `primes`: logical vector; multiples cleared with `sieve[seq.int(i*i, n, by = i)] <- FALSE`.
  The prime sum exceeds 32-bit integers, so it is summed as doubles (exact below 2^53).
* `matmul`: the spec forbids `%*%` / `crossprod` (BLAS). C is built with two loops around a
  vectorised dot product `sum(A[i, ] * B[, j])`. Matrices are filled with `byrow = TRUE`
  because R is column-major.
* `sort`: R's growable container is the atomic vector, but growing it one element at a time
  copies it, so the vector is preallocated with `numeric(n)`. Sorted with `sort()`.
* `wordfreq`: `strsplit` on `[^a-z]+`, then `unique()` + `match()` (hash table) +
  `tabulate()` to count; `order(..., method = "radix")` gives byte-wise (C-locale) word order.
* `fileio`: R integers are 32-bit signed and `0x80000000` is `NA_integer_`, so the CRC is
  kept as a double; the XOR with a table entry is split into its top byte (added back as a
  double) and low 24 bits (`bitwXor` on safe integers). The per-byte loop is interpreted
  and is by far the slowest part of the R suite.
* `image`: fully vectorised; the gray image is a `w x h` matrix so the row-major pixel order
  needs no transpose, and the separable blur uses clamped index vectors.
* `http`: base R has no HTTP server, so it is built on the raw TCP sockets of base R
  (`serverSocket` / `socketAccept`), serving one connection at a time with
  `Connection: close`. `serverSocket(port)` has no address parameter and binds all
  interfaces rather than only 127.0.0.1 (on Windows this may trigger a firewall prompt).

## Desktop and UI tasks

| Task | Base R facility | Notes |
|------|-----------------|-------|
| `json` | none (hand-written parser) | Base R has no JSON reader (`jsonlite` is a CRAN package). The parser is vectorised rather than a character loop: one PCRE `gregexpr()` tokenises the document, strings are unescaped with fixed `gsub()` passes (`regmatches<-` only for `\uXXXX`, surrogate pairs combined before `intToUtf8()`), `as.numeric()` converts all numbers at once, nesting depth is a `cumsum()`, each token's container is found per depth with `findInterval()`, the grammar is checked as vector comparisons with the previous token, and the tree is built bottom-up with one `split()` per depth level. It rejects invalid JSON (trailing commas, `01`, bad escapes, unbalanced brackets, ...). Code points: `nchar(type = "chars")`. |
| `csv` | `read.csv()` | Handles RFC 4180 (quoted commas, `""`, line breaks in fields). All columns read as character; `unit_price` becomes integer cents by deleting the dot; `rowsum()` totals; `order(method = "radix")` gives byte order. |
| `fswalk` | `list.files(recursive = TRUE, include.dirs = TRUE, all.files = TRUE)` + `file.info()` | The walk itself happens in C; depth, empty folders and extensions are vector operations on the relative paths. Unicode names work on Windows because R >= 4.2 is UTF-8 there. |
| `gunzip` | `memDecompress(type = "gzip")` | The header is parsed by hand for `FNAME` (base R does not expose it). `memDecompress` verifies the trailer CRC-32 itself (errors on a mismatch; checked with a corrupted file on Windows, macOS and Linux); the size field is compared in R. |
| `ui-window` | `tcltk` | **GUI tier 1** on Windows, macOS and Linux: `tcltk` is a base package (Tk ships with the Windows and macOS R installers and with `r-base` on Linux; macOS needs XQuartz). Paint wait = Tcl `update`, then an `after idle` callback pumped by `update` (Rscript has no Tk main loop). The script body is in `main()` so Rscript does not auto-print Tcl results. |
| `ui-list` | `tcltk` `listbox` | All lines go in with one `insert end ...` call (`do.call(tkinsert, ...)`), like tkinter's `insert(END, *items)`. |

The GUI tasks open a real window for well under a second. On a busy Windows desktop the Tk
calls sometimes stall for many seconds of wall time with almost no CPU (Python's tkinter shows
the same), so compare their CPU time rather than wall time when the machine is loaded.

## App tasks

Base R only, as above (`tcltk` for the two GUI apps). The R version matters for two of them:
`backup-sync` needs R >= 4.5 (`tools::sha256sum()`; older base R has only MD5) and `chat-server`
needs R >= 4.4 at the default size (`--max-connections`, see below). Ubuntu 24.04's `r-base` is
R 4.3.3, so those two fail there; the test machine uses R 4.6.2 from CRAN's own apt repository.

| Task | Base R facilities | Notes |
|------|-------------------|-------|
| `biz-desktop` | `tcltk`, `url()`, `socketConnection()` | Tk listbox, entries bound to Tcl variables, checkbutton, `text` widget for notes. Tk keeps text as Unicode, so emoji, combining accents and right-to-left text come back unchanged (checked). Base R's HTTP client (`url()`, libcurl) can only GET, so it loads the list; customer A's PUT and both requests for B are hand-written HTTP/1.1 over `socketConnection()` with `Connection: close`. |
| `biz-web`, `orders-api` | `serverSocket()`, `socketAccept()` | HTTP/1.1 by hand, one connection at a time (as `http`): `readLines()` for the request head, `readBin()` for the body. The JSON parser is `json`'s PCRE tokeniser plus a small recursive descent; numbers keep their text so `2.0`/`2e0` are not integers. The orders journal is a connection opened in `"ab"` mode, `writeBin()` + `flush()` per line. |
| `photo-edit` | `tcltk` photo image | Integer maths over the whole image as one `(3, w, h)` integer array: a 256-entry table for brightness + contrast, the blur as five shifted copies along x then y (clamped index vectors), `(sum + 128) %/% 256` at the end. Tk gets the cropped PPM as a byte array (`image create photo -data`), and the centre pixel is read back with the image's `get`. |
| `invoice` | `scan()`, `match()`, `findInterval()`, `rowsum()` | Fully vectorised; integer-valued doubles for money. |
| `log-analyzer` | `regexpr(perl = TRUE)` | The spec's regex over blocks of 100,000 lines; captures cut out with `substring()`. |
| `spreadsheet` | `gregexpr()` | One tokeniser call for all formulas, recursive-descent parser, Kahn's algorithm. |
| `chat-server` | `serverSocket()`, `socketSelect()` | One event loop; lines are raw bytes, with per-client input buffers and output queues written once per round. R counts every socket as a connection and allows 128 by default, too few for 500 clients. The limit can only be raised when R starts (`--max-connections`, R >= 4.4), and the run line is shared by all R tasks (adding the option there breaks every task on R 4.3, which prints an "unknown option" warning on stdout), so the script starts itself once more as a child `Rscript --max-connections=1024` and passes on its exit status. The harness measures both processes. R's socket writes wait until the socket takes all bytes, so a slow reader blocks the server rather than losing lines. |
| `backup-sync` | `list.files()`, `tools::sha256sum()`, `file.copy()` | Plan order with `order(method = "radix")` (byte order). |
| `sensor-decode` | `readBin()` | Candidates classified with vector operations, CRCs per packet type with `bitwXor()`, overlaps resolved with `cummax()` plus a short loop. |

R's `gregexpr()` and `regexpr()` on a UTF-8 string convert every match position from bytes to
characters by counting from the start of the string, which is quadratic: tokenising the
312 KB customers file took 14 s. The JSON tokenisers therefore run with `useBytes = TRUE` (the
tokens are delimited by ASCII bytes) and mark the tokens as UTF-8 afterwards (0.02 s).

All GUI programs (`ui-window`, `ui-list`, `biz-desktop`, `photo-edit`) honour `BENCH_HOLD_MS`
for screenshots: after printing, a Tcl `after` timer plus `vwait` keeps Tk's event loop running.

## Third-party variants

The `src/` rows use base R and its bundled packages (`tcltk`, `parallel`, `tools`) only. These
variants use one common CRAN package set per need group (the pick list is
`docs/superpowers/specs/2026-12-10-third-party-picks.md`), each with its own sources in
`src-<variant>/` and only the tasks that library changes:

| Variant | Library | Tasks | Why this one |
|---|---|---|---|
| `data-jsonlite-readr-dplyr` | jsonlite 2.0.0 ⚠ + readr 2.2.0 + dplyr 1.2.1 (27 packages) | `json`, `csv`, `invoice`, `log-analyzer` | R has no JSON in base; jsonlite is the JSON package (1.43M downloads a month), readr and dplyr the tidyverse reader and grouping (674k and 1.66M a month) |
| `web-plumber` | plumber 1.3.3 on httpuv (20 packages) | `http`, `biz-web`, `orders-api` | The R web API framework (62k a month) |
| `net-httr2` | httr2 1.3.0 + curl (13 packages), window in `tcltk` | `biz-desktop` (HTTP-client path only) | The HTTP client (418k a month; httr is superseded by it) |
| `image-magick` | magick 2.9.1 (ImageMagick) + Rcpp, magrittr, curl | `image`, `photo-edit` | The image package with a PNM codec (81k a month; png and jpeg have no PNM, pixmap is GPL-2) |

There is no `gui` variant: the pick list has none for R (`tcltk` ships with R and is the stdlib
rows' toolkit; RGtk2 was archived in 2021). ⚠ jsonlite's last release was 2025-03-27, over a year
ago; it is flagged in the variant label.

**Install.** `Rscript --vanilla languages/r/third-party/install.R` from the repo root installs
everything into `build/R-lib` from the Posit Package Manager snapshot of 2026-12-09 (a dated CRAN
snapshot, so every OS gets the same versions; binaries on Windows, macOS and Ubuntu 24.04) and
checks the result against `third-party/LOCK.txt` (45 packages with versions). The run lines start
with `.libPaths('build/R-lib')` under `--vanilla`, so only these copies load; the stdlib rows never
see the folder. System packages: ImageMagick for magick on Ubuntu (`libmagick++-dev`, 6.9.12;
the Windows binary bundles 6.9.13, the macOS one its own 7.1.2); nothing else.

**What behaves differently.**

* `data-jsonlite-readr-dplyr`: `json` parses with `fromJSON()`, which simplifies the records
  array to a data frame, and writes the filtered frame with `toJSON(dataframe = "rows",
  digits = NA)`. `csv` and `invoice` read every column as text with
  `read_csv(col_types = cols(.default = col_character()), na = character(), trim_ws = FALSE)`
  (`invoice` with `quote = ""`, as its files have no quoting) and keep money in integer cents;
  dplyr does the grouping, joins and ordering. `log-analyzer` streams the file with
  `read_lines_chunked` and still matches lines with base R's PCRE `regexpr()` (readr and dplyr
  have no regex engine); dplyr counts.
* `web-plumber`: plumber's programmatic router (`pr()`), bound to 127.0.0.1, one R thread
  (httpuv does the socket I/O on its own thread). Handlers return the response object, so
  plumber's serializers are skipped and the bodies are byte-identical to the stdlib row. Its body
  parsers are switched off (an empty parser list: the built-in "none" parser answers 500 because
  its `*` content-type regex is rejected by stringi), 405 answers are off (any other method gets
  the contract's 404), and PATCH is registered with `pr_handle("PATCH", ...)` (there is no
  `pr_patch`). `/shutdown` interrupts httpuv 0.2 s after answering, because stopping the server
  at once cancels the pending write. `biz-web` and `orders-api` keep the hand-written JSON parser:
  `orders-api` must tell `2` from `2.0`, which jsonlite cannot. httpuv is slow on Windows (about
  50-110 requests a second in `check`, against about 900 on WSL and 2,700 on the Mac): each
  request waits 50-100 ms for its first byte there.
* `net-httr2`: httr2 loads the customer list and sends customer A's PUT
  (`req_method("PUT")`, `req_body_raw`, HTTP errors returned rather than raised); customer B stays
  hand-written HTTP/1.1 over `socketConnection()`. Window, JSON parser and output are the stdlib
  row's tcltk code.
* `image-magick`: magick decodes the PPM, crops (`photo-edit`, `image_crop` + `image_repage`) and
  writes the PGM/PPM (its PNM writer gives the exact header). Grayscale, blur and the tone curve
  stay vectorised integer R, because ImageMagick's own steps are floating point. Two traps:
  `as.integer()` on a magick bitmap transposes it to (height, width, channels), so the raw array
  is `unclass()`ed first; and `image_read()` takes a channel-first raw array only with class
  `bitmap`. `photo-edit` shows magick's PPM bytes in the stdlib row's tcltk photo image.
