# JavaScript

Plain ES modules (`src/<task>.mjs`) that use only the runtimes' built-in modules (`node:fs`,
`node:http`, `node:zlib`, `node:process`, `node:buffer`, and for the GUI tasks each runtime's
FFI: `node:ffi`, `Deno.dlopen`, `bun:ffi`). No npm packages, no `package.json`. The same file
runs on all three variants:

| Variant | Engine | Run command | Tested here |
|---------|--------|-------------|-------------|
| `node`  | V8 | `node --experimental-ffi src/<task>.mjs` | Node.js v26.3.1 (Windows 11 x64, Linux), v26.13.1 (macOS arm64) |
| `deno`  | V8 | `deno run --no-config --no-lock --allow-read --allow-write --allow-net --allow-ffi --allow-env=BENCH_HOLD_MS src/<task>.mjs` | Deno 2.9.8 (Windows), 2.9.9 (Linux, macOS) |
| `bun`   | JavaScriptCore | `bun run src/<task>.mjs` | Bun 1.4.5 (Windows, Linux, macOS) |

Deno is secure by default, so the run command grants exactly what the tasks need: read
(input files), write (output files), net (the servers and biz-desktop's client), ffi (the GUI
tasks) and env, limited to `BENCH_HOLD_MS` (the screenshot hold of the GUI tasks; without it,
reading the variable throws `NotCapable` in Deno).
Node.js only exposes its FFI module behind `--experimental-ffi`; the flag does nothing for the
other tasks (measured: `hello` start-up unchanged within noise), and the "FFI is experimental"
warning goes to stderr. Both flags are on the shared run command because lang.json has no
per-task run commands. `--no-config --no-lock` stop Deno
from picking up an unrelated `deno.json` or writing a lock file; `DENO_NO_UPDATE_CHECK=1` is set
so it never contacts the network for update checks. There is no build step: the "artifact"
measured is the source file itself.

## Install

| OS | Node.js | Deno | Bun |
|----|---------|------|-----|
| Windows | `winget install OpenJS.NodeJS` (or `scoop install nodejs`) | `winget install DenoLand.Deno` (or `scoop install deno`) | `powershell -c "irm bun.sh/install.ps1 \| iex"` (or `scoop install bun`) |
| macOS | `brew install node` | `brew install deno` | `brew install oven-sh/bun/bun` |
| Linux | `apt install nodejs` (distro versions lag; NodeSource or `nvm` for current) | `curl -fsSL https://deno.land/install.sh \| sh` | `curl -fsSL https://bun.sh/install \| bash` |

## Design notes

* **Numbers.** Every JS number is a double. The LCG product (< 2^47), the prime sum (~1.2e13),
  the sort checksum and the image sums all stay below 2^53, so no `BigInt` is needed anywhere.
* **Typed arrays** are used where the data is numeric and fixed-size: `Uint8Array` sieve,
  flat row-major `Float64Array` matrices (i-k-j loop order), `Int32Array` CRC table,
  `Uint8Array`/`Uint16Array` image planes.
* **sort** uses a plain `Array` filled with `push()` and `Array.prototype.sort((a, b) => a - b)`,
  because the spec asks for the standard growable list. A `Float64Array`'s built-in numeric
  sort would be faster but is not the "growable list" the task describes.
* **wordfreq** reads the file as a latin1 string (1 byte = 1 char), lower-cases it once and
  scans with `charCodeAt`, counting into a `Map`. String `<` compares UTF-16 code units, which
  equals byte order for ASCII, so the tie-break is the required byte-wise order.
* **fileio** uses the synchronous `openSync/readSync/writeSync` API with one 64 KiB buffer. CRC
  math uses 32-bit bitwise operators and `>>>` (unsigned shift); `>>> 0` turns the result unsigned.
* **http** uses `node:http` `createServer`, bound to 127.0.0.1, single-threaded event loop. On
  `/shutdown` the response is flushed (`res.end` callback), then `server.close()` and
  `process.exit(0)`. Deno and Bun run it through their `node:http` compatibility layers.
