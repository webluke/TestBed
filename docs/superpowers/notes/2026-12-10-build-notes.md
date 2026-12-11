# Build notes (2026-12-10)

Read this before stage 4, stage 5, report work, or any change to scoring. It is the review of the tree as it stands. The plan's checkboxes are all still empty; do not treat the plan as a status board, and do not re-implement the ten apps from scratch.

**Language sources:** `docs/superpowers/notes/2026-12-10-language-results.md`. Read it before "fixing" a slow task or trusting a fast one. The Windows list-box result is Stardock Start11: `Start10_64.dll` inside `explorer.exe` handles `NotifyWinEvent` for every `LB_ADDSTRING` (6–8 s for 100,000 items here, about 1 s on a private desktop or with Explorer restarted before that DLL is injected). The harness now runs Windows `ui-list` on a private desktop, so new results leave Start11 out. Do not replace the control. Quitting Start11.exe does not unload the DLL. Two results are wrong for a reason in the source and should be fixed before the next measured run: Python and PHP `gunzip` call a C CRC after a raw inflate that does not check the trailer, and Python `http` on the Mac is 35.7 s because `http.server` writes the response in two socket writes with no `TCP_NODELAY`. R `fileio`, Haskell `sort`, Lua `gunzip`, and VB `csv` are slow because they follow the spec; do not replace them with a faster algorithm. Windows `http` is about 1 s for every language, including C and Rust, so that column is not the servers.

## Where the work actually is

Stages 1–3 are in the source tree: harness drivers, the ten app specs, and implementations across the languages. `config/profiles.json` and the report already know about profiles.

Nothing under `results/runs/` is an app-task timing. `docs/data/results.json` (generated 2026-12-10) has 361–404 `ok` results per machine, all from `hello` through `ui-list`. Every app column in `docs/RESULTS.md` is "not run" (`biz-desktop`, `biz-web`, `photo-edit`, `orders-api`, `invoice`, `log-analyzer`, `spreadsheet`, `chat-server`, `backup-sync`, `sensor-decode`).

Third-party variants are not built. The language-level `third_party` arrays are empty. The only third-party variant that exists is C# `winui3` (`Microsoft.WindowsAppSDK`), from before this wave. The "with common libraries" tables are copies of the standard-library tables.

The pick list is approved. Follow the banner at the top of `docs/superpowers/specs/2026-12-10-third-party-picks.md`, not the older sentences under it:

- Age-borderline picks (⚠, last release over 12 months) stay, and the report must flag them "last release over a year ago".
- Every system install in that doc is approved on Windows, macOS, and WSL.
- Image libraries are in, as a fifth need group `image`, used by `image` and `photo-edit`. The section "Optional: image libraries" recommends skip. That recommendation is overruled. The section only names some languages; finish the pick list under the same policy (one common maintained permissive library, versions, transitive deps, install location) and write it into that spec before installing anything.

## Do not trust the current job rankings

`docs/RESULTS.md` leads with "which language fits which job." Those totals are not measurements of the jobs.

`Profiles.Rank` (`tools/bench/lib/Profiles.cs`) averages a metric only over profile tasks that this language has an `ok` result for, and it takes coverage from `lang.json` (`implemented`), not from the results. The page's composite does the same drop-missing-tasks geometric mean in `renderScore` (`tools/bench/report/template.html`). A task nobody has run disappears from speed and still counts as covered.

Checked against `docs/data/results.json`:

- WSL "SaaS" ranks Assembly first at 72. Its speed, CPU, and memory are 100. The only picks are `http` and `json`. `orders-api` (weight 3), `biz-web` (weight 2), and `chat-server` (weight 1) are not in the average. Coverage is still 78 because those sources are marked implemented. C is at 68 with coverage 100.
- Windows "Business apps" ranks Python first at 69, timed only on `json`, `csv`, and `hello` (speed 25). The lead is code size, artifact size, capabilities, and ecosystem. `biz-desktop`, `biz-web`, `invoice`, and `spreadsheet` are 10 of the 13 task weight and have no numbers.
- Windows "Developer tools" ranks Python at 74 on `fswalk`, `gunzip`, and `hello`. `backup-sync` (weight 3) and `log-analyzer` (weight 2) were not run. Rust's speed on the tasks that were run is higher (85 vs 59).

Same staleness inside the old tasks: Fortran and Haskell `http` are `unsupported` in the saved results on all three machines, and both `lang.json` files now describe a socket implementation. Coverage still gives them full SaaS credit. Re-`check` those; do not leave the stored status in place.

