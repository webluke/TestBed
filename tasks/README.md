# Benchmark tasks

Every language implements the same set of tasks. Each task has a folder with:

| File | Purpose |
|------|---------|
| `README.md` | The specification: inputs, exact algorithm rules, exact output format. |
| `task.json` | Machine-readable settings the harness uses: arguments per size, how output is compared. |
| `expected/<size>.txt` | The expected stdout for each input size (generated from the reference implementation, then cross-checked). |

## Task list

| # | Id | Category | What it exercises |
|---|----|----------|-------------------|
| 1 | [`hello`](hello/README.md) | startup | Process start-up time, baseline memory, minimum artifact size |
| 2 | [`primes`](primes/README.md) | cpu / memory | Integer loops, a large flat array (Sieve of Eratosthenes) |
| 3 | [`matmul`](matmul/README.md) | cpu / float | Floating-point math, 2-D arrays, cache behaviour |
| 4 | [`sort`](sort/README.md) | collections | Generating 1M integers, the standard-library sort |
| 5 | [`wordfreq`](wordfreq/README.md) | text processing | File read, tokenising, hash maps, sorting with tie-breaks |
| 6 | [`fileio`](fileio/README.md) | binary file I/O | Chunked read + write, bit manipulation (CRC-32) |
| 7 | [`image`](image/README.md) | image processing | Binary file parsing (PPM), pixel loops, writing an image (PGM) |
| 8 | [`http`](http/README.md) | network | A minimal HTTP/1.1 server using only the standard library |
| 9 | [`json`](json/README.md) | desktop / data | Parse a JSON document, aggregate it, write JSON back |
| 10 | [`csv`](csv/README.md) | desktop / data | RFC 4180 CSV with quoted fields and embedded newlines, group-by totals |
| 11 | [`fswalk`](fswalk/README.md) | desktop / files | Recursive directory walk, file sizes, Unicode names |
| 12 | [`gunzip`](gunzip/README.md) | desktop / compression | gzip header + inflate + CRC check |
| 13 | [`ui-window`](ui-window/README.md) | ui | Open a native window, wait for first paint, read widgets back |
| 14 | [`ui-list`](ui-list/README.md) | ui | Fill a list widget with many rows, select and scroll, read back |
| 15 | [`biz-desktop`](biz-desktop/README.md) | apps / GUI client | Customer records window: load and save over HTTP and a raw socket |
| 16 | [`biz-web`](biz-web/README.md) | apps / web | Server-rendered customer records web app with forms and validation |
| 17 | [`photo-edit`](photo-edit/README.md) | apps / GUI | Integer image filters, shown in a window, saved as PPM |
| 18 | [`orders-api`](orders-api/README.md) | apps / server | JSON REST service with a journal, restarted to check durability |
| 19 | [`invoice`](invoice/README.md) | apps / batch | Invoice run with exact integer money |
| 20 | [`log-analyzer`](log-analyzer/README.md) | apps / batch | Web access log statistics with regexes and percentiles |
| 21 | [`spreadsheet`](spreadsheet/README.md) | apps / batch | Formula engine: parse, dependency order, cycles, errors |
| 22 | [`chat-server`](chat-server/README.md) | apps / server | Many concurrent TCP clients in chat rooms |
| 23 | [`backup-sync`](backup-sync/README.md) | apps / batch | Hash two folder trees, write a sync plan, copy the changes |
| 24 | [`sensor-decode`](sensor-decode/README.md) | apps / batch | Streaming binary packet decoder with CRC and resync |

Tasks have a **group**: `core` (1–7), `server` (8), `desktop` (9–12), `ui` (13–14) and `apps` (15–24). GUI tasks run only
where a desktop session exists; a task that only works on some operating systems lists them under `platforms` in `lang.json`.

## The `apps` group

Tasks 15–24 are small but real applications: stripped-down versions of things people build, each
feeding one or more use-case profiles (`config/profiles.json`). They differ from the other tasks in
three ways:

* **First-party tools are allowed**: what ships with the language distribution or its vendor's SDK
  (ASP.NET Core in the .NET SDK, Go `net/http` + `html/template`, Python `http.server`, Java
  `com.sun.net.httpserver`, PHP's built-in server, Node `http`, `Deno.serve`, Swift Foundation, the
  OS GUI toolkit). A package that the language's own organization publishes counts as first-party
  too, even when it has to be added (Microsoft's NuGet packages for C#/VB, JetBrains' `kotlinx` for
  Kotlin, the Rust project's `regex`, Apple's SwiftNIO, ...); such a variant lists it in
  `first_party` in `lang.json` (see [`languages/README.md`](../languages/README.md)). Third-party
  packages are still not allowed in the standard-library rows; they go in third-party variants
  (`third_party` in `lang.json`), which feed the "with common libraries" view.
* **Threads are allowed** where the task says so (servers).
* **Some are driven by the harness** (`driver` below): the harness is the browser, the API client,
  the chat clients or the records server, and checks every response.

