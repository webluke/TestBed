# Methodology

This page explains how the numbers in [RESULTS.md](RESULTS.md) and on the [web page](index.html) are produced, and what they do and don't tell you.

## Principles

1. **Same algorithm, idiomatic code.** Every implementation follows the task specification in `tasks/<task>/README.md`: the same algorithm, inputs and output format. Inside that, the code is written the way a competent programmer in that language normally would. Vectorised R or a slice assignment in Python is fine; handing the core work to a C library is not (no BLAS, no `zlib.crc32`, no `%*%`).
2. **Standard library only.** No package managers, no third-party modules. When the standard library lacks something, the program writes it (a hash map in C or Fortran, a CRC everywhere) or marks the task `unsupported` with the reason. Both outcomes show up in the metrics: more code lines, or lower standard-library coverage. Using OS APIs that every installation has (Winsock/POSIX sockets, Win32, Xlib, AppKit, POSIX file calls) is allowed and noted in the source. That includes calling them through the language's own foreign-function interface when it is part of the language standard or ships with the distribution (Fortran `ISO_C_BINDING`, the GHC FFI, Python `ctypes`, PHP FFI, SBCL `sb-alien`, Node/Deno/Bun FFI); the GUI capability score records this as tier 3, "raw OS API". The app tasks (15–24) may also use first-party tools that ship with the language or its vendor's SDK (e.g. ASP.NET Core, Go's `net/http`); third-party libraries appear only in separate third-party variants, which feed the "with common libraries" profile view and never a standard-library row. A package published by the organization that develops the language (Microsoft for C#/VB, JetBrains for Kotlin, OpenJDK for Java, the Rust project, Apple for Swift, the Deno team) counts as first-party, even when it is added from a package registry: its variants list it as `first_party`, count in the "first-party only" view and keep a full dependency score. The same package from any other publisher would be third-party.
3. **Correct or it doesn't count.** The output of every run, warm-ups included, is verified. A wrong answer is reported as `wrong-output`, never as a time.
4. **Default settings.** Release or `-O2`-style optimisation that a normal build uses, the runtime's default GC and JIT settings, no hand-tuned flags. Optional variants (LTO, static linking, clang, Native AOT, PHP's JIT, ...) appear as separate rows so their effect is visible.
5. **Reproducible inputs.** Inputs are generated deterministically from a seed (`dotnet tools/bench/bench.cs -- gen`) and checked against `tasks/data-checksums.json`. Random numbers inside programs come from the same Park–Miller LCG (`state = state × 48271 mod 2³¹−1`), which every language can compute exactly.

## A run, step by step

For each language → toolchain variant → task:

1. **Resolve** the tools named in `lang.json`. Tool lookup tries the paths in `config/local.json`, then glob patterns in `lang.json`, then `PATH`. Scoop shims are followed to the real executable, so the launcher isn't measured. A missing tool means the row is skipped (`missing-toolchain`).
2. **Build** into `build/<lang>/<variant>/<task>/`, timed. The **artifact** is then measured: the executable, jar, output folder, or script.
3. **Warm up** (default 1 run, unmeasured but verified), then **measure** (default 5 runs). Each run is a fresh process. Server tasks get a fresh free port each time.
4. **Verify** stdout against `tasks/<task>/expected/<size>.txt`. Text must match exactly. Floating-point tasks allow a relative difference of 1e-9, with 1e-6 absolute slack for printed rounding. Output files are checked by checksum.
5. **Summarise** each metric across runs as median, min, max, mean and standard deviation. Pages and tables show the median.

Results are appended to `results/runs/<machine-label>/<timestamp>.json` as the run progresses, so an interrupted run keeps what it finished. The report takes the most recent result for each language/variant/task per machine.

## Metrics

| Metric | Windows | Linux | macOS |
|---|---|---|---|
| Wall time | `Stopwatch` from process creation to exit | same | same |
| CPU time | Job Object accounting: user + kernel for every process in the tree | `wait4()` rusage (user + sys, children included) | `wait4()` rusage |
| Peak memory | max of the main process's peak working set and the sampled sum of the tree's working sets (10 ms) | `ru_maxrss` (largest single process) | `ru_maxrss` |
| Disk I/O | Job Object I/O counters (all read/write operations, including pipes) | `/proc/<pid>/io` `rchar`/`wchar` (logical) | `proc_pid_rusage` disk bytes (physical) |
| Network | measured by the harness client (below) | same | same |