* Output is written with a single `console.log` per program (lines joined with `\n`).

## Desktop tasks (json, csv, fswalk, gunzip)

| Task | Standard-library facility | Notes |
|------|---------------------------|-------|
| `json` | `JSON.parse` / `JSON.stringify` | Strings are UTF-16: `note_codepoints` subtracts one per high surrogate; city ties compare UTF-8 bytes (`Buffer.compare`), because `<` compares UTF-16 code units. |
| `csv` | none: hand-written RFC 4180 parser (~45 lines) | No runtime ships a CSV reader. A `charCodeAt` scan with `indexOf('"')` for quoted fields; money in integer cents (exact below 2^53). |
| `fswalk` | `node:fs` `readdirSync(dir, { withFileTypes: true })` + `lstatSync` | Entry types come from the listing, so links are never followed; explicit stack. |
| `gunzip` | `node:zlib` `gunzipSync` | It verifies the CRC-32 and size trailer itself (checked: a flipped trailer byte makes all three runtimes throw). The header is parsed by hand for `FNAME`; the printed CRC is read from the trailer. |

All four are identical across Node.js, Deno and Bun: Deno and Bun implement the `node:` modules.

## GUI tasks (ui-window, ui-list): tier 3 through the built-in FFI

No runtime has a GUI toolkit, but all three ship a foreign-function interface, so the programs
call the operating system's own windowing library directly (tier 3, like C with user32 or Xlib).
A ~40-line layer at the top of each file hides the three FFI dialects: type names, and the
representation of a pointer (Node: `bigint`, Deno: an opaque object, Bun: a `number`).
No callbacks into JavaScript are needed, which keeps the code identical on all three runtimes.

| OS | ui-window | ui-list | Tier |
|----|-----------|---------|------|
| Windows | Win32 `user32`: window class whose procedure is `DefWindowProcW` itself, system `STATIC` + `BUTTON` controls, `UpdateWindow` for the paint, `GetWindowTextW` to read back | Win32 `LISTBOX`: `LB_INITSTORAGE`, `WM_SETREDRAW` off, `LB_ADDSTRING` per line, `LB_SETCURSEL`; `LB_GETCOUNT`/`LB_GETTEXT`/`LB_GETCURSEL` to read back | 3 |
| Linux (X11) | Xlib (`libX11.so.6`): Xlib has no widgets, so the label and button are child windows named (`XStoreName`) with their text, which they draw on their first `Expose`; read back with `XFetchName` | **unsupported**: Xlib has no list control and the spec rules out a hand-made one | 3 |
| macOS | AppKit through `objc_msgSend` (libobjc): `NSWindow`, `NSTextField` label, `NSButton`, `display` + `displayIfNeeded`, then `title`/`stringValue` | AppKit `NSTableView` whose column is bound (Cocoa bindings) to an `NSArrayController` holding the lines; `selectRowIndexes` + `scrollRowToVisible`; `numberOfRows`, `selectedRow`, `preparedCellAtColumn:row:` to read back | 3 |

Notes:

* `node:ffi` is **experimental** in Node.js 26 (needs `--experimental-ffi`); older Node.js
  versions cannot run the GUI tasks. `Deno.dlopen` and `bun:ffi` are stable.
* `objc_msgSend` is bound once per distinct call signature, exactly as a C caller casts it. An
  `NSRect` argument is passed as four `double`s, which is how the arm64 and x86-64 ABIs pass that
  struct (in four floating-point registers).
* **GC pitfall (found the hard way):** in V8 (Node, Deno) a typed array whose address was taken
  with `getRawPointer`/`UnsafePointer.of` can be collected once JavaScript no longer uses it, even
  if native code still reads it. The ui-list bulk load first passed raw `base + offset` addresses
  and crashed partway through 100,000 items. It now passes a `subarray` view per item; the FFI keeps every
  argument alive for the duration of the call. Bun's conservative stack scan hid the bug.
