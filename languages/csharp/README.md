# C#

Tested with the **.NET SDK 11.0.100** (default `dotnet` on the test machine) targeting **net11.0**
(runtime 11.0.x) on Windows 11 x64, Ubuntu 24.04 and macOS. Native AOT linked with MSVC `link.exe` 14.52 (Visual Studio 18) on Windows.
Any .NET SDK >= 11 builds it.

## Install

| OS | Command |
|----|---------|
| Windows | `winget install Microsoft.DotNet.SDK.10` (Native AOT also needs Visual Studio or Build Tools with the "Desktop development with C++" workload) |
| macOS | `brew install --cask dotnet-sdk` (Native AOT also needs Xcode command line tools: `xcode-select --install`) |
| Linux | `sudo apt install dotnet-sdk-10.0` (Native AOT also needs `clang zlib1g-dev`) |

## Build and run

All tasks share one tiny project, [`Bench.csproj`](Bench.csproj). The task is chosen with
`-p:BenchTask=<task>`, which compiles only `src/<task>.cs` into an assembly named `<task>`:

```
dotnet build   languages/csharp/Bench.csproj -c Release -p:BenchTask=primes --artifacts-path <out>/work -o <out>/bin
dotnet publish languages/csharp/Bench.csproj -c Release -p:BenchTask=primes -p:PublishAot=true --artifacts-path <out>/work -o <out>/bin
```

