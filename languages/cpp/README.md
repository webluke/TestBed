# C++

C++20, built three ways: g++, clang++ and MSVC, all at the usual release level (`-O2` / `/O2`), with no
`-march=native` and no `-ffast-math`.

## Toolchains tested

| Variant | Platforms | Default | Tested with |
|---------|-----------|---------|-------------|
| `gcc`   | Windows (MinGW-w64), Linux | yes | g++ 16.2.0, WinLibs MinGW-w64 UCRT build (Windows 11 x64) |
| `msvc`  | Windows | yes | MSVC 19.44 (Visual Studio 2022 v14.44) |
| `clang` | macOS (default), Linux and Windows (off by default) | macOS only | LLVM clang 21.1.6 (Windows, MSVC target), Apple clang 21 (macOS arm64), clang 21 (Ubuntu 24.04) |
| `mfc`   | Windows (the four GUI tasks) | yes | MSVC 19.44 + MFC 14.44 (Visual Studio 2022), static MFC |

## Installing

* **Windows:** g++: `scoop install mingw-winlibs` (or `winget install BrechtSanders.WinLibs.POSIX.UCRT`).
  MSVC: Visual Studio 2022 or Build Tools with the "Desktop development with C++" workload; the harness
  loads `vcvars64.bat` itself. Clang (optional): `winget install LLVM.LLVM`, or the "C++ Clang tools"
  component of Visual Studio.
* **macOS:** `xcode-select --install` (Apple Clang + libc++).
* **Linux:** `sudo apt install build-essential` (g++), optionally `sudo apt install clang`.

## Build notes

* Each task is one file: `g++ -O2 -std=c++20 -o task task.cpp`; MSVC uses
  `cl /O2 /std:c++20 /EHsc /permissive-`.
* Windows g++ builds add `-static`, which links libstdc++ and libgcc into the `.exe` (otherwise it needs
  `libstdc++-6.dll` etc. on `PATH`). MSVC links its static runtime (`/MT`) by default.
* Windows builds link `ws2_32` (Winsock, used only by the network tasks), `user32` + `gdi32` (used only by the GUI tasks)
  and `winhttp` (used only by `biz-desktop`).
  An import library that a program doesn't reference adds nothing to the `.exe`.
* Clang on Windows targets the MSVC ABI (Visual Studio STL and linker), so that variant loads the
  Visual Studio environment. `clang` is the default on macOS only.

## Design decisions

* **Idiomatic modern C++, standard library only:** `std::vector`, `std::unordered_map`,
  `std::string_view`, `std::sort`, `<fstream>`, RAII everywhere, no manual `new`/`delete`.
* `wordfreq`: the file is read into one `std::string`, lower-cased in place, and counted in a
  `std::unordered_map<std::string_view, int64_t>` whose keys point into that buffer (no per-word
  allocation). The results are sorted with `std::sort` and a lambda.
* `sort`: `std::vector::push_back` (after `reserve`) and `std::sort`, whose comparison is inlined,
  unlike C's `qsort`.
* `primes`: `std::vector<std::uint8_t>`, not the bit-packed `std::vector<bool>` proxy container.
* `fileio`: the CRC-32 table comes from a `constexpr` function, so the compiler builds it at compile
  time. It is the same hand-written algorithm; there is no library CRC.
* `matmul`: a small `Matrix` type over one flat `std::vector<double>`, `i-k-j` loop order. Output uses
  `printf("%.6f")`: `std::format` would also work, but floating-point `std::format` is still missing from
  some shipped standard libraries (older Apple libc++).
* `http`: the C++ standard has no networking (the Networking TS was never adopted), so the server uses
  the **operating system's socket API** (Winsock2 / POSIX sockets), wrapped in a small move-only RAII
  `Socket` class. It is a single-threaded blocking `accept` loop that reads until `\r\n\r\n`, sends
  headers + body in one `send`, and closes the connection.
