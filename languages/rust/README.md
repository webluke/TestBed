# Rust

Tested with **rustc 1.95.0** (rustup, `x86_64-pc-windows-msvc`) on Windows 11 x64.
Any Rust >= 1.85 works (the sources use edition 2024).

## Install

| OS | Command |
|----|---------|
| Windows | `winget install Rustlang.Rustup` or `scoop install rustup`, then `rustup default stable`. The MSVC target also needs the Visual Studio Build Tools ("Desktop development with C++") for `link.exe`. |
| macOS | `brew install rustup && rustup default stable` (needs the Xcode command line tools for the linker) |
| Linux | `curl https://sh.rustup.rs -sSf \| sh` (or `sudo apt install rustc`, which may be older than 1.85) |

## Build and run

No Cargo and no crates: each task is one file compiled directly with `rustc`:

```
rustc --edition 2024 -C opt-level=3 -C strip=debuginfo -o build/rust/rustc/primes/primes.exe languages/rust/src/primes.rs
```

This is what `cargo build --release` does for a single-file program: opt-level 3, no debug
assertions or overflow checks, 16 codegen units, no LTO, unwinding panics, and since Rust
1.77 the standard library's debug info is stripped. On Windows, rustc finds the MSVC
`link.exe` by itself through the Visual Studio installer registry, so the variant does not need
`"env": "msvc"`.

Variants:

* `rustc` (default): the release-profile equivalent above.
* `rustc-lto` (off by default): `-C lto=fat -C codegen-units=1 -C panic=abort -C strip=symbols`,
  the common "maximum optimisation / smallest binary" profile tweaks.

## Design notes

* **Standard library only**. The eight core tasks and the four desktop data tasks contain no
  `unsafe` code; only the two GUI tasks do, because calling the OS windowing API is FFI. Output
  goes through a `BufWriter` around a locked stdout. Errors are propagated with `?` from
  `main() -> io::Result<()>`.
* The shared LCG implements `Iterator`, so filling a matrix is `take(n*n).map(..).collect()`.
* `matmul`: flat `Vec<f64>`, i-k-j order with `chunks_exact` and `zip`, so LLVM can remove bounds
  checks and vectorise the inner loop (SSE2 baseline; no `-C target-cpu=native`).
* `sort`: `Vec::with_capacity` + `push`, then `sort_unstable` (pdqsort-style, the idiomatic
  choice for integers).
* `wordfreq`: lower-cases the buffer in place, `split`s on non-letters, and counts in a
  `HashMap<&[u8], u64>` whose keys borrow from the file buffer (no copies). It uses the default
  SipHash hasher, because faster hashers are crates.
* `fileio`: hand-written CRC-32 (std has none). `File` is unbuffered, so it does one syscall per
  64 KiB chunk.
* `http`: std has TCP but no HTTP, so this is a hand-written single-threaded server on
  `TcpListener`. It reads the request line, skips the headers up to the blank line (closing
  with unread bytes would make the OS send a TCP RST), writes a response with
  `Content-Length` and `Connection: close`, and closes. `/shutdown` ends the accept loop.

## Desktop and UI tasks

Rust's standard library has no JSON, CSV, compression or GUI support (serde_json, csv,
flate2/miniz_oxide, winit/egui/gtk-rs are all crates), so four of the six tasks contain
hand-written code that counts toward the code size:

| Task | Facility | Notes |
|------|----------|-------|
| `json` | hand-written parser + writer | Recursive descent over the bytes into a `Value` enum (objects keep members in a `Vec`). Runs of plain string bytes are copied in one go; `\uXXXX` escapes, including surrogate pairs, are decoded to UTF-8 and checked with `String::from_utf8`. Numbers use `str::parse::<f64>` (correctly rounded). Code points = `chars().count()`. |
| `csv` | hand-written RFC 4180 reader | Whole file in memory; each record's unescaped field bytes go into one reused buffer plus a list of field ends, so a record allocates nothing. Map keys become owned `String`s only on first sight. Money in integer cents. |
| `fswalk` | `std::fs::read_dir` | Explicit stack; `DirEntry::file_type` (no symlink following) and `DirEntry::metadata` (on Windows from the FindNextFileW data, no extra syscall). |
| `gunzip` | hand-written inflate + CRC-32 | gzip header (FEXTRA/FNAME/FCOMMENT/FHCRC), stored/fixed/dynamic deflate blocks, about 200 lines. A 64-bit LSB-first bit buffer and one table lookup per Huffman code (the table is indexed by the next `max_len` bits, filled with each canonical code bit-reversed). Output goes into a `Vec<u8>` pre-sized from ISIZE; the CRC-32 (same table algorithm as `fileio`) and the size are compared with the trailer. All safe code. |
| `ui-window` | FFI to the OS windowing API | see below |
| `ui-list` | FFI to the OS windowing API | see below |

### GUI tier per OS (tier 3 everywhere)

Each GUI source is one file with `#[cfg(...)]` modules per OS. The OS functions are declared in
`unsafe extern` blocks with `#[link(name = ...)]`, so plain `rustc` links them with no build flags:

| OS | `ui-window` | `ui-list` |
|----|-------------|-----------|
| Windows | Win32 (`user32`, `extern "system"`): STATIC + BUTTON controls, `UpdateWindow` + `RedrawWindow(RDW_UPDATENOW \| RDW_ALLCHILDREN)`, `GetWindowTextW` to read back. | Win32 LISTBOX: `LB_INITSTORAGE`, `WM_SETREDRAW` off, `LB_ADDSTRING` per line, `LB_SETCURSEL`, read back with `LB_GETCOUNT` / `LB_GETTEXT` / `LB_GETCURSEL`. |
| Linux | Xlib (`libX11`, needs `libx11-dev` to link). Xlib has no widgets, so the label and button are child windows whose WM_NAME holds their text; drawn with `XDrawString` on Expose, read back with `XFetchName` after all three windows got their first Expose. | **unsupported**: Xlib has no list control. A list box would need Xt with Athena or Motif (separate libraries), or a hand-written widget, which the task forbids. |
| macOS | AppKit through the Objective-C runtime (`libobjc`, `-framework AppKit`): `objc_getClass`, `sel_registerName`, and `objc_msgSend` transmuted to each method's exact C signature (required on arm64). NSWindow + NSTextField label + NSButton; `display` + `displayIfNeeded`. | NSTableView in an NSScrollView. The data source class is built at run time (`objc_allocateClassPair` + `class_addMethod`) from two Rust `extern "C"` functions; read back with `numberOfRows`, `selectedRow` and `preparedCellAtColumn:row:`. |

On Windows, the 100,000-item `ui-list` run is dominated by the LISTBOX control itself: each
`LB_ADDSTRING` costs roughly 0.2-0.3 ms of CPU inside user32 on the test machine (a WinForms
`ListBox` shows the same per-item cost). The macOS NSTableView asks its data source only for the
visible rows, so it stays fast.

## App tasks

The ten `apps` tasks use `std` only. Rust's standard library has no HTTP (server or client),
JSON, regular expressions, hashing or GUI, so each app carries the hand-written pieces it needs
(they count toward the code size). The JSON parser (numbers keep their text) and the HTTP/1.1
code are the same in `orders-api`, `biz-web` and `biz-desktop`.

