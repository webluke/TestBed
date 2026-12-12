# Language sources and bad results (2026-12-10)

Review of `languages/*/src` against the saved timings in `docs/data/results.json`. The app tasks still have no saved timings. Nothing below is a license to change an algorithm that the spec asked for.

## Fix before the next measured run

These sources make a published number mean something other than the task.

> **Fixed 2026-12-10 (`check` passes on all three machines; timings are `run --no-save`, size default, one run):**
>
> - **Python and PHP `gunzip`:** both now use the same hand-written table loop as their `fileio`. PHP feeds it 64 KiB slices, so `unpack('C*')` stays small.
>   - Python: Windows 2.81 s, WSL 1.97 s, Mac 2.05 s.
>   - PHP: Windows 1.64 s, WSL 1.19 s, Mac 527 ms.
> - **Python `http`, `biz-web` and `orders-api` handlers:** these now set `disable_nagle_algorithm = True`, which is http.server's own switch for `TCP_NODELAY` on the accepted socket. Python `http` on the Mac went from 35.7 s to 310 ms. The saved results still hold the old numbers until the next measured run.
>
> **Fixed 2026-12-11 (found by the stage-5 `run --no-save` pass):**
>
> - **Swift `backup-sync` on Linux:** `FileManager.createFile(atPath:contents:)` is an atomic write (temporary file + rename) in swift-corelibs-foundation, and it waited on the disk for each of the 1,199 copies. It took 3.8–4.0 s wall against 0.5 s CPU in both Swift variants on WSL; every other language took 0.1–0.9 s. The spec asks only for the content, so Linux now writes with POSIX `mkdir`/`open`/`write`, the same path the macOS build already used for NFC names (`languages/swift/src/backup-sync.swift`). WSL went to 0.36 s (C: 0.24 s) with identical output. Windows still uses Foundation.
> - **Not changed, noise:** on Windows the first `backup-sync` of the session (asm, 34 s) and Swift `-O` / SBCL `--script` `fswalk` (23–26 s) stalled once with 2–3 s CPU and came back at 0.6–1.3 s on re-run (first-run antivirus scan; the warm-up absorbs it). On WSL, Perl `primes` segfaulted once and Kotlin Compose `biz-desktop` timed out once; both passed every re-run.