Each app task's README pins every compared output byte and, for driven tasks, has a "Wire
contract" section (routes, status codes, headers, field order) and a "Driver" section (what the
harness sends and checks).

## `task.json` reference

```jsonc
{
  "id": "orders-api",               // = folder name
  "order": 18,                      // sort order in reports
  "title": "Orders REST API",
  "group": "apps",                  // core | server | desktop | ui | apps
  "category": "server",
  "kind": "server",                 // batch | server | gui (gui: skipped without a desktop session)
  "window_title": "Bench",          // gui tasks: the program's window title (`bench shots` finds the window by it)
  "shots_size": "default",           // gui tasks, optional: the size `bench shots` runs at (default "small")
  "profiles": ["saas", "realtime"], // use-case profiles this task feeds (ids from config/profiles.json)
  "summary": "One sentence for the report.",
  "driver": "orders",               // optional: records | browser | orders | chat (see below)
  "restart": true,                  // optional, server drivers only: run the program a second time (durability)
  "compare": "driver",              // exact | numeric | http | driver | none (see below)
  "tolerance": 1e-9,                // numeric only: relative tolerance
  "sizes": {
    "small":   { "args": ["{port}", "{data}/customers-small.json", "{tmp}/journal.jsonl"],
                 "driver_args": { "clients": 4 } },   // free-form settings for the driver
    "default": { "args": ["..."], "driver_args": { "...": "..." } }
  },
  "output_file": { "arg": 1, "expected_sha256_from": "expected/{size}.ppm.sha256" },  // optional
  "output_dir":  { "arg": 1, "expected_sha256_from": "expected/{size}.dir.sha256",     // optional
                   "expected_listing_from": "expected/{size}.dir.txt" }                 //   listing: optional
}
```

**Placeholders in `args`:** `{data}` = the `data/` folder, `{tmp}` = a private scratch folder per
language/variant/task (`build/tmp/<lang>/<variant>/<task>/`), `{port}` = a free TCP port in
20000–29999, new for every run (server tasks and every task with a `driver`).

**`{tmp}` for app tasks:** for every task in the `apps` group (and every task with a `driver` or
`output_dir`) the harness **empties `{tmp}` before each run**, so a journal, plan or copied files left
by the previous run never change what this run sees. The program creates any sub-folder it writes
(e.g. `{tmp}/sync-out`). For a `restart` task, phase 2 sees what phase 1 left in `{tmp}`.

**`compare`:**

| Value | stdout |
|---|---|
| `exact` (default) | must equal `expected/<size>.txt` after normalising line endings and trailing whitespace |
| `numeric` | as `exact`, but numbers may differ by the relative `tolerance` |
| `http` | not compared: the `http` task's load client checks the responses |
| `driver` / `none` | not compared: the task's driver checks everything (no `expected/<size>.txt`) |

**`output_file`:** a file the program writes, checked by SHA-256 (`expected_sha256_from`), as an
identical copy of an input (`same_as_arg`), or structurally as JSON (`expected_json_from`); deleted
after the check.

**`output_dir`:** a folder the program writes, checked by a fingerprint and deleted after the check.
Fingerprint = SHA-256 (lower-case hex) of the UTF-8 text made of one line per file below the folder,
`relative/path<TAB><sha256 of the file, lower-case hex>\n`, with `/` separators on every OS, the lines
sorted by their UTF-8 bytes (Unicode code point order). Folders themselves are not listed, so empty
folders don't count. An empty folder fingerprints to the SHA-256 of the empty string.
`expect` records the fingerprint (and the listing, if `expected_listing_from` is given; with it a
mismatch names the first file that differs). `bench fingerprint <dir> [-v]` prints the fingerprint
(and listing) of any folder.

### Drivers

| `driver` | Kind | The harness... |
|---|---|---|
| `records` | client | runs a records server on `{port}` before the GUI program starts; after it exits, checks the PUTs it received (`biz-desktop`) |
| `browser` | server | runs scripted browser sessions against the program's web app (`biz-web`) |
| `orders` | server | runs a mixed JSON API load; with `restart`, restarts the program and checks the replayed state (`orders-api`) |
| `chat` | server | connects many TCP clients and checks every room message arrives exactly once, in order (`chat-server`) |

* **Server drivers** wait until `{port}` accepts connections (time-to-ready), check and load the
  program, then end it through the task's shutdown route; a program that has not exited 10 s
  later is killed and the run fails, exactly as for `http`. The program must exit with code 0.
* **Client drivers** serve the program instead: the server is up before the program starts and
  is checked after the program exits. The program's exit code and stdout are verified as usual.
* **Restart:** after a verified phase 1, the program is started again with the same arguments and
  `{tmp}` (new `{port}`); the driver checks the state it replayed and shuts it down. Its
  time-to-ready is recorded as `restart_ms`; nothing else of phase 2 is measured.
