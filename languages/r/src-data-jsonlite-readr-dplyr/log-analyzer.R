# Task: log-analyzer - web access log analysis (combined log format + response time).
#
# Third-party variant "data-jsonlite-readr-dplyr": readr 2.2.0's read_lines_chunked() streams the
# log in blocks of 100,000 lines and dplyr 1.2.1 does the grouping (requests per hour, per URL,
# nearest-rank p95 per URL). The line itself is still matched by base R's PCRE regexpr()
# (perl = TRUE) against the spec's expression, anchored with ^ ... \z: neither readr nor dplyr
# has a regular-expression engine of its own (stringr would be a fourth package), and regexpr()
# returns every capture group's position, so the fields of a block are cut out with substring()
# at once. Lines that don't match, or whose month is not in month.abb, are malformed. dplyr's
# arrange() sorts in the C locale (byte order). Counts and sums are integer-valued doubles.
suppressPackageStartupMessages({ library(readr); library(dplyr) })

path <- commandArgs(trailingOnly = TRUE)[1]
LINE <- paste0('^(\\d{1,3}(?:\\.\\d{1,3}){3}) - (\\S+) \\[(\\d{2})/([A-Z][a-z]{2})/(\\d{4}):(\\d{2}):(\\d{2}):(\\d{2}) ([+-]\\d{4})\\] ',
               '"([A-Z]+) (\\S+) (HTTP/\\d\\.\\d)" ([1-5]\\d\\d) (\\d+|-) "([^"]*)" "([^"]*)" (\\d+)\\z')
MIN_P95_REQUESTS <- 20

n_lines <- 0
malformed <- 0
parts <- list()

block <- function(x, pos) {
  n_lines <<- n_lines + length(x)
  m <- regexpr(LINE, x, perl = TRUE)
  start <- attr(m, "capture.start")
  len <- attr(m, "capture.length")
  field <- function(k) substring(x, start[, k], start[, k] + len[, k] - 1)
  mon <- field(4)
  ok <- m != -1 & mon %in% month.abb
  malformed <<- malformed + sum(!ok)
  size <- field(14)
  parts[[length(parts) + 1]] <<- tibble(
    ip = field(1),
    hour = sprintf("%s-%02d-%sT%s", field(5), match(mon, month.abb), field(3), field(6)),
    status = as.integer(substr(field(13), 1, 1)),
    bytes = ifelse(size == "-", 0, suppressWarnings(as.numeric(size))),
    url = sub("\\?.*$", "", field(11)),                    # up to the first "?"
    us = as.numeric(field(17)))[ok, ]
}
read_lines_chunked(path, SideEffectChunkCallback$new(block), chunk_size = 100000L,
                   progress = FALSE)
req <- bind_rows(parts)
rm(parts)

requests <- n_lines - malformed
pct <- function(count, total) {
  h <- if (total > 0) (count * 20000 + total) %/% (2 * total) else 0 * count
  sprintf("%.0f.%02d", h %/% 100, as.integer(h %% 100))
}
status <- tabulate(req$status, 5)
out <- c(sprintf("lines=%.0f", n_lines), sprintf("requests=%.0f", requests),
         sprintf("malformed=%.0f", malformed), sprintf("unique_ips=%d", n_distinct(req$ip)),
         sprintf("bytes=%.0f", sum(req$bytes)),
         sprintf("status %dxx %.0f %s", 1:5, status, pct(status, requests)))

hours <- req |> count(hour) |> arrange(hour)
out <- c(out, sprintf("hour %s %d", hours$hour, hours$n))

urls <- req |> group_by(url) |>
  summarise(n = n(), p95 = if (n() >= MIN_P95_REQUESTS) sort(us)[(95 * n() + 99) %/% 100] else NA_real_)
top <- urls |> arrange(desc(n), url) |> head(10)
out <- c(out, sprintf("top_count %d %d %s", seq_len(nrow(top)), top$n, top$url))
top <- urls |> filter(!is.na(p95)) |> arrange(desc(p95), url) |> head(10)
out <- c(out, sprintf("top_p95 %d %.0f %d %s", seq_len(nrow(top)), top$p95, top$n, top$url))
writeLines(out)
