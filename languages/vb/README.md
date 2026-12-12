# Visual Basic .NET

Tested with the **.NET SDK 11.0.100** (its bundled VB compiler) targeting **net11.0** (runtime
11.0.x) on Windows 11 x64, Ubuntu 24.04 and macOS. Any .NET SDK >= 11 builds it. VB ships with every .NET SDK; there is
nothing extra to install.

## Install

| OS | Command |
|----|---------|
| Windows | `winget install Microsoft.DotNet.SDK.10` |
| macOS | `brew install --cask dotnet-sdk` |
| Linux | `sudo apt install dotnet-sdk-10.0` |

(The optional `aot` variant needs the same native toolchain as C# Native AOT: MSVC on Windows,
clang on Linux and macOS.)

## Build and run

All tasks share one tiny project, [`Bench.vbproj`](Bench.vbproj); `-p:BenchTask=<task>` compiles
only `src/<task>.vb` into an assembly named `<task>`:

```
dotnet build languages/vb/Bench.vbproj -c Release -p:BenchTask=primes --artifacts-path <out>/work -o <out>/bin
```

Variants:

* `jit` (default): framework-dependent Release build run through the apphost. The artifact is the
  output folder. VB programs also load `Microsoft.VisualBasic.Core.dll` from the shared framework.
* `aot` (off by default): Native AOT publish (`-p:PublishAot=true`). Microsoft does not officially
  support Native AOT for VB, but all eight tasks build with no trim/AOT warnings and pass on Windows.
  It is off by default because the point of the VB entry is the language on its usual runtime.
  It is otherwise identical to the C# `aot` variant (see [../csharp/README.md](../csharp/README.md)).

## Design notes

* **Standard library only**: no `PackageReference`; only the base framework.
* `Option Strict On`, `Option Infer On`, `Option Explicit On`, `Option Compare Binary` in the project.
  Integer overflow checking stays **on**, which is VB's default (C# defaults to unchecked). It costs a
  little in index arithmetic and is part of what this entry measures.
* Same project settings as C#: net11.0 with `RollForward=Major`, `InvariantGlobalization`,
  `DebugType=none`. Numbers are parsed and formatted with `CultureInfo.InvariantCulture`.
* Same algorithms and data layouts as the C# versions (flat arrays, i-k-j matmul, separable blur,
  `List(Of Integer).Sort()`, hand-written CRC-32). VB has no array slices or `Span(Of T)` locals
  (ref structs are restricted in VB), so loops index the flat arrays with row offsets.
* `wordfreq`: lower-cases the byte buffer in place, then makes a `String` per word with
  `Encoding.ASCII.GetString` before the `Dictionary(Of String, Integer)` lookup. The C# version's
  span-keyed alternate lookup can't be written in VB, so this one allocates one string per word
  occurrence.
