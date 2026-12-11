# App Workloads Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add ten app-style tasks, use-case profiles, third-party variants and a profile-first report to the cross-language benchmark, verified on three machines but not yet fully measured.

**Architecture:** Tasks stay data-driven (`tasks/<id>/task.json` + README + expected output). The harness gains *app drivers* (records server, browser, orders load + restart, chat clients), an `output_dir` verifier and generated app data. Python implementations double as reference implementations (`expect --lang python` records expected output); C# and Go pilots cross-check them before the other 18 languages roll out in parallel agent waves.

**Tech Stack:** .NET 11 C# file-based harness (`tools/bench/bench.cs`, `lib/*.cs`), 21 language toolchains, vanilla HTML/JS report template.

**Spec:** `docs/superpowers/specs/2026-12-10-app-workloads-design.md` (read it first; this plan only adds the decisions the spec leaves open).

**Build notes:** `docs/superpowers/notes/2026-12-10-build-notes.md` (read before stage 4, stage 5, or any scoring or report change). Stages 1–3 are in the source tree and the app tasks have no saved timings. The job rankings in `docs/RESULTS.md` are not measurements of those jobs. The notes say what to fix and what not to rebuild. `CLAUDE.md` points here.

## Global Constraints

- Standard-library rows use only what ships with the language/vendor SDK; new apps may use first-party frameworks (ASP.NET Core, Go `net/http` + `html/template`, Python `http.server`, Java `com.sun.net.httpserver`, PHP built-in server, Node `http`, `Deno.serve`, Swift Foundation).
- Every compared output byte is specified in the task README (`\n` line endings, ordering, rounding).
- Default sizes: fastest implementations take roughly 0.2–3 s.
- New task group `apps`; task.json gets `"profiles": [...]`.
- Agents test only with `check` or `run --no-save`; never `run` without `--no-save`.
- Never rebuild `build/harness-dev` while another agent uses it; agents build their own harness copy: `dotnet build tools/bench/bench.cs -c Release -o build/harness-<agent>`.
- Ask the owner before any system-wide install; project-local packages for third-party variants are allowed after the owner approves the pick list (Task 10).
- No git commits unless the owner asks (the repo has none yet).
- Windows machine: logical CPUs 14/15 are faulty and excluded via `config/local.json` `exclude_cpus`; a sporadic wrong result in WSL is re-run before it is debugged.
- The full measured run starts only after the owner says go.

## Review Focus

1. **Non-ASCII and hostile text in customer data** (é, emoji, quotes, `<script>`, `&`): must round-trip through JSON, form encoding and HTML escaping unchanged. Data generators include such names; tests in Tasks 3 and 4.
2. **Concurrent writes in orders-api**: duplicate or skipped order ids under concurrent POSTs; the driver checks ids are unique and dense (Task 5).
3. **Deep formula chains in spreadsheet**: a 10,000-long dependency chain must not overflow the stack; the generator includes one (Task 2).
4. **Large inputs and memory**: log-analyzer and sensor-decode must stream; sensor-decode's spec fixes a 64 KiB read buffer and its input has a packet split across buffer boundaries (Task 2).
5. **Windows line endings and paths**: inputs are generated with `\n`; outputs compared after the existing `Verify.Normalize`; backup-sync plan uses `/` separators on every OS (Task 2).

---

## Stage 1 – harness, specs, reference implementations (four agents in parallel: S1, S1b, S2, S3)

**Already in place (done before Stage 1):** TaskDef/SizeDef fields (`OutputDir, Profiles, Driver, Restart, DriverArgs`) parsed in `Config.cs`; `AppDriver.cs` with `DriverContext`, `DriverResult`, `IAppDriver`, `IClientDriver`, `AppDrivers.Server(id)` / `AppDrivers.Client(id)`; stub files `BrowserDriver.cs, OrdersDriver.cs, ChatDriver.cs, RecordsDriver.cs` (classes `BrowserDriver, OrdersDriver, ChatDriver : IAppDriver`, `RecordsDriver : IClientDriver`); `DataGen.Files` = core + `AppDataBatch.Files` + `AppDataInteractive.Files` with empty stub files.