Assembly has no `biz-web` or `biz-desktop` source and no keys for them in `languages/asm/lang.json`. A missing key is `todo` (`Config.LangDef.TaskStatus`). The gap list in `Report.cs` skips tasks that are absent from `lang.json`, so the hole does not appear in RESULTS.md. `languages/README.md` already says every task id should appear. Either implement those two or mark them `unsupported` with a reason. Do the same for any other language with a missing task key.

## Scoring change to make before regenerating the page

Both `Profiles.Rank` and `renderScore` need the same rule. Regenerating the report without this change reprints the bad rankings.

1. If any task with weight in a profile has no `ok` result on this machine, do not publish a total for that profile. RESULTS.md and the page say "not measured". They do not rank languages on the leftover tasks. Today that means every profile, because each one weights at least one app task.
2. Once a task does have `ok` results on the machine, a language that claims it (`lang.json` says implemented) and has no `ok` of its own does not drop that task out of its mean. Dropping it is what let Assembly beat C. Keep the task's weight in the denominator. A geometric mean cannot take a zero ratio; withholding that language's profile total until each task it claims has an `ok` on this machine is the behavior to implement. Unimplemented tasks stay a coverage penalty only.
3. Coverage on a machine follows the latest result when one exists. `lang.json` says implemented and the saved result is `unsupported` or `todo` counts as not covered until a newer `ok` exists. Fortran and Haskell `http` are the current cases.
4. The overall composite is a 24-task score only when the app tasks have `ok` results. Until then the page must not present the 14-task geometric mean as the 24-task composite.

Add a `bench selftest` that feeds `Profiles.Rank` two fixtures:

- Profile weights `orders-api` 3 and `http` 2. No `orders-api` results. No language gets a total.
- Everyone has `http`. Language A is fastest on `http` and has no `orders-api` result. Language B has both and is slower on `http`. A does not outrank B.

The gap list should also print `todo` and missing task keys, with the language name and task id.

## What to build

Stage 4, then stage 5. The full measured run stays blocked until the owner says go.

### Third-party variants

One variant per language per need group (`web`, `gui`, `data`, `net`, `image`), id like `web-axum`, only the tasks that group changes:

| Group | Tasks |
|---|---|
| web | `biz-web`, `orders-api`, `http` |
| gui | `biz-desktop`, `photo-edit`, `ui-window`, `ui-list` |
| data | `json`, `csv`, `invoice`, `log-analyzer` (only the tasks that library actually changes; no pick changes `spreadsheet`) |
| net | `biz-desktop` (the HTTP-client path only; the raw-socket half stays hand-written) |
| image | `image`, `photo-edit` |

Variant shape is the existing one in `languages/README.md`: `tasks`, `source`, `third_party` listing every transitive package, project-local install, pinned versions. Language-level `third_party` stays empty. A third-party import in a standard-library source file is a bug. WinUI 3 is the pattern for a third-party variant that already builds (`languages/csharp/lang.json`, `third_party: ["Microsoft.WindowsAppSDK"]`).

Stdlib rows keep their current rules. The `http` task stays a raw server in the stdlib row; the web-framework variant is a separate row. Perl's stdlib rows must not see the CPAN tree installed for the Perl variants (`PERL5LIB` / `local::lib` only on those variants). Strawberry Perl already bundles some of those modules.

`image` and `photo-edit` expected files are exact integer PPM/PGM checksums. A library that blurs in floating point will not match. Do not edit the expected bytes to fit the library. Use the library only where the checksum still matches (load, store, display). If it cannot, that variant does not claim the task; say so in the pick-list notes.

Age-flagged picks stay and are labeled in the report. System installs from the pick list are approved; anything not on that list still needs the owner. Project-local installs (venv, `node_modules`, Cargo, NuGet, Maven, `build/perl5`, `build/R-lib`, Quicklisp, vendored headers) do not.

Toolkit variants and third-party variants still get no standalone composite. They feed the "with common libraries" profile view only: best row per task by the profile's metric weights, dependencies = distinct packages of the picked rows, transitive included.

### Then verification, still without a saved full run

`check` all 24 tasks, all languages, all variants, on Windows, WSL, and the Mac. Then one `run --no-save --runs 1 --warmup 0` per machine. Fix failures. Fortran and Haskell `http`, and Assembly's two missing GUI apps, are part of this pass. After the scoring change, `report` may be regenerated; the profile sections should say "not measured" until the app tasks have `ok` results.

Ask the owner before the full measured run (about 3 hours of a quiet Windows machine, Mac and WSL alongside). Agents use `check` or `run --no-save` only.

