# Task: log-analyzer - web access log analysis (combined log format + response time).
#
# Approach: the log is streamed in blocks of 100,000 lines (readLines on an open connection) and
# each block is matched in one vectorised call to regexpr() with R's PCRE engine (perl = TRUE)
# against the spec's expression, anchored with ^ ... \z (so a stray "\n" could not satisfy $).
# regexpr() returns every capture group's start and length, so the fields of all lines are cut
# out with substring() at once. Lines that don't match, or whose month is not in month.abb, are
# malformed. The URLs and response times of the requests are kept (the exact nearest-rank p95
# needs every value); at the end one order() by (URL, time) sorts all of them and the p95 of
# each URL is picked by index. Sorting uses method = "radix", which is byte order whatever the
# locale. Counts and sums are integer-valued doubles (exact below 2^53).

path <- commandArgs(trailingOnly = TRUE)[1]
LINE <- paste0('^(\\d{1,3}(?:\\.\\d{1,3}){3}) - (\\S+) \\[(\\d{2})/([A-Z][a-z]{2})/(\\d{4}):(\\d{2}):(\\d{2}):(\\d{2}) ([+-]\\d{4})\\] ',
               '"([A-Z]+) (\\S+) (HTTP/\\d\\.\\d)" ([1-5]\\d\\d) (\\d+|-) "([^"]*)" "([^"]*)" (\\d+)\\z')
MIN_P95_REQUESTS <- 20
BLOCK <- 100000L

n_lines <- 0
malformed <- 0
total_bytes <- 0
status <- numeric(5)
ips <- character(0)
hour_parts <- list()
url_parts <- list()
us_parts <- list()

con <- file(path, "rb")
repeat {
  x <- readLines(con, n = BLOCK, warn = FALSE)
  if (length(x) == 0) break
  n_lines <- n_lines + length(x)
  m <- regexpr(LINE, x, perl = TRUE)
  start <- attr(m, "capture.start")
  len <- attr(m, "capture.length")
  field <- function(k) substring(x, start[, k], start[, k] + len[, k] - 1)
  mon <- field(4)
  ok <- m != -1 & mon %in% month.abb
  malformed <- malformed + sum(!ok)
  x <- x[ok]; start <- start[ok, , drop = FALSE]; len <- len[ok, , drop = FALSE]
  if (length(x) == 0) next
  ips <- unique(c(ips, field(1)))
  status <- status + tabulate(as.integer(substr(field(13), 1, 1)), 5)
  size <- field(14)
  total_bytes <- total_bytes + sum(as.numeric(size[size != "-"]))
  hour_parts[[length(hour_parts) + 1]] <- sprintf("%s-%02d-%sT%s", field(5), match(mon[ok], month.abb),
                                                  field(3), field(6))
  url_parts[[length(url_parts) + 1]] <- sub("\\?.*$", "", field(11))   # up to the first "?"
  us_parts[[length(us_parts) + 1]] <- as.numeric(field(17))
}
close(con)

requests <- n_lines - malformed
pct <- function(count, total) {
  h <- if (total > 0) (count * 20000 + total) %/% (2 * total) else 0 * count
  sprintf("%.0f.%02d", h %/% 100, as.integer(h %% 100))
}
out <- c(sprintf("lines=%.0f", n_lines), sprintf("requests=%.0f", requests),
         sprintf("malformed=%.0f", malformed), sprintf("unique_ips=%d", length(ips)),
         sprintf("bytes=%.0f", total_bytes),
         sprintf("status %dxx %.0f %s", 1:5, status, pct(status, requests)))

hours <- unlist(hour_parts)
hour_keys <- unique(hours)
hour_counts <- tabulate(match(hours, hour_keys), length(hour_keys))
o <- order(hour_keys, method = "radix")
out <- c(out, sprintf("hour %s %d", hour_keys[o], hour_counts[o]))

url <- unlist(url_parts)
us <- unlist(us_parts)
urls <- unique(url)
g <- match(url, urls)
counts <- tabulate(g, length(urls))
o <- order(-counts, urls, method = "radix")[seq_len(min(10, length(urls)))]
out <- c(out, sprintf("top_count %d %d %s", seq_along(o), counts[o], urls[o]))

# p95 per URL: sort all times by (URL, time); a URL's values are then one run.
sorted_us <- us[order(g, us, method = "radix")]
first <- cumsum(c(1, counts))[seq_along(urls)]      # index of each URL's smallest time
big <- which(counts >= MIN_P95_REQUESTS)
p95 <- sorted_us[first[big] + (95 * counts[big] + 99) %/% 100 - 1]   # nearest rank ceil(0.95 n)
o <- order(-p95, urls[big], method = "radix")[seq_len(min(10, length(big)))]
out <- c(out, sprintf("top_p95 %d %.0f %d %s", seq_along(o), p95[o], counts[big][o], urls[big][o]))
writeLines(out)
