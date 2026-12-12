# Go

Tested with **Go 1.27.5** (`go version go1.27.5 windows/amd64`, installed with scoop) on Windows 11 x64.
Any Go >= 1.22 works (the code uses `slices`, `cmp`, `min`/`max` and range-over-int).

## Install

| OS | Command |
|----|---------|
| Windows | `winget install GoLang.Go` or `scoop install go` |
| macOS | `brew install go` |
| Linux | `sudo apt install golang-go` (Debian/Ubuntu; may be older than 1.22, otherwise use the tarball from go.dev/dl) |

## Build and run

Each task is a single-file `package main` program, built with the default compiler settings:

```
go build -o build/go/gc/primes/primes.exe languages/go/src/primes.go
```

No `go.mod` is needed because the file is named on the command line. `GOTOOLCHAIN=local` is set
so the build never tries to download a different toolchain.

Variants:

* `gc` (default): plain `go build`, what `go install` would produce. Binaries include the symbol
  table and DWARF debug info.
* `gc-small` (off by default): `-trimpath -ldflags="-s -w"`, the common way to ship smaller
  binaries (strips symbols and debug info; no effect on speed).

## Design notes

* **Standard library only**: `fmt`, `bufio`, `os`, `strconv`, `slices`, `cmp`, `net/http`, plus
  `encoding/json`, `encoding/csv`, `path/filepath`, `compress/gzip` and `syscall` for the desktop
  and UI tasks.
* Output goes through a `bufio.Writer` flushed at the end (`fmt.Println` for `hello`).
* `primes` uses a `[]bool` of "composite" flags because `make` zero-fills memory: false = prime.
* `matmul` uses flat `[]float64` slices and an i-k-j loop over re-sliced rows. The Go compiler
  does not auto-vectorise, so this is scalar code.
* `sort` uses `slices.Sort` (generic pdqsort) on a pre-sized `[]int64` filled with `append`.
* `wordfreq` scans the bytes once and counts with `map[string]int`. `counts[string(b)]++` only
  allocates for a word's first occurrence. The top 10 are sorted with `slices.SortFunc`.
* `fileio` implements CRC-32 by hand (`hash/crc32` exists but is not allowed by the rules).
* `image` parses PPM by hand (`image/*` has no PPM/PGM codec).
* `http` uses `net/http`. Every connection gets its own goroutine, which is the normal Go server
  model. `/shutdown` replies, then calls `Server.Shutdown` on a goroutine. `main` waits for
  the shutdown to finish, so the process exits with code 0.

## Desktop and UI tasks

| Task | Standard-library facility | Notes |
|------|---------------------------|-------|
| `json` | `encoding/json` | `Unmarshal` into typed structs (unknown keys are parsed and skipped), `Marshal` for the output. `notes` is a `*string` so null and "" differ. Code points = `utf8.RuneCountInString`. |
| `csv` | `encoding/csv` | `ReuseRecord` avoids a slice per row. The reader turns CRLF inside quotes into LF. Prices are split at the dot and parsed as integer cents. |
| `fswalk` | `path/filepath.WalkDir` | Does not follow symlinks; `DirEntry.Info()` comes from the directory listing. Empty folders are found by counting children per parent path. |
| `gunzip` | `compress/gzip` | `Header.Name` is FNAME; the reader verifies the CRC-32/size trailer itself (`ErrChecksum`), so the CRC to print is read from the file's last 8 bytes after a verified decode. |
| `ui-window` | `syscall` (Windows only) | GUI tier 3: Win32 STATIC + BUTTON controls. |
| `ui-list` | `syscall` (Windows only) | GUI tier 3: Win32 LISTBOX, `LB_INITSTORAGE` + `LB_ADDSTRING` with `WM_SETREDRAW` off. |

### GUI tier per OS

| OS | Tier | How |
|----|------|-----|
| Windows | 3 | `user32.dll` through the standard library's `syscall` package: `syscall.NewLazyDLL` / `NewProc` load the functions at run time, `syscall.NewCallback` turns a Go function into the window procedure. No cgo, no C compiler and no `golang.org/x/sys` (which is a separate module, not the standard library). `runtime.LockOSThread` keeps the UI on the thread that owns the windows. |
| Linux | unsupported | Go has no GUI toolkit. Xlib can only be reached through cgo, which needs an external C compiler. The Windows code (`syscall.NewLazyDLL`) does not exist on other OSes, and the harness builds one source file per task, so a cgo version could not share that file anyway. |
| macOS | unsupported | Same: AppKit would need cgo plus the Objective-C runtime. |

