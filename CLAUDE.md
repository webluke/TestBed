# Benchmark

Before changing the harness, the report, a language, or anything under `results/` or `docs/`, read [docs/superpowers/notes/2026-12-10-build-notes.md](docs/superpowers/notes/2026-12-10-build-notes.md) and [docs/superpowers/notes/2026-12-10-language-results.md](docs/superpowers/notes/2026-12-10-language-results.md). Those notes override the empty checkboxes in the plan and the job rankings in `docs/RESULTS.md`. The language note says which slow results are the spec and which two sources (Python/PHP `gunzip` CRC, Python `http` on the Mac) are distorting a number.

The ten app tasks are already specified and implemented in source. They have no saved timings. The profile tables rank languages on the original 14 tasks and still award coverage for the apps. Do not treat those rankings as a result, and do not regenerate the page until `Profiles.Rank` and `renderScore` refuse to rank a profile whose weighted tasks were not measured.

Build next: the scoring fix and its selftest, then the third-party variants from the approved pick list (image libraries included; the "skip" recommendation in that spec is overruled), then `check` on Windows, WSL, and the Mac. The full measured run waits until the owner says go.

While building:

- Test with `check` or `run --no-save` only. Never `run` without `--no-save`.
- Build your own harness: `dotnet build tools/bench/bench.cs -c Release -o build/harness-<agent>`. Do not rebuild `build/harness-dev` out from under another agent.
- No git commits unless the owner asks.
- Standard-library sources stay free of third-party packages. Pinned project-local installs and the system packages listed in the pick-list spec are allowed for third-party variants. Anything else system-wide needs the owner.
- Do not change expected output, the integer image checksums, the `http` connection-per-request setup, or the `orders-api` flush-without-fsync rule to make a library pass.
- Windows logical CPUs 14 and 15 stay excluded. A sporadic wrong WSL result is re-run before it is debugged.
