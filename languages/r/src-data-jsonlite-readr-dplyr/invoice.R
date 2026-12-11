# Task: invoice - an invoice run with exact money arithmetic.
#
# Third-party variant "data-jsonlite-readr-dplyr": readr 2.2.0 reads the five files (every text
# column as character, no NA strings, no whitespace trimming; names like O'Neil keep their
# apostrophe) and dplyr 1.2.1 does the joins and the per-invoice totals. Money is integer-valued
# doubles, as in the standard-library row: unit prices in ten-thousandths (whole part * 10000 +
# the four digits, never parsed as a decimal float), everything after the line discount in cents;
# every value stays below 2^53, so doubles and %/% (floor division) are exact. The discount tier
# (largest min_qty <= qty) is found with findInterval(). dplyr's arrange() sorts in the C locale,
# which is byte order. The output file is written as UTF-8 bytes with "\n" line ends.
suppressPackageStartupMessages({ library(readr); library(dplyr) })

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 6) stop("usage: invoice.R customers products orders tax discounts output")

read_rows <- function(path, types) {
  read_csv(path, col_types = types, na = character(), trim_ws = FALSE, quote = "",
           progress = FALSE, lazy = FALSE)
}
customers <- read_rows(args[1], "ccc")                  # id, name, region
products  <- read_rows(args[2], "cccc")                 # sku, description, unit_price, class
orders    <- read_rows(args[3], "ccccd")                # order_id, date, customer_id, sku, quantity
tax       <- read_rows(args[4], "ccd")                  # region, class, rate_bp
discounts <- read_rows(args[5], "dd")                   # min_qty, discount_bp
names(customers) <- c("customer", "name", "region")
names(products) <- c("sku", "desc", "price", "cls")
names(orders) <- c("order_id", "date", "customer", "sku", "qty")
names(tax) <- c("region", "cls", "rate")
names(discounts) <- c("min_qty", "bp")

price4 <- function(text) {
  ok <- grepl("^[0-9]+\\.[0-9]{4}$", text)
  if (!all(ok)) stop("unexpected unit_price: ", text[!ok][1])
  as.numeric(sub("\\..*$", "", text)) * 10000 + as.numeric(sub("^.*\\.", "", text))
}
cents <- function(c) sprintf("%.0f.%02d", c %/% 100, as.integer(c %% 100))

products <- products |> mutate(p4 = price4(price))
discounts <- discounts |> arrange(min_qty)
tier_bp <- c(0, discounts$bp)                           # findInterval() = 0 means no tier applies

# Price every order line; rejected lines are only counted.
priced <- orders |>
  mutate(pos = row_number()) |>
  left_join(customers, by = "customer", relationship = "many-to-one") |>
  left_join(products, by = "sku", relationship = "many-to-one")
ok <- !is.na(priced$name) & !is.na(priced$p4) & priced$qty >= 1 & priced$qty <= 999
rejected <- sum(!ok)
lines <- priced[ok, ] |>
  mutate(bp = tier_bp[findInterval(qty, discounts$min_qty) + 1],
         gross4 = qty * p4,
         net4 = gross4 - (gross4 * bp + 5000) %/% 10000,  # discount rounded half-up to 1/10000
         amount = (net4 + 50) %/% 100)                     # line amount rounded half-up to cents

# One invoice per customer with accepted lines, in byte order of the id; lines in file order.
inv <- lines |>
  group_by(customer, name, region) |>
  summarise(taxable_s = sum(amount * (cls == "S")), taxable_r = sum(amount * (cls != "S")),
            .groups = "drop") |>
  arrange(customer) |>
  left_join(tax |> filter(cls == "S") |> select(region, rate_s = rate), by = "region") |>
  left_join(tax |> filter(cls == "R") |> select(region, rate_r = rate), by = "region") |>
  mutate(n = row_number(),
         tax_s = (taxable_s * rate_s + 5000) %/% 10000,  # tax per class rounded half-up to cents
         tax_r = (taxable_r * rate_r + 5000) %/% 10000,
         subtotal = taxable_s + taxable_r,
         tax = tax_s + tax_r,
         total = subtotal + tax)

# Output lines with a sort key (invoice, part, position): header 0, lines 1, footer 2.
lines <- lines |> mutate(n = inv$n[match(customer, inv$customer)])
text <- bind_rows(
  inv |> transmute(n, part = 0L, k = 0L,
                   text = sprintf("INVOICE|%d|%s|%s|%s", n, customer, name, region)),
  lines |> transmute(n, part = 1L, k = pos,
                     text = sprintf("LINE|%s|%s|%d|%.0f.%04d|%.0f|%s", order_id, sku, as.integer(qty),
                                    p4 %/% 10000, as.integer(p4 %% 10000), bp, cents(amount))),
  inv |> transmute(n, part = 2L, k = 1L, text = sprintf("SUBTOTAL|%s", cents(subtotal))),
  inv |> transmute(n, part = 2L, k = 2L,
                   text = sprintf("TAX|S|%.0f|%s|%s", rate_s, cents(taxable_s), cents(tax_s))),
  inv |> transmute(n, part = 2L, k = 3L,
                   text = sprintf("TAX|R|%.0f|%s|%s", rate_r, cents(taxable_r), cents(tax_r))),
  inv |> transmute(n, part = 2L, k = 4L, text = sprintf("TOTAL|%s", cents(total))),
  inv |> transmute(n, part = 2L, k = 5L, text = "END")) |>
  arrange(n, part, k)

g_sub <- sum(inv$subtotal)
g_tax <- sum(inv$tax)
out_lines <- c(text$text, sprintf("GRAND|%d|%d|%s|%s|%s", nrow(inv), nrow(lines), cents(g_sub),
                                  cents(g_tax), cents(g_sub + g_tax)))
con <- file(args[6], "wb")
writeLines(enc2utf8(out_lines), con, sep = "\n", useBytes = TRUE)
close(con)

largest <- which.max(inv$total)                         # the first maximum: lowest id wins ties
out <- c(sprintf("customers=%d", nrow(customers)),
         sprintf("invoices=%d", nrow(inv)),
         sprintf("lines=%d", nrow(lines)),
         sprintf("rejected=%d", rejected),
         sprintf("subtotal=%s", cents(g_sub)),
         sprintf("tax=%s", cents(g_tax)),
         sprintf("total=%s", cents(g_sub + g_tax)),
         sprintf("largest=%s|%s", inv$customer[largest], cents(inv$total[largest])))
writeLines(out)
