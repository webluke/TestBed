# Fortran

Modern free-form Fortran (2008/2018 features: `iso_fortran_env` kinds, `newunit=`, stream I/O,
`move_alloc`, deferred-length characters), one program per task in `src/{task}.f90`.

## Toolchain

| Variant | Default | Platforms | Build |
|---------|---------|-----------|-------|
| `gfortran` | yes | Windows, Linux, macOS | `gfortran -O2 -cpp -D<OS> -o {task} {task}.f90 <libs>` |
| `ifx` | no | Linux x86-64 | `ifx -O2 -fpp -DBENCH_LINUX -static-intel -o {task} {task}.f90 <libs>` (Intel oneAPI; unverified) |

The build preprocesses every source (`-cpp`) and defines one OS macro: `BENCH_WINDOWS`,
`BENCH_LINUX` or `BENCH_MACOS`. gfortran's preprocessor predefines **no** OS macros (no
`_WIN32`, `__linux__` or `__APPLE__`), so lang.json passes them. Libraries: on Windows every
program links `-lws2_32 -luser32 -lgdi32` (Winsock and Win32); on Linux the X11 programs
(`ui-*`, `photo-edit`) link `-lX11` (a small `sh -c` wrapper in lang.json adds it by task name);
on macOS nothing extra, because AppKit and the Objective-C runtime are loaded with `dlopen`.
The OS programs define a few modules (`strutil`, `json`, `netio`, ...), so gfortran writes
`.mod` files to the current directory; the harness builds in each task's own output folder.

Tested with **GNU Fortran 16.2.0** (WinLibs, MinGW-w64 UCRT) on Windows 11 x64, GNU Fortran 13.3
(Ubuntu 24.04, WSL2 with WSLg for X11) and GNU Fortran 16.2.0 (Homebrew GCC) on macOS arm64.

Install:

* Windows: `scoop install mingw-winlibs` (or `winget install BrechtSanders.WinLibs.POSIX.UCRT`), or MSYS2 `pacman -S mingw-w64-ucrt-x86_64-gcc-fortran`
* macOS: `brew install gcc` (provides `gfortran`)
* Linux: `sudo apt install gfortran`

On Windows the executables link the gfortran runtime DLLs dynamically, so the compiler's `bin`
folder must be on `PATH` when they run (the harness adds it from `config/local.json`).

## Design notes

* **What the standard library lacks.** Fortran has no sort, no hash map, no growable list and no
  networking. The implementations show that cost in code size:
  * `sort`: a hand-written quicksort (median-of-three, Hoare partitioning, recurse into the
    smaller side, insertion sort below 16 elements) on a plain allocatable array.
  * `wordfreq`: a hand-written open-addressing hash table (parallel arrays, FNV-1a, linear
    probing, doubling at 50% load). The top 10 are found with a bounded insertion sort, which
    gives exactly the first 10 entries of the full "count desc, word asc" ordering.
  * `http` and the other OS tasks: see "Calling the operating system" below.
* **Arrays are column-major.** `matmul` fills `a(row, col)` in row-major *order* as required
  but multiplies in j-k-i loop order so the inner loop walks contiguous columns. The `MATMUL`
  intrinsic is deliberately not used (the task asks for an explicit triple loop).
  `image` stores pixels as `img(x, y)` so the memory layout equals the file's row-major order.
* **No unsigned integers.** The CRC-32 lives in an `int64` (only the low 32 bits used); bytes
  are `int8` and widened with `iand(int(b), 255)`; FNV-1a is masked to 32 bits after every step
  because signed overflow is not allowed in standard Fortran.
* **Binary I/O** uses `access='stream', form='unformatted'`. A stream read cannot report a
  short read, so `fileio` takes the size from `INQUIRE` and reads exact chunk sizes.
* **Errors** in the newer tasks (bad JSON, a broken gzip stream, ...) print a message to
  `error_unit` and `stop 1`.
* **Output** uses explicit formats (`'(a,i0)'`, `'(a,f0.6)'`); list-directed `print *` would add
  a leading blank. The `Z` edit descriptor prints upper-case hex, so `fileio` lower-cases it.

## Calling the operating system

Standard Fortran has no sockets, no directory listing and no GUI. Its C interoperability
(`ISO_C_BINDING` and `bind(C)` interfaces, part of the language since Fortran 2003) is the
language's built-in FFI, and the benchmark counts calling the OS's own libraries through it as
first-party (the same rule as Python `ctypes`, PHP FFI or SBCL `sb-alien`; see the `ui-window`
task, tier 3). So the OS tasks declare `bind(C)` interfaces to:

* **Sockets**: Winsock (`WSAStartup`, `socket`, `bind`, `listen`, `accept`, `recv`, `send`,
  `closesocket`, `WSAPoll`) on Windows, BSD sockets (`poll`, `close`, `setsockopt`, `signal` to
  ignore `SIGPIPE`) on Linux and macOS. The `sockaddr_in` is built by hand (with `sin_len` on
  macOS) and `pollfd` is a `bind(C)` derived type.
* **Files and directories**: `FindFirstFileW`/`FindNextFileW`, `CreateFileW`/`ReadFile`/
  `WriteFile` and `CreateDirectoryW` on Windows, with UTF-8 <-> UTF-16 conversion written by
  hand, because gfortran's `OPEN` there passes names through the ANSI code page and mangles
  non-ASCII names. `opendir`/`readdir`/`closedir`/`mkdir` on Linux and macOS (the `dirent`
  offsets of `d_type` and `d_name` differ per OS; `DT_UNKNOWN` falls back to `INQUIRE`).
* **GUI**: Win32 (`user32`/`gdi32`) on Windows, AppKit on macOS through the Objective-C runtime
  (`dlopen` + `objc_msgSend` cast to typed procedure pointers with `c_f_procpointer`), Xlib on
  Linux.

GUI tier: 3 (raw OS windowing API) on every OS: Win32 on Windows, AppKit via the Objective-C
runtime on macOS, Xlib on Linux. Xlib has no widgets, so the tasks that need a list control or
a form (`ui-list`, `biz-desktop`) are unsupported on Linux; `ui-window` draws its label and
button by hand there and `photo-edit` uses an `XImage`. Every GUI program honours
`BENCH_HOLD_MS` (screenshots only): Win32 timer + message loop, AppKit
`nextEventMatchingMask:untilDate:`, Xlib `poll` on the connection.

Each program is one self-contained file; the shared pieces (strings and UTF-8, JSON, sockets,
HTTP, files, Win32, Objective-C, Xlib) are repeated in the files that need them, selected with
`#if defined(BENCH_...)`.

## Desktop and GUI tasks (9-14)

Fortran's standard library has no JSON, CSV or compression, so the data tasks are written from
scratch (which is what the code-size numbers show).

| Task | How | Standard-library facilities |
|------|-----|-----------------------------|
| `json` | Complete RFC 8259 recursive-descent parser building a DOM in parallel node arrays (kind, first child, next sibling, key, string, number); strings decoded into one UTF-8 pool (`\uXXXX`, surrogate pairs -> one code point, an unpaired surrogate -> U+FFFD); numbers checked against the grammar and converted with the exact fast path (<= 15 digits, 10^+-22) or an internal `READ`; hash table for tags/cities; merge sort; a small serializer (`es24.16e3` for non-integers, 17 significant digits). | stream I/O, internal `READ`/`WRITE`, `move_alloc` |
| `csv` | RFC 4180 state machine that decodes each field in place (a write cursor trails the read cursor, quotes removed, `""` -> `"`), so fields are plain substrings; exact integer cents; hash table for categories/customers; insertion sort for the dozen categories. | stream I/O |
| `fswalk` | `FindFirstFileW` (Windows) or `opendir`/`readdir` (POSIX) through `bind(C)`, an explicit stack of directories, sizes from the find data or `INQUIRE`. | `bind(C)`, `INQUIRE` |
| `gunzip` | gzip header, hand-written inflate (stored / fixed / dynamic Huffman blocks, one lookup table per code indexed by the next `maxlen` bits), table-driven CRC-32 and LF count, trailer check; truncated or corrupt input stops with a message. | stream I/O, `ishft`/`iand`/`ieor` bit intrinsics |
| `ui-window` | Win32 window with STATIC and BUTTON controls (window procedure = `DefWindowProcW`); AppKit `NSWindow` with an `NSTextField` label and an `NSButton`; Xlib window with the label and button drawn by hand. | `bind(C)` |
| `ui-list` | Win32 `LISTBOX` (`LB_INITSTORAGE`, redraw off while filling); AppKit `NSTableView` bound to an `NSArrayController`. **Linux: unsupported** (Xlib has no list control). | `bind(C)` |

Notes:

* The data tasks keep their helper types and procedures inside the program (`contains`), like
  `wordfreq` does; the OS tasks use modules (see the toolchain notes).
* `character` comparison with `<` blank-pads the shorter operand, which is not byte order for
  arbitrary UTF-8 keys, so `json` and `csv` compare strings with an explicit byte loop.