* **Windows ui-list is slow on this machine, for every language:** `LB_ADDSTRING` costs about
  0.3-1 ms per item here (measured the same from a WinForms `ListBox` via PowerShell), so 100,000
  items take 30-130 s. The control's own cost, not the FFI: the macOS table loads 100,000 items in
  about 0.1 s.
* **Screenshot hold.** Every GUI program honours `BENCH_HOLD_MS` (tasks/ui-window/README.md):
  the output is written with a synchronous `fs.writeSync(1, ...)` (so it is complete before the
  thread blocks), then the window stays up with the toolkit's loop running: a `GetMessageW` loop
  ended by our window's own `SetTimer` `WM_TIMER` (Win32; other `WM_TIMER`s on the thread are
  dispatched, not taken as the end), `poll()` on the X connection with `XPending` / `XNextEvent`
  and a redraw on every `Expose` (Xlib has no timers), or `NSRunLoop runUntilDate:` (AppKit).

## App tasks

Only the runtimes' built-in modules, identical on Node.js, Deno and Bun:

| Task | Facility | Notes |
|------|----------|-------|
| `biz-web` | `node:http` `createServer` | No web framework ships with any of the runtimes. `URLSearchParams` decodes query strings and form bodies exactly as browsers encode them (a repeated key keeps the last value); HTML from template literals and a five-character escaper. |
| `orders-api` | `node:http` + `JSON.parse` | `JSON.parse` turns `2.0` into `2`, so a reviver reads each number's source text (`context.source`, ES2025 "JSON.parse source text access", in Node 26, Deno 2.9 and Bun 1.4) and rejects fractions and exponents. The journal is a file descriptor opened once in append mode and written with `fs.writeSync`. |
| `chat-server` | `node:net` | One event loop, so a JOIN's `OK` and a MSG's broadcast are queued in processing order without locks. A MSG is relayed as raw bytes (never decoded). `socket.write` queues for slow readers. |
| `invoice` | `fs.readFileSync` + `split` | Money as integers (ten-thousandths, then cents): every intermediate stays below 2^53, so doubles are exact; `Math.floor` is the spec's `div`. |
| `log-analyzer` | `fs.readSync` (1 MiB chunks) + `RegExp` | Lines decoded as latin1 (one char per byte), matched with the spec's expression. |
| `spreadsheet` | hand-written tokenizer + recursive-descent parser | Kahn's algorithm (an explicit queue) for the evaluation order; numbers printed with `toExponential(9)` / `toFixed`. |
| `backup-sync` | `fs.readdirSync({ withFileTypes })`, `crypto.createHash("sha256")`, `fs.copyFileSync` | Paths joined with `/`; the default string sort is byte order here (the spec rules out characters above U+D7FF). |
| `sensor-decode` | `fs.readSync` (64 KiB chunks), `DataView` | Table-driven CRC-16 on a `Uint16Array`. The rounded mean needs `2 * |sum|`, which can pass 2^53, so that one sum is a `BigInt`. |
| `photo-edit` | typed arrays + FFI | See below. |
| `biz-desktop` | `fetch` (customer A), `node:net` (customer B), FFI | See below. |

The servers exit after `/shutdown` (or `SHUTDOWN`) from the response's completion callback, with a
200 ms fallback `process.exit(0)` timer as in `http`, because Deno does not always run `end()`
callbacks.

### GUI apps (photo-edit, biz-desktop): tier 3, as ui-window and ui-list

| OS | photo-edit | biz-desktop |
|----|------------|-------------|
| Windows | 24-bit DIB section (`CreateDIBSection` + `SetDIBits`) shown by a `STATIC` control with `SS_BITMAP` (it paints the bitmap itself, so no window procedure in JavaScript); the centre pixel is read with `GetPixel` from the bitmap the control reports (`STM_GETIMAGE`) | `LISTBOX` (bulk load as in ui-list; an item is renamed by `LB_DELETESTRING` + `LB_INSERTSTRING`), `STATIC` id label, `EDIT` controls with `ES_AUTOHSCROLL`, a multi-line `EDIT` (`\n` ↔ `\r\n`), an auto check box and a Save button |
| Linux | an `XImage` (32 bpp, data in `malloc`'ed memory, pixels composed with the visual's channel masks) drawn with `XPutImage` on `Expose`; centre pixel from `XGetPixel` | **unsupported**: Xlib has no list or text-entry controls |
| macOS | `NSBitmapImageRep` in an `NSImage` in an `NSImageView` at 1:1; centre pixel from `getPixel:atX:y:` on the view's image representation | `NSTableView` bound to an `NSArrayController` (renaming = remove + insert through the controller), `NSTextField`s, an `NSTextView` for the notes, `NSButton` check box and Save button |

