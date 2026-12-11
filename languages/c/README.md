# C

C17, built three ways: GCC, Clang and MSVC, all at the usual release level (`-O2` / `/O2`), with no
`-march=native` and no `-ffast-math`.

## Toolchains tested

| Variant | Platforms | Default | Tested with |
|---------|-----------|---------|-------------|
| `gcc`   | Windows (MinGW-w64), Linux | yes | GCC 16.2.0, WinLibs MinGW-w64 UCRT build (Windows 11 x64) |
| `msvc`  | Windows | yes | MSVC 19.44 (Visual Studio 2022 v14.44) |
| `clang` | macOS (default), Linux and Windows (off by default) | macOS only | LLVM clang 21.1.6 (Windows, MSVC target), Apple clang 21 (macOS arm64), clang 21 (Ubuntu 24.04) |

## Installing

* **Windows:** GCC: `scoop install mingw-winlibs` (or `winget install BrechtSanders.WinLibs.POSIX.UCRT`).
  MSVC: Visual Studio 2022 or Build Tools with the "Desktop development with C++" workload; the harness
  loads `vcvars64.bat` itself. Clang (optional): `winget install LLVM.LLVM`, or the "C++ Clang tools"
  component of Visual Studio.
* **macOS:** `xcode-select --install` (Apple Clang). `gcc` on macOS is normally Apple Clang under another name.
* **Linux:** `sudo apt install build-essential` (GCC), optionally `sudo apt install clang`.

## Build notes

* Each task is one file, compiled straight to an executable: `gcc -O2 -std=c17 -o task task.c`.
* Windows GCC builds add `-static`, so the `.exe` does not need the MinGW runtime DLLs next to it.
  MSVC's `cl` links the static CRT (`/MT`) by default, so its executables are self-contained too.
* Windows builds link `ws2_32` (Winsock, used only by the network tasks), `user32` + `gdi32` (used only by the GUI tasks)
  and `winhttp` (used only by `biz-desktop`).
  An import library that a program doesn't reference adds nothing to the `.exe`.
* `_CRT_SECURE_NO_WARNINGS` is defined for MSVC/Clang-on-Windows to silence the "use `fopen_s`" warnings;
  the code sticks to portable ISO C functions.
* Linux builds add `-lm` (`spreadsheet` uses `pow` and `floor`; glibc keeps the maths functions in libm).
* Clang on Windows targets the MSVC ABI, so that variant also loads the Visual Studio environment.
  On macOS, `clang` is the default variant; on Linux and Windows it is off by default (`--all-variants`).

## Design decisions

* **Standard library only.** C's library is small, so several tasks carry their own pieces:
  * `wordfreq`: C has no hash map, so the file contains a small one: open addressing, linear probing,
    FNV-1a hashing, power-of-two capacity that doubles at 50 % load. Keys are not copied; they point into
    the file buffer, which is lower-cased in place. Sorting uses `qsort`.
  * `sort`: C has no growable list, so values go into a `malloc`'d array of `N` elements (allowed by the
    spec) and are sorted with `qsort`. Its comparator is called through a function pointer, which is part
    of what this task measures for C.
  * `http`: there is no networking in ISO C. The server uses the **operating system's socket API**
    (Winsock2 on Windows, POSIX sockets elsewhere), not the C standard library. It is a single-threaded
    blocking `accept` loop, reads until `\r\n\r\n`, sends headers + body in one `send`, and closes.
* **64-bit integers** (`int64_t`, printed with `PRId64` from `<inttypes.h>`) for every sum, which formats
  correctly on glibc, macOS and both Windows runtimes.
* Files are always opened in binary mode (`"rb"` / `"wb"`), which matters on Windows.
* `matmul` uses flat arrays and the `i-k-j` loop order so the inner loop is stride-1 and can be vectorised.
* `image` uses the separable form of the 3x3 box blur (horizontal sums, then vertical sums, then `/ 9`).
* **GUI link flags on Linux and macOS.** `-lX11` (Linux) and `-framework AppKit -lobjc` (macOS) must not be linked
  into the other tasks (AppKit would slow down every start-up, and a machine without the X11 development package
  could not build anything). Those variants therefore run the compiler through a one-line `sh -c` that appends
  the flags only for the GUI tasks (`ui-*`, `photo-edit`, `biz-desktop`); the command line is otherwise identical.

## Desktop and GUI tasks

