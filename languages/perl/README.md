# Perl

Tested with **Strawberry Perl 5.42.3** (`MSWin32-x64-multi-thread`, a native Windows build) on
Windows 11 x64, perl 5.34.1 (macOS 26, `/usr/bin/perl`) and perl 5.38.2 (Ubuntu 24.04). Any Perl
5.14+ should work; only core modules are used.

## Install

| OS | Command |
|----|---------|
| Windows | `winget install StrawberryPerl.StrawberryPerl` or `scoop install perl` |
| macOS | preinstalled as `/usr/bin/perl`, or `brew install perl` |
| Linux (Debian/Ubuntu) | preinstalled, or `sudo apt install perl` |

On Windows the harness looks for Strawberry Perl (`C:/Strawberry/perl/bin/perl.exe`) first, then
Scoop's perl, then `perl` on `PATH`, and only then Git for Windows' MSYS perl
(`C:/Program Files/Git/usr/bin/perl.exe`). The order matters: inside Git Bash `perl` on `PATH` is
the MSYS perl, a Cygwin-style runtime (`$^O` = `cygwin`) that behaves differently from native
Windows Perl (UTF-8 file names, POSIX emulation layer). Check which one was found with
`bench doctor --lang perl` (it prints `$^O`: `MSWin32` for Strawberry).

## Running

No build step: `perl src/<task>.pl <args>`.

## Design notes

* Every file uses `use strict; use warnings;`. Files are opened in `:raw` mode so no CRLF or
  encoding layer touches the bytes.
* Integers are 64-bit (IV/UV), so the LCG product (< 2^47), the prime sum and the CRC-32 are
  exact. `use integer` is deliberately avoided: it would make `>>` and `^` signed.
* `primes`: the flags are one byte string; multiples are cleared with 4-argument
  `substr($s, $j, 1, "\0")` (about 4x faster than lvalue `vec()`), looping over a lazy range; the
  final walk jumps between `"\1"` bytes with `index()`.
* `matmul`: arrays of array refs, `B` transposed first, i-j-k loop.
* `sort`: `sort { $a <=> $b }` (merge sort; perl recognises this comparator and compares in C).
* `wordfreq`: line by line, `lc($line) =~ /[a-z]+/g` into a hash; sort by count desc, then
  `cmp` (byte-wise, no locale).
* `fileio`: CRC-32 written in Perl over `unpack('C*', $chunk)`.
* `image`: gray image kept as one packed byte string per row (Perl scalars cost ~24+ bytes each),
  separable box blur with a 3-row window of horizontal sums, `int($x / 9)` for integer division.
* `http`: HTTP::Daemon is CPAN (libwww-perl), not core, so the server uses `IO::Socket::INET`
  (sequential, closes after each response).
