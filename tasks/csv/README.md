# Task 10: `csv` (parse and group-by)

**Arguments:** `input-path`. The input is `data/sales-small.csv` (400 rows) or `data/sales-default.csv`
(400,000 rows, 32 MB).

Importing CSV ("open this spreadsheet export") is the classic desktop data task. Use the
standard library's CSV reader if there is one. Otherwise write an RFC 4180 parser yourself:
splitting lines on commas is **wrong** for this file.

## Format ([RFC 4180](https://www.rfc-editor.org/rfc/rfc4180))

- The first record is the header: `id,date,region,category,product,quantity,unit_price,customer,comment`
- Records end with **CRLF**.
- A field may be enclosed in double quotes. A quoted field may contain commas, CR/LF line breaks (here: LF) and doubled quotes (`""` = one `"`). Some fields are quoted even though they don't need to be.
- Fields may be empty.
- `quantity` is an integer from 1 to 50. `unit_price` always has exactly 2 decimals (`0.50` … `999.99`).

## What to compute

Use **exact integer arithmetic in cents**: parse `unit_price` as cents, never as a float.
Revenue of a row = `quantity × unit_price`.

1. `rows`: the number of data records (excluding the header). This is not the number of lines, because some fields contain line breaks.
2. `multiline`: the number of records whose `comment` field contains a line break.
3. For each `category`, sorted by name (byte order): number of rows, total quantity and total revenue.
4. The customer (the exact `customer` field text) with the highest total revenue; ties go to the name that comes first in byte order.

Totals fit in 64-bit integers. They also stay below 2^53, so languages with only doubles (JavaScript, Lua 5.1, R) are exact too.

## Output

Fields are separated by `|`, because names contain commas. Money is printed as dollars with exactly 2 decimals (cents / 100):

```
rows=<n>
multiline=<n>
<category>|<rows>|<quantity>|<revenue>
...                                   (one line per category, sorted by category name)
top_customer=<customer>|<revenue>
```

For example: `Toys, Games|33512|854730|21312345.67`