| Task | How | Standard library? |
|------|-----|-------------------|
| `json` | Hand-written RFC 8259 recursive-descent parser into a tree of tagged unions; all nodes and decoded strings in one bump-pointer arena; escape-free strings point into the input buffer. Number grammar checked by hand, converted with `strtod`. Hand-written serializer (shortest of `%.15g`/`%.17g` that round-trips). Hash table for tags / cities. | No: ISO C has no JSON |
| `csv` | Hand-written RFC 4180 state machine over the in-memory file; quoted fields un-escaped in place, so every field is a zero-copy span. Exact integer cents. Hash table per category / customer. | No: ISO C has no CSV reader or hash map |
| `fswalk` | OS directory API: `FindFirstFileExW`/`FindNextFileW` on Windows (wide API for non-ASCII names, UTF-16 converted to UTF-8 with `WideCharToMultiByte`; sizes come with each entry), `openat`/`fdopendir`/`readdir`/`fstatat` on POSIX. Recursive, one shared relative-path buffer. | No: ISO C has no directory API |
| `gunzip` | Hand-written inflate (stored / fixed / dynamic blocks; 9-bit lookup tables with a canonical slow path for longer codes), gzip header and trailer, table-driven CRC-32 as in `fileio`. | No: ISO C has no compression |
| `ui-window` | GUI **tier 3** everywhere: Win32 `STATIC` + `BUTTON` (Windows), AppKit via the Objective-C runtime's C API (macOS), Xlib child windows (Linux). | No GUI in ISO C |
| `ui-list` | Tier 3: Win32 `LISTBOX` filled with `LB_ADDSTRING` (redraw off, `LB_INITSTORAGE`) on Windows; `NSTableView` with a data-source class built at run time (`objc_allocateClassPair`) on macOS. **Not on Linux**: Xlib has no list control, Xt/Athena/Motif are separate libraries, and a hand-made list widget is not allowed. | No GUI in ISO C |

GUI tier per OS: Windows 3 (Win32), macOS 3 (AppKit through the Objective-C runtime, no Objective-C compiler
involved), Linux 3 for `ui-window` (Xlib) and unsupported for `ui-list`.

Notes on the GUI code:

* **Win32**: console subsystem (stdout must work), wide-character (`W`) APIs throughout, texts converted to UTF-8
  for printing. "Painted" = `ShowWindow` + `UpdateWindow` (synchronous `WM_PAINT`), then the queued child paints are
  pumped with `PeekMessage`. Closing destroys the window and runs the loop until `WM_QUIT`.
* **macOS**: `objc_msgSend` has to be cast to the exact function type of every call on arm64 (it is not a real
  variadic function). `NSRect` is passed as a plain struct of four doubles. Painted = `[window display]` +
  `displayIfNeeded`, then pending events are handled. The list texts are read back through the table's own
  `preparedCellAtColumn:row:` cells, not from the program's array.
* **Xlib** has no widgets: the label and the button are child windows that keep their text in their `WM_NAME`
  property and draw it with the server's default font on `Expose`. The program waits for the first `Expose` of all
  three windows and reads the texts back with `XFetchName`.
* On a busy Windows desktop `LB_ADDSTRING` can cost far more than usual (each insertion raises a WinEvent and goes
  through win32k; with other GUI programs running, 100,000 insertions took from under a second to over 20 s of CPU
  on the test machine), so `ui-list` timings on Windows are sensitive to what else runs on the desktop.

## App tasks

ISO C has no regex, hash map, JSON, sockets, directory API, SHA-256, HTTP client or GUI, so every app uses the
operating system's API or hand-written code, all in one file per task.