> **Full measured run, 2026-12-11 (saved):** Windows 1,050 ok / 17 unsupported; Mac 905 ok / 44 unsupported; WSL 937 ok on the first pass with 7 failures (C# `http` server crash, PHP `league/csv` `invoice`, Perl `matmul`, `spreadsheet` (wrong float), `sensor-decode`, PHP Imagick `photo-edit`, Perl Prima `photo-edit`). Saved single-row re-runs fixed five. **Still failing on WSL only, four runs each:** PHP Imagick `photo-edit` (segfault) and Perl Prima `photo-edit` ("Bizarre copy of UNKNOWN in map iterator" at `photo-edit.pl:56`, which is plain Perl arithmetic). Both pass on Windows and the Mac and passed `check` and `run --no-save --runs 1` on WSL. Not yet debugged: the faulty cores 14/15 (which WSL can't avoid) are the first suspect, since a full run executes each row six times; a code fault is still possible.

> **First-party packages, 2026-12-11 (owner's rule):** a package published by the organization that develops the language counts as first-party (`first_party` in `lang.json`): Microsoft for C#/VB, JetBrains for Kotlin, OpenJDK for Java, the Rust project, Apple for Swift, the Deno team. Reclassified without code changes (results kept): C# `winui3`, Kotlin `gui-compose` (its transitive jars include 17 Google `androidx` libraries and `org.jspecify`, counted with JetBrains' package), Java `gui-javafx`. Split, then re-measured with saved runs on all three machines: Kotlin `data-kotlinx` (now `json` only) and the new third-party `data-kotlin-csv` (`csv`, `invoice`); Rust `log-analyzer` moved from `data-serde` into the new first-party `data-regex`. The report drops the old rows' saved results for tasks a variant no longer lists (`DropReassigned`). New: C# `gui-maui` (.NET MAUI 11, Windows and Mac Catalyst, saved runs on both). On the Mac its `ui-list` takes about 8.4 s at 100,000 lines (Avalonia: 0.5 s). That is MAUI's `CollectionView` on UIKit (about 5 s for the items alone, about 3 s more for `ScrollTo`; `MeasureFirstItem` does not help), not a code fault. `config/capabilities.json` credits first-party packages in the standard-library table (`stdlib_packages`).

> **GUI and web breadth, 2026-12-11 (owner's rule):** test the main GUI toolkits and web frameworks of each language, not every one: the first-party ones plus the top few common third-party ones. Breadth counts in the score, and an option counts only once it has passing tests. A first-party option ranks and counts higher than a third-party one. Having no GUI or no web option costs a lot overall. Do not finalise the breadth scoring or publish it until the new frameworks are built and tested; until then the rebalance stays unpublished.

> **GUI and web breadth, built 2026-12-11, saved runs 2026-12-11 (the owner asked for saved runs of the new combinations only; every new row passed on all three machines, so each now counts in the options score):** the rows are in the spec's "Breadth additions" table (`docs/superpowers/specs/2026-12-10-third-party-picks.md`) and in `config/options.json`.
>
> - Web, `check` ok on Windows, WSL and the Mac: Python Flask and Django, Kotlin Ktor (first-party), Java Quarkus, JS/TS Fastify (Node, Deno, Bun), Go Echo, PHP Symfony 7.4 LTS, Rust actix-web, C++ Drogon, Perl Dancer2. Swift Hummingbird runs on WSL and the Mac only (SwiftNIO has no Windows build).
> - GUI, `check` ok on Windows, WSL and the Mac: Java SWT 3.136.0, Rust iced 0.14.0, Fortran gtk-fortran 4.9.1 (over the approved GTK 4). C++ wxWidgets 3.3.4 is ok on Windows and the Mac.
> - Saved runs of the new combinations (web rows on `http`, `biz-web`, `orders-api`; the new GUI toolkits on the four GUI tasks; the stdlib GUI additions MFC, WinUI 3, WPF, AWT, ctypes and SwiftUI on `photo-edit` and `biz-desktop`): Windows 75 ok, Mac 72 ok, WSL 65 ok plus the expected unsupported Python ctypes `biz-desktop`. On WSL the first Kotlin Ktor and AWT runs failed to build because the login shell finds the Windows scoop `kotlinc` shim (`/mnt/c/Users/weblu/scoop/shims/kotlinc`) before sdkman's; put `~/.sdkman/candidates/kotlin/current/bin` first on PATH. The saved re-runs passed and supersede the failures (later files win).
> - **Owner decisions, 2026-12-12:**
>   - `uuid-dev` (Drogon on Linux) and `libgtk-3-dev` (wxGTK) are approved and installed on WSL; `libcurl4-openssl-dev` was already on the list. They are in the spec's Linux package table.
>   - C++ `gui-wx` now runs on Linux: wxGTK 3.3.4 built static by `deps/wxwidgets.sh`. Two Linux-only fixes: the static `wx-config --libs` leaves out libcurl, so the build line adds `-lcurl`; and a GtkLabel gets no `wxEVT_PAINT`, so on GTK `ui-window` watches the panel's first paint (`#ifdef __WXGTK__`; Windows and macOS code unchanged, Mac re-checked). `check` passed three times on WSL, and a saved run (`20261212-014441.json`) passed all four tasks.
>   - The first wxGTK build hung the WSL VM (`Wsl/Service/WSAETIMEDOUT`; `wsl --terminate Ubuntu-24.04` recovered it) and the second hit a gcc internal compiler error in `xh_ribbon.cpp`; the third built cleanly. Treat both as the faulty-core problem WSL cannot avoid, and re-run before debugging.
>   - Lua IUP is dropped (not supported for this project's Lua 5.5: bindings stop at 5.4, no macOS build). Lua keeps no GUI option.
> - Ages: iced 0.14.0 is the newest release but just over a year old (2025-12-07), so it is marked ⚠. The project is active on master.
> - One WSL `check` of iced `ui-list` produced no output, and three re-runs passed. This is the same WSLg/winit flake that egui shows.

> **Standard-library GUI variants run all four GUI tasks, 2026-12-11 (owner's request):** `photo-edit` and `biz-desktop` added to C# `wpf` and `winui3`, VB `wpf`, Java and Kotlin `awt`, C++ `mfc`, Swift `swiftui` and Python `ctypes` (each had `ui-window`/`ui-list` only). `check` passes on every machine each runs on: Windows (WPF, WinUI 3, VB WPF, MFC, AWT, ctypes), Mac (SwiftUI, AWT, ctypes), WSL (AWT; ctypes `photo-edit`). Python `ctypes` `biz-desktop` is `unsupported` on Linux (Xlib has no list, text field or check box, like `ui-list`). No saved runs yet for these rows. WinForms was already the C#/VB `jit`/`aot` GUI rows and MAUI had all four; VB has no MAUI or WinUI 3 (C# and C++ only).

> **Scoring rebalance, 2026-12-11 (owner's request: workload fit counts more than speed):** capability levels now mean fit for the work (3 = a mainstream, first-choice language for it, first-party or not), scored 0/25/60/100 (`level_scores`). Composite weights: capabilities 15 → 30, speed 25 → 15, memory 10 → 5. Job default capabilities 10 → 30. Rust `web_backend` 3 → 2 (works well, not a mainstream web choice). Python `http_server` 1 → 0.5 (its docs say not for production, like PHP's built-in server). The composite's task coverage is now the language's best first-party toolchain per task (C# 88.9 → 94.4 with MAUI). Java still ranks mid-table in the web and business jobs: these short benchmark processes score the JVM lowest on CPU and memory, which says little about a long-running server.

### Python and PHP `gunzip` compute the trailer CRC in C

`tasks/gunzip/README.md` says: if the standard library checks the trailer, that is enough; otherwise compute the CRC-32 the way `fileio` does, which is a hand-written table. Both of these take the raw-deflate path, so the library does not check the trailer, and then call a C CRC anyway:

- `languages/python/src/gunzip.py` uses `zlib.decompressobj(-zlib.MAX_WBITS)` and `zlib.crc32`.
- `languages/php/src/gunzip.php` uses `inflate_init(ZLIB_ENCODING_RAW)` and `hash('crc32b')`. The comment in that file says the CRC loop is what `fileio` measures.

`fileio` for the same languages, on a similar number of bytes, is the hand-written loop:

| | Python `fileio` | Python `gunzip` | PHP `fileio` | PHP `gunzip` |
|---|---:|---:|---:|---:|
| WSL | 1.67 s | 130 ms | 894 ms | 130 ms |
| Windows | 2.37 s | 122 ms | 1.20 s | 162 ms |
| Mac | 1.90 s | 64 ms | 480 ms | 151 ms |

The inflate is allowed (the spec says to use the standard library's deflate). The CRC call is not, and it is most of the gap between these two columns. Perl's `Compress::Raw::Zlib` with `-CRC32 => 1` is the library checking the trailer, which the spec allows. Go, C#, Java, JavaScript, and R use a gzip decoder that checks the trailer itself. Leave those.

Replace the Python and PHP CRC with the same hand-written update as their `fileio` sources. Do not switch them to a gzip helper that hides the CRC inside the library just to get the fast number back.

### Python `http` on the Mac is a socket-write artifact

Same file, `languages/python/src/http.py`, three machines:

| | wall time |
|---|---:|
| WSL | 1.05 s |
| Windows | 1.55 s |
| Mac | 35.7 s (five runs, 35.72–35.75 s) |

No other language's `http` is slower on the Mac than on WSL. C, Rust, and Go are faster on the Mac. The Python server is `http.server.BaseHTTPRequestHandler`, which writes the header block in `flush_headers` and the body in a second `wfile.write`, and never sets `TCP_NODELAY`. A small second write plus macOS delayed ACK stalls each of the harness's connection-per-request calls. R's server writes the header and body in one `writeBin` and is 2.4 s on the Mac, not 36 s.

Do not replace `http.server` with another stack to make the Mac number look like WSL. Set `TCP_NODELAY` on the accepted socket, or write one buffer. Re-measure with `run --no-save` on the Mac before any saved run. Until that number moves, do not rank Python's Mac `http` result.

R binds `serverSocket()` to all interfaces because base R has no address argument (`languages/r/src/http.R`). The harness still connects to 127.0.0.1. That is a spec miss, not the cause of the 2.4 s.

### Windows `http` is the same floor for every language

On Windows every passing `http` result sits between about 0.9 s and 1.5 s, including Assembly, C, Rust, and Go. The same programs are 60–150 ms on WSL. Rewriting the servers will not move that column. Look at the harness client and the OS before touching language code.

### Windows `ui-list` is Start11's hook inside Explorer, not a broken list control

Sampled stacks of the slow insert land in `NotifyWinEvent` → `NtUserNotifyWinEvent`. The probe loads no extra DLL. The listener is Stardock Start11: `C:\Program Files (x86)\Stardock\Start11\Start10_64.dll` is injected into `explorer.exe`.

20,000 `LB_ADDSTRING` calls, redraw off:

| Setup | time |
|---|---:|
| Private desktop | 0.10 s |
| Explorer restarted, Start11 not injected yet | 0.23–0.24 s |
| Same Explorer after `Start10_64.dll` is back | 0.75 s |
| Explorer process stopped | 0.08–0.09 s |

100,000 items on the interactive desktop (Start11 loaded) was 6.1–8.1 s, and 0.58–1.1 s on a private desktop. Quitting `Start11_64.exe` left the DLL and the hook inside Explorer, and the insert stayed slow. Stopping TextInputHost, NVIDIA Overlay, Discord, Everything, Greenshot, SearchHost, and the other shell hosts did not remove it.

**Measured on a private desktop from 2026-12-10.** `tasks/ui-list/task.json` sets `"windows_desktop": "private"`, and the Windows runner starts the program on a desktop the harness creates (`PrivateDesktop` in `tools/bench/lib/ProcessRun.cs`). Start11's hook is registered on the interactive desktop and never sees those events. The screen is switched to that desktop for each run: left hidden, it made Tk's per-item `GetDC(NULL)` about twice as slow and tkinter's 100,000-item insert went from about 1.3 s to 3.5–5.5 s. The saved Windows `ui-list` numbers below and in `docs/data/results.json` predate this and stay wrong until the next measured run.

Do not rewrite the LISTBOX loop and do not replace the control. Swing 0.66 s and WPF 0.63 s are lists that never create 100,000 native items, so Start11's event hook is not on their path. AWT still uses the native list box and still pays this.

`languages/java/src-awt/UiList.java` uses that same native `LISTBOX` through a heavyweight peer. Saved Windows samples: Java AWT 17.0 s, Kotlin AWT 21.9 s, against raw `LB_ADDSTRING` at 6–8 s and Swing at 0.66 s. AWT pays the desktop tax and then more of its own. WSL AWT is 0.19 s. Don't read 17–22 s as Java being that slow at lists, and don't "fix" the AWT variant by turning it into Swing.

## Leave these alone

They look like bugs because the ratio is huge. They are the spec, followed.

- **R `fileio`** (`languages/r/src/fileio.R`): 18–29 s, 280–560×. R integers are 32-bit and cannot hold a CRC, so the update is a per-byte interpreted loop on doubles. The spec forbids a library CRC. A C CRC would make R win `fileio` by not running R.
- **Haskell `sort`** (`languages/haskell/src/sort.hs`): 2.2–3.7 s, 76–118×. `Data.List.sort` on a boxed list, which is the standard-library sort the task asks for. An `STUArray` quicksort is a different program.
- **Lua `gunzip`**: about 2.8 s on all three machines, 24–46×. Hand-written inflate, because PUC Lua has no deflate. Stable across machines, so it is not a hang.
- **VB `csv`**: 1.4–1.8 s, 16–39× (`languages/vb/src/csv.vb`). `Microsoft.VisualBasic.FileIO.TextFieldParser` is the CSV reader in the VB runtime. C# hand-writes a parser because the BCL has none. The gap is that parser. Replacing it with the C# parser would stop the row measuring VB's own library.
- **Perl `matmul`, Python `matmul`, PHP `image`, and the other 10–60× interpreter loops.** Triple loops and per-pixel loops in those languages. No BLAS, no shell-out, no extra threads. Fortran's `matmul` deliberately does not call the `MATMUL` intrinsic (`languages/fortran/src/matmul.f90`).
- **Assembly `sort`** does not call `qsort`. Calling it would measure libc. The multiply trick for `mod 1000` passed verification.
- **Haskell `fswalk` on Windows, 17×** (`languages/haskell/src/fswalk.hs`): per entry it calls `doesDirectoryExist`, `pathIsSymbolicLink`, and `getFileSize` on `String` paths. C's `FindFirstFile` returns the size in the listing. One `getFileStatus`-style call would be a fair speedup; dropping to a C walk would not.
- **Swift `fswalk`, 14× on Windows** (`languages/swift/src/fswalk.swift`): `contentsOfDirectory` plus `attributesOfItem` per file. The file already records that `enumerator(atPath:)` was about 4× slower on Windows, which is why the walk is by hand. Still one stat per file more than C.

## Checked, not a problem

- No batch task (`primes`, `matmul`, `sort`, `wordfreq`, `fileio`, `image`, `json`, `csv`, `fswalk`, `gunzip`) starts extra threads, calls BLAS, shells out, or reads a CRC from a library. `fileio` uses a 65536-byte chunk in every language. `sensor-decode` uses a 65536-byte read in every language.
- `spreadsheet` sources order cells with an explicit queue (Kahn). Recursion is over one formula, not over the 10,000-cell chain.
- `http` threads are allowed by `tasks/http/README.md`. Go, Java, C#, and Kotlin using several threads is not a cheat.
- Toolkit variants with a `tasks` list stay out of the composite. C# `winui3` is the only third-party variant in a `lang.json`. `languages/rust/src-data-serde/` is not wired up, so it is not in any result.
- A few Windows runs have one sample several times the median (`asm` `matmul` max 143 ms vs median 34 ms, `haskell` `image` max 197 vs 55, `deno` `ui-window` max 2.7 s vs 0.57 s). The published figure is the median. That is the machine noise in `docs/METHODOLOGY.md`, not a logic bug. WSL `objc` `ui-list` is the same shape (median 111 ms, max 600 ms).