## App tasks

The batch apps are written from scratch in standard Fortran; the apps that need sockets, a GUI
or directory listing call the OS through `bind(C)` (see "Calling the operating system"). The HTTP
servers are single-threaded and serve one request at a time (`accept`, read the head and
`Content-Length` bytes of body, answer with `Connection: close`, close), which the specs allow;
`chat-server` is one `poll`/`WSAPoll` loop.

| Task | How | Standard-library facilities |
|------|-----|-----------------------------|
| `biz-desktop` | Win32 `LISTBOX`, `STATIC`, `EDIT` (multi-line notes with LF <-> CRLF), auto check box and Save `BUTTON`; AppKit `NSTableView` bound to an `NSArrayController`, `NSTextField`s, an `NSTextView` in a scroll view, `NSButton` check box. Fortran has no HTTP client, so all four requests are hand-written HTTP/1.1 (`Connection: close`) on OS sockets; hand-written JSON parser and serializer. **Linux: unsupported** (Xlib has no list, edit or check-box controls). | `bind(C)` |
| `biz-web` | Socket server with a hand-written HTTP/1.1 reader; customers parsed at start-up by the hand-written JSON parser into an array indexed by id; form and query decoding (`+`, `%XX`, invalid UTF-8 -> U+FFFD, the last repeated key wins); HTML built in a growable buffer. | `bind(C)` |
| `orders-api` | Socket server; hand-written strict JSON parser (flat node table) and serializer; orders in arrays indexed by id, each linked to the previous order of the same customer; customer ids kept sorted for a binary search; the journal appended and `FLUSH`ed per change, replayed at start-up (a last line without a newline is ignored). | `bind(C)`, stream I/O |
| `chat-server` | One `poll`/`WSAPoll` loop over the listening socket and all clients, a per-client line buffer, blocking sends. | `bind(C)` |
| `photo-edit` | Integer brightness, contrast and 5x5 Gaussian blur in plain Fortran; shown with a Win32 DIB section in a `SS_BITMAP` STATIC control, an AppKit `NSBitmapImageRep` in an `NSImageView`, or an Xlib `XImage`; the centre pixel is read back from that image object. | `bind(C)`, stream I/O |
| `backup-sync` | Directory walk and `mkdir` through `bind(C)` (as `fswalk`), a hand-written SHA-256 (in `int64`, masked to 32 bits), merge sort of the relative paths, the files read and written with stream I/O (the Win32 file APIs on Windows, for non-ASCII names). | `bind(C)`, stream I/O |
| `invoice` | Each file in one stream read, fields as substrings; an FNV-1a open-addressing hash table for customer ids and SKUs; accepted lines grouped per customer by a stable counting sort, customers ordered by a byte-wise merge sort; int64 money (integer division = floor for these non-negative values); output assembled in one buffer with hand-written integer formatting and written with one stream write. | stream I/O, `int64` |
| `log-analyzer` | 1 MiB stream blocks with the unfinished line carried over; a hand-written forward scanner for the spec's regex (no regex in Fortran); IPs, hours and URLs interned in a hash table; per-URL growable latency arrays (derived type with an allocatable component, `move_alloc`), merge sort for the nearest-rank p95. | stream I/O, `move_alloc` |
| `spreadsheet` | Tokenizer + recursive descent (`RECURSIVE` functions) into parallel node arrays; an int64-keyed hash table for cells; Kahn's algorithm with an explicit queue and a compressed users list; literals via an internal `READ`, `**` is libm `pow`, `IEEE_IS_FINITE` for `#NUM`; `%.10g` from an `ES17.9E3` write laid out by hand. | internal `READ`/`WRITE`, `ieee_arithmetic` |
| `sensor-decode` | 64 KiB stream reads into a character buffer with the tail moved to the front; `INDEX` jumps to the next sync byte, `ICHAR` gives 0..255; a table-driven CRC-16 with `IAND`/`IEOR`/`ISHFT`; int64 statistics. | stream I/O, bit intrinsics |

gfortran 16 accepts free-form lines longer than 132 characters, but gfortran 13 (Ubuntu 24.04)
rejects them (`-Werror=line-truncation` is its default), so keep lines within 132 columns.


## Third-party variants

The `src/` rows use standard Fortran and C interoperability only. Of the pick list
(`docs/superpowers/specs/2026-12-10-third-party-picks.md`), Fortran has one need group with a
maintained, common library: data. There is no maintained Fortran web framework, HTTP client or
image library, and the only regex library (fortran-regex) was last released in 2023. For the GUI
group, gtk-fortran (the GTK binding, maintained since 2011) was added on 2026-12-11 for the GUI/web
options score; it reuses GTK 4, which the C row already installs.