| Task | Facilities | Notes |
|------|------------|-------|
| `biz-desktop` | `std::net::TcpStream`, hand-written JSON + HTTP/1.1, GUI FFI | Windows (Win32 LISTBOX / EDIT / BS_AUTOCHECKBOX / multi-line EDIT with `\n` ↔ `\r\n`; a list item is changed by delete + insert) and macOS (AppKit through the Objective-C runtime, as `ui-list`: NSTableView with a run-time data source class, NSTextField, NSTextView, check box). **Linux: not available** (Xlib has no list control, as `ui-list`). std has no HTTP client, so customer A also uses the raw socket path (`lang.json` notes say so). |
| `biz-web` | `std::net::TcpListener`, threads, `RwLock` | A thread per connection; hand-written request parsing, exact path matching, the form/query decoding the spec describes (last repeated key wins). Pages are built with `format!`/`push_str`, every data string through `escape`. |
| `photo-edit` | GUI FFI | LUT + separable blur (u16 row sums, u32 column sums, round once). Windows: 32-bit DIB section BitBlt-ed in WM_PAINT, centre pixel from its bits. Linux: `XCreateImage` + `XPutPixel`, `XPutImage` on Expose, `XGetPixel`. macOS: `NSBitmapImageRep` in an `NSImageView`, `getPixel:atX:y:`. |
| `orders-api` | `TcpListener`, threads, `Mutex`, `File` | One `Mutex` over orders, ids and the journal; `File::write_all` (unbuffered) before the reply. Integers are checked on the number's text (2.0 / 2e0 rejected). |
| `invoice` | `HashMap`, `BTreeMap` | Fields are `&str` slices of the files read whole; money in i64 ten-thousandths / cents. |
| `log-analyzer` | hand-written matcher | std has no regex: a small cursor (`Scan`) checks the spec's expression piece by piece (every part is deterministic, so a left-to-right scan gives the same answer as the regex). 1 MiB `BufReader`. |
| `spreadsheet` | hand-written tokenizer + recursive descent | Kahn's algorithm with a `VecDeque`; `%.10g` is emulated from `{:.9e}` (fixed or scientific chosen like C). |
| `chat-server` | `TcpListener`, threads, `Mutex` | A thread per connection; broadcast and the JOIN's `OK` under the room lock; `TCP_NODELAY`. |
| `backup-sync` | `fs::read_dir`, hand-written SHA-256 | Explicit stack; paths are `String`s, so `BTreeMap` order is UTF-8 byte order. Copies with `fs::write` (names stay as given on every OS). |
| `sensor-decode` | `File::read`, hand-written CRC-16 table | 64 KiB chunks into a window buffer refilled when fewer than 13 bytes are left. |

**Screenshot hold (`BENCH_HOLD_MS`)**, in every GUI program (`ui-window`, `ui-list`, `photo-edit`,
`biz-desktop`): after printing and flushing, Windows sets a `SetTimer` and runs `GetMessageW` until
its `WM_TIMER`; macOS runs `nextEventMatchingMask:untilDate:inMode:dequeue:` until the deadline;
Xlib has no timers, so Linux waits with `poll` on the X connection and handles events
(`XPending`/`XNextEvent`, redrawing on Expose) until the deadline.

## Library variants (first-party and third-party)

The `src/` rows use the standard library only and are built with plain `rustc`. These variants use
one common crate per need group (the pick list is
`docs/superpowers/specs/2026-12-10-third-party-picks.md`), each a Cargo package of its own in
`src-<variant>/` (`Cargo.toml` pins every direct dependency with `=`, the committed `Cargo.lock`
pins the rest) with one `[[bin]]` per task the library changes.

**First-party:** crates the Rust project itself maintains (under the `rust-lang` organization)
count as first-party (`first_party` in `lang.json`), like the standard library: they stay in the
report's "first-party only" view with a full dependency score. `regex` is one, so `log-analyzer`
moved out of `data-serde` into its own `data-regex` variant. The other variants are third-party.