* 64-bit integers (`std::int64_t`) for every sum; files are opened with `std::ios::binary`.
* **GUI link flags on Linux and macOS.** `-lX11` (Linux) and `-framework AppKit -lobjc` (macOS) must not be linked
  into the other tasks (AppKit would slow down every start-up, and a machine without the X11 development package
  could not build anything). Those variants therefore run the compiler through a one-line `sh -c` that appends
  the flags only for the GUI tasks (`ui-*`, `photo-edit`, `biz-desktop`); the command line is otherwise identical.

## Desktop and GUI tasks

| Task | How | Standard library? |
|------|-----|-------------------|
| `json` | Hand-written RFC 8259 recursive-descent parser into `std::variant<nullptr_t, bool, double, std::string, Array, Object>` (`Array`/`Object` are `std::vector`s of the still-incomplete `Value`). Number grammar checked by hand, converted with `std::strtod` (floating-point `std::from_chars` is missing from older Apple libc++). Aggregation uses `std::unordered_set` / `std::unordered_map` with `string_view` keys into the tree. | No: no JSON in the C++ standard library |
| `csv` | Hand-written RFC 4180 `CsvReader` returning `std::string_view` fields into the file buffer (quoted fields un-escaped in place). Categories in a `std::map` (sorted, byte order), customers in a `std::unordered_map`. Exact integer cents. | No: no CSV reader |
| `fswalk` | `std::filesystem::recursive_directory_iterator`, `directory_entry::file_size`, `std::filesystem::is_empty`; names via `path::u8string()` (UTF-8 on every OS). | **Yes** |
| `gunzip` | Hand-written inflate class (stored / fixed / dynamic blocks; 9-bit lookup tables plus a canonical slow path), gzip framing, `constexpr` CRC-32 table as in `fileio`. | No: no compression in the standard library |
| `ui-window` | GUI **tier 3** everywhere: Win32 `STATIC` + `BUTTON` (Windows), AppKit via the Objective-C runtime (macOS; a variadic `send<R>(obj, "sel:", args...)` template casts `objc_msgSend` to each call's exact type), Xlib child windows (Linux). | No GUI in standard C++ |
| `ui-list` | Tier 3: Win32 `LISTBOX` filled with `LB_ADDSTRING` (redraw off, `LB_INITSTORAGE`) on Windows; `NSTableView` with a run-time data-source class on macOS. **Not on Linux**: Xlib has no list control, Xt/Athena/Motif are separate libraries, and a hand-made list widget is not allowed. | No GUI in standard C++ |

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

## GUI toolkit variant: MFC (`mfc`, Windows)

A second UI system for the four GUI tasks (sources in `src-mfc/`): **MFC**, Microsoft's C++ class library
over Win32, GUI **tier 2** (the platform SDK's class library). It is not third-party, but it is an optional Visual
Studio component: install "C++ MFC for latest v143 build tools (x86 & x64)"
(`Microsoft.VisualStudio.Component.VC.ATLMFC`); the variant uses the same `cl` and developer environment as `msvc`.

* Code only, no `.rc` resource file: a `CWinApp` subclass whose `InitInstance` creates a `CFrameWnd` subclass
  (label `CStatic` + `CButton`, or a `CListBox`), shows and paints it (`UpdateWindow`, then pending messages through
  `AfxPumpMessage`), prints the texts read back from the controls and destroys the frame; MFC then posts `WM_QUIT`
  and `Run()` returns 0.
* `ui-list` fills the `CListBox` exactly like the Win32 version: `SetRedraw(FALSE)`, `InitStorage`, `AddString` per
  line, `SetCurSel(N / 2)`. `CListBox` is a thin wrapper of the Win32 `LISTBOX`, so the desktop-hook slowdown noted
  above applies to it too.
* `photo-edit`: the Win32 program's pixel maths (with `(std::min)` against the `min` macro). A `CImage`
  (`Create(w, -h, 24)`, a top-down DIB section filled through `GetBits`/`GetPitch`) is `BitBlt`ed in the frame's
  `OnPaint`; the centre pixel is read back with `CImage::GetPixel`.
* `biz-desktop`: the Win32 program's JSON, validation, WinHTTP client (customer A) and Winsock exchange (customer B),
  with an MFC form: `CListBox` (`InitStorage` + `SetRedraw(FALSE)`), `CStatic`, five `CEdit`s (the multi-line notes
  edit converts `\n` to `\r\n` and back), a check-box `CButton` and a Save `CButton` wired with `ON_BN_CLICKED`.
* **Static MFC:** no `_AFXDLL`, static CRT (`/MT`, `cl`'s default), MFC's `uafxcw.lib` chosen by its own
  `#pragma comment(lib)`. The `.exe` (about 2.6 MB) depends only on Windows system DLLs, so the artifact size is what
  ships. Shared MFC (`/MD /D_AFXDLL`) would give a small `.exe` that needs `mfc140u.dll` and the VC++ runtime from the
  redistributable.
* The program is linked `/SUBSYSTEM:CONSOLE /ENTRY:wWinMainCRTStartup`: a console program (stdout works) whose entry is
  MFC's own `wWinMain`, so the normal `CWinApp` life cycle runs.

## App tasks

Standard C++ where the standard library has it (`std::regex`, `std::filesystem`, `std::thread`, containers,
`<charconv>`); the operating system's API for sockets, the HTTP client and the GUI; hand-written code for JSON and
SHA-256. One file per task.

| Task | How | Notes |
|------|-----|-------|
| `invoice` | The CSV is split into `std::string_view`s; `std::unordered_map` lookups, `std::sort`, `std::from_chars` / `std::to_chars` for exact int64 cents. | |
| `sensor-decode` | Chunked `std::ifstream::read`, a `constexpr` CRC-32 table, fixed-point formatting by hand. | |
| `log-analyzer` | **`std::regex`** (ECMAScript) with the spec's expression and `std::regex_match`, as the spec asks for the standard library's regex. | `std::regex` is slow: 3.4–3.8 s (libstdc++), 7.9 s (libc++), 9.6 s (MSVC) at the default size, against about 0.3 s for C's hand-written parser |
| `spreadsheet` | Recursive-descent parser (one member function per grammar rule) into a `std::unique_ptr<Node>` tree; refs resolved and ranges expanded at parse time; Kahn's algorithm with a `std::deque` (no recursion over cells); `%.10g` through `std::snprintf`. | |
| `backup-sync` | `std::filesystem::recursive_directory_iterator`, `path::generic_u8string()` (UTF-8, `/` on every OS), `std::ifstream`/`std::ofstream` and `create_directories` through `path` (wide API on Windows); SHA-256 by hand (no standard-library SHA-256). | |
| `chat-server` | OS sockets; thread per connection: a reader `std::thread` and a writer `std::thread` per client with an unbounded `std::string` outbox (mutex + condition variable), broadcast and JOIN's `OK` queued under the room's mutex. Threads are detached and hold a `std::shared_ptr` to the client, whose destructor closes the socket, so no thread ever touches a closed handle. SHUTDOWN waits for its BYE, shuts down every connection and wakes `accept` with a connection to itself. | |
| `orders-api` | OS sockets, one detached `std::thread` per connection (5 s receive timeout); the `json` task's parser with `Number{text, is_int}` instead of `double`, so `2.0`/`2e0` are rejected as integers; one `std::mutex` around id, state and the journal line (`std::ofstream` + `flush()` before the reply). | |
| `biz-web` | Same server and parser; customers in a `std::vector` sorted by id (`std::lower_bound`) behind a `std::mutex`; pages built with `std::string` appends, HTML-escaping `& < > " '`. | |
| `photo-edit` | Integer maths over `std::vector<std::uint8_t>` (separable blur into a `std::vector<std::int32_t>`); a `PhotoWindow` class per OS as in `ui-window`: Win32 DIB section, AppKit `NSBitmapImageRep`, Xlib `XImage`; the pixel is read back from that object. | |
| `biz-desktop` | A `Form` class per OS with one interface: Win32 LISTBOX/EDIT/check box, or AppKit `NSTableView`/`NSTextField`/`NSTextView` via the objc runtime. Customer A through WinHTTP (no proxy) or `NSURLSession` (a block, which Apple clang compiles in C++, plus a dispatch semaphore); customer B with hand-written HTTP/1.1 over sockets. | **Not on Linux** (no list control in Xlib, as `ui-list`) |

* **`BENCH_HOLD_MS`** (screenshots only): every GUI program keeps its window up that many milliseconds after printing,
  with the toolkit's loop running - a Win32 thread timer whose id the loop matches, an `NSDate` deadline for
  `nextEventMatchingMask:untilDate:`, `select()` on the X connection, and in the MFC variant a `CWnd::SetTimer` on the
  frame whose `OnTimer` destroys it while `CWinApp::Run()` keeps pumping. Unset or empty changes nothing.

## Third-party variants

The `src/` rows use the C++ standard library and the OS API only. These variants use one common
library per need group (the pick list is `docs/superpowers/specs/2026-12-10-third-party-picks.md`);
each has its own `src-<variant>/` folder with only the tasks that library changes, and the rest of
each file (JSON parser, order store and journal, money code, the stdlib GUI) is the stdlib row's
code.

| Variant | Library | Tasks | Why this one |
|---|---|---|---|
| `web-cpp-httplib` | cpp-httplib 0.70.0 (header-only) | `http`, `biz-web`, `orders-api` | The most-starred C++ HTTP library (17.0k, ahead of Drogon and Crow) |
| `web-drogon` | Drogon 1.9.14 + trantor 1.5.29, jsoncpp 1.9.8, zlib 1.4 (built from source, static) | `http`, `biz-web`, `orders-api` | The second C++ web framework (14.5k ★), the full framework of the three; added 2026-12-11 for the GUI/web options score |
| `net-cpp-httplib` | cpp-httplib 0.70.0 (`httplib::Client`) | `biz-desktop` | The same library's client; cpr only wraps libcurl |
| `gui-qt` | Qt 6.12.1 (qtbase: Core, Gui, Widgets, Network) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | The most common C++ desktop toolkit |
| `gui-wx` | wxWidgets 3.3.4 (base, net, core) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | The second C++ desktop toolkit (7.3k ★), and the one that wraps each platform's native controls; added 2026-12-11 for the GUI/web options score. Windows, macOS and Linux (wxGTK over GTK 3, after the owner approved `libgtk-3-dev` on 2026-12-12) |
| `data-nlohmann-csvparser` | nlohmann/json 3.12.0 ⚠ + vincentlaucsb/csv-parser 5.9.1 (header-only) | `json`, `csv`, `invoice` | nlohmann is the most-starred C++ JSON library (51.2k); csv-parser is a maintained RFC 4180 reader. ⚠ nlohmann's last release (2025-04-11) is over a year old |
| `image-opencv` | OpenCV 5.1.0 (core, imgproc, imgcodecs; built from source) | `image`, `photo-edit` | The standard C++ image library (92.0k) |

There is no regex pick: `std::regex` is the standard library's.

**Install.** `sh languages/cpp/deps/install.sh` (Git Bash on Windows) vendors the three header-only
libraries into `build/deps/cpp/include` (pinned versions and SHA-256 in the script) and installs Qt
6.12.1 into `build/qt/6.12.1/<arch>`. On Linux and macOS that is aqtinstall 3.3.0 in a venv under
`build/deps/cpp/` (Linux: `linux_gcc_64` plus its ICU 73.2 archive; macOS: `clang_64`). Where
`python3-venv` is missing (Ubuntu 24.04 without it), aqtinstall is installed into
`build/deps/cpp/venv-aqt-<os>` with `pip --target` instead. aqtinstall 3.3.0 cannot read the Windows
repository layout of Qt 6.8 and later, so on Windows `languages/cpp/deps/qt_windows.py` fetches the
same qtbase archive for `win64_msvc2022_64` and checks Qt's SHA-1 and a pinned SHA-256.
`sh languages/cpp/deps/opencv.sh` builds OpenCV 5.1.0 statically into `build/opencv/<os>` with the
stdlib row's compiler (winlibs g++, g++, Apple clang++): only `core`, `imgproc` and `imgcodecs`
(which also install `geometry`, `flann` and OpenCV's bundled zlib 1.3.2 and HarfBuzz 14.2.1, all
listed in `third_party`), only the PNM codec, and no IPP, OpenCL or parallel back-end. On Windows it
uses winlibs' CMake and Ninja; Linux and macOS have no system CMake, so the script puts the pinned PyPI
wheel `cmake==4.5.1` into `build/deps/cpp/cmake-<os>`. Nothing is installed system-wide. Qt's Linux
`xcb` plugin needs `libxcb-icccm4` and `libxcb-keysyms1`, which are not on the approved list; see the
`gui-qt` note below.
`sh languages/cpp/deps/drogon.sh` builds Drogon 1.9.14 statically into `build/drogon/<os>` the
same way (same compilers and CMake): trantor 1.5.29 is unpacked into Drogon's empty submodule
folder and built with it, jsoncpp 1.9.8 and zlib 1.4 are built first, and only the HTTP server is
built (no ORM, `drogon_ctl`, Brotli, YAML config, c-ares or TLS). Linux links the system `libuuid`
(`uuid-dev`, which was already installed on the WSL machine but is not on the pick list's approved
packages: the owner needs to approve it); macOS has it in libSystem, Windows uses Rpcrt4. On macOS trantor's
`-Werror` meets an Apple clang 21 warning about an ignored `[[nodiscard]]` result, so that one
warning is built with `-Wno-error=unused-result`.
`sh languages/cpp/deps/wxwidgets.sh` installs wxWidgets 3.3.4 into `build/wx/3.3.4/<os>`. On
Windows it unpacks the wxWidgets project's own prebuilt MSVC binaries (headers, the `vc14x_x64`
Dev and ReleaseDLL archives, SHA-256 pinned; 7-Zip unpacks them), the same compiler as `gui-qt`.
On macOS it builds the source release with the pinned CMake wheel as static libraries (wxOSX/Cocoa,
with wxWidgets' bundled image, zlib, expat and PCRE2 copies; no web view, media, OpenGL or STC),
and the build line takes its flags from the installed `wx-config`. On Linux the same build makes
wxGTK, which needs `libgtk-3-dev` and `libcurl4-openssl-dev` (both approved; the script stops if
either is missing). The static `wx-config --libs` leaves out libcurl, which `wxWebRequest` needs,
so the Linux build line adds `-lcurl` itself.

**What behaves differently.**

* `web-cpp-httplib` serves through `httplib::Server` and its router (exact paths and full-match
  regexes for ids) on its default thread pool, like the stdlib rows' thread per connection. An
  error handler gives unrouted requests the spec's 404 body; a pre-routing handler sends `HEAD`
  there too, because httplib routes `HEAD` to the `GET` handlers. `req.params` merges the query
  and the url-encoded form; the last value of a repeated key wins, as in the stdlib row.
  `/shutdown` calls `svr.stop()` from its handler. The driver sends `Connection: close`, so there is
  still one connection per request.
* `web-drogon` registers the handlers with `app().registerHandler` (exact paths) and
  `registerHandlerViaRegex` (the id paths; the id is the handler's argument) and runs one event
  loop per I/O thread (`setThreadNum(0)`: one per CPU) instead of a thread per connection. Drogon
  matches paths case-insensitively, answers `HEAD` with the `GET` handler and falls back to
  serving files from the working directory, so `contract_routing()` narrows it: a pre-routing
  advice answers `HEAD`, a trailing `/` and upper-case letters with 404, `setFileTypes({})` serves
  no files, and the default handler and custom error handler turn Drogon's 403, 404 and 405 into
  the spec's 404. Query and form values share one parameter map (the last value of a repeated key
  wins). `orders-api` reads the raw body and keeps the stdlib row's JSON parser rather than
  Drogon's jsoncpp, so the checks keep their order and codes. `/shutdown` writes its response
  from the I/O thread and then calls `app().quit()`.
* `net-cpp-httplib` sends customer A through `httplib::Client` (one connection per request, no
  proxy lookup); customer B stays hand-written HTTP/1.1, as the spec asks. The GUI half is the
  stdlib row's, so there is no Linux row (`gui-qt` covers Linux). MinGW needs
  `-D_WIN32_WINNT=0x0A00` for httplib's `CreateFile2` call.
* `gui-qt` builds the four GUI tasks for Windows (MSVC, the kit Qt ships for Windows), Linux and
  macOS from one source, so it also covers the Linux `ui-list` and `biz-desktop` rows that Xlib
  cannot. There is no `moc` step (no `Q_OBJECT` classes). Painted = the window's first
  `QEvent::Paint`, through an event filter. `ui-list` uses a `QListView` over a `QStringListModel`
  with `uniformItemSizes`. `photo-edit` puts a `QImage` (RGB888) into a `QLabel` and reads the pixel
  back from the label's pixmap. `biz-desktop` uses a `QFormLayout` with customer A over
  `QNetworkAccessManager` (proxy off) and customer B as hand-written HTTP/1.1 over a `QTcpSocket`.
  On Windows `windeployqt` copies the Qt DLLs and the platform and style plugins next to the `.exe`
  (counted in the artifact); Linux and macOS link `build/qt` through an rpath. On Linux the row sets
  `QT_QPA_PLATFORM=wayland;xcb`, so Qt uses the Wayland compositor where there is one (WSLg) and X11
  otherwise, which needs the two `libxcb` packages above.
* `gui-wx` builds the four GUI tasks from one source with wxWidgets' native controls (Win32,
  Cocoa, GTK 3). `wxEntry` runs the app; from its main loop each program runs once, driving a nested
  `wxGUIEventLoop` with `Dispatch` until the paint, as the Qt row does with `processEvents` (on
  macOS the main loop also finishes launching the Cocoa application, which a custom `OnRun` would
  skip: the window then never paints). Painted = the first `wxEVT_PAINT` of the label
  (`ui-window`; on GTK the panel's, since a GtkLabel has no window of its own and gets no paint
  event, and GTK draws the panel's children in the same pass), of the list's row window (`ui-list`, `biz-desktop`) or of the image window
  (`photo-edit`), then the events ready at that moment are handled too (`DispatchTimeout(0)`; on
  Windows the other controls are child windows with their own paint messages). wxPanel gets no
  paint event on macOS, so it is not watched. `ui-list` and `biz-desktop` use a virtual
  `wxListCtrl` (`wxLC_REPORT | wxLC_VIRTUAL`, one column, no header), wxWidgets' control for long
  lists: a native list view in owner-data mode on Windows, wxWidgets' generic list on macOS and Linux.
  `photo-edit` copies the RGB bytes into a `wxImage`, draws the `wxBitmap` 1:1 in a paint handler
  and reads the pixel back from that bitmap. `biz-desktop` uses a `wxFlexGridSizer` form, customer
  A over `wxWebRequest` (WinHTTP on Windows, NSURLSession on macOS, libcurl on Linux; proxy disabled; each request
  waits in a nested loop for its state event) and customer B as hand-written HTTP/1.1 over a
  blocking `wxSocketClient`. On Windows the three DLLs are copied next to the `.exe` (counted in
  the artifact), and `wx.rc` embeds wxWidgets' common-controls 6 and per-monitor-v2 DPI manifest.
* `data-nlohmann-csvparser`: `json` parses into an `nlohmann::json` DOM and writes an
  `nlohmann::ordered_json` with `dump()`. `csv` and `invoice` read through `csv::CSVReader` with an
  explicit RFC 4180 format (no delimiter guessing), built with `CSV_ENABLE_THREADS=0` so the reader
  does not start its read-ahead thread (the batch tasks are single-threaded).
* `image-opencv` reads and writes with `cv::imread` / `cv::imwrite` (BGR order in memory; the
  window gets an RGB copy from `cvtColor`, a pure channel swap). `image` keeps the grayscale
  weights and the `/ 9` hand-written and takes the 3×3 sums from
  `cv::boxFilter(..., CV_32S, normalize=false, BORDER_REPLICATE)`. `photo-edit` uses `cv::LUT` for
  brightness and contrast, and `cv::sepFilter2D` with the `[1 4 6 4 1]` kernel into `CV_32F` and
  `BORDER_REPLICATE` for the blur sums (every sum is an integer below 2^24, so float is exact); the
  rounding `(s + 128) >> 8` is by hand and the crop is a ROI. OpenCV's default border mode
  (`BORDER_REFLECT_101`) would give different edge pixels from the spec's edge copy.
