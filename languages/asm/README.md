# x86-64 Assembly (NASM)

Hand-written x86-64 assembly in NASM syntax, one source per task in `src/{task}.asm`, plus a
small shared macro file `src/abi.inc`.

## Toolchain

| Variant | Default | Platform | Build |
|---------|---------|----------|-------|
| `nasm-win64` | yes | Windows x86-64 | `nasm -f win64 -I src/ -o t.obj t.asm` then `gcc -o t.exe t.obj -lws2_32 -luser32 -lshell32 -lgdi32 -lwinhttp` |
| `nasm-elf64` | yes | Linux x86-64 | `nasm -f elf64 -I src/ -o t.o t.asm` then `gcc -o t t.o -lm` |

`-lgdi32` (`photo-edit`'s DIB section, `biz-desktop`'s font), `-lwinhttp` (`biz-desktop`) and `-lm`
(`spreadsheet`'s `pow`/`floor`) are only used by those tasks; an unused import library or `libm` adds nothing
to the other executables.

Tested with **NASM 3.01/3.02** and **gcc 16.2 (WinLibs, UCRT)** on Windows 11, and the elf64
objects linked with **gcc 13.3 (Ubuntu 24.04, WSL2)**; every implemented task passes at both sizes on both
(Linux `http` checked by hand with curl; the GUI tasks on Windows 11 and on WSLg's X server).

Install:

* Windows: `scoop install nasm mingw-winlibs` (or `winget install NASM.NASM` plus a MinGW-w64 gcc)
* Linux: `sudo apt install nasm gcc`
* macOS: not supported (see below)

## Design notes

* **No standard library.** Assembly has none, so - like most real assembly programs - the
  programs call the **C runtime** for I/O and memory: `printf`, `puts`, `fopen/fread/fwrite/
  fclose`, `malloc/calloc/realloc/free`, `atoll`. Everything computational is assembly: sieve,
  LCG, matrix multiply (scalar SSE2), quicksort (`qsort` is *not* used), the hash table and
  FNV-1a hash, CRC-32 table and loop, PPM parsing, grayscale and blur. gcc is used only as the
  linker, so its start-up code calls `main`.
* **One source, two ABIs.** `abi.inc` maps `ARG1..ARG4` to `rcx/rdx/r8/r9` (Microsoft x64) or
  `rdi/rsi/rdx/rcx` (System V), wraps calls (`CCALL`: PLT calls on ELF so the code is
  position-independent and links as a PIE), and provides `FUNC_BEGIN`/`FUNC_END`, which save
  every register either ABI considers callee-saved, reserve the 32-byte Windows shadow space
  and keep the stack 16-byte aligned. Values that must survive a C call live in
  `rbx, r12-r15`, which are callee-saved in both ABIs. printf of a `double` differs per ABI
  (`PRINT_F64`). The `.rdata`/`.rodata` section name is also abstracted.
* **Algorithms** follow the specs. Choices an assembly programmer would make: `x mod (2^31-1)`
  for the LCG uses the Mersenne fold `(p & M) + (p >> 31)` instead of `div`; divisions by
  1000 and 9 are multiplications by fixed-point reciprocals (what a C compiler emits);
  `wordfreq` selects the top 10 with a bounded insertion sort instead of sorting every distinct
  word (same output); the `sort` task is a median-of-three quicksort with insertion sort for
  small partitions, as the spec requires a quicksort/heapsort/merge sort when no library sort
  exists.
* **Readability.** Each function starts with a register-allocation table; each block says
  what it computes.
* **`http`** is a blocking accept loop over the C runtime's BSD socket API (Winsock 2 on
  Windows, hence `-lws2_32` in the Windows link step; unused import libraries add nothing to
  the other tasks' executables). The request line is parsed, the JSON body and all numbers are
  formatted in assembly (no `sprintf`), and headers + body go out in a single `send()`.
  Differences between the two socket APIs (`WSAStartup`, `closesocket` vs `close`, 64-bit
  `SOCKET` vs `int`, `MSG_NOSIGNAL`, `SO_REUSEADDR`) are handled with `%ifidn` blocks at the top
  of `http.asm`. One connection is served at a time.
* **macOS is unsupported**: Apple Silicon Macs are arm64, and x86-64 macOS would need a third
  object format (Mach-O, `-f macho64`) with underscore-prefixed C symbols. The code could be
  adapted in `abi.inc`, but it is out of scope for this version.
* `src/abi.inc` is shared by every task but is not a task source; the harness's code-size
  statistics spread its ~140 lines evenly over the implemented tasks (and credit its imports
  to every task, so symbols only some tasks use are declared in those task files). Besides
  the ABI macros it has `LOAD_STDERR`
  (UCRT has no exported `stderr` variable, glibc's is reached through the GOT), used by the
  `die` helpers of the newer tasks to print an error and exit 1.
* **Local helpers and the Windows shadow space.** A local subroutine (`call .label` from a
  `FUNC_BEGIN` body) that itself calls the C runtime must reserve 32 bytes of shadow space
  again (`sub rsp, 40`), because a Windows callee may store its register arguments there -
  right on top of the helper's return address otherwise.

## Desktop and GUI tasks (9-14)

| Task | How | Notes |
|------|-----|-------|
| `json` | Hand-written RFC 8259 recursive-descent parser (all escapes, `\uXXXX` incl. surrogate pairs, number grammar), streaming style: no tree is built; each value is parsed with a context number (root, records array, record, score, tag, ...) from a `(parent, key) -> child` table, and unknown keys are parsed and ignored. Strings are decoded in place behind the read pointer. Output via `fputs`/`fwrite`/`fprintf("%.17g")`. | C runtime: `strtod` converts a number once the grammar has been checked; hash table and merge sort written here |
| `csv` | RFC 4180 state machine decoding fields in place (quotes, `""`, CR/LF inside quotes); exact cents; hash table for categories/customers; insertion sort for the categories. | |
| `fswalk` | OS directory API (as the spec allows): `FindFirstFileW`/`FindNextFileW` with the root from `CommandLineToArgvW` on Windows (the C runtime's `argv` is ANSI), `opendir`/`readdir` + `lstat` on Linux. UTF-16 names are converted to UTF-8 by hand. | Extensions are lower-cased for ASCII letters only (the data's extensions are ASCII) |
| `gunzip` | gzip header, **inflate written in assembly** (stored, fixed and dynamic Huffman blocks; one lookup table per code indexed by the next `maxlen` bits; matches copied with `rep movsb`, which repeats overlapping bytes exactly as deflate needs), CRC-32 + LF count over the output, trailer check. Truncated or corrupt input fails with a message. | About 450 lines of the file are inflate |
| `ui-window` | GUI **tier 3**. Windows: Win32 `user32` (`DefWindowProcA` as the class's window procedure, a `STATIC` label, a `BUTTON`, `ShowWindow` + `UpdateWindow`, texts read back with `GetWindowTextA`). Linux: **Xlib**, loaded with `dlopen`/`dlsym` so the link step stays the same as for every other task and no X11 development files are needed (glibc 2.34+ has `dlopen` in libc). Xlib has no widgets: label and button are child windows whose text is their `WM_NAME` on the X server, drawn on `Expose` and read back with `XFetchName`; the program waits for the first `Expose` of all three windows. | Windows + Linux |
| `ui-list` | GUI **tier 3**, Windows only: Win32 `LISTBOX` (no `LBS_SORT`), `WM_SETREDRAW` off, `LB_INITSTORAGE`, `LB_ADDSTRING` per line, `LB_SETCURSEL(N/2)` (selects and scrolls into view), read back with `LB_GETCOUNT`/`LB_GETTEXT`/`LB_GETCURSEL`. **Not on Linux**: Xlib has no list control, and a hand-drawn list would be the custom widget the task rules out. | Inserting 100,000 strings into a Win32 list box is slow (tens of seconds of CPU on the test machine; the C implementation's `LB_ADDSTRING` loop shows the same) |

GUI tier per OS: Windows 3 (Win32), Linux 3 for `ui-window` (Xlib) and unsupported for `ui-list`, macOS
unsupported like every task (see above).

## App tasks

Every app is one `.asm` file for both ABIs (except the Windows-only `biz-desktop`), with the C runtime for
I/O, memory, sockets and a few maths/format functions; parsers, data structures and output are assembly.

| Task | How | Notes |
|------|-----|-------|
| `invoice` | Customer ids index a direct table (no sort needed), SKUs an FNV-1a hash table; exact integer cents; all output formatted in assembly. | |
| `sensor-decode` | 64 KiB `fread` window with a carry of the incomplete record; CRC-16 table, the scan rule, statistics and fixed-point formatting in assembly. | |
| `log-analyzer` | **No regex engine**: a hand-written left-to-right parser (macros per token kind) that accepts exactly what the spec's expression accepts, as in C. Keys interned in FNV-1a tables, per-URL times heapsorted for p95, top lists by a bounded insertion sort. | |
| `spreadsheet` | `(col,row)` → cell hash table (Fibonacci hashing); tokenizer + recursive-descent parser into a node array; Kahn's algorithm with an explicit queue; evaluation returns a double in `xmm0` plus an error code. | `strtod`, `pow`, `floor`, `qsort`, `printf("%.10g")` from the C runtime (`-lm` on Linux) |
| `backup-sync` | OS directory API as in `fswalk` (`FindFirstFileW` + `_wfopen` + `CreateDirectoryW` on Windows, `opendir`/`readdir`/`lstat`/`mkdir` on Linux); **SHA-256 written in assembly** (the eight working variables in `r8d`-`r15d`); records sorted with `qsort` + `strcmp` (ordinal UTF-8); one merge pass. | |
| `chat-server` | One thread, one `poll()` loop over non-blocking sockets (`WSAPoll` on Windows), per-client input/output buffers, as in C. | `WSAPoll` is slow on Windows (about 120k messages/s against about 1M/s on Linux) |
| `orders-api` | The `http` task's blocking accept loop (one request per connection, 5 s receive timeout); hand-written request reader (`Content-Length` found case-insensitively) and **RFC 8259 JSON parser into an index-linked node tree** (all escapes, surrogate pairs, UTF-8 validation, integers vs. `2.0`/`2e0`, the last of a repeated key wins); orders in an array by id, customers in a hash table with ascending id lists; journal via `fopen("ab")` + `fwrite` + `fflush` per change, replayed at start-up. | Checked against the Python reference on 75 edge-case requests (identical responses and journal) |
| `biz-web` | Same server loop and JSON parser; records in an array by id (the strings point into the decoded file; a save copies them); query/form decoding by hand (last key wins); pages appended to a buffer with HTML escaping of `& < > " '`; validation counts code points as non-continuation bytes. | |
| `photo-edit` | Integer image maths (256-entry LUT for brightness + contrast, separable `[1 4 6 4 1]` blur with clamped rows, crop). Shown with GUI tier 3 as in `ui-window`: a Win32 DIB section in an `SS_BITMAP` `STATIC` control, an Xlib `XImage` drawn on `Expose` (Xlib via `dlopen`, TrueColor 24/32-bit visuals only); the centre pixel is read back from the DIB bits / `XGetPixel`. | |
| `biz-desktop` | GUI tier 3, **Windows only**: Win32 `LISTBOX` + `EDIT`s + check box + multi-line `EDIT` (`\n` ↔ `\r\n`) through the `W` functions (UTF-8 ↔ UTF-16 with `MultiByteToWideChar`/`WideCharToMultiByte`). The list and customer A go through **WinHTTP**, the Windows SDK's HTTP client API; customer B through hand-written HTTP/1.1 over Winsock. `orders-api`'s JSON parser and a hand-written serializer. | **Not on Linux**: Xlib has no list control, text field or check box, as in `ui-list` |

* **`BENCH_HOLD_MS`** (screenshots only): every GUI program (`ui-window`, `ui-list`, `photo-edit`,
  `biz-desktop`) keeps its window up that many milliseconds after printing (and `fflush`), with the event loop
  running: on Windows a thread timer (`SetTimer(NULL, ...)`) ends a `GetMessage` loop when *its* id arrives; on
  Linux a `poll()` on the X connection until a `clock_gettime` deadline, redrawing on `Expose`. Unset or empty
  changes nothing.
* Shared code is copied, not included: `orders-api`, `biz-web` and `biz-desktop` carry the same JSON parser,
  buffer helpers and (the two servers) request reader, so each task stays one self-contained source.