| Variant | Crates | Tasks | Why this one |
|---|---|---|---|
| `data-regex` (first-party) | regex 1.13.2 (+ regex-automata, regex-syntax, aho-corasick, memchr: 5 crates, all rust-lang) | `log-analyzer` | The Rust project's regex crate (391M downloads in the last 90 days) |
| `data-serde` | serde_json 1.0.157 + serde 1.0.230, csv 1.4.0 ⚠, rust_decimal 1.43.0 | `json`, `csv`, `invoice` | The default crate for each job (crates.io, last 90 days: serde_json 519M, csv 75M, rust_decimal 51M downloads) |
| `web-axum` | axum 0.8.9 + tokio 1.54.1 (54 crates on Windows, 55 on Linux/macOS) | `http`, `biz-web`, `orders-api` | The most-downloaded Rust web framework (200M in 90 days; actix-web 14.7M) |
| `web-actix` | actix-web 4.22.0, default features off except `macros` (104 crates on Windows, 105 on Linux/macOS) | `http`, `biz-web`, `orders-api` | The second Rust web framework (14.8M in 90 days); added 2026-12-11 for the GUI/web options score |
| `gui-egui` | eframe/egui 0.38.0, winit + wgpu (180 crates on Windows, 281 on Linux, 179 on macOS) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | The most-downloaded native GUI crate (12.7M in 90 days; Tauri is a webview framework, iced 1.1M) |
| `gui-iced` | iced 0.14.0 ⚠, winit + wgpu with the tiny-skia fallback, `advanced` + `image-without-codecs` features (165 crates on Windows, 246 on Linux, 158 on macOS) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | The second native GUI crate (1.1M downloads in 90 days, 32k GitHub stars), and the retained-mode one: Elm-style state, update and view; added 2026-12-11 for the GUI/web options score |
| `net-reqwest` | reqwest 0.13.5, `blocking` only (72 crates on Windows, 70 on macOS) | `biz-desktop` (customer A) | The default HTTP client (315M in 90 days; ureq 107M) |
| `image-rs` | image 0.25.10 with only the `pnm` codec (7 crates) | `image`, `photo-edit` (decode, crop) | The default image crate (102M in 90 days) |

⚠ csv 1.4.0 is the newest release, from 2025-10-17: over a year old. The variant labels say so.
⚠ iced 0.14.0 is the newest release, from 2025-12-07: just over a year old. The project is active
(commits on master in December 2026); 0.15 is not released yet.

**Install.** Nothing system-wide. `cargo install --locked --path src-<variant> --bin <task>
--root <out>` builds the release profile from the lock file and copies the one binary;
`CARGO_HOME` (the registry cache) is `build/cargo-home` and the target dir
`build/cargo-target/<variant>`, both project-local. The harness's `set_env` can't expand
`{root}`, so the build line is `cmd /c "set CARGO_HOME=...&& cargo install ..."` on Windows and
`sh -c "CARGO_HOME=... exec cargo install ..."` elsewhere; that is why most variants appear twice
in `lang.json` (and `gui-egui` and `gui-iced` three times: each OS links a different crate set). egui on Linux
needs `libxkbcommon-x11-0` and `libgl1` at run time, which WSLg already has.

**What behaves differently.**

* `data-serde`: `json` deserialises into typed structs with serde derive (unknown fields are
  skipped) and writes the output with `serde_json`; `csv` reads `StringRecord`s with the csv crate
  and still turns prices into integer cents by hand; `invoice` reads the five files with the csv
  crate and computes every amount as a `rust_decimal::Decimal` rounded with
  `MidpointAwayFromZero` (the spec's half-up for these non-negative values).
* `data-regex`: `log-analyzer` uses `regex::bytes::Regex` with the spec's expression unchanged
  (`(?-u)`, so `\d` and `\S` are ASCII).
* `web-axum` runs on tokio's multi-threaded runtime (hyper underneath), where the stdlib `http` is
  single-threaded and `biz-web`/`orders-api` use a thread per connection. Each route gets its own method fallback, so another method on a known
  path is the task's 404 (axum's default is 405). Query strings and form bodies go through
  axum's `Query`/`Form` extractors into a `HashMap`, so the last repeated key wins. `orders-api`
  parses bodies with `serde_json::Value` and calls a number an integer only when serde_json read
  it as one (`2.0` and `2e0` are floats there); one std `Mutex` covers a change and its journal
  `write_all`. `/shutdown` uses axum's graceful shutdown.