* biz-desktop's Save step is called directly (as a UI test driver would); nothing needs a
  callback from native code into JavaScript. The PUT body is serialised to a `Uint8Array` first,
  so `fetch` sends `Content-Length`, not a chunked body. `fetch` keeps an idle keep-alive
  connection, so the program ends with `process.exit(0)`.
* photo-edit: the tone curve is one 256-entry table; the blur is separable with exact integer
  sums (`Uint16Array` for the horizontal pass, rounded once at the end), over the whole image.
* Native memory (the X image buffer, the AppKit bitmap planes) is filled with
  `exportArrayBufferView` in Node (its `toArrayBuffer` returns a copy) and through an
  `ArrayBuffer` view of the native memory in Deno (`UnsafePointerView.getArrayBuffer`) and Bun
  (`toArrayBuffer`).

## Third-party variants

The `src/` rows use the runtimes' built-in modules only. These variants use one common npm
library per need group (the pick list is `docs/superpowers/specs/2026-12-10-third-party-picks.md`),
each with its own sources, `package.json` and pinned `package-lock.json` in `src-<group>/`, and
only the tasks that library changes. Where the library runs on all three runtimes there is one
variant per runtime (`-node`, `-deno`, `-bun`), with the stdlib rows' run commands plus
`--node-modules-dir=manual --allow-env --allow-sys` for Deno.

