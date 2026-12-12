# Swift

Tested with **Swift 6.4.3** (`swift-6.4.3-RELEASE`, x86_64-unknown-windows-msvc) on Windows 11,
using Visual Studio 2022's C++ tools and Windows SDK, where all 14 tasks pass `check` at both sizes.
The desktop and GUI tasks (9-14) were also checked at both sizes on macOS (Apple Swift 6.4.2, Apple
M4) and Linux (Swift 6.4.3 in WSL Ubuntu 24.04 with WSLg); all 14 tasks pass `check` on macOS, and
all except `ui-list` (see below) on Linux.

## Install

| OS | How |
|----|-----|
| Windows | `winget install --id Swift.Toolchain` plus Visual Studio 2022 (or Build Tools) with the *Desktop development with C++* workload / Windows SDK. The installer sets `SDKROOT` and adds the toolchain and runtime to `PATH` (open a new terminal afterwards). |
| macOS | Xcode or the Command Line Tools (`xcode-select --install`), or the official [swiftly](https://www.swift.org/install/macos/) installer. |
| Linux | The official installer [swiftly](https://www.swift.org/install/linux/) (puts `swiftc` in `~/.local/share/swiftly/bin`), or the tarballs / Docker images from swift.org. Some distributions also package it (`swiftlang`). For `ui-window` also the Xlib headers (`sudo apt install libx11-dev`). |

## Build and run

`swiftc -O -o <task> src/<task>.swift`, then run the executable with the task's arguments.
`-O` is the optimisation level Swift Package Manager uses for release builds; bounds and
overflow checks stay on (no `-Ounchecked`).

On Windows the variant:

* loads the Visual Studio developer environment (`"env": "msvc"`). Without it `swiftc`'s clang
  importer may pick up the wrong C headers (on the test machine it found an ancient VC98 install).
* passes `-sdk` explicitly. The SDK is found from `%SDKROOT%` or the default install folder
  (`%LOCALAPPDATA%\Programs\Swift\Platforms\<ver>\...\Windows.sdk`). That way a shell started
  before Swift was installed (without `SDKROOT`) still works.
* finds `swiftCore.dll` so the runtime folder is on `PATH` when the programs run (the default
  build links the Swift runtime and Foundation dynamically, as `swiftc` does by default).

An optional variant, `swiftc-static` (`--variant swiftc-static`, Windows and Linux), adds
`-static-stdlib`. That makes the executables self-contained (about 8 MB with Foundation instead
of about 20 KB plus the shared runtime).

## Design notes

* **Standard library first.** `hello`, `primes` and `sort` use only the Swift standard library.
  `matmul` (for `String(format: "%.6f")`), `wordfreq`, `fileio` and `image` (file I/O through
  `FileManager`, `FileHandle` and `Data`) also use Foundation. Foundation ships with every Swift
  toolchain (swift-corelibs-foundation on Windows and Linux), so it counts as the standard library here.
* **Byte-level text processing.** `wordfreq` works on a `[UInt8]` instead of iterating
  `Character`s. Swift's grapheme-aware `String` iteration is correct but far slower, and the
  input is ASCII by definition. Words become `String` keys in a `[String: Int]` dictionary. Most
  words are 15 bytes or less, so they fit in Swift's inline small-string form without a heap
  allocation.
* **Flat arrays.** `matmul` and `image` use one flat `[Double]` or `[Int]` per matrix or image,
  indexed `row * width + col`, instead of arrays of arrays.
* **http: OS sockets.** Neither the standard library nor Foundation has an HTTP server.
  `URLSession` is client-only and Apple's Network framework only exists on Apple platforms.
  The server therefore uses the OS socket API: Winsock through `import WinSDK` on Windows,
  POSIX sockets through `Glibc`/`Musl` on Linux and `Darwin` on macOS. A thin `#if os(...)`
  layer hides the differences. It serves one connection at a time with `Connection: close`.

## Desktop tasks (json, csv, fswalk, gunzip)

| Task | Facility | Notes |
|------|----------|-------|
| `json` | Foundation `JSONDecoder` / `JSONEncoder` (Codable) | Decodes into structs that name only the needed fields; `notes: String?` maps `null`. Code points are `unicodeScalars.count`. Names are ordered by UTF-8 bytes, not `String <` (which compares canonical equivalence). |
| `csv` | hand-written RFC 4180 parser | Neither the standard library nor Foundation has a CSV reader. A byte-level state machine over `[UInt8]`; money in integer cents. |
| `fswalk` | `FileManager.contentsOfDirectory(atPath:)` + `attributesOfItem(atPath:)` | An explicit stack. `FileManager.enumerator(atPath:)` is shorter but in swift-corelibs-foundation on Windows it was ~4x slower (10,800 entries: 4.4 s vs 1.0 s); it also returns `\` separators there. |
| `gunzip` | hand-written inflate (RFC 1951) + CRC-32 | Foundation has no gzip/deflate API on Windows or Linux. Apple's `Compression` framework and the system `libz` are platform SDK libraries, not part of Swift or swift-corelibs-foundation, so one hand-written inflate (~200 lines, table-driven Huffman decoding) serves every OS. |

On Windows, swift-corelibs-foundation's file APIs are much slower than on macOS/Linux
(`fswalk` default: ~1 s on Windows vs ~0.1-0.3 s elsewhere); that is the library, not the walk.

## GUI tasks (ui-window, ui-list)

| OS | Toolkit | Tier | ui-window | ui-list |
|----|---------|------|-----------|---------|
| macOS | AppKit (`NSWindow`, `NSTextField`, `NSButton`; view-based `NSTableView` + data source) | 2 | yes | yes |
| Windows | Win32 `user32` through the `WinSDK` module that ships with the Swift toolchain (`STATIC`, `BUTTON`, `LISTBOX`) | 3 | yes | yes |
| Linux | Xlib through a Clang module map (`x11/module.modulemap`, links `libX11`) | 3 | yes | no |
| macOS, `swiftui` variant | SwiftUI (`Window` scene, `Text`, `Button`; lazy `List`), see below | 2 | yes | yes |

* One source file per task; `#if os(Windows)` / `#elseif canImport(AppKit)` / `#elseif canImport(CX11)` picks the toolkit.
* **Paint signal.** AppKit: `window.display()` + `displayIfNeeded()`. Win32: `UpdateWindow` returns after the
  window procedure has handled `WM_PAINT` (it counts them). Xlib: the first `Expose` of the top-level window.
* **Read-back.** AppKit `title` / `stringValue` / `numberOfRows` / `selectedRow` / `view(atColumn:row:makeIfNecessary:)`;
  Win32 `GetWindowTextW`, `LB_GETCOUNT`, `LB_GETTEXT`, `LB_GETCURSEL`; Xlib `XFetchName`.
* **ui-list on Windows** uses `LB_INITSTORAGE`, then `LB_ADDSTRING` in a loop with `WM_SETREDRAW` off.
  On the test machine filling 100,000 items took over a minute of wall time (C's Win32 version is the same),
  with wall time far above CPU time, so most of it is spent outside the process (presumably accessibility /
  WinEvent hooks reacting to every insert), not in Swift.
* **Linux:** Swift has no GUI toolkit there. The only option without third-party libraries is Xlib, which Swift
  can import only through a Clang module: `x11/module.modulemap` + `x11/cx11.h` (`#include <X11/Xlib.h>`,
  `link "X11"`). The Linux variants pass `-I {langdir}/x11` for every task; that is harmless, because only
  `ui-window` imports `CX11` (and only then is `libX11` linked). Xlib has no widgets, so the label and the
  button are child windows that carry their text as the window name and draw it on `Expose`.
  `ui-list` is **unsupported on Linux**: Xlib has no list control, and a list box needs Xt with Athena or
  Motif, which are separate libraries (writing one would be the custom widget the task rules out).

### SwiftUI variant (macOS)

`--variant swiftui` (macOS only, on by default) runs the four GUI tasks (`ui-window`, `ui-list`,
`photo-edit`, `biz-desktop`) with **SwiftUI**, Apple's declarative framework in the macOS SDK (tier 2),
from `src-swiftui/`. All pass `check` (macOS 26.7, Apple Swift 6.4.2, M4).

* **A real SwiftUI App**, one `Window` scene, built with plain `swiftc -O -parse-as-library` (for `@main`)
  and run unbundled: no Xcode project, no `.app`, no Info.plist. A small `NSApplicationDelegate` sets the
  regular activation policy (unbundled it would be "prohibited"). For `ui-list`,
  `NSTreatUnknownArgumentsAsOpen = NO` is registered, otherwise AppKit takes the list path for a file to
  open and the scene's window never appears.
* **Paint signal:** `.onAppear`, one main-queue hop, then `display()` + `displayIfNeeded()` on the scene's
  `NSWindow` (found by its scene id), as in the AppKit version.
* **Read-back:** SwiftUI views are values with no text to query, so the texts come from SwiftUI's
  accessibility tree (`AXStaticText` value, `AXButton` label), which SwiftUI builds once the app has
  `AXEnhancedUserInterface` set, as assistive clients do. The window title comes from `NSWindow.title`.
* **ui-list** uses a lazy `List(lines.indices, id: \.self, selection:)`; `ScrollViewReader.scrollTo`
  centres the middle row. On macOS a `List` is backed by an `NSTableView` (`NSOutlineView` subclass);
  the program waits until that table reports N rows, the middle row selected and in view, then paints,
  and reads the count and selection from it and row texts from the rows' accessibility nodes.
  SwiftUI's `List` itself logs a "reentrant operation in its NSTableView delegate" warning to stderr on
  macOS 26 (any `List` does).
* Default size, one run: `ui-window` about 0.27 s / 81 MB (AppKit 0.30 s / 47 MB), `ui-list` about
  0.61 s / 207 MB (AppKit 0.33 s / 67 MB): SwiftUI keeps per-row identities for all 100,000 rows.
* **photo-edit:** the std row's pixel maths; the result goes into an `NSBitmapImageRep` in an `NSImage`,
  shown by `Image(nsImage:).interpolation(.none)` framed at the crop size in a `Window("Photo")` scene.
  After the paint signal the centre pixel is read back from that rep (`getPixel`).
* **biz-desktop:** a `List` with a selection binding (scrolled with `ScrollViewReader`) and a `Grid` form
  (`Text` id, `TextField`s, `Toggle` with `.checkbox` style, `TextEditor`) bound to an `@Observable`
  model (one property per line: the macro rejects a multi-variable `var`). Every value is read back
  from the accessibility tree through an `.accessibilityIdentifier` per widget (`AXTextField`,
  `AXCheckBox` 0/1, `AXTextArea`, `AXStaticText`); after each change the script hops the main queue
  until the widgets show the model. An empty `Text` has no accessibility element, so the id label is
  only looked up once it has text. Customer A through `URLSession`, B with a POSIX socket, as the std row.

## App tasks

Foundation (swift-corelibs-foundation off Apple platforms) is the library for files, JSON, threads
and locks; what neither it nor the standard library has is written by hand. The socket layer (the
`http` task's Winsock / POSIX shim) and the HTTP/1.1 code are the same in `orders-api`, `biz-web`
and `biz-desktop`.

| Task | Facilities | Notes |
|------|------------|-------|
| `biz-desktop` | `URLSession` (+ `FoundationNetworking`), OS sockets, `JSONDecoder`, GUI | Windows (Win32 LISTBOX / EDIT / BS_AUTOCHECKBOX through `WinSDK`) and macOS (AppKit NSTableView, NSTextField, NSTextView). **Linux: not available** (Xlib has no list control, as `ui-list`). `URLSession` is made synchronous with a `DispatchSemaphore`. The PUT body is written by hand: `JSONEncoder` does not promise a field order. |
| `biz-web` | OS sockets, `Thread`, `NSLock`, `JSONDecoder` | Foundation has no HTTP server. A `Thread` per connection; pages by string interpolation; names counted with `unicodeScalars.count`. The record array is only touched under the lock (an unlocked `customers.count` raced with copy-on-write and crashed at the default size). |
| `photo-edit` | GUI | Pixel loops over unsafe buffer pointers. Windows: DIB section (centre pixel from its bits); macOS: `NSBitmapImageRep` in `NSImageView` (`getPixel`); Linux: `XImage` through its `put_pixel`/`get_pixel` function pointers (`XPutPixel`/`XGetPixel` are C macros Swift cannot import). |
| `orders-api` | OS sockets, `Thread`, `NSLock`, `FileHandle` | A hand-written JSON parser keeps each number's text ("integer" = no fraction/exponent; `JSONSerialization`'s `NSNumber`s blur 2 and 2.0). |
| `invoice` | `FileManager`, dictionaries | Byte-level CSV split; money in `Int`. |
| `log-analyzer` | standard library `Regex` | The spec's pattern with `.asciiOnlyCharacterClasses()`, `wholeMatch` per line. **Slow:** about 12 µs per line (default: ~11.5 s on Windows, ~6 s on macOS/Linux); the regex engine dominates. |
| `spreadsheet` | hand-written tokenizer + recursive descent | `Result<Double, CellError>` values, Kahn's algorithm, `String(format: "%.10g")`. |
| `chat-server` | OS sockets, `Thread`, `NSLock` | A thread per connection; lines handled as bytes; broadcast and `OK` under the room lock; `TCP_NODELAY`. |
| `backup-sync` | `FileManager`, hand-written SHA-256 | No SHA-256 in Foundation off Apple platforms (CryptoKit is Apple-only). On macOS the copies are written with POSIX `open`/`write`: Foundation passes paths through `fileSystemRepresentation`, which decomposes names (NFD), so `ñandú.JPG` was created under other bytes. |
| `sensor-decode` | `FileHandle`, hand-written CRC-16 table | 64 KiB chunks into a window buffer. |

* **Autorelease pools on macOS.** Apple's `FileHandle.readData(ofLength:)` returns autoreleased
  `NSData`; a read loop without a pool kept every chunk alive (log-analyzer 185 MB, sensor-decode
  150 MB at the default size). Each read is wrapped in `autoreleasepool` (a no-op shim elsewhere).
* **Windows file I/O** in swift-corelibs-foundation is slow (`backup-sync` default ~4 s on Windows,
  ~1-2 s elsewhere), as noted for `fswalk`.
* **Screenshot hold (`BENCH_HOLD_MS`)**, in every GUI program (`ui-window`, `ui-list`, `photo-edit`,
  `biz-desktop`, and the SwiftUI variant): Win32 `SetTimer` + `GetMessageW` until its `WM_TIMER`;
  AppKit `nextEvent(matching:until:inMode:dequeue:)` until the deadline; SwiftUI a run-loop `Timer`
  that closes the window and terminates the app; Xlib (no timers) `poll` on the X connection with
  `XPending`/`XNextEvent`, redrawing on Expose.

## Third-party variants

The `src/` rows use the standard library (Foundation, and the OS toolkits) only. These variants
use one common package per need group (the pick list is
`docs/superpowers/specs/2026-12-10-third-party-picks.md`), each a SwiftPM package of its own in
`src-<variant>/` (`Package.swift` pins the direct dependency with `exact:`, the committed
`Package.resolved` pins the rest) with one executable product per task the library changes:

| Variant | Package | Tasks | Why this one |
|---|---|---|---|
| `web-vapor` | Vapor 4.122.4 on SwiftNIO (29 packages) | `http`, `orders-api` (`biz-web`: not claimed, below) | The most-starred Swift web framework (26.2k ★; Hummingbird 1.9k) |
| `web-hummingbird` | Hummingbird 2.29.0 on SwiftNIO (24 packages) | `http`, `biz-web`, `orders-api` | The second Swift server framework (1.9k ★), part of the Swift Server Workgroup's ecosystem; added 2026-12-11 for the GUI/web options score |
| `net-alamofire` | Alamofire 5.12.2 (1 package) | `biz-desktop` (customer A) | The common Swift HTTP client library (42.4k ★) |

There is no GUI, data or image variant: SwiftUI/AppKit, Foundation's JSON/Regex/Decimal and
ImageIO are first-party, and the cross-platform or CSV packages are pre-1.0 or unmaintained (see
the pick list). Neither pick has a last release older than a year.

**Install.** Nothing system-wide. `swift build -c release --force-resolved-versions` builds exactly
the committed `Package.resolved`; the checkouts and build products live in
`build/swiftpm/<variant>` (`--scratch-path`) and SwiftPM's cache in `build/swiftpm/cache`
(`--cache-path`), and the product is copied into the run folder.

**Where they run.**

* `web-vapor` and `web-hummingbird` are Linux and macOS only: SwiftNIO, and so both frameworks,
  does not support Windows.
* `net-alamofire` is macOS only. Alamofire calls itself "building but unsupported" off Apple
  platforms, and the stdlib `biz-desktop` whose GUI it reuses is AppKit-only. On the Windows test
  machine SwiftPM itself also fails before Alamofire compiles: under `swift build`, clang can't
  find `stdlib.h` for the SwiftShims module (plain `swiftc`, which the stdlib rows use, works).

**What behaves differently.**

* `web-vapor` serves Vapor routes on SwiftNIO event loops (one per core); the stdlib `biz-web` and
  `orders-api` use a thread per connection. Vapor's command line is bypassed (the task's arguments are not Vapor
  commands), logging is at warning level, and a small middleware replaces Vapor's JSON
  `ErrorMiddleware` with the task's 404 and refuses paths the router would normalise. Query strings
  and form bodies are decoded by hand from Vapor's raw query and collected body, because Vapor's
  `URLEncodedFormDecoder` neither lets the last repeated key win nor treats `[` in a key as text.
  `orders-api` keeps the stdlib row's JSON parser (integers are checked on the number's text) and
  writes each journal line under the same lock as the change. `/shutdown` stops the application
  after the response.
* `biz-web` is **not claimed** by `web-vapor` (`task_status` says `unsupported`): Vapor 4 parses
  every request target with `URI(path:)`, which collapses `//` to `/` before routing or any
  middleware runs, so `GET //` is served as the list page (200) instead of the contract's 404, and
  the raw target is kept nowhere on `Request`. The program is in `src-web-vapor/biz-web.swift`
  (the driver stops at that first 404 probe, so its later checks were not reached).
* `web-hummingbird` is the `web-vapor` program on Hummingbird 2: the forms, pages and JSON are the
  same code. The application runs in a ServiceLifecycle `ServiceGroup` without signal handlers,
  and `/shutdown` triggers the group's graceful shutdown after its response. A router middleware
  refuses `HEAD` (Hummingbird answers it with the GET route) and any path the router would
  normalise (its trie drops empty segments, so `//` and a trailing `/` would match), reading the
  raw request target from `request.head.path`, and turns every router or handler error into the
  task's 404. Because the raw target is available, `biz-web` is claimed here, unlike in
  `web-vapor`. The handlers are async, so the customers and orders locks use `NSLock.withLock`.
* `net-alamofire` sends customer A's `GET /customers` and `PUT` with `AF.request` (Alamofire on
  `URLSession`) and waits with a `DispatchSemaphore`, the response handler running on a global
  queue; customer B stays the hand-written HTTP/1.1 exchange over POSIX sockets.
