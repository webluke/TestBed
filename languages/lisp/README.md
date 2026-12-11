# Common Lisp (SBCL)

Tested with **SBCL 2.6.11** on Windows 11 x64.

## Install

| OS | Command |
|----|---------|
| Windows | `scoop install sbcl` (or the MSI from sbcl.org, installs to `C:\Program Files\Steel Bank Common Lisp`) |
| macOS | `brew install sbcl` |
| Linux | `sudo apt install sbcl` |

SBCL must be able to find its contrib modules (needed by `http` for `sb-bsd-sockets`). Package
installs set this up; with a scoop install on Windows, set `SBCL_HOME` to the SBCL folder
(`~/scoop/apps/sbcl/current`) if `(require :sb-bsd-sockets)` fails.

## Variants

| Id | How it runs | Artifact |
|----|-------------|----------|
| `sbcl-script` | `sbcl --script src/<task>.lisp args...` - no build step. SBCL has no interpreter in the usual sense: `load` compiles every top-level form to native code as it reads it (`*evaluator-mode*` is `:compile`), so each run pays a small compile cost, then runs native code. | the source file |
| `sbcl-image` | The build loads the source and calls `save-lisp-and-die :executable t :toplevel #'main`, producing one self-contained executable (runtime + the entire Lisp heap, including the compiler). | the executable, **~40 MB** (no core compression) |

The same source file serves both: each file defines `main` and ends with `#-bench-image (main)`.
The image build pushes `:bench-image` onto `*features*` before loading, so `main` is not run at
build time; it becomes the image's toplevel function instead. `:save-runtime-options t` turns
off the runtime's own command-line parsing so task arguments reach `sb-ext:*posix-argv*`
untouched (in both variants the task arguments are `(rest sb-ext:*posix-argv*)`).

On Windows the first run of a freshly built 40 MB image can take ~0.5 s longer (antivirus
scanning the new file); later runs start in ~60 ms.

## Design notes

* Everything is ANSI Common Lisp plus SBCL extensions that ship with SBCL: `sb-ext` (argv,
  `string-to-octets`, `save-lisp-and-die`) and, for `http`, the bundled **`sb-bsd-sockets`**
  contrib. ANSI CL has no networking, so `http` is SBCL-specific; it is a raw-socket HTTP/1.1
  server (one request per connection, `Connection: close`). No Quicklisp or other libraries.
* `(declaim (optimize (speed 3) (safety 1)))` with type declarations on hot loops: specialised
  arrays (`(unsigned-byte 8)`, `(unsigned-byte 32)`, `double-float`, `fixnum`) store unboxed
  values, and safety 1 keeps bounds and type checks on.
* Binary files use `:element-type '(unsigned-byte 8)` with `read-sequence`/`write-sequence`.
* `sort` uses the standard `sort` on an adjustable fixnum vector filled with
  `vector-push-extend`. In SBCL that is an in-place heapsort; `stable-sort` (merge sort) was
  ~2x faster in a quick test but `sort` is what a developer would write first.
* `wordfreq` uses an `equal` hash table; words are lower-cased into a reusable buffer and a
  fresh key string is only allocated for a word seen for the first time.
* Output is written with `format` and flushed with `finish-output` before exit.

## Desktop and UI tasks

| Task | Facilities | Notes |
|------|------------|-------|
| `json` | ANSI CL | **Hand-written** RFC 8259 parser and serializer (no JSON in ANSI CL or the SBCL contribs). The file is read as one UTF-8 decoded string; objects become alists, arrays lists. Integers stay integers; other numbers are built from their exact decimal value (a rational) and rounded once to `double-float`. A Lisp character is a code point, so `length` counts code points. `score_sum` is rounded from the exact binary value (`rational` + `round`). |
| `csv` | ANSI CL | **Hand-written** RFC 4180 parser over the decoded string. Integer cents (bignums would kick in anyway); `string<` compares code points, which equals UTF-8 byte order. |
| `fswalk` | `sb-ext:map-directory`, `open` + `file-length` | `map-directory` (part of SBCL) reports files and folders separately and, with `:classify-symlinks nil`, does not follow links. ANSI CL has no "size without opening" function, so each file is opened once. `sb-posix:stat` was rejected: on Windows it uses the narrow CRT functions and fails on names like `資料_40`, while SBCL's own file functions use the wide Win32 APIs. |
| `gunzip` | ANSI CL | **Hand-written inflate** (~170 lines): stored/fixed/dynamic blocks, one lookup table per Huffman code, specialised `(unsigned-byte 8)` vectors, bit-reader state in local variables of one function (local `labels` calls keep it unboxed). SBCL ships no zlib/deflate contrib. |
| `ui-window` | `sb-alien` | Tier 3 on all three OSes (below). |
| `ui-list` | `sb-alien` | Tier 3 on Windows and macOS; unsupported on Linux. |

