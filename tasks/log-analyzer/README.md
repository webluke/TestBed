# Task 20: `log-analyzer` (web access log analysis)

**Group:** apps · **Runs as:** batch job · **Profiles:** data, devtools

**Arguments:** `log-path`. The input is `data/access-small.log` (3,000 lines, 0.5 MB) or
`data/access-default.log` (1,000,000 lines, 161 MB), created by `bench gen`.

The everyday ops question "what happened on the web server": a web server access log in the
*combined* log format with the response time in microseconds appended, as nginx and Apache write
it with a custom format. About 0.4% of the lines are malformed (cut off, garbage, IPv6 clients
the format doesn't cover, typos) and must be counted and skipped, not crash the program.

## Reading

**Stream the file**: read it line by line or in chunks; don't load the whole file into memory.
(Keeping the response times per URL in memory is expected; that is what the p95 needs.)

The file is ASCII: printable characters `0x20`–`0x7E` plus `\n` line ends (no `\r`, no tabs). Every
line, the last one included, ends with `\n`; there are no empty lines.

**Use the standard library's regular expression engine** where the language has one, with the
expression below (adapt the syntax as needed). Languages without one (C, Fortran, Lua's patterns
are not regular expressions, ...) write a parser by hand; the rules below are written so that a
left-to-right scan gives the same answer, and the implementation's header comment says which path
it took.

```
^(\d{1,3}(?:\.\d{1,3}){3}) - (\S+) \[(\d{2})/([A-Z][a-z]{2})/(\d{4}):(\d{2}):(\d{2}):(\d{2}) ([+-]\d{4})\] "([A-Z]+) (\S+) (HTTP/\d\.\d)" ([1-5]\d\d) (\d+|-) "([^"]*)" "([^"]*)" (\d+)$
```

A line is **well-formed** if the whole line (without its `\n`) matches, **and** the month is one of
`Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec`. Every other line is **malformed**. Field by field
(`\d` = `0`–`9`; `\S` = any character except space; a single space separates the parts shown with
a space):

| # | Field | Rule | Example |
|---|---|---|---|
| 1 | client IP | 1–3 digits, `.`, 1–3 digits, `.`, 1–3 digits, `.`, 1–3 digits (no range check) | `10.250.239.145` |
| – | ident | the literal `-` | `-` |
| 2 | user | one or more non-space characters | `-`, `alice` |
| 3–9 | time | `[` DD `/` Mon `/` YYYY `:` HH `:` MM `:` SS, a space, zone `+`/`-` and 4 digits `]` | `[07/Dec/2026:13:05:45 +0000]` |
| 10–12 | request | `"` method (one or more `A`–`Z`) space target (one or more non-space) space `HTTP/` digit `.` digit `"` | `"GET /products?page=2 HTTP/1.1"` |
| 13 | status | three digits, the first `1`–`5` | `404` |
| 14 | bytes | digits, or `-` | `5120`, `-` |
| 15 | referer | `"`, any characters except `"`, `"` | `"-"`, `"https://shop.example.com/"` |
| 16 | user agent | `"`, any characters except `"`, `"` (may be empty: `""`) | `"curl/8.11.0"` |
| 17 | response time | one or more digits: microseconds; the line ends right after it | `2709` |

Nothing else is checked (day 32 or hour 25 would pass; the generator produces none).

## What to compute

Over all lines: `lines`, and `malformed` (the rest are `requests`). Over the well-formed lines:

* `unique_ips`: the number of distinct client IP strings.
* `bytes`: the sum of the bytes field (`-` counts as 0).
* **Status classes** `1xx` … `5xx` by the first digit of the status: the count and the percentage of
  `requests`, with two decimals, rounded half-up in **integer arithmetic**:
  `h = (count × 20000 + requests) div (2 × requests)`, printed as `<h div 100>.<h mod 100, 2 digits>`
  (so 14 of 2987 → `0.47`). All five classes are printed, also with count 0 (`0.00`).
* **Requests per hour**: the key is `YYYY-MM-DDTHH` built from the timestamp text as written (month
  name → `01`–`12`; no time-zone conversion; all lines are `+0000`). Only hours with requests are
  printed, in ascending key order.
* **URL**: the request target up to (not including) the first `?`; the whole target if there is no
  `?`. `/products?page=2` and `/products?page=3&sort=price` are both URL `/products`.
* **Top 10 URLs by count**: request count descending; ties by URL ascending (byte order). Fewer
  lines if there are fewer than 10 URLs.
* **Top 10 URLs by p95 response time**, among URLs with **at least 20 requests**: the 95th
  percentile by the **nearest-rank** method: sort the URL's response times ascending, take the value
  at 1-based rank `ceil(0.95 × n)`, computed in integers as `(95 × n + 99) div 100`. Order: p95
  descending, ties by URL ascending (byte order).

All counts and sums fit in 64-bit integers (and below 2^53).

## Output

Exactly these lines, single spaces, `\n` line ends:

```
lines=<n>
requests=<n>
malformed=<n>
unique_ips=<n>
bytes=<n>
status 1xx <count> <percent>
status 2xx <count> <percent>
status 3xx <count> <percent>
status 4xx <count> <percent>
status 5xx <count> <percent>
hour <YYYY-MM-DDTHH> <count>                 (one per hour with requests, ascending)
top_count <rank> <count> <url>               (rank 1..10)
top_p95 <rank> <p95 us> <count> <url>        (rank 1..10)
```

Example lines: `status 2xx 2723 91.16`, `hour 2026-12-07T13 42`, `top_count 1 110118 /index.html`,
`top_p95 1 1396509 9736 /api/v1/export.csv`.