* Driver metrics are added to the result: `req_per_s`, `lat_p50_ms`, `lat_p99_ms`, `ready_ms`,
  `bytes_sent`, `bytes_received`, `msgs_per_s`, `peak_connections`, `server_requests`,
  `restart_ms`, and `cpu_ms_per_1k_req` (the program's CPU time per 1,000 requests or messages).
* `bench selftest <records|browser|orders|chat|all>` tests a driver against in-process fakes.

## Rules for every implementation

1. **Standard library only** (for `apps` tasks: plus the language's first-party tools, see above).
   No third-party packages. If the language's standard library
   cannot do the task (for example, no sockets), the task is marked `unsupported` in the
   language's `lang.json` with a reason. That gap is itself reported as a result
   ("standard-library coverage").
2. **One source file per task**, in `languages/<lang>/src/`, named as `lang.json` says.
3. **Same algorithm, idiomatic code.** Follow the algorithm the spec gives (e.g. "sieve of
   Eratosthenes", "naive triple loop"). Within that, write code the way an experienced developer
   in that language would: vectorised R, slice assignment in Python, and the standard sort are
   all fine. Don't use hidden shortcuts such as a built-in CRC function or a BLAS matrix
   multiply, because those measure a C library rather than the language.
4. **Single-threaded** unless the task says otherwise (the `http` server and the `apps` servers may use threads).
5. **Exact output.** Print exactly the lines the spec shows, to stdout, with `\n` or `\r\n` line
   endings. Nothing else goes to stdout. Diagnostics go to stderr.
6. **Arguments** arrive on the command line in the order the spec lists. Programs must not
   hard-code input sizes. They get them from the arguments.
7. **Exit code 0** on success.
8. **Documented.** Each file starts with a header comment that names the task, summarises the
   approach, and notes anything language-specific a reader would want to know.

## The shared pseudo-random generator

Tasks that need "random" data generate it in-program with the Park–Miller "minimal standard"
LCG, so no input files are needed and every language produces identical numbers:

```
state = seed                      (1 <= seed < 2147483647)
next():  state = (state * 48271) mod 2147483647
         return state             (always in 1 .. 2147483646)
```

`state * 48271` is below 2^47, so it is exact in 64-bit integers **and** in IEEE-754 doubles.
That matters for languages whose only number type is a double (JavaScript, R, Lua's floats).

## Number formatting

* Integers are printed in plain decimal, with no thousands separators, exponent notation, or
  trailing `.0`. (R: use `format(x, scientific = FALSE)` or `sprintf("%.0f", x)`.)
* Floating-point values are printed as specified (e.g. `%.6f`). The harness compares floats
  with a relative tolerance, so differences in summation order are fine.

## Screenshots of the GUI tasks (`bench shots`)

`bench shots [--lang ids] [--variant ids] [--task ids]` runs every `gui` task (`ui-window`, `ui-list`,
`biz-desktop`, `photo-edit`) once on the small inputs, through the normal build/driver/verify path, with
`BENCH_HOLD_MS=3000` set. Every GUI program honours that variable (see "Screenshot hold" in
[ui-window/README.md](ui-window/README.md)): after printing its output it keeps its window open, with the
event loop running, for that long. The harness waits for the output, 400 ms more for painting, finds the
top-level window titled `window_title` (preferring one owned by the started process or its children) and
captures it:

| OS | Capture |
|---|---|
| Windows | `PrintWindow(PW_RENDERFULLCONTENT)` into a DIB, cropped to `DWMWA_EXTENDED_FRAME_BOUNDS`, per-monitor DPI aware; falls back to a screen `BitBlt` after bringing the window to the front |
| Linux | Xlib (X11 or XWayland, e.g. WSLg): `XQueryTree` walk, `_NET_WM_NAME`/`WM_NAME`, `_NET_WM_PID`, `XGetImage`; the program gets `GDK_BACKEND=x11` |
| macOS | `CGWindowListCopyWindowInfo` (through `osascript -l JavaScript`) for the window id, `screencapture -x -o -l<id>`; needs the Screen Recording permission for the program the harness runs under (System Settings > Privacy & Security > Screen & System Audio Recording; over SSH that is `/usr/libexec/sshd-keygen-wrapper`) |

Output: `results/shots/<machine>/<lang>[--<variant>]--<task>.png` (the variant is left out for the language's
first variant) and `results/shots/<machine>/shots.json`, one entry per language/variant/task with `lang`,
`variant`, `variant_label`, `task`, `os`, `toolkit` (the task or variant notes from `lang.json`), `file`,
`width`, `height`, `date`, `status` (`ok`, `closed-early` = the window was gone before the capture, i.e. the
program does not hold it yet, `no-window`, `capture-failed`, `run-failed` = the build failed or the program failed without a picture),
`message` and `run_status` (the verification result of that run). Nothing is written to `results/runs/`.
`bench report` copies the PNGs to `docs/shots/<machine>/` and lists them as `shots` in the page data and in
`docs/data/results.json` (with `image`, the path relative to `index.html`), and as a table in `RESULTS.md`.