**File ownership in Stage 1 (no agent edits another's files):** S1 – `Config.cs, Runner.cs, Verify.cs, Report.cs, Model.cs, Cli.cs, AppDriver.cs, config/profiles.json, tasks/README.md, docs/METHODOLOGY.md`. S1b – `RecordsDriver.cs, BrowserDriver.cs, OrdersDriver.cs, ChatDriver.cs` (+ any new `*Driver*.cs` helpers), `Selftest.cs` (`static int Selftest.Run(string name)`; S1 adds the `bench selftest <name>` CLI command that calls it). S2 – `AppDataBatch.cs`, its five `tasks/<id>/`, Python sources for them. S3 – `AppDataInteractive.cs`, its five `tasks/<id>/`, Python sources for them. `languages/python/lang.json`: S2 and S3 each add only their own task keys (re-read before editing).

### Task 1: Harness framework for apps (agent S1)

**Files:**
- Modify: `tools/bench/lib/Config.cs` (TaskDef, SizeDef), `Runner.cs`, `Verify.cs`, `DataGen.cs`, `Report.cs`, `Model.cs`
- Create: `tools/bench/lib/AppDriver.cs`, `config/profiles.json`
- Docs: `tasks/README.md`, `docs/METHODOLOGY.md` (apps group, drivers, output_dir)

**Interfaces (Produces):**
- task.json fields: `"group": "apps"`, `"profiles": ["business", ...]`, `"driver": "records" | "browser" | "orders" | "chat"` (absent = existing behaviour), `"restart": true` (orders only), per size `"driver_args": { ... }` (free JSON object), `"output_dir": { "arg": <index>, "expected_sha256_from": "expected/{size}.dir.sha256" }`.
- `TaskDef.Profiles: List<string>`, `TaskDef.Driver: string?`, `TaskDef.Restart: bool`, `TaskDef.OutputDir: JsonObject?`; `SizeDef.DriverArgs: JsonObject?`.
- `AppDriver.cs`:
  ```csharp
  sealed record DriverContext(RunningProcess Proc, int Port, TaskDef Task, string Size, SizeDef SizeDef, string TmpDir, int Phase); // Phase 1, or 2 = after restart
  sealed record DriverResult(string? Error, Dictionary<string, double> Metrics);
  interface IAppDriver { string Id { get; } DriverResult Drive(DriverContext ctx); }
  static class AppDrivers { public static IAppDriver? Get(string? id); }  // registry; Tasks 3–6 add drivers
  ```
  A driver for a GUI client task (records) is instead `IClientDriver` with `void Start(int port, TaskDef t, string size)` before the program runs and `DriverResult Finish()` after it exits.
- Driver metrics merge into the result `Summary` with these names where they apply: `req_per_s, lat_p50_ms, lat_p99_ms, cpu_ms_per_1k_req, ready_ms, bytes_sent, bytes_received, restart_ms, msgs_per_s, peak_connections, server_requests`.
- `output_dir` verifier: fingerprint = SHA-256 over the UTF-8 text of sorted (ordinal) lines `relpath/with/slashes\t<sha256 hex>\n` for every file under the directory.
- `DataGen.Files` = existing specs + `AppDataBatch.Files` + `AppDataInteractive.Files` (both `static IEnumerable<DataGen.Spec>`; Tasks 2 and 3 create those files; S1 adds empty stubs so the build works first).
- `config/profiles.json`: `{ "profiles": [ { "id", "name", "description", "runs_on": [..], "tasks": { "<task>": weight }, "metrics": { "speed"|"cpu"|"memory"|"startup"|"artifact"|"code_size": weight }, "requires": [capability area ids], "ecosystem": weight } ] }` with the eight profiles from the spec (ids: `business, saas, data, creative, devtools, science, realtime, embedded`).
- Report data JSON gains `"profiles"` (the config) and each task's `"profiles"`; RESULTS.md gets a profile table per machine (stdlib view and with-libraries view, scoring rules from the spec's "How with common libraries is scored").

