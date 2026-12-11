# Haskell (GHC)

Tested with **GHC 9.10.3** (installed with ghcup) on Windows 11 x64.

## Install

| OS | Command |
|----|---------|
| Windows | `winget install Haskell.GHCup` or the ghcup PowerShell installer, then `ghcup install ghc 9.10.3` (installs to `C:\ghcup\bin`) |
| macOS | `brew install ghcup && ghcup install ghc` (or `brew install ghc`) |
| Linux | `sudo apt install ghc` (or ghcup for a newer GHC) |

Cabal/Stack are not needed: every program is a single module compiled directly with
`ghc -O2 -outputdir <out>/obj -o <out>/<task> src/<task>.hs`.

## "Standard library"

Haskell's standard library is `base`. GHC also ships a fixed set of **boot packages** with every
installation (no download needed); these implementations use `bytestring` (fast byte-string
I/O), `containers` (`Data.Map.Strict`, `Data.Set`), `array` (unboxed `UArray` / `STUArray`),
`text` (code-point strings), `directory` and `filepath`. Nothing from Hackage is used.

## Design notes

* **Sockets through the FFI** (`http`, `biz-web`, `orders-api`, `chat-server`, `biz-desktop`):
  there are no sockets in `base` or any boot package (`network`, `warp`, `http-client` are
  Hackage packages). The FFI is part of Haskell 2010 and `base`, and calling the OS's own
  socket API through it counts as first-party (the same rule as Python `ctypes` or SBCL
  `sb-alien`): Winsock (`ws2_32`, which GHC's `base` already links, so no `-l` flag) on Windows,
  the C library's BSD sockets on Linux and macOS. CPP picks the types and the `sockaddr_in`
  layout (macOS has `sin_len`; `SO_REUSEADDR`/`SOL_SOCKET` differ). The same ~110-line block
  (socket/bind/listen/accept/recv/send) is copied into each program, since a task is one file.
* The runtime is GHC's default **non-threaded** RTS (`-threaded` would be a build flag; the
  `OPTIONS_GHC -threaded` pragma is ignored at link time), so the servers do one thing at a
  time: the HTTP servers accept, read one request, answer with `Connection: close` and close
  (the specs allow one request at a time); `chat-server` is one `poll()` loop (`WSAPoll` on
  Windows) over blocking sockets. Sockets stay blocking because making them non-blocking needs
  `fcntl`, a variadic C function that cannot be called through a fixed FFI prototype on Apple
  arm64.
* Bulk data avoids `String`: files are read as strict `ByteString`, numeric data lives in
  unboxed arrays, and hot loops are strict recursive functions with `BangPatterns`.
  `unsafeAt`/`unsafeRead`/`unsafeWrite` (from `Data.Array.Base`) skip bounds checks only where
  the loop already bounds the index.