* `web-actix` is the `web-axum` program on actix-web: the pages, validation, JSON handling and
  locking are the same code. `HttpServer` runs one `App` per worker thread (one per CPU), each on
  a single-threaded tokio runtime, and the state is shared through `web::Data`. Each path is a
  `web::resource` with a 404 default service, so another method on a known path is the task's 404
  (actix-web's default is 405); a default service on the `App` answers unknown paths. The form and
  raw-body limits are raised from actix-web's 16 KiB and 256 KiB to 2 MiB, axum's default.
  `/shutdown` wakes a task that calls the server handle's graceful `stop`. Default features are off
  except `macros`: the compression codecs (zstd builds C code) and cookies are not used.
* `gui-egui` is immediate mode: there are no retained widgets to ask, so the read-back goes through
  egui's AccessKit tree (switched on in the program), and text fields are set with AccessKit
  `SetValue` action requests that the `TextEdit`s apply themselves. The output is printed in the
  frame after the first painted one. `ui-list` and `biz-desktop` use `ScrollArea::show_rows`
  (only the visible rows are laid out); the item count comes from the list's content height. The
  photo-edit centre pixel is read from the `ColorImage` that was uploaded as the texture (egui keeps
  no readable copy of the GPU texture). These GUI tasks also run on Linux, where the stdlib rows
  have no list control. Under WSLg a run occasionally fails in winit ("Connection reset by peer");
  re-runs pass.
* `gui-iced` follows the Elm architecture: `view()` rebuilds the widgets from the program state
  on every update, and iced keeps the laid-out widget tree between frames. The read-back is a
  widget `Operation` (`readback.rs`), the mechanism iced's own `focus` and `scroll_to` use: it
  walks the tree and records what `Text` widgets, button contents and text inputs report, with the
  ids of the containers and scrollables around them. iced has no getter for a window title, so the
  title printed is the one the program gives iced (which iced sets on the OS window). The output is
  printed on the second frame from `window::frames()`, after the first has been presented. iced has
  no virtualized list: `ui-list` and `biz-desktop` use a `scrollable` `Column` of text-styled
  button rows, and every row is laid out (100,000 in the default `ui-list`); `ui-list` also checks
  that the selected row is inside the visible area. In `biz-desktop` values go in through the
  handlers the widgets' own messages run; the check box state and the multi-line `text_editor`
  text exist only in the program state (the check box has no state of its own, and
  `text_editor::Content` is the editor's buffer), so those two are read from there. The
  `photo-edit` centre pixel is read from the RGBA `image::Handle` the image widget shows. Startup
  is slower than egui's: wgpu's device setup costs about half a second on Windows
  (`ICED_BACKEND=tiny-skia` halves `ui-window`, but the default renderer is what is measured). Under
  WSLg one `ui-list` run gave no output; re-runs pass (the same winit flake as egui).
* `net-reqwest` sends customer A's `GET /customers` and `PUT` through `reqwest::blocking::Client`
  (one kept-alive connection); customer B stays the hand-written exchange over `TcpStream`. It is
  built with `default-features = false`, so there is no TLS stack: 70–72 crates instead of the
  pick list's 100. Windows and macOS only, like the stdlib `biz-desktop` whose GUI it reuses.
* `image-rs` decodes the PPM with `image::load_from_memory_with_format` into an `RgbImage`, and
  `photo-edit` crops with `imageops::crop_imm`. The grayscale step (the crate's `to_luma8` uses
  Rec. 709 weights and rounds), the blurs and the tone curve stay hand-written on the crate's
  buffers, and the PNM headers are written by hand (image-rs writes `P5\n<w> <h> 255\n`). The
  photo-edit window is the stdlib row's code.
