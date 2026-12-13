<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/logo/logo-dark.svg">
  <img src="docs/logo/logo.svg" alt="Logo: a bed whose quilt has one patch per language, coloured by how the language runs" width="160">
</picture>

# Language Test Bed

The same everyday programming tasks, written in 21 languages using **only each language's standard library**. They are measured for speed, CPU, memory, disk I/O, network throughput, artifact size, code size and cost, and published as a static web page plus Markdown that GitHub Pages can host with no server.

- **Web page:** [testbed.webluke.net](https://testbed.webluke.net/) (source: [`docs/index.html`](docs/index.html)): starts with an overall score per language, then what each language can do (capabilities), which language fits which job (business apps, a SaaS back end, data processing, …) and a languages × jobs grid, then the ten apps and where they run, the detailed per-task tables, code size, ecosystem, cost calculator and adjustable scoring, and last a gallery of what each language's GUI looks like. Click any language name for its card.
- **Plain tables:** [`docs/RESULTS.md`](docs/RESULTS.md) (top three per job and the languages × jobs table first, details after)
- **How it is measured:** [`docs/METHODOLOGY.md`](docs/METHODOLOGY.md)

## Quick start

You need the **.NET 11 SDK** for the harness. Each language's own toolchain is optional, because anything missing is skipped.

```sh
# Windows (PowerShell)                # macOS / Linux
./run.ps1 doctor                       ./run.sh doctor      # what is installed?
./run.ps1 check                        ./run.sh check       # quick correctness pass (small inputs)
./run.ps1                              ./run.sh             # full benchmark, then regenerate docs/
```

`run.sh` may need `chmod +x run.sh` first, or call it as `sh run.sh`. Anything after the script name goes straight to the harness:

```sh
./run.ps1 run --lang c,rust,go --task primes,sort --runs 10
./run.ps1 run --all-variants          # also the optional toolchains (clang, LTO, static, ...)
./run.ps1 report                      # rebuild the page from saved results
./run.ps1 shots                       # screenshot every GUI task's window (results/shots/), for the page
./run.ps1 stats                       # code size per implementation
./run.ps1 help
```

To install the toolchains, run `scripts/install-toolchains.ps1` (winget + scoop) or `scripts/install-toolchains.sh` (Homebrew / apt). Both only **print** the commands unless you pass `-Install` / `--install`. Tools that aren't on `PATH` can be pointed to in `config/local.json` (copy `config/local.example.json`). That file stays on your machine and is git-ignored.

`shots` runs each GUI task once on the small inputs with `BENCH_HOLD_MS=3000`, so the program keeps its window open for three seconds after printing its output, captures the window and saves `results/shots/<machine>/<lang>[--<variant>]--<task>.png` plus a `shots.json` index. It takes `--lang`, `--variant` and `--task` like `check`, and verifies the output as usual. Windows uses `PrintWindow`, Linux reads the X11/XWayland window with Xlib, macOS uses `screencapture` and needs the Screen Recording permission (System Settings > Privacy & Security > Screen & System Audio Recording) for the program it runs under. `report` copies the pictures to `docs/shots/`.

Run the benchmark on several machines and commit their `results/runs/` folders. The page gets a machine picker, and results are only ever compared within one machine.

## What's measured

| Metric | How |
|---|---|
| Wall time | process creation → exit, median of N runs after warm-up; includes runtime start-up |
| CPU time | user + system, for the whole process tree (Job Object on Windows, `wait4` rusage on Unix) |
| Peak memory | peak working set / max RSS of the process (tree) |
| Disk I/O | bytes read/written by the process tree |
| Network | for the HTTP server task: requests/s, latency p50/p90/p99, bytes on the wire, CPU per 1k requests, time until the port accepts connections |
| Build time & artifact size | what you'd ship: native binary, jar, .NET output folder, or the script itself |
| Code size | code / comment / blank lines, bytes, estimated LLM tokens, imports per implementation |
| Library dependence | imports used, third-party packages (zero by design) and **standard-library coverage**: tasks that couldn't be done with the standard library are marked *unsupported* and cost score points |
| Cost | developer time, AI generation cost (23 models from 9 providers), server cost per million runs/requests on 5 server profiles, and total cost of ownership |

Every run's output is verified: exact text, floating-point values within a tolerance, and written files by checksum. A fast but wrong answer is reported as a failure, never as a time.

## Tasks

| Task | What it exercises |
|---|---|
| [`hello`](tasks/hello) | start-up cost of the runtime |
| [`primes`](tasks/primes) | sieve of Eratosthenes: loops, arrays, integer maths |
| [`matmul`](tasks/matmul) | dense matrix multiply: floating point, nested loops, cache behaviour |
| [`sort`](tasks/sort) | generate 2M integers with a shared LCG, then sort them with the standard sort |
| [`wordfreq`](tasks/wordfreq) | 32 MB of text: tokenising, hash maps, sorting strings |
| [`fileio`](tasks/fileio) | stream-copy 32 MiB in 64 KiB chunks with a hand-written CRC-32 |
| [`image`](tasks/image) | parse a PPM image, grayscale + 3×3 blur, write a PGM |
| [`http`](tasks/http) | HTTP/1.1 server with text and JSON routes, driven under concurrent load |
| [`json`](tasks/json) | parse 100,000 JSON records, aggregate, write a JSON report (compared semantically) |
| [`csv`](tasks/csv) | 400,000 RFC 4180 rows with quotes and embedded newlines, group-by totals |
| [`fswalk`](tasks/fswalk) | walk a 10,000-file tree: sizes, extensions, Unicode names, empty folders, depth |
| [`gunzip`](tasks/gunzip) | decompress an 18 MB gzip file and verify its CRC-32 |
| [`ui-window`](tasks/ui-window) | open a native window with a label and a button, wait for the first paint |
| [`ui-list`](tasks/ui-list) | put 100,000 rows in the toolkit's standard list control, select one, scroll to it |
| [`biz-desktop`](tasks/biz-desktop) | customer records window: load from a server, edit a form, save via the HTTP client and over a raw socket |
| [`biz-web`](tasks/biz-web) | the same records as a server-rendered web app with forms and validation |
| [`photo-edit`](tasks/photo-edit) | integer image filters (brightness, contrast, blur, crop) shown in a window and saved |
| [`orders-api`](tasks/orders-api) | JSON REST service with a journal; restarted to check nothing was lost |
| [`invoice`](tasks/invoice) | invoice run with exact money (integer ten-thousandths, half-up rounding) |
| [`log-analyzer`](tasks/log-analyzer) | 1M-line web access log: regex parsing, per-hour counts, error rates, p95 latency |
| [`spreadsheet`](tasks/spreadsheet) | formula engine: parsing, dependency order, cycle detection, error values |
| [`chat-server`](tasks/chat-server) | hundreds of concurrent TCP clients in chat rooms, every message delivered once, in order |
| [`backup-sync`](tasks/backup-sync) | SHA-256 over two folder trees, a sync plan, copying only what changed |
| [`sensor-decode`](tasks/sensor-decode) | streaming binary packet decoder with CRC-16, resync after corruption, bounded memory |

Tasks are grouped as **core** (hello … image), **server** (http), **desktop** (json, csv, fswalk, gunzip) and **ui** (the two GUI tasks); the page can filter by group. GUI tasks use, in order of preference, a toolkit in the language's standard distribution (Swing, tkinter, tcltk), the platform toolkit its SDK exposes (WinForms, AppKit), or the raw OS windowing API (Win32, Xlib). They run only where a desktop session exists (on Linux: `DISPLAY`/`WAYLAND_DISPLAY`, which WSLg provides; `BENCH_GUI=0` skips them). A language whose option works on some operating systems only lists them in `lang.json`, and the coverage score counts it partially. Where a language has a second UI system that needs nothing outside the language or the OS SDK, it is measured too, as a **GUI toolkit variant** that runs only the two GUI tasks: WPF next to WinForms for C# and Visual Basic, AWT next to Swing for Java and Kotlin, SwiftUI next to AppKit for Swift, and raw OS calls through `ctypes` next to tkinter for Python. MFC is measured for C++ (an optional Visual Studio component, not a separate download). WinUI 3 for C# is included as well, marked as third-party, because it ships as a NuGet package (the Windows App SDK). Toolkit variants show up in the per-task tables but not in the overall geo-mean or the composite score.

Each task folder holds the specification (`README.md`), its sizes and arguments (`task.json`) and the expected outputs. Input data is generated deterministically into `data/` and checked against `tasks/data-checksums.json`.

## Languages

`languages/<id>/` has a `lang.json` (toolchains, build and run commands for each OS), a `README.md` (install steps and design notes) and `src/<task>.<ext>`: one readable, commented file per task.

| | | | |
|---|---|---|---|
| C (gcc, clang, MSVC) | C++ (g++, clang++, MSVC) | Rust (rustc, LTO) | Go |
| Swift | Objective-C | Fortran | x86-64 Assembly (NASM) |
| C# (JIT, Native AOT) | Visual Basic .NET | Java | Kotlin |
| JavaScript (Node, Deno, Bun) | TypeScript (Node, Deno, Bun) | Common Lisp (SBCL) | Haskell (GHC) |
| Python | PHP (± JIT) | Perl | Lua |
| R | | | |

Where a standard library lacks something (Lua, Haskell and Fortran have no sockets; C and Fortran have no hash map), the code either writes it by hand, which shows up as more lines, or marks the task `unsupported` with the reason. See [`languages/README.md`](languages/README.md) to add a language.

## Costs

`config/costs.json` holds every assumption, with sources, and the web page lets you change the inputs:

- **Developer:** (code lines ÷ lines per hour + fixed overhead per task) × hourly rate for the language.
- **AI:** tokens in the source × attempts, plus context tokens per attempt, priced per model (Anthropic, OpenAI, Google, xAI, DeepSeek, Mistral, Qwen, Kimi and GLM, as of 2026-12-10).
- **Running:** cost per million executions on small/general/ARM/compute VMs, packed by CPU or memory, and on a serverless function billed per GB-second. HTTP is costed per request.

## Capabilities and ecosystem

Two scores don't come from running code:

- **Capabilities** (`config/capabilities.json`): an editorial level (first-class / solid / possible / not practical) for nine areas (desktop GUI, web server, web front end, mobile, CLI, systems, data/ML, scripting, games), plus which of 12 common features ship in the standard distribution (JSON, CSV, regex, gzip, HTTP client and server, TLS, SQLite, threads, Unicode, date/time, GUI). On the page you tick the areas your project needs. Weak areas add a **gap cost** in hours × the language's hourly rate: the price of third-party code to vet, or of a second language and team.
- **Ecosystem** (`config/ecosystem.json`): how many developers use the language (Stack Overflow Developer Survey 2026 × SlashData's 48.4 M developers), TIOBE (December 2026), Stack Overflow question counts and GitHub repositories (a proxy for Q&A and for how much of the language AI models have been trained on), and editorial 1–5 ratings for documentation, learning material and tooling. All sources are in the file.

## Composite score

`config/scoring.json` sets the default weights for speed, CPU, memory, start-up, artifact size, code size, standard-library coverage, dependencies, capabilities and ecosystem. Each measured metric scores 100 × best ÷ value, as a geometric mean over the tasks. The sliders on the page change the weights live.

## Publishing on GitHub Pages

The `docs/` folder is the site. Commit it, then in the repository go to *Settings → Pages → Deploy from a branch → `main` / `/docs`*. The page is one self-contained HTML file with no external scripts, fonts or trackers, so it also works opened from disk.

## Layout

```
run.ps1 / run.sh            entry points
tools/bench/bench.cs        the harness (C# file-based app; lib/*.cs, report/template.html)
tasks/<task>/               specification, sizes, expected outputs
languages/<lang>/           lang.json, README.md, src/<task>.<ext>
config/                     costs.json, scoring.json, capabilities.json, ecosystem.json, profiles.json, report.json (page colours and labels),
                            local.json (machine-specific, git-ignored)
data/                       generated inputs (git-ignored)
build/                      compiled programs, scratch files (git-ignored)
results/runs/<machine>/     raw results, one JSON file per run
results/shots/<machine>/    GUI screenshots from `shots` (PNG + shots.json)
docs/                       generated site: index.html, RESULTS.md, data/results.json, shots/
scripts/                    toolchain installers
```

## Roadmap

Planned tests, each with a specification and expected output so every language returns the same result:

- **REST API**: CRUD routes over an in-memory store, validation errors.
- **Web page**: server-rendered HTML from a template with escaping, static files, forms.
- **Raw networking**: a TCP echo/framing protocol, UDP, many concurrent connections (C10k-style).
- **Database access**: SQLite where the standard library has it (Python, PHP, …); elsewhere it is counted as a dependency.
- **More file formats**: PNG decode, a ZIP listing, UTF-8 normalisation, a log parser.
- **Full applications**: a URL shortener, a static-site generator and a job queue, built to one spec in every language.
- **Concurrency**: parallel map-reduce over the word corpus, measuring scaling with the core count.
- **Cold vs warm**: in-process repetition to separate start-up and JIT warm-up from steady-state speed.