The sources carry a `//go:build windows` constraint so that `go build` on other OSes says why it
skips them.

On Windows, the 100,000-item `ui-list` run is dominated by the LISTBOX control itself: each
`LB_ADDSTRING` costs roughly 0.2-0.3 ms of CPU inside user32 on the test machine (a WinForms
`ListBox.Items.AddRange` shows the same per-item cost), not by Go's syscall overhead.

## App tasks

The ten `apps` tasks use the standard library plus nothing else; Go's first-party web stack *is*
the standard library (`net/http`, `html/template`).

| Task | Facilities | Notes |
|------|------------|-------|
| `biz-desktop` | `syscall` (Win32), `net/http` client, `net`, `encoding/json` | Windows only (GUI tier 3, as `ui-list`): LISTBOX, EDIT, BS_AUTOCHECKBOX, multi-line EDIT (`\n` ↔ `\r\n`). Customer A over `http.Client` (Transport with `Proxy: nil`), customer B with hand-written HTTP/1.1 over `net.Dial`. The PUT body is a struct, so field order is fixed; `encoding/json` writes `<`, `>`, `&` as `<` etc., which the contract allows. |
| `biz-web` | `net/http`, `html/template`, `encoding/json` | One handler splits the path itself (exact matching). `html/template` escapes contextually (`'` → `&#39;`, `+` → `&#43;`). The form body is decoded by hand (split on `&` and the first `=`, then `url.QueryUnescape`), because `url.ParseQuery` rejects a raw `;`. Records behind a `sync.RWMutex`. |
| `photo-edit` | `syscall` (Win32 + gdi32) | Windows only. Integer filters over `[]byte`, blur as two separable passes with an `[]int32` buffer. The result goes into a 32-bit top-down DIB section, BitBlt-ed in `WM_PAINT`; the centre pixel is read from the DIB section's bits. |
| `orders-api` | `net/http`, `encoding/json`, `regexp` | Bodies are decoded into `map[string]json.RawMessage` first so the raw text of each field can be checked ("integer" = no fraction or exponent). One `sync.Mutex` covers id, state and the journal append; `os.File.Write` is unbuffered, so each line reaches the OS before the reply. |
| `invoice` | `bufio`, `strconv` | int64 money; output lines built with `strconv.Append*` into one reused buffer. |
| `log-analyzer` | `regexp` | The spec's regex unchanged (RE2 syntax covers it). `FindSubmatchIndex` on the scanner's bytes; strings are made only for new map keys. RE2 has no backtracking, so it is predictable but slower than a backtracking engine on this pattern: most of the run time is the regex. |
| `spreadsheet` | `strconv` | Hand-written tokenizer + recursive-descent parser; Kahn's algorithm over the cells (no recursion over cells). `strconv.FormatFloat(v, 'g', 10, 64)` is C's `%.10g`. |
| `chat-server` | `net`, goroutines | One reader goroutine and one writer goroutine per connection; an unbounded per-client outbox (mutex + slice), flushed with `net.Buffers` (writev). Broadcast and the JOIN's `OK` happen under the room lock, so no message can overtake the `OK`. |
| `backup-sync` | `path/filepath.WalkDir`, `crypto/sha256` | Go strings compare by UTF-8 bytes, so `slices.Sort` gives the plan order directly. |
| `sensor-decode` | `io.ReadFull`, hand-written CRC table | 64 KiB chunks into a window buffer; the tail is carried over when fewer than 13 bytes (the largest packet) are left. |

`biz-desktop` and `photo-edit` are Windows-only for the same reason as `ui-window`/`ui-list`
(no GUI toolkit in the standard library; Xlib/AppKit only through cgo).

## Third-party variants

The `src/` rows use the standard library only. These variants use one common third-party module
per need group (the pick list is `docs/superpowers/specs/2026-12-10-third-party-picks.md`), each a
Go module of its own in `src-<variant>/` (`go.mod` + `go.sum` pin every version) with only the
tasks that library changes:

| Variant | Module | Tasks | Why this one |
|---|---|---|---|
| `web-gin` | github.com/gin-gonic/gin v1.12.0 (19 modules linked) | `http`, `biz-web`, `orders-api` | The most-starred Go web framework (89.8k, ahead of Fiber and Echo) |
| `web-echo` | github.com/labstack/echo/v5 v5.4.7 (1 module linked: Echo has no dependencies outside the standard library) | `http`, `biz-web`, `orders-api` | The next common Go web framework after Gin that runs on net/http (Fiber runs on fasthttp); added 2026-12-11 for the GUI/web options score |
| `gui-fyne` | fyne.io/fyne/v2 v2.8.4 (25 modules linked; 26 on Linux, which adds github.com/rymdport/portal) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | The common native-widget Go GUI toolkit (28.9k stars; Wails is a webview framework) |
| `data-decimal` | github.com/shopspring/decimal v1.6.0 | `invoice` | The common Go decimal type. JSON, CSV and regex stay the standard library in Go |

There is no `net` variant (net/http's client is what Go programs use) and no `image` variant (see
the pick list). None of these picks has a last release older than a year.

**Install.** `go build` downloads the pinned modules into a project-local module cache,
`build/go-mod` (`GOMODCACHE`, with `GOFLAGS=-modcacherw` so the folder can be deleted), and
`go build -C src-<variant>` builds the one task file inside the variant's module. The harness's
`set_env` can't expand `{root}`, so the build line is `cmd /c "set GOMODCACHE=...&& go build ..."`
on Windows and `sh -c "GOMODCACHE=... exec go build ..."` elsewhere; that is why each variant
appears twice in `lang.json`. Fyne needs cgo (`CGO_ENABLED=1`) and a C compiler: gcc from winlibs
on Windows, the Xcode command-line tools on macOS, and on Ubuntu `gcc libgl1-mesa-dev xorg-dev`
(approved system packages). The first Fyne build compiles GLFW and takes several minutes; Go's
build cache makes later ones fast.

**What behaves differently.**

* `web-gin` serves Gin's router through a `net/http` `Server`, so `/shutdown` uses
  `Server.Shutdown` as the stdlib row does. Gin's trailing-slash and fixed-path redirects are off;
  `NoRoute` answers unknown paths and, with `HandleMethodNotAllowed` off, other methods too.
  Replies are built first and sent with `c.Data` and an explicit `Content-Length`: Gin's
  `c.JSON` and `c.HTML` stream, and `net/http` would then send any body over 2 KiB chunked.
  Form and query values come from Gin's context, taking the last of a repeated key.
  `orders-api` keeps the stdlib row's raw-JSON checks: `ShouldBindJSON` into `int64` can't tell
  `2` from `2.0` the way the contract's error codes need.
* `web-echo` is the `web-gin` program ported to Echo v5 (handlers take `*echo.Context` and return
  an error). It also runs on a `net/http` `Server` with `Server.Shutdown`. One
  `HTTPErrorHandler` answers every error Echo raises (unknown path, other method) with the spec's
  404, so no not-found route is needed. Replies are sent with `c.Blob` after an explicit
  `Content-Length`; query and form values come from `c.QueryParams()` and `c.FormValues()`,
  taking the last of a repeated key. `orders-api` reads the raw body and keeps the stdlib row's
  JSON checks, as `web-gin` does.
* `gui-fyne` builds the four GUI tasks for Windows, Linux and macOS from one source; the stdlib
  rows are Windows-only. Fyne has no paint-complete event, so the first paint is detected by a
  transparent `canvas.Raster` stacked over the content: the GL painter calls its generator only
  while it paints the window, and the next step then runs through `fyne.Do` after that frame is
  swapped. `ui-list` uses `widget.List`, which is virtual by design (`Length`, `CreateItem`,
  `UpdateItem` callbacks, the same model as an AppKit table data source); values are read back
  through those callbacks. HTTP, JSON and the photo-edit maths are the stdlib row's code.
* `data-decimal` computes every amount as a `decimal.Decimal` (`Round` is half away from zero,
  which is the spec's half-up for these non-negative values). Every operation allocates, so the
  row shows what a decimal type costs where int64 is enough (about 2x the stdlib row's time at
  the default size on Windows).