| Variant | Library | Tasks | Why this one |
|---|---|---|---|
| `data-jsonfortran-csvfortran` | json-fortran 9.3.1 + csv-fortran 4.0.1 | `json`, `invoice` | The most used Fortran JSON and CSV libraries (fpm registry; 385 and 123 stars) |
| `gui-gtk4` | gtk-fortran 4.9.1 + GTK 4 (system package) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | The Fortran GUI binding (289 stars, released 2026-11-25; GPL-3.0 with the GCC runtime library exception); GTK 4 is already approved for the C row |

`csv` is not claimed: csv-fortran reads a file line by line, splits each line on every comma and
only strips quotes around a whole cell. Quoted commas, doubled quotes and line breaks inside fields,
which the `csv` task's RFC 4180 input has, come out wrong. `invoice` qualifies: its spec guarantees
unquoted fields.

**Install.** `sh languages/fortran/deps/install.sh` (Git Bash on Windows) downloads fpm 0.14.0 (the
Fortran Package Manager, one prebuilt binary) and the json-fortran and csv-fortran release
tarballs into `build/deps/dl` (versions and SHA-256 pinned in the script). fpm builds each library
with the stdlib rows' gfortran (winlibs on Windows) and `-O2`, and the script copies the static
libraries and `.mod` files into `build/deps/fortran/<os>/{lib,include}`. The variant compiles each
task with `gfortran -O2 -I.../include ... -ljson-fortran -lcsv-fortran`, plus `-static` on Windows.
Nothing is installed system-wide.

`gui-gtk4` needs GTK 4 from the OS packages (MSYS2 UCRT64 on Windows, `brew install gtk4` on
macOS, `libgtk-4-dev` on Ubuntu), the same install as the C `gui-gtk4` row. gtk-fortran itself is
built by `languages/fortran/deps/gtk-fortran.sh`, which the variant's first build step runs with the
gfortran the harness resolved: it fetches the 4.9.1 release tarball (SHA-256 pinned), compiles the
core binding modules (interfaces only, no C code; not the optional `gtk-hl` layer) and writes the
`.mod` files and `libgtk-4-fortran.a` to `build/gtk-fortran/4.9.1/<os>`. It returns at once when
they are already built for that compiler version (`.mod` files belong to one gfortran version).
Each task then compiles with `gfortran -O2 -I.../include ... -lgtk-4-fortran $(pkg-config --libs gtk4)`.

**What behaves differently.**

* `gui-gtk4` is the C `gui-gtk4` row written in Fortran: the same widgets and the same paint signal
  (the first `after-paint` of the window's `GdkFrameClock`), with the list's factory callbacks and
  the paint handlers as `bind(c)` procedures passed with `c_funloc`. Strings go to GTK as
  `s // c_null_char` and come back through gtk-fortran's `c_f_string_copy_alloc`. `ui-list` splits
  the file in place into NUL-terminated lines and hands GTK an array of `c_loc` pointers. The
  `photo-edit` pixel maths and the `biz-desktop` flow, JSON parser and validation are the stdlib
  rows' code; `biz-desktop` sends its four hand-written HTTP/1.1 requests over a GIO `GSocketClient`
  (as the C GTK row does) instead of OS sockets. These GUI tasks also run on Linux, where the
  stdlib rows have no list or edit controls.
* `json` loads the file with `json_core%load` and walks the tree with `get_child` / `get_next`. The
  output is built as `json_value` objects and written with `json_core%print`. With its default
  character kind, json-fortran keeps `\uXXXX` escapes as text, so the variant decodes them to UTF-8
  itself after reading. The counting table and the sort are still hand-written: Fortran has no hash
  map or sort.
* `invoice` reads all five files with `csv_file%read` and takes columns with `get`, then runs the
  stdlib row's integer money code. csv-fortran stores every cell as its own string, which costs
  memory and time. At the default size (one run each, `run --no-save`), the variant takes 1.45 s
  and 385 MB on the Mac against the stdlib row's 0.42 s and 194 MB. On Windows it takes 7.4 s against
  0.48 s: csv-fortran's `read` of the 40 MB orders file alone takes 5.2 s there (it reads line by
  line with gfortran's formatted I/O), against 0.08 s to pull the columns out.
* `json` is also slower than the stdlib row, mostly on Windows: 1.67 s against 0.30 s (Mac: 0.85 s
  against 0.30 s).
