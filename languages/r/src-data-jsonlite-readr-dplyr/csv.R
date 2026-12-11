# Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
#
# Third-party variant "data-jsonlite-readr-dplyr": readr 2.2.0 reads the file (quoted fields with
# commas, line breaks and doubled quotes; every column as character, trim_ws = FALSE and no NA
# strings so the text stays exactly as written) and dplyr 1.2.1 does the grouping. unit_price
# "12.34" becomes the integer 1234 by deleting the dot (exact cents, never a float); totals are
# integer-valued doubles below 2^53. dplyr's arrange() sorts in the C locale (byte order).
suppressPackageStartupMessages({ library(readr); library(dplyr) })

path <- commandArgs(trailingOnly = TRUE)[1]
d <- read_csv(path, col_types = cols(.default = col_character()), na = character(),
              trim_ws = FALSE, progress = FALSE)

price_ok <- grepl("^[0-9]+\\.[0-9]{2}$", d$unit_price)
if (!all(price_ok)) stop("unexpected unit_price: ", d$unit_price[!price_ok][1])
d <- d |> mutate(qty = as.numeric(quantity),
                 revenue = qty * as.numeric(sub(".", "", unit_price, fixed = TRUE)))

money <- function(c) sprintf("%.0f.%02d", c %/% 100, as.integer(c %% 100))

cats <- d |> group_by(category) |>
  summarise(rows = n(), qty = sum(qty), revenue = sum(revenue)) |>
  arrange(category)
best <- d |> group_by(customer) |> summarise(revenue = sum(revenue)) |>
  arrange(desc(revenue), customer) |> slice(1)

out <- c(
  sprintf("rows=%d", nrow(d)),
  sprintf("multiline=%d", sum(grepl("[\r\n]", d$comment))),
  sprintf("%s|%d|%.0f|%s", cats$category, cats$rows, cats$qty, money(cats$revenue)),
  sprintf("top_customer=%s|%s", best$customer, money(best$revenue)))
writeLines(enc2utf8(out), useBytes = TRUE)
