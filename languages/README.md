# Language implementations

One folder per language:

```
languages/<id>/
  lang.json        how to build and run it, comment syntax, import patterns, task status
  README.md        notes: toolchain, install hints, language-specific decisions
  src/             one source file per task (named by "source" in lang.json)
  (project files)  only if the toolchain needs one (e.g. a .csproj); keep them tiny
```

## `lang.json` reference

```jsonc
{
  "id": "c",                         // = folder name
  "name": "C",                       // display name
  "order": 10,                       // sort order in reports
  "family": "systems",               // systems | managed | scripting | functional | scientific | mobile/apple | low-level
  "typing": "static, weak",
  "execution": "compiled to native code (AOT)",
  "website": "https://...",
  "description": "One or two sentences for the report.",
  "source": "src/{task}.c",          // {task} = task id, {Task} = PascalCase id (Java class names)
  "comments": { "line": ["//"], "block": [["/*", "*/"]] },   // used for code/comment line counts
  "imports": ["^\\s*#include\\s*[<\"]([^>\"]+)"],          // regexes; group 1 = module name
  "third_party": [],                 // must stay empty: standard library only
  "variants": [
    {
      "id": "gcc",                   // a toolchain/runtime/flags combination
      "label": "GCC -O2",
      "platforms": ["windows", "linux", "darwin"],   // omit = all
      "arch": ["x86_64"],            // omit = all
      "default": true,               // false = only with --all-variants / --variant
      "env": "msvc",                 // optional: load the Visual Studio developer environment (Windows)
      "set_env": { "NAME": "value" },// optional extra environment variables; a value may be per-OS
                                     // like tools: { "darwin": ":0", "default": "..." } (no entry = not set)
      "tools": {                     // logical tool name -> candidates, first found wins
        "cc": ["gcc"],               //   plain names are searched on PATH
        "java": {                    //   per-OS lists; "default" for the rest
          "windows": ["java", "C:/Program Files/Microsoft/jdk-25*/bin/java.exe"],
          "default": ["java"]
        }                            //   paths may use *, ~, %VAR% / $VAR; the newest match wins
      },
      "version": ["{cc}", "--version"],          // first output line is recorded
      "build": [                                  // zero or more commands, run in {out}
        ["{cc}", "-O2", "-o", "{out}/{task}{exe}", "{src}", "-lm"]
      ],
      "run": ["{out}/{task}{exe}"],               // task arguments are appended
      "artifact": "{out}/{task}{exe}"             // file or folder measured as "disk size"
    },
    {
      "id": "wpf",                   // a GUI-toolkit variant: a second UI system for the GUI tasks
      "label": "WPF, .NET 11 (JIT)",
      "platforms": ["windows"],
      "tasks": ["ui-window", "ui-list"],          // runs only these tasks (omit = all)
      "source": "src-wpf/{task}.cs",              // its own sources instead of the language's "source"
      "third_party": [],                          // packages this variant needs (e.g. a NuGet package)
      "first_party": [],                          // packages it needs that the language's own organization publishes
      "task_status": { "ui-list": { "status": "unsupported", "reason": "..." } },  // optional per-variant override
      "drop_leading_blank_lines": false,          // optional: the runtime itself prints empty lines first (electron.exe on Windows)
      "...": "tools, version, build, run, artifact as above"
    }
  ],
  "tasks": {                          // every task id should appear here
    "hello": {},                      //   {} = implemented
    "http": { "status": "unsupported", "reason": "no sockets in the standard library" }
  }
}
```

A variant with `tasks` is shown in the per-task tables and in a "GUI toolkit variants" table, but
gets no overall geo-mean and no composite score, since it covers only a few tasks. Its
`third_party` list is named next to its label and lowers its dependency score; the language-level
`third_party` stays empty.

**First-party packages.** A package published by the organization that develops the language
counts as first-party even when it has to be added: Microsoft for C# and VB (NuGet's
`Microsoft.Data.Sqlite`, `Microsoft.WindowsAppSDK`, `Microsoft.Maui.*`), JetBrains for Kotlin
(`kotlinx.*`, Compose Multiplatform), OpenJDK for Java (OpenJFX), the Rust project for Rust
(`regex`, `flate2` under rust-lang), Apple for Swift (SwiftNIO), the Deno team for Deno (`@std/*`
on JSR). Such a variant lists them in `first_party`, not `third_party`: it stays in the
"first-party only" view, keeps the full dependency score, and the report names the packages on
hover. A package from anyone else (a foundation, a company or a person outside that organization)
is `third_party`, however common.

### Placeholders

| Placeholder | Meaning |
|-------------|---------|
| `{src}` | absolute path of this task's source file |
| `{srcdir}`, `{langdir}`, `{root}` | its folder, the language folder, the project root |
| `{out}` | empty per-task build folder: `build/<lang>/<variant>/<task>/` (also the working directory for build and run) |
| `{task}`, `{Task}` | task id, and in PascalCase (`wordfreq` -> `Wordfreq`) |
| `{exe}`, `{obj}` | `.exe` / `.obj` on Windows, empty / `.o` elsewhere |
| `{pathsep}` | `;` on Windows, `:` elsewhere (classpaths) |
| `{os}`, `{arch}` | `windows`/`linux`/`darwin`, `x86_64`/`arm64` |
| `{<tool>}` | the resolved absolute path of a tool from `tools` |

Commands are argument lists, never shell strings, so they work the same on every OS without
quoting problems. If a build really needs a shell, use `["sh", "-c", "..."]` in a
Linux/macOS-only variant, or `["cmd", "/c", "..."]` in a Windows-only one.

### Status values in `tasks`

* `{}`: implemented; the harness builds, runs and verifies it.
* `{"status": "unsupported", "reason": "..."}`: the standard library can't do it. This is shown in
  the report as a gap in standard-library coverage, so give an honest, specific reason.
* `{"status": "todo"}`: not written yet.
* `{"status": "implemented", "platforms": ["windows", "darwin"], "reason": "..."}`: implemented on those
  operating systems only (typical for GUI tasks: WinForms on Windows, AppKit on macOS). On the others the
  task counts as unsupported with the reason. Omit `platforms` when it works everywhere.
* `"notes": "..."`: optional free text shown in the report (for example which GUI toolkit tier was used).

## Checking your work

```
dotnet tools/bench/bench.cs -- doctor --lang <id>        # is the toolchain found?
dotnet tools/bench/bench.cs -- check  --lang <id>        # build + run small inputs + verify
dotnet tools/bench/bench.cs -- check  --lang <id> --size default --task primes   # full size
dotnet tools/bench/bench.cs -- stats  --lang <id>        # line/comment/import counts
```

`check` exits non-zero and prints the first differing line when the output is wrong.
