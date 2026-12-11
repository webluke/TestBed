# Task 9: `json` (parse, query, serialize)

**Arguments:** `input-path output-path`. The input is `data/records-small.json` (300 records) or
`data/records-default.json` (100,000 records, 26 MB).

Reading and writing JSON is one of the most common jobs in desktop and server software. Use the
standard library's JSON support if it has one. If it doesn't, write a parser and serializer
yourself: the extra code is part of the measurement. Either way the program must accept **any
valid JSON** ([RFC 8259](https://www.rfc-editor.org/rfc/rfc8259)), not just this file's layout.
The input deliberately mixes:

- **Whitespace:** compact and indented records.
- **String escapes:** `\"`, `\\`, `\/`, `\n`, `\t` and `\uXXXX`, including surrogate pairs (`😀` = 😀) next to raw UTF-8.
- **Numbers:** integers, decimals, negative decimals and exponent forms (`7325e-2`).
- **Other values:** `null`, `true`/`false`, nested objects and arrays.

## Input shape

```json
{"version": 1, "generated": "2026-12-10",
 "records": [
  {"id":1,"name":"Chloé Müller","email":"user1@example.com","active":true,"score":73.25,
   "tags":["vip","eu"],"address":{"city":"Zürich","zip":"80431","geo":[47.37,8.54]},
   "notes":null,"joined":"2019-03-04"},
  ...
 ]}
```

`notes` is either `null` or a string. `tags` may be empty.

## What to compute

1. Parse the whole document into memory. A streaming parser is fine too, if that is what the standard library offers.
2. Compute:
   - `records`: the number of records.
   - `active`: the number of records with `"active": true`.
   - `score_sum`: the sum of all `score` values, printed with exactly 2 decimals.
   - `unique_tags`: the number of distinct tag strings across all records.
   - `note_codepoints`: the total number of **Unicode code points** in all non-null `notes`, after decoding escapes. A surrogate pair is **one** code point, and so is `é`. Languages whose strings count UTF-16 units or bytes must convert.
   - The top 5 cities by number of records: count descending, then city name ascending (by code point, which is the same as UTF-8 byte order).
3. Write `output-path`: a JSON array of `{"id", "name", "city", "score"}` objects for every record that is active **and** has `score >= 90`. Sort by score descending, then id ascending. `city` comes from `address.city`. Write strings with any valid escaping and numbers in any valid notation: the harness compares the file semantically (keys, values, order of array elements; numbers within 1e-9).

## Output

Exactly these lines on stdout, encoded as UTF-8:

```
records=<n>
active=<n>
score_sum=<sum with 2 decimals>
unique_tags=<n>
note_codepoints=<n>
city=<name> <count>
city=<name> <count>
city=<name> <count>
city=<name> <count>
city=<name> <count>
```

On Windows, make sure stdout is UTF-8 (for example .NET: `Console.OutputEncoding = UTF8`), because the city names include `Zürich`, `São Paulo`, …