* `http`: `System.Net.HttpListener` on `http://127.0.0.1:<port>/` (same notes as C#). VB has no
  `Async Sub Main`, so the main thread runs a synchronous `GetContext()` loop and dispatches requests
  with `Task.Run`. `/shutdown` replies, then calls `Listener.Stop()`. That makes the blocked
  `GetContext()` throw, which ends the loop, and `Main` returns 0.

## Desktop and GUI tasks (json, csv, fswalk, gunzip, ui-window, ui-list)

| Task | Standard-library facility | Windows | Linux | macOS |
|------|---------------------------|---------|-------|-------|
| `json` | `System.Text.Json`: `JsonDocument` (DOM) + `Utf8JsonWriter` | yes | yes | yes |
| `csv` | `Microsoft.VisualBasic.FileIO.TextFieldParser` (VB runtime library) | yes | yes | yes |
| `fswalk` | `DirectoryInfo.EnumerateFileSystemInfos` + `EnumerationOptions` | yes | yes | yes |
| `gunzip` | `System.IO.Compression.GZipStream` (zlib) | yes | yes | yes |
| `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | Windows Forms (the `jit` and `aot` rows), **GUI tier 2** | yes | unsupported | unsupported |

* Same approach as the C# versions (see [../csharp/README.md](../csharp/README.md)) except where VB differs:
* `csv`: VB has a CSV reader of its own: `TextFieldParser` in `Microsoft.VisualBasic.Core` (part of the
  shared framework, unlike C#, which has none). With `HasFieldsEnclosedInQuotes = True` it handles quoted
  commas, doubled quotes and line breaks inside quoted fields; `TrimWhiteSpace` must be switched off to
  get fields verbatim. It is several times slower than the C# hand-written parser (it works line by line
  and allocates a `String()` per record) but much less code.
* `gunzip`: VB cannot use `Span(Of T)`, so newlines are counted with a plain loop over the byte array.
* `fswalk`: `My.Computer.FileSystem` is not used (not generated in SDK-style console projects, and no
  benefit here); the BCL directory API is the same as in C#.
* GUI: `Bench.vbproj` switches to `net11.0-windows` + `UseWindowsForms` only for the `ui-*` tasks,
  `biz-desktop` and `photo-edit`, with
  `MyType=Empty` so the VB application framework (`My.Application`, generated startup form) is not used;
  `<STAThread> Sub Main` is the entry point and handlers are attached with `AddHandler` + lambda `Sub`s.
  .NET has no GUI toolkit for Linux or macOS, so the ui tasks are `platforms: ["windows"]`.
* The optional `aot` variant also builds and passes all six new tasks and the ten app tasks on
  Windows (WinForms with `_SuppressWinFormsTrimError`, same caveats as C#).

## App tasks (biz-desktop … sensor-decode)

Same design as the C# versions (see [../csharp/README.md](../csharp/README.md#app-tasks-biz-desktop--sensor-decode)),
with the same project: `Bench.vbproj` adds the `Microsoft.AspNetCore.App` shared framework
(`<FrameworkReference>`, no NuGet package) for `biz-web` and `orders-api`, and Windows Forms for
`biz-desktop` and `photo-edit`.

| Task | First-party tools | Windows | Linux | macOS |
|------|-------------------|---------|-------|-------|
| `biz-desktop` | Windows Forms + `HttpClient` + `Socket` | yes | unsupported | unsupported |
| `photo-edit` | Windows Forms `PictureBox` + `System.Drawing.Bitmap` | yes | unsupported | unsupported |
| `biz-web`, `orders-api` | ASP.NET Core (Kestrel, `WebApplication.CreateSlimBuilder`) | yes | yes | yes |
| `invoice`, `log-analyzer`, `spreadsheet`, `chat-server`, `backup-sync`, `sensor-decode` | base class library | yes | yes | yes |

Where VB differs from C#:

* **No C# source generators.** The request delegate generator (minimal-API parameter binding),
  the System.Text.Json serializer context and `[GeneratedRegex]` are C# source generators and do
  not run on VB. So the endpoints are plain `RequestDelegate`s (`Async Function`s taking the
  `HttpContext`, attached with `AddressOf` and an explicit `New Func(...)` where an overload would
  otherwise turn the lambda into an anonymous delegate). JSON is read with `JsonDocument` and
  written with `Utf8JsonWriter`, and `log-analyzer` uses `RegexOptions.Compiled`, which the
  `aot` variant runs in the regex interpreter. The endpoints bind nothing by reflection, so Native AOT
  reports no trim/AOT warnings for the two web apps.
* **Repeated query/form keys:** `StringValues.ToString()` joins repeated values with commas; the
  spec wants the last value, so `biz-web` takes it explicitly.
* **No `Await` in `Catch`, `Finally` or `SyncLock`.** `orders-api` parses the body inside `Try`
  and replies after it; `chat-server` only enqueues (non-blocking) under a room's `SyncLock`.
* **No `Async Sub Main`:** `chat-server` blocks `Main` on a `TaskCompletionSource` that SHUTDOWN
  completes; the web apps call `app.Run()`.
* **No `Span(Of T)` locals:** `sensor-decode` assembles payload fields from bytes with shifts (a
  `CShort` would throw, since VB checks integer overflow) and finds sync bytes with `Array.IndexOf`.
  `photo-edit` indexes flat arrays with row offsets.
* `invoice`: `Decimal` with `Math.Round(x, n, MidpointRounding.AwayFromZero)`. VB's `CDec`/`CLng`
  and the default `Math.Round` round half to even, which would be wrong here.
* `spreadsheet`: VB has no records or switch expressions, so the tree is a `MustInherit Node`
  hierarchy with an overridden `Eval`; `"g10"` is C's `%.10g`.
* `biz-desktop`: VB names are case-insensitive, so a local called `buffer` hides the
  `System.Buffer` class (`Buffer.BlockCopy` then fails to compile).
* **Screenshot hold (`BENCH_HOLD_MS`):** every GUI program (`ui-window`, `ui-list`, `biz-desktop`,
  `photo-edit`, and the `wpf` variant's four) keeps its window open for that many ms after printing,
  for `bench shots` (tasks/ui-window/README.md). WinForms uses a one-shot
  `System.Windows.Forms.Timer` and WPF a `DispatcherTimer`, so the message loop keeps running.
  Unset or empty changes nothing.

## GUI toolkit variant: `wpf`

The four GUI tasks also run with WPF as a separate variant, with its own project
[`Wpf.vbproj`](Wpf.vbproj) and sources in `src-wpf/` (`Bench.vbproj` and `src/` are untouched).
WPF is in the `Microsoft.WindowsDesktop.App` shared framework (GUI tier 2, no NuGet), code-only (no
XAML), with `MyType=Empty` and a `<STAThread> Sub Main`. Same approach as the C# `wpf` variant (see
[../csharp/README.md](../csharp/README.md)): first paint = `ContentRendered` plus a dispatcher drain;
`ui-list` sets `ListBox.ItemsSource`, and the WPF `ListBox` is UI-virtualized by default
(`VirtualizingStackPanel`), so only the visible rows get containers. `photo-edit` uses a `WriteableBitmap` (`Bgr24`) in an
`Image` and reads the centre pixel back with `CopyPixels`; `biz-desktop` binds a `ListBox` to an
`ObservableCollection(Of String)` and has a `Label`, `TextBox`es, a `CheckBox` and a multi-line
`TextBox` (keeps `\n`); `IsChecked.GetValueOrDefault()` because `Option Strict` will not narrow
`Boolean?`. HTTP, JSON and validation are the WinForms row's code.

There is **no `winui3` variant for VB**: WinUI 3 (Windows App SDK) supports C# and C++ only; its
XAML compiler and project templates have no Visual Basic support.

## Third-party variants

The same three variants as C# (see [../csharp/README.md](../csharp/README.md#third-party-variants)),
with VB projects and sources: [`DataCsvHelper.vbproj`](DataCsvHelper.vbproj) +
`src-data-csvhelper/` (`csv`, `invoice`), [`GuiAvalonia.vbproj`](GuiAvalonia.vbproj) +
`src-gui-avalonia/` (`ui-window`, `ui-list`, `photo-edit`, `biz-desktop`) and
[`ImageMagickNet.vbproj`](ImageMagickNet.vbproj) + `src-image-magicknet/` (`image`, and
`photo-edit` on Windows). Libraries: CsvHelper 34.1.0, Avalonia 12.2.1 (25 packages), and
Magick.NET-Q8-AnyCPU 15.1.2. They are picked from the third-party pick list for the same reasons
as C#. Packages restore into `build/nuget/`, pinned by the lock files in `deps/`. `Bench.vbproj`
and `src/` stay first-party only. In the stdlib row, `csv` keeps `TextFieldParser`; CsvHelper is
this variant.

VB-specific differences:

* **CsvHelper:** `CsvRow`, the row type that `foreach` over a `CsvReader` yields, is a `ref
  struct`, which VB cannot use (the compiler reports the type as unsupported). Both programs
  therefore read with `Do While csv.Read()` and `GetString(i)`. `invoice` collects each row's fields into a
  `String()` in an `Iterator Function`.
* **Avalonia, code-only:** Avalonia has no VB templates, and its XAML compiler does not generate
  VB. Everything is built in code: `App` `Inherits Application` and adds the `FluentTheme` in
  `Initialize`, and handlers are attached with `AddHandler` and lambda `Sub`s. `Then` is a VB
  keyword, so the frame helper's callback parameter is named `andThen`. The design is otherwise the
  C# one, including the `task_status` that lifts the Windows-only limit for the four GUI tasks.
* **Magick.NET:** image sizes are `UInteger` in Magick.NET 14+, hence `CInt`/`CUInt`.
  `photo-edit`'s project adds `MyType=Empty` for the Windows Forms display, as `Bench.vbproj` does.