| Task | How | Notes |
|------|-----|-------|
| `invoice` | Unquoted CSV row splitter over the whole file; string spans into the buffer, an FNV-1a open-addressing table (span → index); customers sorted by id with `qsort`, lines ordered by a counting sort on the customer's rank; output formatted by hand into one buffer, one `fwrite`. | int64 cents |
| `sensor-decode` | 64 KiB `fread` window with a carry of the incomplete record; table-driven CRC-32 as in `fileio`; fixed-point output with `%0*` `PRId64`. | |
| `log-analyzer` | **No regex in ISO C**, so a hand-written left-to-right parser that accepts exactly what the spec's expression accepts (checked against the expected output, including the malformed lines). 1 MiB streaming buffer, interned keys in a hash table, `qsort`. | the parser stands in for the regex |
| `spreadsheet` | `(col,row)` → cell hash table; tokenizer + recursive descent into a node array (refs resolved and ranges expanded at parse time, which also gives the dependency lists); Kahn's algorithm with an explicit queue (no recursion over cells); `%.10g`. | `-lm` on Linux |
| `backup-sync` | OS directory API as in `fswalk` (`FindFirstFileExW` + `_wfopen` + `CreateDirectoryW` on Windows; `opendir`/`readdir`/`lstat`/`mkdir` on POSIX); hand-written SHA-256 (FIPS 180-4); `strcmp` sort = ordinal UTF-8 order; one merge pass. | |
| `chat-server` | OS sockets; one thread and one `poll()` loop (`WSAPoll` on Windows) over non-blocking sockets, per-client input/output buffers. QUIT queues BYE and closes once it is sent; SHUTDOWN flushes its BYE blocking and closes everything. | `WSAPoll` makes this slow on Windows (see below) |
| `orders-api` | OS sockets, single-threaded blocking `accept` loop (one request per connection, 5 s receive timeout); hand-written JSON parser keeping each number's raw text (so `2.0`/`2e0` are rejected as integers); orders in an array by id, customers in a hash table with ascending id arrays; journal via `fopen("ab")` + `fflush` per change, replayed at start-up. | |
| `biz-web` | Same server loop and JSON parser; customers sorted by id (`bsearch`); pages built by appending to a buffer with HTML escaping of `& < > " '`; form/query decoding by hand (last key wins). | |
| `photo-edit` | Integer maths (brightness + contrast in one pass, separable 5×5 blur into an int32 buffer, crop); shown with GUI tier 3 as in `ui-window`: a Win32 DIB section blitted in `WM_PAINT`, an AppKit `NSBitmapImageRep` in an `NSImageView`, an Xlib `XImage` drawn on `Expose`. The pixel is read back from that image object. | |
| `biz-desktop` | Tier 3 as `ui-list`: Win32 LISTBOX + EDITs (`ES_AUTOHSCROLL`) + check box + multi-line EDIT (`\n` ↔ `\r\n`); AppKit `NSTableView` (run-time data source) + `NSTextField`s + `NSTextView`. Customer A through the platform SDK's HTTP client (WinHTTP with no proxy; `NSURLSession` with a C block and a dispatch semaphore), customer B with hand-written HTTP/1.1 over sockets. | **Not on Linux** (no list control in Xlib, as `ui-list`) |

* **`BENCH_HOLD_MS`** (screenshots only): every GUI program (`ui-window`, `ui-list`, `photo-edit`, `biz-desktop`)
  keeps its window up that many milliseconds after printing, with the toolkit's loop running: a Win32 thread timer
  (`SetTimer(NULL, ...)`; the loop matches the timer's id, because other components may post thread timers of their
  own), an `NSDate` deadline for `nextEventMatchingMask:untilDate:`, or `select()` on the X connection with redraws on
  `Expose`. Unset or empty changes nothing.
* `chat-server` on Windows: the `WSAPoll` loop delivers about 120k messages/s at the default size, against about
  1.2M/s for the same code with `poll()` on Linux and about 2M/s for the thread-per-connection C++ version on Windows.

## Third-party variants

The `src/` rows use the C library and the OS API only. These variants use one common library per
need group (the pick list is `docs/superpowers/specs/2026-12-10-third-party-picks.md`); each has its
own `src-<variant>/` folder with only the tasks that library changes, and everything else in a file
(JSON parsers, hash tables, money code, the stdlib GUI) is the stdlib row's code.