* `primes`: `STUArray Int Bool` (bit-packed by GHC) built with `runSTUArray`.
* `matmul`: flat `UArray Int Double` matrices, `B` transposed, `C` never materialised.
* `sort`: values are an ordinary Haskell list sorted with **`Data.List.sort`** (the standard
  library's merge sort). It is purely functional and works on boxed `Int`s, so it is slow and
  memory-hungry for 2M elements (~4 s, ~330 MB, about 40% of it GC time); an in-place
  `STUArray` quicksort would be much faster but is not the standard sort the task asks for.
* `wordfreq`: there is no hash map among the boot packages (`Data.HashMap` is the third-party
  `unordered-containers`), so counts go into `Data.Map.Strict` (a balanced tree, O(log n)).
  Words are zero-copy slices of the lower-cased input buffer.
* `fileio`: `hGetSome` 64 KiB chunks, CRC with a strict `ByteString.foldl'` over a `UArray Word32` table.
* `image`: separable blur over unboxed arrays; the output is generated directly into a
  `ByteString` with `unfoldrN`.
* Default GHC RTS settings are used (no `-with-rtsopts` tuning such as a larger allocation area).

## Desktop and UI tasks

| Task | Standard-library facilities | Notes |
|------|-----------------------------|-------|
| `json` | `bytestring`, `text`, `containers` | **Hand-written** RFC 8259 parser and serializer (aeson is third-party). Index-based recursive descent over the file's `ByteString`; strings become `Text` (escape-free strings are one UTF-8 decode of the slice; `\uXXXX` surrogate pairs are combined). Numbers keep their exact decimal mantissa/exponent and are rounded once to `Double` (fast path for small exponents, `fromRational` otherwise). Output written with a `Builder`. The whole document is held as a boxed tree, so the 26 MB input needs ~470 MB. |
| `csv` | `bytestring`, `containers` | **Hand-written** RFC 4180 parser (cassava is third-party); fields are zero-copy slices unless they contain `""`. Integer cents; `Map ByteString` gives byte-order category sorting. |
| `fswalk` | `directory`, `filepath` | `listDirectory` + `doesDirectoryExist` + `getFileSize` (uses the W Win32 APIs, so non-ASCII names work). Two or three system calls per entry; there is no "readdir with type and size" API in `directory`. |
| `gunzip` | `bytestring`, `array` | **Hand-written inflate** (~150 lines): stored/fixed/dynamic blocks, one lookup table per Huffman code, output in a growable `IOUArray Word8` sized from ISIZE; CRC-32 as in `fileio`. The `zlib` package is a third-party binding. |
| `ui-window` | FFI in `base` | Tier 3 on all three OSes (below). |
| `ui-list` | FFI in `base` | Tier 3 on Windows and macOS; unsupported on Linux. |

### GUI tier per OS

GHC ships no GUI library (the `Win32`/`X11` binding packages are not boot packages everywhere,
gtk/gi-gtk are third-party), so both GUI tasks call the OS API through `foreign import ccall`,
the FFI that is part of the language and `base`. CPP selects the platform in one source file.

| OS | ui-window | ui-list | How |
|----|-----------|---------|-----|
| Windows | tier 3 | tier 3 | Win32 `user32`/`gdi32` (GHC links them anyway). The window class uses `DefWindowProcW` itself as window procedure, so no Haskell callback is needed. `STATIC` + `BUTTON` children; `LISTBOX` filled with `LB_ADDSTRING` under `WM_SETREDRAW` off + `LB_INITSTORAGE`. Paint: `UpdateWindow` + message pump. Read-back: `GetWindowTextW`, `LB_GETCOUNT`/`LB_GETTEXT`/`LB_GETCURSEL`. |
| Linux | tier 3 | unsupported | Xlib, opened at run time with `dlopen("libX11.so.6")` and called through `foreign import ccall "dynamic"`, so the build needs no `-lX11` or X11 headers. Xlib has no widgets: label and button are child windows carrying their text as `WM_NAME` (drawn with `XDrawString` on Expose) and read back with `XFetchName`; the wait is the top-level window's first `Expose`. There is no list control in Xlib, and a hand-drawn list would be the custom widget the task rules out. |
| macOS | tier 3 | tier 3 | AppKit through the Objective-C runtime (`libobjc` and `AppKit.framework` via `dlopen`; `objc_msgSend` with one `"dynamic"` import per method prototype; an `NSRect` is passed as four `Double`s). `NSWindow` + `NSTextField` + `NSButton`, `display`/`displayIfNeeded`. The list is an `NSTableView` whose column is bound (Cocoa bindings) to an `NSArrayController` over an `NSArray` of `NSString`s, AppKit's standard no-code data source, so no Objective-C class or callback is needed; read-back via `numberOfRows`, `selectedRow`, `preparedCellAtColumn:row:`. GHC's non-threaded runtime runs `main` on the main thread, as AppKit requires. |

On Windows, `ui-list` with 100,000 items is dominated by `LB_ADDSTRING` itself (~0.5-1 ms per
item on the test machine; WinForms' `ListBox` shows the same per-item cost there).

`BENCH_HOLD_MS` (screenshots only, see `tasks/ui-window/README.md`) is honoured by every GUI
program after it has printed and flushed: Win32 `SetTimer` + a `GetMessageW` loop that ends on
that timer's own `WM_TIMER` (`hwnd` and id checked); on Linux the Xlib events are handled while
`threadWaitRead` waits on the connection's fd under `System.Timeout.timeout`; on macOS
`nextEventMatchingMask:untilDate:inMode:dequeue:` + `sendEvent:` until the date passes.

## App tasks

| Task | Facilities | Notes |
|------|------------|-------|
| `biz-desktop` | FFI in `base`, `bytestring`, `containers` | Tier 3 on Windows and macOS, unsupported on Linux (Xlib has no list, edit or check-box controls). Win32: `LISTBOX`, `STATIC`, `EDIT` (multi-line for the notes, with CRLF conversion), `BUTTON` (auto check box, Save) children of a `DefWindowProcW` window. macOS: `NSTableView` bound to an `NSArrayController` (as in `ui-list`), `NSTextField`s, an `NSButton` check box, an `NSTextView` in a scroll view. No HTTP client among the boot packages, so both customers use hand-written HTTP/1.1 over FFI sockets (one `Connection: close` exchange per request); hand-written JSON parser and writer. |
| `biz-web` | FFI sockets, `bytestring`, `containers`, `array` | One request at a time; customers in an `IOArray`; browser form decoding by hand (`+`, `%XX`, then UTF-8 with U+FFFD); pages rendered with a `Builder`, every data text HTML-escaped. |
| `orders-api` | FFI sockets, `bytestring`, `containers`, `directory` | Strict RFC 8259 parser over the strictly decoded UTF-8 body (`2.0` and `2e0` are not integers); state in `IORef`s of `Data.Map`; one request at a time makes each change and its journal line (`hFlush`, no fsync) atomic; the journal is replayed at start-up, ignoring a last line without `\n`. |
| `chat-server` | FFI sockets + `poll`/`WSAPoll`, `bytestring`, `containers` | One thread, one poll loop; lines stay `ByteString`s so UTF-8 passes through byte for byte; blocking sends in processing order give the ordering guarantees (a slow reader blocks the server rather than dropping anything). |
| `photo-edit` | FFI in `base`, `array`, `bytestring` | Pixel maths in unboxed `STUArray`s (`unsafeRead`/`unsafeWrite`): a 256-entry tone table, then the blur as two separable passes through a `Word16` buffer. Windows: a 32-bit top-down DIB section (`CreateDIBSection`) shown by a `SS_BITMAP` `STATIC` control, centre pixel from the DIB bits. Linux: an `XImage` (`XPutPixel` through the visual's masks, `XPutImage` on Expose, `XGetPixel`), Xlib via `dlopen`. macOS: `NSBitmapImageRep` in an `NSImageView`, `getPixel:atX:y:`. |
| `invoice` | `bytestring`, `containers` | `Data.Map.Strict` keyed by field bytes (no hash map in the boot packages); integer money in ten-thousandths then cents; output through a `Builder`. |
| `log-analyzer` | `bytestring`, `containers` | No regex engine ships with GHC: a hand-written forward scanner (a chain of `Maybe` steps) implements the spec's pattern exactly. Lines streamed with `hGetLine`; a strict accumulator of `Set`/`Map`s. |
| `spreadsheet` | `bytestring`, `containers`, `array` | Tokenizer + recursive descent into an `Expr` tree; Kahn's algorithm with an unboxed queue and an `IOArray` of values. Literals via `fromRational` of the exact decimal; `**` is libm `pow`; `%.10g` formatted exactly from `toRational`. |
| `backup-sync` | `directory`, `filepath`, `bytestring`, `array` | **Hand-written SHA-256** (strict `Word32` round loop, schedule in a `runSTUArray`); `listDirectory` + `doesDirectoryExist`, `copyFile`. On Windows the default size is slow (~10 s): the hashing itself is fast (~150 MB in under 1 s), the rest is per-file cost in GHC's Windows file I/O (`openFile`/`hGetSome`/`hClose` and the `directory` calls); the same program is much faster on Linux and macOS. |
| `sensor-decode` | `bytestring`, `array` | `hGetSome` 64 KiB chunks with the tail carried over; a `UArray` CRC table; counters in one `IOUArray Int Int`. |


## Third-party variants

The `src/` rows use GHC's boot packages only and are built with plain `ghc`. These variants use
one common Hackage library per need group (the pick list is
`docs/superpowers/specs/2026-12-10-third-party-picks.md`). Each is a cabal package of its own in
`src-<variant>/`, with one executable per task the library changes:

| Variant | Libraries | Tasks | Why this one |
|---|---|---|---|
| `data-aeson` | aeson 2.3.3.0, cassava 0.5.4.1 ⚠, regex-tdfa 1.3.2.7 (53 packages on Windows and macOS, 55 on Linux) | `json`, `csv`, `invoice`, `log-analyzer` | The default library for each job (Hackage, last 30 days: aeson 1,160, regex-tdfa 409, cassava 250 downloads) |
| `web-servant` | servant-server 0.20.3.0 + Warp 3.4.22, lucid 2.11 + servant-lucid 0.9.0.6 for HTML (131 packages on Windows, 125 on Linux, 123 on macOS) | `http`, `biz-web`, `orders-api` | The most-used Haskell web framework (State of Haskell 2025: Servant 45%, Scotty 14%, Yesod 13%) |
| `net-http-client` | http-client 0.7.19 ⚠ (24 packages on Windows, 22 on macOS) | `biz-desktop` (customer A) | The client under req, wreq and http-conduit |
| `gui-gi-gtk4` | GTK 4 through gi-gtk4 4.0.13 (haskell-gi 0.27.0); 67 packages on Windows and macOS, 69 on Linux | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | The maintained native GUI binding (monomer's last release was in 2024) |

⚠ cassava 0.5.4.1 (2025-09-02) and http-client 0.7.19 (2025-03-21) are the newest Hackage
releases, and both are over a year old. The variant labels say so.

**Install.** The packages come from Hackage and are pinned at index state
`hackage.haskell.org 2026-12-10T00:00:00Z`. The three test machines run three different GHCs:
9.10.3 (ghcup) on Windows, 9.4.7 (`apt`) on Ubuntu and 9.14.1 (`brew`) on macOS. Each GHC
brings different boot-package versions, so each variant has one project file per OS,
`cabal.project.<os>`, with its own `cabal.project.<os>.freeze`. The freeze pins every
transitive package, and `lang.json`'s `third_party` lists them. The build line in `lang.json`:

1. Sets `CABAL_DIR` to the project-local `build/cabal-home`.
2. Fetches the index once, at the pinned state.
3. Runs `cabal build exe:<task>` with `--project-dir=src-<variant>`,
   `--project-file=cabal.project.<os>` and `--builddir=build/cabal-dist/<variant>`.
4. Copies the binary that `cabal list-bin` names.

`set_env` can't expand `{root}`, so the build line sets the variable itself. That is why each
variant appears once per OS in `lang.json`. On Windows, `CABAL_DIR` must be written with
backslashes, or hackage-security rejects it.

cabal-install 3.16.1.0 is ghcup's on Windows. Ubuntu's and Homebrew's GHC come without a usable
`cabal`, so the official 3.16.1.0 binary (checked against the release's `SHA256SUMS`) was
unpacked to `build/cabal-bin/cabal` on those machines. Install it there, or put any
cabal-install 3.12+ on the PATH; a `cabal` on the PATH is the fallback.

`gui-gi-gtk4` needs GTK 4 and gobject-introspection:

| OS | Install | Notes |
|---|---|---|
| Windows | MSYS2 `pacman -S mingw-w64-ucrt-x86_64-gtk4 mingw-w64-ucrt-x86_64-gobject-introspection mingw-w64-ucrt-x86_64-pkgconf` under `C:\msys64` | The `lang.json` row puts `C:\msys64\ucrt64\bin` on the PATH, for `pkgconf` at build time and the GTK DLLs at run time. It sets `PKG_CONFIG_PATH=C:/msys64/ucrt64/lib/pkgconfig`, and `XDG_DATA_DIRS=C:/msys64/ucrt64/share`, without which haskell-gi finds no `gir-1.0` files. GHC 9.10.3 links the UCRT64 import libraries as they are. |
| macOS | `brew install gtk4 gobject-introspection pkgconf` | |
| Ubuntu | `sudo apt install libgtk-4-dev libgirepository1.0-dev pkg-config` | |

The first build of gi-gtk4 generates and compiles the whole binding. That takes a long time
(tens of minutes).

**What behaves differently.**

* `data-aeson`:
  * `json` decodes into records with `FromJSON` instances (unknown fields are ignored, `notes`
    may be missing) and writes the output with `toEncoding`.
  * `csv` streams `Data.Csv.Streaming.decodeByName` into a `FromNamedRecord`, and still turns
    prices into integer cents by hand.
  * `invoice` reads its five files with cassava (orders streamed, the rest decoded whole); the
    money arithmetic is the stdlib row's.
  * `log-analyzer` uses regex-tdfa, a DFA engine with no backtracking and no `\d`, `\S` or
    `(?:…)`. The spec's expression is rewritten as POSIX ERE: `\d` becomes `[0-9]`, `\S`
    becomes `[^ ]` (the log has no tabs), and the non-capturing group becomes a plain group.
    regex-tdfa takes the leftmost-longest match, not Perl's leftmost-first. Every part of this
    anchored expression ends at a delimiter that the part cannot contain, so both rules accept
    the same lines with the same groups.
* `web-servant`:
  * Built with `-threaded` and run with `+RTS -N`, so Warp uses every core. The stdlib rows
    serve one request at a time.
  * Two WAI middlewares make the responses match the spec:
    * Servant answers 405 for a known path with another method, and treats `/x/` as `/x`. The
      first middleware turns both into the task's 404, and only exact paths reach the routes.
    * Warp sends builder bodies chunked. The second middleware buffers each body and sets
      `Content-Length`.
  * `QueryParams` and the form decoder see every repeated key, and the last one wins.
  * `biz-web` renders pages with lucid. lucid writes an empty attribute as a bare name
    (`value`), so text inputs with an empty value are written out raw (`value=""`).
  * `orders-api`:
    * Keeps its state in one `MVar`, so a change and its journal line (`hFlush`, no fsync) stay
      atomic.
    * Parses bodies with aeson, which reads every number as a `Scientific`. A number counts as
      an integer when its normalised exponent is 0. So `2.0` is refused, as in the stdlib row,
      but `2e0` and `2.5e1` are accepted as 2 and 25: aeson does not keep the number's source
      text. The `orders-api` checks do not send exponent forms.
  * `/shutdown` closes Warp's listening socket and waits up to 5 s for open requests.
* `net-http-client` sends customer A's requests through an `http-client` `Manager`. The Manager
  keeps connections alive and pools them. Customer B stays the hand-written exchange over FFI
  sockets. Windows and macOS only, like the stdlib `biz-desktop` whose GUI it reuses; Linux has
  no stdlib GUI for it.
* `gui-gi-gtk4`:
  * Uses GTK 4 widgets on all three OSes: `Label`, `Button`, `ListView` over a `StringList`,
    `Grid`, `Entry`, `CheckButton`, `TextView`, and `Picture` showing a `MemoryTexture`.
  * The output is printed after the window's frame clock reports its first paint
    (`after-paint`).
  * Read-back goes through the widgets and models. The photo-edit centre pixel is downloaded
    from the texture with `GdkTextureDownloader`.
  * `ListView` creates rows only for the visible items.
  * `gtk_single_selection_new` and `gtk_list_view_new` take ownership of their argument, which
    haskell-gi then marks as disowned. The programs fetch the selection and model back from the
    view before using them.
  * Unlike the stdlib rows, `ui-list` and `biz-desktop` also run on Linux.
  * `BENCH_HOLD_MS` is a GLib timeout that the program waits on in the main loop.