* The `imports` pattern only counts modules (capitalised names), not pragmas like `strict`.
* `json`: parsed by a small hand-written recursive-descent parser driven by `\G` regexes (about
  70 lines), written with core `JSON::PP`'s encoder. `JSON::PP` (core since 5.14) was the first
  choice but cannot decode the 26 MB default input on the reference machine:
  - JSON::PP 4.18 (the version in perl 5.42) validates every non-ASCII byte in a string with
    `substr($text, $at - 1)`, which copies the whole rest of the input each time, so decoding is
    quadratic in the input size (2.9 MB of these records: 11 s; 26 MB: hours). JSON::PP 4.06
    (perl 5.34) does not have this.
  - Even with that sidestepped (pre-escaping non-ASCII as `\uXXXX`), decoding the 26 MB file
    crashed Strawberry Perl 5.42.3 in about half of the runs ("Attempt to free unreferenced
    scalar", "Modification of a read-only value attempted", segfault, or a bogus parse error),
    with JSON::PP 4.18 and 4.06 alike. The MSYS perl 5.42.3 never failed on the same input; the
    hand-written parser has not failed on Strawberry (12+ runs) and is about 6x faster than JSON::PP.
  `JSON::XS` / `Cpanel::JSON::XS` are CPAN modules, not core.
* `csv`: no CSV module in core (`Text::CSV` is CPAN), so a small RFC 4180 reader: the whole file
  is read as bytes and one anchored regex (`\G` with `/gc`) takes a field and its separator at a
  time (quoted field with `""` escapes, or a plain run without `,` `"` CR LF). Money in integer cents.
* `fswalk`: `opendir`/`readdir` + `lstat` (`-d _`, `-s _` reuse the stat buffer), explicit stack.
  **Linux and macOS only.** Native Windows perl implements `readdir`/`stat` with the ANSI
  ("A") code-page APIs: names outside the code page (e.g. `資料_40` on cp1252) come back as
  `??_40` and cannot be opened or stat'ed, and since 8.3 short names are disabled on most volumes
  there is no fallback. No core module enumerates directories with `FindFirstFileW` (`Win32` and
  `Win32API::File` have Unicode file functions but no directory listing; `Win32::API` and
  `Win32::LongPath` are CPAN). The MSYS/Cygwin perl handles UTF-8 names and passes this task.
* `gunzip`: `Compress::Raw::Zlib` (core since 5.10): gzip header parsed by hand, raw inflate
  (`-WindowBits => -MAX_WBITS`) in 1 MiB chunks, `-CRC32 => 1` for the verification CRC,
  `total_in()` locates the trailer.
* `ui-window`, `ui-list`: **unsupported** on every OS. Core Perl has no GUI toolkit (Tk,
  Win32::GUI, Gtk3, Prima are CPAN) and no FFI (Win32::API, FFI::Platypus, FFI::Raw are CPAN), so
  it cannot reach Win32, Xlib or AppKit either (GUI tier: none). `Win32::MsgBox` exists in core
  but is a blocking message box, not a window whose widgets can be built and read back.

## App tasks

Core modules only: `IO::Socket::INET`, `IO::Select`, `Digest::SHA`, `File::Copy`, `File::Path`,
`Encode`, `POSIX`, and `threads` on Windows.

| Task | Status | How |
|------|--------|-----|
| `biz-desktop`, `photo-edit` | **unsupported** | No GUI toolkit or FFI in core Perl (as `ui-window`). |
| `biz-web` | implemented | HTTP::Daemon/Plack/Mojolicious are CPAN, so HTTP/1.1 by hand on `IO::Socket::INET`, one connection at a time (as `http`). The customers file goes through the `\G` JSON parser of `json`; `Encode` decodes UTF-8 for the code-point count. |
| `orders-api` | implemented | Same server loop. The JSON parser keeps numbers as their text (blessed `Num`), so `2.0`/`2e0` are not integers, and booleans as `Bool`. The journal is appended with `syswrite` (unbuffered) before each reply. |
| `invoice` | implemented | `split` on `,`; integer money under `use integer` (64-bit IV division). |
| `log-analyzer` | implemented | The spec's regex in Perl's engine, anchored `\A...\z` with `/a`. |
| `spreadsheet` | implemented | `\G` tokenizer, recursive descent, errors as references to their text, Kahn's algorithm, `POSIX::floor`. |
| `chat-server` | implemented | Non-blocking sockets and an `IO::Select` loop with per-client input and output buffers. Native Windows perl builds `select()` on Winsock's `fd_set` with `FD_SETSIZE` 64, so one `select()` silently ignores every socket past the 64th. On Windows the same loop therefore runs in a pool of 16 ithreads (60 clients each); rooms and outboxes are `threads::shared` under one lock. Socket handles cloned into a new ithread do not work on Win32, so threads start before any socket exists and sockets travel as descriptor numbers (`open '+<&='`). One thread per connection would cost about 3 MB and 5 ms each. On Linux and macOS one loop does it all. |
| `backup-sync` | implemented, **Linux and macOS only** | `opendir`/`lstat` walk, `Digest::SHA->addfile`, `File::Copy`. Native Windows perl lists and opens files with the ANSI APIs, so non-ASCII names fail (as `fswalk`); the MSYS perl passes. |
| `sensor-decode` | implemented | `sysread` in 64 KiB chunks, `index()` to the next sync byte, table CRC-16 over `unpack('C*')`, `unpack` with `<` for the fields. The slowest of the three languages here: about 30 s for the 150 MB default input. |

Note on crashes: on the reference PC some logical CPUs are faulty, and unpinned Strawberry Perl
runs crashed there with errors such as "Bizarre copy of UNKNOWN". The harness pins measured
programs away from those CPUs. The `JSON::PP` crashes described under `json` may have had the
same cause.

## Third-party variants

The `src/` rows use core Perl only. These variants use one common CPAN distribution per need group
(the pick list is `docs/superpowers/specs/2026-12-10-third-party-picks.md`), each with its own
sources in `src-<variant>/` and only the tasks that library changes:

| Variant | Library | Tasks | Why this one |
|---|---|---|---|
| `data-xs` | Text::CSV_XS 1.65 | `csv`, `invoice` | The most used CSV parser (MetaCPAN river 369). `json` is not claimed: the pick, JSON::XS 4.06 (river 1,002), does not convert numbers exactly (below). `log-analyzer` is not claimed: Perl's own regex engine already is the library |
| `web-mojolicious` | Mojolicious 9.55 (no non-core dependencies) | `http`, `biz-web`, `orders-api` | The most used Perl web framework (river 1,306; Catalyst 711, Dancer2 204) |
| `web-dancer2` | Dancer2 2.3.0 on Plack 1.0057 (72 more distributions, Moo and Type::Tiny among them) | `http`, `biz-web`, `orders-api` | The third most used Perl web framework by river (after Mojolicious and Catalyst), a light Sinatra-style one; added 2026-12-11 for the GUI/web options score |
| `gui-prima` | Prima 1.78 | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | Maintained native-drawing toolkit for Win32 and X11 (Perl/Tk's last release was 2021) |
| `net-lwp` | libwww-perl 6.83 (LWP::UserAgent, 18 more distributions) + Prima 1.78 | `biz-desktop` (HTTP-client path only) | The HTTP client (river 7,111). It needs a GUI as well, so it carries Prima |
| `image-imager` | Imager 1.041 | `image` | The image library with a built-in PNM codec (river 121; GD has no PNM, Image::Magick needs a system ImageMagick). `photo-edit` is not claimed: core Perl has no photo-edit row (no GUI), and the display would need Prima |

None of these picks has a last release older than a year.

**Install.** Every distribution is pinned by its CPAN path in `third-party/dists.txt`, in
dependency order, and installed with `cpanm -L build/perl5 --notest` (self-contained: Strawberry
Perl's bundled copies of JSON::XS, Text::CSV_XS and LWP are not used). Linux and macOS:
`sh languages/perl/third-party/install.sh` (fetches App::cpanminus 1.7048 into `build/cpanm`).
Windows (Strawberry Perl, which has the C compiler for the XS modules): Strawberry's `cpanm -L
build/perl5 --notest` with the same list. The run lines add `-Mlib=build/perl5/lib/perl5`, so the
pinned copies load first; the stdlib rows never see them. Prima on Ubuntu needs `libx11-dev
libxft-dev libxrender-dev libfontconfig1-dev libfreetype-dev` (approved system packages), and on
macOS XQuartz: Prima draws through X11 there, so `DISPLAY` must point at XQuartz (its launchd
socket works).

**What behaves differently.**

* `data-xs`: Text::CSV_XS reads with `binary => 1` (quoted line breaks) and `decode_utf8 => 0`
  (fields stay bytes) through `bind_columns`; money stays in integer cents, as in the stdlib rows.
  `json` was built with JSON::XS and passed `check` on the small input, but failed at the default
  size: JSON::XS converts numbers with a fraction or exponent with its own parser, which is not
  correctly rounded (`9999e-2` becomes 99.99000000000001, `99.99` gives 99.99), so the score sort
  puts record 21863 before 19255. JSON::XS cannot return the number text, so the task is
  `unsupported` in this variant (with that reason) and JSON::XS is no longer installed for it.
* `web-mojolicious`: Mojolicious::Lite on Mojo::Server::Daemon bound to 127.0.0.1, one process
  with Mojo's event loop (no prefork; Windows has no fork). `orders-api` keeps the hand-written
  JSON parser, because Mojo::JSON cannot tell `2` from `2.0`.
* `web-dancer2`: Dancer2 routes compiled to a PSGI app and served by Plack's HTTP::Server::PSGI
  on 127.0.0.1: one process, one connection at a time, closed after each response (no prefork;
  Windows has no fork). Dancer2 answers HEAD on every GET route, so a `before`
  hook answers HEAD and paths with an empty segment or a trailing `/`, and an `after_error` hook
  replaces Dancer2's HTML 404 page with the spec's body. The default middleware is off (it would
  give the empty 303 an HTML body); Plack::Middleware::Head is wrapped by hand. `/shutdown` sets
  `psgix.harakiri.commit`, so the server leaves its accept loop after writing that response. A
  request with a method Dancer2 does not know (not GET/POST/PUT/PATCH/DELETE/OPTIONS/HEAD) gets
  Dancer2's own 405; the harness sends none. `orders-api` keeps the hand-written JSON parser for
  the same reason as Mojolicious (JSON::MaybeXS cannot tell `2` from `2.0`).
* `gui-prima`: Prima's own widgets (no native controls). `ui-list` is a Prima::ListBox given all
  items in one call (it measures every item's width, then draws only the visible rows).
  `photo-edit` keeps the integer maths in Perl and shows a Prima::Image painted 1:1, read back
  with `->pixel`. `biz-desktop` uses core HTTP::Tiny for customer A and a raw socket for B.
* `net-lwp`: LWP::UserAgent (keep-alive) loads the list and sends customer A's PUT; customer B
  stays raw IO::Socket::INET; the window is gui-prima's.
* `image-imager`: Imager decodes the PPM and hands back the rows (`getsamples`); grayscale, blur
  and the PGM header stay hand-written, because Imager's conversions round differently and its
  PNM writer adds a `#CREATOR` comment line.
