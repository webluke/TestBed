# Task 15: `biz-desktop` (customer records desktop app: GUI + HTTP client)

> **Screenshots:** honour `BENCH_HOLD_MS` as described in [`ui-window`](../ui-window/README.md#screenshot-hold-all-gui-tasks).

> **Contract version 1 (2026-12-10).** Changes to the wire contract or output are listed here.
> - v1: first version.

**Arguments:** `port edits-path`. The harness passes the port of its **records server** (already
listening on `127.0.0.1:<port>` when the program starts) and `data/biz-edits-small.json` or
`data/biz-edits-default.json`. The records server serves `data/customers-small.json` (120
customers) or `data/customers-default.json` (2,000 customers).

A stripped-down line-of-business desktop client: load records from a server, show them in a list,
edit one in a form, validate, save it back. It exercises the language's HTTP client, JSON, a GUI
list and form, and a hand-written HTTP/1.1 exchange over a TCP socket.

## Toolkit

The same rules as [`ui-window`](../ui-window/README.md): a GUI toolkit in the standard
distribution (Swing, tkinter, tcltk), else the platform toolkit the SDK exposes (WinForms, AppKit),
else the raw OS windowing API (Win32, Xlib). Name it in the header comment. No third-party GUI
libraries. A language that can't do it marks the task `unsupported` with the reason, or lists the
platforms where it works.

HTTP: the **HTTP client API** of the standard library (`urllib.request`, `HttpClient`,
`java.net.http.HttpClient`, Go `net/http`, `fetch`, `URLSession`, ...) for customer A, and a
**raw TCP socket** with a hand-written request for customer B. A language whose standard library
has no HTTP client uses the raw path for both and says so in `lang.json` notes. JSON: the standard
library's JSON support, or a hand-written parser/serializer.

## Data

Customers file and `GET /customers` body (the bytes of `data/customers-<size>.json`):

```json
{"customers":[
{"id":1,"name":"Ana Smith","email":"c1@example.com","phone":"+1 555 0101","credit_limit":5000,"active":true,"notes":""},
{"id":2,...},
...
]}
```

* Every customer has exactly these seven fields in this order: `id` (integer), `name`, `email`,
  `phone` (strings), `credit_limit` (integer 0–1000000), `active` (boolean), `notes` (string,
  possibly empty, may contain `\n` and `\t`).
* Ids are `1..N` in file order.
* Strings are raw UTF-8 with JSON escapes only for `"`, `\` and control characters. Expect
  non-ASCII and hostile text: `Zoë`, `李 さくら`, `😀` (outside the BMP), Arabic (right to left),
  combining accents (`José` written as `e` + U+0301), `<script>`, `&`, `&amp;` (literally),
  quotes, `+`, `%`, `=`, backslashes. Everything must round-trip **unchanged**: no trimming, no
  Unicode normalisation, no HTML escaping, no newline conversion in what you send.
* Parse it as JSON (don't rely on the line layout).

Edits file (`data/biz-edits-<size>.json`):

```json
{"a":{"id":17,
      "invalid":{"name":"","email":"no-at-sign.example.com","credit_limit":"1000001"},
      "valid":{"name":"...","email":"...","phone":"...","credit_limit":"250000","active":false,"notes":"..."}},
 "b":{"id":117,
      "valid":{"name":"...","email":"...","phone":"...","credit_limit":"0","active":true,"notes":"..."}}}
```

Values are what a user would type into the widgets: strings, except `active` (the check box).
`invalid` sets only the fields it lists; `valid` sets all six editable fields.

## Validation (shared with `biz-web`)

Applied to the six editable values **as read back from the widgets**, in this order:

| Field | Rule |
|---|---|
| `name` | 1 to 100 Unicode code points (a surrogate pair is one code point; `e` + U+0301 is two). No trimming. |
| `email` | Exactly one `@`; at least one character before it; the part after it contains a `.` that is neither its first nor its last character. |
| `credit_limit` | 1 to 7 ASCII digits `0-9` (no sign, no spaces), value at most 1000000. Leading zeros are allowed (`007` = 7). |
| `phone`, `notes`, `active` | not validated |

The errors are the names of the failing fields, in the order `name, email, credit_limit`.

## What to do

1. **Load (HTTP client API).** `GET http://127.0.0.1:<port>/customers`, parse the JSON.
2. **Window.** Create a window titled `Customers`, about 800×600, with:
   - the toolkit's standard **list control**, one item per customer in id order, item text
     `<id> <name>` (e.g. `17 Zoë O'Neil`);
   - an **edit form**: a label showing the selected id, single-line text fields for name, email,
     phone and credit limit, a check box for active, a **multi-line** text field for notes, and a
     Save button.
   Show the window and wait until it has been painted, as in `ui-window`.
3. **Customer A (HTTP client API).**
   1. Select A's item in the list control (index `id - 1`) and fill the form from A's record as
      loaded in step 1 (the credit limit as decimal text, the check box from `active`).
   2. Set the fields listed in `a.invalid` into their widgets. Read all six values back **from the
      widgets**, validate. Record the error list (it is not empty). Do not save.
   3. Set all six `a.valid` values into the widgets. Read them back from the widgets, validate (no
      errors), and save: `PUT /customers/<id>` with the body below, using the HTTP client API.
      Record the response status (200).
   4. Update A's list item text to `<id> <new name>`.
4. **Customer B (raw socket).**
   1. Select B's item in the list control. Load B with a hand-written HTTP/1.1 request over a TCP
      socket (`GET /customers/<id>`, see below), parse the JSON body, fill the form from it.
   2. Set all six `b.valid` values, read back, validate (no errors), save with a hand-written
      `PUT /customers/<id>` over a new TCP socket. Record the status. Update B's list item text.
5. **Read back** from the widgets: the window title, the list's item count, the texts of A's and
   B's list items, the form's id label and the six form values (B's saved values). Print them.
6. Close the window and exit with status 0. Do not wait for user input.

The notes field is a multi-line control. If the control uses `\r\n` internally (Win32/WinForms
edit controls), convert `\n` to `\r\n` when setting it and `\r\n` back to `\n` when reading it.

## Wire contract

The records server is part of the harness (`tools/bench/lib/RecordsDriver.cs`). HTTP/1.1 on
`127.0.0.1:<port>`.

| Request | Response |
|---|---|
| `GET /customers` | 200, `Content-Type: application/json; charset=utf-8`, body = the bytes of `data/customers-<size>.json` |
| `GET /customers/<id>` | 200, same content type, body = the current record in **canonical JSON** (below) |
| `PUT /customers/<id>` | 200, same content type, body = the stored record in canonical JSON |
| unknown id | 404, `{"error":"not_found"}` |
| a PUT body that is not a valid record (below) | 400, `{"error":"bad_request"}` |
| anything else | 404, `{"error":"not_found"}` |

Every response has `Content-Length` and is never chunked. The server keeps HTTP/1.1 connections
alive unless the request says `Connection: close`, in which case it closes after the response. It
ignores `Upgrade` headers (e.g. Java's `h2c`), answers `Expect: 100-continue` with
`HTTP/1.1 100 Continue`, and accepts both `Content-Length` and `Transfer-Encoding: chunked`
request bodies.

**PUT body:** a JSON object with exactly the seven fields, **in the order** `id, name, email,
phone, credit_limit, active, notes`, with the types above, and `id` equal to the id in the path.
`credit_limit` is a JSON integer (the validated text converted to a number). Whitespace and string
escaping are free (any valid JSON escape is accepted, e.g. `é` or raw UTF-8). Send
`Content-Type: application/json` and, preferably, `Content-Length` (bytes of the UTF-8 body).

**Raw requests** (customer B) look like this; the `Content-Length` is in bytes:

```
GET /customers/117 HTTP/1.1\r\n
Host: 127.0.0.1:<port>\r\n
Connection: close\r\n
\r\n
```

```
PUT /customers/117 HTTP/1.1\r\n
Host: 127.0.0.1:<port>\r\n
Content-Type: application/json\r\n
Content-Length: <bytes>\r\n
Connection: close\r\n
\r\n
<body>
```

Read the status line, the headers up to the empty line, then `Content-Length` bytes of body (or
until the server closes the connection).

**Canonical JSON** (what the server sends for single records and logs for PUTs): no whitespace;
fields in the order above; strings escape `"` as `\"`, `\` as `\\`, newline as `\n`, carriage
return as `\r`, tab as `\t`, backspace as `\b`, form feed as `\f`, other U+0000–U+001F as `\u00xx`
(lower-case hex), and everything else, including `/`, `<`, `&` and all non-ASCII, as raw UTF-8.
This is Python's `json.dumps(obj, ensure_ascii=False, separators=(",", ":"))`.

The program makes exactly four requests: `GET /customers`, `PUT /customers/<A>`,
`GET /customers/<B>`, `PUT /customers/<B>`. Any other request is an error.

## Output

Exactly these lines on stdout, UTF-8. Every printed string value is escaped: `\` → `\\`,
newline → `\n`, tab → `\t` (two characters each); nothing else changes.

```
window=Customers
customers=<item count reported by the list control>
a.id=<A's id>
a.errors=<comma-separated failing fields from step 3.2, e.g. name,email,credit_limit>
a.status=<HTTP status of A's PUT>
b.id=<B's id>
b.status=<HTTP status of B's PUT>
list.a=<text of A's list item>
list.b=<text of B's list item>
form.id=<text of the form's id label: the id only, e.g. 117>
form.name=<name field>
form.email=<email field>
form.phone=<phone field>
form.credit_limit=<credit limit field>
form.active=<true|false from the check box>
form.notes=<notes field, escaped>
```

## Driver

`"driver": "records"`; `driver_args.customers` names the data file it serves. The harness starts the records server before the program and stops it
after the program exits. It checks:

1. the program's stdout against `expected/<size>.txt`;
2. the requests it received: exactly the four above, in that order;
3. the PUT log: one line per PUT, `PUT /customers/<id>\t<canonical JSON of the body>`, sorted by
   id, compared with `expected/<size>.puts.txt`. Because the log is re-serialised canonically,
   escaping and whitespace in the request are free, but values, types and field order are not.

Reported: wall, CPU, memory, artifact, and `server_requests`, `bytes_sent`, `bytes_received` as
seen by the records server.