## Leave these rules alone

They are specified on purpose. A cleanup that "improves" them breaks the comparison.

- Same algorithm, idiomatic code. No BLAS, no `zlib.crc32`, no `%*%`. Vectorised R and a Python slice assignment are fine.
- App tasks may use first-party tools that ship with the language or its vendor SDK. Third-party packages only in third-party variants.
- `orders-api` flushes the journal to the OS and does not `fsync`. `restart_ms` is time-to-ready of a clean second start, the replay check. It is not a power-loss test.
- `spreadsheet`: the default sheet has a 10,000-cell `A(n)=A(n-1)+1` chain. Evaluation must not use call-stack depth proportional to that chain. Cycles are decided from the formula text, including both branches of `IF`.
- `sensor-decode`: 64 KiB read buffer, and the input has a packet that straddles a 65,536-byte boundary. Stream it. Bounded memory.
- Customer names include non-ASCII text, emoji, quotes, `<script>`, and `&`. They round-trip through JSON, form encoding, and HTML escaping.
- `http` uses one connection per request, closed with a reset, so languages do the same accept/parse/respond work. Do not turn the stdlib task into keep-alive.
- The harness client shares the machine with the server. A 500-client `chat-server` run can be client-bound. Keep that next to the latency numbers.
- Windows `ui-list` runs on a private desktop (`"windows_desktop": "private"` in its `task.json`, `PrivateDesktop` in `ProcessRun.cs`). That keeps Start11's global `EVENT_OBJECT_CREATE` hook, and any other WinEvent listener on the interactive desktop, out of the measurement. The harness switches the screen to that desktop for each run (`SwitchDesktop`) and back afterwards. Do not make it hidden: on an uncomposited desktop `GetDC(NULL)` is about twice as slow and tkinter's insert doubled. The screen must stay unlocked during a measured run, or `ui-list` fails. Do not move it back to the interactive desktop, and do not set `BENCH_DESKTOP=interactive` for a measured run. Saved Windows `ui-list` results from before 2026-12-10 are interactive-desktop numbers measured once; they are not a clean language comparison and get replaced by the next measured run. `ui-window` and the GUI apps still use the interactive desktop.
- Compare rows inside one machine. WSL on this PC has 4 logical cores; Windows has 32. The cost model's ARM profile reuses x86 CPU times until someone runs an ARM measurement. The Mac results are real M4 timings and are a different machine.
- Logical CPUs 14 and 15 on the Windows i9-14900KF are faulty (`exclude_cpus` in `config/local.json`). A sporadic wrong WSL result is re-run before it is debugged.
- The science profile is naive loops until the data-library variants exist. There is no parallel task, so core count shows up in the servers and not in `matmul`.
- GUI tasks run only with a desktop session. `BENCH_HOLD_MS` is for `bench shots` only. Measured runs do not set it.
- Default optimisation only on stdlib rows (`-O2`, Release, default GC and JIT). LTO, AOT, clang, PHP JIT stay separate variants.

## Doc drift to fix when you are in these files

Do not do this as a drive-by across the repo. Fix the sentence you are already editing.

- `README.md` roadmap still lists a REST API, a web page, raw networking, and a log parser as future work. Those are the app tasks. Still actually unfinished: cold vs warm, SQLite, PNG, ZIP, UTF-8 normalisation, parallel map-reduce, and the larger apps (URL shortener, static site generator, job queue).
- `tasks/README.md` says `sort` generates 1M integers. `tasks/sort/task.json` default is `2000000`. The root README has 2M.
- `docs/METHODOLOGY.md` limitations still say these are kernels and point at that roadmap. The app sources exist. The published numbers are the original 14 tasks until a measured run is saved.
- `docs/superpowers/specs/2026-12-10-app-workloads-design.md` still says "draft for approval". The owner has been executing it. Don't revert settled decisions (apps count in the overall score, first-party frameworks on apps, two profile views).
- The plan file's checkboxes: check a box only after you have verified that step, not from this note.

## Harness habits

- Own harness copy: `dotnet build tools/bench/bench.cs -c Release -o build/harness-<agent>`. Do not rebuild `build/harness-dev` while another agent is using it.
- No git commits unless the owner asks. The repo has no commits yet.
- `{tmp}` is emptied before each app run. A `restart` task's second start must see what the first start left there.
- Expected output comes from the Python reference (`expect --lang python`) and is cross-checked by another language before it is treated as the spec. A mismatch is a spec question, not a silent edit of the expected file.