| Variant | Library | Tasks | Why this one |
|---|---|---|---|
| `web-express-{node,deno,bun}` | Express 5.3.0 (65 packages) | `http`, `biz-web`, `orders-api` | The Node.js web framework (225M npm downloads a week; Hono 123M, Fastify 25M) |
| `web-fastify-{node,deno,bun}` | Fastify 5.12.9 + @fastify/formbody 9.0.2 (50 packages) | `http`, `biz-web`, `orders-api` | The throughput-focused Node.js framework (25M npm downloads a week); added 2026-12-11 for the GUI/web options score |
| `gui-electron` | Electron 45.7.0 ⚑ (13 packages + the runtime: Chromium 156, Node.js 24.23) | `ui-window`, `ui-list`, `biz-desktop`, `photo-edit` | The JavaScript desktop toolkit (14.4M a week). Node.js only: it is its own runtime |
| `data-csv-parse-{node,deno,bun}` | csv-parse 7.0.3 ⚑ (no dependencies) | `csv`, `invoice` | The CSV parser of the `csv` project (30.8M a week). JSON and BigInt are built in, so only the CSV tasks change |
| `net-axios-{node,deno,bun}` | axios 1.22.0 ⚑ (26 packages) | `biz-desktop` (customer A's HTTP client only) | The HTTP client (155.7M a week) |
| `image-sharp-{node,deno,bun}` | sharp 0.35.6 ⚑ (4 packages on Windows, 5 on macOS and Linux) | `photo-edit` only | The image library (180.9M a week) |

⚑ marks picks the pick list sent to the owner (Electron, csv-parse, axios, sharp); none has a last
release older than a year. `third_party` in `lang.json` lists every package of each lock file
(sharp: the packages `npm ci` installs on the three machines; its lock file also lists 22 optional
binaries for other platforms).

**Install.** Each variant's build step runs `tp/setup.mjs`, which copies the task source,
`package.json` and `package-lock.json` into the build folder and runs `npm ci` there (npm's
cache in `build/npm-cache`, no audit, no update check). The artifact is the program plus its
`node_modules`. Electron 45 has no postinstall script: `tp/setup.mjs` then runs
`node_modules/electron/install.js`, which downloads the Electron runtime for the OS (checked
against the package's `checksums.json`, cache in `build/electron-cache`) into
`node_modules/electron/dist`; the run command is that binary with the task file. On Homebrew
Node.js, npm is found through the `npm` link on PATH. Nothing is installed system-wide; on WSL
Electron needs the runtime libraries the pick list approves (installed by the owner).

**What behaves differently.**

* `web-express`: routing is case-sensitive and strict (no trailing-slash match), ETag and
  `X-Powered-By` are off. Express adds `; charset=utf-8` to text responses and a `Date` header;
  status codes, bodies and node:http's connection handling are unchanged. `biz-web` decodes
  forms with `express.urlencoded({ extended: false })` (qs with nesting off) and keeps the last
  value of a repeated key; a first middleware answers 404 for methods other than GET and POST.
  `orders-api` parses every body with `express.json` and a reviver that reads the number's source
  text, so `2.0` and `2e0` are not integers; parse errors become `bad_request` in an error
  handler, after the 404 checks.
* `web-fastify`: `Fastify({ exposeHeadRoutes: false })`, so HEAD is not routed; a not-found
  handler answers every unknown path or method with the spec's 404. `biz-web` decodes forms
  with `@fastify/formbody` (Node's `querystring`), taking the last value of a repeated key.
  `orders-api` removes Fastify's content-type parsers and reads every body as a string, then
  runs `JSON.parse` with the same source-text reviver as `web-express`, so parse errors come
  after the 404 checks. Fastify sets `Content-Length` on string and buffer replies. `/shutdown`
  exits when the reply's `finish` event fires (with a 200 ms fallback).
* `gui-electron`: each window is an inline HTML page (standard HTML controls; `<select size>`
  for the lists, a `<canvas>` for photo-edit) driven from the main process with
  `executeJavaScript`, with Electron's secure defaults (no Node.js integration in the page). On
  Linux it runs with `--no-sandbox` (the `chrome-sandbox` helper in `node_modules` is not setuid
  root), and the task arguments are found after the script path because that flag stays in
  `process.argv`. Chromium's native occlusion tracking is off (`CalculateNativeWinOcclusion`),
  so a covered window keeps its frame for `bench shots`. **On Windows, `electron.exe` writes an
  empty line (`\r\n`) to stdout before the app's own output** (also for `electron --version`,
  with an empty environment, `ELECTRON_NO_ATTACH_CONSOLE` or `--disable-logging`), so `check`
  reports `wrong-output` ("expected N lines, got N+1. First line: \"\"") for all four tasks on
  Windows although the lines after it are the expected ones; it passes on Linux and macOS. This
  needs a harness decision (drop a leading empty line, or a per-variant option); the app cannot
  suppress it. photo-edit's maths is the stdlib code in the main process; the window shows the
  crop with `putImageData` and reads the centre pixel back with `getImageData`.
* `data-csv-parse`: `csv` streams the file through the parser (`readable` / `read()` loop);
  `invoice` uses `csv-parse/sync` for the four small files and the stream parser for the orders
  file. Money stays integer, as in the stdlib rows.
* `net-axios`: an axios instance (base URL = the records server) does customer A's
  `GET /customers` and `PUT`; customer B stays hand-written HTTP/1.1 over `node:net`. Deno and
  Bun run axios's Node.js adapter on their `node:http`. Linux is `unsupported`, as in the stdlib
  row (Xlib has no list or text-entry controls).
* `image-sharp`: sharp's libvips is built without PPM support, so `image` is not claimed and
  photo-edit's PPM parse and write stay hand-written. On raw RGB buffers sharp does brightness
  (`linear(1, 20)`) and the crop (`extract()`), both byte-exact on both inputs; contrast (a floor
  table) and the blur (sharp's `convolve` is floating point) are the stdlib code. sharp is a
  Node-API addon: Deno loads it with `--allow-ffi`. The display is the stdlib FFI code.
