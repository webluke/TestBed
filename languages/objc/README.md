# Objective-C

Objective-C's standard library is **Foundation**: Apple's framework on macOS and
**GNUstep Base** (an open-source reimplementation) on Linux. The sources use only classes and
methods that exist in both, plus the C standard library and POSIX, which Objective-C inherits
as a strict superset of C.

## Status

All 14 tasks pass `check` on **macOS** (Apple clang 21, Apple M4) at both sizes. On **Linux**
(clang 21 + GNUstep Base 1.29 / GUI 0.30, WSL Ubuntu 24.04 with WSLg) all tasks pass except `json`,
which hits a GNUstep bug (see below) and is therefore marked macOS-only. There is no Windows variant.

The first 8 tasks were originally written without a Foundation to test against: they were compiled
against a stub header in ARC and MRC modes, and their C-level logic was checked against
`tasks/*/expected`. They have since been run for real on both macOS and Linux.

## Variants

| Variant | OS | Command |
|---------|----|---------|
| `clang` | macOS | `clang -O2 -fobjc-arc -framework Foundation [-framework AppKit] -o <task> <task>.m` |
| `gnustep` | Linux | `clang $(gnustep-config --objc-flags) -O2 -g0 -idirafter $(gcc -print-file-name=include) -o <task> <task>.m $(gnustep-config --base-libs \| --gui-libs)` (run through `sh -c` for the command substitution) |

Both builds run through `sh -c` with a `case` on the task id: the GUI tasks (`ui-*`, `biz-desktop`, `photo-edit`) add
`-framework AppKit` (macOS) or use `--gui-libs` instead of `--base-libs` (Linux, GNUstep GUI). Every
other task is compiled and linked exactly as before, so `hello` does not pay for loading AppKit.

There is no Windows variant. GNUstep does exist for Windows (MSYS2 packages, or the
gnustep-windows-msvc toolchain), but it isn't a standard install, and none was set up here.

## Install

| OS | How |
|----|-----|
| macOS | Xcode or the Command Line Tools: `xcode-select --install` |
| Linux (Debian/Ubuntu) | `sudo apt install clang gnustep-devel` (includes GNUstep GUI and its X11 back end; Fedora: `sudo dnf install clang gnustep-base-devel gnustep-gui-devel gnustep-back gnustep-make`) |
| Windows | not supported by this benchmark (see above) |

## Design notes

* **ARC and MRC from one source.** macOS builds use ARC. Linux distributions build GNUstep with
  the GCC Objective-C runtime, which has no ARC, so the Linux variant uses manual reference
  counting. The code works under both:
  * objects come from autoreleasing convenience constructors (`[NSMutableData dataWithLength:]`,
    `[NSCountedSet set]`, ...);
  * scopes use `@autoreleasepool`;
  * the one `alloc`/`init` in a hot loop (the word strings in `wordfreq`) is released through a
    `BENCH_RELEASE` macro, which does nothing under ARC.
* **clang, not gcc, on Linux.** GCC's Objective-C front end does not support `@autoreleasepool`,
  blocks or ARC. Clang can compile against the GCC runtime that GNUstep uses. Clang doesn't
  search GCC's private include folder, where `<objc/objc.h>` lives, so `-idirafter` adds it last.
* **No blocks.** Sorting uses `-sortUsingSelector:` and `-sortedArrayUsingFunction:context:`
  instead of the block-based comparator APIs, because GNUstep builds with the GCC runtime may
  lack blocks support.