- [ ] **Step 1:** Add the fields and parsing; build to `build/harness-s1`; `dotnet build/harness-s1/bench.dll doctor` still lists the 14 old tasks unchanged.
- [ ] **Step 2:** Implement `output_dir` verification and a unit check: a temp dir with `a.txt`="x", `b/c.txt`="y" fingerprints to the value computed by an independent PowerShell one-liner over the same rule (record both in the step's log).
- [ ] **Step 3:** Runner: when `task.Driver != null`, use `AppDrivers.Get(...)` instead of `HttpLoad.Drive`; when `Restart`, after the measured process exits run the program again (unmeasured except `ready_ms` → `restart_ms`) and call the driver with `Phase = 2`. Existing `http` task results are unchanged: `check --lang c,python --task http` → ok.
- [ ] **Step 4:** Profiles config + report plumbing; `report` regenerates and `docs/data/results.json` contains `profiles` with 8 entries.
- [ ] **Step 5:** Composite score includes `apps` tasks in the overall ranking (owner's decision); template's `renderScore` unchanged otherwise (report rework is Task 9).

### Task 2: Batch app specs, data and Python reference (agent S2: invoice, log-analyzer, spreadsheet, backup-sync, sensor-decode)

**Files (per task id):** Create `tasks/<id>/task.json`, `tasks/<id>/README.md`, `tasks/<id>/expected/{small,default}.txt` (and `.sha256` / `.dir.sha256` where a file/dir is compared), `languages/python/src/<id>.py`; modify `languages/python/lang.json` (tasks entries). Create `tools/bench/lib/AppDataBatch.cs`.

**Interfaces:**
- Consumes: Task 1's task.json fields, `output_dir` verifier, `AppDataBatch.Files` hook.
- Produces: data files `data/<id>-<size>.*` (names listed in each README), task ids exactly `invoice, log-analyzer, spreadsheet, backup-sync, sensor-decode`, `"group": "apps"`, profiles per the spec's profile table.

Decisions the README must pin (beyond the spec):
- invoice: amounts in ten-thousandths (int64), half-up to cents at line and invoice level; output file `{tmp}/invoices.txt` compared by SHA-256.
- log-analyzer: percentages with 2 decimals half-up on integer arithmetic; p95 nearest-rank; ties by URL ordinal.
- spreadsheet: numbers printed with `%.10g`-equivalent rule written out in the README; compare `numeric` with tolerance 1e-9; data includes one 10,000-long `A(n)=A(n-1)+1` chain (Review Focus 3).
- backup-sync: plan lines `COPY|DELETE|SAME<TAB>path<TAB>sha256`, `/` separators, sorted ordinal; copies into `{tmp}/sync-out` verified with `output_dir`.
- sensor-decode: 64 KiB read buffer; data contains a packet straddling a 65,536-byte boundary and runs of garbage (Review Focus 4).

- [ ] **Step 1:** For each task, write README + task.json + generator; `dotnet build/harness-s2/bench.dll gen` creates the files deterministically (run twice, identical checksums).
- [ ] **Step 2:** Write the Python implementation; `expect --lang python --task <id>` records expected output for both sizes.
- [ ] **Step 3:** `check --lang python --task invoice,log-analyzer,spreadsheet,backup-sync,sensor-decode` → `ok: 5`.
- [ ] **Step 4:** Time the default size; adjust the generator so Python stays under ~30 s and a compiled language would land in 0.2–3 s; re-record expected.

### Task 3: Interactive app specs, data and Python reference (agent S3: biz-desktop, biz-web, photo-edit, orders-api, chat-server)

**Files:** as Task 2 for these ids, plus `tools/bench/lib/AppDataInteractive.cs`. Python biz-desktop and photo-edit use tkinter; biz-web uses `http.server` + `html`; orders-api and chat-server use `http.server`/`socketserver` with threads.

**Interfaces:**
- Consumes: Task 1 hooks; Task 4–6 drivers (S3 writes the contract in each README, S1b implements it; S3 tests with `curl`/a small script until the driver exists).
- Produces: `data/customers-<size>.json` (shared by biz-desktop, biz-web, orders-api; includes Review Focus 1 names), `data/biz-edits-<size>.json`, `data/photo-<size>.ppm`, `data/orders-seed-<size>.json`; README sections "Wire contract" (exact routes, status codes, headers, JSON field order, HTML `data-*` markers) and "Driver" (what the harness sends and checks).

- [ ] **Step 1:** READMEs + task.json + generators for all five; data deterministic.
- [ ] **Step 2:** Python photo-edit (batch-verifiable part: output PPM SHA-256) → `check` ok.
- [ ] **Step 3:** Python servers pass a hand-run smoke script against each README wire contract (`build/tmp/s3-smoke.py`).
- [ ] **Step 4:** After Tasks 4–6 land: `check --lang python --task biz-desktop,biz-web,photo-edit,orders-api,chat-server` → `ok: 5`; `expect` records stdout where compared.

### Task 4: Records server driver (agent S1b; codes against Task 1's interface from the start, integrates after Task 1 Step 3)

**Files:** Create `tools/bench/lib/RecordsServer.cs`; register in `AppDrivers`.
- In-process HTTP/1.1 server on raw sockets serving `data/customers-<size>.json`: `GET /customers`, `GET /customers/{id}`, `PUT /customers/{id}` (exact contract from the biz-desktop README).
- `Finish()` compares the PUT log (`id<TAB>canonical body`, sorted by id) with `expected/{size}.puts.txt`; error text shows the first differing line.
- [ ] **Step 1:** Unit check with a C# client inside the harness (`bench selftest records`): GET list, PUT one, log matches.
- [ ] **Step 2:** `check --lang python --task biz-desktop` → ok (with Task 3's Python).

### Task 5: Browser and orders drivers (agent S1b)

**Files:** Create `tools/bench/lib/BrowserDriver.cs`, `tools/bench/lib/OrdersDriver.cs`.
- Browser: per client, scripted session list → edit → valid POST → follow 303 → invalid POST (expects 422 + error marker); checks the README's `data-*` markers; non-ASCII names must appear HTML-escaped correctly (Review Focus 1); concurrency and session count from `driver_args`.
- Orders: mixed workload from `driver_args` (`reads`, `writes`, `concurrency`); verifies ids unique and dense 1..N (Review Focus 2) and status transitions; Phase 2 re-reads a fixed sample and compares to Phase 1 answers.
- [ ] **Step 1:** `selftest browser` and `selftest orders` against tiny in-harness fake servers (one correct, one with a wrong marker / duplicate id → driver reports the error).
- [ ] **Step 2:** `check --lang python --task biz-web,orders-api` → ok.

### Task 6: Chat driver (agent S1b)

**Files:** Create `tools/bench/lib/ChatDriver.cs`.
- Opens `clients` TCP connections across `rooms` from `driver_args`; each sends `messages` lines `MSG <client>:<seq>:<ticks>`; verifies exactly-once, per-sender order; reports `msgs_per_s`, latency p50/p99, `peak_connections`.
- [ ] **Step 1:** `selftest chat` against an in-harness echo-broadcast fake (correct, and one that drops a message → error).
- [ ] **Step 2:** `check --lang python --task chat-server` → ok.

## Stage 2 – pilot (two agents in parallel, after Stage 1)

### Task 7: C# and Go pilots

Agent P1 (C#: ASP.NET Core allowed for biz-web/orders-api, WinForms for GUI apps, `System.Text.Json`, `decimal` allowed if results identical), agent P2 (Go: `net/http`, `html/template`, `encoding/json`, `crypto/sha256`; GUI apps Windows-only via syscall like existing ui-* tasks).

- [ ] **Step 1:** Implement all ten; `check --lang csharp --task <ten ids>` and `--lang go` → ok on Windows; Go/C# non-GUI apps also on WSL and Mac.
- [ ] **Step 2:** Every mismatch with the Python-recorded expected output is reported to me as a spec question; spec owner (S2/S3 notes) fixes README + Python + re-records; pilots re-check.
- [ ] **Step 3:** Report default-size timings (`run --no-save --runs 1 --warmup 0`) to confirm the 0.2–3 s window.

## Stage 3 – rollout (six agents in parallel, after the pilot is green)

### Task 8: Remaining 18 languages

Groups: R1 C/C++/asm, R2 Rust/Swift/ObjC, R3 Java/Kotlin/VB, R4 JavaScript/TypeScript/PHP, R5 Perl/Lua/R, R6 Common Lisp/Haskell/Fortran. Each agent: all ten apps per language with first-party tools, or `unsupported` with a specific reason; `check` on every OS the language supports; READMEs and lang.json notes updated.

- [ ] **Step 1:** Each agent → `check --lang <its langs> --task <ten ids>` summary with no failures (unsupported allowed with reasons).

## Stage 4 – third-party variants and report (parallel with Stage 3 where noted)

### Task 9: Report rework (one agent; starts after the owner reacts to mockups)

**Files:** `tools/bench/report/template.html`, `tools/bench/lib/Report.cs`.
- Profile-first overview (cards with top picks, both views), languages × profiles colour grid, per-profile ranked bars, per-app charts, runs-on matrix; palette validated with the dataviz skill's `validate_palette.js` for light and dark.
- [ ] **Step 1:** Mockups to the owner (visual companion); owner picks.
- [ ] **Step 2:** Build; `node --check` on the extracted script; headless Edge screenshot reviewed at 1400 px and 400 px widths.

### Task 10: Third-party variants (about five agents by ecosystem, after the owner approves the pick list)

- [ ] **Step 1:** One agent compiles the full pick list per the spec's policy (need groups `web, gui, data, net`), with versions, licences, last release dates and any system installs → owner approves/vetoes.
- [ ] **Step 2:** Agents add variants `id = "<need>-<library>"` with `third_party` listing all transitive packages, `tasks` per the spec's scope, project-local installs pinned; `check` on each supported OS.
- [ ] **Step 3:** Report shows the "with common libraries" profile view using Task 1's scoring rule.

## Stage 5 – verification and hand-off

### Task 11: Three-machine verification

- [ ] **Step 1:** Sync to Mac and WSL; `check` (all 24 tasks, all languages, all variants) on each machine; fix failures.
- [ ] **Step 2:** One default-size pass `run --no-save --runs 1 --warmup 0` per machine to confirm sizes and catch timeouts.
- [ ] **Step 3:** Remove stray results files; `report`; review page.
- [ ] **Step 4:** **Ask the owner** for the full measured run window (about 3 h Windows; Mac and WSL alongside).
