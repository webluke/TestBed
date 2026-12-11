# Task 16: `biz-web` (customer records web app, server-rendered HTML)

> **Contract version 1 (2026-12-10).** Changes to the wire contract are listed here.
> - v1: first version.
> - v1.1 (2026-12-10): spelled out cases the first text left open: an empty `?page=` is 404,
>   leading zeros (`?page=01`) are accepted, any other method (`DELETE`, `PUT`, ...) is 404, and
>   when a query or form key is repeated the last value wins.
> - v1.1a (2026-12-11): `GET //` is not `/`. It is 404, or 400 when the server library rejects that
>   target before app code runs (the JDK's `HttpServer` does).

**Arguments:** `port customers-path`. The customers file is `data/customers-small.json` (120
customers) or `data/customers-default.json` (2,000), described in
[`biz-desktop`](../biz-desktop/README.md#data).

A classic server-rendered CRUD web app: a paged table, an edit form, form posts with validation,
redirect after a successful post, the form shown again with errors after a failed one. No
JavaScript, no CSS needed.

## Tools

Use the language's **first-party web tools**: what ships with the language distribution or its
vendor's SDK (ASP.NET Core, Go `net/http` + `html/template`, Python `http.server` + `html`, Java
`com.sun.net.httpserver`, Node `http`, `Deno.serve`, PHP's built-in server, ...). A language
with only sockets writes HTTP by hand, as in the [`http`](../http/README.md) task. Templates are
free: a template engine, string building, anything, as long as the markers below are exact and
all text is HTML-escaped.

Listen on `127.0.0.1:<port>`. Load the customers file at start-up into memory (parse it as JSON).
Threads, async I/O or one request at a time are all allowed; concurrent requests must not corrupt
state.

## Routes

| Request | Status | `Content-Type` | Body |
|---|---|---|---|
| `GET /` or `GET /?page=N` | 200 | `text/html; charset=utf-8` | the list page (below), page `N` (1-based; default 1) |
| `GET /customers/<id>/edit` | 200 | `text/html; charset=utf-8` | the edit page |
| `GET /customers/<id>/edit?saved=1` | 200 | `text/html; charset=utf-8` | the edit page with the saved notice |
| `POST /customers/<id>`, valid | 303 | none needed | empty body (`Content-Length: 0`), header `Location: /customers/<id>/edit?saved=1` |
| `POST /customers/<id>`, invalid | 422 | `text/html; charset=utf-8` | the edit page with the submitted values and the error list |
| `GET /shutdown` | 200 | `text/plain` | `bye`, then the process exits with status 0 |
| `?page=` not an integer in `1..pages`, unknown id, anything else | 404 | `text/plain` | `Not Found` |

* `pages = ceil(N / 50)`; page `p` shows customers `50(p-1)+1 .. min(50p, N)` in id order.
* An empty `?page=` is not an integer, so it is 404; leading zeros are fine (`?page=01` is page 1).
  Path matching is exact and case-sensitive (no trailing `/`; `//` is not `/`: 404, or 400 if the
  server library rejects it before your code sees it), and any method other than `GET` and
  `POST` is 404 (read and discard its body). When a key appears more than once in a
  query string or form body, the last value wins.
* `<id>` is a decimal integer in the path; anything else, or an id that doesn't exist, is 404.
* Every response has a correct `Content-Length` (bytes). The driver sends one request per
  connection with `Connection: close`; the server may close after every response.
* Request bodies have `Content-Length` and `Content-Type: application/x-www-form-urlencoded`.

### Form posts

`POST /customers/<id>` carries the fields `name`, `email`, `phone`, `credit_limit`, `notes` and,
only when the box is ticked, `active=1`. Decode as browsers encode: pairs split on `&`, key and
value split on the first `=`, `+` → space, `%XX` → byte, then the bytes as UTF-8. Keys may come in
any order; ignore unknown keys; a missing text field is the empty string; `active` is true when
the key is present. Values may contain any Unicode text including `&`, `=`, `+`, `%`, `<`, quotes,
`\n` (sent as `%0A`) and characters outside the BMP. Store them **unchanged** (no trimming, no
normalisation, no newline conversion).

Validate with the rules of [`biz-desktop`](../biz-desktop/README.md#validation-shared-with-biz-desktop)
(name 1–100 code points; email: one `@`, something before it, a `.` inside the part after it;
credit limit 1–7 digits, at most 1000000).

* **Valid:** update the customer in memory (`credit_limit` becomes the integer value, so `007` is
  stored and shown as `7`), reply 303 as above.
* **Invalid:** change nothing; reply 422 with the edit page showing the **submitted** values (the
  raw submitted credit-limit text, the box as submitted) and the error list.

## HTML contract

Templates are free except for these **exact** markers (attribute order, quoting and spacing as
shown). Whitespace between tags is free.

**List page:**

```html
<table data-page="P" data-pages="Q" data-total="T">
<tr data-id="ID"><td data-field="name">NAME</td><td data-field="email">EMAIL</td><td data-field="credit_limit">LIMIT</td><td data-field="active">yes</td></tr>
...
</table>
```

* `P` page number, `Q` page count, `T` customer count.
* One `<tr data-id="ID">` per customer on the page, in id order; no other element on the page has
  a `data-id` attribute. Inside each row (before its `</tr>`) the four cells
  `<td data-field="name">`, `email`, `credit_limit` (decimal) and `active` (`yes` or `no`) appear
  exactly as shown, each closed by `</td>`. Other cells and links (e.g.
  `<a href="/customers/ID/edit">Edit</a>`) may be added anywhere in the row.

**Edit page:**

```html
<form method="post" action="/customers/ID">
<input type="text" name="name" value="NAME">
<input type="text" name="email" value="EMAIL">
<input type="text" name="phone" value="PHONE">
<input type="text" name="credit_limit" value="LIMIT">
<input type="checkbox" name="active" value="1" checked>
<textarea name="notes">NOTES</textarea>
</form>
```

* The checkbox tag is exactly `<input type="checkbox" name="active" value="1" checked>` when
  active and `<input type="checkbox" name="active" value="1">` when not.
* Labels, a submit button, headings and so on are free.
* With `?saved=1` the page contains `<p data-saved="1">Saved</p>`; otherwise no `data-saved`.
* On a 422 the page contains

  ```html
  <ul data-errors="K">
  <li data-error="name">Name must be 1 to 100 characters.</li>
  <li data-error="email">Email must look like name@example.com.</li>
  <li data-error="credit_limit">Credit limit must be a whole number from 0 to 1000000.</li>
  </ul>
  ```

  with only the failing fields, in this order, and `K` their count. Otherwise no `data-errors`.

**Escaping.** All text from the data goes through HTML escaping. The driver takes the text
between a marker and the next `<` (cells and textarea) or the next `"` (attribute values) and
requires that it contains no `<`, `>` or `"`, and that every `&` starts a character reference. It
then decodes `&amp; &lt; &gt; &quot; &apos; &#NN; &#xHH;` and compares the result with the
expected value. So `&#39;`/`&#x27;` for `'`, `&#34;` for `"`, or numeric references for
non-ASCII are all fine, but `&` must be written `&amp;` even in `&amp;` (→ `&amp;amp;`).
Don't let the textarea content start with a newline (no data value does): browsers would drop it.

## Driver

`"driver": "browser"`, settings in `driver_args`: `clients` concurrent simulated users, `sessions`
in total, `customers` (the data file, for the driver's own model). The driver waits until the port accepts connections (`ready_ms`), then each client runs
sessions on customers that no other client touches:

1. `GET /?page=p` → 200; checks the table marker, the ids on the page, and name/email/limit/active
   of every row it knows the current value of.
2. `GET /customers/<id>/edit` → 200; checks every form value against the current record.
3. `POST /customers/<id>` with a valid edit (generated text with non-ASCII, `&`, `+`, `%`, `=`,
   quotes, `<`, `\n`, emoji) → 303 and the exact `Location`.
4. `GET /customers/<id>/edit?saved=1` → 200, `data-saved`, the new values.
5. `POST /customers/<id>` with an invalid edit → 422, the exact error list, the submitted values
   echoed.

It also checks a 404 (unknown id, page out of range). At the end it re-reads the list pages and
compares them with its model, then `GET /shutdown` and waits for the exit. Any wrong status,
header, marker or value fails the run.

Reported: `req_per_s`, `lat_p50_ms`, `lat_p99_ms`, `cpu_ms_per_1k_req`, `ready_ms`,
`bytes_sent`, `bytes_received`, plus wall, CPU and peak memory of the server process.
