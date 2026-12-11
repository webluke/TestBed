# Task 19: `invoice` (invoice run with exact money)

**Group:** apps · **Runs as:** batch job · **Profiles:** business, data

**Arguments:** `customers.csv products.csv orders.csv tax.csv discounts.csv output-path`

| Size | Customers | Products | Order lines | Orders file |
|---|---|---|---|---|
| `small` | 25 | 40 | 400 | `data/invoice-orders-small.csv` (16 KB) |
| `default` | 20,000 | 5,000 | 1,000,000 | `data/invoice-orders-default.csv` (38 MB) |

The files are `data/invoice-customers-<size>.csv`, `data/invoice-products-<size>.csv`,
`data/invoice-orders-<size>.csv`, and (both sizes) `data/invoice-tax.csv` and
`data/invoice-discounts.csv`, created by `bench gen`. The output path is `{tmp}/invoices.txt`.

A month-end invoice run: price every order line, apply quantity discounts and the customer's
regional sales tax, write one invoice per customer and the grand totals. The point of the task is
**exact money arithmetic**: every amount is an integer, and every rounding step is spelled out.

## Input files

All five are UTF-8 text with `\n` line endings, a header line first, fields separated by `,`.
**No field is quoted and no field contains a comma, a double quote or a `|`**, so splitting each line
on `,` is correct (a CSV library is allowed but not needed). Columns are always in the order shown.

| File | Header | Fields |
|---|---|---|
| customers | `customer_id,name,region` | `C` + 6 digits (`C000001`); name (non-ASCII letters, apostrophes and spaces occur: `Zoë O'Neil`, `さくら Müller`); region code (`AT`, `BE`, `DE`, `ES`, `FR`, `IT`, `NL`, `SE`) |
| products | `sku,description,unit_price,tax_class` | SKU `[A-Z]{3}-[0-9]{4}`; description (ignore it); unit price with **exactly 4 decimals** (`1907.4015`, `0.0100`); tax class `S` (standard) or `R` (reduced) |
| tax | `region,class,rate_bp` | one row per region and class (16 rows, not sorted); rate in basis points (`2100` = 21%) |
| discounts | `min_qty,discount_bp` | quantity tiers (5 rows, **not sorted**); discount in basis points |
| orders | `order_id,date,customer_id,sku,qty` | `O` + 7 digits; date (ignore it); customer id; SKU; quantity (decimal integer, may be `0` or ≥ 1000) |

Ids, SKUs and region codes are unique where they are keys. Every region in the customers file has
both a standard and a reduced rate.

## What to compute

Money uses two integer units: **ten-thousandths** (`price4`: `1907.4015` → `19074015`) for unit
prices and line amounts before rounding, and **cents** for everything after. "Half-up" below means
`(x + d/2) div d` for the non-negative integers that occur here (`div` = integer division; all
values in this task are ≥ 0). Parse the unit price as an integer (digits before the point × 10000 +
the four digits after it), never through a float.

For each order line, in file order:

1. **Reject** the line if its customer id is not in the customers file, its SKU is not in the
   products file, or its quantity is not in 1..999. Rejected lines are only counted.
2. `gross4 = qty × price4`
3. `bp` = the discount of the tier with the **largest `min_qty` ≤ qty**; 0 if no tier applies.
4. `discount4 = (gross4 × bp + 5000) div 10000`  (half-up to ten-thousandths)
5. `amount = (gross4 − discount4 + 50) div 100`  (half-up to cents)

Then one invoice per customer that has at least one accepted line, in **ascending `customer_id`
order** (byte order; the ids are fixed-width, so this is also numeric order). Invoices are numbered
1, 2, 3, … in that order. Within an invoice the lines keep their file order. For the invoice:

6. `taxable_S`, `taxable_R` = sum of `amount` over the invoice's lines of tax class `S` / `R`
7. `subtotal = taxable_S + taxable_R`
8. `tax_S = (taxable_S × rate(region, S) + 5000) div 10000`, the same for `R` (half-up to cents, per class)
9. `tax = tax_S + tax_R`, `total = subtotal + tax`

The grand totals are the sums of the invoices' `subtotal`, `tax` and `total`. Every intermediate
value fits in a signed 64-bit integer and stays below 2^53, so languages whose numbers are doubles
(JavaScript, R, Lua 5.1) are exact as long as they use integer-valued doubles and floor division.
A built-in exact decimal type (C# `decimal`, Java `BigDecimal`, Python `decimal`) may be used if it
gives identical results.

## Output file

Written to the output path as UTF-8 with `\n` line endings, **compared by SHA-256**, so every byte
matters. Money in cents is printed as `<cents div 100>.<cents mod 100, 2 digits>` (`193078.35`,
`0.61`); `price4` as `<price4 div 10000>.<price4 mod 10000, 4 digits>` (`0.0100`). No thousands
separators, no sign, no padding. Fields are separated by `|`. For each invoice:

```
INVOICE|<invoice no>|<customer_id>|<name>|<region>
LINE|<order_id>|<sku>|<qty>|<unit price>|<bp>|<amount>         (one per accepted line)
SUBTOTAL|<subtotal>
TAX|S|<rate_bp>|<taxable_S>|<tax_S>
TAX|R|<rate_bp>|<taxable_R>|<tax_R>
TOTAL|<total>
END
```

Both `TAX` lines are always written, standard first, even when a taxable amount is `0.00`. After
the last invoice, one line:

```
GRAND|<invoices>|<accepted lines>|<subtotal>|<tax>|<total>
```

The file ends with `\n` after the `GRAND` line. Example invoice from the small data:

```
INVOICE|1|C000001|Valentina Smith|ES
LINE|O0000001|KGK-2935|182|1178.7445|1000|193078.35
LINE|O0000002|FNE-1986|1|612.5741|0|612.57
...
LINE|O0000009|BXD-2743|128|0.0100|1000|1.15
...
```

(`BXD-2743`: `gross4 = 128 × 100 = 12800`, `discount4 = (12800 × 1000 + 5000) div 10000 = 1280`,
`amount = (11520 + 50) div 100 = 115`.)

## Output (stdout)

```
customers=<rows in the customers file>
invoices=<number of invoices>
lines=<accepted order lines>
rejected=<rejected order lines>
subtotal=<grand subtotal>
tax=<grand tax>
total=<grand total>
largest=<customer_id>|<total>      (the invoice with the largest total; ties: lowest customer_id)
```