* **Foundation for data, C for loops.** Buffers are `NSData`/`NSMutableData`, and file I/O goes
  through `NSFileHandle`, `NSFileManager` and `-writeToFile:`. The numeric and pixel loops are
  plain C over `-bytes`/`-mutableBytes`, as idiomatic Objective-C does. `sort` boxes values as
  `NSNumber` in an `NSMutableArray` (Foundation's growable list), and `wordfreq` counts with
  `NSCountedSet`.
* **Output.** stdout is written with `printf`. `NSLog` goes to stderr and adds a timestamp.
* **http: POSIX sockets.** Foundation has no HTTP server (`NSURLSession` is client-only), and
  its socket and stream classes differ between Apple and GNUstep. The listener therefore uses
  BSD sockets from C (`socket`/`bind`/`listen`/`accept`/`recv`/`send`), the OS API. Routing,
  query parsing, the JSON body (`NSMutableString`) and the response bytes (`NSData`) use
  Foundation. It serves one connection at a time with `Connection: close`.

## Desktop tasks (json, csv, fswalk, gunzip)

| Task | Facility | Notes |
|------|----------|-------|
| `json` | Foundation `NSJSONSerialization` (both directions) | Code points = UTF-16 length minus low surrogates. Cities are ordered with `strcmp` on UTF-8 (code point order), not `-compare:` (UTF-16 order). |
| `csv` | hand-written RFC 4180 parser | Foundation has no CSV reader. A C state machine over the `NSData` bytes collects one record's unescaped fields in a reusable buffer; only category and customer become `NSString` keys. Money in integer cents. |
| `fswalk` | `NSDirectoryEnumerator` (`-enumeratorAtPath:`, `-fileAttributes`) | Relative paths with `/`; the enumerator's own attributes give type and size. Empty folders = folders that are nobody's parent. The extension is found by hand because `-pathExtension` treats names like `.hidden12` differently in Apple Foundation and GNUstep. |
| `gunzip` | hand-written inflate (RFC 1951) + CRC-32 in C | Foundation has no gzip API. Apple's `-decompressedDataUsingAlgorithm:` (macOS 10.15+) does raw deflate only and GNUstep has nothing; `libz` would work on both but is an OS library, not Foundation, so the same ~200-line inflate runs on both. |

**GNUstep `NSJSONSerialization` bug (json is macOS-only).** GNUstep Base 1.29 returns `nil` with no
error for valid JSON when a surrogate pair inside a string lands on its 64-character internal
boundary: `["` + 63 × `x` + U+1F600 + `"]` fails, with 62 or 64 `x` it parses. The escaped form
`\uD83D\uDE00` fails at the same place, so rewriting the input does not help. The small input
happens to pass; `records-default.json` contains such strings. Working around it would mean writing
a JSON parser, which defeats "use the standard library's parser", so `json` lists only `darwin`.

## GUI tasks (ui-window, ui-list): AppKit, tier 2

| OS | Toolkit | Tier | ui-window | ui-list |
|----|---------|------|-----------|---------|
| macOS | Apple AppKit | 2 | yes | yes (view-based `NSTableView`) |
| Linux | GNUstep GUI 0.30 (AppKit implementation, X11 back end; part of `gnustep-devel`) | 2 | yes | yes (cell-based `NSTableView`) |
| Windows | - (no Objective-C toolchain configured) | - | - | - |

* `ui-window`: `NSWindow` + an `NSTextField` configured as a label + `NSButton`; `-display` /
  `-displayIfNeeded` is the paint signal; texts read back from `-title` / `-stringValue`.
  `+labelWithString:` (macOS 10.12+) is not used because GNUstep lacks it.
* `ui-list`: `NSTableView` in an `NSScrollView` with a data-source object (AppKit's standard way to
  show a long list), `-selectRowIndexes:byExtendingSelection:` + `-scrollRowToVisible:`, read back with
  `-numberOfRows` / `-selectedRow` and the row's text.
* GNUstep GUI 0.30 lacks a few newer AppKit APIs, which are behind `#ifdef GNUSTEP`:
  `-setActivationPolicy:`, `NSBezelStyleRounded` (old name `NSRoundedBezelStyle`), and view-based
  tables (`-makeViewWithIdentifier:owner:`, `-viewAtColumn:row:makeIfNecessary:`). On GNUstep the table
  is cell-based (`-tableView:objectValueForTableColumn:row:`). Its `-preparedCellAtColumn:row:` does not
  load the row's value into the cell (it returns whatever row was drawn last), so a row's text is read
  the way the table itself gets it: from the table's `-dataSource` for the table's column.

## App tasks

All ten pass `check` at both sizes on macOS (ARC) and Linux (GNUstep, MRC). Foundation for data,
files, threads and locks; C for loops; POSIX sockets for the network (as in `http`). The socket /
HTTP/1.1 code and the JSON parser are the same in `orders-api`, `biz-web` and `biz-desktop`.

| Task | Facilities | Notes |
|------|------------|-------|
| `biz-desktop` | `NSURLConnection`, POSIX sockets, AppKit | `+sendSynchronousRequest:returningResponse:error:` for the list and customer A: deprecated on macOS, but `NSURLSession` needs blocks, which GNUstep's GCC runtime lacks. NSTableView (view-based on macOS, cell-based on GNUstep, as `ui-list`), NSTextField, NSTextView, switch button. |
| `biz-web` | POSIX sockets, `NSThread`, `NSLock` | `+detachNewThreadSelector:toTarget:withObject:` per connection (no blocks). Records are `NSDictionary`s; one taken out under the lock is retained + autoreleased so a concurrent save cannot free it under MRC. Pages as UTF-8 bytes in an `NSMutableData`. |
| `photo-edit` | AppKit | `NSBitmapImageRep` in an `NSImageView`, centre pixel with `-getPixel:atX:y:` (works on GNUstep GUI too). |
| `orders-api` | POSIX sockets, `NSThread`, `NSLock`, `NSFileHandle` | JSON by hand (below); one lock over orders, ids and the journal. |
| `invoice` | `NSData`, `NSMutableDictionary` | Files split in C; accepted lines as C structs in one `NSMutableData` per customer. |
| `log-analyzer` | `NSRegularExpression` | The spec's pattern (ICU on both platforms); the match must cover the whole line. |
| `spreadsheet` | C | Hand-written tokenizer + recursive descent (NSExpression's grammar and errors differ), Kahn's algorithm, `printf("%.10g")`. |
| `chat-server` | POSIX sockets, `NSThread`, `NSLock` | A C line buffer per connection; broadcast and `OK` under the room lock; `TCP_NODELAY`. |
| `backup-sync` | `NSFileManager`, hand-written SHA-256 | Copies are written with POSIX `open`/`write` using `-UTF8String`: Apple's Foundation passes paths through `-fileSystemRepresentation`, which decomposes names (NFD). |
| `sensor-decode` | `NSFileHandle`, hand-written CRC-16 | 64 KiB chunks, each read in its own `@autoreleasepool`. |

* **JSON by hand** in the three HTTP apps: GNUstep's `NSJSONSerialization` has the surrogate-pair bug
  described above (the customer data contains emoji), and `orders-api` must tell `2` from `2.0`. The
  parser builds Foundation objects; only numbers without fraction/exponent become `NSNumber`;
  `true`/`false`/`null` are marker objects.
* **MRC pitfalls met:** `-removeLastObject` releases the object (take an autoreleased copy first);
  `id` cannot be a variable name; macOS headers define `PAGE_SIZE` and a `decimal` type.
* **Screenshot hold (`BENCH_HOLD_MS`)**, in every GUI program (`ui-window`, `ui-list`, `photo-edit`,
  `biz-desktop`): after printing, `-nextEventMatchingMask:untilDate:inMode:dequeue:` +
  `-sendEvent:` until the deadline (Apple AppKit and GNUstep GUI).
