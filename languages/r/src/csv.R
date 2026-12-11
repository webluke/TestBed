# Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
#
# Approach: base R's read.csv() is an RFC 4180 reader: quoted fields may hold commas, line breaks
# and doubled quotes (`""` = `"`). Every column is read as character (colClasses) so nothing is
# guessed or converted, and na.strings = character(0) keeps a literal "NA" as text.
# The aggregation is vectorised: unit_price "12.34" becomes the integer 1234 by deleting the dot
# (exact cents, never a float), rowsum() totals per group in one pass, and
# order(method = "radix") sorts in byte order regardless of the locale.
# Revenue totals stay below 2^53, so R's doubles hold them exactly.

path <- commandArgs(trailingOnly = TRUE)[1]

d <- read.csv(path, colClasses = "character", na.strings = character(0),
              encoding = "UTF-8", check.names = FALSE)

qty <- as.numeric(d$quantity)
price_ok <- grepl("^[0-9]+\\.[0-9]{2}$", d$unit_price)
if (!all(price_ok)) stop("unexpected unit_price: ", d$unit_price[!price_ok][1])
cents <- as.numeric(sub(".", "", d$unit_price, fixed = TRUE))
revenue <- qty * cents

money <- function(c) sprintf("%.0f.%02d", c %/% 100, as.integer(c %% 100))

cat_totals <- rowsum(cbind(1, qty, revenue), d$category, reorder = FALSE)
cat_order <- order(rownames(cat_totals), method = "radix")
cat_totals <- cat_totals[cat_order, , drop = FALSE]

cust <- rowsum(revenue, d$customer, reorder = FALSE)
best <- order(-cust[, 1], rownames(cust), method = "radix")[1]

out <- c(
  sprintf("rows=%d", nrow(d)),
  sprintf("multiline=%d", sum(grepl("[\r\n]", d$comment))),
  sprintf("%s|%.0f|%.0f|%s", rownames(cat_totals), cat_totals[, 1], cat_totals[, 2],
          money(cat_totals[, 3])),
  sprintf("top_customer=%s|%s", rownames(cust)[best], money(cust[best, 1])))
writeLines(enc2utf8(out), useBytes = TRUE)