`--artifacts-path` puts `obj/` (and the publish step's intermediate `bin/`) inside the per-task
build folder, so builds of different tasks never share state and nothing is written next to the
sources.

Variants:

* `jit` (default): framework-dependent Release build, run through the generated apphost
  (`<task>.exe`). The artifact is the output folder (apphost + IL `.dll` + `.deps.json` +
  `.runtimeconfig.json`, ~170 KB); the shared .NET runtime is not counted. Tiered compilation and
  dynamic PGO are left at their defaults (on).
* `aot` (default): Native AOT publish, a single self-contained native executable (~0.9 MB for
  `hello`). On Windows the variant loads the Visual Studio developer environment (`"env": "msvc"`)
  and passes `-p:IlcUseEnvironmentalTools=true`, so the ILCompiler uses that `link.exe`. (Its own
  `findvcvarsall.bat` probe broke on the test machine: VS 18's `vcvarsall.bat` runs a bare
  `vswhere.exe` that is not on PATH.) Linux and macOS use the ILCompiler's normal clang detection.

## Design notes

* **Standard library only**: no `PackageReference`. The AOT variant restores the
  `Microsoft.DotNet.ILCompiler` toolchain package, which the SDK requests itself for `PublishAot`. It
  is the compiler, not a library the code uses. ASP.NET Core is a separate shared framework, so the
  original 14 tasks don't use it; the app tasks may use first-party frameworks and `biz-web` /
  `orders-api` do (see "App tasks" below).
* **Why net11.0**: it is the current .NET release, every test machine has its SDK, and it is the
  .NET the harness itself uses. (Targeting the older LTS, net10.0, made the JIT build run on .NET 10
  on Windows but roll forward to 11 on machines without a 10 runtime, so the machines were not
  comparable.) `RollForward=Major` still lets the JIT build run where only a newer runtime exists.
* Project settings: `InvariantGlobalization=true` (no ICU load at start-up; output is
  culture-invariant anyway, and the AOT console template sets it too), `DebugType=none` (no `.pdb`
  in the artifact), `IsAotCompatible=true` (trim/AOT analyzers on; there are no warnings).
* Modern C#: top-level statements, `Span<T>` row slices, `u8` literals, primary constructors.
  Numbers are parsed and formatted with `CultureInfo.InvariantCulture`.
* `primes`: `bool[]` with `Span.Fill(true)`; `matmul`: flat `double[]`, i-k-j loop over span rows
  (scalar; no `Vector<T>`).
* `sort`: `List<int>.Add` then `List<int>.Sort()` (introsort).
* `wordfreq`: one pass over the bytes. `Dictionary<string,int>` is probed through
  `GetAlternateLookup<ReadOnlySpan<char>>()` with `CollectionsMarshal.GetValueRefOrAddDefault`, so a
  string is allocated only for each new distinct word.
* `fileio`: hand-written CRC-32 (`System.IO.Hashing` is a NuGet package anyway); `FileStream` with a
  64 KiB buffer.
* `image`: hand-parsed PPM header, separable blur over flat arrays.
* `http`: `System.Net.HttpListener` bound to `http://127.0.0.1:<port>/`. This works without admin
  rights on Windows; only `http://+:port/` wildcards need `netsh http add urlacl`. On Windows it
  sits on the kernel HTTP.sys driver, so request parsing happens in the kernel and is partly not
  counted as process CPU. On Linux and macOS it is a managed implementation. An async accept loop
  dispatches each request to the thread pool; `/shutdown` replies, then completes a
  `TaskCompletionSource` that stops the listener so `Main` returns 0.

## Desktop and GUI tasks (json, csv, fswalk, gunzip, ui-window, ui-list)

| Task | Standard-library facility | Windows | Linux | macOS |
|------|---------------------------|---------|-------|-------|
| `json` | `System.Text.Json`: `JsonDocument` (DOM) + `Utf8JsonWriter` | yes | yes | yes |
| `csv` | none in the BCL: a ~45-line RFC 4180 parser in `src/csv.cs` | yes | yes | yes |
| `fswalk` | `DirectoryInfo.EnumerateFileSystemInfos` + `EnumerationOptions` | yes | yes | yes |
| `gunzip` | `System.IO.Compression.GZipStream` (zlib) | yes | yes | yes |
| `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | Windows Forms (the `jit` and `aot` rows), **GUI tier 2** | yes | unsupported | unsupported |

* `json`: reflection-free APIs only (`JsonSerializer` with reflection would not work under Native AOT;
  a source-generated context would be the other option). Note lengths are counted in code points with
  `string.EnumerateRunes()`, since .NET strings are UTF-16. Names are ordered with
  `StringComparer.Ordinal` (UTF-16 order; equal to code-point order for this data, which has no astral
  characters in city/category/customer names).
* `csv`: the base library has no CSV reader (`Microsoft.VisualBasic.FileIO.TextFieldParser` exists in
  the shared framework, but it is VB's runtime library; the VB entry uses it). The parser works over the
  whole file as one string and slices fields out of it; money is integer cents.
* `fswalk`: `EnumerationOptions.AttributesToSkip = 0` matters: the default skips Hidden/System entries,
  and on Linux/macOS .NET marks dot-files as Hidden. `FileInfo.Length` comes from the directory listing
  (no extra `stat` per file on Windows). Reparse-point folders are not entered.
* `gunzip`: the header is parsed by hand for `FNAME` (GZipStream does not expose it); GZipStream then
  decompresses the whole member. It runs zlib in gzip mode, which verifies the trailer CRC-32 and size
  itself and throws `InvalidDataException` (with a generic "unsupported compression method" message) on a
  mismatch; the program reports that and exits 1. The printed CRC is the trailer's. Newlines are counted
  with the vectorised `Span<byte>.Count`.
* GUI: WinForms is in the `Microsoft.WindowsDesktop.App` shared framework that ships with the Windows
  .NET runtime (no NuGet). `Bench.csproj` switches to `net11.0-windows` + `UseWindowsForms` **only when
  `BenchTask` starts with `ui-`**, so the other twelve tasks build exactly as before on every OS. Both
  programs use an explicit `[STAThread] Main` and stay console-subsystem executables so stdout reaches
  the harness. First paint = the `Shown` event, then `Refresh()` + `Application.DoEvents()`.
  WinForms is Windows-only, so the stdlib rows of the GUI tasks are `platforms: ["windows"]`.
  Microsoft's cross-platform UI, .NET MAUI (a workload plus Microsoft NuGet packages, so
  first-party), runs them on macOS in the `gui-maui` variant below; nothing first-party targets
  Linux (Avalonia, the third-party `gui-avalonia` variant, does). Raw P/Invoke to libX11/AppKit
  (tier 3) would be possible but was not done.
* **Native AOT + WinForms**: Microsoft does not support trimming/Native AOT for WinForms yet (the SDK
  stops with NETSDK1175). `Bench.csproj` sets `_SuppressWinFormsTrimError=true` for the ui tasks; the
  ILCompiler then reports only framework-internal warnings (IL3053 for System.Windows.Forms,
  System.Windows.Forms.Primitives, System.Private.Windows.Core, System.Formats.Nrbf; IL3000 in two
  WinForms members), none in our code. Both forms run correctly; the executable is ~14 MB.
* `ui-list`: `ListBox.Items.AddRange` between `BeginUpdate`/`EndUpdate` (WM_SETREDRAW off) after the
  native control is created (`box.Handle`). Items added *before* the handle exists are pushed into the
  native LISTBOX at Show time without redraw off, which was 5-90x slower on the test machine. WinForms'
  ListBox has no virtual (`LBS_NODATA`) mode, so 100,000 items means 100,000 `LB_ADDSTRING` messages.
  On the test machine that costs 0.4-1.6 ms per item (also for the plain C/Win32 version), which looks
  like per-item accessibility/WinEvent overhead from other desktop software rather than .NET.

## App tasks (biz-desktop … sensor-decode)

All ten build with the same `Bench.csproj` and run in both variants (`jit` and Native AOT `aot`);
`Bench.csproj` switches on extra framework pieces per task only:

| Task | First-party tools | Windows | Linux | macOS |
|------|-------------------|---------|-------|-------|
| `biz-desktop` | Windows Forms + `HttpClient` + `Socket` | yes | unsupported | `gui-maui` only |
| `photo-edit` | Windows Forms `PictureBox` + `System.Drawing.Bitmap` | yes | unsupported | `gui-maui` only |
| `biz-web`, `orders-api` | ASP.NET Core minimal APIs (Kestrel) | yes | yes | yes |
| `invoice`, `log-analyzer`, `spreadsheet`, `chat-server`, `backup-sync`, `sensor-decode` | base class library | yes | yes | yes |

* **ASP.NET Core rather than `HttpListener`** for `biz-web` and `orders-api`: the app tasks allow
  first-party frameworks, and ASP.NET Core is what a C# developer writes a web app or REST service
  with today (Microsoft recommends against `HttpListener` for new code). It is the
  `Microsoft.AspNetCore.App` shared framework that the .NET SDK and runtime installers include
  (`<FrameworkReference>`, no NuGet package). Both use `WebApplication.CreateSlimBuilder` (the
  Native AOT-friendly host) with logging providers cleared. `EnableRequestDelegateGenerator=true` is
  set for both variants (the SDK turns it on only for `PublishAot`), so the minimal-API endpoints are
  source-generated in both and the trim/AOT analyzers report nothing. JSON uses a
  System.Text.Json source-generated context (snake_case naming; property order = field order).
  Native AOT publish restores the `Microsoft.AspNetCore.App.Runtime` pack for the RID, like the
  ILCompiler pack. AOT executables are ~9 MB; the JIT artifact does not count the shared
  framework, like the .NET runtime.
* ASP.NET Core routing matches paths case-insensitively and ignores a trailing `/`; the specs match
  paths exactly, so both apps have a three-line middleware that sends such paths to the 404
  handler. A request that matches a route with another method (405 in ASP.NET Core) also becomes the
  spec's 404 through `UseStatusCodePages`.
* `biz-web`: pages are built with `StringBuilder` + `WebUtility.HtmlEncode`. Razor Pages / MVC
  would be the heavier ASP.NET Core options but rely on runtime reflection and are not supported
  under Native AOT. Customers are immutable records in an array; a save replaces the element.
  Form posts: `HttpRequest.ReadFormAsync`.
* `orders-api`: request bodies are parsed with `JsonDocument` so the strict checks (`2` is an
  integer, `2.0`/`2e0`/`"2"` are not) look at the raw tokens; one `Lock` guards state and journal;
  the journal is a `FileStream` with `Flush()` (to the OS, no fsync) after every line.
* `biz-desktop`: a `Form` subclass with a `ListBox` and the edit form; the scripted edits run in an
  async `Shown` handler after the first paint, so every `await` returns to the UI thread through
  WinForms' `SynchronizationContext`. `HttpClient` for A (`StringContent`, so the PUT has a
  `Content-Length`), a `Socket` with a hand-written HTTP/1.1 exchange for B. The multi-line
  `TextBox` uses `\r\n`, converted on the way in and out.
* `photo-edit`: brightness + contrast as one 256-entry tone curve, separable integer blur over the
  whole image, crop; the result is a 24bpp `Bitmap` (filled through `LockBits`, BGR rows) in a
  `PictureBox`; the centre pixel is read back with `Bitmap.GetPixel`.
* `invoice`: money is `System.Decimal`, the type C# uses for money (exact base 10). The half-up
  steps are `Math.Round(x, n, MidpointRounding.AwayFromZero)` (all values are >= 0; the default
  banker's rounding would be wrong). The invoices file is byte-identical to the spec's integer
  formulas (checked by SHA-256 on both sizes).
* `log-analyzer`: `[GeneratedRegex]`, so the matcher is C# generated at build time and compiled in
  both variants (`RegexOptions.Compiled` falls back to the interpreter under Native AOT). Anchored
  with `\A ... \z`, because .NET's `$` also matches before a final `\n`.
* `spreadsheet`: hand-written recursive-descent parser into sealed records; ranges are resolved to
  the defined cells at parse time; Kahn's algorithm with a `Queue<int>`; `"g10"` is C's `%.10g`
  (only `-0` needs a special case).
* `chat-server`: async, no thread per connection: `TcpListener`, one `ReadLineAsync` loop per
  connection, an unbounded `Channel<string>` plus an async write loop per client (a slow reader
  never blocks its room), a lock per room around the broadcast and the join.
* `backup-sync`: `Directory.EnumerateFiles` (recursive, `AttributesToSkip = 0`),
  `SHA256.HashData(Stream)` (the OS crypto library underneath), `File.Copy`.
* `sensor-decode`: `Stream.ReadAtLeast` in 64 KiB chunks into one buffer with a carry-over of fewer
  than 13 bytes; `Span.IndexOf` skips to the next sync byte; table-driven CRC-16; `BinaryPrimitives`.

## GUI toolkit variants: `wpf`, `winui3` and `gui-maui`

Three more Microsoft UI systems run the GUI tasks as separate variants. Each has its own project
file and source folder, so `Bench.csproj` and `src/` are untouched. All are code-only (no XAML) and
first-party: the NuGet packages they need are Microsoft's, listed as `first_party` in `lang.json`.

| Variant | Toolkit | Tasks | Project / sources | Packages | Artifact (output folder) |
|---------|---------|-------|-------------------|----------|--------------------------|
| `wpf` | WPF (`Microsoft.WindowsDesktop.App` shared framework), GUI tier 2 | the four GUI tasks | [`Wpf.csproj`](Wpf.csproj), `src-wpf/` | none | ~170 KB; the shared runtime is not counted |
| `winui3` | WinUI 3 from the Windows App SDK 2.4 | the four GUI tasks | [`WinUI3.csproj`](WinUI3.csproj), `src-winui3/` | `Microsoft.WindowsAppSDK` (NuGet, first-party) | ~38 MB, see below |
| `gui-maui` | .NET MAUI 11: WinUI 3 on Windows, Mac Catalyst on macOS | the four GUI tasks | [`GuiMaui.csproj`](GuiMaui.csproj), `src-gui-maui/` | `Microsoft.Maui.Controls` 11.0.0 and what it brings (Windows App SDK 2.5.1, Win2D, WebView2, `Microsoft.Extensions.*`: all Microsoft) | ~158 MB on Windows (Windows App SDK bundled), ~75 MB `.app` on macOS |

* Both are framework-dependent JIT builds like `jit` (`dotnet build -c Release`), console-subsystem
  exes with an explicit `[STAThread] Main`.
* **WPF**: first paint = the window's `ContentRendered` event, then a `Dispatcher.Invoke` at
  `Background` priority to drain queued layout/render work (WPF's `DoEvents`). `ui-list` sets
  `ListBox.ItemsSource` to the line array. WPF's `ListBox` is **UI-virtualized by default**
  (`VirtualizingStackPanel`): it creates item containers only for the visible rows, which is the
  idiomatic WPF way and why it is much faster than WinForms/Win32 `LISTBOX` at 100,000 items (no
  per-item native message). The WPF SDK leaves `System.IO` and `System.Net.Http` out of the
  implicit usings. `photo-edit` fills a `WriteableBitmap` (`Bgr24`, rows padded to 4 bytes) with
  `WritePixels`, shows it in an `Image` with `Stretch=None` and reads the centre pixel back with
  `CopyPixels`. `biz-desktop` binds a `ListBox` to an `ObservableCollection<string>` (an item is
  replaced by index), with a `Label` for the id, `TextBox`es, a `CheckBox` and a multi-line `TextBox`
  (`AcceptsReturn`, `AcceptsTab`; it keeps `\n` as set, so no conversion); `UpdateLayout()` before
  the read-back. HTTP, JSON and validation are the WinForms row's code.
* **WinUI 3**: unpackaged (`WindowsPackageType=None`) and **framework-dependent**: the WinUI binaries
  come from the Windows App Runtime 2.4 framework package installed on the machine
  (`winget install Microsoft.WindowsAppRuntime.2.4`), found at start-up by the SDK's generated
  bootstrapper. The NuGet version is pinned to 2.4.0 to match it (newer 2.x packages need a newer
  runtime). `WindowsAppSDKSelfContained=true` would remove that dependency but make the artifact much
  larger. A code-only app supplies what the XAML templates usually generate: its own `Main`
  (`DISABLE_XAML_GENERATED_MAIN`, `Application.Start` with a `DispatcherQueueSynchronizationContext`)
  and an `App` that implements `IXamlMetadataProvider` via `XamlControlsXamlMetaDataProvider` and
  merges `XamlControlsResources`. WinUI has no "first frame shown" event; the programs wait for the
  content's `Loaded` event and then the second `CompositionTarget.Rendering` callback. `ui-list`
  uses a `ListView` (WinUI's recommended list control; virtualized by default with
  `ItemsStackPanel`), `ScrollIntoView` in `Loaded`. `photo-edit` writes BGRA into a
  `WriteableBitmap` through `PixelBuffer.AsStream()`, shows it in an `Image` with `Stretch=None`
  (the window is resized by the `XamlRoot.RasterizationScale` so 1 image pixel = 1 device pixel) and
  reads the centre pixel back from the `PixelBuffer`. `biz-desktop` uses a `ListView` over an
  `ObservableCollection<string>`, a `TextBlock` for the id, `TextBox`es, a `CheckBox` and a
  multi-line `TextBox`, which stores line ends as `\r`: the notes are read back with `\r\n` and
  `\r` turned into `\n`. The script runs on the second `Rendering` frame after `Loaded`; customers
  are loaded before `Application.Start`.
* **WinUI artifact size**: the output folder holds what ships with the app: `Microsoft.WinUI.dll`,
  the C#/WinRT projections of every Windows App SDK component (the `Microsoft.WindowsAppSDK`
  metapackage also brings the AI, ONNX Runtime and WebView2 projections), `Microsoft.Windows.SDK.NET.dll`
  and the bootstrapper, about 38 MB. The Windows App Runtime framework package itself is not counted,
  like the .NET shared runtime.
* No Linux/macOS: WPF and WinUI 3 are Windows-only.
* **.NET MAUI** (`gui-maui`) is Microsoft's own cross-platform UI, so it counts as first-party even
  though it is a workload (`maui-windows`, `maui-maccatalyst`) plus NuGet packages. Downsides
  measured here: it has far fewer users than WinForms, WPF or Avalonia, has no Linux target, ships
  the whole Windows App SDK with every Windows app (158 MB), and on macOS needs Xcode, the Mac
  Catalyst workload and an app bundle. `GuiMaui.csproj` targets `net11.0-windows10.0.19041.0` on
  Windows and `net11.0-maccatalyst` on macOS; packages restore into `build/nuget`, pinned by one lock
  file per target framework in `deps/`.
  * Code-only: `src-gui-maui/Platform.cs` replaces App.xaml and the template's `Platforms/` folder.
    On Windows it has its own `[STAThread] Main` (`Application.Start`) and a `MauiWinUIApplication`
    that is also the app's XAML metadata provider: it asks WinUI's controls provider and the two MAUI
    ships (`Microsoft.Maui.Core_XamlTypeInfo`, `Microsoft.Maui.Controls.Controls_Core_XamlTypeInfo`),
    as the generated one would; without MAUI's, WinUI cannot load MAUI's window template and the app
    stops with a stowed exception. Unpackaged and self-contained (`WindowsAppSDKSelfContained`), so
    nothing beyond .NET has to be installed. On Mac Catalyst it has `UIApplication.Main`, an
    `AppDelegate` and a `SceneDelegate`; `src-gui-maui/Info.plist` holds the scene manifest the
    Catalyst 27 SDK requires and the Mac idiom (device family 6; the template's iPad idiom scales the
    UI to 77%). The harness runs `bin/<task>.app/Contents/MacOS/<task>` directly.
  * Output: on Mac Catalyst .NET's `Console` writes to the system log, so `Program.Finish` writes
    the result to file descriptor 1 itself. Relative paths do not work there (the app does not keep
    the working directory); the harness passes absolute ones.
  * Each task file is a MAUI `Application` whose `CreateWindow` builds the window. "Painted" is the
    platform's second frame after the page's `Loaded` (`CompositionTarget.Rendering` on Windows, a
    `CADisplayLink` on macOS). `ui-list` uses `CollectionView` (MAUI's list; `ListView` is obsolete)
    with `SelectedItem` and `ScrollTo`; on macOS it is slow at 100,000 lines (about 8 s: about 5 s for
    the items alone, 3 s more for the scroll; `MeasureFirstItem` does not help). `photo-edit` shows a
    platform bitmap in MAUI's `Image` through its handler, because MAUI's image sources have no pixel
    access: a WinUI `WriteableBitmap` read back through `PixelBuffer`, a `CGImage` read back through
    its data provider. `biz-desktop` uses a `CollectionView`, `Entry`, `CheckBox` and an `Editor`
    (WinUI keeps its line ends as `\r`, turned back into `\n` on reading); HTTP and JSON are the
    stdlib row's, with `SocketsHttpHandler` named so macOS does not switch to NSURLSession.

## Third-party variants

Three more variants, each running only the tasks its library changes. Each has its own project file
and source folder, so `Bench.csproj` and `src/` stay first-party only. All picks come from the
third-party pick list (`docs/superpowers/specs/2026-12-10-third-party-picks.md`). The web and net
groups are "none": ASP.NET Core and `HttpClient` are first-party.

| Variant | Library (version) | Tasks | Project / sources | Why this library |
|---|---|---|---|---|
| `data-csvhelper` | CsvHelper 34.1.0 (no transitive packages) | `csv`, `invoice` | [`DataCsvHelper.csproj`](DataCsvHelper.csproj), `src-data-csvhelper/` | The most used .NET CSV library. `json` stays on System.Text.Json (first-party), so this variant does not run it. |
| `gui-avalonia` | Avalonia 12.2.1 (`Avalonia.Desktop` + `Avalonia.Themes.Fluent`, 25 packages with SkiaSharp 3.119.4 and HarfBuzzSharp) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | [`GuiAvalonia.csproj`](GuiAvalonia.csproj), `src-gui-avalonia/` | The most common cross-platform .NET UI. |
| `image-magicknet` | Magick.NET-Q8-AnyCPU 15.1.2 (+ Magick.NET.Core) | `image`, `photo-edit` (Windows) | [`ImageMagickNet.csproj`](ImageMagickNet.csproj), `src-image-magicknet/` | The .NET ImageMagick binding. SkiaSharp has no PNM codec, and ImageSharp's licence is excluded. |

**Install (project-local, reproducible).** Plain `dotnet build` (as in `jit`), with `NuGet` package
references restored into `build/nuget/` (`RestorePackagesPath`), not the user-wide cache. Each
project pins its packages with a lock file in `deps/` (`RestorePackagesWithLockFile`,
`RestoreLockedMode` once the file exists, so a version drift fails the build). `ImageMagickNet`
has one lock file per target framework. The native libraries ship inside the packages: Skia,
HarfBuzz and ANGLE for Avalonia, and ImageMagick for win-x64, linux-x64 and osx-arm64 for
Magick.NET. No system install is needed (Ubuntu: Avalonia uses the normally present
`libfontconfig1`, `libice6`, `libsm6`).

**Differences from the stdlib row:**

* **`data-csvhelper`:** CsvHelper 34 replaced the old API: there are no public constructors and no
  `CsvParser`. The reader is `CsvReader.FromFile(path, new CsvReaderOptions { Mode =
  CsvMode.Rfc4180, HasHeader = true, Separator = ',' })`. Set the separator: the default `null`
  auto-detects it. `csv` uses `ReadHeader` + `GetFieldIndex` + `GetString`; `invoice` uses
  `foreach` over `CsvRow` with `ToArray()`. Money and sorting as in the stdlib row.
* **`gui-avalonia`:** code-only (no XAML, no `App.axaml`): an `App : Application` adds the
  `FluentTheme` and starts with the classic desktop lifetime. Plain `net11.0` with a
  console-subsystem exe, so stdout reaches the harness. Avalonia's `Width`/`Height` are the client
  size. "Painted" is the second `TopLevel.RequestAnimationFrame` callback after `Opened`, and the
  hold is `DispatcherTimer.RunOnce`. `ui-list` uses `ListBox.ItemsSource` (virtualized,
  `VirtualizingStackPanel`) with `SelectedIndex` + `ScrollIntoView`, and reads back through
  `ItemCount`/`Items`/`SelectedItem`. `photo-edit` uses a `WriteableBitmap` (Bgra8888, 96 dpi) in
  an `Image` with `Stretch.None` and nearest-neighbour scaling, read back through `Lock()`.
  `biz-desktop` uses a `ListBox` over an `ObservableCollection` and a `Grid` form; `TextBox`
  keeps `\n`, so no `\r\n` conversion. HTTP and JSON stay as in the stdlib row. Unlike WinForms,
  Avalonia also runs on Linux (X11/XWayland) and macOS, so the variant's `task_status` lifts the
  Windows-only limit for these four tasks.
* **`image-magicknet`:** `new MagickImage(path)` decodes the PPM, and
  `GetPixels().ToByteArray(PixelMapping.RGB)` gives the bytes. The results go back in as raw 8-bit
  pixels (`MagickReadSettings` with `Format = Gray`/`Rgb`, `Depth = 8`) and are written with
  `Write(path, MagickFormat.Pgm/Ppm)`. That writer produces exactly `P5\n<w> <h>\n255\n`, since the
  images carry no comment property. `photo-edit` also crops with `Crop` + `ResetPage`. Grayscale,
  both blurs and the tone curve stay hand-written, because ImageMagick's `Grayscale`, `Convolve`
  and `Level` are floating point. `photo-edit` keeps the Windows Forms display, so it is
  Windows-only, like the stdlib row.