### GUI tier per OS

Neither ANSI CL nor SBCL ships a GUI toolkit (CLIM/McCLIM, LTK, cl-gtk are third-party), so the
GUI tasks call the OS API through SBCL's built-in FFI, `sb-alien` (`define-alien-routine`,
`load-shared-object`; the image variant reopens the libraries at start-up). Reader conditionals
(`#+win32`, `#+linux`, `#+darwin`) select the platform in one file. Float traps are masked around
the GUI calls, since system GUI code may raise FP exceptions that SBCL would turn into errors.

| OS | ui-window | ui-list | How |
|----|-----------|---------|-----|
| Windows | tier 3 | tier 3 | Win32 `user32`/`gdi32`. The window class uses `DefWindowProcW` itself as window procedure (no Lisp callback). Strings are pinned UTF-16LE octet vectors; structs are filled with `sap-ref-*`. `LISTBOX` filled with `LB_ADDSTRING` under `WM_SETREDRAW` off + `LB_INITSTORAGE`. Paint: `UpdateWindow` + message pump. |
| Linux | tier 3 | unsupported | Xlib (`libX11.so.6`). Xlib has no widgets: label and button are child windows carrying their text as `WM_NAME` (drawn with `XDrawString` on Expose) and read back with `XFetchName`; the wait is the top-level window's first `Expose`. No list control exists in Xlib, and a hand-drawn list would be the custom widget the task rules out. |
| macOS | tier 3 | tier 3 | AppKit through the Objective-C runtime (`libobjc` + `AppKit.framework`): a `send` macro calls `objc_msgSend` with each method's exact alien prototype (an `NSRect` is passed as four doubles). The list is an `NSTableView` bound (Cocoa bindings) to an `NSArrayController` over `NSString`s, so no Objective-C class or Lisp callback is needed. |