| Variant | Library | Tasks | Why this one |
|---|---|---|---|
| `web-libmicrohttpd` | GNU libmicrohttpd 1.0.11 | `http`, `biz-web`, `orders-api` | The GNU embedded HTTP server, in every major distro; the permissive alternatives (CivetWeb, H2O) are no longer released |
| `gui-gtk4` | GTK 4 (system package: MSYS2 4.24.2, Homebrew 4.24.2, Ubuntu 4.14.5) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | The standard Linux C toolkit; no permissive C toolkit is more common |
| `data-cjson-pcre2` | cJSON 1.7.19 ⚠ + PCRE2 10.49 | `json`, `log-analyzer` | cJSON is the most-starred C JSON library; PCRE2 is the standard C regex library. ⚠ cJSON's last release (2025-09-09) is over a year old |
| `net-libcurl` | libcurl (Windows: curl-for-win 8.24.0; macOS: the SDK's 8.7.1; Ubuntu: 8.5.0) | `biz-desktop` | The universal C HTTP client |
| `image-libvips` | libvips 8.19.0 (Ubuntu: 8.15.1) | `image`, `photo-edit` | The C library under sharp, pyvips and ruby-vips; stb cannot write PPM |

There is no regex in ISO C, so `log-analyzer` is the one task where the library replaces a
hand-written parser with the spec's expression itself.

**Install.** `sh languages/c/deps/install.sh` (Git Bash on Windows) puts the pinned libraries into
`build/deps/c/<os>/`, checked against SHA-256 values in the script: cJSON's two source files
(compiled into each `json` build), PCRE2 as a static library with JIT (CMake on Windows, `configure`
elsewhere), libmicrohttpd as a shared library without TLS (LGPL, so linked dynamically; built from
the release tarball on all three OSes, so Ubuntu also runs 1.0.11), and on Windows only the
official curl-for-win zip and libvips' `vips-dev-x64-all-8.19.0.zip`. The rest are system packages
from the approved list: GTK 4 (`mingw-w64-ucrt-x86_64-gtk4` + `pkgconf` in MSYS2 UCRT64,
`brew install gtk4 pkgconf`, `apt install libgtk-4-dev`), libcurl (`apt install
libcurl4-openssl-dev`; the macOS SDK has its own) and libvips (`brew install vips`, `apt install
libvips-dev`). The Windows `web-libmicrohttpd`, `net-libcurl` and `image-libvips` builds copy their
DLLs next to the `.exe` (counted in the artifact): curl-for-win's DLL carries its own LibreSSL, zlib-ng, brotli,
zstd, nghttp2/3, ngtcp2, libssh2 and libpsl, and libvips-42.dll loads 48 DLLs, all listed in
`third_party`. The GTK rows link the system GTK, which is not counted in the artifact.

**What behaves differently.**

* `web-libmicrohttpd` runs the daemon in external polling mode, driven by `MHD_run_wait` from
  `main()`: one thread, one request at a time, like the stdlib row. `MHD_PostProcessor` decodes the
  `biz-web` forms; JSON stays the hand-written parser (it keeps each number's raw text for
  `orders-api`'s integer checks).
* `gui-gtk4` runs on all three OSes, including the Linux `ui-list` and `biz-desktop` rows that the
  stdlib Xlib code cannot cover (Xlib has no list control). Painted = the first after-paint signal of
  the window's `GdkFrameClock`; the program runs the GLib main context itself. `ui-list` and
  `biz-desktop` use `GtkListView` over a `GtkStringList` (row widgets are recycled), `photo-edit` a
  `GdkMemoryTexture` in a `GtkPicture`, with the pixel read back through `GdkTextureDownloader`.
  GTK has no HTTP client, so both `biz-desktop` customers use hand-written HTTP/1.1 over GIO's
  `GSocketClient`. On Windows each GTK task takes 1.5 to 2.4 s wall and about 2.7 s of CPU at the default
  size (GTK starts worker threads), against 0.15 to 1 s for the Win32 row.
* `data-cjson-pcre2`: `cJSON_ParseWithLength` builds the tree and `cJSON_PrintUnformatted` writes
  the output; PCRE2 compiles the spec's expression with JIT. C still has no hash table, so the
  counting tables are the stdlib row's.
* `net-libcurl` sends customer A through libcurl's easy interface (one connection per request, no
  proxy); customer B stays hand-written HTTP/1.1 over sockets, as the spec asks. The GUI half is the
  stdlib row's, so it has no Linux row (`gui-gtk4` covers Linux).
* `image-libvips` loads and saves with `ppmload` / `ppmsave` (with `keep=NONE`, so no metadata
  header lines are written). `photo-edit` does every step in libvips: brightness and contrast as one
  `vips_maplut` table, the 5×5 `[1 4 6 4 1]` blur with `vips_conv` (`precision=INTEGER`,
  `scale=256`, the vector path switched off with `vips_vector_set_enabled(FALSE)`, because the SIMD
  path rounds differently), and `vips_extract_area` for the crop. `image` uses `vips_conv` for the
  3×3 sums on an int image. Its grayscale and the `/ 9` stay hand-written, because libvips' colour
  conversions are floating point. `vips_concurrency_set(1)` keeps both tasks single-threaded. The
  Windows "web" builds of libvips have no PPM loader, so the variant uses the "all" build.