Consequences worth knowing:

- **Wall time includes start-up.** A JVM, .NET or SBCL program pays its runtime start-up on every task. The `hello` task isolates that cost, so subtract it mentally for the others, or read the CPU column.
- **CPU can exceed wall time** (CPU use > 100%) when JIT compilers, garbage collectors or a server's worker threads run in parallel.
- **Windows CPU accounting has a resolution of about 15.6 ms.** CPU figures under roughly 50 ms are coarse there; wall time uses a high-resolution clock.
- **I/O numbers are not comparable between operating systems.** On Linux they are logical bytes, on macOS physical disk bytes, on Windows all I/O operations.
- **Peak memory** for interpreters includes the interpreter itself, which is the honest cost of running the program.

### The HTTP task

The program under test is the server; the harness is the client.

1. It starts the server with a free port and polls until the port accepts connections. That delay is **time-to-ready**.
2. It checks every route (`/`, `/json?n=0`, `/json?n=10`, `/json?n=1000`, and an unknown path that must give 404), including exact bodies and `Content-Length`.
3. It sends the configured number of requests from several client threads (small: 200 × 4, default: 4000 × 8), alternating `GET /` and `GET /json?n=100`. Each request uses its own connection with `Connection: close`, which exercises accept/parse/respond the same way in every language. The client closes each connection with a reset once the full response has arrived, so thousands of requests don't exhaust ports with sockets in TIME_WAIT.
4. It records **requests/s**, latency percentiles **p50/p90/p99/max**, **bytes sent/received** on the wire, then calls `/shutdown` and reads the server's **CPU time** and **peak memory**. **CPU per 1,000 requests** is the server's total CPU (start-up included) divided by the requests served.

Client and server share the machine. That is fair across languages, but the absolute numbers are lower than with a separate load generator.

### Desktop and GUI tasks