On Windows, `ui-list` with 100,000 items is dominated by `LB_ADDSTRING` itself (~0.5-1 ms per
item on the test machine; WinForms' `ListBox` shows the same per-item cost there).

`BENCH_HOLD_MS` (screenshots only, see `tasks/ui-window/README.md`) is honoured by every GUI
program after it has printed: Win32 `SetTimer` + a `GetMessageW` loop that ends on that timer's
own `WM_TIMER` (the message's `hwnd` and id are checked: Windows posts other `WM_TIMER`s with id 1
to the same queue); on Linux the Xlib events are handled while waiting on the connection's fd
(`sb-sys:wait-until-fd-usable` with a timeout); on macOS
`nextEventMatchingMask:untilDate:inMode:dequeue:` + `sendEvent:` until the date passes.

## App tasks

ANSI CL + SBCL and its bundled contribs only. SBCL has no HTTP server or client, JSON, SHA-256
or regex, so those are hand-written; the servers use `sb-bsd-sockets` and SBCL threads
(`sb-thread`, available in the Windows build).

| Task | Facilities | Notes |
|------|------------|-------|
| `biz-desktop` | `sb-alien` (Win32), `sb-bsd-sockets` | Windows only (tier 3, as `ui-list`): `LISTBOX`, single-line `EDIT`s with `ES_AUTOHSCROLL`, a `BS_AUTOCHECKBOX` button, a multi-line `EDIT` (`\n` ↔ `\r\n`) and a Save button in a `DefWindowProcW` window. SBCL has **no HTTP client**, so both customers use the raw path the spec allows: hand-written HTTP/1.1 (`Content-Length` bodies, `Connection: close`) over `sb-bsd-sockets`. Hand-written JSON reader/writer (non-ASCII written raw as UTF-8). The list is filled with `WM_SETREDRAW` off + `LB_INITSTORAGE`: without that, adding 2,000 items to the visible list box sporadically took 3-20 s on Windows. Linux: Xlib has no edit/list/check-box controls. macOS (AppKit) would be possible like `ui-list` but is not written. |
| `biz-web` | `sb-bsd-sockets`, `sb-thread` | Raw-socket HTTP/1.1 server, one thread per connection, one request per connection (`Content-Length` + `Connection: close`, as in `http`). Hand-written JSON, form decoding (`%XX` decoded as UTF-8 with U+FFFD for bad bytes; the last repeated key wins) and HTML escaping (`'` → `&#x27;`). Exact path matching; an empty `?page=` and other methods are 404. |
| `photo-edit` | `sb-alien` | Integer filters over `(unsigned-byte 8)` vectors with `(optimize speed)`: one 256-entry tone table for brightness + contrast, the blur as two separable passes through an `(unsigned-byte 16)` buffer. Windows: a 32-bit top-down DIB section (`CreateDIBSection`) shown by a `SS_BITMAP` `STATIC` control (`STM_SETIMAGE`; the handle is sign-extended and must be passed as a signed `lparam`), centre pixel read from the DIB bits. Linux: an `XImage` (`XPutPixel` through the visual's masks, `XPutImage` on Expose, `XGetPixel`). macOS: `NSBitmapImageRep` in an `NSImageView`, `getPixel:atX:y:`. |
| `orders-api` | `sb-bsd-sockets`, `sb-thread` | Strict hand-written JSON parser that keeps an integer only when the number text has no fraction or exponent; a repeated key: the last one counts. One mutex over ids, state and the journal; each journal line is written with `"op"` first and `finish-output` before the reply. Replay ignores a last line without a newline. |
| `invoice` | ANSI CL | `equal` hash tables; integer money with floor-based half-up rounding; output written once with an LF external format. |
| `log-analyzer` | ANSI CL | No regex in SBCL: a hand-written scanner that implements the spec's pattern exactly (digit runs counted then bounds-checked), read as Latin-1 lines; per-URL adjustable fixnum vectors for the latencies. |
| `spreadsheet` | ANSI CL | Tokenizer + recursive descent into list ASTs; Kahn's algorithm over the cells. Decimal literals go through their exact rational to `double-float`; evaluation under `sb-int:with-float-traps-masked` (IEEE results, `expt` of a negative base to a fraction gives a complex → `#NUM!`). `%.10g` is reproduced exactly from the double's rational value. |
| `chat-server` | `sb-bsd-sockets`, `sb-thread` | One thread per client; byte-level line reading; a room mutex held during the broadcast and during JOIN + `OK`, plus a per-client write mutex. `SHUTDOWN` closes every socket and exits. **Memory on macOS** (about 1.1 GB peak at the default size, against about 150 MB on Windows and Linux) is SBCL's darwin runtime, not this program: a thread that exits leaves its whole control stack (2 MB by default) dirty and counted in the peak RSS, and the driver ends with all 500 clients sending `QUIT`, so 500 threads exit together. Measured on the test Mac: the Lisp heap itself peaks at about 98 MB; ending with `SHUTDOWN` only (no thread exits) gives a 176 MB peak; with all clients quitting 509-522 MB at 500 connections in a short run; with the runtime's `thread_control_stack_size` set to 256 KB the same run gives 218 MB. The script runs with `--script`, which cannot take `--control-stack-size`, and setting the runtime's C variable from Lisp would depend on SBCL internals, so it is left at the default. |
| `backup-sync` | `sb-ext:map-directory`, ANSI CL | **Hand-written SHA-256** over `(unsigned-byte 32)` words with typed modular additions; files streamed in 64 KiB blocks. `string<` on code points equals UTF-8 byte order. |
| `sensor-decode` | ANSI CL | 64 KiB `read-sequence` blocks with the tail carried over; a 256-entry CRC table. |


## Third-party variants

The `src/` rows use ANSI Common Lisp plus SBCL's own contribs only. These variants use one common
Quicklisp library per need group (the pick list is
`docs/superpowers/specs/2026-12-10-third-party-picks.md`), each with its own sources in
`src-<variant>/` and only the tasks that library changes. All of them build like `sbcl-image`
(one executable per task):

| Variant | Library | Tasks | Why this one |
|---|---|---|---|
| `data-yason-clcsv-ppcre` | yason + cl-csv + cl-ppcre 2.1.2 ⚠ (10 releases) | `json`, `csv`, `invoice`, `log-analyzer` | cl-ppcre is the regex library (Quicklisp rank 8), yason the most used JSON library (rank 49), cl-csv the CSV reader (rank 139) |
| `web-hunchentoot` | Hunchentoot 1.3.1 ⚠ (18 releases) | `http`, `biz-web`, `orders-api` | The Lisp web server (rank 100, 3,050 downloads a month; Clack 1,633) |
| `gui-mcclim` | McCLIM, CLX backend (45 releases) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` (Linux and macOS only) | The maintained CLIM toolkit (rank 347; LTk's last release was 2019) |
| `net-dexador` | Dexador (30 releases, some per OS) + the stdlib row's SB-ALIEN window | `biz-desktop` (HTTP-client path only; Windows and macOS, as the stdlib row) | The HTTP client (rank 56, 12.0k a month; Drakma 4.6k) |
| `image-opticl` | opticl 20220220-git ⚠ (28 releases) | `image`, `photo-edit` (decode and crop) | The image library with a PNM codec (1,230 a month; imago 22) |

⚠ cl-ppcre's and Hunchentoot's last releases were 2024-04-27, and opticl's last commit is from
2022: over a year ago. Each is flagged in its variant's label.

**Install.** `sbcl --non-interactive --no-sysinit --no-userinit --load
languages/lisp/third-party/install.lisp` from the repo root (after downloading `quicklisp.lisp` to
`build/quicklisp-install.lisp`, see the file's header) installs Quicklisp into `build/quicklisp`
with the dist pinned to 2026-11-29, downloads and compiles every system the variants load
(McCLIM is skipped on Windows) and writes `build/quicklisp/LOCK.txt`. The build lines load
`third-party/env.lisp` first: it loads that Quicklisp, keeps ASDF's compiled files under
`build/quicklisp/cache/` (not the user's home) and pushes `:hunchentoot-no-ssl`. Each task file
then `ql:quickload`s its library at compile time and `save-lisp-and-die` saves the image with
everything loaded, so a run never touches Quicklisp. The stdlib rows never load env.lisp. No
system packages are needed, except an X server for McCLIM: WSLg on Windows' Linux, XQuartz on
macOS. Versions in `third_party` are Quicklisp release names.

**What behaves differently.**

* `data-yason-clcsv-ppcre`: `json` parses with `yason:parse` (objects become hash tables,
  numbers other than integers are read as doubles) and writes with yason's streaming encoder.
  `csv` reads rows with `cl-csv:read-csv-row` (cl-csv has no end-of-file value, so the loop stops
  on `end-of-file`); `invoice` uses `cl-csv:do-csv` without quoting. `log-analyzer` compiles the
  spec's regular expression unchanged with cl-ppcre and reads the groups from `scan`'s register
  positions. Each task image loads only its own library.
* `web-hunchentoot`: Hunchentoot's one-thread-per-connection taskmaster, bound to 127.0.0.1,
  without OpenSSL. An acceptor subclass routes on the raw request target in
  `acceptor-dispatch-request`. Bodies are returned as octets, so `text/plain` gets no charset
  suffix. `biz-web` decodes forms with Hunchentoot (UTF-8 as the default external format; the last
  value of a repeated key wins); `orders-api` keeps the stdlib row's strict JSON parser and reads
  the body with `raw-post-data :force-binary t`. `/shutdown` stops the acceptor softly once the
  response has been written.
* `gui-mcclim`: McCLIM draws its own gadgets (no native widgets) with TrueType fonts (the bundled
  DejaVu) through CLX, so it needs an X server and has no Windows backend (`unsupported` there).
  The frame's own top-level function dispatches events until the first `handle-repaint`. `ui-list`
  is a list pane given all items at once; `photo-edit` keeps the integer maths and draws the crop
  as an image pattern, reading the centre pixel back from its array; `biz-desktop` uses list pane,
  text fields, toggle button and text editor, with the stdlib row's hand-written HTTP (SBCL has no
  HTTP client). On macOS, XQuartz's `DISPLAY` is its launchd socket
  (on the test Mac `/var/run/com.apple.launchd.…/org.xquartz:0`), which CLX's display-name parser cannot read
  (it takes the leading `/` for a `protocol/` separator), so the programs hand McCLIM that socket
  path as the host. Display limitation seen in the macOS screenshot: in the list pane and the text
  fields, a string stops being drawn at its first character above U+00FF (the `Łukasz…` record
  shows only its id, its name field looks empty); a direct `draw-text*` of the same strings draws
  them, and the values themselves are right (the output check reads them back from the gadgets).
* `net-dexador`: Dexador loads the customer list and sends customer A's PUT (`:keep-alive nil`,
  HTTP errors returned rather than signalled); it uses WinHTTP on Windows and usocket on macOS
  (where cl+ssl loads the system's OpenSSL, unused for plain `http://`). Customer B stays
  hand-written HTTP/1.1 on SB-BSD-SOCKETS; window and JSON are the stdlib row's. Linux is
  unsupported, as for the stdlib `biz-desktop` (Xlib has no widgets).
* `image-opticl`: opticl decodes the PPM (`read-pnm-file`, an (h w 3) octet array used through its
  row-major storage vector) and crops (`crop-image`). Grayscale, the blurs and the tone curve are
  the spec's integer code, and both output headers are written by hand: opticl's PNM writer puts
  width and height on separate lines. opticl loads all its codecs (PNG, JPEG, TIFF, GIF, TGA)
  although only PNM is used. `photo-edit` shows the crop with the stdlib row's SB-ALIEN code
  (Win32, Xlib, AppKit).
