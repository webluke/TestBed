# Task 18: `orders-api` (JSON REST service with a durable journal)

> **Contract version 1 (2026-12-10).** Changes to the wire contract are listed here.
> - v1: first version.
> - v1.1 (2026-12-10): spelled out that any other method (`DELETE`, `PUT`, ...) is 404
>   `not_found` like any other unknown request, and that a repeated query key's last value wins.
> - v1.1a (2026-12-11): `GET //` is not `/`. It is 404 `not_found`, or 400 when the server library
>   rejects that target before app code runs (the JDK's `HttpServer` does).

**Arguments:** `port customers-path journal-path`. The customers file is
`data/customers-small.json` or `data/customers-default.json` (see
[`biz-desktop`](../biz-desktop/README.md#data); only the ids matter here). The journal path is
`{tmp}/orders-journal.jsonl`.

The back end of a shop: create orders, read them, list a customer's orders, move them through a
status workflow, and survive a restart by replaying an append-only journal.

## Tools

The language's first-party HTTP server (as in [`biz-web`](../biz-web/README.md#tools)) or raw
sockets, and the standard library's JSON support or a hand-written parser/serializer. Listen on
`127.0.0.1:<port>`. Requests arrive concurrently; threads, async I/O or one request at a time are
all allowed, but **ids must be unique and dense** and the journal must match the state.

## Start-up

1. Load the customers file (parse it as JSON) and keep the set of customer ids.
2. If the journal file exists, **replay** it line by line (below) to rebuild the orders; the next
   order id is the highest id seen + 1 (1 if there are none). A last line without `\n` is
   ignored. Then keep appending to the same file.
3. Start listening.

The harness empties `{tmp}` before each measured start, so the first start finds no journal; the
second start (after `/shutdown`, see Driver) replays everything the first one wrote.

## Order JSON

Field order is fixed; all numbers are integers in plain decimal:

```json
{"id":7,"customer_id":17,"status":"new","lines":[{"sku":"ABC-1234","qty":2},{"sku":"XYZ-0001","qty":1}],"total_qty":3}
```

`lines` keeps the request's order; `total_qty` is the sum of `qty`. `status` is one of `new`,
`paid`, `shipped`, `cancelled`.

## Routes

All bodies are JSON (`Content-Type: application/json`, a `; charset=utf-8` suffix is fine) with a
correct `Content-Length`. Errors are `{"error":"<code>"}`.

| Request | Success | Errors |
|---|---|---|
| `POST /orders` | 201, header `Location: /orders/<id>`, body = the new order | 400 `bad_request`, 422 `unknown_customer` / `invalid_lines` / `invalid_sku` / `invalid_qty` |
| `GET /orders/<id>` | 200, the order | 404 `not_found` |
| `GET /customers/<id>/orders?limit=N` | 200, `{"customer_id":17,"orders":[...]}` | 400 `bad_request`, 404 `not_found` |
| `PATCH /orders/<id>` | 200, the updated order | 400 `bad_request`, 404 `not_found`, 409 `invalid_transition` |
| `GET /shutdown` | 200 `text/plain` `bye`, then exit with status 0 | |
| anything else | | 404 `not_found` |

**`POST /orders`** body: `{"customer_id":17,"lines":[{"sku":"ABC-1234","qty":2}, ...]}`. Checks, in
this order; the first failure decides the answer:

1. `bad_request` (400): not valid JSON; not an object; `customer_id` missing or not an integer;
   `lines` missing or not an array; a line that is not an object, or whose `sku` is missing or not a
   string, or whose `qty` is missing or not an integer. "Integer" means a JSON number without
   fraction or exponent (`2`, not `2.0`, `2e0` or `"2"`; `true` is not an integer). Unknown extra
   fields are ignored.
2. `unknown_customer` (422): no customer with that id.
3. `invalid_lines` (422): fewer than 1 or more than 50 lines.
4. For each line in order: `invalid_sku` (422) unless `sku` matches `^[A-Z]{3}-[0-9]{4}$` (ASCII
   only, exactly 8 characters); then `invalid_qty` (422) unless `1 <= qty <= 999`.

A valid order gets the next id and status `new`. Only successful POSTs use ids, so the ids of all
orders are exactly `1..N`.

**`GET /customers/<id>/orders?limit=N`**: that customer's orders, **highest id first**, at most `N`
of them. `limit` defaults to 10; it must be a decimal integer 1–100, else 400 `bad_request`. An
unknown customer is 404 (checked before `limit`); a known customer without orders gets
`"orders":[]`.

**`PATCH /orders/<id>`** body `{"status":"paid"}`. `status` missing, not a string, or not one of the
four names → 400 `bad_request`. Allowed transitions: `new → paid`, `paid → shipped`,
`new → cancelled`. Anything else (including to the same status) → 409 `invalid_transition`,
nothing changes. Unknown order → 404 (checked before the body).

Ids in paths are decimal integers; anything else is 404. Path matching is exact (no trailing `/`; `//` is 404, or 400 if the server
library rejects it before your code sees it).
Any method other than the ones in the table (`DELETE`, `PUT`, `OPTIONS`, ...) is 404 `not_found`; read
and discard its body if it has one. When a query key is repeated, the last value wins.

## Journal

Every successful change appends **one line** (UTF-8 JSON + `\n`) to the journal and **flushes it to
the operating system** (a `write` that reaches the OS, e.g. `flush()`; no `fsync`) **before** the
response is sent:

```
{"op":"create","order":{"id":7,"customer_id":17,"status":"new","lines":[{"sku":"ABC-1234","qty":2}],"total_qty":2}}
{"op":"status","id":7,"status":"paid"}
```

Field order as shown, no spaces. Lines appear in the order the changes were applied to the
in-memory state (take the id, apply the change and write the line under one lock, or equivalent).
Failed requests and reads write nothing. Replay applies the lines in order.

## Driver

`"driver": "orders"`, `"restart": true`, settings in `driver_args`: `clients` (concurrent
connections), `requests` (total in phase 1), `write_pct` (share of writes), `customers` (the data file).

**Phase 1** (the measured run). Waits for the port (`ready_ms`), checks a few fixed requests (an
unknown order, a bad JSON body, each 422 code, a bad `limit`), then runs the mixed workload from
`clients` threads, one request per connection with `Connection: close`. Each client works on its
own disjoint set of customers, so it can predict every answer:

* writes: `POST /orders` (mostly valid, some invalid) and `PATCH /orders/<id>` (valid and invalid
  transitions);
* reads: `GET /orders/<id>` and `GET /customers/<id>/orders?limit=N`.

Every response is checked: status, `Content-Type`, `Location`, and the JSON body (parsed: field
names **and order**, types and values must match; whitespace and string escaping are free). At the
end it checks that the created ids are exactly `1..N` with no duplicates, that the journal has
exactly one line per successful change, then sends `GET /shutdown` and waits for the exit.

**Phase 2.** The harness starts the program again with the same arguments (the journal is kept)
and records the time until the port accepts connections as `restart_ms`. The driver re-reads
every order and every touched customer's list and compares them with phase 1's final state,
creates one more order (its id must be `N + 1`), then `GET /shutdown`.

Reported: `req_per_s`, `lat_p50_ms`, `lat_p99_ms`, `cpu_ms_per_1k_req`, `ready_ms`,
`restart_ms`, `bytes_sent`, `bytes_received`, plus wall, CPU and peak memory of phase 1.
