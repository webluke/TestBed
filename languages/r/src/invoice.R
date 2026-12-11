# Task: invoice - an invoice run with exact money arithmetic.
#
# Approach: vectorised base R. The five files have no quoting, so scan() with sep = "," and
# quote = "" reads them (names like O'Neil keep their apostrophe). Money is integer-valued
# doubles: unit prices in ten-thousandths (whole part * 10000 + the four digits, never parsed as
# a decimal float), everything after the line discount in cents; every value stays below 2^53,
# so doubles and %/% (floor division) are exact. The per-line steps run on whole vectors:
# match() looks up customers and products, findInterval() finds the discount tier with the
# largest min_qty <= qty, rowsum() totals per invoice. Customer ids are sorted with
# order(method = "radix"), which is byte order whatever the locale. The output file is built as
# one character vector (header, lines and footer of every invoice, put in place by one order())
# and written as UTF-8 bytes with "\n" line ends.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 6) stop("usage: invoice.R customers products orders tax discounts output")

read_rows <- function(path, what) {
  scan(path, what = what, sep = ",", quote = "", skip = 1, quiet = TRUE,
       na.strings = character(0), comment.char = "", encoding = "UTF-8")
}

customers <- read_rows(args[1], list(id = "", name = "", region = ""))
products  <- read_rows(args[2], list(sku = "", desc = "", price = "", cls = ""))
orders    <- read_rows(args[3], list(order_id = "", date = "", customer = "", sku = "", qty = 0))
tax       <- read_rows(args[4], list(region = "", cls = "", bp = 0))
discounts <- read_rows(args[5], list(min_qty = 0, bp = 0))

price4 <- function(text) {
  ok <- grepl("^[0-9]+\\.[0-9]{4}$", text)
  if (!all(ok)) stop("unexpected unit_price: ", text[!ok][1])
  as.numeric(sub("\\..*$", "", text)) * 10000 + as.numeric(sub("^.*\\.", "", text))
}
cents <- function(c) sprintf("%.0f.%02d", c %/% 100, as.integer(c %% 100))

product_price <- price4(products$price)
tiers <- order(discounts$min_qty)
tier_min <- discounts$min_qty[tiers]
tier_bp <- c(0, discounts$bp[tiers])          # findInterval() = 0 means no tier applies

# Price every order line; rejected lines are only counted.
ci <- match(orders$customer, customers$id)
pj <- match(orders$sku, products$sku)
qty <- orders$qty
ok <- !is.na(ci) & !is.na(pj) & qty >= 1 & qty <= 999
rejected <- sum(!ok)
ci <- ci[ok]; pj <- pj[ok]; qty <- qty[ok]
p4 <- product_price[pj]
bp <- tier_bp[findInterval(qty, tier_min) + 1]
gross4 <- qty * p4
net4 <- gross4 - (gross4 * bp + 5000) %/% 10000   # discount rounded half-up to 1/10000
amount <- (net4 + 50) %/% 100                     # line amount rounded half-up to cents
is_s <- products$cls[pj] == "S"

# One invoice per customer with accepted lines, in byte order of the id; lines in file order.
cust_ids <- customers$id[ci]
inv_ids <- unique(cust_ids)
inv_ids <- inv_ids[order(inv_ids, method = "radix")]
g <- match(cust_ids, inv_ids)                     # invoice number of every line
n_inv <- length(inv_ids)
taxable <- rowsum(cbind(S = amount * is_s, R = amount * !is_s), g, reorder = TRUE)
inv_customer <- match(inv_ids, customers$id)
region <- customers$region[inv_customer]
rate_of <- function(cls) tax$bp[match(paste(region, cls), paste(tax$region, tax$cls))]
rate_s <- rate_of("S")
rate_r <- rate_of("R")
tax_s <- (taxable[, "S"] * rate_s + 5000) %/% 10000   # tax per class rounded half-up to cents
tax_r <- (taxable[, "R"] * rate_r + 5000) %/% 10000
subtotal <- taxable[, "S"] + taxable[, "R"]
inv_tax <- tax_s + tax_r
total <- subtotal + inv_tax

# Output lines with a sort key (invoice, part, position): header 0, lines 1, footer 2.
inv <- seq_len(n_inv)
header <- sprintf("INVOICE|%d|%s|%s|%s", inv, inv_ids, customers$name[inv_customer], region)
lines <- sprintf("LINE|%s|%s|%d|%.0f.%04d|%.0f|%s", orders$order_id[ok], orders$sku[ok], as.integer(qty),
                 p4 %/% 10000, as.integer(p4 %% 10000), bp, cents(amount))
footer <- rbind(sprintf("SUBTOTAL|%s", cents(subtotal)),
                sprintf("TAX|S|%.0f|%s|%s", rate_s, cents(taxable[, "S"]), cents(tax_s)),
                sprintf("TAX|R|%.0f|%s|%s", rate_r, cents(taxable[, "R"]), cents(tax_r)),
                sprintf("TOTAL|%s", cents(total)),
                "END")                            # 5 x n_inv, column-major = invoice by invoice
text <- c(header, lines, as.vector(footer))
key_inv <- c(inv, g, rep(inv, each = 5))
key_part <- c(rep(0L, n_inv), rep(1L, length(lines)), rep(2L, 5 * n_inv))
key_pos <- c(rep(0L, n_inv), seq_along(lines), rep(seq_len(5), n_inv))
text <- text[order(key_inv, key_part, key_pos, method = "radix")]

g_sub <- sum(subtotal)
g_tax <- sum(inv_tax)
text <- c(text, sprintf("GRAND|%d|%d|%s|%s|%s", n_inv, length(lines), cents(g_sub), cents(g_tax),
                        cents(g_sub + g_tax)))
con <- file(args[6], "wb")
writeLines(enc2utf8(text), con, sep = "\n", useBytes = TRUE)
close(con)

largest <- which.max(total)                       # the first maximum: lowest id wins ties
out <- c(sprintf("customers=%d", length(customers$id)),
         sprintf("invoices=%d", n_inv),
         sprintf("lines=%d", length(lines)),
         sprintf("rejected=%d", rejected),
         sprintf("subtotal=%s", cents(g_sub)),
         sprintf("tax=%s", cents(g_tax)),
         sprintf("total=%s", cents(g_sub + g_tax)),
         sprintf("largest=%s|%s", inv_ids[largest], cents(total[largest])))
writeLines(out)