- **json** writes a result file as well as printing a summary; the file is parsed and compared with the expected JSON structurally (same keys and array order, numbers within a small relative tolerance), so whitespace and number formatting don't matter.
- **fswalk** walks a generated directory tree with non-ASCII names and empty folders. The tree is rebuilt only when its checksum changes, so the OS file cache is warm after the first run, as it would be for a desktop app.
- **gunzip** must report the file name from the gzip header and check the trailer CRC-32. Using the standard library's inflate is expected where it exists; otherwise it is written by hand and the extra lines show in the code metrics.
- **ui-window** and **ui-list** measure GUI start-up: wall time until the window has been painted once (each toolkit's own signal: `Shown`, first `Expose`, `update()` + `after_idle`, …), plus memory and artifact size. They read widget state back so a program can't fake the output. The harness runs them only when a desktop session is available and records `no-display` otherwise. The window appears briefly on screen.

### App tasks

The `apps` group (tasks 15–24, `tasks/README.md`) is ten small but real applications. They may use first-party tools that ship with the language or its vendor's SDK (ASP.NET Core, Go's `net/http`, Python's `http.server`, the OS GUI toolkit, …), and servers may use threads. Every app run starts with an empty scratch folder (`{tmp}`), so nothing a previous run left behind (a journal, copied files) changes the result.

- **Batch apps** (invoice, log-analyzer, spreadsheet, backup-sync, sensor-decode) are measured like the core tasks. A folder the program writes (backup-sync's copies) is checked by a fingerprint: SHA-256 over the sorted lines `relative/path<TAB>sha256` of every file in it.
- **Server apps** (biz-web, orders-api, chat-server) are driven by the harness, like `http`: it starts the program on a fresh port, records **time-to-ready**, then a driver plays the clients (scripted browser sessions, a mixed JSON API load, many chat connections), checks every response, and ends the program through its shutdown route; a server that has not exited 10 s later is killed and the run fails. Throughput, latency percentiles, bytes on the wire and **CPU per 1,000 requests** (or messages) are recorded as for `http`; the program's CPU time and peak memory cover the whole run, start-up and load included.
- **Durability (orders-api).** After a verified run the harness starts the program a second time with the same arguments and scratch folder, so it replays its journal, and checks that the replayed state matches. The second start's time-to-ready is reported as **restart time**; nothing else of the second run is measured.
- **GUI client (biz-desktop).** The harness runs a records server on a fresh port before the GUI program starts; the program loads and saves customers through it, and after it exits the harness checks the requests it received and the program's printed summary. Wall time, CPU and memory are the GUI program's, as for the other GUI tasks.
- **GUI apps** (photo-edit, biz-desktop) run only with a desktop session, like `ui-window`.

## Code metrics

Computed from the source files, so they are the same on every machine:

- **Code lines** are lines with anything other than comments or whitespace. Comment syntax comes from `lang.json`.
- **Comment lines** count lines that are only comment. Implementations are asked to be well documented, so this mostly shows documentation style, not quality.
- **Bytes** and **estimated tokens** count the source size. Tokens are about 1 per 4 characters of identifier text plus 1 per symbol, roughly what an LLM reads and writes.
- **Imports** are distinct modules, headers or packages, found with regexes from `lang.json`.
- **Shared files.** Files in `src/` that belong to no task (e.g. assembly's `abi.inc`) are split evenly across the language's implemented tasks.

## Cost model

All inputs live in `config/costs.json` and can be changed on the web page. These are models, not quotes.

**Developer cost** for one implementation:

```
(code_lines / 20 lines per hour + 0.5 h overhead) × hourly rate for the language
```

The 20 lines per hour covers finished, tested and documented code, including design and debugging. The rates are illustrative fully-loaded US rates per language specialty ($55–$90/h).

**AI cost** for one implementation, with A = 3 attempts, C = 6,000 context tokens per attempt (spec, instructions, error output) and T = tokens in the final source:

```
input  = A × C + (A − 1) × T        (each retry re-reads the previous draft)
output = A × T
cost   = input / 1M × input price + output / 1M × output price
```

Prices are standard list prices (no batch discount, short-context tier) for 23 models from Anthropic, OpenAI, Google, xAI, DeepSeek, Mistral and open-weight models served by Together AI, as of 2026-12-10. `costs.json` has the source URL for each.

**Running cost per million executions** on a profile:

- **VM** (small 2 vCPU/4 GB at $0.042/h; general 4/16 at $0.192/h; ARM 4/8 at $0.136/h; compute 16/32 at $0.68/h): the VM is assumed fully packed. Executions per hour = min(vCPU × 3.6M ms ÷ CPU ms, ⌊memory ÷ peak memory⌋ × 3.6M ms ÷ wall ms), so it is limited by CPU or by memory, whichever runs out first.
- **Serverless** ($0.0000166667 per GB-second + $0.20 per million requests, memory rounded up to 128 MB steps): billed memory × wall time.
- **HTTP** is costed per request: CPU per request on a VM; p50 latency × memory on serverless.

The ARM profile reuses x86-64 CPU times. Run the benchmark on an ARM machine for real numbers.

**Total cost** = one-off writing cost (developer or AI) + running cost × executions per month × months (default 1M/month for 12 months on the general VM).

## Composite score

For each metric (speed, CPU, memory, start-up, artifact size, code size), a toolchain scores `100 × best ÷ value` on each task, and the scores are combined with a geometric mean over the tasks that have results on the machine. 100 means best on every task, and 50 means twice the best on average. A toolchain that implements one of those tasks (coverage below is above 0) but has no passing result for it gets no composite and is listed as incomplete, rather than being averaged over only the tasks it passed. Two more metrics come from the language itself:

- **Task coverage** ("std-lib coverage" in `config/scoring.json`) is 100 × the share of tasks the language can do first-party on this machine, per task with its best first-party toolchain (GUI toolkit variants such as .NET MAUI included; a third-party row may also use the language's third-party rows): a task counts only if `lang.json` implements it for the machine's OS and the latest saved result there is not `unsupported` or `todo` (a newer `ok` restores it). It is not the 12-feature checklist in the capabilities table.
- **Dependencies** is 100 ÷ (1 + third-party packages), so it is 100 everywhere today by design.
- **Capabilities** = 75% × the average level score over the areas the project needs + 25% × the share of the 12 standard-library features the language ships. A level says how well the language fits that kind of work: 3 = one of the mainstream, first-choice languages for it (Java, C#, Go, JavaScript/TypeScript, PHP and Python for web back ends; C#, Java, Swift and C++ for desktop GUIs), 2 = works well but a smaller or less standard choice, 1 = possible with workarounds, 0 = not practical. Whether the tools are first-party is scored separately (coverage, standard-library features). Level scores are 0, 25, 60 and 100 (`level_scores`), steeper than level ÷ 3 so a first-choice language stands out from one that merely works. Levels are editorial and documented in `config/capabilities.json`.
- **Ecosystem** = weighted mean of popularity 30 (log-scaled survey share and TIOBE rating), knowledge base 30 (log-scaled Stack Overflow questions and GitHub repositories with ≥10 stars), documentation 25 (editorial 1–5 for docs, learning material and tooling) and sentiment 15 (Stack Overflow "admired" share).

Standard-library coverage counts a task that works on only some operating systems (typical for GUI tasks) as platforms ÷ 3. GUI toolkit variants (a language's second UI system, measured on the GUI tasks only) are left out of the composite score, because a score from two tasks isn't comparable with one from fourteen. A variant that needs a third-party package (Avalonia) names it in its label and in its dependency score; one that needs a first-party package (WinUI 3, .NET MAUI, Compose, JavaFX) is marked first-party (the packages are listed on hover on the web page) and keeps its score.

The ten app tasks count in the composite like the others, so it is a 24-task score once every task has results on the machine: an app task a language can't do lowers its coverage, and the per-metric scores include the app tasks. Server apps contribute their wall time (a fixed amount of driven load plus start-up), like `http`. Until every task has results on a machine, the page titles the ranking "Score over the N measured tasks (not the 24-task composite)" and names the tasks it covers and the ones it does not; RESULTS.md labels its wall-time geo-mean column the same way. Saved results can also trail the sources: Python's Mac `http` result (35.7 s) and the Python and PHP `gunzip` results predate source fixes made on 2026-12-10 and keep their old numbers until the next measured run.

The composite is the weighted average, using the weights in `config/scoring.json` (capabilities 30, speed 15, GUI/web options 15, code size 10, coverage 10, ecosystem 10, CPU 5, memory 5, dependencies 5, start-up 5, artifact 5), minus the no-option penalty below. Capabilities carry the largest single weight because whether a language is a real option for the work comes first; speed is one metric among several, and the five performance metrics together still make up 35%. Everyone weighs these differently, which is why the page has sliders.

### GUI and web options

Speed is not why most people pick a language for a desktop app or a web service: they pick it for the toolkits and frameworks they can build it with. `config/options.json` lists, per language, the main GUI toolkits and web frameworks, only the common ones, each tied to the variants that implement it. Each option has a kind:

| Kind | Weight | Meaning |
|---|---|---|
| first | 1.0 | First-party toolkit or framework: the standard distribution or the language/platform vendor's own (WinForms, WPF, Swing, AppKit, tkinter, ASP.NET Core, Go `net/http`, Ktor) |
| basic | 0.5 | A first-party HTTP server with no framework on top (JDK `HttpServer`, Python `http.server`, `node:http`) |
| third | 0.6 | A common third-party toolkit or framework (Qt, Avalonia, Django, Spring Boot, Express) |
| raw | 0.2 | The raw OS API or hand-written HTTP on sockets: it works, but nobody would choose it to build the app |

An option counts only through its own passing results on the machine: its credit is the kind weight × the share of the area's tasks (GUI: `ui-window`, `ui-list`, `photo-edit`, `biz-desktop`; web: `http`, `biz-web`, `orders-api`) that one of its variants passed there in the latest saved run. An option that is listed but not built, not run or failing counts 0, so a framework is never scored on its reputation. The weighted count maps to points: 0 → 0, 1 → 50, 2 → 75, 3 → 90, 4 or more → 100, linear in between. One first-party option that passes everything scores 50, two score 75; each extra option adds less.

**No option.** For each area the project (or job) needs in which the language has no passing option other than raw ones, 15 points come off the total (`no_option_penalty`). A language with no real way to build a GUI or a web service loses a lot on the overall score, however fast it is.

**Views.** The first-party view counts first, basic and raw options; the libraries view also counts third-party ones. The options sub-score is the mean of the needed areas' points. It is weighted 15 in the composite (when the project needs a desktop GUI or a web back end on the page's "needs" ticks) and 15 (`defaults.options` in `config/profiles.json`) in every job that requires `desktop_gui` or `web_backend`. `bench selftest options` checks the credit, points, views and penalty on fixtures and that every variant named in `config/options.json` exists. The options table on the page and in RESULTS.md lists each language's options per machine, dimming the ones without passing results.

### Gap cost

For each area the project needs, a language that is first-class there adds nothing; solid adds 25%, possible 60% and not practical 100% of the area's hours (160 h for a GUI or a web server, 240 h for mobile, 40 h for CLI, …). Each standard-library feature that is missing adds its hours too (8 h for JSON, 40 h for TLS, …). The total is priced at the language's hourly rate. It is a rough, transparent stand-in for "you will need a third-party framework or a second language for this"; edit the hours in `config/capabilities.json`.

### Ecosystem data

| Source | Used for |
|---|---|
| [Stack Overflow Developer Survey 2026](https://survey.stackoverflow.co/2026/technology/data/languages) (n = 14,099) | share of respondents who used the language, "admired" |
| [TIOBE Index, December 2026](https://www.tiobe.com/tiobe-index/) | search-engine popularity rating and rank |
| [SlashData](https://www.slashdata.co/) | 48.4 M developers worldwide, to turn survey shares into rough head counts |
| [Stack Exchange API](https://api.stackexchange.com/docs/info-by-tags) | questions per language tag |
| [GitHub search API](https://docs.github.com/en/rest/search/search) | repositories with ≥10 stars by primary language |

Survey respondents lean towards web development, and TIOBE undercounts TypeScript (people search for JavaScript), so read these as orders of magnitude.

## Use-case profiles

The composite answers "which language is best overall?". Profiles answer "which language should I use for this kind of job?". `config/profiles.json` defines eight (business apps, SaaS back end, data processing, creative tools, developer tools, science, real-time, embedded); each has task weights, metric weights, the capability areas the job requires and an ecosystem weight. Every machine gets two rankings per profile:

- **First-party only:** the language's rows without third-party packages: the standard distribution plus packages from the language's own organization (see rule 2).
- **With common libraries:** all of the language's rows, third-party variants included.

A language's profile score on one machine:

1. **Best per task.** For each metric (speed = wall time, CPU, memory, artifact size, code lines) and task, "best" is the lowest value among all results on the machine, every language and variant, so both views share one scale. Per task, the language's row with the highest task score (weighted geometric mean of `100 × best ÷ value` over those metrics, using the profile's metric weights) is picked. So a language is judged at its best toolchain per task, and in the libraries view a third-party variant wins a task only if it does better.
2. **Metric scores** = weighted geometric mean of the picked rows' `100 × best ÷ value`, weighted by the profile's task weights. **Start-up** = `100 × best ÷ wall time` of the best `hello` row.
3. **Coverage** = `100 ×` the task-weighted share of the profile's tasks the language can do on this machine, taking the best of its variants that have results here. A task counts when `lang.json` implements it for the machine's OS and the latest saved result for it is not `unsupported` or `todo`; a newer `ok` makes it count again. An OS-limited task counts platforms ÷ 3. In the first-party view a task that only a first-party package variant can do (C# GUI on macOS through .NET MAUI) counts as covered; in the libraries view so does one only a third-party variant can do. **Capabilities** = `100 ×` the mean level score (0, 25, 60, 100) over the profile's required areas (`config/capabilities.json`). **Dependencies** = `100 ÷ (1 +` the distinct third-party packages of the picked rows, transitive ones included`)`, so 100 in the first-party view. **Ecosystem** as in the composite.
4. **Total** = weighted average of the available sub-scores, with the profile's weights; coverage, capabilities, options and dependencies use `defaults` in `profiles.json` (15, 30, 15, 5) unless the profile sets its own. **Options** (only in jobs that require a desktop GUI or a web back end) is the GUI/web options score described above, in the view's kinds; each required area with no non-raw passing option takes 15 points off the total. A language needs at least one passing task of the profile to get a total.
5. **Withheld totals.** If any task with weight in the profile has no `ok` result on the machine from any language, the profile is **not measured** there: nobody gets a total, and RESULTS.md and the page say "not measured" and list the missing tasks instead of ranking languages on the remaining tasks. Once every weighted task has results, a language that claims one of them (coverage above 0) but has no `ok` row of its own in the view is **incomplete**: its total is withheld and the missing tasks are listed. The task does not drop out of its mean. A task the language does not implement only lowers its coverage. `bench selftest scoring` checks these rules on fixtures.

Profiles mix old and new tasks: the old tasks keep their rules (e.g. `http` is a raw standard-library server), while the apps may use first-party frameworks. The scores are in `docs/data/results.json` (`hosts[].profile_scores`) and in RESULTS.md. The page leads with them (top five per job, then a languages × jobs grid with the best score in each column starred), and RESULTS.md opens with the top three per job and the same grid. Bars and dots are coloured by how a language runs (native code, managed VM/JIT, JS engine, interpreted; `config/report.json`); the colour is identity only and plays no part in any score.

## Limitations

- **One machine at a time.** Compare rows within a machine, not across machines. Labels name the OS, architecture and CPU; hostnames and user names are never recorded.
- **First launch on macOS.** macOS checks every newly built executable the first time it runs, which adds about 150–200 ms. `check` (one run, no warm-up) shows this; `run` discards it with the warm-up run.
- **Linux memory floor.** On Linux the program is forked by a tiny C helper (`tools/bench/native/spawn.c`), because a process spawned straight from the .NET harness inherits the harness's memory high-water mark in `ru_maxrss`. The helper's own few hundred KB are the floor of what can be reported.
- **A faulty core on the Windows test machine.** Its i9-14900KF has one physical P-core (logical CPUs 14 and 15) that sometimes computes wrong results even with the current microcode (0x12F): pure-Perl `matmul` printed a wrong sum in 3–6 of 8 runs pinned there and in none of the runs on other cores, and Strawberry Perl, PHP's JIT and .NET's `HttpListener` hit random memory corruption. The Windows results were measured with those CPUs excluded (`"exclude_cpus": [14, 15]` in `config/local.json`, applied through the Job Object affinity and recorded in the results file). WSL's virtual CPUs can't be pinned, so the few WSL results that failed verification because of it were re-run; every reported result passed verification, and timings don't depend on which core ran the program. The Mac is unaffected.
- **GUI tasks see the whole desktop.** GUI timings include whatever else is installed and listening to window events. On the Windows test machine the native Win32 list box is not itself the multi-second cost. A probe that does what the Win32 programs do — `WM_SETREDRAW` off, `LB_INITSTORAGE`, then one `LB_ADDSTRING` per line — spends essentially all of that time inside `NotifyWinEvent` / `NtUserNotifyWinEvent`. No extra DLL is loaded into the probe. The listener that makes it expensive is **Stardock Start11**: `Start10_64.dll` is injected into `explorer.exe`. With Explorer stopped, or with Explorer restarted before Start11 injects, 20,000 items took about 0.09–0.24 s, the same as a private desktop (0.10 s). Once `Start10_64.dll` was back in Explorer, the same 20,000 items took about 0.75 s. At 100,000 items on this desktop the insert was 6.1–8.1 s, against 0.58–1.1 s on a private desktop with no Start11. Killing `Start11_64.exe` alone does nothing, because the DLL and its event hook stay inside Explorer until Explorer is restarted. Painting was under 10 ms, and a message-only window was still slow. `LBS_NODATA` for 100,000 rows was 1.4 ms. Toolkits that draw their own list (Tk, Swing, WPF) are not affected. Start11 registers that hook (`EVENT_OBJECT_CREATE`, every process) from `Start10_64.dll`, and a WinEvent hook only sees the desktop it was registered on. **From 2026-12-10 the harness runs Windows `ui-list` on a private desktop** (`"windows_desktop": "private"` in `tasks/ui-list/task.json`), so Start11 and other desktop listeners are not in the number. The harness switches the screen to that desktop for each run and back when the program exits, because a hidden, uncomposited desktop makes `GetDC(NULL)`/`ReleaseDC` about twice as slow, which made Tk's list insert about 2× slower; a failed switch (locked screen) fails the run rather than measuring hidden; the run file lists such tasks under `settings.private_desktop_tasks`. `BENCH_DESKTOP=interactive` measures the real desktop on purpose. `bench shots` keeps the visible desktop. Windows `ui-list` results saved before that date were measured once, on the interactive desktop with Start11 loaded, and say more about Start11 than about the language; do not mix them with newer ones. `ui-window` and the GUI apps still run on the interactive desktop.
- **Noise.** Background activity, CPU frequency scaling, thermal limits and antivirus scanning of freshly built executables all add noise. Warm-up runs absorb the first-run scan; check the ± column and re-run if a result looks odd.
- **Small programs.** These are kernels, not applications. They show runtime start-up, the quality of basic code generation and the standard library, not how a language behaves in a 100,000-line codebase. See the roadmap in the [README](../README.md) for the larger tests planned.
- **The author's skill counts.** Faster versions of almost everything exist. Improvements are welcome if they stay idiomatic, use only the standard library and follow the same algorithm.
