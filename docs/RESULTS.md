# Benchmark results

_Generated 2026-12-13 21:56 -07:00 by `bench report`._

[Interactive scores](https://testbed.webluke.net/#overall) · [Methodology](METHODOLOGY.md) · [Source and raw results](https://github.com/webluke/TestBed)

| Machine | Job rankings | Measurements |
|---|---|---|
| Ubuntu 24.04.2 LTS (x86_64) | [Top languages](#linux-wsl2-x86-64-intel-core-i9-14900kf) | [Timings and costs](#machine-linux-wsl2-x86-64-intel-core-i9-14900kf) |
| Microsoft Windows 10.0.26300 (x86_64) | [Top languages](#windows-x86-64-intel-core-i9-14900kf) | [Timings and costs](#machine-windows-x86-64-intel-core-i9-14900kf) |
| macOS 26.7.2 (arm64) | [Top languages](#darwin-arm64-apple-m4) | [Timings and costs](#machine-darwin-arm64-apple-m4) |

[Profiles](#use-case-profiles) · [Tasks](#the-tasks-what-each-program-does-and-how-it-is-checked) · [Code size](#code-size-dependencies-and-cost-to-write) · [GUI and web options](#gui-and-web-options) · [Screenshots](#gui-screenshots)

## At a glance

Each job scores languages from **0 to 100** on the tasks that matter for that job. Higher is better. Compare scores **within one machine**.

- **First-party only** includes the standard library and packages from the language’s own organization.
- **With common libraries** also includes third-party variants.
- **Not measured** means a required task has no results on this machine. **Incomplete** means a language lacks a passing result for a task it implements and cannot rank for that job.

See the [profile weights](#use-case-profiles) and [scoring method](METHODOLOGY.md#use-case-profiles).

### `linux-wsl2-x86-64-intel-core-i9-14900kf`

Intel(R) Core(TM) i9-14900KF · Ubuntu 24.04.2 LTS (x86_64) · updated 2026-12-12

| Job | Top 3, first-party only | Top 3, with common libraries |
|---|---|---|
| **Business / line-of-business apps** | 1. Python **60**<br>2. Java **54**<br>3. Kotlin **52** | 1. Python **63**<br>2. C++ **61** (with Qt Widgets; cpp-httplib; nlohmann/json + csv-parser)<br>3. C# **58** (with Avalonia; CsvHelper) |
| **SaaS / web back end** | 1. Go **61**<br>2. C# **60**<br>3. JavaScript **59** | 1. PHP **67**<br>2. Go **63**<br>3. C **63** (with GNU libmicrohttpd) |
| **Data processing / ETL / reporting** | 1. Python **59**<br>2. C **57**<br>3. C# **54** | 1. Python **59**<br>2. Rust **55** (with serde_json + csv + rust_decimal)<br>3. C **55** (with cJSON + PCRE2) |
| **Creative and media tools** | 1. Java **56**<br>2. Python **49**<br>3. C++ **49** | 1. C++ **71** (with Qt Widgets)<br>2. Rust **66**<br>3. C **64**<br>_incomplete, not ranked:_ Perl (`photo-edit`) |
| **Developer tools / CLI / DevOps** | 1. C **67**<br>2. Rust **65**<br>3. Python **61** | 1. C **67**<br>2. Rust **65**<br>3. Python **61** |
| **Scientific and engineering** | 1. C++ **72**<br>2. Fortran **71**<br>3. Rust **66** | 1. C++ **72**<br>2. Fortran **71**<br>3. Rust **66** |
| **Real-time and messaging** | 1. Go **64**<br>2. C# **60**<br>3. JavaScript **56** | 1. PHP **71**<br>2. Go **67**<br>3. C **62** (with GNU libmicrohttpd) |
| **Embedded / systems / IoT** | 1. Rust **73**<br>2. x86-64 Assembly **72**<br>3. C **72** | 1. Rust **73**<br>2. x86-64 Assembly **72**<br>3. C **72** |


#### Job scores · first-party only

**★** Column leader · **n/m** Not measured · **inc.** Incomplete · **—** No passing task for this job

| Language | Runs as | Business | SaaS | Data / ETL | Creative | Dev tools | Science | Real-time | Embedded |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| C | Native code | 27 | 47 | 57 | 47 | **67** ★ | 66 | 46 | 72 |
| Python | Interpreted | **60** ★ | 52 | **59** ★ | 49 | 61 | 53 | 49 | 39 |
| C# | Managed VM / JIT | 43 | 60 | 54 | 42 | 55 | 61 | 60 | 47 |
| Rust | Native code | 23 | 39 | 53 | 46 | 65 | 66 | 40 | **73** ★ |
| Go | Native code | 34 | **61** ★ | 50 | 25 | 56 | 52 | **64** ★ | 54 |
| C++ | Native code | 24 | 38 | 46 | 49 | 53 | **72** ★ | 36 | 65 |
| JavaScript | JS engine | 38 | 59 | 52 | 29 | 59 | 44 | 56 | 41 |
| TypeScript | JS engine | 36 | 57 | 50 | 28 | 57 | 42 | 54 | 39 |
| Java | Managed VM / JIT | 54 | 48 | 40 | **56** ★ | 36 | 42 | 47 | 36 |
| x86-64 Assembly | Native code | 16 | 40 | 51 | 34 | 51 | 50 | 41 | 72 |
| Visual Basic .NET | Managed VM / JIT | 33 | 49 | 43 | 35 | 47 | 45 | 48 | 31 |
| Kotlin | Managed VM / JIT | 52 | 49 | 37 | 45 | 33 | 38 | 48 | 27 |
| Fortran | Native code | 7 | 32 | 53 | 26 | 48 | 71 | 34 | 50 |
| Swift | Native code | 19 | 29 | 37 | 37 | 41 | 44 | 30 | 42 |
| R | Interpreted | 24 | 15 | 47 | 39 | 43 | 53 | 16 | 31 |
| PHP | Interpreted | 12 | 48 | 37 | 9 | 41 | 30 | 51 | 34 |
| Perl | Interpreted | 8 | 28 | 43 | 17 | 58 | 33 | 31 | 36 |
| Lua | Interpreted | 4 | 6 | 34 | 18 | 46 | 28 | — | 48 |
| Objective-C | Native code | 10 | 19 | 26 | 34 | 29 | 40 | 20 | 30 |
| Common Lisp | Native code | 3 | 19 | 37 | 18 | 40 | 38 | 20 | 32 |
| Haskell | Native code | 4 | 29 | 32 | 17 | 31 | 37 | 31 | 24 |

#### Job scores · with common libraries

**★** Column leader · **n/m** Not measured · **inc.** Incomplete · **—** No passing task for this job

| Language | Runs as | Business | SaaS | Data / ETL | Creative | Dev tools | Science | Real-time | Embedded |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| C | Native code | 54 | 63 | 55 | 64 | **67** ★ | 66 | 62 | 72 |
| Rust | Native code | 57 | 61 | 55 | 66 | 65 | 66 | 59 | **73** ★ |
| C++ | Native code | 61 | 58 | 44 | **71** ★ | 53 | **72** ★ | 56 | 65 |
| C# | Managed VM / JIT | 58 | 60 | 53 | 48 | 55 | 61 | 60 | 47 |
| Python | Interpreted | **63** ★ | 57 | **59** ★ | 51 | 61 | 53 | 54 | 39 |
| Go | Native code | 50 | 63 | 50 | 34 | 56 | 52 | 67 | 54 |
| JavaScript | JS engine | 54 | 63 | 52 | 46 | 59 | 44 | 60 | 41 |
| TypeScript | JS engine | 52 | 61 | 50 | 46 | 57 | 42 | 58 | 39 |
| Java | Managed VM / JIT | 53 | 52 | 38 | 56 | 36 | 42 | 51 | 36 |
| Visual Basic .NET | Managed VM / JIT | 49 | 49 | 43 | 46 | 47 | 45 | 48 | 31 |
| Perl | Interpreted | 43 | 48 | 43 | inc. | 58 | 33 | 51 | 36 |
| Fortran | Native code | 24 | 32 | 53 | 44 | 48 | 71 | 34 | 50 |
| x86-64 Assembly | Native code | 16 | 40 | 51 | 34 | 51 | 50 | 41 | 72 |
| Swift | Native code | 36 | 48 | 37 | 37 | 41 | 44 | 49 | 42 |
| Kotlin | Managed VM / JIT | 50 | 51 | 34 | 45 | 33 | 38 | 50 | 27 |
| PHP | Interpreted | 30 | **67** ★ | 37 | 9 | 41 | 30 | **71** ★ | 34 |
| R | Interpreted | 39 | 31 | 47 | 37 | 40 | 53 | 33 | 31 |
| Common Lisp | Native code | 33 | 36 | 37 | 35 | 40 | 38 | 38 | 32 |
| Haskell | Native code | 36 | 44 | 30 | 35 | 31 | 37 | 49 | 24 |
| Lua | Interpreted | 23 | 40 | 33 | 18 | 44 | 28 | 38 | 48 |
| Objective-C | Native code | 27 | 19 | 26 | 52 | 29 | 40 | 20 | 30 |

### `windows-x86-64-intel-core-i9-14900kf`

Intel(R) Core(TM) i9-14900KF · Microsoft Windows 10.0.26300 (x86_64) · updated 2026-12-11

| Job | Top 3, first-party only | Top 3, with common libraries |
|---|---|---|
| **Business / line-of-business apps** | 1. C# **69**<br>2. Python **65**<br>3. Java **57** | 1. C# **69** (with CsvHelper)<br>2. Python **69**<br>3. JavaScript **66** |
| **SaaS / web back end** | 1. C# **70**<br>2. Go **69**<br>3. JavaScript **68** | 1. JavaScript **72**<br>2. Go **70** (with Echo)<br>3. C# **70** |
| **Data processing / ETL / reporting** | 1. Python **60**<br>2. C **60**<br>3. C# **57** | 1. Python **60**<br>2. C **60**<br>3. Rust **57** (with serde_json + csv + rust_decimal) |
| **Creative and media tools** | 1. C++ **74**<br>2. C# **67**<br>3. Java **59** | 1. C++ **77**<br>2. Rust **72**<br>3. C# **69** |
| **Developer tools / CLI / DevOps** | 1. Python **74**<br>2. Rust **71**<br>3. JavaScript **70** | 1. Python **74**<br>2. Rust **71**<br>3. JavaScript **70** |
| **Scientific and engineering** | 1. Fortran **76**<br>2. C++ **73**<br>3. C **68** | 1. Fortran **76**<br>2. C++ **73**<br>3. C **68** |
| **Real-time and messaging** | 1. Go **73**<br>2. C# **70**<br>3. Visual Basic .NET **60** | 1. Go **75**<br>2. C# **70**<br>3. PHP **69** |
| **Embedded / systems / IoT** | 1. Rust **77**<br>2. x86-64 Assembly **74**<br>3. C++ **74** | 1. Rust **77**<br>2. x86-64 Assembly **74**<br>3. C++ **74** |


#### Job scores · first-party only

**★** Column leader · **n/m** Not measured · **inc.** Incomplete · **—** No passing task for this job

| Language | Runs as | Business | SaaS | Data / ETL | Creative | Dev tools | Science | Real-time | Embedded |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| C# | Managed VM / JIT | **69** ★ | **70** ★ | 57 | 67 | 62 | 65 | 70 | 51 |
| Python | Interpreted | 65 | 62 | **60** ★ | 54 | **74** ★ | 56 | 57 | 47 |
| C++ | Native code | 48 | 46 | 49 | **74** ★ | 61 | 73 | 47 | 74 |
| Go | Native code | 43 | 69 | 52 | 34 | 66 | 58 | **73** ★ | 61 |
| Rust | Native code | 29 | 46 | 55 | 52 | 71 | 68 | 44 | **77** ★ |
| JavaScript | JS engine | 47 | 68 | 54 | 37 | 70 | 49 | 60 | 50 |
| C | Native code | 28 | 45 | **60** ★ | 49 | 70 | 68 | 38 | 73 |
| TypeScript | JS engine | 44 | 65 | 53 | 37 | 68 | 48 | 59 | 48 |
| Visual Basic .NET | Managed VM / JIT | 57 | 60 | 46 | 59 | 53 | 50 | 60 | 36 |
| Java | Managed VM / JIT | 57 | 55 | 41 | 59 | 45 | 46 | 54 | 43 |
| Kotlin | Managed VM / JIT | 55 | 56 | 38 | 47 | 40 | 41 | 55 | 33 |
| x86-64 Assembly | Native code | 17 | 36 | 53 | 36 | 56 | 55 | 31 | 74 |
| Fortran | Native code | 14 | 33 | 56 | 35 | 56 | **76** ★ | 29 | 55 |
| Swift | Native code | 26 | 36 | 38 | 46 | 47 | 50 | 36 | 52 |
| PHP | Interpreted | 19 | 49 | 39 | 15 | 49 | 33 | 49 | 41 |
| R | Interpreted | 26 | 19 | 48 | 42 | 48 | 54 | 21 | 33 |
| Perl | Interpreted | 12 | 35 | 44 | 19 | 62 | 34 | 34 | 44 |
| Haskell | Native code | 14 | 36 | 34 | 31 | 43 | 41 | 34 | 35 |
| Lua | Interpreted | 7 | 8 | 36 | 23 | 53 | 31 | — | 56 |
| Common Lisp | Native code | 9 | 25 | 39 | 24 | 45 | 42 | 24 | 37 |

#### Job scores · with common libraries

**★** Column leader · **n/m** Not measured · **inc.** Incomplete · **—** No passing task for this job

| Language | Runs as | Business | SaaS | Data / ETL | Creative | Dev tools | Science | Real-time | Embedded |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Rust | Native code | 64 | 65 | 57 | 72 | 71 | 68 | 64 | **77** ★ |
| C++ | Native code | 66 | 66 | 47 | **77** ★ | 61 | 73 | 67 | 74 |
| C | Native code | 62 | 63 | **60** ★ | 67 | 70 | 68 | 56 | 73 |
| C# | Managed VM / JIT | **69** ★ | 70 | 56 | 69 | 62 | 65 | 70 | 51 |
| Go | Native code | 61 | 70 | 52 | 55 | 66 | 58 | **75** ★ | 61 |
| Python | Interpreted | **69** ★ | 67 | **60** ★ | 55 | **74** ★ | 56 | 63 | 47 |
| JavaScript | JS engine | 66 | **72** ★ | 54 | 55 | 70 | 49 | 64 | 50 |
| TypeScript | JS engine | 64 | 69 | 53 | 55 | 68 | 48 | 63 | 48 |
| Visual Basic .NET | Managed VM / JIT | 58 | 60 | 46 | 63 | 53 | 50 | 60 | 36 |
| Java | Managed VM / JIT | 57 | 59 | 39 | 59 | 45 | 46 | 58 | 43 |
| Fortran | Native code | 31 | 33 | 56 | 53 | 56 | **76** ★ | 29 | 55 |
| Perl | Interpreted | 47 | 55 | 44 | 42 | 62 | 34 | 54 | 44 |
| Kotlin | Managed VM / JIT | 53 | 57 | 36 | 47 | 40 | 41 | 56 | 33 |
| x86-64 Assembly | Native code | 17 | 36 | 53 | 36 | 56 | 55 | 31 | 74 |
| PHP | Interpreted | 36 | 68 | 39 | 15 | 49 | 33 | 69 | 41 |
| Haskell | Native code | 45 | 51 | 31 | 49 | 43 | 41 | 52 | 35 |
| R | Interpreted | 41 | 35 | 48 | 39 | 45 | 54 | 39 | 33 |
| Swift | Native code | 26 | 36 | 38 | 46 | 47 | 50 | 36 | 52 |
| Lua | Interpreted | 27 | 52 | 35 | 23 | 51 | 31 | 54 | 56 |
| Common Lisp | Native code | 25 | 43 | 39 | 24 | 45 | 42 | 42 | 37 |

### `darwin-arm64-apple-m4`

Apple M4 · macOS 26.7.2 (arm64) · updated 2026-12-11

| Job | Top 3, first-party only | Top 3, with common libraries |
|---|---|---|
| **Business / line-of-business apps** | 1. C# **63**<br>2. Python **61**<br>3. Java **55** | 1. Python **65**<br>2. C# **63** (with CsvHelper)<br>3. JavaScript **62** |
| **SaaS / web back end** | 1. JavaScript **63**<br>2. TypeScript **62**<br>3. Go **60** | 1. JavaScript **67**<br>2. PHP **67**<br>3. TypeScript **66** |
| **Data processing / ETL / reporting** | 1. C **59**<br>2. Python **58**<br>3. C# **54** | 1. C **59**<br>2. Python **58**<br>3. Rust **54** (with serde_json + csv + rust_decimal) |
| **Creative and media tools** | 1. Objective-C **72**<br>2. Swift **66**<br>3. C# **59** | 1. Objective-C **72**<br>2. C++ **69**<br>3. C **66** |
| **Developer tools / CLI / DevOps** | 1. C **68**<br>2. Perl **64**<br>3. Python **63** | 1. C **68**<br>2. Perl **64**<br>3. Python **63** |
| **Scientific and engineering** | 1. C++ **74**<br>2. Fortran **73**<br>3. Rust **69** | 1. C++ **74**<br>2. Fortran **73**<br>3. Rust **69** |
| **Real-time and messaging** | 1. Go **61**<br>2. JavaScript **60**<br>3. TypeScript **58** | 1. PHP **67**<br>2. JavaScript **64**<br>3. C **63** |
| **Embedded / systems / IoT** | 1. C **76**<br>2. C++ **70**<br>3. Rust **68** | 1. C **76**<br>2. C++ **70**<br>3. Rust **68** |


#### Job scores · first-party only

**★** Column leader · **n/m** Not measured · **inc.** Incomplete · **—** No passing task for this job

| Language | Runs as | Business | SaaS | Data / ETL | Creative | Dev tools | Science | Real-time | Embedded |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| C# | Managed VM / JIT | **63** ★ | 60 | 54 | 59 | 52 | 62 | 57 | 43 |
| C | Native code | 27 | 48 | **59** ★ | 49 | **68** ★ | 68 | 45 | **76** ★ |
| Python | Interpreted | 61 | 55 | 58 | 51 | 63 | 54 | 50 | 39 |
| JavaScript | JS engine | 42 | **63** ★ | 53 | 35 | 63 | 45 | 60 | 42 |
| C++ | Native code | 24 | 41 | 43 | 49 | 47 | **74** ★ | 42 | 70 |
| TypeScript | JS engine | 40 | 62 | 51 | 35 | 61 | 43 | 58 | 40 |
| Rust | Native code | 22 | 38 | 51 | 42 | 54 | 69 | 31 | 68 |
| Go | Native code | 33 | 60 | 48 | 20 | 51 | 53 | **61** ★ | 48 |
| Java | Managed VM / JIT | 55 | 50 | 40 | 58 | 39 | 44 | 48 | 38 |
| Kotlin | Managed VM / JIT | 53 | 51 | 37 | 47 | 35 | 39 | 50 | 28 |
| Swift | Native code | 41 | 30 | 37 | 66 | 40 | 45 | 25 | 45 |
| Visual Basic .NET | Managed VM / JIT | 33 | 49 | 43 | 32 | 44 | 46 | 48 | 28 |
| Fortran | Native code | 7 | 32 | 50 | 28 | 40 | 73 | 32 | 47 |
| Objective-C | Native code | 34 | 22 | 27 | **72** ★ | 33 | 47 | 17 | 36 |
| Perl | Interpreted | 10 | 33 | 44 | 19 | 64 | 33 | 36 | 38 |
| R | Interpreted | 24 | 14 | 47 | 40 | 44 | 53 | 14 | 31 |
| PHP | Interpreted | 14 | 47 | 37 | 13 | 40 | 30 | 48 | 33 |
| Lua | Interpreted | 7 | 8 | 35 | 20 | 50 | 30 | — | 52 |
| Haskell | Native code | 7 | 33 | 32 | 23 | 32 | 37 | 35 | 23 |
| Common Lisp | Native code | 4 | 19 | 37 | 21 | 39 | 39 | 19 | 31 |

#### Job scores · with common libraries

**★** Column leader · **n/m** Not measured · **inc.** Incomplete · **—** No passing task for this job

| Language | Runs as | Business | SaaS | Data / ETL | Creative | Dev tools | Science | Real-time | Embedded |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| C | Native code | 58 | 65 | **59** ★ | 66 | **68** ★ | 68 | 63 | **76** ★ |
| C++ | Native code | 58 | 61 | 42 | 69 | 47 | **74** ★ | 62 | 70 |
| Rust | Native code | 57 | 59 | 54 | 62 | 54 | 69 | 48 | 68 |
| C# | Managed VM / JIT | 63 | 60 | 52 | 62 | 52 | 62 | 57 | 43 |
| JavaScript | JS engine | 62 | **67** ★ | 53 | 53 | 63 | 45 | 64 | 42 |
| Python | Interpreted | **65** ★ | 60 | 58 | 52 | 63 | 54 | 55 | 39 |
| TypeScript | JS engine | 60 | 66 | 51 | 52 | 61 | 43 | 63 | 40 |
| Go | Native code | 50 | 62 | 48 | 38 | 51 | 53 | 63 | 48 |
| Swift | Native code | 58 | 50 | 37 | 66 | 40 | 45 | 44 | 45 |
| Java | Managed VM / JIT | 55 | 54 | 38 | 59 | 39 | 44 | 52 | 38 |
| Perl | Interpreted | 47 | 52 | 43 | 41 | 64 | 33 | 56 | 38 |
| Visual Basic .NET | Managed VM / JIT | 49 | 49 | 43 | 49 | 44 | 46 | 48 | 28 |
| Fortran | Native code | 24 | 32 | 50 | 46 | 40 | 73 | 32 | 47 |
| Kotlin | Managed VM / JIT | 51 | 52 | 35 | 47 | 35 | 39 | 51 | 28 |
| PHP | Interpreted | 32 | **67** ★ | 37 | 13 | 40 | 30 | **67** ★ | 33 |
| R | Interpreted | 40 | 31 | 47 | 38 | 41 | 53 | 29 | 31 |
| Haskell | Native code | 38 | 48 | 30 | 40 | 32 | 37 | 53 | 23 |
| Lua | Interpreted | 25 | 46 | 34 | 20 | 48 | 30 | 46 | 52 |
| Common Lisp | Native code | 37 | 37 | 37 | 38 | 39 | 39 | 37 | 31 |
| Objective-C | Native code | 34 | 22 | 27 | **72** ★ | 33 | 47 | 17 | 36 |

---

**Details.** Times are medians of the measured runs. `×N` = N times slower than the fastest implementation of that task on the same machine. **n/a** = the standard library can't do it, **fail** = build/run/verification failed, **—** = not run on this machine.

## Use-case profiles

Which language fits which kind of job. Each profile scores languages on the tasks that matter for that job, with its own metric weights, required capability areas and ecosystem weight ([config/profiles.json](../config/profiles.json), method in [METHODOLOGY.md](METHODOLOGY.md#use-case-profiles)). The rankings per machine are under [At a glance](#at-a-glance): **first-party only** (the standard library plus packages from the language's own organization), and **with common libraries** (third-party variants included, best row per task).

| Profile | Runs on | Tasks (weight) | Requires |
|---|---|---|---|
| **Business / line-of-business apps**<br>Forms over data: desktop and web front ends for customer records, invoicing and spreadsheets. | desktop, web | biz-desktop 3, biz-web 3, invoice 2, spreadsheet 2, json 1, csv 1, hello 1 | desktop_gui, web_backend |
| **SaaS / web back end**<br>HTTP and JSON services with durable state, server-rendered pages and live connections. | server | orders-api 3, biz-web 2, chat-server 1, http 2, json 1 | web_backend |
| **Data processing / ETL / reporting**<br>Batch jobs that parse, aggregate and report on logs, CSV and JSON. | server, batch | log-analyzer 3, invoice 2, csv 2, json 2, wordfreq 1, gunzip 1, sort 1 | data_science, scripting |
| **Creative and media tools**<br>Desktop tools that load, filter and display images. | desktop | photo-edit 3, image 2, matmul 1, ui-window 1 | desktop_gui |
| **Developer tools / CLI / DevOps**<br>Command-line tools that walk, hash, copy and summarise files; start-up and shipping size matter. | command line | backup-sync 3, log-analyzer 2, fswalk 2, gunzip 1, hello 2 | cli, scripting |
| **Scientific and engineering**<br>Number crunching: dense maths, large arrays, formula evaluation. | batch | matmul 3, primes 2, spreadsheet 2, sort 1 | data_science |
| **Real-time and messaging**<br>Servers holding many connections and answering fast. | server | chat-server 3, orders-api 2, http 2 | web_backend |
| **Embedded / systems / IoT**<br>Binary protocols and tight loops on small devices: memory and shipped size weigh more. | device, server | sensor-decode 3, primes 1, sort 1, hello 1 | systems |

_Italic_ tasks are not defined yet and are ignored until they are.

## The tasks: what each program does and how it is checked

Every language implements the same 24 programs from the specs in [`tasks/`](https://github.com/webluke/TestBed/tree/main/tasks). A run counts only if its output passes the check below; a wrong answer is a failure, never a time.

### `hello`: Hello, World! (start-up)

- **What it does:** Prints one fixed line (Hello, World!) and exits. Nothing else.
- **What it measures:** Start-up cost: how long the runtime takes to launch (interpreter, virtual machine or native binary), the smallest memory footprint, and the size of what has to ship. It feeds the start-up metric.
- **How it is checked:** stdout must be exactly the expected line.

### `primes`: Prime sieve

- **What it does:** Runs a Sieve of Eratosthenes over a flag array up to 20,000,000 (small: 100,000), then prints how many primes there are, their sum and the largest.
- **What it measures:** Plain integer loops and array indexing, with no library help: how well the compiler, JIT or interpreter handles basic CPU and memory work.
- **How it is checked:** The three numbers must match exactly.

### `matmul`: Matrix multiply

- **What it does:** Fills two 300 x 300 matrices of doubles from a fixed pseudo-random generator, multiplies them with the textbook triple loop, and prints the trace and the sum of the result.
- **What it measures:** Floating-point arithmetic and nested loops over 2-D data (cache-friendly i-k-j order). No BLAS, SIMD or matrix library.
- **How it is checked:** Numbers are compared with a relative tolerance of 1e-9, because the order of floating-point additions may differ slightly.

### `sort`: Sort integers

- **What it does:** Generates 2,000,000 pseudo-random integers into the language's growable list, sorts them with the standard library's sort, and prints min, max, median and a checksum.
- **What it measures:** Allocation and growth of a dynamic array, and the speed of the built-in sort (introsort, Timsort, merge sort, ...).
- **How it is checked:** The four values must match exactly.

### `wordfreq`: Word frequency

- **What it does:** Reads a text file, splits it into lower-cased ASCII words, counts them in a hash map, and prints the total, the number of distinct words and the top 10.
- **What it measures:** File reading, string slicing and the standard hash map: the typical scripting workload.
- **How it is checked:** stdout must match exactly, including the tie order.

### `fileio`: Binary file copy + CRC-32

- **What it does:** Copies a binary file to a new file in 64 KiB chunks while computing a CRC-32 with a hand-written lookup table, then prints the size and the CRC.
- **What it measures:** Buffered binary I/O and a byte-by-byte loop.
- **How it is checked:** stdout must match exactly, and the copy must be byte-identical to the original.

### `image`: Image grayscale + blur

- **What it does:** Parses a binary colour image (PPM), converts it to grayscale with integer weights, applies a 3 x 3 box blur with edge clamping, and writes a grayscale image (PGM).
- **What it measures:** Binary parsing and pixel loops over flat arrays, in integer maths only. No image library.
- **How it is checked:** stdout must match exactly, and the SHA-256 of the written image must match.

### `http`: HTTP server

- **What it does:** A minimal HTTP/1.1 server built from the standard library's networking. It answers / and /json?n=N (a generated JSON document) until it is asked to shut down.
- **What it measures:** Networking and concurrency under load: requests per second, p50/p99 latency, CPU per 1,000 requests, time until the port accepts connections, and memory.
- **How it is checked:** The harness first checks exact bodies for /, two /json sizes and a 404, then drives concurrent load and checks the responses. The server must exit cleanly on /shutdown.

### `json`: JSON parse, query and serialize

- **What it does:** Parses a 26 MB JSON document (string escapes, surrogate pairs, exponent numbers), computes aggregates over it, and writes a filtered, sorted subset back out as JSON.
- **What it measures:** The standard JSON support, or a hand-written parser where there is none: parse speed, Unicode correctness, number handling and serialization.
- **How it is checked:** The printed aggregates are compared numerically (to 1e-9). The written file is parsed and compared with the expected document; formatting does not matter.

### `csv`: CSV parse and group-by

- **What it does:** Parses a 32 MB RFC 4180 CSV file (quoted commas, doubled quotes, line breaks inside fields) and adds up revenue per category and per customer in exact cents.
- **What it measures:** CSV parsing (the standard reader, or a hand-written one where there is none), text-to-number conversion, hash maps, and integer money.
- **How it is checked:** stdout must match exactly.

### `fswalk`: Directory tree walk

- **What it does:** Walks a folder tree of about 10,000 files and 800 folders, some with non-ASCII names, and reports counts, total size, maximum depth and bytes per extension.
- **What it measures:** The directory-listing and file-metadata APIs, and Unicode file names.
- **How it is checked:** stdout must match exactly.

### `gunzip`: gzip decompression

- **What it does:** Decompresses an 18 MB gzip file (a header with a file name, dynamic and stored deflate blocks), verifies the trailer, and reports the size, the line count and the CRC-32.
- **What it measures:** The standard zlib/deflate support and streaming. Languages without it write inflate by hand.
- **How it is checked:** stdout must match exactly.

### `ui-window`: GUI window start-up

- **What it does:** Opens a native window with a label and a button, waits until it has really been painted, reads the title and the widget texts back from the toolkit, and closes.
- **What it measures:** The cost of bringing up a GUI: time to the first painted window, memory, and the size of what ships. It is the desktop counterpart of hello.
- **How it is checked:** The texts read back from the widgets must match exactly.

### `ui-list`: GUI list with 100,000 items

- **What it does:** Fills the toolkit's standard list control with 100,000 lines from a file, selects the middle item and scrolls to it, waits for the paint, then reads back the item count and the first, last and selected items.
- **What it measures:** How the toolkit's list control copes with a large data set: bulk insert, or virtualization where the toolkit has it.
- **How it is checked:** The values read back from the control must match exactly. On Windows the measured run uses a desktop of its own, so other programs' accessibility hooks are kept out.

### `biz-desktop`: Customer records desktop app

- **What it does:** A line-of-business client. It loads 2,000 customers from the harness's records server with the HTTP client and shows them in a list and an edit form. It enters an invalid edit, which validation must reject, then saves a valid one with an HTTP PUT. It loads and saves a second customer over a raw TCP socket with a hand-written HTTP/1.1 exchange, then reads everything back from the widgets. Hostile text (emoji, Arabic, combining accents, <script>, quotes) must come through unchanged.
- **What it measures:** Everyday desktop business software: the HTTP client, JSON, GUI list and form widgets, multi-line text, Unicode round-trips, and a raw socket exchange.
- **How it is checked:** stdout, the values read from the widgets, must match exactly. The records server checks that it received exactly the four expected requests, in order, and that both saved records equal the expected JSON.

### `biz-web`: Customer records web app

- **What it does:** A server-rendered web app over 2,000 customers: a paged HTML table, an edit form, URL-encoded form posts with validation, a 303 redirect after a save, and 422 with the error list for bad input.
- **What it measures:** A typical CRUD website, using a web framework or the standard HTTP server: routing, form decoding and HTML escaping. It runs under 8 concurrent simulated users (2,000 sessions), and the run reports requests per second, latency, CPU per request and memory.
- **How it is checked:** A scripted browser checks every page against its own model of the data: status codes, redirect targets, every table row and form value, and the error lists. At the end it re-reads every page.

### `photo-edit`: Photo editing GUI

- **What it does:** Applies brightness +20, contrast x1.2 and a 5 x 5 Gaussian blur to a 1920 x 1080 photo in exact integer maths, then crops it to 1600 x 900. It shows the result 1:1 in a window titled Photo with the toolkit's own image object, reads the centre pixel back from that object, and saves the result.
- **What it measures:** Pixel-loop speed plus the GUI toolkit's bitmap handling.
- **How it is checked:** stdout (size, per-channel sums and the centre pixel read from the toolkit) must match exactly, and so must the SHA-256 of the saved image.

### `orders-api`: Orders REST API with journal

- **What it does:** A JSON REST service that creates, reads, lists and moves orders through their states. Every change is appended to a journal file before the reply. It runs under 8 clients sending 6,000 requests, 30% of them writes, then is restarted and must rebuild its state from the journal.
- **What it measures:** JSON over HTTP, shared state under concurrent requests (locking), and an append-only file: requests per second, latency, CPU per 1,000 requests, and restart time.
- **How it is checked:** Every response is checked: status, headers, and the JSON field names, order, types and values. Order ids must be 1..N with no gaps, and the journal must have one line per change. After the restart every order must be exactly as before.

### `invoice`: Invoice run with exact money

- **What it does:** Prices 1,000,000 order lines against a product list, quantity discount tiers and per-region tax rates in exact integer money (ten-thousandths, rounded half-up to cents). It writes one invoice per customer and prints a grand total.
- **What it measures:** Table lookups and exact decimal money arithmetic with no floating point, over a large batch.
- **How it is checked:** stdout must match exactly, and so must the SHA-256 of the invoice file.

### `log-analyzer`: Web log analysis

- **What it does:** Streams a 1,000,000-line web access log, matches every line with the standard regex engine, and counts malformed lines. It reports requests per hour, status classes, the top URLs by count and by p95 response time, and the number of unique clients.
- **What it measures:** The standard regular-expression engine, string handling, hash maps and percentiles.
- **How it is checked:** stdout must match exactly.

### `spreadsheet`: Spreadsheet formula engine

- **What it does:** Parses 210,000 cells of numbers and formulas (operators, ranges, SUM, AVG, MIN, MAX, IF, ROUND, ABS) and evaluates them in dependency order. That includes a 10,000-cell chain, so no recursion limits. It detects cycles and propagates #DIV/0 and #NUM errors.
- **What it measures:** Expression parsing, tree and graph data structures, a topological sort, and number formatting.
- **How it is checked:** Values are compared numerically (to 1e-9) and error markers exactly.

### `chat-server`: Chat server, many connections

- **What it does:** A line-protocol chat server over TCP. 500 clients join 20 rooms and each sends 20 messages; every message goes to everyone in its room.
- **What it measures:** Many simultaneous connections and fan-out, with threads or asynchronous I/O: messages per second, delivery latency, and memory at the peak connection count.
- **How it is checked:** Every client must receive every message of its room exactly once and in each sender's order. Join, quit and error replies and a clean shutdown are checked too.

### `backup-sync`: Backup sync of a folder tree

- **What it does:** Hashes a source tree and a destination tree (about 4,700 files each, 97 MB) with SHA-256. It prints a sorted COPY / DELETE / SAME plan and copies new and changed files into an output folder.
- **What it measures:** A folder walk, hashing (the standard SHA-256 or a hand-written one) and file copying.
- **How it is checked:** The plan must match exactly. The output folder's file list and the content hashes of its files must match.

### `sensor-decode`: Sensor packet stream decoder

- **What it does:** Decodes a 150 MB binary stream of sensor packets (sync byte, type, length, payload, CRC-16) in 64 KiB chunks. It resynchronises after corrupt, truncated and garbage regions and reports per-type statistics in integer maths.
- **What it measures:** Byte-level parsing across buffer boundaries, CRC bit arithmetic and streaming, the kind of code that runs on device gateways.
- **How it is checked:** stdout must match exactly.

## Machine: `linux-wsl2-x86-64-intel-core-i9-14900kf`

Intel(R) Core(TM) i9-14900KF · 4 logical cores · 37.2 GB RAM · Ubuntu 24.04.2 LTS (x86_64) · 5 measured runs + 1 warm-up · input size `default` · updated 2026-12-12

### Wall time (median)

geo-mean × = geometric mean over all 24 tasks of the row's time ÷ the fastest time.

| Language | Variant | hello | primes | matmul | sort | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| C | Clang -O2 | 0.4 ms ×1.0 | 45 ms ×1.0 | 4.2 ms ×1.0 | 162 ms ×5.4 | ×1.3 |
| x86-64 Assembly | NASM elf64 + gcc link | 0.4 ms ×1.1 | 65 ms ×1.5 | 7.7 ms ×1.8 | 95 ms ×3.2 | ×1.4 |
| C | GCC -O2 | 0.3 ms ×1.0 | 54 ms ×1.2 | 8.4 ms ×2.0 | 176 ms ×5.9 | ×1.4 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 0.4 ms ×1.1 | 57 ms ×1.3 | 5.0 ms ×1.2 | 30 ms ×1.0 | ×1.5 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 0.4 ms ×1.1 | 57 ms ×1.3 | 4.8 ms ×1.1 | 31 ms ×1.0 | ×1.5 |
| Fortran | GNU Fortran -O2 | 0.4 ms ×1.2 | 56 ms ×1.3 | 7.3 ms ×1.8 | 95 ms ×3.2 | ×1.6 |
| C++ | clang++ -O2 | 0.5 ms ×1.6 | 44 ms ×1.0 | 4.2 ms ×1.0 | 89 ms ×3.0 | ×1.9 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 0.7 ms ×2.2 | 51 ms ×1.1 | 7.5 ms ×1.8 | 108 ms ×3.6 | ×2.0 |
| C++ | g++ -O2 | 0.6 ms ×1.7 | 57 ms ×1.3 | 9.4 ms ×2.2 | 91 ms ×3.0 | ×2.0 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 0.8 ms ×2.3 | 55 ms ×1.2 | 9.6 ms ×2.3 | 129 ms ×4.3 | ×2.0 |
| Go | Go (gc) go build | 0.8 ms ×2.2 | 58 ms ×1.3 | 9.4 ms ×2.3 | 111 ms ×3.7 | ×2.0 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 0.8 ms ×2.4 | 67 ms ×1.5 | 17 ms ×4.1 | 135 ms ×4.5 | ×2.6 |
| TypeScript | Bun | 2.3 ms ×6.7 | 67 ms ×1.5 | 24 ms ×5.7 | 350 ms ×12 | ×3.0 |
| JavaScript | Bun | 2.3 ms ×6.6 | 67 ms ×1.5 | 25 ms ×5.9 | 346 ms ×12 | ×3.0 |
| Swift | swiftc -O -static-stdlib | 0.7 ms ×2.2 | 84 ms ×1.9 | 34 ms ×8.2 | 167 ms ×5.6 | ×3.3 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 11 ms ×33 | 71 ms ×1.6 | 27 ms ×6.4 | 111 ms ×3.7 | ×3.5 |
| Objective-C | clang -O2 + GNUstep Base | 7.4 ms ×22 | 53 ms ×1.2 | 12 ms ×2.8 | 849 ms ×28 | ×3.6 |
| Swift | swiftc -O | 1.2 ms ×3.5 | 96 ms ×2.2 | 40 ms ×9.5 | 169 ms ×5.6 | ×3.7 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 12 ms ×36 | 73 ms ×1.6 | 31 ms ×7.4 | 108 ms ×3.6 | ×4.2 |
| Common Lisp | SBCL executable image | 1.5 ms ×4.3 | 89 ms ×2.0 | 34 ms ×8.2 | 763 ms ×25 | ×4.4 |
| JavaScript | Node.js | 16 ms ×45 | 90 ms ×2.0 | 45 ms ×11 | 549 ms ×18 | ×4.6 |
| TypeScript | Deno | 11 ms ×33 | 95 ms ×2.1 | 44 ms ×10 | 576 ms ×19 | ×4.7 |
| JavaScript | Deno | 13 ms ×37 | 85 ms ×1.9 | 42 ms ×9.9 | 555 ms ×19 | ×4.9 |
| TypeScript | Node.js (type stripping) | 32 ms ×92 | 111 ms ×2.5 | 68 ms ×16 | 572 ms ×19 | ×5.3 |
| Common Lisp | SBCL --script | 2.8 ms ×8.2 | 98 ms ×2.2 | 46 ms ×11 | 784 ms ×26 | ×5.6 |
| PHP | PHP + OPcache tracing JIT | 7.2 ms ×21 | 191 ms ×4.3 | 55 ms ×13 | 482 ms ×16 | ×5.7 |
| Haskell | GHC -O2 | 11 ms ×32 | 61 ms ×1.4 | 31 ms ×7.4 | 3.68 s ×123 | ×5.8 |
| Java | OpenJDK HotSpot | 15 ms ×44 | 77 ms ×1.7 | 47 ms ×11 | 470 ms ×16 | ×6.2 |
| Kotlin | Kotlin/JVM (HotSpot) | 29 ms ×85 | 84 ms ×1.9 | 53 ms ×13 | 473 ms ×16 | ×6.8 |
| PHP | PHP (Zend VM, no JIT) | 6.4 ms ×19 | 283 ms ×6.4 | 200 ms ×48 | 484 ms ×16 | ×7.0 |
| Perl | perl | 1.9 ms ×5.5 | 1.23 s ×28 | 578 ms ×138 | 553 ms ×18 | ×11 |
| Python | CPython | 8.8 ms ×26 | 269 ms ×6.0 | 326 ms ×78 | 764 ms ×26 | ×14 |
| Lua | Lua (PUC-Rio) | 0.5 ms ×1.5 | 917 ms ×21 | 223 ms ×53 | 483 ms ×16 | ×16 |
| R | Rscript | 76 ms ×223 | 397 ms ×8.9 | 239 ms ×57 | 724 ms ×24 | ×25 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — |
| C | libvips (third-party, 1 package) | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 2 packages) | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 55 packages) | — | — | — | — | — |
| Rust | eframe/egui (third-party, 281 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — |
| Rust | actix-web (third-party, 105 packages) | — | — | — | — | — |
| Rust | iced (third-party, 246 packages) | — | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 26 packages) | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | — | — |
| Swift | Vapor (third-party, 29 packages) | — | — | — | — | — |
| Swift | Hummingbird (third-party, 24 packages) | — | — | — | — | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | — | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | — | — |
| Common Lisp | McCLIM (third-party, 45 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 55 packages) | — | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 125 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 69 packages) | — | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | — | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | — | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | — | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | — | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — |

| Language | Variant | wordfreq | fileio | image | http | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| C | Clang -O2 | 91 ms ×1.2 | 52 ms ×1.0 | 9.7 ms ×1.1 | 63 ms ×1.2 | ×1.3 |
| x86-64 Assembly | NASM elf64 + gcc link | 74 ms ×1.0 | 57 ms ×1.1 | 10 ms ×1.2 | 66 ms ×1.2 | ×1.4 |
| C | GCC -O2 | 97 ms ×1.3 | 56 ms ×1.1 | 9.7 ms ×1.1 | 66 ms ×1.2 | ×1.4 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 104 ms ×1.4 | 51 ms ×1.0 | 9.2 ms ×1.1 | 54 ms ×1.0 | ×1.5 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 103 ms ×1.4 | 51 ms ×1.0 | 8.7 ms ×1.0 | 59 ms ×1.1 | ×1.5 |
| Fortran | GNU Fortran -O2 | 93 ms ×1.2 | 52 ms ×1.0 | 10 ms ×1.2 | 69 ms ×1.3 | ×1.6 |
| C++ | clang++ -O2 | 119 ms ×1.6 | 52 ms ×1.0 | 13 ms ×1.5 | 65 ms ×1.2 | ×1.9 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 143 ms ×1.9 | 52 ms ×1.0 | 27 ms ×3.1 | 66 ms ×1.2 | ×2.0 |
| C++ | g++ -O2 | 132 ms ×1.8 | 53 ms ×1.0 | 13 ms ×1.5 | 61 ms ×1.1 | ×2.0 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 135 ms ×1.8 | 52 ms ×1.0 | 12 ms ×1.4 | 104 ms ×1.9 | ×2.0 |
| Go | Go (gc) go build | 147 ms ×2.0 | 52 ms ×1.0 | 27 ms ×3.1 | 73 ms ×1.4 | ×2.0 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 264 ms ×3.6 | 53 ms ×1.0 | 15 ms ×1.8 | 126 ms ×2.3 | ×2.6 |
| TypeScript | Bun | 350 ms ×4.7 | 57 ms ×1.1 | 24 ms ×2.7 | 152 ms ×2.8 | ×3.0 |
| JavaScript | Bun | 329 ms ×4.4 | 58 ms ×1.1 | 27 ms ×3.1 | 150 ms ×2.8 | ×3.0 |
| Swift | swiftc -O -static-stdlib | 239 ms ×3.2 | 53 ms ×1.0 | 27 ms ×3.1 | 116 ms ×2.2 | ×3.3 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 161 ms ×2.2 | 71 ms ×1.4 | 37 ms ×4.2 | 205 ms ×3.8 | ×3.5 |
| Objective-C | clang -O2 + GNUstep Base | 549 ms ×7.4 | 62 ms ×1.2 | 19 ms ×2.2 | 109 ms ×2.0 | ×3.6 |
| Swift | swiftc -O | 242 ms ×3.2 | 56 ms ×1.1 | 29 ms ×3.4 | 122 ms ×2.3 | ×3.7 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 276 ms ×3.7 | 69 ms ×1.3 | 39 ms ×4.5 | 205 ms ×3.8 | ×4.2 |
| Common Lisp | SBCL executable image | 342 ms ×4.6 | 64 ms ×1.3 | 25 ms ×2.9 | 152 ms ×2.8 | ×4.4 |
| JavaScript | Node.js | 380 ms ×5.1 | 75 ms ×1.5 | 45 ms ×5.1 | 242 ms ×4.5 | ×4.6 |
| TypeScript | Deno | 400 ms ×5.4 | 78 ms ×1.5 | 43 ms ×4.9 | 417 ms ×7.8 | ×4.7 |
| JavaScript | Deno | 396 ms ×5.3 | 79 ms ×1.5 | 44 ms ×5.0 | 413 ms ×7.7 | ×4.9 |
| TypeScript | Node.js (type stripping) | 395 ms ×5.3 | 92 ms ×1.8 | 61 ms ×7.0 | 260 ms ×4.8 | ×5.3 |
| Common Lisp | SBCL --script | 356 ms ×4.8 | 71 ms ×1.4 | 47 ms ×5.3 | 184 ms ×3.4 | ×5.6 |
| PHP | PHP + OPcache tracing JIT | 298 ms ×4.0 | 723 ms ×14 | 276 ms ×32 | 79 ms ×1.5 | ×5.7 |
| Haskell | GHC -O2 | 1.23 s ×17 | 71 ms ×1.4 | 62 ms ×7.1 | 91 ms ×1.7 | ×5.8 |
| Java | OpenJDK HotSpot | 299 ms ×4.0 | 72 ms ×1.4 | 58 ms ×6.6 | 351 ms ×6.5 | ×6.2 |
| Kotlin | Kotlin/JVM (HotSpot) | 293 ms ×3.9 | 74 ms ×1.4 | 59 ms ×6.8 | 365 ms ×6.8 | ×6.8 |
| PHP | PHP (Zend VM, no JIT) | 329 ms ×4.4 | 895 ms ×18 | 348 ms ×40 | 92 ms ×1.7 | ×7.0 |
| Perl | perl | 625 ms ×8.4 | 1.37 s ×27 | 538 ms ×61 | 144 ms ×2.7 | ×11 |
| Python | CPython | 699 ms ×9.4 | 1.65 s ×32 | 362 ms ×41 | 1.05 s ×20 | ×14 |
| Lua | Lua (PUC-Rio) | 412 ms ×5.5 | 445 ms ×8.7 | 190 ms ×22 | n/a | ×16 |
| R | Rscript | 1.56 s ×21 | 29.7 s ×582 | 343 ms ×39 | 498 ms ×9.3 | ×25 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | 85 ms ×1.6 | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — |
| C | libvips (third-party, 1 package) | — | — | 32 ms ×3.7 | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | 59 ms ×1.1 | — |
| C++ | Qt Widgets (third-party, 2 packages) | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | 10 ms ×1.2 | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | 83 ms ×1.5 | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 55 packages) | — | — | — | 80 ms ×1.5 | — |
| Rust | eframe/egui (third-party, 281 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | 12 ms ×1.4 | — | — |
| Rust | actix-web (third-party, 105 packages) | — | — | — | 79 ms ×1.5 | — |
| Rust | iced (third-party, 246 packages) | — | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | 69 ms ×1.3 | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 26 packages) | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | 79 ms ×1.5 | — |
| Swift | Vapor (third-party, 29 packages) | — | — | — | 231 ms ×4.3 | — |
| Swift | Hummingbird (third-party, 24 packages) | — | — | — | 274 ms ×5.1 | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | 66 ms ×7.6 | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | 67 ms ×7.7 | — | — |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | 1.89 s ×35 | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | 126 ms ×14 | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | 1.41 s ×26 | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | 1.87 s ×35 | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | 126 ms ×14 | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | 1.37 s ×26 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 307 ms ×5.7 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 486 ms ×9.0 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 206 ms ×3.8 | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 306 ms ×5.7 | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 270 ms ×5.0 | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 247 ms ×4.6 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 317 ms ×5.9 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 481 ms ×8.9 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 210 ms ×3.9 | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 318 ms ×5.9 | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 292 ms ×5.4 | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 240 ms ×4.5 | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | 255 ms ×4.7 | — |
| Common Lisp | McCLIM (third-party, 45 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | 63 ms ×7.2 | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 55 packages) | — | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 125 packages) | — | — | — | 172 ms ×3.2 | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 69 packages) | — | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | 1.11 s ×21 | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | 1.38 s ×26 | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | 1.34 s ×25 | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | 409 ms ×47 | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | 6.08 s ×113 | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | — | — | 376 ms ×43 | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | 1.44 s ×27 | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | 1.36 s ×25 | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | 566 ms ×65 | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | 1.39 s ×26 | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | 164 ms ×3.0 | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | 3.19 s ×59 | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | 402 ms ×46 | — | — |

| Language | Variant | json | csv | fswalk | gunzip | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| C | Clang -O2 | 72 ms ×1.0 | 49 ms ×1.0 | 8.0 ms ×1.0 | 153 ms ×1.9 | ×1.3 |
| x86-64 Assembly | NASM elf64 + gcc link | 69 ms ×1.0 | 70 ms ×1.4 | 12 ms ×1.5 | 152 ms ×1.9 | ×1.4 |
| C | GCC -O2 | 90 ms ×1.3 | 53 ms ×1.1 | 8.5 ms ×1.1 | 162 ms ×2.1 | ×1.4 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 167 ms ×2.4 | 78 ms ×1.6 | 9.1 ms ×1.1 | 191 ms ×2.4 | ×1.5 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 164 ms ×2.4 | 79 ms ×1.6 | 9.4 ms ×1.2 | 178 ms ×2.3 | ×1.5 |
| Fortran | GNU Fortran -O2 | 102 ms ×1.5 | 55 ms ×1.1 | 16 ms ×2.0 | 219 ms ×2.8 | ×1.6 |
| C++ | clang++ -O2 | 251 ms ×3.6 | 135 ms ×2.7 | 17 ms ×2.1 | 232 ms ×2.9 | ×1.9 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 167 ms ×2.4 | 78 ms ×1.6 | 21 ms ×2.6 | 159 ms ×2.0 | ×2.0 |
| C++ | g++ -O2 | 197 ms ×2.8 | 94 ms ×1.9 | 17 ms ×2.1 | 195 ms ×2.5 | ×2.0 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 135 ms ×1.9 | 137 ms ×2.8 | 17 ms ×2.1 | 79 ms ×1.0 | ×2.0 |
| Go | Go (gc) go build | 167 ms ×2.4 | 80 ms ×1.6 | 20 ms ×2.5 | 161 ms ×2.0 | ×2.0 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 135 ms ×1.9 | 1.31 s ×26 | 18 ms ×2.2 | 90 ms ×1.1 | ×2.6 |
| TypeScript | Bun | 115 ms ×1.7 | 189 ms ×3.8 | 22 ms ×2.7 | 124 ms ×1.6 | ×3.0 |
| JavaScript | Bun | 120 ms ×1.7 | 187 ms ×3.8 | 23 ms ×2.8 | 122 ms ×1.5 | ×3.0 |
| Swift | swiftc -O -static-stdlib | 379 ms ×5.5 | 280 ms ×5.7 | 95 ms ×12 | 219 ms ×2.8 | ×3.3 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 277 ms ×4.0 | 196 ms ×4.0 | 49 ms ×6.1 | 91 ms ×1.2 | ×3.5 |
| Objective-C | clang -O2 + GNUstep Base | n/a | 190 ms ×3.8 | 61 ms ×7.6 | 194 ms ×2.5 | ×3.6 |
| Swift | swiftc -O | 424 ms ×6.1 | 318 ms ×6.4 | 98 ms ×12 | 225 ms ×2.8 | ×3.7 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 279 ms ×4.0 | 1.71 s ×35 | 49 ms ×6.1 | 108 ms ×1.4 | ×4.2 |
| Common Lisp | SBCL executable image | 512 ms ×7.4 | 380 ms ×7.7 | 93 ms ×12 | 387 ms ×4.9 | ×4.4 |
| JavaScript | Node.js | 177 ms ×2.6 | 239 ms ×4.8 | 41 ms ×5.1 | 142 ms ×1.8 | ×4.6 |
| TypeScript | Deno | 212 ms ×3.1 | 259 ms ×5.2 | 90 ms ×11 | 170 ms ×2.2 | ×4.7 |
| JavaScript | Deno | 205 ms ×3.0 | 251 ms ×5.1 | 89 ms ×11 | 168 ms ×2.1 | ×4.9 |
| TypeScript | Node.js (type stripping) | 206 ms ×3.0 | 264 ms ×5.3 | 68 ms ×8.4 | 162 ms ×2.1 | ×5.3 |
| Common Lisp | SBCL --script | 557 ms ×8.0 | 406 ms ×8.2 | 106 ms ×13 | 431 ms ×5.5 | ×5.6 |
| PHP | PHP + OPcache tracing JIT | 314 ms ×4.5 | 917 ms ×19 | 25 ms ×3.2 | 885 ms ×11 | ×5.7 |
| Haskell | GHC -O2 | 600 ms ×8.6 | 181 ms ×3.7 | 51 ms ×6.4 | 292 ms ×3.7 | ×5.8 |
| Java | OpenJDK HotSpot | 401 ms ×5.8 | 362 ms ×7.3 | 64 ms ×8.0 | 147 ms ×1.9 | ×6.2 |
| Kotlin | Kotlin/JVM (HotSpot) | 622 ms ×9.0 | 399 ms ×8.1 | 87 ms ×11 | 163 ms ×2.1 | ×6.8 |
| PHP | PHP (Zend VM, no JIT) | 310 ms ×4.5 | 937 ms ×19 | 24 ms ×3.0 | 1.07 s ×14 | ×7.0 |
| Perl | perl | 2.08 s ×30 | 1.46 s ×30 | 21 ms ×2.6 | 119 ms ×1.5 | ×11 |
| Python | CPython | 431 ms ×6.2 | 449 ms ×9.1 | 33 ms ×4.1 | 1.85 s ×23 | ×14 |
| Lua | Lua (PUC-Rio) | 1.68 s ×24 | 1.10 s ×22 | n/a | 2.95 s ×37 | ×16 |
| R | Rscript | 7.62 s ×110 | 900 ms ×18 | 207 ms ×26 | 340 ms ×4.3 | ×25 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | 179 ms ×2.6 | — | — | — | — |
| C | libvips (third-party, 1 package) | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | 318 ms ×4.6 | 85 ms ×1.7 | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 2 packages) | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | 77 ms ×1.1 | 85 ms ×1.7 | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 55 packages) | — | — | — | — | — |
| Rust | eframe/egui (third-party, 281 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — |
| Rust | actix-web (third-party, 105 packages) | — | — | — | — | — |
| Rust | iced (third-party, 246 packages) | — | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 26 packages) | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | — | — |
| Swift | Vapor (third-party, 29 packages) | — | — | — | — | — |
| Swift | Hummingbird (third-party, 24 packages) | — | — | — | — | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | 633 ms ×9.1 | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | 146 ms ×3.0 | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | 139 ms ×2.8 | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | 414 ms ×6.0 | 360 ms ×7.3 | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | — | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | 749 ms ×11 | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | 382 ms ×7.7 | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | 645 ms ×13 | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | 636 ms ×13 | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | 619 ms ×13 | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | 729 ms ×15 | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | 631 ms ×13 | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | 669 ms ×14 | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 1.69 s ×24 | 5.68 s ×115 | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | — | — |
| Common Lisp | McCLIM (third-party, 45 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 55 packages) | 571 ms ×8.2 | 471 ms ×9.5 | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 125 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 69 packages) | — | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | 553 ms ×11 | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | 1.31 s ×26 | — | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | — | — |
| Perl | Text::CSV_XS (third-party, 1 package) | n/a | 454 ms ×9.2 | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | — | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | — | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 374 ms ×5.4 | 1.81 s ×37 | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | — | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 12.9 s ×186 | 911 ms ×18 | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — |

| Language | Variant | ui-window | ui-list | biz-desktop | biz-web | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| C | Clang -O2 | 2.1 ms ×1.1 | n/a | n/a | 204 ms ×1.0 | ×1.3 |
| x86-64 Assembly | NASM elf64 + gcc link | 2.0 ms ×1.0 | n/a | n/a | 287 ms ×1.4 | ×1.4 |
| C | GCC -O2 | 2.5 ms ×1.3 | n/a | n/a | 240 ms ×1.2 | ×1.4 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 2.1 ms ×1.1 | n/a | n/a | 389 ms ×1.9 | ×1.5 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 2.0 ms ×1.0 | n/a | n/a | 383 ms ×1.9 | ×1.5 |
| Fortran | GNU Fortran -O2 | 2.5 ms ×1.3 | n/a | n/a | 234 ms ×1.1 | ×1.6 |
| C++ | clang++ -O2 | 2.6 ms ×1.3 | n/a | n/a | 326 ms ×1.6 | ×1.9 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | n/a | n/a | n/a | 486 ms ×2.4 | ×2.0 |
| C++ | g++ -O2 | 2.9 ms ×1.5 | n/a | n/a | 333 ms ×1.6 | ×2.0 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | n/a | n/a | n/a | 437 ms ×2.1 | ×2.0 |
| Go | Go (gc) go build | n/a | n/a | n/a | 496 ms ×2.4 | ×2.0 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | n/a | n/a | n/a | 436 ms ×2.1 | ×2.6 |
| TypeScript | Bun | 8.7 ms ×4.5 | n/a | n/a | 480 ms ×2.4 | ×3.0 |
| JavaScript | Bun | 8.9 ms ×4.5 | n/a | n/a | 478 ms ×2.3 | ×3.0 |
| Swift | swiftc -O -static-stdlib | 3.1 ms ×1.6 | n/a | n/a | 472 ms ×2.3 | ×3.3 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | n/a | n/a | n/a | 645 ms ×3.2 | ×3.5 |
| Objective-C | clang -O2 + GNUstep Base | 55 ms ×28 | 107 ms ×4.1 | 95 ms ×3.2 | 577 ms ×2.8 | ×3.6 |
| Swift | swiftc -O | 4.6 ms ×2.4 | n/a | n/a | 490 ms ×2.4 | ×3.7 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | n/a | n/a | n/a | 640 ms ×3.1 | ×4.2 |
| Common Lisp | SBCL executable image | 3.7 ms ×1.9 | n/a | n/a | 622 ms ×3.0 | ×4.4 |
| JavaScript | Node.js | 52 ms ×26 | n/a | n/a | 811 ms ×4.0 | ×4.6 |
| TypeScript | Deno | 34 ms ×17 | n/a | n/a | 621 ms ×3.0 | ×4.7 |
| JavaScript | Deno | 57 ms ×29 | n/a | n/a | 630 ms ×3.1 | ×4.9 |
| TypeScript | Node.js (type stripping) | 57 ms ×29 | n/a | n/a | 720 ms ×3.5 | ×5.3 |
| Common Lisp | SBCL --script | 23 ms ×12 | n/a | n/a | 681 ms ×3.3 | ×5.6 |
| PHP | PHP + OPcache tracing JIT | 11 ms ×5.5 | n/a | n/a | 268 ms ×1.3 | ×5.7 |
| Haskell | GHC -O2 | 21 ms ×11 | n/a | n/a | 422 ms ×2.1 | ×5.8 |
| Java | OpenJDK HotSpot | 144 ms ×73 | 211 ms ×8.0 | 781 ms ×26 | 876 ms ×4.3 | ×6.2 |
| Kotlin | Kotlin/JVM (HotSpot) | 163 ms ×83 | 237 ms ×9.1 | 794 ms ×26 | 834 ms ×4.1 | ×6.8 |
| PHP | PHP (Zend VM, no JIT) | 8.7 ms ×4.4 | n/a | n/a | 302 ms ×1.5 | ×7.0 |
| Perl | perl | n/a | n/a | n/a | 721 ms ×3.5 | ×11 |
| Python | CPython | 57 ms ×29 | 121 ms ×4.6 | 124 ms ×4.1 | 3.16 s ×15 | ×14 |
| Lua | Lua (PUC-Rio) | n/a | n/a | n/a | n/a | ×16 |
| R | Rscript | 145 ms ×74 | 794 ms ×30 | 529 ms ×18 | 4.26 s ×21 | ×25 |
| C | GTK 4 (third-party, 1 package) | 121 ms ×61 | 210 ms ×8.0 | 154 ms ×5.1 | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | 211 ms ×1.0 | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — |
| C | libvips (third-party, 1 package) | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | 255 ms ×1.3 | — |
| C++ | Qt Widgets (third-party, 2 packages) | 14 ms ×7.3 | 26 ms ×1.0 | 30 ms ×1.0 | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | 368 ms ×1.8 | — |
| C++ | wxWidgets (third-party, 1 package) | 37 ms ×19 | 63 ms ×2.4 | 56 ms ×1.9 | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 55 packages) | — | — | — | 311 ms ×1.5 | — |
| Rust | eframe/egui (third-party, 281 packages) | 378 ms ×193 | 368 ms ×14 | 440 ms ×15 | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — |
| Rust | actix-web (third-party, 105 packages) | — | — | — | 322 ms ×1.6 | — |
| Rust | iced (third-party, 246 packages) | 446 ms ×228 | 1.50 s ×57 | 452 ms ×15 | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | 481 ms ×2.4 | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 26 packages) | 133 ms ×68 | 131 ms ×5.0 | 182 ms ×6.0 | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | 627 ms ×3.1 | — |
| Swift | Vapor (third-party, 29 packages) | — | — | — | n/a | — |
| Swift | Hummingbird (third-party, 24 packages) | — | — | — | 940 ms ×4.6 | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 147 ms ×75 | 218 ms ×8.3 | 165 ms ×5.5 | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | 452 ms ×231 | 544 ms ×21 | 654 ms ×22 | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 434 ms ×221 | 554 ms ×21 | 670 ms ×22 | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | 113 ms ×58 | 210 ms ×8.0 | 826 ms ×27 | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | 540 ms ×18 | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | 2.74 s ×13 | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 421 ms ×215 | 534 ms ×20 | 1.16 s ×38 | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | 2.43 s ×12 | — |
| Java | SWT (third-party, 1 package) | 222 ms ×113 | 344 ms ×13 | 743 ms ×25 | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 118 ms ×60 | 219 ms ×8.3 | 836 ms ×28 | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | 567 ms ×19 | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | 2.73 s ×13 | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 619 ms ×316 | 766 ms ×29 | 1.54 s ×51 | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | 2.52 s ×12 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 923 ms ×4.5 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 1.01 s ×5.0 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 679 ms ×3.3 | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | 163 ms ×83 | 1.16 s ×44 | 185 ms ×6.1 | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 821 ms ×4.0 | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 953 ms ×4.7 | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 665 ms ×3.3 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 913 ms ×4.5 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 1.04 s ×5.1 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 692 ms ×3.4 | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | 187 ms ×95 | 1.32 s ×50 | 212 ms ×7.0 | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 906 ms ×4.4 | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 1.00 s ×4.9 | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 660 ms ×3.2 | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | 772 ms ×3.8 | — |
| Common Lisp | McCLIM (third-party, 45 packages) | 197 ms ×101 | 414 ms ×16 | 386 ms ×13 | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 55 packages) | — | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 125 packages) | — | — | — | 682 ms ×3.3 | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 69 packages) | 152 ms ×77 | 193 ms ×7.4 | 234 ms ×7.8 | — | — |
| Python | CPython + ctypes (OS GUI API) | 62 ms ×32 | n/a | n/a | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | 3.05 s ×15 | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | 4.19 s ×21 | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | 5.05 s ×25 | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | 127 ms ×4.2 | — | — |
| Python | PySide6 (third-party, 2 packages) | 82 ms ×42 | 129 ms ×4.9 | 142 ms ×4.7 | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | 17.5 s ×86 | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | 5.25 s ×26 | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | 4.23 s ×21 | — |
| Perl | Prima (third-party, 1 package) | 165 ms ×84 | 225 ms ×8.6 | 278 ms ×9.2 | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | 254 ms ×8.5 | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | 4.29 s ×21 | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | 726 ms ×3.6 | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | 11.4 s ×56 | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | 883 ms ×29 | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — |

| Language | Variant | photo-edit | orders-api | invoice | log-analyzer | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| C | Clang -O2 | 185 ms ×2.7 | 125 ms ×1.1 | 175 ms ×1.0 | 219 ms ×1.0 | ×1.3 |
| x86-64 Assembly | NASM elf64 + gcc link | 197 ms ×2.9 | 147 ms ×1.3 | 172 ms ×1.0 | 233 ms ×1.1 | ×1.4 |
| C | GCC -O2 | 197 ms ×2.9 | 136 ms ×1.2 | 207 ms ×1.2 | 243 ms ×1.1 | ×1.4 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 175 ms ×2.6 | 236 ms ×2.1 | 414 ms ×2.4 | 227 ms ×1.1 | ×1.5 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 182 ms ×2.6 | 248 ms ×2.2 | 397 ms ×2.3 | 233 ms ×1.1 | ×1.5 |
| Fortran | GNU Fortran -O2 | 183 ms ×2.7 | 127 ms ×1.1 | 279 ms ×1.6 | 419 ms ×1.9 | ×1.6 |
| C++ | clang++ -O2 | 173 ms ×2.5 | 207 ms ×1.9 | 337 ms ×2.0 | 2.63 s ×12 | ×1.9 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | n/a | 172 ms ×1.5 | 348 ms ×2.0 | 1.31 s ×6.1 | ×2.0 |
| C++ | g++ -O2 | 171 ms ×2.5 | 198 ms ×1.8 | 308 ms ×1.8 | 3.25 s ×15 | ×2.0 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | n/a | 230 ms ×2.1 | 1.36 s ×7.9 | 853 ms ×3.9 | ×2.0 |
| Go | Go (gc) go build | n/a | 178 ms ×1.6 | 368 ms ×2.1 | 1.32 s ×6.1 | ×2.0 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | n/a | 223 ms ×2.0 | 1.44 s ×8.4 | 1.26 s ×5.8 | ×2.6 |
| TypeScript | Bun | 191 ms ×2.8 | 267 ms ×2.4 | 1.03 s ×6.0 | 714 ms ×3.3 | ×3.0 |
| JavaScript | Bun | 189 ms ×2.7 | 256 ms ×2.3 | 1.06 s ×6.2 | 713 ms ×3.3 | ×3.0 |
| Swift | swiftc -O -static-stdlib | 184 ms ×2.7 | 237 ms ×2.1 | 798 ms ×4.7 | 5.10 s ×24 | ×3.3 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | n/a | 421 ms ×3.8 | 1.63 s ×9.5 | 1.10 s ×5.1 | ×3.5 |
| Objective-C | clang -O2 + GNUstep Base | 87 ms ×1.3 | 300 ms ×2.7 | 800 ms ×4.7 | 2.82 s ×13 | ×3.6 |
| Swift | swiftc -O | 186 ms ×2.7 | 253 ms ×2.3 | 825 ms ×4.8 | 5.23 s ×24 | ×3.7 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | n/a | 421 ms ×3.8 | 1.71 s ×9.9 | 1.35 s ×6.2 | ×4.2 |
| Common Lisp | SBCL executable image | 200 ms ×2.9 | 309 ms ×2.8 | 1.46 s ×8.5 | 1.82 s ×8.4 | ×4.4 |
| JavaScript | Node.js | 221 ms ×3.2 | 438 ms ×3.9 | 1.13 s ×6.6 | 819 ms ×3.8 | ×4.6 |
| TypeScript | Deno | 184 ms ×2.7 | 351 ms ×3.2 | 1.03 s ×6.0 | 788 ms ×3.6 | ×4.7 |
| JavaScript | Deno | 183 ms ×2.7 | 373 ms ×3.4 | 1.14 s ×6.7 | 801 ms ×3.7 | ×4.9 |
| TypeScript | Node.js (type stripping) | 188 ms ×2.7 | 441 ms ×4.0 | 1.06 s ×6.2 | 837 ms ×3.9 | ×5.3 |
| Common Lisp | SBCL --script | 199 ms ×2.9 | 380 ms ×3.4 | 1.50 s ×8.8 | 1.90 s ×8.8 | ×5.6 |
| PHP | PHP + OPcache tracing JIT | 535 ms ×7.8 | 141 ms ×1.3 | 962 ms ×5.6 | 755 ms ×3.5 | ×5.7 |
| Haskell | GHC -O2 | 202 ms ×2.9 | 181 ms ×1.6 | 2.00 s ×12 | 2.37 s ×11 | ×5.8 |
| Java | OpenJDK HotSpot | 311 ms ×4.5 | 557 ms ×5.0 | 747 ms ×4.4 | 1.31 s ×6.1 | ×6.2 |
| Kotlin | Kotlin/JVM (HotSpot) | 325 ms ×4.7 | 565 ms ×5.1 | 794 ms ×4.6 | 1.36 s ×6.3 | ×6.8 |
| PHP | PHP (Zend VM, no JIT) | 768 ms ×11 | 148 ms ×1.3 | 1.15 s ×6.7 | 847 ms ×3.9 | ×7.0 |
| Perl | perl | n/a | 288 ms ×2.6 | 2.50 s ×15 | 1.96 s ×9.1 | ×11 |
| Python | CPython | 1.06 s ×15 | 1.88 s ×17 | 1.64 s ×9.5 | 1.71 s ×7.9 | ×14 |
| Lua | Lua (PUC-Rio) | n/a | n/a | 4.65 s ×27 | 1.76 s ×8.1 | ×16 |
| R | Rscript | 1.20 s ×17 | 1.56 s ×14 | 3.54 s ×21 | 3.52 s ×16 | ×25 |
| C | GTK 4 (third-party, 1 package) | 165 ms ×2.4 | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | 111 ms ×1.0 | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | 216 ms ×1.0 | — |
| C | libvips (third-party, 1 package) | 185 ms ×2.7 | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | 370 ms ×2.2 | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | 149 ms ×1.3 | — | — | — |
| C++ | Qt Widgets (third-party, 2 packages) | 69 ms ×1.0 | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | 181 ms ×2.6 | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | 181 ms ×1.6 | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | 110 ms ×1.6 | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | 621 ms ×3.6 | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | 1.19 s ×5.5 | — |
| Rust | axum + tokio (third-party, 55 packages) | — | 169 ms ×1.5 | — | — | — |
| Rust | eframe/egui (third-party, 281 packages) | 521 ms ×7.6 | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | 187 ms ×2.7 | — | — | — | — |
| Rust | actix-web (third-party, 105 packages) | — | 168 ms ×1.5 | — | — | — |
| Rust | iced (third-party, 246 packages) | 430 ms ×6.3 | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | 175 ms ×1.6 | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | 947 ms ×5.5 | — | — |
| Go | Fyne (third-party, 26 packages) | 273 ms ×4.0 | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | 211 ms ×1.9 | — | — | — |
| Swift | Vapor (third-party, 29 packages) | — | 401 ms ×3.6 | — | — | — |
| Swift | Hummingbird (third-party, 24 packages) | — | 483 ms ×4.3 | — | — | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | 1.29 s ×7.5 | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 172 ms ×2.5 | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | 1.57 s ×9.2 | — | — |
| C# | Avalonia (third-party, 25 packages) | 500 ms ×7.3 | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | n/a | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | 1.56 s ×9.1 | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 505 ms ×7.4 | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | n/a | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | 303 ms ×4.4 | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | 858 ms ×5.0 | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | 2.26 s ×20 | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 430 ms ×6.2 | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 363 ms ×5.3 | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | 1.89 s ×17 | — | — | — |
| Java | SWT (third-party, 1 package) | 376 ms ×5.5 | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 315 ms ×4.6 | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | 1.08 s ×6.3 | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | 2.63 s ×24 | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 678 ms ×9.9 | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 373 ms ×5.4 | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | 1.76 s ×16 | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | 519 ms ×4.7 | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | 671 ms ×6.0 | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | 374 ms ×3.4 | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | 1.72 s ×10 | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | 1.78 s ×10 | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | 1.81 s ×11 | — | — |
| JavaScript | Electron (third-party, 13 packages) | 257 ms ×3.7 | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | 241 ms ×3.5 | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | 259 ms ×3.8 | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | 291 ms ×4.2 | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | 474 ms ×4.3 | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | 486 ms ×4.4 | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | 391 ms ×3.5 | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | 601 ms ×5.4 | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | 671 ms ×6.0 | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | 369 ms ×3.3 | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | 1.82 s ×11 | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | 2.01 s ×12 | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | 1.99 s ×12 | — | — |
| TypeScript | Electron (third-party, 13 packages) | 306 ms ×4.4 | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | 298 ms ×4.3 | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | 286 ms ×4.2 | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | 304 ms ×4.4 | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | 548 ms ×4.9 | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | 447 ms ×4.0 | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | 413 ms ×3.7 | — | — | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | 7.24 s ×42 | 2.48 s ×11 | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | 433 ms ×3.9 | — | — | — |
| Common Lisp | McCLIM (third-party, 45 packages) | 419 ms ×6.1 | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | 199 ms ×2.9 | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 55 packages) | — | — | 2.91 s ×17 | 18.6 s ×86 | — |
| Haskell | servant-server + Warp + lucid (third-party, 125 packages) | — | 302 ms ×2.7 | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 69 packages) | 202 ms ×2.9 | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | 1.35 s ×20 | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | 1.53 s ×14 | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | 2.18 s ×20 | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | 2.18 s ×20 | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | 1.06 s ×15 | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | 3.07 s ×18 | 4.37 s ×20 | — |
| Python | Pillow (third-party, 1 package) | 1.10 s ×16 | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | 10.4 s ×93 | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | 3.17 s ×18 | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | fail | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | 3.13 s ×28 | — | — | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | 2.79 s ×16 | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | 2.50 s ×22 | — | — | — |
| Perl | Prima (third-party, 1 package) | fail | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | 2.30 s ×21 | — | — | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | 4.30 s ×25 | 1.44 s ×6.7 | — |
| Lua | Pegasus (third-party, 6 packages) | — | 315 ms ×2.8 | — | — | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | 3.80 s ×22 | 3.00 s ×14 | — |
| R | plumber (third-party, 20 packages) | — | 5.85 s ×53 | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | 1.06 s ×15 | — | — | — | — |

| Language | Variant | spreadsheet | chat-server | backup-sync | sensor-decode | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| C | Clang -O2 | 141 ms ×1.0 | 224 ms ×1.4 | 237 ms ×1.9 | 143 ms ×1.0 | ×1.3 |
| x86-64 Assembly | NASM elf64 + gcc link | 161 ms ×1.1 | 229 ms ×1.4 | 280 ms ×2.2 | 143 ms ×1.0 | ×1.4 |
| C | GCC -O2 | 148 ms ×1.1 | 225 ms ×1.4 | 234 ms ×1.9 | 156 ms ×1.1 | ×1.4 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 215 ms ×1.5 | 298 ms ×1.8 | 257 ms ×2.0 | 143 ms ×1.0 | ×1.5 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 232 ms ×1.6 | 312 ms ×1.9 | 241 ms ×1.9 | 145 ms ×1.0 | ×1.5 |
| Fortran | GNU Fortran -O2 | 217 ms ×1.5 | 247 ms ×1.5 | 332 ms ×2.6 | 189 ms ×1.3 | ×1.6 |
| C++ | clang++ -O2 | 255 ms ×1.8 | 312 ms ×1.9 | 361 ms ×2.9 | 149 ms ×1.0 | ×1.9 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 512 ms ×3.6 | 205 ms ×1.3 | 138 ms ×1.1 | 195 ms ×1.4 | ×2.0 |
| C++ | g++ -O2 | 244 ms ×1.7 | 288 ms ×1.8 | 292 ms ×2.3 | 170 ms ×1.2 | ×2.0 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 448 ms ×3.2 | 192 ms ×1.2 | 126 ms ×1.0 | 188 ms ×1.3 | ×2.0 |
| Go | Go (gc) go build | 577 ms ×4.1 | 200 ms ×1.2 | 141 ms ×1.1 | 196 ms ×1.4 | ×2.0 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 573 ms ×4.1 | 224 ms ×1.4 | 129 ms ×1.0 | 224 ms ×1.6 | ×2.6 |
| TypeScript | Bun | 617 ms ×4.4 | 710 ms ×4.3 | 130 ms ×1.0 | 215 ms ×1.5 | ×3.0 |
| JavaScript | Bun | 568 ms ×4.0 | 709 ms ×4.3 | 136 ms ×1.1 | 216 ms ×1.5 | ×3.0 |
| Swift | swiftc -O -static-stdlib | 410 ms ×2.9 | 254 ms ×1.5 | 356 ms ×2.8 | 311 ms ×2.2 | ×3.3 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 803 ms ×5.7 | 278 ms ×1.7 | 150 ms ×1.2 | 188 ms ×1.3 | ×3.5 |
| Objective-C | clang -O2 + GNUstep Base | 178 ms ×1.3 | 290 ms ×1.8 | 339 ms ×2.7 | 144 ms ×1.0 | ×3.6 |
| Swift | swiftc -O | 458 ms ×3.2 | 280 ms ×1.7 | 363 ms ×2.9 | 517 ms ×3.6 | ×3.7 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 916 ms ×6.5 | 249 ms ×1.5 | 178 ms ×1.4 | 251 ms ×1.8 | ×4.2 |
| Common Lisp | SBCL executable image | 880 ms ×6.2 | 311 ms ×1.9 | 884 ms ×7.0 | 330 ms ×2.3 | ×4.4 |
| JavaScript | Node.js | 647 ms ×4.6 | 428 ms ×2.6 | 167 ms ×1.3 | 289 ms ×2.0 | ×4.6 |
| TypeScript | Deno | 598 ms ×4.2 | 457 ms ×2.8 | 248 ms ×2.0 | 271 ms ×1.9 | ×4.7 |
| JavaScript | Deno | 595 ms ×4.2 | 506 ms ×3.1 | 248 ms ×2.0 | 272 ms ×1.9 | ×4.9 |
| TypeScript | Node.js (type stripping) | 685 ms ×4.9 | 422 ms ×2.6 | 189 ms ×1.5 | 318 ms ×2.2 | ×5.3 |
| Common Lisp | SBCL --script | 1.02 s ×7.2 | 340 ms ×2.1 | 943 ms ×7.5 | 378 ms ×2.6 | ×5.6 |
| PHP | PHP + OPcache tracing JIT | 1.47 s ×10 | 164 ms ×1.0 | 302 ms ×2.4 | 1.38 s ×9.7 | ×5.7 |
| Haskell | GHC -O2 | 2.17 s ×15 | 351 ms ×2.1 | 954 ms ×7.6 | 311 ms ×2.2 | ×5.8 |
| Java | OpenJDK HotSpot | 992 ms ×7.0 | 652 ms ×4.0 | 265 ms ×2.1 | 256 ms ×1.8 | ×6.2 |
| Kotlin | Kotlin/JVM (HotSpot) | 1.01 s ×7.2 | 653 ms ×4.0 | 314 ms ×2.5 | 266 ms ×1.9 | ×6.8 |
| PHP | PHP (Zend VM, no JIT) | 1.96 s ×14 | 164 ms ×1.0 | 301 ms ×2.4 | 4.24 s ×30 | ×7.0 |
| Perl | perl | 5.48 s ×39 | 248 ms ×1.5 | 305 ms ×2.4 | 18.8 s ×132 | ×11 |
| Python | CPython | 3.87 s ×27 | 3.03 s ×18 | 175 ms ×1.4 | 13.6 s ×95 | ×14 |
| Lua | Lua (PUC-Rio) | 3.02 s ×21 | n/a | n/a | 5.13 s ×36 | ×16 |
| R | Rscript | 13.6 s ×96 | 534 ms ×3.3 | 404 ms ×3.2 | 3.93 s ×28 | ×25 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — |
| C | libvips (third-party, 1 package) | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 2 packages) | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 55 packages) | — | — | — | — | — |
| Rust | eframe/egui (third-party, 281 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — |
| Rust | actix-web (third-party, 105 packages) | — | — | — | — | — |
| Rust | iced (third-party, 246 packages) | — | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 26 packages) | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | — | — |
| Swift | Vapor (third-party, 29 packages) | — | — | — | — | — |
| Swift | Hummingbird (third-party, 24 packages) | — | — | — | — | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | — | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | — | — |
| Common Lisp | McCLIM (third-party, 45 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 55 packages) | — | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 125 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 69 packages) | — | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | — | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | — | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | — | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | — | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — |

### `hello` — Hello, World! (start-up)

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | GCC -O2 | 0.3 ms | 0.3 ms | 1.2 MB | — | — | 831 ms | 16 KB |
| C | Clang -O2 | 0.4 ms | 0.3 ms | 1.5 MB | — | — | 277 ms | 8 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 0.4 ms | 0.4 ms | 1.8 MB | — | — | 1.90 s | 282 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 0.4 ms | 0.4 ms | 1.9 MB | — | — | 485 ms | 435 KB |
| x86-64 Assembly | NASM elf64 + gcc link | 0.4 ms | 0.3 ms | 1.2 MB | — | — | 322 ms | 16 KB |
| Fortran | GNU Fortran -O2 | 0.4 ms | 0.4 ms | 2.4 MB | — | — | 269 ms | 16 KB |
| Lua | Lua (PUC-Rio) | 0.5 ms | 0.5 ms | 2.4 MB | — | — | — | 98 B |
| C++ | clang++ -O2 | 0.5 ms | 0.6 ms | 3.4 MB | — | — | 357 ms | 8 KB |
| C++ | g++ -O2 | 0.6 ms | 0.6 ms | 3.5 MB | — | — | 546 ms | 16 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 0.7 ms | 0.8 ms | 1.7 MB | — | — | 222 ms | 1.4 MB |
| Swift | swiftc -O -static-stdlib | 0.7 ms | 0.8 ms | 5.6 MB | — | — | 377 ms | 8.5 MB |
| Go | Go (gc) go build | 0.8 ms | 0.8 ms | 1.8 MB | — | — | 321 ms | 2.2 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 0.8 ms | 0.8 ms | 3.4 MB | — | — | 1.25 s | 1.1 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 0.8 ms | 0.8 ms | 3.4 MB | — | — | 1.21 s | 1.1 MB |
| Swift | swiftc -O | 1.2 ms | 1.3 ms | 8.5 MB | — | — | 276 ms | 16 KB |
| Common Lisp | SBCL executable image | 1.5 ms | 1.4 ms | 14.7 MB | — | — | 688 ms | 38.2 MB |
| Perl | perl | 1.9 ms | 1.8 ms | 5.8 MB | — | — | — | 136 B |
| JavaScript | Bun | 2.3 ms | 2.4 ms | 21.7 MB | — | — | — | 226 B |
| TypeScript | Bun | 2.3 ms | 2.5 ms | 22.1 MB | — | — | — | 378 B |
| Common Lisp | SBCL --script | 2.8 ms | 2.8 ms | 20.5 MB | — | — | — | 566 B |
| PHP | PHP (Zend VM, no JIT) | 6.4 ms | 6.4 ms | 18.6 MB | — | — | — | 125 B |
| PHP | PHP + OPcache tracing JIT | 7.2 ms | 7.1 ms | 21.4 MB | — | — | — | 125 B |
| Objective-C | clang -O2 + GNUstep Base | 7.4 ms | 8.0 ms | 16.1 MB | — | — | 336 ms | 48 KB |
| Python | CPython | 8.8 ms | 8.7 ms | 9.9 MB | — | — | — | 96 B |
| Haskell | GHC -O2 | 11 ms | 1.2 ms | 6.0 MB | — | — | 801 ms | 8.5 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 11 ms | 12 ms | 23.1 MB | — | — | 1.59 s | 37 KB |
| TypeScript | Deno | 11 ms | 9.9 ms | 27.1 MB | — | — | — | 378 B |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 12 ms | 13 ms | 23.1 MB | — | — | 449 ms | 37 KB |
| JavaScript | Deno | 13 ms | 11 ms | 26.7 MB | — | — | — | 226 B |
| Java | OpenJDK HotSpot | 15 ms | 19 ms | 41.8 MB | — | — | 277 ms | 417 B |
| JavaScript | Node.js | 16 ms | 16 ms | 45.2 MB | — | — | — | 226 B |
| Kotlin | Kotlin/JVM (HotSpot) | 29 ms | 46 ms | 44.6 MB | — | — | 2.55 s | 5.7 MB |
| TypeScript | Node.js (type stripping) | 32 ms | 39 ms | 61.1 MB | — | — | — | 378 B |
| R | Rscript | 76 ms | 75 ms | 54.7 MB | — | — | — | 181 B |

### `primes` — Prime sieve

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C++ | clang++ -O2 | 44 ms | 48 ms | 22.3 MB | — | — | 423 ms | 12 KB |
| C | Clang -O2 | 45 ms | 49 ms | 20.6 MB | — | — | 339 ms | 8 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 51 ms | 54 ms | 21.1 MB | — | — | 191 ms | 1.5 MB |
| Objective-C | clang -O2 + GNUstep Base | 53 ms | 58 ms | 34.4 MB | — | — | 168 ms | 48 KB |
| C | GCC -O2 | 54 ms | 54 ms | 20.3 MB | — | — | 672 ms | 16 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 55 ms | 60 ms | 22.6 MB | — | — | 1.06 s | 1.1 MB |
| Fortran | GNU Fortran -O2 | 56 ms | 61 ms | 21.5 MB | — | — | 223 ms | 16 KB |
| C++ | g++ -O2 | 57 ms | 60 ms | 22.3 MB | — | — | 584 ms | 17 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 57 ms | 63 ms | 20.8 MB | — | — | 1.80 s | 294 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 57 ms | 63 ms | 21.0 MB | — | — | 431 ms | 451 KB |
| Go | Go (gc) go build | 58 ms | 61 ms | 21.1 MB | — | — | 208 ms | 2.3 MB |
| Haskell | GHC -O2 | 61 ms | 52 ms | 8.7 MB | — | — | 1.24 s | 8.5 MB |
| x86-64 Assembly | NASM elf64 + gcc link | 65 ms | 64 ms | 20.3 MB | — | — | 327 ms | 16 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 67 ms | 65 ms | 22.5 MB | — | — | 1.02 s | 1.1 MB |
| JavaScript | Bun | 67 ms | 80 ms | 53.7 MB | — | — | — | 974 B |
| TypeScript | Bun | 67 ms | 79 ms | 53.9 MB | — | — | — | 1 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 71 ms | 77 ms | 47.0 MB | — | — | 347 ms | 37 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 73 ms | 79 ms | 43.9 MB | — | — | 226 ms | 37 KB |
| Java | OpenJDK HotSpot | 77 ms | 96 ms | 63.1 MB | — | — | 286 ms | 1 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 84 ms | 108 ms | 64.3 MB | — | — | 2.63 s | 5.7 MB |
| Swift | swiftc -O -static-stdlib | 84 ms | 92 ms | 25.4 MB | — | — | 460 ms | 8.5 MB |
| JavaScript | Deno | 85 ms | 93 ms | 61.4 MB | — | — | — | 974 B |
| Common Lisp | SBCL executable image | 89 ms | 89 ms | 34.0 MB | — | — | 677 ms | 38.2 MB |
| JavaScript | Node.js | 90 ms | 101 ms | 75.0 MB | — | — | — | 974 B |
| TypeScript | Deno | 95 ms | 104 ms | 60.5 MB | — | — | — | 1 KB |
| Swift | swiftc -O | 96 ms | 104 ms | 28.1 MB | — | — | 538 ms | 27 KB |
| Common Lisp | SBCL --script | 98 ms | 98 ms | 46.7 MB | — | — | — | 2 KB |
| TypeScript | Node.js (type stripping) | 111 ms | 127 ms | 90.6 MB | — | — | — | 1 KB |
| PHP | PHP + OPcache tracing JIT | 191 ms | 191 ms | 40.9 MB | — | — | — | 1 KB |
| Python | CPython | 269 ms | 268 ms | 41.8 MB | — | — | — | 894 B |
| PHP | PHP (Zend VM, no JIT) | 283 ms | 282 ms | 37.6 MB | — | — | — | 1 KB |
| R | Rscript | 397 ms | 396 ms | 208.5 MB | — | — | — | 893 B |
| Lua | Lua (PUC-Rio) | 917 ms | 916 ms | 514.5 MB | — | — | — | 968 B |
| Perl | perl | 1.23 s | 1.22 s | 24.9 MB | — | — | — | 1 KB |

### `matmul` — Matrix multiply

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C++ | clang++ -O2 | 4.2 ms | 4.5 ms | 5.5 MB | — | — | 244 ms | 12 KB |
| C | Clang -O2 | 4.2 ms | 4.5 ms | 3.8 MB | — | — | 134 ms | 12 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 4.8 ms | 5.2 ms | 4.1 MB | — | — | 395 ms | 479 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 5.0 ms | 5.4 ms | 3.9 MB | — | — | 1.72 s | 316 KB |
| Fortran | GNU Fortran -O2 | 7.3 ms | 8.0 ms | 4.7 MB | — | — | 753 ms | 16 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 7.5 ms | 8.5 ms | 4.0 MB | — | — | 222 ms | 1.5 MB |
| x86-64 Assembly | NASM elf64 + gcc link | 7.7 ms | 7.6 ms | 3.3 MB | — | — | 324 ms | 16 KB |
| C | GCC -O2 | 8.4 ms | 8.3 ms | 3.6 MB | — | — | 776 ms | 16 KB |
| C++ | g++ -O2 | 9.4 ms | 9.9 ms | 5.4 MB | — | — | 426 ms | 16 KB |
| Go | Go (gc) go build | 9.4 ms | 11 ms | 4.0 MB | — | — | 209 ms | 2.3 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 9.6 ms | 10 ms | 5.5 MB | — | — | 949 ms | 1.1 MB |
| Objective-C | clang -O2 + GNUstep Base | 12 ms | 13 ms | 17.4 MB | — | — | 180 ms | 52 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 17 ms | 19 ms | 5.5 MB | — | — | 1.08 s | 1.1 MB |
| TypeScript | Bun | 24 ms | 31 ms | 36.4 MB | — | — | — | 2 KB |
| JavaScript | Bun | 25 ms | 34 ms | 38.2 MB | — | — | — | 1 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 27 ms | 29 ms | 28.7 MB | — | — | 362 ms | 38 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 31 ms | 34 ms | 27.7 MB | — | — | 194 ms | 37 KB |
| Haskell | GHC -O2 | 31 ms | 24 ms | 18.9 MB | — | — | 1.09 s | 9.1 MB |
| Common Lisp | SBCL executable image | 34 ms | 34 ms | 16.7 MB | — | — | 688 ms | 38.2 MB |
| Swift | swiftc -O -static-stdlib | 34 ms | 37 ms | 13.4 MB | — | — | 1.07 s | 67.7 MB |
| Swift | swiftc -O | 40 ms | 43 ms | 19.5 MB | — | — | 533 ms | 28 KB |
| JavaScript | Deno | 42 ms | 47 ms | 44.8 MB | — | — | — | 1 KB |
| TypeScript | Deno | 44 ms | 50 ms | 46.3 MB | — | — | — | 2 KB |
| JavaScript | Node.js | 45 ms | 54 ms | 58.3 MB | — | — | — | 1 KB |
| Common Lisp | SBCL --script | 46 ms | 46 ms | 32.6 MB | — | — | — | 2 KB |
| Java | OpenJDK HotSpot | 47 ms | 74 ms | 49.3 MB | — | — | 256 ms | 2 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 53 ms | 86 ms | 53.0 MB | — | — | 2.74 s | 5.7 MB |
| PHP | PHP + OPcache tracing JIT | 55 ms | 55 ms | 29.1 MB | — | — | — | 1 KB |
| TypeScript | Node.js (type stripping) | 68 ms | 84 ms | 73.7 MB | — | — | — | 2 KB |
| PHP | PHP (Zend VM, no JIT) | 200 ms | 200 ms | 25.8 MB | — | — | — | 1 KB |
| Lua | Lua (PUC-Rio) | 223 ms | 222 ms | 8.6 MB | — | — | — | 1 KB |
| R | Rscript | 239 ms | 236 ms | 128.5 MB | — | — | — | 1 KB |
| Python | CPython | 326 ms | 326 ms | 17.8 MB | — | — | — | 1 KB |
| Perl | perl | 578 ms | 578 ms | 14.5 MB | — | — | — | 1 KB |

### `sort` — Sort integers

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 30 ms | 33 ms | 17.0 MB | — | — | 1.65 s | 299 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 31 ms | 33 ms | 17.2 MB | — | — | 421 ms | 457 KB |
| C++ | clang++ -O2 | 89 ms | 97 ms | 10.8 MB | — | — | 616 ms | 13 KB |
| C++ | g++ -O2 | 91 ms | 96 ms | 10.8 MB | — | — | 578 ms | 17 KB |
| Fortran | GNU Fortran -O2 | 95 ms | 103 ms | 10.0 MB | — | — | 253 ms | 16 KB |
| x86-64 Assembly | NASM elf64 + gcc link | 95 ms | 94 ms | 8.8 MB | — | — | 233 ms | 17 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 108 ms | 117 ms | 17.3 MB | — | — | 187 ms | 1.5 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 108 ms | 118 ms | 41.5 MB | — | — | 166 ms | 37 KB |
| Go | Go (gc) go build | 111 ms | 121 ms | 17.3 MB | — | — | 219 ms | 2.3 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 111 ms | 121 ms | 44.8 MB | — | — | 308 ms | 37 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 129 ms | 140 ms | 19.3 MB | — | — | 962 ms | 1.1 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 135 ms | 146 ms | 19.3 MB | — | — | 1.05 s | 1.1 MB |
| C | Clang -O2 | 162 ms | 177 ms | 16.8 MB | — | — | 124 ms | 8 KB |
| Swift | swiftc -O -static-stdlib | 167 ms | 182 ms | 29.2 MB | — | — | 782 ms | 8.5 MB |
| Swift | swiftc -O | 169 ms | 184 ms | 32.1 MB | — | — | 569 ms | 33 KB |
| C | GCC -O2 | 176 ms | 176 ms | 16.5 MB | — | — | 327 ms | 16 KB |
| JavaScript | Bun | 346 ms | 385 ms | 92.6 MB | — | — | — | 1 KB |
| TypeScript | Bun | 350 ms | 389 ms | 92.6 MB | — | — | — | 1 KB |
| Java | OpenJDK HotSpot | 470 ms | 594 ms | 112.7 MB | — | — | 260 ms | 2 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 473 ms | 601 ms | 113.3 MB | — | — | 2.58 s | 5.7 MB |
| PHP | PHP + OPcache tracing JIT | 482 ms | 482 ms | 131.9 MB | — | — | — | 892 B |
| Lua | Lua (PUC-Rio) | 483 ms | 481 ms | 34.6 MB | — | — | — | 867 B |
| PHP | PHP (Zend VM, no JIT) | 484 ms | 484 ms | 128.6 MB | — | — | — | 892 B |
| JavaScript | Node.js | 549 ms | 619 ms | 227.5 MB | — | — | — | 1 KB |
| Perl | perl | 553 ms | 550 ms | 100.6 MB | — | — | — | 917 B |
| JavaScript | Deno | 555 ms | 624 ms | 205.1 MB | — | — | — | 1 KB |
| TypeScript | Node.js (type stripping) | 572 ms | 652 ms | 250.3 MB | — | — | — | 1 KB |
| TypeScript | Deno | 576 ms | 643 ms | 205.6 MB | — | — | — | 1 KB |
| R | Rscript | 724 ms | 722 ms | 131.3 MB | — | — | — | 1 KB |
| Common Lisp | SBCL executable image | 763 ms | 763 ms | 46.4 MB | — | — | 672 ms | 38.2 MB |
| Python | CPython | 764 ms | 764 ms | 98.1 MB | — | — | — | 650 B |
| Common Lisp | SBCL --script | 784 ms | 778 ms | 58.7 MB | — | — | — | 2 KB |
| Objective-C | clang -O2 + GNUstep Base | 849 ms | 926 ms | 147.0 MB | — | — | 489 ms | 53 KB |
| Haskell | GHC -O2 | 3.68 s | 3.68 s | 319.6 MB | — | — | 738 ms | 9.0 MB |

### `wordfreq` — Word frequency

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| x86-64 Assembly | NASM elf64 + gcc link | 74 ms | 74 ms | 35.5 MB | — | — | 323 ms | 18 KB |
| C | Clang -O2 | 91 ms | 99 ms | 34.3 MB | — | — | 272 ms | 12 KB |
| Fortran | GNU Fortran -O2 | 93 ms | 101 ms | 35.8 MB | — | — | 1.07 s | 21 KB |
| C | GCC -O2 | 97 ms | 97 ms | 34.0 MB | — | — | 353 ms | 16 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 103 ms | 113 ms | 34.6 MB | — | — | 420 ms | 479 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 104 ms | 113 ms | 34.5 MB | — | — | 1.81 s | 311 KB |
| C++ | clang++ -O2 | 119 ms | 129 ms | 35.9 MB | — | — | 518 ms | 24 KB |
| C++ | g++ -O2 | 132 ms | 139 ms | 35.8 MB | — | — | 686 ms | 28 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 135 ms | 147 ms | 36.4 MB | — | — | 1.03 s | 1.2 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 143 ms | 155 ms | 66.5 MB | — | — | 200 ms | 1.6 MB |
| Go | Go (gc) go build | 147 ms | 161 ms | 66.3 MB | — | — | 205 ms | 2.4 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 161 ms | 174 ms | 63.6 MB | — | — | 336 ms | 39 KB |
| Swift | swiftc -O -static-stdlib | 239 ms | 239 ms | 75.8 MB | — | — | 1.16 s | 67.8 MB |
| Swift | swiftc -O | 242 ms | 263 ms | 82.2 MB | — | — | 732 ms | 35 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 264 ms | 287 ms | 58.5 MB | — | — | 1.08 s | 1.2 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 276 ms | 302 ms | 86.7 MB | — | — | 210 ms | 38 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 293 ms | 353 ms | 325.2 MB | — | — | 2.67 s | 5.7 MB |
| PHP | PHP + OPcache tracing JIT | 298 ms | 298 ms | 23.8 MB | — | — | — | 1 KB |
| Java | OpenJDK HotSpot | 299 ms | 374 ms | 359.6 MB | — | — | 310 ms | 3 KB |
| PHP | PHP (Zend VM, no JIT) | 329 ms | 329 ms | 20.4 MB | — | — | — | 1 KB |
| JavaScript | Bun | 329 ms | 380 ms | 208.7 MB | — | — | — | 2 KB |
| Common Lisp | SBCL executable image | 342 ms | 342 ms | 49.1 MB | — | — | 692 ms | 38.2 MB |
| TypeScript | Bun | 350 ms | 424 ms | 359.6 MB | — | — | — | 2 KB |
| Common Lisp | SBCL --script | 356 ms | 354 ms | 70.5 MB | — | — | — | 3 KB |
| JavaScript | Node.js | 380 ms | 419 ms | 144.8 MB | — | — | — | 2 KB |
| TypeScript | Node.js (type stripping) | 395 ms | 444 ms | 162.0 MB | — | — | — | 2 KB |
| JavaScript | Deno | 396 ms | 437 ms | 125.0 MB | — | — | — | 2 KB |
| TypeScript | Deno | 400 ms | 438 ms | 124.6 MB | — | — | — | 2 KB |
| Lua | Lua (PUC-Rio) | 412 ms | 412 ms | 98.5 MB | — | — | — | 1 KB |
| Objective-C | clang -O2 + GNUstep Base | 549 ms | 599 ms | 82.4 MB | — | — | 211 ms | 53 KB |
| Perl | perl | 625 ms | 623 ms | 7.6 MB | — | — | — | 996 B |
| Python | CPython | 699 ms | 698 ms | 286.8 MB | — | — | — | 825 B |
| Haskell | GHC -O2 | 1.23 s | 1.23 s | 78.9 MB | — | — | 1.33 s | 13.7 MB |
| R | Rscript | 1.56 s | 1.56 s | 278.2 MB | — | — | — | 1 KB |

### `fileio` — Binary file copy + CRC-32

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Rust | rustc -C opt-level=3 (= cargo --release) | 51 ms | 56 ms | 2.1 MB | — | — | 771 ms | 457 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 51 ms | 56 ms | 2.0 MB | — | — | 1.79 s | 297 KB |
| C++ | clang++ -O2 | 52 ms | 56 ms | 3.8 MB | — | — | 381 ms | 13 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 52 ms | 57 ms | 2.0 MB | — | — | 164 ms | 1.5 MB |
| C | Clang -O2 | 52 ms | 57 ms | 1.8 MB | — | — | 128 ms | 8 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 52 ms | 57 ms | 3.7 MB | — | — | 999 ms | 1.2 MB |
| Go | Go (gc) go build | 52 ms | 57 ms | 2.0 MB | — | — | 213 ms | 2.3 MB |
| Fortran | GNU Fortran -O2 | 52 ms | 57 ms | 2.6 MB | — | — | 578 ms | 16 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 53 ms | 57 ms | 3.6 MB | — | — | 1.00 s | 1.2 MB |
| C++ | g++ -O2 | 53 ms | 56 ms | 3.9 MB | — | — | 545 ms | 17 KB |
| Swift | swiftc -O -static-stdlib | 53 ms | 58 ms | 12.1 MB | — | — | 918 ms | 67.7 MB |
| Swift | swiftc -O | 56 ms | 61 ms | 18.5 MB | — | — | 507 ms | 23 KB |
| C | GCC -O2 | 56 ms | 56 ms | 1.6 MB | — | — | 817 ms | 16 KB |
| TypeScript | Bun | 57 ms | 62 ms | 35.3 MB | — | — | — | 2 KB |
| x86-64 Assembly | NASM elf64 + gcc link | 57 ms | 57 ms | 1.6 MB | — | — | 307 ms | 16 KB |
| JavaScript | Bun | 58 ms | 70 ms | 37.0 MB | — | — | — | 2 KB |
| Objective-C | clang -O2 + GNUstep Base | 62 ms | 68 ms | 18.1 MB | — | — | 191 ms | 53 KB |
| Common Lisp | SBCL executable image | 64 ms | 64 ms | 15.6 MB | — | — | 687 ms | 38.2 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 69 ms | 75 ms | 27.8 MB | — | — | 163 ms | 37 KB |
| Common Lisp | SBCL --script | 71 ms | 71 ms | 28.1 MB | — | — | — | 2 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 71 ms | 77 ms | 30.0 MB | — | — | 255 ms | 38 KB |
| Haskell | GHC -O2 | 71 ms | 70 ms | 12.6 MB | — | — | 1.19 s | 12.8 MB |
| Java | OpenJDK HotSpot | 72 ms | 92 ms | 45.4 MB | — | — | 301 ms | 2 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 74 ms | 95 ms | 46.1 MB | — | — | 2.77 s | 5.7 MB |
| JavaScript | Node.js | 75 ms | 84 ms | 55.3 MB | — | — | — | 2 KB |
| TypeScript | Deno | 78 ms | 86 ms | 46.5 MB | — | — | — | 2 KB |
| JavaScript | Deno | 79 ms | 88 ms | 46.9 MB | — | — | — | 2 KB |
| TypeScript | Node.js (type stripping) | 92 ms | 106 ms | 71.8 MB | — | — | — | 2 KB |
| Lua | Lua (PUC-Rio) | 445 ms | 444 ms | 3.1 MB | — | — | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 723 ms | 723 ms | 24.0 MB | — | — | — | 2 KB |
| PHP | PHP (Zend VM, no JIT) | 895 ms | 895 ms | 20.7 MB | — | — | — | 2 KB |
| Perl | perl | 1.37 s | 1.37 s | 8.7 MB | — | — | — | 1 KB |
| Python | CPython | 1.65 s | 1.65 s | 10.3 MB | — | — | — | 967 B |
| R | Rscript | 29.7 s | 29.7 s | 71.4 MB | — | — | — | 2 KB |

### `image` — Image grayscale + blur

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Rust | rustc -C opt-level=3 (= cargo --release) | 8.7 ms | 9.5 ms | 12.8 MB | — | — | 430 ms | 465 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 9.2 ms | 10.0 ms | 12.8 MB | — | — | 1.66 s | 304 KB |
| C | Clang -O2 | 9.7 ms | 11 ms | 23.6 MB | — | — | 278 ms | 12 KB |
| C | GCC -O2 | 9.7 ms | 9.7 ms | 23.3 MB | — | — | 281 ms | 16 KB |
| Fortran | GNU Fortran -O2 | 10 ms | 11 ms | 24.7 MB | — | — | 258 ms | 17 KB |
| x86-64 Assembly | NASM elf64 + gcc link | 10 ms | 10 ms | 18.0 MB | — | — | 335 ms | 17 KB |
| C++ | OpenCV (third-party, 3 packages) | 10 ms | 10 ms | 22.7 MB | — | — | 1.06 s | 15.8 MB |
| Rust | image-rs (third-party, 7 packages) | 12 ms | 12 ms | 18.4 MB | — | — | 81 ms | 711 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 12 ms | 13 ms | 25.5 MB | — | — | 1.01 s | 1.2 MB |
| C++ | g++ -O2 | 13 ms | 13 ms | 25.3 MB | — | — | 655 ms | 27 KB |
| C++ | clang++ -O2 | 13 ms | 13 ms | 25.3 MB | — | — | 462 ms | 23 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 15 ms | 16 ms | 25.5 MB | — | — | 1.03 s | 1.2 MB |
| Objective-C | clang -O2 + GNUstep Base | 19 ms | 21 ms | 39.6 MB | — | — | 574 ms | 53 KB |
| TypeScript | Bun | 24 ms | 40 ms | 54.4 MB | — | — | — | 3 KB |
| Common Lisp | SBCL executable image | 25 ms | 25 ms | 39.3 MB | — | — | 700 ms | 38.2 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 27 ms | 31 ms | 13.3 MB | — | — | 276 ms | 1.6 MB |
| JavaScript | Bun | 27 ms | 46 ms | 54.4 MB | — | — | — | 3 KB |
| Go | Go (gc) go build | 27 ms | 31 ms | 13.4 MB | — | — | 185 ms | 2.4 MB |
| Swift | swiftc -O -static-stdlib | 27 ms | 26 ms | 50.3 MB | — | — | 1.08 s | 67.8 MB |
| Swift | swiftc -O | 29 ms | 29 ms | 56.5 MB | — | — | 773 ms | 43 KB |
| C | libvips (third-party, 1 package) | 32 ms | 36 ms | 50.8 MB | — | — | 397 ms | 17 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 37 ms | 39 ms | 54.0 MB | — | — | 242 ms | 39 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 39 ms | 42 ms | 53.1 MB | — | — | 172 ms | 38 KB |
| TypeScript | Deno | 43 ms | 49 ms | 61.4 MB | — | — | — | 3 KB |
| JavaScript | Deno | 44 ms | 51 ms | 61.8 MB | — | — | — | 3 KB |
| JavaScript | Node.js | 45 ms | 54 ms | 66.1 MB | — | — | — | 3 KB |
| Common Lisp | SBCL --script | 47 ms | 47 ms | 62.9 MB | — | — | — | 4 KB |
| Java | OpenJDK HotSpot | 58 ms | 100 ms | 76.1 MB | — | — | 316 ms | 4 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 59 ms | 97 ms | 72.4 MB | — | — | 2.83 s | 5.7 MB |
| TypeScript | Node.js (type stripping) | 61 ms | 78 ms | 88.0 MB | — | — | — | 3 KB |
| Haskell | GHC -O2 | 62 ms | 52 ms | 56.8 MB | — | — | 1.41 s | 12.8 MB |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | 63 ms | 63 ms | 45.9 MB | — | — | 1.57 s | 58.9 MB |
| C# | Magick.NET-Q8 (third-party, 2 packages) | 66 ms | 71 ms | 79.3 MB | — | — | 311 ms | 237.0 MB |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | 67 ms | 72 ms | 72.4 MB | — | — | 228 ms | 237.0 MB |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 126 ms | 222 ms | 106.6 MB | — | — | 3.53 s | 6.1 MB |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 126 ms | 236 ms | 111.1 MB | — | — | 1.06 s | 453 KB |
| Lua | Lua (PUC-Rio) | 190 ms | 190 ms | 77.7 MB | — | — | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 276 ms | 276 ms | 156.1 MB | — | — | — | 3 KB |
| R | Rscript | 343 ms | 341 ms | 174.7 MB | — | — | — | 2 KB |
| PHP | PHP (Zend VM, no JIT) | 348 ms | 348 ms | 153.1 MB | — | — | — | 3 KB |
| Python | CPython | 362 ms | 362 ms | 102.4 MB | — | — | — | 2 KB |
| PHP | Imagick ⚠ (third-party, 2 packages) | 376 ms | 375 ms | 158.9 MB | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | 402 ms | 469 ms | 174.8 MB | — | — | — | 2 KB |
| Python | Pillow (third-party, 1 package) | 409 ms | 409 ms | 112.6 MB | — | — | 18 ms | 20.8 MB |
| Perl | perl | 538 ms | 538 ms | 13.6 MB | — | — | — | 2 KB |
| Perl | Imager (third-party, 1 package) | 566 ms | 566 ms | 19.9 MB | — | — | — | 2 KB |

### `http` — HTTP server

| Language | Variant | req/s | p50 | p99 | CPU / 1k req | ready | peak mem | bytes on wire |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 84146 | 0.1 ms | 0.4 ms | 12 ms | 5.6 ms | 1.8 MB | 4.4 MB |
| C++ | cpp-httplib (third-party, 1 package) | 75845 | 0.1 ms | 0.4 ms | 25 ms | 5.6 ms | 4.7 MB | 4.4 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 74895 | 0.1 ms | 0.4 ms | 12 ms | 5.5 ms | 2.0 MB | 4.4 MB |
| C++ | g++ -O2 | 72753 | 0.1 ms | 0.4 ms | 13 ms | 5.6 ms | 3.5 MB | 4.4 MB |
| C | Clang -O2 | 71367 | 0.1 ms | 0.4 ms | 14 ms | 5.5 ms | 1.8 MB | 4.4 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 69624 | 0.1 ms | 0.5 ms | 27 ms | 5.5 ms | 13.2 MB | 4.5 MB |
| C++ | clang++ -O2 | 68407 | 0.1 ms | 0.5 ms | 14 ms | 5.6 ms | 3.5 MB | 4.4 MB |
| x86-64 Assembly | NASM elf64 + gcc link | 67959 | 0.1 ms | 0.5 ms | 10 ms | 5.9 ms | 1.3 MB | 4.4 MB |
| C | GCC -O2 | 66419 | 0.1 ms | 0.5 ms | 14 ms | 5.7 ms | 1.7 MB | 4.4 MB |
| Go | Gin (third-party, 19 packages) | 65047 | 0.1 ms | 0.6 ms | 28 ms | 5.5 ms | 17.0 MB | 4.5 MB |
| Fortran | GNU Fortran -O2 | 63600 | 0.1 ms | 0.5 ms | 16 ms | 5.6 ms | 2.3 MB | 4.4 MB |
| Go | Go (gc) go build | 61341 | 0.1 ms | 0.7 ms | 29 ms | 5.7 ms | 13.5 MB | 4.5 MB |
| PHP | PHP + OPcache tracing JIT | 59943 | 0.1 ms | 0.4 ms | 18 ms | 11 ms | 22.0 MB | 4.4 MB |
| Rust | actix-web (third-party, 105 packages) | 56297 | 0.1 ms | 0.5 ms | 27 ms | 6.0 ms | 4.0 MB | 4.5 MB |
| Go | Echo (third-party, 1 package) | 55497 | 0.1 ms | 0.7 ms | 29 ms | 5.7 ms | 14.0 MB | 4.5 MB |
| Rust | axum + tokio (third-party, 55 packages) | 54671 | 0.1 ms | 0.4 ms | 30 ms | 5.5 ms | 3.9 MB | 4.5 MB |
| C++ | Drogon (third-party, 4 packages) | 53887 | 0.1 ms | 0.6 ms | 28 ms | 5.9 ms | 10.3 MB | 4.6 MB |
| Haskell | GHC -O2 | 51938 | 0.1 ms | 0.5 ms | 19 ms | 5.6 ms | 15.1 MB | 4.4 MB |
| PHP | PHP (Zend VM, no JIT) | 51041 | 0.1 ms | 0.5 ms | 21 ms | 11 ms | 18.8 MB | 4.4 MB |
| C | GNU libmicrohttpd (third-party, 1 package) | 50959 | 0.1 ms | 0.5 ms | 21 ms | 5.6 ms | 1.9 MB | 4.5 MB |
| Objective-C | clang -O2 + GNUstep Base | 41532 | 0.2 ms | 0.5 ms | 28 ms | 11 ms | 16.4 MB | 4.4 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 41516 | 0.1 ms | 4.8 ms | 42 ms | 5.6 ms | 41.4 MB | 4.6 MB |
| Swift | swiftc -O -static-stdlib | 36638 | 0.2 ms | 0.4 ms | 30 ms | 5.5 ms | 7.6 MB | 4.4 MB |
| Swift | swiftc -O | 34682 | 0.2 ms | 0.4 ms | 31 ms | 5.6 ms | 10.2 MB | 4.4 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 33931 | 0.1 ms | 4.6 ms | 51 ms | 5.6 ms | 41.4 MB | 4.6 MB |
| JavaScript | Bun | 31165 | 0.2 ms | 1.4 ms | 62 ms | 16 ms | 72.9 MB | 4.5 MB |
| TypeScript | Bun | 31040 | 0.2 ms | 1.4 ms | 63 ms | 16 ms | 72.0 MB | 4.5 MB |
| Perl | perl | 30243 | 0.3 ms | 0.5 ms | 35 ms | 11 ms | 8.1 MB | 4.4 MB |
| Common Lisp | SBCL executable image | 29365 | 0.3 ms | 0.6 ms | 37 ms | 5.6 ms | 87.8 MB | 4.4 MB |
| Common Lisp | SBCL --script | 27398 | 0.3 ms | 0.6 ms | 43 ms | 27 ms | 87.6 MB | 4.4 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 26755 | 0.2 ms | 4.5 ms | 86 ms | 21 ms | 65.9 MB | 4.6 MB |
| Haskell | servant-server + Warp + lucid (third-party, 125 packages) | 25854 | 0.3 ms | 0.7 ms | 73 ms | 5.8 ms | 39.8 MB | 4.7 MB |
| Lua | Pegasus (third-party, 6 packages) | 25433 | 0.3 ms | 0.5 ms | 40 ms | 5.6 ms | 3.5 MB | 4.4 MB |
| JavaScript | Express (third-party, 65 packages) | 25239 | 0.2 ms | 1.7 ms | 85 ms | 42 ms | 83.7 MB | 4.6 MB |
| TypeScript | Express (third-party, 65 packages) | 24838 | 0.2 ms | 1.6 ms | 86 ms | 42 ms | 83.7 MB | 4.6 MB |
| TypeScript | Fastify (third-party, 50 packages) | 24108 | 0.2 ms | 1.8 ms | 87 ms | 65 ms | 86.8 MB | 4.5 MB |
| JavaScript | Fastify (third-party, 50 packages) | 23939 | 0.2 ms | 1.9 ms | 89 ms | 69 ms | 87.0 MB | 4.5 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 23533 | 0.2 ms | 4.8 ms | 70 ms | 22 ms | 67.5 MB | 4.6 MB |
| JavaScript | Deno | 22565 | 0.3 ms | 1.0 ms | 69 ms | 27 ms | 88.4 MB | 4.5 MB |
| TypeScript | Deno | 22220 | 0.3 ms | 1.1 ms | 69 ms | 27 ms | 87.9 MB | 4.5 MB |
| JavaScript | Fastify (third-party, 50 packages) | 20874 | 0.3 ms | 1.5 ms | 89 ms | 69 ms | 109.4 MB | 4.5 MB |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | 20355 | 0.4 ms | 0.9 ms | 98 ms | 16 ms | 95.9 MB | 4.6 MB |
| TypeScript | Node.js (type stripping) | 20283 | 0.3 ms | 1.1 ms | 85 ms | 54 ms | 110.9 MB | 4.5 MB |
| JavaScript | Node.js | 20053 | 0.3 ms | 1.2 ms | 79 ms | 37 ms | 94.3 MB | 4.5 MB |
| TypeScript | Fastify (third-party, 50 packages) | 19339 | 0.3 ms | 1.5 ms | 92 ms | 74 ms | 109.6 MB | 4.5 MB |
| TypeScript | Fastify (third-party, 50 packages) | 18707 | 0.3 ms | 1.4 ms | 107 ms | 97 ms | 121.7 MB | 4.5 MB |
| Swift | Vapor (third-party, 29 packages) | 18477 | 0.4 ms | 1.0 ms | 158 ms | 11 ms | 32.4 MB | 4.5 MB |
| TypeScript | Express (third-party, 65 packages) | 18461 | 0.4 ms | 1.3 ms | 94 ms | 53 ms | 104.5 MB | 4.6 MB |
| JavaScript | Fastify (third-party, 50 packages) | 18205 | 0.3 ms | 1.5 ms | 104 ms | 75 ms | 107.3 MB | 4.5 MB |
| JavaScript | Express (third-party, 65 packages) | 18123 | 0.4 ms | 1.3 ms | 93 ms | 53 ms | 104.2 MB | 4.6 MB |
| TypeScript | Express (third-party, 65 packages) | 17114 | 0.4 ms | 1.3 ms | 105 ms | 70 ms | 112.1 MB | 4.6 MB |
| JavaScript | Express (third-party, 65 packages) | 16732 | 0.4 ms | 1.5 ms | 98 ms | 58 ms | 96.8 MB | 4.6 MB |
| Swift | Hummingbird (third-party, 24 packages) | 15457 | 0.5 ms | 1.2 ms | 178 ms | 11 ms | 30.2 MB | 4.4 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 14970 | 0.4 ms | 2.8 ms | 278 ms | 33 ms | 233.0 MB | 4.4 MB |
| Java | OpenJDK HotSpot | 14843 | 0.4 ms | 3.0 ms | 269 ms | 32 ms | 211.2 MB | 4.4 MB |
| R | Rscript | 10104 | 0.7 ms | 2.2 ms | 124 ms | 79 ms | 75.8 MB | 4.4 MB |
| Java | Spring Boot (third-party, 39 packages) | 6166 | 0.9 ms | 7.3 ms | 1.37 s | 1.07 s | 250.1 MB | 4.5 MB |
| Kotlin | Spring Boot (third-party, 40 packages) | 5855 | 0.9 ms | 6.9 ms | 1.42 s | 1.05 s | 240.9 MB | 4.5 MB |
| Java | Quarkus (third-party, 103 packages) | 5847 | 0.9 ms | 6.7 ms | 1.01 s | 462 ms | 185.4 MB | 4.4 MB |
| Python | FastAPI + uvicorn (third-party, 17 packages) | 5255 | 1.5 ms | 1.9 ms | 243 ms | 174 ms | 45.6 MB | 4.6 MB |
| Python | CPython | 3912 | 0.4 ms | 0.7 ms | 75 ms | 27 ms | 19.2 MB | 4.7 MB |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | 3689 | 1.5 ms | 9.7 ms | 1.04 s | 168 ms | 327.3 MB | 4.4 MB |
| Perl | Dancer2 (third-party, 2 packages) | 3303 | 2.4 ms | 3.6 ms | 374 ms | 168 ms | 41.3 MB | 4.6 MB |
| Python | Django on waitress (third-party, 5 packages) | 3275 | 2.4 ms | 3.4 ms | 415 ms | 100 ms | 38.6 MB | 4.6 MB |
| Perl | Mojolicious (third-party, 1 package) | 3239 | 2.5 ms | 4.5 ms | 338 ms | 111 ms | 44.3 MB | 4.6 MB |
| Python | Flask on waitress (third-party, 8 packages) | 3119 | 2.5 ms | 3.6 ms | 411 ms | 80 ms | 31.0 MB | 4.6 MB |
| PHP | Symfony (third-party, 25 packages) | 3013 | 2.6 ms | 3.9 ms | 375 ms | 21 ms | 26.8 MB | 4.9 MB |
| R | plumber (third-party, 20 packages) | 1512 | 5.1 ms | 8.1 ms | 838 ms | 270 ms | 119.5 MB | 4.5 MB |
| PHP | Laravel (third-party, 75 packages) | 684 | 12 ms | 13 ms | 1.51 s | 69 ms | 44.0 MB | 4.9 MB |

### `json` — JSON parse, query and serialize

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| x86-64 Assembly | NASM elf64 + gcc link | 69 ms | 69 ms | 28.6 MB | — | — | 312 ms | 27 KB |
| C | Clang -O2 | 72 ms | 79 ms | 90.7 MB | — | — | 193 ms | 22 KB |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | 77 ms | 84 ms | 62.3 MB | — | — | 295 ms | 635 KB |
| C | GCC -O2 | 90 ms | 90 ms | 90.4 MB | — | — | 569 ms | 21 KB |
| Fortran | GNU Fortran -O2 | 102 ms | 112 ms | 96.0 MB | — | — | 528 ms | 38 KB |
| TypeScript | Bun | 115 ms | 169 ms | 169.1 MB | — | — | — | 3 KB |
| JavaScript | Bun | 120 ms | 172 ms | 164.9 MB | — | — | — | 2 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 135 ms | 145 ms | 116.5 MB | — | — | 1.34 s | 1.8 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 135 ms | 145 ms | 116.4 MB | — | — | 1.25 s | 1.8 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 164 ms | 179 ms | 226.5 MB | — | — | 548 ms | 567 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 167 ms | 180 ms | 226.4 MB | — | — | 2.32 s | 380 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 167 ms | 187 ms | 78.0 MB | — | — | 165 ms | 2.5 MB |
| Go | Go (gc) go build | 167 ms | 186 ms | 78.1 MB | — | — | 237 ms | 3.8 MB |
| JavaScript | Node.js | 177 ms | 217 ms | 189.0 MB | — | — | — | 2 KB |
| C | cJSON + PCRE2 (third-party, 2 packages) | 179 ms | 195 ms | 214.3 MB | — | — | 506 ms | 41 KB |
| C++ | g++ -O2 | 197 ms | 215 ms | 201.6 MB | — | — | 1.33 s | 60 KB |
| JavaScript | Deno | 205 ms | 262 ms | 182.2 MB | — | — | — | 2 KB |
| TypeScript | Node.js (type stripping) | 206 ms | 257 ms | 203.5 MB | — | — | — | 3 KB |
| TypeScript | Deno | 212 ms | 271 ms | 182.3 MB | — | — | — | 3 KB |
| C++ | clang++ -O2 | 251 ms | 251 ms | 201.5 MB | — | — | 1.01 s | 54 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 277 ms | 301 ms | 152.9 MB | — | — | 233 ms | 41 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 279 ms | 302 ms | 152.3 MB | — | — | 188 ms | 41 KB |
| PHP | PHP (Zend VM, no JIT) | 310 ms | 310 ms | 250.2 MB | — | — | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 314 ms | 314 ms | 253.0 MB | — | — | — | 2 KB |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | 318 ms | 347 ms | 187.8 MB | — | — | 2.80 s | 221 KB |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 374 ms | 373 ms | 131.4 MB | — | — | — | 2 KB |
| Swift | swiftc -O -static-stdlib | 379 ms | 409 ms | 126.1 MB | — | — | 1.26 s | 67.8 MB |
| Java | OpenJDK HotSpot | 401 ms | 987 ms | 486.1 MB | — | — | 419 ms | 14 KB |
| Java | Jackson + Commons CSV (third-party, 6 packages) | 414 ms | 1.02 s | 274.5 MB | — | — | 1.16 s | 3.3 MB |
| Swift | swiftc -O | 424 ms | 459 ms | 132.3 MB | — | — | 1.08 s | 110 KB |
| Python | CPython | 431 ms | 431 ms | 238.0 MB | — | — | — | 2 KB |
| Common Lisp | SBCL executable image | 512 ms | 512 ms | 459.4 MB | — | — | 737 ms | 38.3 MB |
| Common Lisp | SBCL --script | 557 ms | 555 ms | 474.3 MB | — | — | — | 12 KB |
| Haskell | aeson + cassava + regex-tdfa (third-party, 55 packages) | 571 ms | 568 ms | 449.1 MB | — | — | 640 ms | 38.2 MB |
| Haskell | GHC -O2 | 600 ms | 598 ms | 461.0 MB | — | — | 1.64 s | 18.6 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 622 ms | 1.39 s | 549.5 MB | — | — | 3.63 s | 5.7 MB |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | 633 ms | 690 ms | 263.0 MB | — | — | 623 ms | 213 KB |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | 749 ms | 1.60 s | 605.6 MB | — | — | 4.55 s | 6.4 MB |
| Lua | Lua (PUC-Rio) | 1.68 s | 1.68 s | 144.6 MB | — | — | — | 8 KB |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 1.69 s | 1.69 s | 681.4 MB | — | — | 1.02 s | 45.0 MB |
| Perl | perl | 2.08 s | 2.08 s | 203.2 MB | — | — | — | 5 KB |
| R | Rscript | 7.62 s | 7.61 s | 1.1 GB | — | — | — | 10 KB |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 12.9 s | 12.9 s | 409.1 MB | — | — | — | 2 KB |

### `csv` — CSV parse and group-by

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 49 ms | 54 ms | 33.8 MB | — | — | 344 ms | 17 KB |
| C | GCC -O2 | 53 ms | 53 ms | 33.5 MB | — | — | 728 ms | 16 KB |
| Fortran | GNU Fortran -O2 | 55 ms | 60 ms | 34.5 MB | — | — | 316 ms | 26 KB |
| x86-64 Assembly | NASM elf64 + gcc link | 70 ms | 70 ms | 33.5 MB | — | — | 311 ms | 20 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 78 ms | 88 ms | 7.2 MB | — | — | 160 ms | 1.5 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 78 ms | 85 ms | 33.8 MB | — | — | 2.28 s | 328 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 79 ms | 86 ms | 33.8 MB | — | — | 546 ms | 508 KB |
| Go | Go (gc) go build | 80 ms | 90 ms | 7.3 MB | — | — | 203 ms | 2.4 MB |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | 85 ms | 92 ms | 2.2 MB | — | — | 94 ms | 537 KB |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | 85 ms | 93 ms | 54.9 MB | — | — | 3.58 s | 184 KB |
| C++ | g++ -O2 | 94 ms | 103 ms | 63.4 MB | — | — | 742 ms | 33 KB |
| C++ | clang++ -O2 | 135 ms | 135 ms | 63.4 MB | — | — | 777 ms | 31 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 137 ms | 146 ms | 155.8 MB | — | — | 1.30 s | 1.5 MB |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | 139 ms | 151 ms | 55.0 MB | — | — | 169 ms | 337 KB |
| C# | CsvHelper (third-party, 1 package) | 146 ms | 159 ms | 54.1 MB | — | — | 220 ms | 337 KB |
| Haskell | GHC -O2 | 181 ms | 178 ms | 46.6 MB | — | — | 1.32 s | 13.8 MB |
| JavaScript | Bun | 187 ms | 221 ms | 137.0 MB | — | — | — | 4 KB |
| TypeScript | Bun | 189 ms | 228 ms | 132.9 MB | — | — | — | 4 KB |
| Objective-C | clang -O2 + GNUstep Base | 190 ms | 207 ms | 49.3 MB | — | — | 279 ms | 59 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 196 ms | 212 ms | 180.1 MB | — | — | 181 ms | 41 KB |
| JavaScript | Node.js | 239 ms | 271 ms | 141.6 MB | — | — | — | 4 KB |
| JavaScript | Deno | 251 ms | 283 ms | 198.0 MB | — | — | — | 4 KB |
| TypeScript | Deno | 259 ms | 292 ms | 198.1 MB | — | — | — | 4 KB |
| TypeScript | Node.js (type stripping) | 264 ms | 308 ms | 173.6 MB | — | — | — | 4 KB |
| Swift | swiftc -O -static-stdlib | 280 ms | 305 ms | 74.0 MB | — | — | 1.63 s | 67.8 MB |
| Swift | swiftc -O | 318 ms | 346 ms | 80.0 MB | — | — | 1.02 s | 69 KB |
| Java | Jackson + Commons CSV (third-party, 6 packages) | 360 ms | 604 ms | 285.4 MB | — | — | 1.07 s | 3.3 MB |
| Java | OpenJDK HotSpot | 362 ms | 599 ms | 521.6 MB | — | — | 325 ms | 7 KB |
| Common Lisp | SBCL executable image | 380 ms | 380 ms | 318.4 MB | — | — | 715 ms | 38.2 MB |
| Kotlin | kotlin-csv (third-party, 5 packages) | 382 ms | 658 ms | 330.8 MB | — | — | 4.29 s | 7.4 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 399 ms | 689 ms | 488.6 MB | — | — | 3.03 s | 5.7 MB |
| Common Lisp | SBCL --script | 406 ms | 406 ms | 332.3 MB | — | — | — | 6 KB |
| Python | CPython | 449 ms | 449 ms | 11.8 MB | — | — | — | 2 KB |
| Perl | Text::CSV_XS (third-party, 1 package) | 454 ms | 454 ms | 8.4 MB | — | — | — | 2 KB |
| Haskell | aeson + cassava + regex-tdfa (third-party, 55 packages) | 471 ms | 465 ms | 17.0 MB | — | — | 850 ms | 29.0 MB |
| Python | pandas (third-party, 4 packages) | 553 ms | 796 ms | 160.0 MB | — | — | 18 ms | 136.6 MB |
| JavaScript | csv-parse (third-party, 1 package) | 619 ms | 780 ms | 82.1 MB | — | — | 649 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 631 ms | 764 ms | 61.3 MB | — | — | 566 ms | 1.5 MB |
| JavaScript | csv-parse (third-party, 1 package) | 636 ms | 766 ms | 60.8 MB | — | — | 614 ms | 1.5 MB |
| JavaScript | csv-parse (third-party, 1 package) | 645 ms | 780 ms | 70.5 MB | — | — | 344 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 669 ms | 785 ms | 82.7 MB | — | — | 327 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 729 ms | 884 ms | 88.9 MB | — | — | 259 ms | 1.5 MB |
| R | Rscript | 900 ms | 901 ms | 149.0 MB | — | — | — | 2 KB |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 911 ms | 907 ms | 215.1 MB | — | — | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 917 ms | 916 ms | 22.1 MB | — | — | — | 2 KB |
| PHP | PHP (Zend VM, no JIT) | 937 ms | 937 ms | 18.7 MB | — | — | — | 2 KB |
| Lua | Lua (PUC-Rio) | 1.10 s | 1.10 s | 74.7 MB | — | — | — | 3 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.31 s | 1.42 s | 23.1 MB | — | — | 1.44 s | 2.0 MB |
| PHP | league/csv (third-party, 1 package) | 1.31 s | 1.31 s | 19.3 MB | — | — | 2.96 s | 538 KB |
| Perl | perl | 1.46 s | 1.46 s | 37.7 MB | — | — | — | 3 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.71 s | 1.98 s | 56.8 MB | — | — | 177 ms | 40 KB |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 1.81 s | 1.81 s | 34.1 MB | — | — | — | 2 KB |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 5.68 s | 5.67 s | 89.9 MB | — | — | 1.25 s | 64.8 MB |

### `fswalk` — Directory tree walk

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 8.0 ms | 8.7 ms | 1.8 MB | — | — | 215 ms | 13 KB |
| C | GCC -O2 | 8.5 ms | 8.4 ms | 1.6 MB | — | — | 318 ms | 17 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 9.1 ms | 9.9 ms | 1.9 MB | — | — | 1.78 s | 327 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 9.4 ms | 10 ms | 2.0 MB | — | — | 401 ms | 507 KB |
| x86-64 Assembly | NASM elf64 + gcc link | 12 ms | 12 ms | 1.6 MB | — | — | 308 ms | 20 KB |
| Fortran | GNU Fortran -O2 | 16 ms | 18 ms | 2.5 MB | — | — | 965 ms | 37 KB |
| C++ | clang++ -O2 | 17 ms | 18 ms | 3.9 MB | — | — | 911 ms | 39 KB |
| C++ | g++ -O2 | 17 ms | 18 ms | 3.9 MB | — | — | 1.07 s | 46 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 17 ms | 18 ms | 9.2 MB | — | — | 1.38 s | 1.5 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 18 ms | 19 ms | 9.3 MB | — | — | 1.21 s | 1.5 MB |
| Go | Go (gc) go build | 20 ms | 22 ms | 6.5 MB | — | — | 206 ms | 2.5 MB |
| Perl | perl | 21 ms | 21 ms | 5.8 MB | — | — | — | 3 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 21 ms | 23 ms | 6.6 MB | — | — | 210 ms | 1.6 MB |
| TypeScript | Bun | 22 ms | 25 ms | 43.7 MB | — | — | — | 3 KB |
| JavaScript | Bun | 23 ms | 27 ms | 43.8 MB | — | — | — | 3 KB |
| PHP | PHP (Zend VM, no JIT) | 24 ms | 24 ms | 19.0 MB | — | — | — | 3 KB |
| PHP | PHP + OPcache tracing JIT | 25 ms | 25 ms | 22.4 MB | — | — | — | 3 KB |
| Python | CPython | 33 ms | 33 ms | 10.2 MB | — | — | — | 2 KB |
| JavaScript | Node.js | 41 ms | 54 ms | 58.8 MB | — | — | — | 3 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 49 ms | 53 ms | 42.4 MB | — | — | 197 ms | 41 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 49 ms | 53 ms | 39.4 MB | — | — | 287 ms | 40 KB |
| Haskell | GHC -O2 | 51 ms | 46 ms | 13.1 MB | — | — | 1.22 s | 14.1 MB |
| Objective-C | clang -O2 + GNUstep Base | 61 ms | 67 ms | 37.1 MB | — | — | 183 ms | 60 KB |
| Java | OpenJDK HotSpot | 64 ms | 163 ms | 61.9 MB | — | — | 317 ms | 8 KB |
| TypeScript | Node.js (type stripping) | 68 ms | 87 ms | 77.7 MB | — | — | — | 3 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 87 ms | 193 ms | 69.7 MB | — | — | 2.97 s | 5.7 MB |
| JavaScript | Deno | 89 ms | 108 ms | 52.8 MB | — | — | — | 3 KB |
| TypeScript | Deno | 90 ms | 109 ms | 52.4 MB | — | — | — | 3 KB |
| Common Lisp | SBCL executable image | 93 ms | 93 ms | 72.1 MB | — | — | 693 ms | 38.2 MB |
| Swift | swiftc -O -static-stdlib | 95 ms | 103 ms | 13.1 MB | — | — | 1.04 s | 67.8 MB |
| Swift | swiftc -O | 98 ms | 107 ms | 19.2 MB | — | — | 783 ms | 45 KB |
| Common Lisp | SBCL --script | 106 ms | 105 ms | 82.1 MB | — | — | — | 4 KB |
| R | Rscript | 207 ms | 206 ms | 115.0 MB | — | — | — | 2 KB |

### `gunzip` — gzip decompression

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 79 ms | 86 ms | 4.0 MB | — | — | 1.13 s | 1.6 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 90 ms | 98 ms | 3.9 MB | — | — | 1.09 s | 1.6 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 91 ms | 99 ms | 24.9 MB | — | — | 207 ms | 39 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 108 ms | 118 ms | 30.0 MB | — | — | 200 ms | 39 KB |
| Perl | perl | 119 ms | 119 ms | 29.1 MB | — | — | — | 2 KB |
| JavaScript | Bun | 122 ms | 136 ms | 126.5 MB | — | — | — | 2 KB |
| TypeScript | Bun | 124 ms | 137 ms | 126.4 MB | — | — | — | 2 KB |
| JavaScript | Node.js | 142 ms | 163 ms | 143.5 MB | — | — | — | 2 KB |
| Java | OpenJDK HotSpot | 147 ms | 176 ms | 81.6 MB | — | — | 275 ms | 3 KB |
| x86-64 Assembly | NASM elf64 + gcc link | 152 ms | 152 ms | 53.6 MB | — | — | 317 ms | 20 KB |
| C | Clang -O2 | 153 ms | 167 ms | 53.6 MB | — | — | 240 ms | 22 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 159 ms | 174 ms | 2.7 MB | — | — | 197 ms | 1.6 MB |
| Go | Go (gc) go build | 161 ms | 176 ms | 2.7 MB | — | — | 177 ms | 2.5 MB |
| TypeScript | Node.js (type stripping) | 162 ms | 190 ms | 157.9 MB | — | — | — | 2 KB |
| C | GCC -O2 | 162 ms | 162 ms | 53.4 MB | — | — | 375 ms | 21 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 163 ms | 182 ms | 81.0 MB | — | — | 2.84 s | 5.7 MB |
| JavaScript | Deno | 168 ms | 190 ms | 136.1 MB | — | — | — | 2 KB |
| TypeScript | Deno | 170 ms | 192 ms | 136.2 MB | — | — | — | 2 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 178 ms | 193 ms | 54.0 MB | — | — | 621 ms | 474 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 191 ms | 191 ms | 53.9 MB | — | — | 1.71 s | 311 KB |
| Objective-C | clang -O2 + GNUstep Base | 194 ms | 210 ms | 67.9 MB | — | — | 443 ms | 58 KB |
| C++ | g++ -O2 | 195 ms | 213 ms | 55.4 MB | — | — | 668 ms | 39 KB |
| Swift | swiftc -O -static-stdlib | 219 ms | 237 ms | 63.5 MB | — | — | 1.72 s | 67.8 MB |
| Fortran | GNU Fortran -O2 | 219 ms | 239 ms | 54.7 MB | — | — | 316 ms | 21 KB |
| Swift | swiftc -O | 225 ms | 245 ms | 69.7 MB | — | — | 1.17 s | 56 KB |
| C++ | clang++ -O2 | 232 ms | 253 ms | 55.4 MB | — | — | 531 ms | 32 KB |
| Haskell | GHC -O2 | 292 ms | 286 ms | 65.4 MB | — | — | 1.99 s | 13.0 MB |
| R | Rscript | 340 ms | 339 ms | 245.5 MB | — | — | — | 2 KB |
| Common Lisp | SBCL executable image | 387 ms | 387 ms | 95.0 MB | — | — | 722 ms | 38.3 MB |
| Common Lisp | SBCL --script | 431 ms | 430 ms | 117.4 MB | — | — | — | 13 KB |
| PHP | PHP + OPcache tracing JIT | 885 ms | 885 ms | 47.4 MB | — | — | — | 3 KB |
| PHP | PHP (Zend VM, no JIT) | 1.07 s | 1.07 s | 43.9 MB | — | — | — | 3 KB |
| Python | CPython | 1.85 s | 1.85 s | 36.8 MB | — | — | — | 2 KB |
| Lua | Lua (PUC-Rio) | 2.95 s | 2.95 s | 102.8 MB | — | — | — | 8 KB |

### `ui-window` — GUI window start-up

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| x86-64 Assembly | NASM elf64 + gcc link | 2.0 ms | 0.8 ms | 2.4 MB | — | — | 321 ms | 17 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 2.0 ms | 0.8 ms | 3.0 MB | — | — | 409 ms | 457 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 2.1 ms | 0.8 ms | 2.8 MB | — | — | 1.94 s | 297 KB |
| C | Clang -O2 | 2.1 ms | 0.8 ms | 2.8 MB | — | — | 178 ms | 13 KB |
| C | GCC -O2 | 2.5 ms | 0.8 ms | 2.5 MB | — | — | 421 ms | 17 KB |
| Fortran | GNU Fortran -O2 | 2.5 ms | 0.9 ms | 3.6 MB | — | — | 314 ms | 32 KB |
| C++ | clang++ -O2 | 2.6 ms | 1.1 ms | 4.6 MB | — | — | 772 ms | 18 KB |
| C++ | g++ -O2 | 2.9 ms | 1.3 ms | 4.6 MB | — | — | 998 ms | 26 KB |
| Swift | swiftc -O -static-stdlib | 3.1 ms | 1.7 ms | 10.8 MB | — | — | 1.09 s | 67.7 MB |
| Common Lisp | SBCL executable image | 3.7 ms | 2.2 ms | 19.0 MB | — | — | 694 ms | 38.3 MB |
| Swift | swiftc -O | 4.6 ms | 3.8 ms | 17.3 MB | — | — | 709 ms | 32 KB |
| PHP | PHP (Zend VM, no JIT) | 8.7 ms | 7.2 ms | 19.6 MB | — | — | — | 22 KB |
| TypeScript | Bun | 8.7 ms | 6.7 ms | 29.7 MB | — | — | — | 19 KB |
| JavaScript | Bun | 8.9 ms | 6.4 ms | 29.7 MB | — | — | — | 17 KB |
| PHP | PHP + OPcache tracing JIT | 11 ms | 9.0 ms | 22.8 MB | — | — | — | 22 KB |
| C++ | Qt Widgets (third-party, 2 packages) | 14 ms | 15 ms | 31.1 MB | — | — | 1.78 s | 25 KB |
| Haskell | GHC -O2 | 21 ms | 2.0 ms | 7.2 MB | — | — | 889 ms | 8.6 MB |
| Common Lisp | SBCL --script | 23 ms | 21 ms | 39.3 MB | — | — | — | 21 KB |
| TypeScript | Deno | 34 ms | 30 ms | 45.8 MB | — | — | — | 19 KB |
| C++ | wxWidgets (third-party, 1 package) | 37 ms | 41 ms | 43.4 MB | — | — | 1.95 s | 9.5 MB |
| JavaScript | Node.js | 52 ms | 24 ms | 50.0 MB | — | — | — | 17 KB |
| Objective-C | clang -O2 + GNUstep Base | 55 ms | 56 ms | 53.5 MB | — | — | 453 ms | 156 KB |
| TypeScript | Node.js (type stripping) | 57 ms | 82 ms | 82.3 MB | — | — | — | 19 KB |
| JavaScript | Deno | 57 ms | 28 ms | 45.9 MB | — | — | — | 17 KB |
| Python | CPython | 57 ms | 43 ms | 22.6 MB | — | — | — | 1 KB |
| Python | CPython + ctypes (OS GUI API) | 62 ms | 23 ms | 15.0 MB | — | — | — | 19 KB |
| Python | PySide6 (third-party, 2 packages) | 82 ms | 81 ms | 57.4 MB | — | — | 18 ms | 240.6 MB |
| Java | AWT, OpenJDK HotSpot | 113 ms | 186 ms | 68.9 MB | — | — | 325 ms | 4 KB |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 118 ms | 197 ms | 69.8 MB | — | — | 2.91 s | 5.7 MB |
| C | GTK 4 (third-party, 1 package) | 121 ms | 140 ms | 194.5 MB | — | — | 831 ms | 17 KB |
| Go | Fyne (third-party, 26 packages) | 133 ms | 103 ms | 158.9 MB | — | — | 3.66 s | 31.6 MB |
| Java | OpenJDK HotSpot | 144 ms | 250 ms | 75.9 MB | — | — | 298 ms | 4 KB |
| R | Rscript | 145 ms | 135 ms | 80.8 MB | — | — | — | 2 KB |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 147 ms | 162 ms | 195.4 MB | — | — | 398 ms | 37 KB |
| Haskell | GTK 4 via gi-gtk4 (third-party, 69 packages) | 152 ms | 149 ms | 206.7 MB | — | — | 947 ms | 86.4 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 163 ms | 269 ms | 76.6 MB | — | — | 2.79 s | 5.7 MB |
| JavaScript | Electron (third-party, 13 packages) | 163 ms | 126 ms | 153.9 MB | — | — | 1.10 s | 287.9 MB |
| Perl | Prima (third-party, 1 package) | 165 ms | 63 ms | 32.7 MB | — | — | — | 1 KB |
| TypeScript | Electron (third-party, 13 packages) | 187 ms | 156 ms | 168.2 MB | — | — | 1.15 s | 287.9 MB |
| Common Lisp | McCLIM (third-party, 45 packages) | 197 ms | 197 ms | 150.4 MB | — | — | 3.42 s | 107.6 MB |
| Java | SWT (third-party, 1 package) | 222 ms | 460 ms | 113.9 MB | — | — | 1.15 s | 2.4 MB |
| Rust | eframe/egui (third-party, 281 packages) | 378 ms | 84 ms | 149.3 MB | — | — | 862 ms | 27.7 MB |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 421 ms | 837 ms | 215.0 MB | — | — | 1.12 s | 8.5 MB |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 434 ms | 504 ms | 161.3 MB | — | — | 348 ms | 561.2 MB |
| Rust | iced (third-party, 246 packages) | 446 ms | 113 ms | 149.2 MB | — | — | 810 ms | 22.2 MB |
| C# | Avalonia (third-party, 25 packages) | 452 ms | 517 ms | 161.4 MB | — | — | 656 ms | 561.2 MB |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 619 ms | 1.11 s | 224.3 MB | — | — | 3.84 s | 34.4 MB |

### `ui-list` — GUI list with 100,000 items

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C++ | Qt Widgets (third-party, 2 packages) | 26 ms | 28 ms | 47.5 MB | — | — | 1.73 s | 34 KB |
| C++ | wxWidgets (third-party, 1 package) | 63 ms | 68 ms | 64.3 MB | — | — | 1.96 s | 9.6 MB |
| Objective-C | clang -O2 + GNUstep Base | 107 ms | 108 ms | 65.3 MB | — | — | 311 ms | 167 KB |
| Python | CPython | 121 ms | 115 ms | 46.0 MB | — | — | — | 1 KB |
| Python | PySide6 (third-party, 2 packages) | 129 ms | 128 ms | 95.1 MB | — | — | 18 ms | 240.6 MB |
| Go | Fyne (third-party, 26 packages) | 131 ms | 116 ms | 163.1 MB | — | — | 2.61 s | 31.6 MB |
| Haskell | GTK 4 via gi-gtk4 (third-party, 69 packages) | 193 ms | 200 ms | 259.0 MB | — | — | 603 ms | 87.7 MB |
| C | GTK 4 (third-party, 1 package) | 210 ms | 183 ms | 209.2 MB | — | — | 545 ms | 22 KB |
| Java | AWT, OpenJDK HotSpot | 210 ms | 373 ms | 86.1 MB | — | — | 344 ms | 5 KB |
| Java | OpenJDK HotSpot | 211 ms | 400 ms | 92.4 MB | — | — | 326 ms | 5 KB |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 218 ms | 201 ms | 211.4 MB | — | — | 463 ms | 39 KB |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 219 ms | 390 ms | 87.5 MB | — | — | 2.94 s | 5.7 MB |
| Perl | Prima (third-party, 1 package) | 225 ms | 119 ms | 55.0 MB | — | — | — | 2 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 237 ms | 437 ms | 104.7 MB | — | — | 2.91 s | 5.7 MB |
| Java | SWT (third-party, 1 package) | 344 ms | 625 ms | 134.6 MB | — | — | 1.16 s | 2.4 MB |
| Rust | eframe/egui (third-party, 281 packages) | 368 ms | 99 ms | 161.7 MB | — | — | 369 ms | 27.7 MB |
| Common Lisp | McCLIM (third-party, 45 packages) | 414 ms | 416 ms | 191.3 MB | — | — | 3.21 s | 107.6 MB |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 534 ms | 1.12 s | 244.7 MB | — | — | 1.16 s | 8.5 MB |
| C# | Avalonia (third-party, 25 packages) | 544 ms | 626 ms | 177.2 MB | — | — | 325 ms | 561.2 MB |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 554 ms | 630 ms | 177.3 MB | — | — | 304 ms | 561.2 MB |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 766 ms | 1.47 s | 252.4 MB | — | — | 3.95 s | 34.4 MB |
| R | Rscript | 794 ms | 767 ms | 251.3 MB | — | — | — | 2 KB |
| JavaScript | Electron (third-party, 13 packages) | 1.16 s | 166 ms | 187.5 MB | — | — | 1.14 s | 287.9 MB |
| TypeScript | Electron (third-party, 13 packages) | 1.32 s | 193 ms | 200.8 MB | — | — | 1.28 s | 287.9 MB |
| Rust | iced (third-party, 246 packages) | 1.50 s | 1.41 s | 1.1 GB | — | — | 358 ms | 22.3 MB |

### `biz-desktop` — Customer records desktop app

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C++ | Qt Widgets (third-party, 2 packages) | 30 ms | 29 ms | 47.5 MB | — | — | 2.96 s | 118 KB |
| C++ | wxWidgets (third-party, 1 package) | 56 ms | 60 ms | 59.4 MB | — | — | 2.73 s | 9.9 MB |
| Objective-C | clang -O2 + GNUstep Base | 95 ms | 95 ms | 66.6 MB | — | — | 478 ms | 210 KB |
| Python | CPython | 124 ms | 83 ms | 39.8 MB | — | — | — | 9 KB |
| Python | requests + tkinter (third-party, 5 packages) | 127 ms | 116 ms | 48.1 MB | — | — | 17 ms | 2.9 MB |
| Python | PySide6 (third-party, 2 packages) | 142 ms | 141 ms | 77.3 MB | — | — | 17 ms | 240.6 MB |
| C | GTK 4 (third-party, 1 package) | 154 ms | 179 ms | 208.1 MB | — | — | 609 ms | 45 KB |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 165 ms | 183 ms | 209.7 MB | — | — | 1.06 s | 91 KB |
| Go | Fyne (third-party, 26 packages) | 182 ms | 151 ms | 181.4 MB | — | — | 2.50 s | 31.9 MB |
| JavaScript | Electron (third-party, 13 packages) | 185 ms | 162 ms | 164.5 MB | — | — | 1.11 s | 287.9 MB |
| TypeScript | Electron (third-party, 13 packages) | 212 ms | 195 ms | 178.6 MB | — | — | 1.17 s | 287.9 MB |
| Haskell | GTK 4 via gi-gtk4 (third-party, 69 packages) | 234 ms | 223 ms | 250.7 MB | — | — | 1.20 s | 92.0 MB |
| Perl | libwww-perl + Prima (third-party, 19 packages) | 254 ms | 147 ms | 55.9 MB | — | — | — | 11 KB |
| Perl | Prima (third-party, 1 package) | 278 ms | 127 ms | 49.4 MB | — | — | — | 11 KB |
| Common Lisp | McCLIM (third-party, 45 packages) | 386 ms | 388 ms | 175.3 MB | — | — | 3.22 s | 107.8 MB |
| Rust | eframe/egui (third-party, 281 packages) | 440 ms | 127 ms | 157.5 MB | — | — | 358 ms | 27.9 MB |
| Rust | iced (third-party, 246 packages) | 452 ms | 168 ms | 176.5 MB | — | — | 354 ms | 22.6 MB |
| R | Rscript | 529 ms | 487 ms | 103.3 MB | — | — | — | 13 KB |
| Java | OkHttp (third-party, 4 packages) | 540 ms | 1.16 s | 137.1 MB | — | — | 1.21 s | 3.0 MB |
| Kotlin | OkHttp (third-party, 3 packages) | 567 ms | 1.07 s | 134.5 MB | — | — | 4.93 s | 7.0 MB |
| C# | Avalonia (third-party, 25 packages) | 654 ms | 774 ms | 191.1 MB | — | — | 379 ms | 561.3 MB |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 670 ms | 785 ms | 190.6 MB | — | — | 334 ms | 561.2 MB |
| Java | SWT (third-party, 1 package) | 743 ms | 945 ms | 148.8 MB | — | — | 1.37 s | 2.4 MB |
| Java | OpenJDK HotSpot | 781 ms | 1.13 s | 134.9 MB | — | — | 429 ms | 30 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 794 ms | 1.11 s | 142.7 MB | — | — | 4.07 s | 5.7 MB |
| Java | AWT, OpenJDK HotSpot | 826 ms | 1.23 s | 144.5 MB | — | — | 523 ms | 29 KB |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 836 ms | 1.19 s | 147.6 MB | — | — | 4.45 s | 5.7 MB |
| R | httr2 + tcltk (third-party, 13 packages) | 883 ms | 813 ms | 121.0 MB | — | — | — | 13 KB |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 1.16 s | 1.92 s | 326.5 MB | — | — | 1.32 s | 8.5 MB |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 1.54 s | 2.66 s | 336.5 MB | — | — | 5.29 s | 34.4 MB |

### `biz-web` — Customer records web app

| Language | Variant | req/s | p50 | p99 | CPU / 1k req | ready | peak mem | bytes on wire |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 53198 | 0.1 ms | 0.8 ms | 13 ms | 5.6 ms | 3.6 MB | 38.3 MB |
| C | GNU libmicrohttpd (third-party, 1 package) | 51141 | 0.1 ms | 0.7 ms | 16 ms | 5.5 ms | 3.6 MB | 38.6 MB |
| Fortran | GNU Fortran -O2 | 46292 | 0.1 ms | 0.8 ms | 18 ms | 5.6 ms | 4.9 MB | 38.2 MB |
| C | GCC -O2 | 45162 | 0.1 ms | 0.9 ms | 14 ms | 5.7 ms | 3.4 MB | 38.2 MB |
| C++ | cpp-httplib (third-party, 1 package) | 42268 | 0.1 ms | 0.7 ms | 34 ms | 5.5 ms | 9.0 MB | 38.3 MB |
| PHP | PHP + OPcache tracing JIT | 41331 | 0.2 ms | 0.8 ms | 22 ms | 11 ms | 25.4 MB | 38.1 MB |
| x86-64 Assembly | NASM elf64 + gcc link | 37655 | 0.1 ms | 0.9 ms | 13 ms | 5.9 ms | 3.4 MB | 38.3 MB |
| PHP | PHP (Zend VM, no JIT) | 36484 | 0.2 ms | 0.8 ms | 25 ms | 11 ms | 22.1 MB | 38.1 MB |
| Rust | axum + tokio (third-party, 55 packages) | 34358 | 0.2 ms | 0.8 ms | 40 ms | 5.6 ms | 6.1 MB | 38.5 MB |
| Rust | actix-web (third-party, 105 packages) | 33248 | 0.2 ms | 0.9 ms | 38 ms | 5.9 ms | 6.5 MB | 38.5 MB |
| C++ | clang++ -O2 | 32458 | 0.2 ms | 0.8 ms | 29 ms | 5.6 ms | 8.1 MB | 38.2 MB |
| C++ | g++ -O2 | 31838 | 0.2 ms | 0.8 ms | 30 ms | 5.7 ms | 8.0 MB | 38.2 MB |
| C++ | Drogon (third-party, 4 packages) | 30576 | 0.2 ms | 1.1 ms | 40 ms | 6.0 ms | 19.3 MB | 38.8 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 27451 | 0.2 ms | 1.0 ms | 40 ms | 5.5 ms | 5.9 MB | 38.3 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 27003 | 0.2 ms | 1.0 ms | 46 ms | 5.6 ms | 5.7 MB | 38.2 MB |
| Haskell | GHC -O2 | 26714 | 0.3 ms | 0.9 ms | 37 ms | 22 ms | 38.7 MB | 38.2 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 25826 | 0.2 ms | 1.2 ms | 66 ms | 11 ms | 37.2 MB | 45.0 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 25710 | 0.2 ms | 1.2 ms | 69 ms | 11 ms | 38.6 MB | 45.0 MB |
| JavaScript | Bun | 22723 | 0.3 ms | 1.6 ms | 73 ms | 16 ms | 90.2 MB | 38.5 MB |
| Swift | swiftc -O -static-stdlib | 22633 | 0.3 ms | 1.0 ms | 64 ms | 11 ms | 19.3 MB | 38.2 MB |
| TypeScript | Bun | 22543 | 0.3 ms | 1.5 ms | 72 ms | 16 ms | 91.4 MB | 38.5 MB |
| Go | Gin (third-party, 19 packages) | 22168 | 0.3 ms | 1.5 ms | 108 ms | 5.6 ms | 25.4 MB | 38.8 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 21909 | 0.2 ms | 1.5 ms | 105 ms | 5.6 ms | 18.0 MB | 38.8 MB |
| Swift | swiftc -O | 21682 | 0.3 ms | 1.0 ms | 68 ms | 11 ms | 25.0 MB | 38.2 MB |
| Go | Go (gc) go build | 21420 | 0.3 ms | 1.5 ms | 108 ms | 5.6 ms | 17.8 MB | 38.8 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 20467 | 0.3 ms | 1.5 ms | 119 ms | 95 ms | 84.8 MB | 44.9 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 20191 | 0.3 ms | 1.7 ms | 120 ms | 89 ms | 82.0 MB | 45.0 MB |
| Objective-C | clang -O2 + GNUstep Base | 18603 | 0.4 ms | 1.1 ms | 65 ms | 22 ms | 28.1 MB | 38.1 MB |
| TypeScript | Fastify (third-party, 50 packages) | 17627 | 0.3 ms | 2.0 ms | 98 ms | 69 ms | 114.6 MB | 38.5 MB |
| JavaScript | Fastify (third-party, 50 packages) | 17608 | 0.3 ms | 2.0 ms | 99 ms | 74 ms | 115.5 MB | 38.5 MB |
| TypeScript | Deno | 17567 | 0.4 ms | 1.4 ms | 76 ms | 27 ms | 135.3 MB | 38.4 MB |
| JavaScript | Deno | 17465 | 0.4 ms | 1.4 ms | 77 ms | 32 ms | 135.3 MB | 38.4 MB |
| Common Lisp | SBCL executable image | 17160 | 0.4 ms | 1.2 ms | 88 ms | 11 ms | 91.0 MB | 38.1 MB |
| Common Lisp | SBCL --script | 17002 | 0.4 ms | 1.3 ms | 92 ms | 69 ms | 91.9 MB | 38.1 MB |
| Go | Echo (third-party, 1 package) | 16878 | 0.3 ms | 2.3 ms | 118 ms | 11 ms | 19.5 MB | 38.9 MB |
| JavaScript | Express (third-party, 65 packages) | 16351 | 0.4 ms | 2.0 ms | 105 ms | 42 ms | 109.1 MB | 38.4 MB |
| TypeScript | Express (third-party, 65 packages) | 15995 | 0.4 ms | 2.0 ms | 107 ms | 42 ms | 108.4 MB | 38.4 MB |
| Haskell | servant-server + Warp + lucid (third-party, 125 packages) | 15815 | 0.4 ms | 1.2 ms | 121 ms | 5.8 ms | 46.5 MB | 38.4 MB |
| TypeScript | Node.js (type stripping) | 15737 | 0.4 ms | 1.4 ms | 92 ms | 58 ms | 161.4 MB | 38.3 MB |
| JavaScript | Fastify (third-party, 50 packages) | 15083 | 0.4 ms | 1.7 ms | 95 ms | 69 ms | 165.6 MB | 38.3 MB |
| Perl | perl | 14913 | 0.5 ms | 1.0 ms | 69 ms | 32 ms | 12.6 MB | 38.0 MB |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | 14573 | 0.5 ms | 1.5 ms | 110 ms | 21 ms | 99.7 MB | 38.7 MB |
| Lua | Pegasus (third-party, 6 packages) | 14558 | 0.5 ms | 1.1 ms | 70 ms | 22 ms | 6.6 MB | 38.2 MB |
| TypeScript | Fastify (third-party, 50 packages) | 14301 | 0.5 ms | 1.9 ms | 96 ms | 74 ms | 166.2 MB | 38.3 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 14285 | 0.4 ms | 3.6 ms | 251 ms | 60 ms | 448.8 MB | 38.3 MB |
| JavaScript | Fastify (third-party, 50 packages) | 13972 | 0.5 ms | 1.7 ms | 103 ms | 85 ms | 151.6 MB | 38.4 MB |
| JavaScript | Express (third-party, 65 packages) | 13694 | 0.5 ms | 1.8 ms | 104 ms | 58 ms | 155.3 MB | 38.2 MB |
| Java | OpenJDK HotSpot | 13604 | 0.4 ms | 3.8 ms | 241 ms | 50 ms | 445.2 MB | 38.4 MB |
| JavaScript | Node.js | 13580 | 0.5 ms | 1.7 ms | 85 ms | 44 ms | 143.8 MB | 38.3 MB |
| TypeScript | Express (third-party, 65 packages) | 13284 | 0.5 ms | 1.9 ms | 108 ms | 58 ms | 152.4 MB | 38.2 MB |
| TypeScript | Fastify (third-party, 50 packages) | 12973 | 0.5 ms | 1.7 ms | 113 ms | 106 ms | 167.6 MB | 38.4 MB |
| TypeScript | Express (third-party, 65 packages) | 12282 | 0.6 ms | 1.7 ms | 117 ms | 74 ms | 159.7 MB | 38.3 MB |
| JavaScript | Express (third-party, 65 packages) | 11915 | 0.6 ms | 1.8 ms | 112 ms | 58 ms | 148.0 MB | 38.3 MB |
| Swift | Hummingbird (third-party, 24 packages) | 11180 | 0.6 ms | 1.6 ms | 229 ms | 16 ms | 33.9 MB | 38.3 MB |
| Java | Spring Boot (third-party, 39 packages) | 7109 | 0.7 ms | 6.1 ms | 835 ms | 1.19 s | 422.5 MB | 38.5 MB |
| Kotlin | Spring Boot (third-party, 40 packages) | 6987 | 0.7 ms | 6.0 ms | 834 ms | 1.15 s | 432.0 MB | 38.5 MB |
| Java | Quarkus (third-party, 103 packages) | 6122 | 0.9 ms | 6.4 ms | 715 ms | 602 ms | 408.5 MB | 38.1 MB |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | 4561 | 1.0 ms | 9.9 ms | 870 ms | 196 ms | 477.9 MB | 38.3 MB |
| Python | FastAPI + uvicorn (third-party, 17 packages) | 3834 | 2.0 ms | 2.9 ms | 286 ms | 194 ms | 50.1 MB | 38.3 MB |
| Python | CPython | 3277 | 2.4 ms | 3.0 ms | 340 ms | 32 ms | 23.4 MB | 38.6 MB |
| R | Rscript | 2506 | 2.6 ms | 8.7 ms | 425 ms | 200 ms | 90.6 MB | 37.9 MB |
| Perl | Mojolicious (third-party, 1 package) | 2470 | 3.2 ms | 5.9 ms | 421 ms | 142 ms | 47.5 MB | 38.5 MB |
| Python | Flask on waitress (third-party, 8 packages) | 2467 | 3.1 ms | 4.7 ms | 488 ms | 85 ms | 34.9 MB | 38.5 MB |
| Perl | Dancer2 (third-party, 2 packages) | 2461 | 3.1 ms | 5.0 ms | 446 ms | 175 ms | 44.8 MB | 38.2 MB |
| Python | Django on waitress (third-party, 5 packages) | 2056 | 3.7 ms | 6.5 ms | 583 ms | 106 ms | 42.9 MB | 38.5 MB |
| PHP | Symfony (third-party, 25 packages) | 1993 | 3.8 ms | 6.5 ms | 540 ms | 90 ms | 27.7 MB | 39.0 MB |
| R | plumber (third-party, 20 packages) | 939 | 7.8 ms | 18 ms | 1.23 s | 379 ms | 131.0 MB | 38.1 MB |
| PHP | Laravel (third-party, 75 packages) | 590 | 13 ms | 18 ms | 1.75 s | 304 ms | 44.6 MB | 39.0 MB |

### `photo-edit` — Photo editing GUI

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C++ | Qt Widgets (third-party, 2 packages) | 69 ms | 68 ms | 56.8 MB | — | — | 2.00 s | 38 KB |
| Objective-C | clang -O2 + GNUstep Base | 87 ms | 77 ms | 83.6 MB | — | — | 343 ms | 165 KB |
| C++ | wxWidgets (third-party, 1 package) | 110 ms | 101 ms | 75.8 MB | — | — | 2.04 s | 9.5 MB |
| C | GTK 4 (third-party, 1 package) | 165 ms | 197 ms | 223.1 MB | — | — | 499 ms | 26 KB |
| C++ | g++ -O2 | 171 ms | 56 ms | 33.5 MB | — | — | 917 ms | 32 KB |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 172 ms | 202 ms | 251.6 MB | — | — | 443 ms | 47 KB |
| C++ | clang++ -O2 | 173 ms | 44 ms | 33.4 MB | — | — | 804 ms | 28 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 175 ms | 31 ms | 34.3 MB | — | — | 2.04 s | 317 KB |
| C++ | OpenCV (third-party, 3 packages) | 181 ms | 31 ms | 67.0 MB | — | — | 1.27 s | 15.8 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 182 ms | 29 ms | 34.4 MB | — | — | 479 ms | 485 KB |
| Fortran | GNU Fortran -O2 | 183 ms | 40 ms | 56.2 MB | — | — | 510 ms | 41 KB |
| JavaScript | Deno | 183 ms | 124 ms | 87.7 MB | — | — | — | 23 KB |
| Swift | swiftc -O -static-stdlib | 184 ms | 47 ms | 55.1 MB | — | — | 1.41 s | 67.8 MB |
| TypeScript | Deno | 184 ms | 125 ms | 87.5 MB | — | — | — | 26 KB |
| C | Clang -O2 | 185 ms | 29 ms | 31.8 MB | — | — | 248 ms | 22 KB |
| C | libvips (third-party, 1 package) | 185 ms | 96 ms | 44.1 MB | — | — | 800 ms | 26 KB |
| Swift | swiftc -O | 186 ms | 51 ms | 61.4 MB | — | — | 1.32 s | 49 KB |
| Rust | image-rs (third-party, 7 packages) | 187 ms | 30 ms | 40.4 MB | — | — | 63 ms | 701 KB |
| TypeScript | Node.js (type stripping) | 188 ms | 207 ms | 116.8 MB | — | — | — | 26 KB |
| JavaScript | Bun | 189 ms | 202 ms | 106.9 MB | — | — | — | 23 KB |
| TypeScript | Bun | 191 ms | 204 ms | 106.5 MB | — | — | — | 26 KB |
| C | GCC -O2 | 197 ms | 49 ms | 31.5 MB | — | — | 401 ms | 21 KB |
| x86-64 Assembly | NASM elf64 + gcc link | 197 ms | 27 ms | 47.6 MB | — | — | 559 ms | 20 KB |
| Common Lisp | SBCL --script | 199 ms | 149 ms | 106.7 MB | — | — | — | 27 KB |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | 199 ms | 161 ms | 68.9 MB | — | — | 1.58 s | 59.0 MB |
| Common Lisp | SBCL executable image | 200 ms | 94 ms | 63.8 MB | — | — | 743 ms | 38.3 MB |
| Haskell | GHC -O2 | 202 ms | 72 ms | 41.6 MB | — | — | 1.65 s | 12.9 MB |
| Haskell | GTK 4 via gi-gtk4 (third-party, 69 packages) | 202 ms | 216 ms | 255.1 MB | — | — | 664 ms | 85.9 MB |
| JavaScript | Node.js | 221 ms | 135 ms | 91.0 MB | — | — | — | 23 KB |
| JavaScript | sharp (third-party, 9 packages) | 241 ms | 185 ms | 116.3 MB | — | — | 431 ms | 19.6 MB |
| JavaScript | Electron (third-party, 13 packages) | 257 ms | 218 ms | 214.1 MB | — | — | 1.25 s | 287.9 MB |
| JavaScript | sharp (third-party, 9 packages) | 259 ms | 171 ms | 113.3 MB | — | — | 438 ms | 19.6 MB |
| Go | Fyne (third-party, 26 packages) | 273 ms | 164 ms | 203.8 MB | — | — | 2.63 s | 31.6 MB |
| TypeScript | sharp (third-party, 9 packages) | 286 ms | 176 ms | 113.6 MB | — | — | 492 ms | 19.6 MB |
| JavaScript | sharp (third-party, 9 packages) | 291 ms | 257 ms | 173.6 MB | — | — | 430 ms | 19.6 MB |
| TypeScript | sharp (third-party, 9 packages) | 298 ms | 236 ms | 133.5 MB | — | — | 439 ms | 19.6 MB |
| Java | AWT, OpenJDK HotSpot | 303 ms | 428 ms | 143.1 MB | — | — | 376 ms | 7 KB |
| TypeScript | sharp (third-party, 9 packages) | 304 ms | 249 ms | 170.8 MB | — | — | 506 ms | 19.6 MB |
| TypeScript | Electron (third-party, 13 packages) | 306 ms | 254 ms | 250.8 MB | — | — | 1.23 s | 287.9 MB |
| Java | OpenJDK HotSpot | 311 ms | 468 ms | 149.8 MB | — | — | 419 ms | 7 KB |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 315 ms | 449 ms | 142.7 MB | — | — | 3.83 s | 5.7 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 325 ms | 453 ms | 144.4 MB | — | — | 3.37 s | 5.7 MB |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 363 ms | 541 ms | 167.9 MB | — | — | 1.22 s | 457 KB |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 373 ms | 581 ms | 177.7 MB | — | — | 4.12 s | 6.1 MB |
| Java | SWT (third-party, 1 package) | 376 ms | 677 ms | 201.7 MB | — | — | 1.21 s | 2.4 MB |
| Common Lisp | McCLIM (third-party, 45 packages) | 419 ms | 415 ms | 185.9 MB | — | — | 3.22 s | 107.6 MB |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 430 ms | 714 ms | 252.6 MB | — | — | 1.16 s | 8.5 MB |
| Rust | iced (third-party, 246 packages) | 430 ms | 138 ms | 204.7 MB | — | — | 272 ms | 22.1 MB |
| C# | Avalonia (third-party, 25 packages) | 500 ms | 549 ms | 221.3 MB | — | — | 336 ms | 561.2 MB |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 505 ms | 585 ms | 222.2 MB | — | — | 319 ms | 561.2 MB |
| Rust | eframe/egui (third-party, 281 packages) | 521 ms | 146 ms | 207.5 MB | — | — | 278 ms | 27.6 MB |
| PHP | PHP + OPcache tracing JIT | 535 ms | 524 ms | 269.5 MB | — | — | — | 31 KB |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 678 ms | 1.14 s | 290.8 MB | — | — | 4.33 s | 34.4 MB |
| PHP | PHP (Zend VM, no JIT) | 768 ms | 757 ms | 265.9 MB | — | — | — | 31 KB |
| Python | CPython | 1.06 s | 1.03 s | 309.0 MB | — | — | — | 4 KB |
| R | magick + tcltk (third-party, 4 packages) | 1.06 s | 1.09 s | 308.3 MB | — | — | — | 4 KB |
| Python | PySide6 (third-party, 2 packages) | 1.06 s | 1.06 s | 334.8 MB | — | — | 18 ms | 240.6 MB |
| Python | Pillow (third-party, 1 package) | 1.10 s | 1.07 s | 320.8 MB | — | — | 18 ms | 20.8 MB |
| R | Rscript | 1.20 s | 1.14 s | 298.9 MB | — | — | — | 4 KB |
| Python | CPython + ctypes (OS GUI API) | 1.35 s | 1.40 s | 308.9 MB | — | — | — | 25 KB |

### `orders-api` — Orders REST API with journal

| Language | Variant | req/s | p50 | p99 | CPU / 1k req | ready | restart | peak mem | bytes on wire |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| C | GNU libmicrohttpd (third-party, 1 package) | 60322 | 0.1 ms | 0.8 ms | 14 ms | 5.6 ms | 5.6 ms | 3.0 MB | 3.0 MB |
| C | Clang -O2 | 53222 | 0.1 ms | 0.9 ms | 12 ms | 5.7 ms | 5.7 ms | 3.0 MB | 2.7 MB |
| Fortran | GNU Fortran -O2 | 52669 | 0.1 ms | 0.8 ms | 13 ms | 5.7 ms | 5.7 ms | 4.9 MB | 2.7 MB |
| PHP | PHP + OPcache tracing JIT | 49534 | 0.1 ms | 0.9 ms | 17 ms | 11 ms | 16 ms | 25.5 MB | 2.7 MB |
| C | GCC -O2 | 49167 | 0.1 ms | 0.9 ms | 12 ms | 5.8 ms | 5.8 ms | 2.7 MB | 2.7 MB |
| PHP | PHP (Zend VM, no JIT) | 46738 | 0.1 ms | 0.9 ms | 18 ms | 11 ms | 11 ms | 22.2 MB | 2.7 MB |
| x86-64 Assembly | NASM elf64 + gcc link | 46377 | 0.1 ms | 0.9 ms | 11 ms | 5.9 ms | 5.8 ms | 2.7 MB | 2.7 MB |
| C++ | cpp-httplib (third-party, 1 package) | 44037 | 0.1 ms | 0.9 ms | 31 ms | 5.6 ms | 5.6 ms | 7.5 MB | 2.7 MB |
| Haskell | GHC -O2 | 40084 | 0.1 ms | 1.0 ms | 23 ms | 21 ms | 32 ms | 24.4 MB | 2.7 MB |
| Rust | actix-web (third-party, 105 packages) | 38780 | 0.1 ms | 1.0 ms | 31 ms | 5.8 ms | 5.9 ms | 5.0 MB | 3.0 MB |
| Rust | axum + tokio (third-party, 55 packages) | 38555 | 0.2 ms | 0.9 ms | 35 ms | 5.6 ms | 5.6 ms | 4.9 MB | 3.0 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 38239 | 0.1 ms | 0.9 ms | 40 ms | 5.5 ms | 11 ms | 14.6 MB | 3.0 MB |
| Go | Gin (third-party, 19 packages) | 37279 | 0.1 ms | 1.0 ms | 42 ms | 5.6 ms | 11 ms | 17.8 MB | 3.0 MB |
| Go | Go (gc) go build | 37260 | 0.1 ms | 1.0 ms | 42 ms | 5.6 ms | 11 ms | 14.7 MB | 3.0 MB |
| C++ | Drogon (third-party, 4 packages) | 36407 | 0.1 ms | 1.1 ms | 31 ms | 5.8 ms | 11 ms | 14.5 MB | 3.1 MB |
| C++ | g++ -O2 | 32455 | 0.2 ms | 0.9 ms | 30 ms | 5.7 ms | 5.6 ms | 6.6 MB | 2.7 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 31982 | 0.2 ms | 1.3 ms | 54 ms | 11 ms | 16 ms | 34.7 MB | 3.0 MB |
| C++ | clang++ -O2 | 31359 | 0.2 ms | 0.9 ms | 30 ms | 5.7 ms | 5.6 ms | 6.5 MB | 2.7 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 30862 | 0.2 ms | 1.3 ms | 56 ms | 11 ms | 16 ms | 35.8 MB | 3.2 MB |
| Go | Echo (third-party, 1 package) | 30821 | 0.2 ms | 1.2 ms | 46 ms | 5.8 ms | 11 ms | 15.2 MB | 3.0 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 27047 | 0.2 ms | 1.1 ms | 45 ms | 5.6 ms | 5.7 ms | 4.9 MB | 2.7 MB |
| Swift | swiftc -O -static-stdlib | 26878 | 0.2 ms | 1.0 ms | 47 ms | 5.5 ms | 11 ms | 16.5 MB | 2.7 MB |
| JavaScript | Bun | 26589 | 0.2 ms | 1.5 ms | 64 ms | 16 ms | 16 ms | 76.6 MB | 3.0 MB |
| Swift | swiftc -O | 25797 | 0.3 ms | 1.0 ms | 50 ms | 11 ms | 16 ms | 22.6 MB | 2.7 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 25593 | 0.2 ms | 1.1 ms | 45 ms | 5.7 ms | 5.7 ms | 5.0 MB | 2.7 MB |
| TypeScript | Bun | 25294 | 0.2 ms | 1.7 ms | 67 ms | 16 ms | 16 ms | 75.3 MB | 3.0 MB |
| Perl | perl | 24249 | 0.3 ms | 1.0 ms | 44 ms | 32 ms | 58 ms | 11.7 MB | 2.7 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 22594 | 0.2 ms | 1.9 ms | 116 ms | 89 ms | 90 ms | 82.4 MB | 3.2 MB |
| Haskell | servant-server + Warp + lucid (third-party, 125 packages) | 22380 | 0.3 ms | 1.1 ms | 78 ms | 5.7 ms | 11 ms | 42.2 MB | 3.1 MB |
| Objective-C | clang -O2 + GNUstep Base | 22195 | 0.3 ms | 1.1 ms | 59 ms | 22 ms | 27 ms | 25.3 MB | 2.7 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 21972 | 0.3 ms | 1.7 ms | 111 ms | 90 ms | 100 ms | 79.3 MB | 3.0 MB |
| Common Lisp | SBCL executable image | 21154 | 0.3 ms | 1.1 ms | 65 ms | 11 ms | 16 ms | 85.1 MB | 2.7 MB |
| Lua | Pegasus (third-party, 6 packages) | 20988 | 0.3 ms | 1.1 ms | 48 ms | 22 ms | 48 ms | 6.0 MB | 2.8 MB |
| Common Lisp | SBCL --script | 20343 | 0.3 ms | 1.2 ms | 78 ms | 69 ms | 75 ms | 86.8 MB | 2.7 MB |
| TypeScript | Express (third-party, 65 packages) | 19962 | 0.3 ms | 1.9 ms | 98 ms | 42 ms | 42 ms | 92.1 MB | 3.0 MB |
| TypeScript | Deno | 19877 | 0.3 ms | 1.3 ms | 72 ms | 32 ms | 32 ms | 111.1 MB | 3.0 MB |
| JavaScript | Fastify (third-party, 50 packages) | 19795 | 0.3 ms | 2.0 ms | 97 ms | 69 ms | 69 ms | 93.2 MB | 3.0 MB |
| JavaScript | Express (third-party, 65 packages) | 19416 | 0.3 ms | 1.9 ms | 100 ms | 42 ms | 42 ms | 91.1 MB | 3.0 MB |
| TypeScript | Fastify (third-party, 50 packages) | 19148 | 0.3 ms | 2.1 ms | 97 ms | 75 ms | 75 ms | 94.4 MB | 3.0 MB |
| JavaScript | Deno | 18609 | 0.3 ms | 1.4 ms | 70 ms | 32 ms | 32 ms | 111.3 MB | 3.0 MB |
| TypeScript | Fastify (third-party, 50 packages) | 17000 | 0.4 ms | 1.5 ms | 94 ms | 69 ms | 75 ms | 118.0 MB | 3.0 MB |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | 16700 | 0.4 ms | 1.3 ms | 98 ms | 22 ms | 27 ms | 98.4 MB | 3.1 MB |
| TypeScript | Node.js (type stripping) | 16605 | 0.4 ms | 1.4 ms | 88 ms | 65 ms | 65 ms | 128.7 MB | 3.0 MB |
| Swift | Vapor (third-party, 29 packages) | 16069 | 0.4 ms | 1.1 ms | 166 ms | 16 ms | 21 ms | 34.8 MB | 3.0 MB |
| JavaScript | Fastify (third-party, 50 packages) | 16015 | 0.4 ms | 1.4 ms | 100 ms | 79 ms | 80 ms | 116.6 MB | 3.0 MB |
| JavaScript | Node.js | 15938 | 0.4 ms | 1.5 ms | 80 ms | 44 ms | 43 ms | 107.5 MB | 3.0 MB |
| JavaScript | Fastify (third-party, 50 packages) | 15384 | 0.4 ms | 1.9 ms | 95 ms | 80 ms | 80 ms | 116.4 MB | 3.0 MB |
| TypeScript | Express (third-party, 65 packages) | 15365 | 0.4 ms | 1.6 ms | 101 ms | 58 ms | 58 ms | 115.0 MB | 3.0 MB |
| JavaScript | Express (third-party, 65 packages) | 15234 | 0.4 ms | 1.6 ms | 101 ms | 58 ms | 58 ms | 114.1 MB | 3.0 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 14201 | 0.4 ms | 3.5 ms | 279 ms | 65 ms | 80 ms | 356.7 MB | 2.8 MB |
| TypeScript | Fastify (third-party, 50 packages) | 14096 | 0.5 ms | 1.5 ms | 112 ms | 102 ms | 106 ms | 132.1 MB | 3.0 MB |
| Java | OpenJDK HotSpot | 13873 | 0.4 ms | 4.0 ms | 279 ms | 45 ms | 54 ms | 332.0 MB | 2.8 MB |
| JavaScript | Express (third-party, 65 packages) | 13581 | 0.5 ms | 1.6 ms | 110 ms | 58 ms | 58 ms | 113.4 MB | 3.0 MB |
| Swift | Hummingbird (third-party, 24 packages) | 13303 | 0.5 ms | 1.4 ms | 194 ms | 16 ms | 22 ms | 32.9 MB | 2.8 MB |
| TypeScript | Express (third-party, 65 packages) | 12252 | 0.5 ms | 1.7 ms | 131 ms | 82 ms | 84 ms | 129.2 MB | 3.0 MB |
| Java | Spring Boot (third-party, 39 packages) | 5986 | 0.9 ms | 7.1 ms | 1.12 s | 1.06 s | 1.12 s | 252.4 MB | 2.9 MB |
| Java | Quarkus (third-party, 103 packages) | 5489 | 0.9 ms | 7.7 ms | 946 ms | 570 ms | 594 ms | 226.5 MB | 2.7 MB |
| Kotlin | Spring Boot (third-party, 40 packages) | 5204 | 0.9 ms | 7.8 ms | 1.22 s | 1.31 s | 1.26 s | 247.2 MB | 2.9 MB |
| Python | FastAPI + uvicorn (third-party, 17 packages) | 5106 | 1.5 ms | 2.1 ms | 232 ms | 178 ms | 190 ms | 50.0 MB | 3.0 MB |
| R | Rscript | 4633 | 1.5 ms | 4.6 ms | 258 ms | 200 ms | 391 ms | 83.0 MB | 2.7 MB |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | 4168 | 1.3 ms | 9.4 ms | 969 ms | 198 ms | 222 ms | 326.2 MB | 2.7 MB |
| Python | CPython | 3371 | 2.3 ms | 2.9 ms | 338 ms | 32 ms | 32 ms | 21.5 MB | 3.2 MB |
| Python | Django on waitress (third-party, 5 packages) | 2938 | 2.7 ms | 3.9 ms | 441 ms | 101 ms | 106 ms | 41.1 MB | 3.1 MB |
| Python | Flask on waitress (third-party, 8 packages) | 2900 | 2.7 ms | 4.1 ms | 428 ms | 85 ms | 85 ms | 33.2 MB | 3.1 MB |
| Perl | Dancer2 (third-party, 2 packages) | 2876 | 2.7 ms | 4.2 ms | 399 ms | 187 ms | 218 ms | 44.9 MB | 3.0 MB |
| Perl | Mojolicious (third-party, 1 package) | 2565 | 3.0 ms | 5.6 ms | 415 ms | 137 ms | 169 ms | 47.7 MB | 3.0 MB |
| PHP | Symfony (third-party, 25 packages) | 2012 | 3.8 ms | 6.1 ms | 517 ms | 37 ms | 69 ms | 26.9 MB | 3.4 MB |
| R | plumber (third-party, 20 packages) | 1169 | 6.3 ms | 12 ms | 1.04 s | 380 ms | 560 ms | 127.6 MB | 2.9 MB |
| PHP | Laravel (third-party, 75 packages) | 596 | 13 ms | 17 ms | 1.72 s | 100 ms | 223 ms | 44.5 MB | 3.4 MB |

### `invoice` — Invoice run with exact money

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| x86-64 Assembly | NASM elf64 + gcc link | 172 ms | 172 ms | 80.0 MB | — | — | 345 ms | 21 KB |
| C | Clang -O2 | 175 ms | 191 ms | 180.9 MB | — | — | 287 ms | 31 KB |
| C | GCC -O2 | 207 ms | 207 ms | 180.6 MB | — | — | 422 ms | 21 KB |
| Fortran | GNU Fortran -O2 | 279 ms | 305 ms | 149.1 MB | — | — | 512 ms | 38 KB |
| C++ | g++ -O2 | 308 ms | 336 ms | 193.9 MB | — | — | 1.40 s | 72 KB |
| C++ | clang++ -O2 | 337 ms | 368 ms | 194.0 MB | — | — | 1.03 s | 65 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 348 ms | 488 ms | 208.1 MB | — | — | 354 ms | 1.5 MB |
| Go | Go (gc) go build | 368 ms | 507 ms | 210.7 MB | — | — | 229 ms | 2.4 MB |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | 370 ms | 404 ms | 237.6 MB | — | — | 3.84 s | 211 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 397 ms | 433 ms | 146.1 MB | — | — | 471 ms | 531 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 414 ms | 450 ms | 146.1 MB | — | — | 2.52 s | 345 KB |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | 621 ms | 676 ms | 203.3 MB | — | — | 89 ms | 627 KB |
| Java | OpenJDK HotSpot | 747 ms | 1.59 s | 520.3 MB | — | — | 356 ms | 13 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 794 ms | 1.65 s | 671.5 MB | — | — | 3.12 s | 5.7 MB |
| Swift | swiftc -O -static-stdlib | 798 ms | 839 ms | 247.5 MB | — | — | 1.85 s | 67.8 MB |
| Objective-C | clang -O2 + GNUstep Base | 800 ms | 873 ms | 209.3 MB | — | — | 233 ms | 67 KB |
| Swift | swiftc -O | 825 ms | 868 ms | 253.7 MB | — | — | 1.60 s | 80 KB |
| Java | Jackson + Commons CSV (third-party, 6 packages) | 858 ms | 1.70 s | 465.9 MB | — | — | 1.11 s | 3.3 MB |
| Go | shopspring/decimal (third-party, 1 package) | 947 ms | 1.46 s | 410.8 MB | — | — | 211 ms | 2.9 MB |
| PHP | PHP + OPcache tracing JIT | 962 ms | 962 ms | 347.9 MB | — | — | — | 5 KB |
| TypeScript | Bun | 1.03 s | 1.54 s | 784.3 MB | — | — | — | 6 KB |
| TypeScript | Deno | 1.03 s | 1.46 s | 346.3 MB | — | — | — | 6 KB |
| JavaScript | Bun | 1.06 s | 1.57 s | 790.4 MB | — | — | — | 6 KB |
| TypeScript | Node.js (type stripping) | 1.06 s | 1.51 s | 473.8 MB | — | — | — | 6 KB |
| Kotlin | kotlin-csv (third-party, 5 packages) | 1.08 s | 1.90 s | 682.5 MB | — | — | 4.08 s | 7.4 MB |
| JavaScript | Node.js | 1.13 s | 1.51 s | 406.1 MB | — | — | — | 6 KB |
| JavaScript | Deno | 1.14 s | 1.44 s | 344.3 MB | — | — | — | 6 KB |
| PHP | PHP (Zend VM, no JIT) | 1.15 s | 1.15 s | 344.4 MB | — | — | — | 5 KB |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | 1.29 s | 1.40 s | 432.9 MB | — | — | 744 ms | 78 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.36 s | 1.52 s | 239.1 MB | — | — | 1.48 s | 1.6 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.44 s | 1.60 s | 239.3 MB | — | — | 1.28 s | 1.6 MB |
| Common Lisp | SBCL executable image | 1.46 s | 1.46 s | 294.7 MB | — | — | 723 ms | 38.3 MB |
| Common Lisp | SBCL --script | 1.50 s | 1.50 s | 292.2 MB | — | — | — | 8 KB |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | 1.56 s | 1.83 s | 272.1 MB | — | — | 181 ms | 340 KB |
| C# | CsvHelper (third-party, 1 package) | 1.57 s | 1.82 s | 274.8 MB | — | — | 187 ms | 343 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.63 s | 1.90 s | 279.0 MB | — | — | 309 ms | 45 KB |
| Python | CPython | 1.64 s | 1.63 s | 272.7 MB | — | — | — | 4 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.71 s | 2.00 s | 275.3 MB | — | — | 177 ms | 42 KB |
| JavaScript | csv-parse (third-party, 1 package) | 1.72 s | 2.41 s | 419.7 MB | — | — | 691 ms | 1.5 MB |
| JavaScript | csv-parse (third-party, 1 package) | 1.78 s | 2.48 s | 409.3 MB | — | — | 267 ms | 1.5 MB |
| JavaScript | csv-parse (third-party, 1 package) | 1.81 s | 2.52 s | 558.4 MB | — | — | 269 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 1.82 s | 2.54 s | 400.3 MB | — | — | 410 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 1.99 s | 2.57 s | 575.0 MB | — | — | 286 ms | 1.5 MB |
| Haskell | GHC -O2 | 2.00 s | 2.00 s | 738.9 MB | — | — | 1.59 s | 13.9 MB |
| TypeScript | csv-parse (third-party, 1 package) | 2.01 s | 2.46 s | 396.7 MB | — | — | 272 ms | 1.5 MB |
| Perl | perl | 2.50 s | 2.50 s | 495.1 MB | — | — | — | 5 KB |
| Perl | Text::CSV_XS (third-party, 1 package) | 2.79 s | 2.79 s | 496.4 MB | — | — | — | 5 KB |
| Haskell | aeson + cassava + regex-tdfa (third-party, 55 packages) | 2.91 s | 2.91 s | 1.1 GB | — | — | 628 ms | 29.1 MB |
| Python | pandas (third-party, 4 packages) | 3.07 s | 3.31 s | 665.1 MB | — | — | 17 ms | 136.6 MB |
| PHP | league/csv (third-party, 1 package) | 3.17 s | 3.17 s | 343.4 MB | — | — | 3.17 s | 542 KB |
| R | Rscript | 3.54 s | 3.54 s | 423.4 MB | — | — | — | 5 KB |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 3.80 s | 3.90 s | 635.5 MB | — | — | — | 6 KB |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 4.30 s | 4.29 s | 438.3 MB | — | — | — | 5 KB |
| Lua | Lua (PUC-Rio) | 4.65 s | 4.64 s | 384.0 MB | — | — | — | 5 KB |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 7.24 s | 7.23 s | 382.1 MB | — | — | 1.26 s | 64.9 MB |

### `log-analyzer` — Web log analysis

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | cJSON + PCRE2 (third-party, 2 packages) | 216 ms | 236 ms | 14.0 MB | — | — | 486 ms | 658 KB |
| C | Clang -O2 | 219 ms | 239 ms | 13.6 MB | — | — | 430 ms | 21 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 227 ms | 248 ms | 12.2 MB | — | — | 2.32 s | 342 KB |
| x86-64 Assembly | NASM elf64 + gcc link | 233 ms | 233 ms | 12.2 MB | — | — | 308 ms | 26 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 233 ms | 254 ms | 12.4 MB | — | — | 813 ms | 528 KB |
| C | GCC -O2 | 243 ms | 243 ms | 13.3 MB | — | — | 474 ms | 21 KB |
| Fortran | GNU Fortran -O2 | 419 ms | 456 ms | 9.1 MB | — | — | 392 ms | 33 KB |
| JavaScript | Bun | 713 ms | 814 ms | 161.8 MB | — | — | — | 4 KB |
| TypeScript | Bun | 714 ms | 814 ms | 160.8 MB | — | — | — | 4 KB |
| PHP | PHP + OPcache tracing JIT | 755 ms | 755 ms | 52.9 MB | — | — | — | 4 KB |
| TypeScript | Deno | 788 ms | 884 ms | 186.1 MB | — | — | — | 4 KB |
| JavaScript | Deno | 801 ms | 876 ms | 185.9 MB | — | — | — | 4 KB |
| JavaScript | Node.js | 819 ms | 938 ms | 212.5 MB | — | — | — | 4 KB |
| TypeScript | Node.js (type stripping) | 837 ms | 970 ms | 235.2 MB | — | — | — | 4 KB |
| PHP | PHP (Zend VM, no JIT) | 847 ms | 845 ms | 49.4 MB | — | — | — | 4 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 853 ms | 927 ms | 29.1 MB | — | — | 1.47 s | 1.6 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.10 s | 1.28 s | 67.2 MB | — | — | 284 ms | 48 KB |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | 1.19 s | 1.19 s | 13.6 MB | — | — | 169 ms | 2.7 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.26 s | 1.38 s | 30.2 MB | — | — | 1.79 s | 2.5 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 1.31 s | 1.47 s | 23.8 MB | — | — | 167 ms | 1.8 MB |
| Java | OpenJDK HotSpot | 1.31 s | 1.91 s | 402.3 MB | — | — | 365 ms | 10 KB |
| Go | Go (gc) go build | 1.32 s | 1.48 s | 23.9 MB | — | — | 208 ms | 2.7 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.35 s | 1.54 s | 67.8 MB | — | — | 194 ms | 42 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 1.36 s | 1.94 s | 446.3 MB | — | — | 3.07 s | 5.7 MB |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 1.44 s | 1.44 s | 41.9 MB | — | — | — | 4 KB |
| Python | CPython | 1.71 s | 1.71 s | 48.5 MB | — | — | — | 3 KB |
| Lua | Lua (PUC-Rio) | 1.76 s | 1.76 s | 41.6 MB | — | — | — | 4 KB |
| Common Lisp | SBCL executable image | 1.82 s | 1.82 s | 89.2 MB | — | — | 727 ms | 38.3 MB |
| Common Lisp | SBCL --script | 1.90 s | 1.90 s | 97.6 MB | — | — | — | 10 KB |
| Perl | perl | 1.96 s | 1.96 s | 48.9 MB | — | — | — | 3 KB |
| Haskell | GHC -O2 | 2.37 s | 2.36 s | 147.9 MB | — | — | 1.97 s | 13.8 MB |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 2.48 s | 2.48 s | 98.2 MB | — | — | 1.03 s | 45.5 MB |
| C++ | clang++ -O2 | 2.63 s | 2.84 s | 13.3 MB | — | — | 2.13 s | 220 KB |
| Objective-C | clang -O2 + GNUstep Base | 2.82 s | 3.07 s | 36.2 MB | — | — | 493 ms | 64 KB |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 3.00 s | 2.99 s | 406.5 MB | — | — | — | 3 KB |
| C++ | g++ -O2 | 3.25 s | 3.52 s | 13.3 MB | — | — | 2.40 s | 199 KB |
| R | Rscript | 3.52 s | 3.51 s | 269.7 MB | — | — | — | 4 KB |
| Python | pandas (third-party, 4 packages) | 4.37 s | 4.62 s | 353.8 MB | — | — | 17 ms | 136.6 MB |
| Swift | swiftc -O -static-stdlib | 5.10 s | 5.49 s | 25.6 MB | — | — | 1.98 s | 67.8 MB |
| Swift | swiftc -O | 5.23 s | 5.69 s | 32.0 MB | — | — | 1.41 s | 87 KB |
| Haskell | aeson + cassava + regex-tdfa (third-party, 55 packages) | 18.6 s | 18.6 s | 147.9 MB | — | — | 943 ms | 22.4 MB |

### `spreadsheet` — Spreadsheet formula engine

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 141 ms | 153 ms | 80.0 MB | — | — | 363 ms | 27 KB |
| C | GCC -O2 | 148 ms | 161 ms | 80.0 MB | — | — | 808 ms | 26 KB |
| x86-64 Assembly | NASM elf64 + gcc link | 161 ms | 161 ms | 74.8 MB | — | — | 225 ms | 30 KB |
| Objective-C | clang -O2 + GNUstep Base | 178 ms | 194 ms | 141.2 MB | — | — | 290 ms | 62 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 215 ms | 235 ms | 115.9 MB | — | — | 2.22 s | 394 KB |
| Fortran | GNU Fortran -O2 | 217 ms | 235 ms | 71.1 MB | — | — | 863 ms | 50 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 232 ms | 232 ms | 116.0 MB | — | — | 506 ms | 581 KB |
| C++ | g++ -O2 | 244 ms | 266 ms | 162.7 MB | — | — | 1.08 s | 63 KB |
| C++ | clang++ -O2 | 255 ms | 279 ms | 162.6 MB | — | — | 919 ms | 54 KB |
| Swift | swiftc -O -static-stdlib | 410 ms | 447 ms | 153.4 MB | — | — | 1.76 s | 67.8 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 448 ms | 497 ms | 112.1 MB | — | — | 1.34 s | 1.4 MB |
| Swift | swiftc -O | 458 ms | 494 ms | 159.8 MB | — | — | 1.45 s | 109 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 512 ms | 674 ms | 202.3 MB | — | — | 157 ms | 1.6 MB |
| JavaScript | Bun | 568 ms | 1.02 s | 490.9 MB | — | — | — | 12 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 573 ms | 578 ms | 119.0 MB | — | — | 1.15 s | 1.4 MB |
| Go | Go (gc) go build | 577 ms | 701 ms | 199.6 MB | — | — | 225 ms | 2.4 MB |
| JavaScript | Deno | 595 ms | 884 ms | 311.5 MB | — | — | — | 12 KB |
| TypeScript | Deno | 598 ms | 910 ms | 321.6 MB | — | — | — | 14 KB |
| TypeScript | Bun | 617 ms | 1.06 s | 495.8 MB | — | — | — | 14 KB |
| JavaScript | Node.js | 647 ms | 968 ms | 321.5 MB | — | — | — | 12 KB |
| TypeScript | Node.js (type stripping) | 685 ms | 1.04 s | 345.3 MB | — | — | — | 14 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 803 ms | 914 ms | 145.3 MB | — | — | 251 ms | 59 KB |
| Common Lisp | SBCL executable image | 880 ms | 880 ms | 203.8 MB | — | — | 816 ms | 38.3 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 916 ms | 1.06 s | 145.4 MB | — | — | 181 ms | 48 KB |
| Java | OpenJDK HotSpot | 992 ms | 1.96 s | 363.8 MB | — | — | 425 ms | 29 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 1.01 s | 2.13 s | 373.2 MB | — | — | 3.98 s | 5.7 MB |
| Common Lisp | SBCL --script | 1.02 s | 1.02 s | 214.7 MB | — | — | — | 18 KB |
| PHP | PHP + OPcache tracing JIT | 1.47 s | 1.47 s | 328.1 MB | — | — | — | 15 KB |
| PHP | PHP (Zend VM, no JIT) | 1.96 s | 1.96 s | 324.5 MB | — | — | — | 15 KB |
| Haskell | GHC -O2 | 2.17 s | 2.16 s | 320.9 MB | — | — | 2.27 s | 14.2 MB |
| Lua | Lua (PUC-Rio) | 3.02 s | 3.02 s | 365.0 MB | — | — | — | 12 KB |
| Python | CPython | 3.87 s | 3.87 s | 331.8 MB | — | — | — | 10 KB |
| Perl | perl | 5.48 s | 5.48 s | 635.1 MB | — | — | — | 10 KB |
| R | Rscript | 13.6 s | 13.6 s | 577.6 MB | — | — | — | 10 KB |

### `chat-server` — Chat server, many connections

| Language | Variant | msg/s | p50 | p99 | CPU / 1k msg | ready | peak mem | bytes on wire |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 4121888 | 7.8 ms | 47 ms | 18 ms | 5.6 ms | 60.0 MB | 15.0 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 3694338 | 7.0 ms | 56 ms | 26 ms | 16 ms | 88.8 MB | 15.3 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 3219800 | 5.8 ms | 67 ms | 13 ms | 5.7 ms | 19.0 MB | 15.0 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 3144505 | 6.9 ms | 66 ms | 27 ms | 16 ms | 86.3 MB | 15.0 MB |
| Go | Go (gc) go build | 3098665 | 5.8 ms | 69 ms | 13 ms | 5.8 ms | 19.0 MB | 15.0 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 3078318 | 5.6 ms | 64 ms | 21 ms | 5.7 ms | 60.7 MB | 15.3 MB |
| PHP | PHP + OPcache tracing JIT | 2968536 | 18 ms | 47 ms | 7.8 ms | 11 ms | 33.3 MB | 15.3 MB |
| PHP | PHP (Zend VM, no JIT) | 2963737 | 22 ms | 50 ms | 8.8 ms | 11 ms | 29.8 MB | 15.3 MB |
| Perl | perl | 2304273 | 85 ms | 105 ms | 20 ms | 11 ms | 42.7 MB | 15.3 MB |
| Swift | swiftc -O -static-stdlib | 1955761 | 21 ms | 106 ms | 28 ms | 5.6 ms | 46.7 MB | 15.0 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 1932930 | 91 ms | 122 ms | 71 ms | 32 ms | 169.2 MB | 15.3 MB |
| Java | OpenJDK HotSpot | 1832294 | 95 ms | 128 ms | 68 ms | 27 ms | 161.4 MB | 15.3 MB |
| Common Lisp | SBCL executable image | 1746485 | 20 ms | 83 ms | 25 ms | 5.7 ms | 99.2 MB | 15.3 MB |
| Common Lisp | SBCL --script | 1726177 | 20 ms | 86 ms | 29 ms | 32 ms | 117.3 MB | 15.3 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 1583990 | 29 ms | 129 ms | 31 ms | 5.6 ms | 10.4 MB | 15.0 MB |
| Swift | swiftc -O | 1580518 | 38 ms | 121 ms | 34 ms | 5.6 ms | 53.1 MB | 15.0 MB |
| Objective-C | clang -O2 + GNUstep Base | 1564837 | 24 ms | 128 ms | 33 ms | 11 ms | 27.4 MB | 15.0 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 1554354 | 17 ms | 134 ms | 31 ms | 5.6 ms | 10.2 MB | 15.0 MB |
| C | GCC -O2 | 1530306 | 56 ms | 114 ms | 16 ms | 5.6 ms | 3.1 MB | 14.8 MB |
| x86-64 Assembly | NASM elf64 + gcc link | 1526842 | 59 ms | 104 ms | 14 ms | 5.7 ms | 2.8 MB | 14.8 MB |
| C | Clang -O2 | 1526020 | 54 ms | 102 ms | 16 ms | 5.6 ms | 3.5 MB | 14.8 MB |
| R | Rscript | 1503576 | 134 ms | 159 ms | 51 ms | 206 ms | 102.3 MB | 15.3 MB |
| C++ | g++ -O2 | 1419125 | 25 ms | 117 ms | 41 ms | 5.6 ms | 25.2 MB | 15.0 MB |
| C++ | clang++ -O2 | 1383975 | 28 ms | 116 ms | 40 ms | 5.6 ms | 20.8 MB | 15.0 MB |
| Fortran | GNU Fortran -O2 | 1311572 | 68 ms | 158 ms | 19 ms | 5.6 ms | 2.9 MB | 15.0 MB |
| Haskell | GHC -O2 | 1110657 | 83 ms | 185 ms | 23 ms | 5.8 ms | 14.5 MB | 15.3 MB |
| TypeScript | Node.js (type stripping) | 993106 | 110 ms | 229 ms | 36 ms | 44 ms | 82.5 MB | 15.3 MB |
| JavaScript | Node.js | 925326 | 114 ms | 242 ms | 35 ms | 21 ms | 64.5 MB | 15.3 MB |
| TypeScript | Deno | 860736 | 122 ms | 270 ms | 38 ms | 21 ms | 55.2 MB | 15.3 MB |
| JavaScript | Deno | 747275 | 155 ms | 314 ms | 43 ms | 21 ms | 55.1 MB | 15.3 MB |
| JavaScript | Bun | 398555 | 309 ms | 614 ms | 79 ms | 11 ms | 60.6 MB | 15.3 MB |
| TypeScript | Bun | 397013 | 300 ms | 614 ms | 79 ms | 11 ms | 60.3 MB | 15.3 MB |
| Python | CPython | 89411 | 1.42 s | 2.76 s | 377 ms | 16 ms | 26.4 MB | 15.3 MB |

### `backup-sync` — Backup sync of a folder tree

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 126 ms | 137 ms | 27.6 MB | — | — | 1.32 s | 1.6 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 129 ms | 139 ms | 28.1 MB | — | — | 1.58 s | 1.6 MB |
| TypeScript | Bun | 130 ms | 147 ms | 67.5 MB | — | — | — | 3 KB |
| JavaScript | Bun | 136 ms | 155 ms | 68.0 MB | — | — | — | 3 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 138 ms | 189 ms | 10.2 MB | — | — | 478 ms | 1.9 MB |
| Go | Go (gc) go build | 141 ms | 192 ms | 10.3 MB | — | — | 231 ms | 2.9 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 150 ms | 162 ms | 51.1 MB | — | — | 194 ms | 40 KB |
| JavaScript | Node.js | 167 ms | 200 ms | 80.9 MB | — | — | — | 3 KB |
| Python | CPython | 175 ms | 175 ms | 21.9 MB | — | — | — | 2 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 178 ms | 193 ms | 52.2 MB | — | — | 139 ms | 39 KB |
| TypeScript | Node.js (type stripping) | 189 ms | 230 ms | 99.7 MB | — | — | — | 3 KB |
| C | GCC -O2 | 234 ms | 255 ms | 4.6 MB | — | — | 837 ms | 21 KB |
| C | Clang -O2 | 237 ms | 258 ms | 4.8 MB | — | — | 503 ms | 17 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 241 ms | 262 ms | 5.9 MB | — | — | 577 ms | 493 KB |
| TypeScript | Deno | 248 ms | 289 ms | 78.5 MB | — | — | — | 3 KB |
| JavaScript | Deno | 248 ms | 286 ms | 78.5 MB | — | — | — | 3 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 257 ms | 258 ms | 5.7 MB | — | — | 2.01 s | 320 KB |
| Java | OpenJDK HotSpot | 265 ms | 738 ms | 96.0 MB | — | — | 361 ms | 6 KB |
| x86-64 Assembly | NASM elf64 + gcc link | 280 ms | 279 ms | 3.8 MB | — | — | 263 ms | 20 KB |
| C++ | g++ -O2 | 292 ms | 318 ms | 8.4 MB | — | — | 1.40 s | 64 KB |
| PHP | PHP (Zend VM, no JIT) | 301 ms | 300 ms | 24.3 MB | — | — | — | 3 KB |
| PHP | PHP + OPcache tracing JIT | 302 ms | 302 ms | 27.6 MB | — | — | — | 3 KB |
| Perl | perl | 305 ms | 304 ms | 13.6 MB | — | — | — | 3 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 314 ms | 849 ms | 122.7 MB | — | — | 2.71 s | 5.7 MB |
| Fortran | GNU Fortran -O2 | 332 ms | 332 ms | 8.3 MB | — | — | 828 ms | 44 KB |
| Objective-C | clang -O2 + GNUstep Base | 339 ms | 339 ms | 33.7 MB | — | — | 216 ms | 64 KB |
| Swift | swiftc -O -static-stdlib | 356 ms | 388 ms | 19.1 MB | — | — | 1.61 s | 67.8 MB |
| C++ | clang++ -O2 | 361 ms | 394 ms | 8.4 MB | — | — | 794 ms | 53 KB |
| Swift | swiftc -O | 363 ms | 396 ms | 25.1 MB | — | — | 1.21 s | 55 KB |
| R | Rscript | 404 ms | 399 ms | 77.9 MB | — | — | — | 3 KB |
| Common Lisp | SBCL executable image | 884 ms | 884 ms | 97.1 MB | — | — | 727 ms | 38.3 MB |
| Common Lisp | SBCL --script | 943 ms | 944 ms | 109.4 MB | — | — | — | 10 KB |
| Haskell | GHC -O2 | 954 ms | 947 ms | 154.7 MB | — | — | 1.66 s | 14.9 MB |

### `sensor-decode` — Sensor packet stream decoder

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 143 ms | 156 ms | 1.9 MB | — | — | 1.63 s | 304 KB |
| x86-64 Assembly | NASM elf64 + gcc link | 143 ms | 143 ms | 1.5 MB | — | — | 360 ms | 19 KB |
| C | Clang -O2 | 143 ms | 156 ms | 1.9 MB | — | — | 354 ms | 12 KB |
| Objective-C | clang -O2 + GNUstep Base | 144 ms | 157 ms | 18.3 MB | — | — | 243 ms | 57 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 145 ms | 158 ms | 2.2 MB | — | — | 403 ms | 465 KB |
| C++ | clang++ -O2 | 149 ms | 163 ms | 3.7 MB | — | — | 529 ms | 34 KB |
| C | GCC -O2 | 156 ms | 170 ms | 1.6 MB | — | — | 568 ms | 16 KB |
| C++ | g++ -O2 | 170 ms | 185 ms | 3.7 MB | — | — | 1.34 s | 30 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 188 ms | 205 ms | 3.6 MB | — | — | 1.22 s | 1.2 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 188 ms | 205 ms | 35.5 MB | — | — | 235 ms | 42 KB |
| Fortran | GNU Fortran -O2 | 189 ms | 206 ms | 2.8 MB | — | — | 589 ms | 26 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 195 ms | 213 ms | 2.1 MB | — | — | 423 ms | 1.5 MB |
| Go | Go (gc) go build | 196 ms | 214 ms | 2.1 MB | — | — | 196 ms | 2.3 MB |
| TypeScript | Bun | 215 ms | 250 ms | 41.2 MB | — | — | — | 5 KB |
| JavaScript | Bun | 216 ms | 252 ms | 41.3 MB | — | — | — | 5 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 224 ms | 244 ms | 3.6 MB | — | — | 1.03 s | 1.2 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 251 ms | 281 ms | 29.9 MB | — | — | 168 ms | 41 KB |
| Java | OpenJDK HotSpot | 256 ms | 359 ms | 54.0 MB | — | — | 382 ms | 6 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 266 ms | 351 ms | 53.6 MB | — | — | 2.99 s | 5.7 MB |
| TypeScript | Deno | 271 ms | 297 ms | 48.5 MB | — | — | — | 5 KB |
| JavaScript | Deno | 272 ms | 298 ms | 48.5 MB | — | — | — | 5 KB |
| JavaScript | Node.js | 289 ms | 322 ms | 57.5 MB | — | — | — | 5 KB |
| Haskell | GHC -O2 | 311 ms | 305 ms | 12.7 MB | — | — | 1.59 s | 12.8 MB |
| Swift | swiftc -O -static-stdlib | 311 ms | 340 ms | 11.1 MB | — | — | 1.43 s | 67.8 MB |
| TypeScript | Node.js (type stripping) | 318 ms | 366 ms | 79.0 MB | — | — | — | 5 KB |
| Common Lisp | SBCL executable image | 330 ms | 330 ms | 18.5 MB | — | — | 721 ms | 38.3 MB |
| Common Lisp | SBCL --script | 378 ms | 378 ms | 58.4 MB | — | — | — | 8 KB |
| Swift | swiftc -O | 517 ms | 564 ms | 17.5 MB | — | — | 1.06 s | 39 KB |
| PHP | PHP + OPcache tracing JIT | 1.38 s | 1.38 s | 22.5 MB | — | — | — | 7 KB |
| R | Rscript | 3.93 s | 3.93 s | 124.6 MB | — | — | — | 8 KB |
| PHP | PHP (Zend VM, no JIT) | 4.24 s | 4.23 s | 19.2 MB | — | — | — | 7 KB |
| Lua | Lua (PUC-Rio) | 5.13 s | 5.13 s | 3.2 MB | — | — | — | 5 KB |
| Python | CPython | 13.6 s | 13.6 s | 11.0 MB | — | — | — | 5 KB |
| Perl | perl | 18.8 s | 18.8 s | 6.9 MB | — | — | — | 5 KB |

### Failures

- `php/image-imagick/photo-edit` **runtime-error**: exit code 139: 
- `perl/gui-prima/photo-edit` **runtime-error**: exit code 255: Bizarre copy of UNKNOWN in map iterator at /home/webluke/TestBed/languages/perl/src-gui-prima/photo-edit.pl line 56. Attempt to free unreferenced scalar: SV 0x55d5de008bf8, Perl interpreter: 0x55d5dd8752a0.

### Running cost per 1M executions — General VM (4 vCPU, 16 GB)

Batch tasks: cost of running the program one million times. `http`: cost of serving one million requests. See [config/costs.json](../config/costs.json).

| Language | Variant | hello | primes | matmul | sort | wordfreq | fileio | image | http | json | csv | fswalk | gunzip | ui-window | ui-list | biz-desktop | biz-web | photo-edit | orders-api | invoice | log-analyzer | spreadsheet | chat-server | backup-sync | sensor-decode |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| x86-64 Assembly | NASM elf64 + gcc link | $0.0046 | $0.860 | $0.102 | $1.25 | $0.991 | $0.756 | $0.135 | $0.0001 | $0.925 | $0.935 | $0.155 | $2.02 | $0.011 | — | — | $0.0002 | $0.357 | $0.0001 | $2.29 | $3.10 | $2.15 | $0.0002 | $3.73 | $1.91 |
| C | GCC -O2 | $0.0040 | $0.718 | $0.111 | $2.35 | $1.29 | $0.750 | $0.129 | $0.0002 | $1.20 | $0.700 | $0.112 | $2.16 | $0.011 | — | — | $0.0002 | $0.650 | $0.0002 | $2.76 | $3.24 | $2.15 | $0.0002 | $3.39 | $2.27 |
| C | Clang -O2 | $0.0046 | $0.653 | $0.060 | $2.36 | $1.32 | $0.753 | $0.140 | $0.0002 | $1.05 | $0.718 | $0.116 | $2.22 | $0.011 | — | — | $0.0002 | $0.392 | $0.0002 | $2.55 | $3.18 | $2.03 | $0.0002 | $3.44 | $2.08 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $1.86 | $2.44 | $2.39 | — | $2.63 | — | — | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | — | — | — | — | $0.0003 | — | — | — | — | — | — | — | $0.0002 | — | $0.0002 | — | — | — | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — | — | — | — | $2.60 | — | — | — | — | — | — | — | — | — | — | $3.14 | — | — | — | — |
| C | libvips (third-party, 1 package) | — | — | — | — | — | — | $0.480 | — | — | — | — | — | — | — | — | — | $1.28 | — | — | — | — | — | — | — |
| C++ | g++ -O2 | $0.0079 | $0.805 | $0.131 | $1.28 | $1.86 | $0.750 | $0.169 | $0.0002 | $2.86 | $1.37 | $0.242 | $2.84 | $0.017 | — | — | $0.0004 | $0.747 | $0.0004 | $4.48 | $46.95 | $3.54 | $0.0005 | $4.24 | $2.47 |
| C++ | clang++ -O2 | $0.0076 | $0.646 | $0.060 | $1.29 | $1.72 | $0.749 | $0.176 | $0.0002 | $3.34 | $1.80 | $0.240 | $3.37 | $0.015 | — | — | $0.0004 | $0.587 | $0.0004 | $4.91 | $37.83 | $3.71 | $0.0005 | $5.25 | $2.17 |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — | — | — | — | $4.62 | $1.24 | — | — | — | — | — | — | — | — | $5.39 | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — | — | — | $0.0003 | — | — | — | — | — | — | — | $0.0005 | — | $0.0004 | — | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 2 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $0.198 | $0.373 | $0.386 | — | $0.904 | — | — | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — | — | $0.137 | — | — | — | — | — | — | — | — | — | $0.418 | — | — | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | — | — | — | — | $0.0004 | — | — | — | — | — | — | — | $0.0005 | — | $0.0004 | — | — | — | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $0.541 | $0.902 | $0.802 | — | $1.35 | — | — | — | — | — | — | — |
| Rust | rustc -C opt-level=3 (= cargo --release) | $0.0049 | $0.834 | $0.069 | $0.445 | $1.50 | $0.742 | $0.127 | $0.0002 | $2.39 | $1.14 | $0.136 | $2.57 | $0.011 | — | — | $0.0005 | $0.384 | $0.0006 | $5.77 | $3.39 | $3.10 | $0.0004 | $3.50 | $2.11 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | $0.0051 | $0.834 | $0.072 | $0.435 | $1.51 | $0.743 | $0.133 | $0.0002 | $2.40 | $1.14 | $0.132 | $2.55 | $0.011 | — | — | $0.0006 | $0.411 | $0.0006 | $6.00 | $3.31 | $3.13 | $0.0004 | $3.44 | $2.08 |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — | — | — | — | $1.12 | $1.23 | — | — | — | — | — | — | — | — | $9.01 | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $15.85 | — | — | — | — |
| Rust | axum + tokio (third-party, 55 packages) | — | — | — | — | — | — | — | $0.0004 | — | — | — | — | — | — | — | $0.0005 | — | $0.0005 | — | — | — | — | — | — |
| Rust | eframe/egui (third-party, 281 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $1.12 | $1.32 | $1.69 | — | $1.94 | — | — | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — | — | $0.157 | — | — | — | — | — | — | — | — | — | $0.403 | — | — | — | — | — | — | — |
| Rust | actix-web (third-party, 105 packages) | — | — | — | — | — | — | — | $0.0004 | — | — | — | — | — | — | — | $0.0005 | — | $0.0004 | — | — | — | — | — | — |
| Rust | iced (third-party, 246 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $1.50 | $18.75 | $2.24 | — | $1.84 | — | — | — | — | — | — | — |
| Go | Go (gc) go build | $0.011 | $0.811 | $0.142 | $1.61 | $2.14 | $0.758 | $0.413 | $0.0004 | $2.48 | $1.20 | $0.300 | $2.35 | — | — | — | $0.0014 | — | $0.0006 | $6.76 | $19.71 | $9.34 | $0.0002 | $2.56 | $2.86 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | $0.011 | $0.719 | $0.113 | $1.56 | $2.07 | $0.756 | $0.409 | $0.0004 | $2.49 | $1.17 | $0.309 | $2.32 | — | — | — | $0.0014 | — | $0.0005 | $6.50 | $19.54 | $8.98 | $0.0002 | $2.51 | $2.84 |
| Go | Gin (third-party, 19 packages) | — | — | — | — | — | — | — | $0.0004 | — | — | — | — | — | — | — | $0.0014 | — | $0.0006 | — | — | — | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $19.41 | — | — | — | — | — |
| Go | Fyne (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $1.37 | $1.54 | $2.01 | — | $2.18 | — | — | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | — | — | — | — | $0.0004 | — | — | — | — | — | — | — | $0.0016 | — | $0.0006 | — | — | — | — | — | — |
| Swift | swiftc -O | $0.017 | $1.39 | $0.579 | $2.46 | $3.51 | $0.811 | $0.382 | $0.0004 | $6.13 | $4.62 | $1.43 | $3.26 | $0.051 | — | — | $0.0009 | $0.679 | $0.0007 | $11.58 | $75.90 | $6.59 | $0.0004 | $5.28 | $7.52 |
| Swift | swiftc -O -static-stdlib | $0.011 | $1.23 | $0.498 | $2.42 | $3.19 | $0.775 | $0.343 | $0.0004 | $5.45 | $4.06 | $1.38 | $3.17 | $0.023 | — | — | $0.0009 | $0.623 | $0.0006 | $11.18 | $73.17 | $5.96 | $0.0004 | $5.17 | $4.53 |
| Swift | Vapor (third-party, 29 packages) | — | — | — | — | — | — | — | $0.0021 | — | — | — | — | — | — | — | — | — | $0.0022 | — | — | — | — | — | — |
| Swift | Hummingbird (third-party, 24 packages) | — | — | — | — | — | — | — | $0.0024 | — | — | — | — | — | — | — | $0.0031 | — | $0.0026 | — | — | — | — | — | — |
| Objective-C | clang -O2 + GNUstep Base | $0.107 | $0.767 | $0.169 | $12.34 | $7.99 | $0.901 | $0.274 | $0.0004 | — | $2.76 | $0.891 | $2.80 | $0.740 | $1.44 | $1.27 | $0.0009 | $1.03 | $0.0008 | $11.64 | $41.00 | $2.59 | $0.0004 | $4.52 | $2.09 |
| Fortran | GNU Fortran -O2 | $0.0057 | $0.808 | $0.106 | $1.38 | $1.35 | $0.761 | $0.147 | $0.0002 | $1.49 | $0.804 | $0.235 | $3.19 | $0.012 | — | — | $0.0002 | $0.534 | $0.0002 | $4.06 | $6.08 | $3.13 | $0.0003 | $4.42 | $2.75 |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — | — | — | — | $9.21 | — | — | — | — | — | — | — | — | — | $18.71 | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | — | — | — | — | — | — | — | — | — | — | — | — | $2.16 | $2.68 | $2.44 | — | $2.69 | — | — | — | — | — | — | — |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | $0.162 | $1.02 | $0.386 | $1.61 | $2.33 | $1.02 | $0.522 | $0.0009 | $4.01 | $2.83 | $0.702 | $1.32 | — | — | — | $0.0016 | — | $0.0016 | $25.34 | $17.06 | $12.18 | $0.0004 | $2.17 | $2.73 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | $0.011 | $0.795 | $0.138 | $1.87 | $1.96 | $0.756 | $0.170 | $0.0006 | $1.93 | $1.95 | $0.244 | $1.15 | — | — | — | $0.0009 | — | $0.0008 | $20.30 | $12.37 | $6.63 | $0.0002 | $1.82 | $2.73 |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $2.11 | — | — | — | — | — | — | — | — | $24.25 | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $6.90 | $8.35 | $10.32 | — | $7.32 | — | — | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — | — | $0.953 | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | $0.172 | $1.05 | $0.450 | $1.58 | $4.03 | $0.997 | $0.559 | $0.0011 | $4.02 | $26.41 | $0.712 | $1.57 | — | — | — | $0.0016 | — | $0.0015 | $26.67 | $20.56 | $14.09 | $0.0003 | $2.57 | $3.75 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | $0.011 | $0.870 | $0.250 | $1.94 | $3.82 | $0.766 | $0.216 | $0.0007 | $1.93 | $19.00 | $0.257 | $1.31 | — | — | — | $0.0009 | — | $0.0007 | $21.37 | $18.38 | $7.70 | $0.0003 | $1.85 | $3.26 |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $2.01 | — | — | — | — | — | — | — | — | $24.45 | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $6.72 | $8.40 | $10.47 | — | $7.79 | — | — | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — | — | $0.962 | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — |
| Java | OpenJDK HotSpot | $0.252 | $1.28 | $0.986 | $7.92 | $4.99 | $1.23 | $1.34 | $0.0036 | $13.16 | $7.98 | $2.17 | $2.34 | $3.33 | $5.34 | $15.09 | $0.0032 | $6.24 | $0.0037 | $21.18 | $25.52 | $26.14 | $0.0009 | $9.83 | $4.79 |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — | — | — | — | — | — | — | — | $2.48 | $4.97 | $16.44 | — | $5.70 | — | — | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — | — | — | — | $13.62 | $8.05 | — | — | — | — | — | — | — | — | $22.72 | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $15.40 | — | — | — | — | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | — | — | — | — | $0.018 | — | — | — | — | — | — | — | $0.011 | — | $0.015 | — | — | — | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $11.16 | $14.97 | $25.62 | — | $9.52 | — | — | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — | — | $3.15 | — | — | — | — | — | — | — | — | — | $7.22 | — | — | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | — | — | — | — | $0.014 | — | — | — | — | — | — | — | $0.0095 | — | $0.013 | — | — | — | — | — | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $6.13 | $8.34 | $12.59 | — | $9.02 | — | — | — | — | — | — | — |
| Kotlin | Kotlin/JVM (HotSpot) | $0.617 | $1.44 | $1.15 | $8.01 | $4.71 | $1.26 | $1.30 | $0.0037 | $18.59 | $9.19 | $2.58 | $2.43 | $3.59 | $5.83 | $14.85 | $0.0034 | $6.03 | $0.0037 | $22.00 | $25.86 | $28.46 | $0.0009 | $11.32 | $4.68 |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — | — | — | — | — | — | — | — | $2.63 | $5.19 | $15.87 | — | $5.98 | — | — | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — | — | — | — | $21.29 | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — | — | — | — | — | $8.77 | — | — | — | — | — | — | — | — | $25.40 | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $14.21 | — | — | — | — | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | — | — | — | — | $0.019 | — | — | — | — | — | — | — | $0.011 | — | $0.016 | — | — | — | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $14.75 | $19.59 | $35.47 | — | $15.15 | — | — | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — | — | $2.96 | — | — | — | — | — | — | — | — | — | $7.74 | — | — | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | — | — | — | — | $0.014 | — | — | — | — | — | — | — | $0.012 | — | $0.013 | — | — | — | — | — | — |
| JavaScript | Node.js | $0.218 | $1.35 | $0.720 | $8.26 | $5.59 | $1.12 | $0.715 | $0.0011 | $2.89 | $3.62 | $0.714 | $2.18 | $0.321 | — | — | $0.0011 | $1.80 | $0.0011 | $20.07 | $12.51 | $12.91 | $0.0005 | $2.67 | $4.30 |
| JavaScript | Deno | $0.147 | $1.24 | $0.629 | $8.32 | $5.83 | $1.17 | $0.683 | $0.0009 | $3.49 | $3.78 | $1.44 | $2.53 | $0.379 | — | — | $0.0010 | $1.65 | $0.0009 | $19.20 | $11.68 | $11.78 | $0.0006 | $3.81 | $3.97 |
| JavaScript | Bun | $0.032 | $1.07 | $0.453 | $5.13 | $5.06 | $0.938 | $0.607 | $0.0008 | $2.30 | $2.95 | $0.354 | $1.82 | $0.085 | — | — | $0.0010 | $2.69 | $0.0009 | $20.90 | $10.86 | $13.63 | $0.0010 | $2.07 | $3.37 |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0013 | — | — | — | — | — | — | — | $0.0015 | — | $0.0015 | — | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0012 | — | — | — | — | — | — | — | $0.0014 | — | $0.0014 | — | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0011 | — | — | — | — | — | — | — | $0.0014 | — | $0.0013 | — | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $10.40 | — | — | — | — | — | — | — | — | $32.19 | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $10.21 | — | — | — | — | — | — | — | — | $33.10 | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $10.40 | — | — | — | — | — | — | — | — | $33.65 | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $1.68 | $2.22 | $2.16 | — | $2.91 | — | — | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.46 | — | — | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.28 | — | — | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.42 | — | — | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0014 | — | — | — | — | — | — | — | $0.0014 | — | $0.0013 | — | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0012 | — | — | — | — | — | — | — | $0.0013 | — | $0.0013 | — | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0012 | — | — | — | — | — | — | — | $0.0013 | — | $0.0013 | — | — | — | — | — | — |
| TypeScript | Node.js (type stripping) | $0.525 | $1.70 | $1.11 | $8.70 | $5.92 | $1.42 | $1.03 | $0.0011 | $3.43 | $4.11 | $1.16 | $2.54 | $1.10 | — | — | $0.0012 | $2.76 | $0.0012 | $20.11 | $12.94 | $13.93 | $0.0005 | $3.07 | $4.88 |
| TypeScript | Deno | $0.132 | $1.39 | $0.670 | $8.57 | $5.84 | $1.14 | $0.653 | $0.0009 | $3.61 | $3.89 | $1.45 | $2.56 | $0.404 | — | — | $0.0010 | $1.66 | $0.0010 | $19.44 | $11.78 | $12.13 | $0.0005 | $3.85 | $3.96 |
| TypeScript | Bun | $0.033 | $1.06 | $0.413 | $5.18 | $5.65 | $0.832 | $0.529 | $0.0008 | $2.25 | $3.04 | $0.337 | $1.82 | $0.089 | — | — | $0.0010 | $2.71 | $0.0009 | $20.47 | $10.85 | $14.11 | $0.0011 | $1.96 | $3.34 |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0014 | — | — | — | — | — | — | — | $0.0016 | — | $0.0017 | — | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0013 | — | — | — | — | — | — | — | $0.0014 | — | $0.0013 | — | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0012 | — | — | — | — | — | — | — | $0.0014 | — | $0.0013 | — | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $11.79 | — | — | — | — | — | — | — | — | $33.93 | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $10.19 | — | — | — | — | — | — | — | — | $32.78 | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $10.46 | — | — | — | — | — | — | — | — | $34.25 | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $2.08 | $2.57 | $2.60 | — | $3.38 | — | — | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.15 | — | — | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.35 | — | — | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.32 | — | — | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0014 | — | — | — | — | — | — | — | $0.0015 | — | $0.0015 | — | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0012 | — | — | — | — | — | — | — | $0.0013 | — | $0.0012 | — | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0012 | — | — | — | — | — | — | — | $0.0013 | — | $0.0013 | — | — | — | — | — | — |
| Common Lisp | SBCL --script | $0.037 | $1.31 | $0.611 | $10.38 | $4.72 | $0.941 | $0.621 | $0.0006 | $7.41 | $5.41 | $1.41 | $5.74 | $0.280 | — | — | $0.0012 | $1.99 | $0.0010 | $20.03 | $25.38 | $13.57 | $0.0004 | $12.58 | $5.04 |
| Common Lisp | SBCL executable image | $0.019 | $1.18 | $0.457 | $10.18 | $4.56 | $0.859 | $0.339 | $0.0005 | $6.83 | $5.07 | $1.25 | $5.16 | $0.029 | — | — | $0.0012 | $1.26 | $0.0009 | $19.49 | $24.21 | $11.73 | $0.0003 | $11.79 | $4.40 |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — | — | — | — | $22.47 | $75.67 | — | — | — | — | — | — | — | — | $96.45 | $33.05 | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | — | — | — | — | $0.0013 | — | — | — | — | — | — | — | $0.0015 | — | $0.0013 | — | — | — | — | — | — |
| Common Lisp | McCLIM (third-party, 45 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $2.63 | $5.55 | $5.18 | — | $5.54 | — | — | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — | — | $0.843 | — | — | — | — | — | — | — | — | — | $2.15 | — | — | — | — | — | — | — |
| Haskell | GHC -O2 | $0.016 | $0.691 | $0.321 | $49.07 | $16.41 | $0.936 | $0.698 | $0.0003 | $7.97 | $2.38 | $0.608 | $3.81 | $0.027 | — | — | $0.0005 | $0.966 | $0.0003 | $26.61 | $31.48 | $28.81 | $0.0003 | $12.63 | $4.07 |
| Haskell | aeson + cassava + regex-tdfa (third-party, 55 packages) | — | — | — | — | — | — | — | — | $7.58 | $6.20 | — | — | — | — | — | — | — | — | $38.76 | $247 | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 125 packages) | — | — | — | — | — | — | — | $0.0010 | — | — | — | — | — | — | — | $0.0016 | — | $0.0010 | — | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 69 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $1.99 | $2.67 | $2.98 | — | $2.89 | — | — | — | — | — | — | — |
| Python | CPython | $0.117 | $3.58 | $4.35 | $10.18 | $9.31 | $22.02 | $4.83 | $0.0010 | $5.75 | $5.99 | $0.438 | $24.68 | $0.573 | $1.53 | $1.10 | $0.0045 | $13.75 | $0.0045 | $21.80 | $22.79 | $51.63 | $0.0050 | $2.33 | $181 |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — | — | — | — | — | — | — | — | $0.304 | — | — | — | $18.67 | — | — | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | — | — | — | — | $0.0032 | — | — | — | — | — | — | — | $0.0038 | — | $0.0031 | — | — | — | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | — | — | — | — | $0.0055 | — | — | — | — | — | — | — | $0.0065 | — | $0.0057 | — | — | — | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | — | — | — | — | $0.0055 | — | — | — | — | — | — | — | $0.0078 | — | $0.0059 | — | — | — | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.54 | — | — | — | — | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $1.09 | $1.71 | $1.87 | — | $14.18 | — | — | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — | — | — | — | — | $10.61 | — | — | — | — | — | — | — | — | $44.18 | $61.61 | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — | — | $5.45 | — | — | — | — | — | — | — | — | — | $14.29 | — | — | — | — | — | — | — |
| PHP | PHP (Zend VM, no JIT) | $0.085 | $3.77 | $2.67 | $6.46 | $4.39 | $11.93 | $4.64 | $0.0003 | $4.13 | $12.50 | $0.315 | $14.26 | $0.096 | — | — | $0.0003 | $10.09 | $0.0002 | $15.32 | $11.27 | $26.10 | $0.0001 | $4.00 | $56.37 |
| PHP | PHP + OPcache tracing JIT | $0.095 | $2.55 | $0.728 | $6.43 | $3.97 | $9.63 | $3.67 | $0.0002 | $4.19 | $12.22 | $0.337 | $11.80 | $0.120 | — | — | $0.0003 | $6.99 | $0.0002 | $12.82 | $10.07 | $19.54 | $0.0001 | $4.03 | $18.44 |
| PHP | Laravel (third-party, 75 packages) | — | — | — | — | — | — | — | $0.020 | — | — | — | — | — | — | — | $0.023 | — | $0.023 | — | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $17.40 | — | — | — | — | — | — | — | — | $42.22 | — | — | — | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | — | — | — | — | — | — | $5.01 | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | — | — | — | — | $0.0050 | — | — | — | — | — | — | — | $0.0072 | — | $0.0069 | — | — | — | — | — | — |
| Perl | perl | $0.024 | $16.30 | $7.71 | $7.33 | $8.31 | $18.30 | $7.17 | $0.0005 | $27.76 | $19.45 | $0.274 | $1.59 | — | — | — | $0.0009 | — | $0.0006 | $33.29 | $26.09 | $73.12 | $0.0003 | $4.05 | $251 |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $6.05 | — | — | — | — | — | — | — | — | $37.24 | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | — | — | — | — | $0.0045 | — | — | — | — | — | — | — | $0.0056 | — | $0.0055 | — | — | — | — | — | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $0.839 | $1.58 | $1.69 | — | — | — | — | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.96 | — | — | — | — | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — | — | $7.55 | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | — | — | — | — | $0.0050 | — | — | — | — | — | — | — | $0.0060 | — | $0.0053 | — | — | — | — | — | — |
| Lua | Lua (PUC-Rio) | $0.0063 | $12.22 | $2.97 | $6.42 | $5.50 | $5.93 | $2.54 | — | $22.35 | $14.71 | — | $39.39 | — | — | — | — | — | — | $61.87 | $23.41 | $40.32 | — | — | $68.34 |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — | — | — | — | $4.97 | $24.19 | — | — | — | — | — | — | — | — | $57.20 | $19.23 | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | — | — | — | — | $0.0005 | — | — | — | — | — | — | — | $0.0009 | — | $0.0006 | — | — | — | — | — | — |
| R | Rscript | $0.999 | $5.28 | $3.15 | $9.63 | $20.78 | $396 | $4.55 | $0.0017 | $101 | $12.01 | $2.74 | $4.52 | $1.81 | $10.22 | $6.50 | $0.0057 | $15.16 | $0.0034 | $47.21 | $46.84 | $181 | $0.0007 | $5.32 | $52.42 |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — | — | — | — | $172 | $12.09 | — | — | — | — | — | — | — | — | $52.05 | $39.90 | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | — | — | — | — | $0.011 | — | — | — | — | — | — | — | $0.016 | — | $0.014 | — | — | — | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $10.83 | — | — | — | — | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — | — | $6.25 | — | — | — | — | — | — | — | — | — | $14.59 | — | — | — | — | — | — | — |

## Machine: `windows-x86-64-intel-core-i9-14900kf`

Intel(R) Core(TM) i9-14900KF · 32 logical cores · 63.8 GB RAM · Microsoft Windows 10.0.26300 (x86_64) · 5 measured runs + 1 warm-up · input size `default` · updated 2026-12-11

### Wall time (median)

geo-mean × = geometric mean over all 24 tasks of the row's time ÷ the fastest time.

| Language | Variant | hello | primes | matmul | sort | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 17 ms ×1.0 | 90 ms ×1.4 | 23 ms ×1.1 | 47 ms ×1.0 | ×1.4 |
| C | MSVC /O2 | 18 ms ×1.0 | 69 ms ×1.1 | 22 ms ×1.0 | 173 ms ×3.7 | ×1.4 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 18 ms ×1.0 | 90 ms ×1.4 | 23 ms ×1.1 | 47 ms ×1.0 | ×1.4 |
| C | Clang -O2 (MSVC target) | 17 ms ×1.0 | 65 ms ×1.0 | 22 ms ×1.0 | 182 ms ×3.9 | ×1.4 |
| C | GCC -O2 (MinGW-w64, static) | 17 ms ×1.0 | 72 ms ×1.1 | 21 ms ×1.0 | 205 ms ×4.4 | ×1.4 |
| x86-64 Assembly | NASM win64 + gcc link | 18 ms ×1.0 | 78 ms ×1.2 | 28 ms ×1.3 | 111 ms ×2.3 | ×1.4 |
| Fortran | GNU Fortran -O2 | 19 ms ×1.1 | 72 ms ×1.1 | 26 ms ×1.2 | 121 ms ×2.6 | ×1.5 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 20 ms ×1.1 | 66 ms ×1.0 | 26 ms ×1.2 | 135 ms ×2.9 | ×1.6 |
| Go | Go (gc) go build | 20 ms ×1.2 | 69 ms ×1.1 | 27 ms ×1.3 | 134 ms ×2.9 | ×1.6 |
| C++ | g++ -O2 (MinGW-w64, static) | 17 ms ×1.0 | 72 ms ×1.1 | 21 ms ×1.0 | 111 ms ×2.4 | ×1.7 |
| C++ | clang++ -O2 (MSVC target) | 18 ms ×1.1 | 66 ms ×1.0 | 23 ms ×1.1 | 132 ms ×2.8 | ×1.8 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 25 ms ×1.5 | 76 ms ×1.2 | 32 ms ×1.5 | 158 ms ×3.4 | ×1.8 |
| C++ | MSVC /O2 | 17 ms ×1.0 | 71 ms ×1.1 | 25 ms ×1.2 | 135 ms ×2.9 | ×1.8 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 27 ms ×1.6 | 86 ms ×1.3 | 45 ms ×2.1 | 161 ms ×3.4 | ×2.2 |
| TypeScript | Bun | 28 ms ×1.6 | 99 ms ×1.5 | 50 ms ×2.3 | 377 ms ×8.0 | ×2.2 |
| JavaScript | Bun | 28 ms ×1.6 | 101 ms ×1.6 | 55 ms ×2.6 | 375 ms ×8.0 | ×2.3 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 47 ms ×2.8 | 117 ms ×1.8 | 65 ms ×3.0 | 159 ms ×3.4 | ×2.6 |
| JavaScript | Node.js | 49 ms ×2.9 | 123 ms ×1.9 | 115 ms ×5.4 | 579 ms ×12 | ×2.7 |
| Swift | swiftc -O -static-stdlib | 33 ms ×2.0 | 113 ms ×1.7 | 63 ms ×3.0 | 193 ms ×4.1 | ×2.8 |
| Swift | swiftc -O | 25 ms ×1.5 | 140 ms ×2.2 | 88 ms ×4.1 | 194 ms ×4.1 | ×2.9 |
| Common Lisp | SBCL executable image | 38 ms ×2.2 | 98 ms ×1.5 | 70 ms ×3.3 | 944 ms ×20 | ×3.0 |
| TypeScript | Node.js (type stripping) | 77 ms ×4.5 | 153 ms ×2.4 | 112 ms ×5.3 | 632 ms ×13 | ×3.0 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 56 ms ×3.3 | 119 ms ×1.8 | 77 ms ×3.6 | 159 ms ×3.4 | ×3.0 |
| Common Lisp | SBCL --script | 40 ms ×2.3 | 142 ms ×2.2 | 81 ms ×3.8 | 974 ms ×21 | ×3.4 |
| JavaScript | Deno | 56 ms ×3.3 | 160 ms ×2.5 | 116 ms ×5.4 | 638 ms ×14 | ×3.5 |
| TypeScript | Deno | 60 ms ×3.5 | 156 ms ×2.4 | 116 ms ×5.4 | 632 ms ×13 | ×3.5 |
| Java | OpenJDK HotSpot | 58 ms ×3.4 | 123 ms ×1.9 | 90 ms ×4.2 | 587 ms ×12 | ×3.6 |
| Haskell | GHC -O2 | 25 ms ×1.5 | 73 ms ×1.1 | 46 ms ×2.2 | 3.50 s ×74 | ×3.6 |
| Kotlin | Kotlin/JVM (HotSpot) | 83 ms ×4.9 | 125 ms ×1.9 | 101 ms ×4.7 | 602 ms ×13 | ×3.9 |
| PHP | PHP + OPcache tracing JIT | 48 ms ×2.8 | 302 ms ×4.6 | 86 ms ×4.0 | 473 ms ×10 | ×4.8 |
| PHP | PHP (Zend VM, no JIT) | 41 ms ×2.4 | 559 ms ×8.6 | 378 ms ×18 | 507 ms ×11 | ×6.0 |
| Python | CPython | 33 ms ×1.9 | 265 ms ×4.1 | 454 ms ×21 | 948 ms ×20 | ×7.3 |
| Lua | Lua (PUC-Rio) | 18 ms ×1.0 | 536 ms ×8.2 | 239 ms ×11 | 626 ms ×13 | ×11 |
| R | Rscript | 116 ms ×6.8 | 395 ms ×6.1 | 284 ms ×13 | 441 ms ×9.4 | ×12 |
| Perl | perl | 29 ms ×1.7 | 2.28 s ×35 | 1.11 s ×52 | 777 ms ×17 | ×12 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — |
| C | libcurl (third-party, 10 packages) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — |
| C | libvips (third-party, 36 packages) | — | — | — | — | — |
| C++ | MFC, MSVC /O2 (static) | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 1 package) | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 54 packages) | — | — | — | — | — |
| Rust | eframe/egui (third-party, 180 packages) | — | — | — | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 72 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — |
| Rust | actix-web (third-party, 104 packages) | — | — | — | — | — |
| Rust | iced (third-party, 165 packages) | — | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 25 packages) | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | — | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | — | — | — | — | — |
| C# | WPF, .NET 11 (CoreCLR JIT) | — | — | — | — | — |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) (first-party, 1 package) | — | — | — | — | — |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) (first-party, 10 packages) | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | — | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | — | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | — | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 131 packages) | — | — | — | — | — |
| Haskell | http-client (third-party, 24 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | — | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | — | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | — | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | — | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | — | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | — | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — |

| Language | Variant | wordfreq | fileio | image | http | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 143 ms ×1.2 | 81 ms ×1.1 | 26 ms ×1.1 | 410 ms ×1.0 | ×1.4 |
| C | MSVC /O2 | 136 ms ×1.1 | 74 ms ×1.0 | 26 ms ×1.0 | 427 ms ×1.1 | ×1.4 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 141 ms ×1.2 | 81 ms ×1.1 | 26 ms ×1.1 | 405 ms ×1.0 | ×1.4 |
| C | Clang -O2 (MSVC target) | 138 ms ×1.1 | 81 ms ×1.1 | 26 ms ×1.0 | 429 ms ×1.1 | ×1.4 |
| C | GCC -O2 (MinGW-w64, static) | 138 ms ×1.1 | 81 ms ×1.1 | 25 ms ×1.0 | 408 ms ×1.0 | ×1.4 |
| x86-64 Assembly | NASM win64 + gcc link | 121 ms ×1.0 | 83 ms ×1.1 | 33 ms ×1.3 | 409 ms ×1.0 | ×1.4 |
| Fortran | GNU Fortran -O2 | 142 ms ×1.2 | 83 ms ×1.1 | 29 ms ×1.1 | 455 ms ×1.1 | ×1.5 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 178 ms ×1.5 | 84 ms ×1.1 | 47 ms ×1.9 | 425 ms ×1.1 | ×1.6 |
| Go | Go (gc) go build | 180 ms ×1.5 | 83 ms ×1.1 | 47 ms ×1.9 | 453 ms ×1.1 | ×1.6 |
| C++ | g++ -O2 (MinGW-w64, static) | 154 ms ×1.3 | 80 ms ×1.1 | 28 ms ×1.1 | 405 ms ×1.0 | ×1.7 |
| C++ | clang++ -O2 (MSVC target) | 150 ms ×1.2 | 90 ms ×1.2 | 30 ms ×1.2 | 396 ms ×1.0 | ×1.8 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 184 ms ×1.5 | 88 ms ×1.2 | 34 ms ×1.4 | 426 ms ×1.1 | ×1.8 |
| C++ | MSVC /O2 | 198 ms ×1.6 | 84 ms ×1.1 | 30 ms ×1.2 | 409 ms ×1.0 | ×1.8 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 312 ms ×2.6 | 89 ms ×1.2 | 42 ms ×1.7 | 405 ms ×1.0 | ×2.2 |
| TypeScript | Bun | 401 ms ×3.3 | 94 ms ×1.3 | 53 ms ×2.1 | 506 ms ×1.3 | ×2.2 |
| JavaScript | Bun | 393 ms ×3.2 | 96 ms ×1.3 | 95 ms ×3.8 | 542 ms ×1.4 | ×2.3 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 224 ms ×1.8 | 133 ms ×1.8 | 75 ms ×3.0 | 453 ms ×1.1 | ×2.6 |
| JavaScript | Node.js | 427 ms ×3.5 | 127 ms ×1.7 | 77 ms ×3.1 | 458 ms ×1.2 | ×2.7 |
| Swift | swiftc -O -static-stdlib | 277 ms ×2.3 | 114 ms ×1.5 | 50 ms ×2.0 | 458 ms ×1.2 | ×2.8 |
| Swift | swiftc -O | 277 ms ×2.3 | 105 ms ×1.4 | 57 ms ×2.3 | 464 ms ×1.2 | ×2.9 |
| Common Lisp | SBCL executable image | 302 ms ×2.5 | 117 ms ×1.6 | 63 ms ×2.5 | 473 ms ×1.2 | ×3.0 |
| TypeScript | Node.js (type stripping) | 458 ms ×3.8 | 147 ms ×2.0 | 101 ms ×4.0 | 517 ms ×1.3 | ×3.0 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 371 ms ×3.1 | 124 ms ×1.7 | 84 ms ×3.3 | 464 ms ×1.2 | ×3.0 |
| Common Lisp | SBCL --script | 307 ms ×2.5 | 122 ms ×1.6 | 73 ms ×2.9 | 493 ms ×1.2 | ×3.4 |
| JavaScript | Deno | 482 ms ×4.0 | 162 ms ×2.2 | 117 ms ×4.6 | 847 ms ×2.1 | ×3.5 |
| TypeScript | Deno | 488 ms ×4.0 | 160 ms ×2.2 | 117 ms ×4.7 | 844 ms ×2.1 | ×3.5 |
| Java | OpenJDK HotSpot | 305 ms ×2.5 | 122 ms ×1.7 | 95 ms ×3.8 | 651 ms ×1.6 | ×3.6 |
| Haskell | GHC -O2 | 1.24 s ×10 | 115 ms ×1.6 | 59 ms ×2.3 | 453 ms ×1.1 | ×3.6 |
| Kotlin | Kotlin/JVM (HotSpot) | 303 ms ×2.5 | 132 ms ×1.8 | 107 ms ×4.3 | 700 ms ×1.8 | ×3.9 |
| PHP | PHP + OPcache tracing JIT | 446 ms ×3.7 | 718 ms ×9.7 | 262 ms ×10 | 938 ms ×2.4 | ×4.8 |
| PHP | PHP (Zend VM, no JIT) | 491 ms ×4.0 | 1.18 s ×16 | 464 ms ×18 | 963 ms ×2.4 | ×6.0 |
| Python | CPython | 694 ms ×5.7 | 2.30 s ×31 | 450 ms ×18 | 911 ms ×2.3 | ×7.3 |
| Lua | Lua (PUC-Rio) | 506 ms ×4.2 | 456 ms ×6.2 | 193 ms ×7.7 | n/a | ×11 |
| R | Rscript | 2.03 s ×17 | 24.7 s ×336 | 303 ms ×12 | 1.26 s ×3.2 | ×12 |
| Perl | perl | 1.11 s ×9.1 | 2.94 s ×40 | 954 ms ×38 | 615 ms ×1.6 | ×12 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — |
| C | libcurl (third-party, 10 packages) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | 457 ms ×1.2 | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — |
| C | libvips (third-party, 36 packages) | — | — | 59 ms ×2.4 | — | — |
| C++ | MFC, MSVC /O2 (static) | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | 419 ms ×1.1 | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 1 package) | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | 36 ms ×1.4 | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | 451 ms ×1.1 | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 54 packages) | — | — | — | 423 ms ×1.1 | — |
| Rust | eframe/egui (third-party, 180 packages) | — | — | — | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 72 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | 29 ms ×1.2 | — | — |
| Rust | actix-web (third-party, 104 packages) | — | — | — | 426 ms ×1.1 | — |
| Rust | iced (third-party, 165 packages) | — | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | 449 ms ×1.1 | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 25 packages) | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | 427 ms ×1.1 | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | — | — | — | — | — |
| C# | WPF, .NET 11 (CoreCLR JIT) | — | — | — | — | — |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) (first-party, 1 package) | — | — | — | — | — |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) (first-party, 10 packages) | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | 113 ms ×4.5 | — | — |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | 127 ms ×5.0 | — | — |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | 1.80 s ×4.5 | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | 178 ms ×7.1 | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | 1.45 s ×3.7 | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | 1.92 s ×4.8 | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | 182 ms ×7.2 | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | 1.07 s ×2.7 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 563 ms ×1.4 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 978 ms ×2.5 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 583 ms ×1.5 | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 798 ms ×2.0 | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 1.02 s ×2.6 | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 746 ms ×1.9 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 601 ms ×1.5 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 996 ms ×2.5 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 601 ms ×1.5 | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 835 ms ×2.1 | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 1.01 s ×2.6 | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 697 ms ×1.8 | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | 707 ms ×1.8 | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | 98 ms ×3.9 | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | — | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 131 packages) | — | — | — | 524 ms ×1.3 | — |
| Haskell | http-client (third-party, 24 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | — | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | 1.67 s ×4.2 | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | 1.40 s ×3.5 | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | 1.54 s ×3.9 | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | 538 ms ×21 | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | 20.8 s ×53 | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | — | — | 641 ms ×25 | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | 4.79 s ×12 | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | 2.17 s ×5.5 | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | 1.02 s ×40 | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | 2.83 s ×7.1 | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | 485 ms ×1.2 | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | 3.48 s ×8.8 | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | 377 ms ×15 | — | — |

| Language | Variant | json | csv | fswalk | gunzip | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 239 ms ×2.3 | 110 ms ×1.3 | 49 ms ×1.0 | 217 ms ×2.0 | ×1.4 |
| C | MSVC /O2 | 111 ms ×1.1 | 87 ms ×1.0 | 60 ms ×1.2 | 194 ms ×1.8 | ×1.4 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 241 ms ×2.3 | 109 ms ×1.3 | 50 ms ×1.0 | 219 ms ×2.0 | ×1.4 |
| C | Clang -O2 (MSVC target) | 107 ms ×1.0 | 83 ms ×1.0 | 60 ms ×1.2 | 189 ms ×1.8 | ×1.4 |
| C | GCC -O2 (MinGW-w64, static) | 108 ms ×1.0 | 83 ms ×1.0 | 58 ms ×1.2 | 189 ms ×1.7 | ×1.4 |
| x86-64 Assembly | NASM win64 + gcc link | 103 ms ×1.0 | 92 ms ×1.1 | 52 ms ×1.0 | 179 ms ×1.7 | ×1.4 |
| Fortran | GNU Fortran -O2 | 123 ms ×1.2 | 84 ms ×1.0 | 57 ms ×1.2 | 262 ms ×2.4 | ×1.5 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 191 ms ×1.8 | 109 ms ×1.3 | 66 ms ×1.3 | 198 ms ×1.8 | ×1.6 |
| Go | Go (gc) go build | 190 ms ×1.8 | 108 ms ×1.3 | 65 ms ×1.3 | 196 ms ×1.8 | ×1.6 |
| C++ | g++ -O2 (MinGW-w64, static) | 338 ms ×3.3 | 122 ms ×1.5 | 233 ms ×4.7 | 213 ms ×2.0 | ×1.7 |
| C++ | clang++ -O2 (MSVC target) | 266 ms ×2.6 | 169 ms ×2.0 | 75 ms ×1.5 | 241 ms ×2.2 | ×1.8 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 160 ms ×1.5 | 174 ms ×2.1 | 50 ms ×1.0 | 108 ms ×1.0 | ×1.8 |
| C++ | MSVC /O2 | 293 ms ×2.8 | 188 ms ×2.3 | 75 ms ×1.5 | 231 ms ×2.1 | ×1.8 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 164 ms ×1.6 | 1.41 s ×17 | 56 ms ×1.1 | 126 ms ×1.2 | ×2.2 |
| TypeScript | Bun | 147 ms ×1.4 | 232 ms ×2.8 | 99 ms ×2.0 | 154 ms ×1.4 | ×2.2 |
| JavaScript | Bun | 153 ms ×1.5 | 235 ms ×2.8 | 99 ms ×2.0 | 153 ms ×1.4 | ×2.3 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 415 ms ×4.0 | 283 ms ×3.4 | 109 ms ×2.2 | 138 ms ×1.3 | ×2.6 |
| JavaScript | Node.js | 209 ms ×2.0 | 287 ms ×3.4 | 139 ms ×2.8 | 180 ms ×1.7 | ×2.7 |
| Swift | swiftc -O -static-stdlib | 1.18 s ×11 | 356 ms ×4.3 | 566 ms ×11 | 261 ms ×2.4 | ×2.8 |
| Swift | swiftc -O | 1.27 s ×12 | 362 ms ×4.3 | 574 ms ×12 | 269 ms ×2.5 | ×2.9 |
| Common Lisp | SBCL executable image | 495 ms ×4.8 | 381 ms ×4.6 | 602 ms ×12 | 394 ms ×3.7 | ×3.0 |
| TypeScript | Node.js (type stripping) | 253 ms ×2.4 | 317 ms ×3.8 | 166 ms ×3.4 | 208 ms ×1.9 | ×3.0 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 420 ms ×4.1 | 1.72 s ×21 | 119 ms ×2.4 | 163 ms ×1.5 | ×3.0 |
| Common Lisp | SBCL --script | 519 ms ×5.0 | 406 ms ×4.9 | 631 ms ×13 | 442 ms ×4.1 | ×3.4 |
| JavaScript | Deno | 282 ms ×2.7 | 332 ms ×4.0 | 534 ms ×11 | 294 ms ×2.7 | ×3.5 |
| TypeScript | Deno | 290 ms ×2.8 | 349 ms ×4.2 | 526 ms ×11 | 305 ms ×2.8 | ×3.5 |
| Java | OpenJDK HotSpot | 390 ms ×3.8 | 369 ms ×4.4 | 128 ms ×2.6 | 210 ms ×2.0 | ×3.6 |
| Haskell | GHC -O2 | 610 ms ×5.9 | 218 ms ×2.6 | 833 ms ×17 | 302 ms ×2.8 | ×3.6 |
| Kotlin | Kotlin/JVM (HotSpot) | 589 ms ×5.7 | 430 ms ×5.2 | 146 ms ×3.0 | 205 ms ×1.9 | ×3.9 |
| PHP | PHP + OPcache tracing JIT | 397 ms ×3.8 | 734 ms ×8.8 | 735 ms ×15 | 848 ms ×7.9 | ×4.8 |
| PHP | PHP (Zend VM, no JIT) | 362 ms ×3.5 | 772 ms ×9.3 | 725 ms ×15 | 1.34 s ×12 | ×6.0 |
| Python | CPython | 408 ms ×4.0 | 572 ms ×6.9 | 73 ms ×1.5 | 2.43 s ×23 | ×7.3 |
| Lua | Lua (PUC-Rio) | 1.93 s ×19 | 1.22 s ×15 | n/a | 2.81 s ×26 | ×11 |
| R | Rscript | 8.21 s ×79 | 963 ms ×12 | 689 ms ×14 | 339 ms ×3.1 | ×12 |
| Perl | perl | 2.92 s ×28 | 2.24 s ×27 | n/a | 215 ms ×2.0 | ×12 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — |
| C | libcurl (third-party, 10 packages) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | 301 ms ×2.9 | — | — | — | — |
| C | libvips (third-party, 36 packages) | — | — | — | — | — |
| C++ | MFC, MSVC /O2 (static) | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | 503 ms ×4.9 | 127 ms ×1.5 | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 1 package) | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | 109 ms ×1.1 | 122 ms ×1.5 | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 54 packages) | — | — | — | — | — |
| Rust | eframe/egui (third-party, 180 packages) | — | — | — | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 72 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — |
| Rust | actix-web (third-party, 104 packages) | — | — | — | — | — |
| Rust | iced (third-party, 165 packages) | — | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 25 packages) | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | — | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | 1.20 s ×12 | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | — | — | — | — | — |
| C# | WPF, .NET 11 (CoreCLR JIT) | — | — | — | — | — |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) (first-party, 1 package) | — | — | — | — | — |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) (first-party, 10 packages) | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | 212 ms ×2.5 | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | 221 ms ×2.7 | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | 435 ms ×4.2 | 401 ms ×4.8 | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | — | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | 698 ms ×6.8 | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | 437 ms ×5.2 | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | 728 ms ×8.7 | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | 794 ms ×9.5 | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | 758 ms ×9.1 | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | 809 ms ×9.7 | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | 805 ms ×9.7 | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | 789 ms ×9.5 | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 1.29 s ×13 | 5.49 s ×66 | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | — | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | 579 ms ×5.6 | 559 ms ×6.7 | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 131 packages) | — | — | — | — | — |
| Haskell | http-client (third-party, 24 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | — | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | 858 ms ×10 | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | — | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | 1.31 s ×16 | — | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | — | — |
| Perl | Text::CSV_XS (third-party, 1 package) | n/a | 686 ms ×8.2 | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | — | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | — | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 394 ms ×3.8 | 1.91 s ×23 | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | — | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 11.9 s ×115 | 1.02 s ×12 | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — |

| Language | Variant | ui-window | ui-list | biz-desktop | biz-web | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 81 ms ×1.5 | 536 ms ×4.0 | 162 ms ×1.1 | 1.08 s ×1.1 | ×1.4 |
| C | MSVC /O2 | 82 ms ×1.5 | 568 ms ×4.2 | 179 ms ×1.2 | 1.02 s ×1.0 | ×1.4 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 70 ms ×1.3 | 561 ms ×4.2 | 183 ms ×1.2 | 1.11 s ×1.1 | ×1.4 |
| C | Clang -O2 (MSVC target) | 77 ms ×1.4 | 517 ms ×3.8 | 207 ms ×1.4 | 1.03 s ×1.0 | ×1.4 |
| C | GCC -O2 (MinGW-w64, static) | 97 ms ×1.8 | 545 ms ×4.0 | 185 ms ×1.3 | 1.00 s ×1.0 | ×1.4 |
| x86-64 Assembly | NASM win64 + gcc link | 80 ms ×1.5 | 680 ms ×5.0 | 235 ms ×1.6 | 1.34 s ×1.4 | ×1.4 |
| Fortran | GNU Fortran -O2 | 72 ms ×1.3 | 627 ms ×4.6 | 147 ms ×1.0 | 1.07 s ×1.1 | ×1.5 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 58 ms ×1.0 | 583 ms ×4.3 | 157 ms ×1.1 | 1.27 s ×1.3 | ×1.6 |
| Go | Go (gc) go build | 81 ms ×1.5 | 565 ms ×4.2 | 183 ms ×1.2 | 1.29 s ×1.3 | ×1.6 |
| C++ | g++ -O2 (MinGW-w64, static) | 73 ms ×1.3 | 528 ms ×3.9 | 199 ms ×1.4 | 1.13 s ×1.1 | ×1.7 |
| C++ | clang++ -O2 (MSVC target) | 78 ms ×1.4 | 536 ms ×4.0 | 208 ms ×1.4 | 1.11 s ×1.1 | ×1.8 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 110 ms ×2.0 | 1.35 s ×10 | 420 ms ×2.9 | 1.14 s ×1.2 | ×1.8 |
| C++ | MSVC /O2 | 84 ms ×1.5 | 549 ms ×4.1 | 191 ms ×1.3 | 1.21 s ×1.2 | ×1.8 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 96 ms ×1.7 | 1.36 s ×10 | 445 ms ×3.0 | 1.14 s ×1.1 | ×2.2 |
| TypeScript | Bun | 81 ms ×1.5 | 618 ms ×4.6 | 185 ms ×1.3 | 1.35 s ×1.4 | ×2.2 |
| JavaScript | Bun | 73 ms ×1.3 | 627 ms ×4.6 | 175 ms ×1.2 | 1.34 s ×1.3 | ×2.3 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 163 ms ×2.9 | 1.41 s ×10 | 588 ms ×4.0 | 1.53 s ×1.5 | ×2.6 |
| JavaScript | Node.js | 102 ms ×1.8 | 723 ms ×5.4 | 228 ms ×1.6 | 1.11 s ×1.1 | ×2.7 |
| Swift | swiftc -O -static-stdlib | 55 ms ×1.0 | 620 ms ×4.6 | 170 ms ×1.2 | 1.32 s ×1.3 | ×2.8 |
| Swift | swiftc -O | 56 ms ×1.0 | 609 ms ×4.5 | 176 ms ×1.2 | 1.29 s ×1.3 | ×2.9 |
| Common Lisp | SBCL executable image | 74 ms ×1.3 | 645 ms ×4.8 | 187 ms ×1.3 | 1.37 s ×1.4 | ×3.0 |
| TypeScript | Node.js (type stripping) | 127 ms ×2.3 | 713 ms ×5.3 | 256 ms ×1.7 | 1.24 s ×1.2 | ×3.0 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 162 ms ×2.9 | 1.37 s ×10 | 545 ms ×3.7 | 1.47 s ×1.5 | ×3.0 |
| Common Lisp | SBCL --script | 98 ms ×1.8 | 661 ms ×4.9 | 283 ms ×1.9 | 1.49 s ×1.5 | ×3.4 |
| JavaScript | Deno | 144 ms ×2.6 | 659 ms ×4.9 | 232 ms ×1.6 | 1.49 s ×1.5 | ×3.5 |
| TypeScript | Deno | 141 ms ×2.5 | 660 ms ×4.9 | 247 ms ×1.7 | 1.57 s ×1.6 | ×3.5 |
| Java | OpenJDK HotSpot | 890 ms ×16 | 902 ms ×6.7 | 1.29 s ×8.8 | 1.45 s ×1.5 | ×3.6 |
| Haskell | GHC -O2 | 73 ms ×1.3 | 713 ms ×5.3 | 189 ms ×1.3 | 1.15 s ×1.2 | ×3.6 |
| Kotlin | Kotlin/JVM (HotSpot) | 897 ms ×16 | 920 ms ×6.8 | 1.31 s ×8.9 | 1.54 s ×1.6 | ×3.9 |
| PHP | PHP + OPcache tracing JIT | 96 ms ×1.7 | 721 ms ×5.3 | 217 ms ×1.5 | 1.72 s ×1.7 | ×4.8 |
| PHP | PHP (Zend VM, no JIT) | 94 ms ×1.7 | 684 ms ×5.1 | 201 ms ×1.4 | 1.67 s ×1.7 | ×6.0 |
| Python | CPython | 169 ms ×3.0 | 1.16 s ×8.6 | 732 ms ×5.0 | 2.72 s ×2.7 | ×7.3 |
| Lua | Lua (PUC-Rio) | n/a | n/a | n/a | n/a | ×11 |
| R | Rscript | 255 ms ×4.6 | 1.49 s ×11 | 1.01 s ×6.9 | 6.05 s ×6.1 | ×12 |
| Perl | perl | n/a | n/a | n/a | 1.55 s ×1.6 | ×12 |
| C | GTK 4 (third-party, 1 package) | 1.20 s ×22 | 1.13 s ×8.4 | 1.27 s ×8.6 | — | — |
| C | libcurl (third-party, 10 packages) | — | — | 174 ms ×1.2 | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | 1.08 s ×1.1 | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — |
| C | libvips (third-party, 36 packages) | — | — | — | — | — |
| C++ | MFC, MSVC /O2 (static) | 88 ms ×1.6 | 549 ms ×4.1 | 194 ms ×1.3 | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | 993 ms ×1.0 | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | 175 ms ×1.2 | — | — |
| C++ | Qt Widgets (third-party, 1 package) | 229 ms ×4.1 | 206 ms ×1.5 | 691 ms ×4.7 | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | 1.08 s ×1.1 | — |
| C++ | wxWidgets (third-party, 1 package) | 105 ms ×1.9 | 135 ms ×1.0 | 253 ms ×1.7 | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 54 packages) | — | — | — | 1.06 s ×1.1 | — |
| Rust | eframe/egui (third-party, 180 packages) | 632 ms ×11 | 587 ms ×4.3 | 655 ms ×4.5 | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 72 packages) | — | — | 192 ms ×1.3 | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — |
| Rust | actix-web (third-party, 104 packages) | — | — | — | 1.06 s ×1.1 | — |
| Rust | iced (third-party, 165 packages) | 976 ms ×18 | 3.83 s ×28 | 1.07 s ×7.3 | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | 1.22 s ×1.2 | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 25 packages) | 484 ms ×8.7 | 484 ms ×3.6 | 542 ms ×3.7 | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | 1.18 s ×1.2 | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | 1.32 s ×24 | 1.20 s ×8.9 | 1.41 s ×9.6 | — | — |
| C# | WPF, .NET 11 (CoreCLR JIT) | 490 ms ×8.8 | 518 ms ×3.8 | 756 ms ×5.2 | — | — |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) (first-party, 1 package) | 359 ms ×6.5 | 377 ms ×2.8 | 592 ms ×4.0 | — | — |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) (first-party, 10 packages) | 804 ms ×14 | 833 ms ×6.2 | 1.09 s ×7.4 | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | 720 ms ×13 | 824 ms ×6.1 | 1.01 s ×6.9 | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | 509 ms ×9.2 | 536 ms ×4.0 | 753 ms ×5.1 | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 745 ms ×13 | 818 ms ×6.1 | 996 ms ×6.8 | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | 535 ms ×9.6 | 11.1 s ×82 | 2.01 s ×14 | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | 1.33 s ×9.1 | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | 2.88 s ×2.9 | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 1.13 s ×20 | 1.21 s ×9.0 | 1.56 s ×11 | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | 2.68 s ×2.7 | — |
| Java | SWT (third-party, 1 package) | 327 ms ×5.9 | 325 ms ×2.4 | 924 ms ×6.3 | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 546 ms ×9.8 | 11.3 s ×84 | 2.08 s ×14 | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | 1.31 s ×8.9 | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | 2.94 s ×3.0 | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 1.19 s ×21 | 1.23 s ×9.1 | 2.02 s ×14 | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | 2.46 s ×2.5 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 1.30 s ×1.3 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 1.93 s ×1.9 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 1.51 s ×1.5 | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | 294 ms ×2.0 | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | 295 ms ×2.0 | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | 229 ms ×1.6 | — | — |
| JavaScript | Electron (third-party, 13 packages) | 427 ms ×7.7 | 1.18 s ×8.8 | 486 ms ×3.3 | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 1.67 s ×1.7 | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 2.35 s ×2.4 | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 1.91 s ×1.9 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 1.32 s ×1.3 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 2.02 s ×2.0 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 1.60 s ×1.6 | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | 329 ms ×2.2 | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | 295 ms ×2.0 | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | 223 ms ×1.5 | — | — |
| TypeScript | Electron (third-party, 13 packages) | 431 ms ×7.8 | 1.20 s ×8.9 | 493 ms ×3.4 | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 1.73 s ×1.7 | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 2.19 s ×2.2 | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 1.72 s ×1.7 | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | 1.72 s ×1.7 | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | 228 ms ×1.6 | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | — | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 131 packages) | — | — | — | 1.35 s ×1.4 | — |
| Haskell | http-client (third-party, 24 packages) | — | — | 197 ms ×1.3 | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | 1.18 s ×21 | 1.17 s ×8.6 | 1.28 s ×8.8 | — | — |
| Python | CPython + ctypes (OS GUI API) | 108 ms ×2.0 | 761 ms ×5.6 | 304 ms ×2.1 | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | 4.03 s ×4.1 | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | 4.02 s ×4.1 | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | 5.17 s ×5.2 | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | 820 ms ×5.6 | — | — |
| Python | PySide6 (third-party, 2 packages) | 353 ms ×6.4 | 371 ms ×2.7 | 867 ms ×5.9 | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | 70.8 s ×71 | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | 212 ms ×1.4 | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | 64.8 s ×65 | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | 5.99 s ×6.0 | — |
| Perl | Prima (third-party, 1 package) | 281 ms ×5.1 | 313 ms ×2.3 | 501 ms ×3.4 | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | 611 ms ×4.2 | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | 8.73 s ×8.8 | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | 1.43 s ×1.4 | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | 13.7 s ×14 | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | 1.26 s ×8.6 | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — |

| Language | Variant | photo-edit | orders-api | invoice | log-analyzer | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 90 ms ×1.2 | 678 ms ×1.0 | 475 ms ×2.5 | 292 ms ×1.3 | ×1.4 |
| C | MSVC /O2 | 97 ms ×1.3 | 671 ms ×1.0 | 229 ms ×1.2 | 225 ms ×1.0 | ×1.4 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 86 ms ×1.2 | 703 ms ×1.1 | 469 ms ×2.5 | 303 ms ×1.3 | ×1.4 |
| C | Clang -O2 (MSVC target) | 93 ms ×1.2 | 669 ms ×1.0 | 228 ms ×1.2 | 287 ms ×1.3 | ×1.4 |
| C | GCC -O2 (MinGW-w64, static) | 99 ms ×1.3 | 685 ms ×1.1 | 227 ms ×1.2 | 283 ms ×1.3 | ×1.4 |
| x86-64 Assembly | NASM win64 + gcc link | 96 ms ×1.3 | 753 ms ×1.2 | 190 ms ×1.0 | 278 ms ×1.2 | ×1.4 |
| Fortran | GNU Fortran -O2 | 74 ms ×1.0 | 649 ms ×1.0 | 290 ms ×1.5 | 485 ms ×2.2 | ×1.5 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 98 ms ×1.3 | 717 ms ×1.1 | 391 ms ×2.1 | 1.46 s ×6.5 | ×1.6 |
| Go | Go (gc) go build | 136 ms ×1.8 | 790 ms ×1.2 | 398 ms ×2.1 | 1.47 s ×6.5 | ×1.6 |
| C++ | g++ -O2 (MinGW-w64, static) | 114 ms ×1.5 | 696 ms ×1.1 | 350 ms ×1.8 | 3.49 s ×16 | ×1.7 |
| C++ | clang++ -O2 (MSVC target) | 123 ms ×1.7 | 759 ms ×1.2 | 393 ms ×2.1 | 8.28 s ×37 | ×1.8 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 148 ms ×2.0 | 753 ms ×1.2 | 1.38 s ×7.3 | 969 ms ×4.3 | ×1.8 |
| C++ | MSVC /O2 | 123 ms ×1.7 | 728 ms ×1.1 | 433 ms ×2.3 | 9.04 s ×40 | ×1.8 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 186 ms ×2.5 | 759 ms ×1.2 | 1.48 s ×7.8 | 1.37 s ×6.1 | ×2.2 |
| TypeScript | Bun | 140 ms ×1.9 | 818 ms ×1.3 | 1.11 s ×5.8 | 817 ms ×3.6 | ×2.2 |
| JavaScript | Bun | 126 ms ×1.7 | 800 ms ×1.2 | 1.13 s ×6.0 | 840 ms ×3.7 | ×2.3 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 254 ms ×3.4 | 1.01 s ×1.6 | 1.68 s ×8.9 | 1.16 s ×5.2 | ×2.6 |
| JavaScript | Node.js | 136 ms ×1.8 | 720 ms ×1.1 | 1.02 s ×5.4 | 968 ms ×4.3 | ×2.7 |
| Swift | swiftc -O -static-stdlib | 99 ms ×1.3 | 777 ms ×1.2 | 982 ms ×5.2 | 10.9 s ×48 | ×2.8 |
| Swift | swiftc -O | 106 ms ×1.4 | 774 ms ×1.2 | 992 ms ×5.2 | 10.9 s ×49 | ×2.9 |
| Common Lisp | SBCL executable image | 114 ms ×1.5 | 850 ms ×1.3 | 1.25 s ×6.6 | 1.73 s ×7.7 | ×3.0 |
| TypeScript | Node.js (type stripping) | 190 ms ×2.6 | 800 ms ×1.2 | 1.03 s ×5.5 | 1000 ms ×4.4 | ×3.0 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 269 ms ×3.6 | 958 ms ×1.5 | 1.81 s ×9.6 | 1.48 s ×6.6 | ×3.0 |
| Common Lisp | SBCL --script | 164 ms ×2.2 | 915 ms ×1.4 | 1.32 s ×7.0 | 1.81 s ×8.0 | ×3.4 |
| JavaScript | Deno | 191 ms ×2.6 | 938 ms ×1.4 | 1.09 s ×5.7 | 961 ms ×4.3 | ×3.5 |
| TypeScript | Deno | 205 ms ×2.8 | 951 ms ×1.5 | 1.08 s ×5.7 | 964 ms ×4.3 | ×3.5 |
| Java | OpenJDK HotSpot | 1.00 s ×14 | 1.02 s ×1.6 | 815 ms ×4.3 | 1.42 s ×6.3 | ×3.6 |
| Haskell | GHC -O2 | 100 ms ×1.3 | 751 ms ×1.2 | 1.89 s ×10.0 | 2.95 s ×13 | ×3.6 |
| Kotlin | Kotlin/JVM (HotSpot) | 1.02 s ×14 | 1.07 s ×1.6 | 850 ms ×4.5 | 1.56 s ×6.9 | ×3.9 |
| PHP | PHP + OPcache tracing JIT | 412 ms ×5.5 | 1.27 s ×2.0 | 1.11 s ×5.8 | 1.07 s ×4.8 | ×4.8 |
| PHP | PHP (Zend VM, no JIT) | 872 ms ×12 | 1.23 s ×1.9 | 1.44 s ×7.6 | 1.20 s ×5.3 | ×6.0 |
| Python | CPython | 1.25 s ×17 | 1.64 s ×2.5 | 1.79 s ×9.4 | 2.08 s ×9.2 | ×7.3 |
| Lua | Lua (PUC-Rio) | n/a | n/a | 4.28 s ×23 | 4.03 s ×18 | ×11 |
| R | Rscript | 1.37 s ×18 | 2.78 s ×4.3 | 4.23 s ×22 | 5.48 s ×24 | ×12 |
| Perl | perl | n/a | 861 ms ×1.3 | 3.64 s ×19 | 2.80 s ×12 | ×12 |
| C | GTK 4 (third-party, 1 package) | 1.21 s ×16 | — | — | — | — |
| C | libcurl (third-party, 10 packages) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | 689 ms ×1.1 | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | 272 ms ×1.2 | — |
| C | libvips (third-party, 36 packages) | 188 ms ×2.5 | — | — | — | — |
| C++ | MFC, MSVC /O2 (static) | 130 ms ×1.7 | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | 401 ms ×2.1 | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | 672 ms ×1.0 | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 1 package) | 277 ms ×3.7 | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | 102 ms ×1.4 | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | 684 ms ×1.1 | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | 165 ms ×2.2 | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | 696 ms ×3.7 | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | 1.14 s ×5.1 | — |
| Rust | axum + tokio (third-party, 54 packages) | — | 714 ms ×1.1 | — | — | — |
| Rust | eframe/egui (third-party, 180 packages) | 647 ms ×8.7 | — | — | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 72 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | 88 ms ×1.2 | — | — | — | — |
| Rust | actix-web (third-party, 104 packages) | — | 681 ms ×1.1 | — | — | — |
| Rust | iced (third-party, 165 packages) | 873 ms ×12 | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | 727 ms ×1.1 | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | 975 ms ×5.1 | — | — |
| Go | Fyne (third-party, 25 packages) | 354 ms ×4.8 | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | 687 ms ×1.1 | — | — | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | 5.48 s ×29 | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | 1.38 s ×19 | — | — | — | — |
| C# | WPF, .NET 11 (CoreCLR JIT) | 659 ms ×8.9 | — | — | — | — |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) (first-party, 1 package) | 495 ms ×6.7 | — | — | — | — |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) (first-party, 10 packages) | 876 ms ×12 | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | 1.59 s ×8.4 | — | — |
| C# | Avalonia (third-party, 25 packages) | 716 ms ×9.6 | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | 276 ms ×3.7 | — | — | — | — |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | 688 ms ×9.3 | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | 1.67 s ×8.8 | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 761 ms ×10 | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | 324 ms ×4.4 | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | 765 ms ×10 | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | 937 ms ×4.9 | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | 2.43 s ×3.7 | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 1.17 s ×16 | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 1.06 s ×14 | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | 2.03 s ×3.1 | — | — | — |
| Java | SWT (third-party, 1 package) | 500 ms ×6.7 | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 846 ms ×11 | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | 1.05 s ×5.6 | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | 2.47 s ×3.8 | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 1.27 s ×17 | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 1.08 s ×15 | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | 1.67 s ×2.6 | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | 844 ms ×1.3 | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | 1.30 s ×2.0 | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | 925 ms ×1.4 | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | 1.64 s ×8.6 | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | 1.83 s ×9.6 | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | 2.11 s ×11 | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | 476 ms ×6.4 | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | 218 ms ×2.9 | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | 251 ms ×3.4 | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | 175 ms ×2.4 | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | 1.09 s ×1.7 | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | 1.47 s ×2.3 | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | 1.21 s ×1.9 | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | 852 ms ×1.3 | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | 1.33 s ×2.0 | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | 933 ms ×1.4 | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | 1.78 s ×9.4 | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | 1.86 s ×9.8 | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | 2.11 s ×11 | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | 561 ms ×7.6 | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | 247 ms ×3.3 | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | 243 ms ×3.3 | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | 171 ms ×2.3 | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | 1.18 s ×1.8 | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | 1.17 s ×1.8 | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | 1.01 s ×1.6 | — | — | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | 6.41 s ×34 | 2.42 s ×11 | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | 1.08 s ×1.7 | — | — | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | 203 ms ×2.7 | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | — | — | 2.89 s ×15 | 18.8 s ×83 | — |
| Haskell | servant-server + Warp + lucid (third-party, 131 packages) | — | 759 ms ×1.2 | — | — | — |
| Haskell | http-client (third-party, 24 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | 1.25 s ×17 | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | 1.23 s ×17 | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | 2.29 s ×3.5 | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | 2.03 s ×3.1 | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | 2.22 s ×3.4 | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | 1.40 s ×19 | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | 3.43 s ×18 | 4.87 s ×22 | — |
| Python | Pillow (third-party, 1 package) | 1.28 s ×17 | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | 37.2 s ×57 | — | — | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | 3.34 s ×18 | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | 1.05 s ×14 | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | 37.8 s ×58 | — | — | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | 3.84 s ×20 | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | 3.61 s ×5.6 | — | — | — |
| Perl | Prima (third-party, 1 package) | 2.62 s ×35 | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | 4.59 s ×7.1 | — | — | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | 4.52 s ×24 | 3.68 s ×16 | — |
| Lua | Pegasus (third-party, 6 packages) | — | 843 ms ×1.3 | — | — | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | 4.52 s ×24 | 3.37 s ×15 | — |
| R | plumber (third-party, 20 packages) | — | 7.27 s ×11 | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | 1.04 s ×14 | — | — | — | — |

| Language | Variant | spreadsheet | chat-server | backup-sync | sensor-decode | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 264 ms ×1.5 | 639 ms ×2.2 | 1.03 s ×1.2 | 190 ms ×1.1 | ×1.4 |
| C | MSVC /O2 | 182 ms ×1.0 | 2.19 s ×7.6 | 1.04 s ×1.2 | 192 ms ×1.1 | ×1.4 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 273 ms ×1.6 | 590 ms ×2.1 | 1.03 s ×1.2 | 183 ms ×1.1 | ×1.4 |
| C | Clang -O2 (MSVC target) | 176 ms ×1.0 | 2.23 s ×7.7 | 1.04 s ×1.2 | 179 ms ×1.1 | ×1.4 |
| C | GCC -O2 (MinGW-w64, static) | 191 ms ×1.1 | 2.22 s ×7.7 | 1.04 s ×1.2 | 203 ms ×1.2 | ×1.4 |
| x86-64 Assembly | NASM win64 + gcc link | 191 ms ×1.1 | 2.24 s ×7.8 | 1.06 s ×1.2 | 168 ms ×1.0 | ×1.4 |
| Fortran | GNU Fortran -O2 | 336 ms ×1.9 | 2.30 s ×8.0 | 1.11 s ×1.3 | 234 ms ×1.4 | ×1.5 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 529 ms ×3.0 | 298 ms ×1.0 | 885 ms ×1.0 | 242 ms ×1.4 | ×1.6 |
| Go | Go (gc) go build | 521 ms ×3.0 | 309 ms ×1.1 | 920 ms ×1.0 | 242 ms ×1.4 | ×1.6 |
| C++ | g++ -O2 (MinGW-w64, static) | 360 ms ×2.0 | 334 ms ×1.2 | 1.16 s ×1.3 | 178 ms ×1.1 | ×1.7 |
| C++ | clang++ -O2 (MSVC target) | 493 ms ×2.8 | 355 ms ×1.2 | 1.42 s ×1.6 | 225 ms ×1.3 | ×1.8 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 514 ms ×2.9 | 287 ms ×1.0 | 952 ms ×1.1 | 241 ms ×1.4 | ×1.8 |
| C++ | MSVC /O2 | 448 ms ×2.5 | 333 ms ×1.2 | 1.48 s ×1.7 | 251 ms ×1.5 | ×1.8 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 615 ms ×3.5 | 303 ms ×1.1 | 969 ms ×1.1 | 291 ms ×1.7 | ×2.2 |
| TypeScript | Bun | 688 ms ×3.9 | 2.43 s ×8.4 | 979 ms ×1.1 | 293 ms ×1.7 | ×2.2 |
| JavaScript | Bun | 701 ms ×4.0 | 2.40 s ×8.4 | 986 ms ×1.1 | 289 ms ×1.7 | ×2.3 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 851 ms ×4.8 | 371 ms ×1.3 | 1.05 s ×1.2 | 262 ms ×1.6 | ×2.6 |
| JavaScript | Node.js | 651 ms ×3.7 | 2.42 s ×8.4 | 1.10 s ×1.2 | 366 ms ×2.2 | ×2.7 |
| Swift | swiftc -O -static-stdlib | 546 ms ×3.1 | 630 ms ×2.2 | 3.08 s ×3.5 | 438 ms ×2.6 | ×2.8 |
| Swift | swiftc -O | 563 ms ×3.2 | 625 ms ×2.2 | 3.07 s ×3.5 | 524 ms ×3.1 | ×2.9 |
| Common Lisp | SBCL executable image | 842 ms ×4.8 | 682 ms ×2.4 | 3.91 s ×4.4 | 343 ms ×2.0 | ×3.0 |
| TypeScript | Node.js (type stripping) | 717 ms ×4.1 | 2.48 s ×8.6 | 1.14 s ×1.3 | 404 ms ×2.4 | ×3.0 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.01 s ×5.7 | 349 ms ×1.2 | 1.06 s ×1.2 | 340 ms ×2.0 | ×3.0 |
| Common Lisp | SBCL --script | 930 ms ×5.3 | 732 ms ×2.5 | 3.86 s ×4.4 | 378 ms ×2.3 | ×3.4 |
| JavaScript | Deno | 684 ms ×3.9 | 2.59 s ×9.0 | 1.86 s ×2.1 | 412 ms ×2.4 | ×3.5 |
| TypeScript | Deno | 690 ms ×3.9 | 2.56 s ×8.9 | 1.84 s ×2.1 | 409 ms ×2.4 | ×3.5 |
| Java | OpenJDK HotSpot | 910 ms ×5.2 | 762 ms ×2.7 | 1.29 s ×1.5 | 339 ms ×2.0 | ×3.6 |
| Haskell | GHC -O2 | 1.93 s ×11 | 2.30 s ×8.0 | 7.84 s ×8.9 | 377 ms ×2.2 | ×3.6 |
| Kotlin | Kotlin/JVM (HotSpot) | 1.05 s ×6.0 | 774 ms ×2.7 | 1.59 s ×1.8 | 335 ms ×2.0 | ×3.9 |
| PHP | PHP + OPcache tracing JIT | 1.86 s ×11 | 1.03 s ×3.6 | 1.82 s ×2.1 | 3.19 s ×19 | ×4.8 |
| PHP | PHP (Zend VM, no JIT) | 2.41 s ×14 | 1.01 s ×3.5 | 1.79 s ×2.0 | 8.14 s ×48 | ×6.0 |
| Python | CPython | 3.73 s ×21 | 1.62 s ×5.6 | 1.18 s ×1.3 | 16.4 s ×97 | ×7.3 |
| Lua | Lua (PUC-Rio) | 2.95 s ×17 | n/a | n/a | 6.21 s ×37 | ×11 |
| R | Rscript | 12.8 s ×73 | 881 ms ×3.1 | 1.60 s ×1.8 | 4.61 s ×27 | ×12 |
| Perl | perl | 6.37 s ×36 | 1.31 s ×4.6 | n/a | 29.5 s ×175 | ×12 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — |
| C | libcurl (third-party, 10 packages) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — |
| C | libvips (third-party, 36 packages) | — | — | — | — | — |
| C++ | MFC, MSVC /O2 (static) | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 1 package) | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 54 packages) | — | — | — | — | — |
| Rust | eframe/egui (third-party, 180 packages) | — | — | — | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 72 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — |
| Rust | actix-web (third-party, 104 packages) | — | — | — | — | — |
| Rust | iced (third-party, 165 packages) | — | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 25 packages) | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | — | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | — | — | — | — | — |
| C# | WPF, .NET 11 (CoreCLR JIT) | — | — | — | — | — |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) (first-party, 1 package) | — | — | — | — | — |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) (first-party, 10 packages) | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | — | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | — | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | — | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 131 packages) | — | — | — | — | — |
| Haskell | http-client (third-party, 24 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | — | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | — | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | — | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | — | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | — | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | — | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — |

### `hello` — Hello, World! (start-up)

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 17 ms | 16 ms | 11.5 MB | — | 14 B | 995 ms | 106 KB |
| C | GCC -O2 (MinGW-w64, static) | 17 ms | 16 ms | 11.3 MB | — | 15 B | 441 ms | 59 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 17 ms | 16 ms | 11.3 MB | — | 15 B | 1.30 s | 2.6 MB |
| C++ | MSVC /O2 | 17 ms | 16 ms | 11.2 MB | — | 15 B | 556 ms | 207 KB |
| C | Clang -O2 (MSVC target) | 17 ms | 16 ms | 11.3 MB | — | 15 B | 359 ms | 112 KB |
| C | MSVC /O2 | 18 ms | 16 ms | 11.2 MB | — | 15 B | 339 ms | 109 KB |
| x86-64 Assembly | NASM win64 + gcc link | 18 ms | 16 ms | 10.6 MB | — | 15 B | 462 ms | 59 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 18 ms | 16 ms | 10.9 MB | — | 14 B | 622 ms | 123 KB |
| Lua | Lua (PUC-Rio) | 18 ms | 16 ms | 10.9 MB | 98 B | 15 B | — | 98 B |
| C++ | clang++ -O2 (MSVC target) | 18 ms | 16 ms | 11.0 MB | — | 15 B | 1.01 s | 214 KB |
| Fortran | GNU Fortran -O2 | 19 ms | 16 ms | 11.1 MB | — | 15 B | 211 ms | 61 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 20 ms | 16 ms | 11.2 MB | — | 14 B | 665 ms | 1.6 MB |
| Go | Go (gc) go build | 20 ms | 16 ms | 11.2 MB | — | 14 B | 4.06 s | 2.4 MB |
| Swift | swiftc -O | 25 ms | 16 ms | 10.7 MB | — | 15 B | 673 ms | 21 KB |
| Haskell | GHC -O2 | 25 ms | 16 ms | 11.5 MB | — | 15 B | 3.25 s | 10.8 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 25 ms | 31 ms | 10.3 MB | — | 15 B | 1.35 s | 901 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 27 ms | 31 ms | 10.7 MB | — | 15 B | 1.06 s | 901 KB |
| TypeScript | Bun | 28 ms | 16 ms | 18.4 MB | 378 B | 14 B | — | 378 B |
| JavaScript | Bun | 28 ms | 31 ms | 18.3 MB | 226 B | 14 B | — | 226 B |
| Perl | perl | 29 ms | 16 ms | 11.5 MB | 37 KB | 15 B | — | 136 B |
| Python | CPython | 33 ms | 31 ms | 18.1 MB | 25 KB | 15 B | — | 96 B |
| Swift | swiftc -O -static-stdlib | 33 ms | 16 ms | 16.2 MB | — | 15 B | 613 ms | 5.1 MB |
| Common Lisp | SBCL executable image | 38 ms | 47 ms | 50.4 MB | 35.5 MB | 14 B | 482 ms | 37.9 MB |
| Common Lisp | SBCL --script | 40 ms | 31 ms | 47.9 MB | 35.6 MB | 14 B | — | 566 B |
| PHP | PHP (Zend VM, no JIT) | 41 ms | 31 ms | 18.6 MB | 125 B | 14 B | — | 125 B |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 47 ms | 47 ms | 29.6 MB | — | 15 B | 3.77 s | 77 KB |
| PHP | PHP + OPcache tracing JIT | 48 ms | 47 ms | 27.1 MB | 125 B | 14 B | — | 125 B |
| JavaScript | Node.js | 49 ms | 47 ms | 36.9 MB | 12 KB | 14 B | — | 226 B |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 56 ms | 47 ms | 30.5 MB | — | 15 B | 782 ms | 77 KB |
| JavaScript | Deno | 56 ms | 47 ms | 39.4 MB | 4.0 MB | 14 B | — | 226 B |
| Java | OpenJDK HotSpot | 58 ms | 47 ms | 46.3 MB | 14.9 MB | 15 B | 293 ms | 417 B |
| TypeScript | Deno | 60 ms | 78 ms | 37.4 MB | 4.0 MB | 14 B | — | 378 B |
| TypeScript | Node.js (type stripping) | 77 ms | 63 ms | 56.3 MB | 12 KB | 14 B | — | 378 B |
| Kotlin | Kotlin/JVM (HotSpot) | 83 ms | 78 ms | 54.0 MB | 15.3 MB | 15 B | 2.58 s | 5.7 MB |
| R | Rscript | 116 ms | 125 ms | 72.3 MB | 6.0 MB | 15 B | — | 181 B |

### `primes` — Prime sieve

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 (MSVC target) | 65 ms | 63 ms | 30.8 MB | — | 50 B | 275 ms | 145 KB |
| C++ | clang++ -O2 (MSVC target) | 66 ms | 63 ms | 30.9 MB | — | 50 B | 609 ms | 270 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 66 ms | 63 ms | 34.5 MB | — | 47 B | 439 ms | 1.6 MB |
| Go | Go (gc) go build | 69 ms | 63 ms | 34.5 MB | — | 47 B | 601 ms | 2.4 MB |
| C | MSVC /O2 | 69 ms | 63 ms | 30.8 MB | — | 50 B | 136 ms | 140 KB |
| C++ | MSVC /O2 | 71 ms | 63 ms | 30.9 MB | — | 50 B | 539 ms | 258 KB |
| Fortran | GNU Fortran -O2 | 72 ms | 63 ms | 32.3 MB | — | 50 B | 160 ms | 63 KB |
| C | GCC -O2 (MinGW-w64, static) | 72 ms | 63 ms | 31.0 MB | — | 50 B | 258 ms | 61 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 72 ms | 78 ms | 31.2 MB | — | 50 B | 535 ms | 2.6 MB |
| Haskell | GHC -O2 | 73 ms | 78 ms | 19.4 MB | — | 50 B | 971 ms | 10.9 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 76 ms | 78 ms | 35.3 MB | — | 50 B | 1.07 s | 907 KB |
| x86-64 Assembly | NASM win64 + gcc link | 78 ms | 78 ms | 31.0 MB | — | 50 B | 123 ms | 61 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 86 ms | 94 ms | 35.4 MB | — | 50 B | 1.01 s | 906 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 90 ms | 94 ms | 31.1 MB | — | 47 B | 363 ms | 140 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 90 ms | 78 ms | 31.1 MB | — | 47 B | 1.14 s | 124 KB |
| Common Lisp | SBCL executable image | 98 ms | 94 ms | 71.8 MB | 35.5 MB | 47 B | 470 ms | 37.9 MB |
| TypeScript | Bun | 99 ms | 125 ms | 52.6 MB | 1 KB | 47 B | — | 1 KB |
| JavaScript | Bun | 101 ms | 94 ms | 52.5 MB | 974 B | 47 B | — | 974 B |
| Swift | swiftc -O -static-stdlib | 113 ms | 109 ms | 35.4 MB | — | 50 B | 752 ms | 5.1 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 117 ms | 109 ms | 52.4 MB | — | 50 B | 570 ms | 78 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 119 ms | 109 ms | 49.9 MB | — | 50 B | 371 ms | 78 KB |
| JavaScript | Node.js | 123 ms | 125 ms | 69.4 MB | 13 KB | 47 B | — | 974 B |
| Java | OpenJDK HotSpot | 123 ms | 141 ms | 70.2 MB | 14.9 MB | 47 B | 307 ms | 1 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 125 ms | 125 ms | 72.0 MB | 15.3 MB | 47 B | 2.73 s | 5.7 MB |
| Swift | swiftc -O | 140 ms | 141 ms | 35.8 MB | — | 50 B | 682 ms | 28 KB |
| Common Lisp | SBCL --script | 142 ms | 125 ms | 73.9 MB | 35.6 MB | 47 B | — | 2 KB |
| TypeScript | Node.js (type stripping) | 153 ms | 156 ms | 84.5 MB | 14 KB | 47 B | — | 1 KB |
| TypeScript | Deno | 156 ms | 141 ms | 70.6 MB | 4.0 MB | 47 B | — | 1 KB |
| JavaScript | Deno | 160 ms | 188 ms | 73.4 MB | 4.0 MB | 47 B | — | 974 B |
| Python | CPython | 265 ms | 250 ms | 49.9 MB | 28 KB | 50 B | — | 894 B |
| PHP | PHP + OPcache tracing JIT | 302 ms | 297 ms | 50.6 MB | 1 KB | 47 B | — | 1 KB |
| R | Rscript | 395 ms | 375 ms | 224.0 MB | 6.0 MB | 50 B | — | 893 B |
| Lua | Lua (PUC-Rio) | 536 ms | 531 ms | 183.9 MB | 968 B | 50 B | — | 968 B |
| PHP | PHP (Zend VM, no JIT) | 559 ms | 563 ms | 43.4 MB | 1 KB | 47 B | — | 1 KB |
| Perl | perl | 2.28 s | 2.27 s | 36.5 MB | 39 KB | 50 B | — | 1 KB |

### `matmul` — Matrix multiply

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C++ | g++ -O2 (MinGW-w64, static) | 21 ms | 16 ms | 12.5 MB | — | 40 B | 314 ms | 585 KB |
| C | GCC -O2 (MinGW-w64, static) | 21 ms | 31 ms | 11.8 MB | — | 40 B | 170 ms | 62 KB |
| C | MSVC /O2 | 22 ms | 16 ms | 11.2 MB | — | 40 B | 147 ms | 140 KB |
| C | Clang -O2 (MSVC target) | 22 ms | 16 ms | 11.1 MB | — | 40 B | 157 ms | 145 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 23 ms | 16 ms | 10.8 MB | — | 38 B | 1.38 s | 146 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 23 ms | 16 ms | 11.1 MB | — | 38 B | 286 ms | 164 KB |
| C++ | clang++ -O2 (MSVC target) | 23 ms | 16 ms | 10.7 MB | — | 40 B | 380 ms | 149 KB |
| C++ | MSVC /O2 | 25 ms | 31 ms | 11.0 MB | — | 40 B | 315 ms | 154 KB |
| Fortran | GNU Fortran -O2 | 26 ms | 16 ms | 11.2 MB | — | 40 B | 216 ms | 64 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 26 ms | 31 ms | 11.2 MB | — | 38 B | 426 ms | 1.6 MB |
| Go | Go (gc) go build | 27 ms | 16 ms | 11.1 MB | — | 38 B | 440 ms | 2.4 MB |
| x86-64 Assembly | NASM win64 + gcc link | 28 ms | 31 ms | 11.1 MB | — | 40 B | 116 ms | 61 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 32 ms | 31 ms | 18.6 MB | — | 40 B | 1.07 s | 932 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 45 ms | 47 ms | 18.1 MB | — | 40 B | 1.02 s | 931 KB |
| Haskell | GHC -O2 | 46 ms | 47 ms | 28.1 MB | — | 40 B | 917 ms | 11.5 MB |
| TypeScript | Bun | 50 ms | 31 ms | 35.5 MB | 2 KB | 38 B | — | 2 KB |
| JavaScript | Bun | 55 ms | 63 ms | 36.8 MB | 1 KB | 38 B | — | 1 KB |
| Swift | swiftc -O -static-stdlib | 63 ms | 63 ms | 20.9 MB | — | 40 B | 2.09 s | 49.9 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 65 ms | 63 ms | 34.9 MB | — | 40 B | 508 ms | 78 KB |
| Common Lisp | SBCL executable image | 70 ms | 63 ms | 54.8 MB | 35.5 MB | 38 B | 476 ms | 37.9 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 77 ms | 78 ms | 33.2 MB | — | 40 B | 337 ms | 78 KB |
| Common Lisp | SBCL --script | 81 ms | 63 ms | 59.2 MB | 35.6 MB | 38 B | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 86 ms | 78 ms | 38.8 MB | 1 KB | 38 B | — | 1 KB |
| Swift | swiftc -O | 88 ms | 78 ms | 23.3 MB | — | 40 B | 1.18 s | 29 KB |
| Java | OpenJDK HotSpot | 90 ms | 109 ms | 54.9 MB | 14.9 MB | 38 B | 323 ms | 2 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 101 ms | 109 ms | 60.7 MB | 15.5 MB | 38 B | 2.91 s | 5.7 MB |
| TypeScript | Node.js (type stripping) | 112 ms | 109 ms | 66.7 MB | 16 KB | 38 B | — | 2 KB |
| JavaScript | Node.js | 115 ms | 109 ms | 52.9 MB | 13 KB | 38 B | — | 1 KB |
| TypeScript | Deno | 116 ms | 109 ms | 56.2 MB | 4.0 MB | 38 B | — | 2 KB |
| JavaScript | Deno | 116 ms | 109 ms | 55.6 MB | 4.0 MB | 38 B | — | 1 KB |
| Lua | Lua (PUC-Rio) | 239 ms | 234 ms | 16.5 MB | 1 KB | 40 B | — | 1 KB |
| R | Rscript | 284 ms | 281 ms | 148.7 MB | 6.0 MB | 40 B | — | 1 KB |
| PHP | PHP (Zend VM, no JIT) | 378 ms | 375 ms | 31.5 MB | 1 KB | 38 B | — | 1 KB |
| Python | CPython | 454 ms | 453 ms | 27.6 MB | 47 KB | 40 B | — | 1 KB |
| Perl | perl | 1.11 s | 1.11 s | 27.2 MB | 47 KB | 40 B | — | 1 KB |

### `sort` — Sort integers

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 47 ms | 31 ms | 27.3 MB | — | 63 B | 1.24 s | 129 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 47 ms | 47 ms | 27.3 MB | — | 63 B | 272 ms | 145 KB |
| x86-64 Assembly | NASM win64 + gcc link | 111 ms | 109 ms | 19.5 MB | — | 67 B | 115 ms | 62 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 111 ms | 109 ms | 19.8 MB | — | 67 B | 609 ms | 2.6 MB |
| Fortran | GNU Fortran -O2 | 121 ms | 109 ms | 20.9 MB | — | 67 B | 190 ms | 64 KB |
| C++ | clang++ -O2 (MSVC target) | 132 ms | 109 ms | 19.4 MB | — | 67 B | 658 ms | 273 KB |
| Go | Go (gc) go build | 134 ms | 125 ms | 30.8 MB | — | 63 B | 437 ms | 2.4 MB |
| C++ | MSVC /O2 | 135 ms | 125 ms | 19.4 MB | — | 67 B | 589 ms | 261 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 135 ms | 125 ms | 30.8 MB | — | 63 B | 418 ms | 1.6 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 158 ms | 156 ms | 32.3 MB | — | 67 B | 1.10 s | 912 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 159 ms | 172 ms | 50.3 MB | — | 67 B | 424 ms | 78 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 159 ms | 156 ms | 47.4 MB | — | 67 B | 314 ms | 78 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 161 ms | 156 ms | 32.6 MB | — | 67 B | 994 ms | 910 KB |
| C | MSVC /O2 | 173 ms | 172 ms | 19.3 MB | — | 67 B | 131 ms | 140 KB |
| C | Clang -O2 (MSVC target) | 182 ms | 172 ms | 19.3 MB | — | 67 B | 150 ms | 144 KB |
| Swift | swiftc -O -static-stdlib | 193 ms | 188 ms | 36.7 MB | — | 67 B | 1.01 s | 5.1 MB |
| Swift | swiftc -O | 194 ms | 188 ms | 40.7 MB | — | 67 B | 900 ms | 33 KB |
| C | GCC -O2 (MinGW-w64, static) | 205 ms | 203 ms | 19.5 MB | — | 67 B | 162 ms | 62 KB |
| JavaScript | Bun | 375 ms | 375 ms | 101.1 MB | 1 KB | 63 B | — | 1 KB |
| TypeScript | Bun | 377 ms | 391 ms | 101.1 MB | 1 KB | 63 B | — | 1 KB |
| R | Rscript | 441 ms | 438 ms | 164.7 MB | 6.0 MB | 67 B | — | 1 KB |
| PHP | PHP + OPcache tracing JIT | 473 ms | 469 ms | 136.7 MB | 892 B | 63 B | — | 892 B |
| PHP | PHP (Zend VM, no JIT) | 507 ms | 516 ms | 129.6 MB | 892 B | 63 B | — | 892 B |
| JavaScript | Node.js | 579 ms | 625 ms | 216.5 MB | 13 KB | 63 B | — | 1 KB |
| Java | OpenJDK HotSpot | 587 ms | 656 ms | 123.9 MB | 14.9 MB | 63 B | 323 ms | 2 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 602 ms | 688 ms | 162.5 MB | 15.4 MB | 63 B | 2.81 s | 5.7 MB |
| Lua | Lua (PUC-Rio) | 626 ms | 625 ms | 30.6 MB | 867 B | 67 B | — | 867 B |
| TypeScript | Deno | 632 ms | 656 ms | 226.5 MB | 4.0 MB | 63 B | — | 1 KB |
| TypeScript | Node.js (type stripping) | 632 ms | 672 ms | 236.9 MB | 14 KB | 63 B | — | 1 KB |
| JavaScript | Deno | 638 ms | 672 ms | 226.4 MB | 4.0 MB | 63 B | — | 1 KB |
| Perl | perl | 777 ms | 766 ms | 116.8 MB | 47 KB | 67 B | — | 917 B |
| Common Lisp | SBCL executable image | 944 ms | 938 ms | 84.1 MB | 35.5 MB | 63 B | 475 ms | 37.9 MB |
| Python | CPython | 948 ms | 938 ms | 104.6 MB | 27 KB | 67 B | — | 650 B |
| Common Lisp | SBCL --script | 974 ms | 953 ms | 86.5 MB | 35.6 MB | 63 B | — | 2 KB |
| Haskell | GHC -O2 | 3.50 s | 3.50 s | 332.3 MB | — | 67 B | 845 ms | 11.4 MB |

### `wordfreq` — Word frequency

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| x86-64 Assembly | NASM win64 + gcc link | 121 ms | 109 ms | 78.0 MB | 32.0 MB | 171 B | 145 ms | 62 KB |
| C | MSVC /O2 | 136 ms | 125 ms | 76.5 MB | 32.0 MB | 171 B | 147 ms | 153 KB |
| C | Clang -O2 (MSVC target) | 138 ms | 125 ms | 76.5 MB | 32.0 MB | 171 B | 169 ms | 158 KB |
| C | GCC -O2 (MinGW-w64, static) | 138 ms | 125 ms | 76.5 MB | 32.0 MB | 171 B | 176 ms | 63 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 141 ms | 141 ms | 44.8 MB | 32.0 MB | 159 B | 366 ms | 159 KB |
| Fortran | GNU Fortran -O2 | 142 ms | 141 ms | 46.5 MB | 32.0 MB | 171 B | 220 ms | 69 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 143 ms | 141 ms | 44.8 MB | 32.0 MB | 159 B | 1.37 s | 140 KB |
| C++ | clang++ -O2 (MSVC target) | 150 ms | 141 ms | 44.4 MB | 32.0 MB | 171 B | 869 ms | 293 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 154 ms | 156 ms | 44.7 MB | 32.0 MB | 171 B | 789 ms | 2.6 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 178 ms | 172 ms | 80.7 MB | 32.0 MB | 159 B | 445 ms | 1.7 MB |
| Go | Go (gc) go build | 180 ms | 172 ms | 80.9 MB | 32.0 MB | 159 B | 455 ms | 2.6 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 184 ms | 172 ms | 49.2 MB | 32.0 MB | 159 B | 1.26 s | 1.1 MB |
| C++ | MSVC /O2 | 198 ms | 188 ms | 44.4 MB | 32.0 MB | 171 B | 715 ms | 279 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 224 ms | 219 ms | 67.7 MB | 32.0 MB | 159 B | 419 ms | 79 KB |
| Swift | swiftc -O | 277 ms | 266 ms | 86.8 MB | 32.0 MB | 171 B | 1.14 s | 33 KB |
| Swift | swiftc -O -static-stdlib | 277 ms | 266 ms | 84.3 MB | 32.0 MB | 171 B | 1.95 s | 49.9 MB |
| Common Lisp | SBCL executable image | 302 ms | 297 ms | 86.5 MB | 67.6 MB | 159 B | 467 ms | 38.0 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 303 ms | 359 ms | 318.6 MB | 47.6 MB | 159 B | 3.01 s | 5.7 MB |
| Java | OpenJDK HotSpot | 305 ms | 359 ms | 344.8 MB | 46.9 MB | 159 B | 365 ms | 3 KB |
| Common Lisp | SBCL --script | 307 ms | 297 ms | 90.5 MB | 67.6 MB | 159 B | — | 3 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 312 ms | 313 ms | 71.7 MB | 32.0 MB | 159 B | 1.11 s | 1.1 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 371 ms | 375 ms | 91.5 MB | 32.0 MB | 159 B | 361 ms | 79 KB |
| JavaScript | Bun | 393 ms | 391 ms | 204.2 MB | 32.0 MB | 159 B | — | 2 KB |
| TypeScript | Bun | 401 ms | 406 ms | 353.4 MB | 32.0 MB | 159 B | — | 2 KB |
| JavaScript | Node.js | 427 ms | 422 ms | 135.1 MB | 32.0 MB | 159 B | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 446 ms | 438 ms | 32.4 MB | 32.0 MB | 159 B | — | 1 KB |
| TypeScript | Node.js (type stripping) | 458 ms | 453 ms | 150.2 MB | 32.0 MB | 159 B | — | 2 KB |
| JavaScript | Deno | 482 ms | 484 ms | 133.5 MB | 36.0 MB | 159 B | — | 2 KB |
| TypeScript | Deno | 488 ms | 484 ms | 133.7 MB | 36.0 MB | 159 B | — | 2 KB |
| PHP | PHP (Zend VM, no JIT) | 491 ms | 484 ms | 25.2 MB | 32.0 MB | 159 B | — | 1 KB |
| Lua | Lua (PUC-Rio) | 506 ms | 500 ms | 73.5 MB | 32.0 MB | 171 B | — | 1 KB |
| Python | CPython | 694 ms | 688 ms | 307.0 MB | 32.4 MB | 171 B | — | 825 B |
| Perl | perl | 1.11 s | 1.11 s | 18.7 MB | 32.0 MB | 171 B | — | 996 B |
| Haskell | GHC -O2 | 1.24 s | 1.23 s | 90.3 MB | 32.0 MB | 161 B | 985 ms | 16.5 MB |
| R | Rscript | 2.03 s | 2.02 s | 232.3 MB | 38.0 MB | 171 B | — | 1 KB |

### `fileio` — Binary file copy + CRC-32

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | MSVC /O2 | 74 ms | 63 ms | 11.8 MB | 32.0 MB | 32.0 MB | 132 ms | 154 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 80 ms | 78 ms | 12.3 MB | 32.0 MB | 32.0 MB | 522 ms | 2.6 MB |
| C | Clang -O2 (MSVC target) | 81 ms | 78 ms | 11.8 MB | 32.0 MB | 32.0 MB | 150 ms | 158 KB |
| C | GCC -O2 (MinGW-w64, static) | 81 ms | 78 ms | 12.0 MB | 32.0 MB | 32.0 MB | 151 ms | 61 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 81 ms | 78 ms | 12.1 MB | 32.0 MB | 32.0 MB | 1.19 s | 132 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 81 ms | 78 ms | 12.2 MB | 32.0 MB | 32.0 MB | 241 ms | 148 KB |
| x86-64 Assembly | NASM win64 + gcc link | 83 ms | 78 ms | 12.0 MB | 32.0 MB | 32.0 MB | 116 ms | 61 KB |
| Go | Go (gc) go build | 83 ms | 78 ms | 14.3 MB | 32.0 MB | 32.0 MB | 453 ms | 2.4 MB |
| Fortran | GNU Fortran -O2 | 83 ms | 78 ms | 13.6 MB | 32.0 MB | 32.0 MB | 170 ms | 65 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 84 ms | 78 ms | 14.3 MB | 32.0 MB | 32.0 MB | 488 ms | 1.6 MB |
| C++ | MSVC /O2 | 84 ms | 78 ms | 11.9 MB | 32.0 MB | 32.0 MB | 612 ms | 251 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 88 ms | 78 ms | 16.5 MB | 32.0 MB | 32.0 MB | 1.13 s | 1.1 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 89 ms | 78 ms | 16.9 MB | 32.0 MB | 32.0 MB | 1.12 s | 1.1 MB |
| C++ | clang++ -O2 (MSVC target) | 90 ms | 78 ms | 11.9 MB | 32.0 MB | 32.0 MB | 601 ms | 261 KB |
| TypeScript | Bun | 94 ms | 78 ms | 33.1 MB | 32.0 MB | 32.0 MB | — | 2 KB |
| JavaScript | Bun | 96 ms | 94 ms | 35.1 MB | 32.0 MB | 32.0 MB | — | 2 KB |
| Swift | swiftc -O | 105 ms | 125 ms | 23.1 MB | 32.0 MB | 32.0 MB | 900 ms | 25 KB |
| Swift | swiftc -O -static-stdlib | 114 ms | 109 ms | 20.4 MB | 32.0 MB | 32.0 MB | 1.69 s | 49.9 MB |
| Haskell | GHC -O2 | 115 ms | 109 ms | 24.0 MB | 32.0 MB | 32.0 MB | 858 ms | 15.7 MB |
| Common Lisp | SBCL executable image | 117 ms | 109 ms | 52.8 MB | 67.6 MB | 32.0 MB | 485 ms | 38.0 MB |
| Common Lisp | SBCL --script | 122 ms | 109 ms | 55.5 MB | 67.6 MB | 32.0 MB | — | 2 KB |
| Java | OpenJDK HotSpot | 122 ms | 125 ms | 52.3 MB | 46.9 MB | 32.0 MB | 312 ms | 2 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 124 ms | 125 ms | 34.4 MB | 32.0 MB | 32.0 MB | 330 ms | 78 KB |
| JavaScript | Node.js | 127 ms | 109 ms | 50.0 MB | 32.0 MB | 32.0 MB | — | 2 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 132 ms | 141 ms | 53.3 MB | 47.3 MB | 32.0 MB | 2.82 s | 5.7 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 133 ms | 125 ms | 37.9 MB | 32.0 MB | 32.0 MB | 399 ms | 78 KB |
| TypeScript | Node.js (type stripping) | 147 ms | 203 ms | 64.6 MB | 32.0 MB | 32.0 MB | — | 2 KB |
| TypeScript | Deno | 160 ms | 156 ms | 54.5 MB | 36.0 MB | 32.0 MB | — | 2 KB |
| JavaScript | Deno | 162 ms | 172 ms | 54.8 MB | 36.0 MB | 32.0 MB | — | 2 KB |
| Lua | Lua (PUC-Rio) | 456 ms | 453 ms | 41.4 MB | 32.0 MB | 32.0 MB | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 718 ms | 719 ms | 33.9 MB | 32.0 MB | 32.0 MB | — | 2 KB |
| PHP | PHP (Zend VM, no JIT) | 1.18 s | 1.17 s | 26.8 MB | 32.0 MB | 32.0 MB | — | 2 KB |
| Python | CPython | 2.30 s | 2.28 s | 19.9 MB | 32.0 MB | 32.0 MB | — | 967 B |
| Perl | perl | 2.94 s | 2.91 s | 20.5 MB | 32.0 MB | 32.0 MB | — | 1 KB |
| R | Rscript | 24.7 s | 24.6 s | 90.3 MB | 38.0 MB | 32.0 MB | — | 2 KB |

### `image` — Image grayscale + blur

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | GCC -O2 (MinGW-w64, static) | 25 ms | 16 ms | 26.4 MB | 5.5 MB | 1.8 MB | 197 ms | 63 KB |
| C | Clang -O2 (MSVC target) | 26 ms | 31 ms | 26.1 MB | 5.5 MB | 1.8 MB | 158 ms | 161 KB |
| C | MSVC /O2 | 26 ms | 31 ms | 26.1 MB | 5.5 MB | 1.8 MB | 152 ms | 158 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 26 ms | 16 ms | 15.5 MB | 5.5 MB | 1.8 MB | 1.28 s | 136 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 26 ms | 16 ms | 15.5 MB | 5.5 MB | 1.8 MB | 290 ms | 155 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 28 ms | 31 ms | 26.7 MB | 5.5 MB | 1.8 MB | 624 ms | 2.6 MB |
| Fortran | GNU Fortran -O2 | 29 ms | 16 ms | 28.1 MB | 5.5 MB | 1.8 MB | 206 ms | 68 KB |
| Rust | image-rs (third-party, 7 packages) | 29 ms | 31 ms | 21.1 MB | 5.5 MB | 1.8 MB | 279 ms | 267 KB |
| C++ | clang++ -O2 (MSVC target) | 30 ms | 31 ms | 26.2 MB | 5.5 MB | 1.8 MB | 770 ms | 296 KB |
| C++ | MSVC /O2 | 30 ms | 31 ms | 26.2 MB | 5.5 MB | 1.8 MB | 699 ms | 278 KB |
| x86-64 Assembly | NASM win64 + gcc link | 33 ms | 31 ms | 27.0 MB | 5.5 MB | 1.8 MB | 131 ms | 62 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 34 ms | 31 ms | 36.1 MB | 5.5 MB | 1.8 MB | 1.20 s | 1.1 MB |
| C++ | OpenCV (third-party, 3 packages) | 36 ms | 31 ms | 24.1 MB | 11.0 MB | 1.8 MB | 1.83 s | 25.5 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 42 ms | 31 ms | 37.1 MB | 5.5 MB | 1.8 MB | 1.11 s | 1.1 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 47 ms | 47 ms | 26.6 MB | 5.5 MB | 1.8 MB | 429 ms | 1.7 MB |
| Go | Go (gc) go build | 47 ms | 47 ms | 25.9 MB | 5.5 MB | 1.8 MB | 456 ms | 2.6 MB |
| Swift | swiftc -O -static-stdlib | 50 ms | 47 ms | 58.8 MB | 5.5 MB | 1.8 MB | 2.13 s | 49.9 MB |
| TypeScript | Bun | 53 ms | 63 ms | 52.3 MB | 5.5 MB | 1.8 MB | — | 3 KB |
| Swift | swiftc -O | 57 ms | 63 ms | 57.3 MB | 5.5 MB | 1.8 MB | 1.33 s | 39 KB |
| Haskell | GHC -O2 | 59 ms | 63 ms | 55.0 MB | 5.5 MB | 1.8 MB | 1.07 s | 15.8 MB |
| C | libvips (third-party, 36 packages) | 59 ms | 63 ms | 40.9 MB | 4 KB | 1.8 MB | 2.55 s | 29.6 MB |
| Common Lisp | SBCL executable image | 63 ms | 47 ms | 77.2 MB | 41.1 MB | 1.8 MB | 498 ms | 38.0 MB |
| Common Lisp | SBCL --script | 73 ms | 78 ms | 82.9 MB | 41.1 MB | 1.8 MB | — | 4 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 75 ms | 63 ms | 52.7 MB | 5.5 MB | 1.8 MB | 391 ms | 79 KB |
| JavaScript | Node.js | 77 ms | 78 ms | 61.2 MB | 5.5 MB | 1.8 MB | — | 3 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 84 ms | 94 ms | 59.8 MB | 5.5 MB | 1.8 MB | 315 ms | 79 KB |
| Java | OpenJDK HotSpot | 95 ms | 141 ms | 79.4 MB | 20.4 MB | 1.8 MB | 345 ms | 4 KB |
| JavaScript | Bun | 95 ms | 78 ms | 52.7 MB | 5.5 MB | 1.8 MB | — | 3 KB |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | 98 ms | 94 ms | 95.2 MB | 59.4 MB | 1.8 MB | 2.85 s | 56.3 MB |
| TypeScript | Node.js (type stripping) | 101 ms | 141 ms | 80.4 MB | 5.5 MB | 1.8 MB | — | 3 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 107 ms | 125 ms | 75.0 MB | 20.8 MB | 1.8 MB | 3.18 s | 5.7 MB |
| C# | Magick.NET-Q8 (third-party, 2 packages) | 113 ms | 109 ms | 74.9 MB | 48 KB | 1.8 MB | 1.10 s | 237.1 MB |
| JavaScript | Deno | 117 ms | 125 ms | 68.8 MB | 9.5 MB | 1.8 MB | — | 3 KB |
| TypeScript | Deno | 117 ms | 125 ms | 63.4 MB | 9.5 MB | 1.8 MB | — | 3 KB |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | 127 ms | 125 ms | 68.5 MB | 48 KB | 1.8 MB | 387 ms | 237.1 MB |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 178 ms | 250 ms | 116.5 MB | 21.4 MB | 1.8 MB | 1.54 s | 453 KB |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 182 ms | 313 ms | 116.8 MB | 21.9 MB | 1.8 MB | 3.99 s | 6.1 MB |
| Lua | Lua (PUC-Rio) | 193 ms | 188 ms | 53.3 MB | 5.5 MB | 1.8 MB | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 262 ms | 266 ms | 158.1 MB | 5.5 MB | 1.8 MB | — | 3 KB |
| R | Rscript | 303 ms | 313 ms | 193.2 MB | 11.5 MB | 1.8 MB | — | 2 KB |
| R | magick + tcltk (third-party, 4 packages) | 377 ms | 578 ms | 223.3 MB | 8.7 MB | 1.8 MB | — | 2 KB |
| Python | CPython | 450 ms | 453 ms | 106.9 MB | 5.5 MB | 1.8 MB | — | 2 KB |
| PHP | PHP (Zend VM, no JIT) | 464 ms | 453 ms | 151.2 MB | 5.5 MB | 1.8 MB | — | 3 KB |
| Python | Pillow (third-party, 1 package) | 538 ms | 516 ms | 125.2 MB | 7.6 MB | 1.8 MB | 106 ms | 15.7 MB |
| PHP | Imagick ⚠ (third-party, 2 packages) | 641 ms | 484 ms | 154.3 MB | 51 KB | 1.8 MB | 2.16 s | 30.3 MB |
| Perl | perl | 954 ms | 953 ms | 25.8 MB | 5.5 MB | 1.8 MB | — | 2 KB |
| Perl | Imager (third-party, 1 package) | 1.02 s | 1.03 s | 32.8 MB | 5.9 MB | 1.8 MB | — | 2 KB |

### `http` — HTTP server

| Language | Variant | req/s | p50 | p99 | CPU / 1k req | ready | peak mem | bytes on wire |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 12092 | 0.7 ms | 1.0 ms | 55 ms | 61 ms | 38.4 MB | 4.6 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 11651 | 0.7 ms | 1.0 ms | 148 ms | 95 ms | 57.2 MB | 4.6 MB |
| JavaScript | Node.js | 11589 | 0.7 ms | 1.2 ms | 117 ms | 93 ms | 79.6 MB | 4.5 MB |
| C++ | clang++ -O2 (MSVC target) | 11564 | 0.7 ms | 1.0 ms | 47 ms | 46 ms | 12.9 MB | 4.4 MB |
| C++ | MSVC /O2 | 11532 | 0.7 ms | 1.0 ms | 51 ms | 62 ms | 12.9 MB | 4.4 MB |
| C | GCC -O2 (MinGW-w64, static) | 11315 | 0.7 ms | 1.0 ms | 51 ms | 47 ms | 12.6 MB | 4.4 MB |
| C++ | g++ -O2 (MinGW-w64, static) | 11303 | 0.7 ms | 1.0 ms | 51 ms | 46 ms | 12.8 MB | 4.4 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 11289 | 0.7 ms | 1.0 ms | 43 ms | 47 ms | 12.8 MB | 4.4 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 11245 | 0.7 ms | 1.1 ms | 66 ms | 62 ms | 40.0 MB | 4.6 MB |
| Rust | axum + tokio (third-party, 54 packages) | 11230 | 0.7 ms | 1.0 ms | 141 ms | 61 ms | 15.2 MB | 4.5 MB |
| x86-64 Assembly | NASM win64 + gcc link | 11174 | 0.7 ms | 1.0 ms | 47 ms | 47 ms | 12.6 MB | 4.4 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 11117 | 0.7 ms | 1.0 ms | 43 ms | 46 ms | 12.7 MB | 4.4 MB |
| C++ | cpp-httplib (third-party, 1 package) | 11107 | 0.7 ms | 1.0 ms | 86 ms | 47 ms | 15.5 MB | 4.4 MB |
| Go | Echo (third-party, 1 package) | 11096 | 0.7 ms | 1.0 ms | 152 ms | 62 ms | 26.1 MB | 4.5 MB |
| TypeScript | Node.js (type stripping) | 10950 | 0.7 ms | 1.4 ms | 129 ms | 137 ms | 95.1 MB | 4.5 MB |
| Rust | actix-web (third-party, 104 packages) | 10915 | 0.7 ms | 1.1 ms | 102 ms | 48 ms | 20.4 MB | 4.5 MB |
| C | MSVC /O2 | 10831 | 0.7 ms | 1.1 ms | 55 ms | 47 ms | 12.8 MB | 4.4 MB |
| C | Clang -O2 (MSVC target) | 10819 | 0.7 ms | 1.1 ms | 47 ms | 46 ms | 12.8 MB | 4.4 MB |
| JavaScript | Express (third-party, 65 packages) | 10767 | 0.7 ms | 1.4 ms | 137 ms | 168 ms | 80.5 MB | 4.6 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 10718 | 0.7 ms | 1.1 ms | 145 ms | 46 ms | 26.3 MB | 4.5 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 10715 | 0.7 ms | 1.1 ms | 184 ms | 94 ms | 58.5 MB | 4.6 MB |
| PHP | PHP + OPcache tracing JIT | 10604 | 0.7 ms | 1.2 ms | 63 ms | 46 ms | 32.2 MB | 4.4 MB |
| Go | Gin (third-party, 19 packages) | 10533 | 0.7 ms | 1.2 ms | 156 ms | 61 ms | 27.9 MB | 4.5 MB |
| PHP | PHP (Zend VM, no JIT) | 10502 | 0.8 ms | 1.0 ms | 70 ms | 62 ms | 25.0 MB | 4.4 MB |
| Haskell | GHC -O2 | 10384 | 0.7 ms | 1.1 ms | 63 ms | 62 ms | 26.6 MB | 4.4 MB |
| TypeScript | Express (third-party, 65 packages) | 10209 | 0.8 ms | 1.4 ms | 156 ms | 186 ms | 93.6 MB | 4.6 MB |
| Fortran | GNU Fortran -O2 | 10160 | 0.8 ms | 1.2 ms | 59 ms | 47 ms | 13.8 MB | 4.4 MB |
| C++ | Drogon (third-party, 4 packages) | 10157 | 0.8 ms | 1.2 ms | 137 ms | 60 ms | 22.5 MB | 4.6 MB |
| Common Lisp | SBCL --script | 10129 | 0.8 ms | 1.1 ms | 66 ms | 91 ms | 107.5 MB | 4.4 MB |
| Go | Go (gc) go build | 10063 | 0.8 ms | 1.2 ms | 156 ms | 46 ms | 26.0 MB | 4.5 MB |
| Swift | swiftc -O -static-stdlib | 10044 | 0.8 ms | 1.1 ms | 63 ms | 47 ms | 17.5 MB | 4.4 MB |
| Common Lisp | SBCL executable image | 9963 | 0.8 ms | 1.1 ms | 70 ms | 47 ms | 106.6 MB | 4.4 MB |
| C | GNU libmicrohttpd (third-party, 1 package) | 9844 | 0.8 ms | 1.1 ms | 74 ms | 47 ms | 12.9 MB | 4.5 MB |
| Swift | swiftc -O | 9733 | 0.8 ms | 1.1 ms | 74 ms | 46 ms | 18.5 MB | 4.4 MB |
| Lua | Pegasus (third-party, 6 packages) | 9469 | 0.8 ms | 1.1 ms | 94 ms | 62 ms | 14.6 MB | 4.4 MB |
| TypeScript | Bun | 8969 | 0.9 ms | 2.0 ms | 129 ms | 47 ms | 68.5 MB | 4.5 MB |
| Haskell | servant-server + Warp + lucid (third-party, 131 packages) | 8934 | 0.8 ms | 1.3 ms | 203 ms | 63 ms | 45.7 MB | 4.7 MB |
| JavaScript | Express (third-party, 65 packages) | 8546 | 0.9 ms | 2.1 ms | 145 ms | 94 ms | 79.1 MB | 4.6 MB |
| TypeScript | Express (third-party, 65 packages) | 8362 | 0.9 ms | 2.1 ms | 152 ms | 106 ms | 79.6 MB | 4.6 MB |
| JavaScript | Bun | 8351 | 0.9 ms | 1.9 ms | 125 ms | 61 ms | 67.7 MB | 4.5 MB |
| TypeScript | Fastify (third-party, 50 packages) | 8348 | 0.9 ms | 1.7 ms | 227 ms | 339 ms | 103.4 MB | 4.5 MB |
| JavaScript | Fastify (third-party, 50 packages) | 8344 | 0.9 ms | 1.8 ms | 172 ms | 294 ms | 90.1 MB | 4.5 MB |
| JavaScript | Deno | 8259 | 0.9 ms | 1.7 ms | 129 ms | 124 ms | 83.3 MB | 4.5 MB |
| Java | OpenJDK HotSpot | 8023 | 1.0 ms | 1.6 ms | 457 ms | 94 ms | 209.8 MB | 4.4 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 7830 | 1.0 ms | 1.7 ms | 531 ms | 107 ms | 238.0 MB | 4.4 MB |
| TypeScript | Deno | 7801 | 1.0 ms | 1.8 ms | 148 ms | 108 ms | 83.4 MB | 4.5 MB |
| TypeScript | Fastify (third-party, 50 packages) | 7588 | 1.0 ms | 1.9 ms | 152 ms | 154 ms | 82.1 MB | 4.5 MB |
| Kotlin | Spring Boot (third-party, 40 packages) | 7323 | 1.0 ms | 2.7 ms | 2.04 s | 1.22 s | 283.4 MB | 4.5 MB |
| Perl | perl | 7316 | 1.1 ms | 1.5 ms | 102 ms | 62 ms | 22.0 MB | 4.4 MB |
| JavaScript | Express (third-party, 65 packages) | 7230 | 1.1 ms | 1.9 ms | 164 ms | 202 ms | 104.9 MB | 4.6 MB |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | 7148 | 1.1 ms | 1.8 ms | 309 ms | 63 ms | 122.8 MB | 4.6 MB |
| Java | Spring Boot (third-party, 39 packages) | 7146 | 1.0 ms | 2.6 ms | 1.94 s | 1.13 s | 273.8 MB | 4.5 MB |
| TypeScript | Express (third-party, 65 packages) | 7062 | 1.1 ms | 1.8 ms | 184 ms | 201 ms | 106.1 MB | 4.6 MB |
| JavaScript | Fastify (third-party, 50 packages) | 6948 | 1.1 ms | 2.2 ms | 184 ms | 155 ms | 81.6 MB | 4.5 MB |
| TypeScript | Fastify (third-party, 50 packages) | 6158 | 1.2 ms | 2.4 ms | 227 ms | 340 ms | 109.6 MB | 4.5 MB |
| JavaScript | Fastify (third-party, 50 packages) | 6111 | 1.3 ms | 2.2 ms | 223 ms | 342 ms | 109.3 MB | 4.5 MB |
| Java | Quarkus (third-party, 103 packages) | 5937 | 1.3 ms | 2.9 ms | 1.70 s | 558 ms | 234.0 MB | 4.4 MB |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | 5343 | 1.4 ms | 3.3 ms | 1.56 s | 233 ms | 346.7 MB | 4.4 MB |
| Python | CPython | 5166 | 0.7 ms | 1.1 ms | 141 ms | 108 ms | 29.9 MB | 4.7 MB |
| Python | FastAPI + uvicorn (third-party, 17 packages) | 4104 | 2.0 ms | 3.1 ms | 309 ms | 438 ms | 61.6 MB | 4.6 MB |
| Python | Flask on waitress (third-party, 8 packages) | 3880 | 2.0 ms | 3.0 ms | 387 ms | 340 ms | 51.8 MB | 4.6 MB |
| Python | Django on waitress (third-party, 5 packages) | 3738 | 2.1 ms | 2.9 ms | 398 ms | 434 ms | 56.7 MB | 4.6 MB |
| R | Rscript | 3726 | 2.1 ms | 3.2 ms | 258 ms | 155 ms | 92.6 MB | 4.4 MB |
| Perl | Mojolicious (third-party, 1 package) | 2273 | 3.5 ms | 6.2 ms | 527 ms | 389 ms | 69.2 MB | 4.6 MB |
| Perl | Dancer2 (third-party, 2 packages) | 1696 | 4.6 ms | 7.1 ms | 633 ms | 435 ms | 65.7 MB | 4.6 MB |
| R | plumber (third-party, 20 packages) | 1410 | 5.5 ms | 8.5 ms | 871 ms | 342 ms | 144.1 MB | 4.5 MB |
| PHP | Symfony (third-party, 25 packages) | 883 | 8.6 ms | 14 ms | 1.08 s | 140 ms | 58.2 MB | 4.9 MB |
| PHP | Laravel (third-party, 75 packages) | 198 | 40 ms | 52 ms | 5.10 s | 329 ms | 94.2 MB | 4.9 MB |

### `json` — JSON parse, query and serialize

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| x86-64 Assembly | NASM win64 + gcc link | 103 ms | 109 ms | 44.8 MB | 26.5 MB | 541 KB | 146 ms | 72 KB |
| C | Clang -O2 (MSVC target) | 107 ms | 94 ms | 104.2 MB | 26.5 MB | 460 KB | 199 ms | 183 KB |
| C | GCC -O2 (MinGW-w64, static) | 108 ms | 109 ms | 106.0 MB | 26.5 MB | 460 KB | 282 ms | 73 KB |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | 109 ms | 94 ms | 62.9 MB | 26.5 MB | 453 KB | 1.48 s | 285 KB |
| C | MSVC /O2 | 111 ms | 109 ms | 104.2 MB | 26.5 MB | 460 KB | 211 ms | 178 KB |
| Fortran | GNU Fortran -O2 | 123 ms | 125 ms | 106.2 MB | 26.5 MB | 578 KB | 497 ms | 90 KB |
| TypeScript | Bun | 147 ms | 188 ms | 143.1 MB | 26.5 MB | 453 KB | — | 3 KB |
| JavaScript | Bun | 153 ms | 250 ms | 144.5 MB | 26.5 MB | 453 KB | — | 2 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 160 ms | 141 ms | 127.0 MB | 26.5 MB | 484 KB | 1.42 s | 1.6 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 164 ms | 156 ms | 130.3 MB | 26.5 MB | 484 KB | 1.33 s | 1.6 MB |
| Go | Go (gc) go build | 190 ms | 188 ms | 91.7 MB | 26.5 MB | 453 KB | 1.09 s | 4.0 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 191 ms | 188 ms | 91.1 MB | 26.5 MB | 453 KB | 623 ms | 2.7 MB |
| JavaScript | Node.js | 209 ms | 219 ms | 181.6 MB | 26.5 MB | 453 KB | — | 2 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 239 ms | 234 ms | 211.0 MB | 26.5 MB | 453 KB | 2.09 s | 208 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 241 ms | 234 ms | 209.0 MB | 26.5 MB | 453 KB | 487 ms | 233 KB |
| TypeScript | Node.js (type stripping) | 253 ms | 297 ms | 186.3 MB | 26.5 MB | 453 KB | — | 3 KB |
| C++ | clang++ -O2 (MSVC target) | 266 ms | 266 ms | 152.6 MB | 26.5 MB | 460 KB | 1.11 s | 340 KB |
| JavaScript | Deno | 282 ms | 344 ms | 175.9 MB | 30.5 MB | 453 KB | — | 2 KB |
| TypeScript | Deno | 290 ms | 328 ms | 176.1 MB | 30.5 MB | 453 KB | — | 3 KB |
| C++ | MSVC /O2 | 293 ms | 281 ms | 152.6 MB | 26.5 MB | 460 KB | 1.19 s | 319 KB |
| C | cJSON + PCRE2 (third-party, 2 packages) | 301 ms | 297 ms | 203.0 MB | 26.5 MB | 453 KB | 615 ms | 95 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 338 ms | 328 ms | 211.6 MB | 26.5 MB | 460 KB | 1.52 s | 2.7 MB |
| PHP | PHP (Zend VM, no JIT) | 362 ms | 359 ms | 248.6 MB | 26.5 MB | 453 KB | — | 2 KB |
| Java | OpenJDK HotSpot | 390 ms | 1.14 s | 515.6 MB | 41.5 MB | 453 KB | 443 ms | 14 KB |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 394 ms | 391 ms | 136.3 MB | 26.5 MB | 480 KB | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 397 ms | 391 ms | 259.7 MB | 26.5 MB | 453 KB | — | 2 KB |
| Python | CPython | 408 ms | 391 ms | 252.6 MB | 26.9 MB | 509 KB | — | 2 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 415 ms | 406 ms | 155.0 MB | 26.5 MB | 484 KB | 392 ms | 82 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 420 ms | 422 ms | 156.5 MB | 26.5 MB | 484 KB | 333 ms | 82 KB |
| Java | Jackson + Commons CSV (third-party, 6 packages) | 435 ms | 1.27 s | 275.5 MB | 43.1 MB | 453 KB | 1.35 s | 3.3 MB |
| Common Lisp | SBCL executable image | 495 ms | 500 ms | 518.4 MB | 62.0 MB | 453 KB | 519 ms | 38.0 MB |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | 503 ms | 500 ms | 194.5 MB | 26.5 MB | 453 KB | 3.65 s | 2.9 MB |
| Common Lisp | SBCL --script | 519 ms | 516 ms | 517.3 MB | 62.1 MB | 453 KB | — | 12 KB |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | 579 ms | 578 ms | 459.1 MB | 26.5 MB | 453 KB | 3.56 s | 41.0 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 589 ms | 1.66 s | 522.4 MB | 42.3 MB | 453 KB | 3.67 s | 5.7 MB |
| Haskell | GHC -O2 | 610 ms | 609 ms | 473.2 MB | 26.5 MB | 453 KB | 1.61 s | 21.7 MB |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | 698 ms | 1.84 s | 552.9 MB | 42.9 MB | 453 KB | 4.42 s | 6.4 MB |
| Swift | swiftc -O -static-stdlib | 1.18 s | 1.17 s | 134.6 MB | 26.5 MB | 453 KB | 2.47 s | 50.2 MB |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | 1.20 s | 1.20 s | 241.1 MB | 27.4 MB | 819 KB | 417 ms | 987 KB |
| Swift | swiftc -O | 1.27 s | 1.27 s | 137.1 MB | 26.5 MB | 453 KB | 1.69 s | 58 KB |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 1.29 s | 1.28 s | 724.2 MB | 67.5 MB | 453 KB | 1.24 s | 43.5 MB |
| Lua | Lua (PUC-Rio) | 1.93 s | 1.92 s | 149.5 MB | 26.5 MB | 453 KB | — | 8 KB |
| Perl | perl | 2.92 s | 2.94 s | 260.5 MB | 26.7 MB | 453 KB | — | 5 KB |
| R | Rscript | 8.21 s | 8.17 s | 1.1 GB | 32.5 MB | 453 KB | — | 10 KB |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 11.9 s | 11.9 s | 480.0 MB | 32.6 MB | 453 KB | — | 2 KB |

### `csv` — CSV parse and group-by

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | GCC -O2 (MinGW-w64, static) | 83 ms | 78 ms | 44.2 MB | 31.8 MB | 494 B | 216 ms | 66 KB |
| C | Clang -O2 (MSVC target) | 83 ms | 78 ms | 44.1 MB | 31.8 MB | 494 B | 169 ms | 160 KB |
| Fortran | GNU Fortran -O2 | 84 ms | 78 ms | 45.2 MB | 31.8 MB | 494 B | 300 ms | 75 KB |
| C | MSVC /O2 | 87 ms | 78 ms | 44.1 MB | 31.8 MB | 494 B | 167 ms | 156 KB |
| x86-64 Assembly | NASM win64 + gcc link | 92 ms | 78 ms | 44.2 MB | 31.8 MB | 494 B | 124 ms | 66 KB |
| Go | Go (gc) go build | 108 ms | 109 ms | 20.4 MB | 31.8 MB | 479 B | 512 ms | 2.5 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 109 ms | 109 ms | 20.4 MB | 31.8 MB | 479 B | 463 ms | 1.7 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 109 ms | 94 ms | 44.2 MB | 31.8 MB | 479 B | 374 ms | 176 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 110 ms | 94 ms | 44.1 MB | 31.8 MB | 479 B | 1.66 s | 155 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 122 ms | 109 ms | 66.6 MB | 31.8 MB | 494 B | 819 ms | 2.7 MB |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | 122 ms | 109 ms | 12.4 MB | 31.8 MB | 479 B | 313 ms | 202 KB |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | 127 ms | 125 ms | 55.4 MB | 488 KB | 494 B | 4.10 s | 2.9 MB |
| C++ | clang++ -O2 (MSVC target) | 169 ms | 172 ms | 63.0 MB | 31.8 MB | 494 B | 797 ms | 300 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 174 ms | 172 ms | 168.6 MB | 31.8 MB | 479 B | 1.38 s | 1.4 MB |
| C++ | MSVC /O2 | 188 ms | 188 ms | 63.0 MB | 31.8 MB | 494 B | 744 ms | 283 KB |
| C# | CsvHelper (third-party, 1 package) | 212 ms | 203 ms | 58.2 MB | 31.8 MB | 479 B | 877 ms | 378 KB |
| Haskell | GHC -O2 | 218 ms | 219 ms | 57.4 MB | 31.8 MB | 479 B | 1.10 s | 16.6 MB |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | 221 ms | 219 ms | 60.5 MB | 31.8 MB | 479 B | 336 ms | 377 KB |
| TypeScript | Bun | 232 ms | 250 ms | 146.4 MB | 31.8 MB | 479 B | — | 4 KB |
| JavaScript | Bun | 235 ms | 250 ms | 145.8 MB | 31.8 MB | 479 B | — | 4 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 283 ms | 281 ms | 178.1 MB | 31.8 MB | 479 B | 352 ms | 82 KB |
| JavaScript | Node.js | 287 ms | 313 ms | 132.8 MB | 31.8 MB | 479 B | — | 4 KB |
| TypeScript | Node.js (type stripping) | 317 ms | 328 ms | 150.6 MB | 31.8 MB | 479 B | — | 4 KB |
| JavaScript | Deno | 332 ms | 344 ms | 199.1 MB | 35.8 MB | 479 B | — | 4 KB |
| TypeScript | Deno | 349 ms | 375 ms | 199.3 MB | 35.8 MB | 479 B | — | 4 KB |
| Swift | swiftc -O -static-stdlib | 356 ms | 359 ms | 76.0 MB | 31.8 MB | 479 B | 2.65 s | 49.9 MB |
| Swift | swiftc -O | 362 ms | 359 ms | 78.5 MB | 31.8 MB | 479 B | 1.87 s | 55 KB |
| Java | OpenJDK HotSpot | 369 ms | 578 ms | 504.0 MB | 46.7 MB | 479 B | 370 ms | 7 KB |
| Common Lisp | SBCL executable image | 381 ms | 391 ms | 355.7 MB | 67.3 MB | 479 B | 498 ms | 38.0 MB |
| Java | Jackson + Commons CSV (third-party, 6 packages) | 401 ms | 656 ms | 292.1 MB | 47.1 MB | 479 B | 1.27 s | 3.3 MB |
| Common Lisp | SBCL --script | 406 ms | 406 ms | 356.5 MB | 67.4 MB | 479 B | — | 6 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 430 ms | 719 ms | 481.8 MB | 47.4 MB | 479 B | 3.30 s | 5.7 MB |
| Kotlin | kotlin-csv (third-party, 5 packages) | 437 ms | 813 ms | 411.9 MB | 47.4 MB | 479 B | 4.96 s | 7.4 MB |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | 559 ms | 547 ms | 26.5 MB | 31.8 MB | 479 B | 2.28 s | 32.0 MB |
| Python | CPython | 572 ms | 563 ms | 20.2 MB | 31.8 MB | 494 B | — | 2 KB |
| Perl | Text::CSV_XS (third-party, 1 package) | 686 ms | 688 ms | 21.0 MB | 31.9 MB | 494 B | — | 2 KB |
| JavaScript | csv-parse (third-party, 1 package) | 728 ms | 813 ms | 59.7 MB | 31.9 MB | 479 B | 692 ms | 1.5 MB |
| PHP | PHP + OPcache tracing JIT | 734 ms | 734 ms | 31.9 MB | 31.8 MB | 479 B | — | 2 KB |
| JavaScript | csv-parse (third-party, 1 package) | 758 ms | 891 ms | 81.3 MB | 31.9 MB | 479 B | 651 ms | 1.5 MB |
| PHP | PHP (Zend VM, no JIT) | 772 ms | 781 ms | 24.6 MB | 31.8 MB | 479 B | — | 2 KB |
| TypeScript | csv-parse (third-party, 1 package) | 789 ms | 938 ms | 81.3 MB | 31.9 MB | 479 B | 689 ms | 1.5 MB |
| JavaScript | csv-parse (third-party, 1 package) | 794 ms | 906 ms | 63.1 MB | 35.9 MB | 479 B | 692 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 805 ms | 922 ms | 62.7 MB | 35.9 MB | 479 B | 681 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 809 ms | 938 ms | 73.5 MB | 31.9 MB | 479 B | 690 ms | 1.5 MB |
| Python | pandas (third-party, 4 packages) | 858 ms | 688 ms | 170.2 MB | 47.8 MB | 754 B | 115 ms | 124.2 MB |
| R | Rscript | 963 ms | 953 ms | 185.8 MB | 37.7 MB | 494 B | — | 2 KB |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 1.02 s | 1.02 s | 231.7 MB | 14.0 MB | 616 B | — | 2 KB |
| Lua | Lua (PUC-Rio) | 1.22 s | 1.20 s | 48.8 MB | 31.8 MB | 494 B | — | 3 KB |
| PHP | league/csv (third-party, 1 package) | 1.31 s | 1.31 s | 25.3 MB | 31.9 MB | 479 B | 4.63 s | 538 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.41 s | 1.39 s | 36.5 MB | 31.8 MB | 479 B | 1.45 s | 1.9 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.72 s | 1.83 s | 59.5 MB | 31.8 MB | 479 B | 333 ms | 81 KB |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 1.91 s | 1.91 s | 61.0 MB | 31.8 MB | 494 B | — | 2 KB |
| Perl | perl | 2.24 s | 2.23 s | 49.5 MB | 31.8 MB | 494 B | — | 3 KB |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 5.49 s | 5.45 s | 132.3 MB | 92.1 MB | 479 B | 1.68 s | 62.8 MB |

### `fswalk` — Directory tree walk

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 49 ms | 47 ms | 12.2 MB | — | 346 B | 1.54 s | 173 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 50 ms | 47 ms | 20.4 MB | — | 346 B | 1.29 s | 1.4 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 50 ms | 47 ms | 12.3 MB | — | 346 B | 310 ms | 190 KB |
| x86-64 Assembly | NASM win64 + gcc link | 52 ms | 47 ms | 14.1 MB | — | 363 B | 118 ms | 66 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 56 ms | 47 ms | 20.4 MB | — | 346 B | 1.26 s | 1.4 MB |
| Fortran | GNU Fortran -O2 | 57 ms | 63 ms | 13.2 MB | — | 363 B | 486 ms | 87 KB |
| C | GCC -O2 (MinGW-w64, static) | 58 ms | 47 ms | 12.4 MB | — | 363 B | 501 ms | 66 KB |
| C | MSVC /O2 | 60 ms | 63 ms | 12.2 MB | — | 363 B | 218 ms | 141 KB |
| C | Clang -O2 (MSVC target) | 60 ms | 47 ms | 12.1 MB | — | 363 B | 226 ms | 145 KB |
| Go | Go (gc) go build | 65 ms | 63 ms | 20.1 MB | — | 346 B | 476 ms | 2.7 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 66 ms | 63 ms | 20.0 MB | — | 346 B | 446 ms | 1.8 MB |
| Python | CPython | 73 ms | 78 ms | 19.7 MB | 31 KB | 363 B | — | 2 KB |
| C++ | clang++ -O2 (MSVC target) | 75 ms | 63 ms | 12.0 MB | — | 363 B | 1.40 s | 342 KB |
| C++ | MSVC /O2 | 75 ms | 63 ms | 11.9 MB | — | 363 B | 1.33 s | 303 KB |
| JavaScript | Bun | 99 ms | 94 ms | 39.9 MB | 3 KB | 346 B | — | 3 KB |
| TypeScript | Bun | 99 ms | 94 ms | 40.0 MB | 3 KB | 346 B | — | 3 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 109 ms | 109 ms | 44.6 MB | — | 346 B | 382 ms | 81 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 119 ms | 125 ms | 46.5 MB | — | 346 B | 309 ms | 81 KB |
| Java | OpenJDK HotSpot | 128 ms | 281 ms | 76.2 MB | 15.0 MB | 346 B | 391 ms | 8 KB |
| JavaScript | Node.js | 139 ms | 141 ms | 52.7 MB | 15 KB | 346 B | — | 3 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 146 ms | 297 ms | 79.1 MB | 15.7 MB | 346 B | 3.18 s | 5.7 MB |
| TypeScript | Node.js (type stripping) | 166 ms | 188 ms | 68.7 MB | 18 KB | 346 B | — | 3 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 233 ms | 219 ms | 12.6 MB | — | 363 B | 1.28 s | 2.9 MB |
| TypeScript | Deno | 526 ms | 531 ms | 59.2 MB | 4.1 MB | 346 B | — | 3 KB |
| JavaScript | Deno | 534 ms | 547 ms | 59.0 MB | 4.0 MB | 346 B | — | 3 KB |
| Swift | swiftc -O -static-stdlib | 566 ms | 563 ms | 20.1 MB | — | 346 B | 2.09 s | 49.9 MB |
| Swift | swiftc -O | 574 ms | 563 ms | 22.7 MB | — | 346 B | 1.30 s | 39 KB |
| Common Lisp | SBCL executable image | 602 ms | 594 ms | 104.4 MB | 35.6 MB | 346 B | 482 ms | 38.0 MB |
| Common Lisp | SBCL --script | 631 ms | 625 ms | 105.0 MB | 35.6 MB | 346 B | — | 4 KB |
| R | Rscript | 689 ms | 672 ms | 129.3 MB | 6.0 MB | 363 B | — | 2 KB |
| PHP | PHP (Zend VM, no JIT) | 725 ms | 719 ms | 27.8 MB | 3 KB | 346 B | — | 3 KB |
| PHP | PHP + OPcache tracing JIT | 735 ms | 734 ms | 35.3 MB | 3 KB | 346 B | — | 3 KB |
| Haskell | GHC -O2 | 833 ms | 813 ms | 25.0 MB | — | 363 B | 1.21 s | 19.4 MB |

### `gunzip` — gzip decompression

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 108 ms | 94 ms | 17.0 MB | 18.0 MB | 68 B | 1.30 s | 1.4 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 126 ms | 125 ms | 17.3 MB | 18.0 MB | 68 B | 1.30 s | 1.4 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 138 ms | 141 ms | 30.9 MB | 18.0 MB | 68 B | 338 ms | 79 KB |
| JavaScript | Bun | 153 ms | 141 ms | 123.4 MB | 18.0 MB | 68 B | — | 2 KB |
| TypeScript | Bun | 154 ms | 141 ms | 123.4 MB | 18.0 MB | 68 B | — | 2 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 163 ms | 156 ms | 36.3 MB | 18.0 MB | 68 B | 303 ms | 79 KB |
| x86-64 Assembly | NASM win64 + gcc link | 179 ms | 172 ms | 78.1 MB | 18.0 MB | 72 B | 123 ms | 66 KB |
| JavaScript | Node.js | 180 ms | 172 ms | 139.1 MB | 18.0 MB | 68 B | — | 2 KB |
| C | GCC -O2 (MinGW-w64, static) | 189 ms | 188 ms | 78.0 MB | 18.0 MB | 72 B | 249 ms | 67 KB |
| C | Clang -O2 (MSVC target) | 189 ms | 172 ms | 77.8 MB | 18.0 MB | 72 B | 214 ms | 165 KB |
| C | MSVC /O2 | 194 ms | 188 ms | 77.8 MB | 18.0 MB | 72 B | 181 ms | 159 KB |
| Go | Go (gc) go build | 196 ms | 188 ms | 14.9 MB | 18.0 MB | 68 B | 459 ms | 2.7 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 198 ms | 188 ms | 15.0 MB | 18.0 MB | 68 B | 454 ms | 1.8 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 205 ms | 219 ms | 81.3 MB | 33.3 MB | 68 B | 2.92 s | 5.7 MB |
| TypeScript | Node.js (type stripping) | 208 ms | 203 ms | 152.8 MB | 18.0 MB | 68 B | — | 2 KB |
| Java | OpenJDK HotSpot | 210 ms | 234 ms | 88.5 MB | 32.9 MB | 68 B | 347 ms | 3 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 213 ms | 219 ms | 65.1 MB | 18.0 MB | 72 B | 921 ms | 2.7 MB |
| Perl | perl | 215 ms | 219 ms | 40.0 MB | 18.1 MB | 72 B | — | 2 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 217 ms | 219 ms | 64.1 MB | 18.0 MB | 68 B | 1.38 s | 143 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 219 ms | 203 ms | 64.1 MB | 18.0 MB | 68 B | 402 ms | 164 KB |
| C++ | MSVC /O2 | 231 ms | 219 ms | 65.5 MB | 18.0 MB | 72 B | 783 ms | 284 KB |
| C++ | clang++ -O2 (MSVC target) | 241 ms | 250 ms | 65.5 MB | 18.0 MB | 72 B | 857 ms | 302 KB |
| Swift | swiftc -O -static-stdlib | 261 ms | 266 ms | 72.1 MB | 18.0 MB | 72 B | 2.73 s | 49.9 MB |
| Fortran | GNU Fortran -O2 | 262 ms | 250 ms | 65.3 MB | 18.0 MB | 72 B | 293 ms | 73 KB |
| Swift | swiftc -O | 269 ms | 281 ms | 74.7 MB | 18.0 MB | 72 B | 1.95 s | 44 KB |
| JavaScript | Deno | 294 ms | 281 ms | 143.3 MB | 22.0 MB | 68 B | — | 2 KB |
| Haskell | GHC -O2 | 302 ms | 297 ms | 76.5 MB | 18.0 MB | 71 B | 1.42 s | 15.9 MB |
| TypeScript | Deno | 305 ms | 297 ms | 143.4 MB | 22.0 MB | 68 B | — | 2 KB |
| R | Rscript | 339 ms | 328 ms | 261.2 MB | 24.0 MB | 72 B | — | 2 KB |
| Common Lisp | SBCL executable image | 394 ms | 391 ms | 132.5 MB | 53.5 MB | 68 B | 513 ms | 38.0 MB |
| Common Lisp | SBCL --script | 442 ms | 438 ms | 141.4 MB | 53.6 MB | 68 B | — | 13 KB |
| PHP | PHP + OPcache tracing JIT | 848 ms | 844 ms | 56.6 MB | 18.0 MB | 68 B | — | 3 KB |
| PHP | PHP (Zend VM, no JIT) | 1.34 s | 1.33 s | 49.0 MB | 18.0 MB | 68 B | — | 3 KB |
| Python | CPython | 2.43 s | 2.42 s | 42.7 MB | 18.0 MB | 72 B | — | 2 KB |
| Lua | Lua (PUC-Rio) | 2.81 s | 2.78 s | 68.9 MB | 18.0 MB | 72 B | — | 8 KB |

### `ui-window` — GUI window start-up

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Swift | swiftc -O -static-stdlib | 55 ms | 31 ms | 21.4 MB | 60 B | 48 B | 1.24 s | 5.1 MB |
| Swift | swiftc -O | 56 ms | 47 ms | 21.7 MB | 60 B | 48 B | 1.14 s | 35 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 58 ms | 47 ms | 21.1 MB | 60 B | 45 B | 367 ms | 1.6 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 70 ms | 47 ms | 19.6 MB | 60 B | 45 B | 290 ms | 141 KB |
| Fortran | GNU Fortran -O2 | 72 ms | 31 ms | 19.4 MB | 60 B | 48 B | 375 ms | 84 KB |
| JavaScript | Bun | 73 ms | 78 ms | 35.8 MB | 33 KB | 45 B | — | 17 KB |
| Haskell | GHC -O2 | 73 ms | 31 ms | 21.8 MB | 60 B | 48 B | 942 ms | 10.9 MB |
| C++ | g++ -O2 (MinGW-w64, static) | 73 ms | 63 ms | 18.9 MB | 60 B | 48 B | 1.24 s | 2.6 MB |
| Common Lisp | SBCL executable image | 74 ms | 63 ms | 57.8 MB | 35.6 MB | 45 B | 492 ms | 38.0 MB |
| C | Clang -O2 (MSVC target) | 77 ms | 47 ms | 21.5 MB | 60 B | 48 B | 213 ms | 146 KB |
| C++ | clang++ -O2 (MSVC target) | 78 ms | 63 ms | 21.6 MB | 60 B | 48 B | 865 ms | 224 KB |
| x86-64 Assembly | NASM win64 + gcc link | 80 ms | 63 ms | 21.9 MB | 60 B | 48 B | 119 ms | 67 KB |
| Go | Go (gc) go build | 81 ms | 63 ms | 24.3 MB | 60 B | 45 B | 433 ms | 2.4 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 81 ms | 47 ms | 21.1 MB | 60 B | 45 B | 1.19 s | 124 KB |
| TypeScript | Bun | 81 ms | 63 ms | 36.4 MB | 36 KB | 45 B | — | 19 KB |
| C | MSVC /O2 | 82 ms | 47 ms | 21.5 MB | 60 B | 48 B | 205 ms | 142 KB |
| C++ | MSVC /O2 | 84 ms | 47 ms | 22.3 MB | 60 B | 48 B | 907 ms | 215 KB |
| C++ | MFC, MSVC /O2 (static) | 88 ms | 63 ms | 26.4 MB | 60 B | 48 B | 1.46 s | 2.5 MB |
| PHP | PHP (Zend VM, no JIT) | 94 ms | 78 ms | 31.8 MB | 22 KB | 45 B | — | 22 KB |
| PHP | PHP + OPcache tracing JIT | 96 ms | 78 ms | 36.1 MB | 22 KB | 45 B | — | 22 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 96 ms | 63 ms | 35.6 MB | — | 519 B | 5.96 s | 13.9 MB |
| C | GCC -O2 (MinGW-w64, static) | 97 ms | 47 ms | 19.7 MB | 60 B | 48 B | 502 ms | 68 KB |
| Common Lisp | SBCL --script | 98 ms | 94 ms | 71.7 MB | 35.6 MB | 45 B | — | 21 KB |
| JavaScript | Node.js | 102 ms | 78 ms | 51.3 MB | 29 KB | 212 B | — | 17 KB |
| C++ | wxWidgets (third-party, 1 package) | 105 ms | 78 ms | 27.5 MB | 60 B | 48 B | 2.06 s | 12.9 MB |
| Python | CPython + ctypes (OS GUI API) | 108 ms | 78 ms | 31.6 MB | 274 KB | 48 B | — | 19 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 110 ms | 78 ms | 35.6 MB | — | 519 B | 5.70 s | 13.9 MB |
| TypeScript | Node.js (type stripping) | 127 ms | 141 ms | 68.8 MB | 51 KB | 212 B | — | 19 KB |
| TypeScript | Deno | 141 ms | 141 ms | 54.8 MB | 4.2 MB | 45 B | — | 19 KB |
| JavaScript | Deno | 144 ms | 125 ms | 54.5 MB | 4.1 MB | 45 B | — | 17 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 162 ms | 156 ms | 56.0 MB | — | 45 B | 344 ms | 80 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 163 ms | 141 ms | 56.6 MB | — | 45 B | 509 ms | 80 KB |
| Python | CPython | 169 ms | 94 ms | 37.3 MB | 1.1 MB | 48 B | — | 1 KB |
| C++ | Qt Widgets (third-party, 1 package) | 229 ms | 203 ms | 48.3 MB | 244 KB | 56 B | 2.76 s | 44.7 MB |
| R | Rscript | 255 ms | 234 ms | 93.3 MB | 6.5 MB | 48 B | — | 2 KB |
| Perl | Prima (third-party, 1 package) | 281 ms | 266 ms | 47.4 MB | 738 KB | 48 B | — | 1 KB |
| Java | SWT (third-party, 1 package) | 327 ms | 578 ms | 89.3 MB | 17.0 MB | 45 B | 1.39 s | 2.9 MB |
| Python | PySide6 (third-party, 2 packages) | 353 ms | 328 ms | 69.6 MB | 2.3 MB | 56 B | 113 ms | 215.9 MB |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) (first-party, 1 package) | 359 ms | 422 ms | 133.6 MB | 237 KB | 5 KB | 1.05 s | 37.3 MB |
| JavaScript | Electron (third-party, 13 packages) | 427 ms | 656 ms | 298.9 MB | 3.9 MB | 582 KB | 2.43 s | 371.4 MB |
| TypeScript | Electron (third-party, 13 packages) | 431 ms | 625 ms | 326.1 MB | 3.9 MB | 582 KB | 2.22 s | 371.4 MB |
| Go | Fyne (third-party, 25 packages) | 484 ms | 484 ms | 178.4 MB | 2.7 MB | 356 KB | 4.64 s | 42.3 MB |
| C# | WPF, .NET 11 (CoreCLR JIT) | 490 ms | 453 ms | 125.6 MB | 752 KB | 6 KB | 355 ms | 80 KB |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | 509 ms | 484 ms | 122.3 MB | 753 KB | 6 KB | 336 ms | 81 KB |
| Java | AWT, OpenJDK HotSpot | 535 ms | 438 ms | 123.0 MB | 18.5 MB | 6 KB | 370 ms | 4 KB |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 546 ms | 469 ms | 124.5 MB | 18.9 MB | 6 KB | 3.14 s | 5.7 MB |
| Rust | eframe/egui (third-party, 180 packages) | 632 ms | 500 ms | 234.0 MB | 2.4 MB | 6 KB | 6.16 s | 13.9 MB |
| C# | Avalonia (third-party, 25 packages) | 720 ms | 719 ms | 134.8 MB | 242 KB | 2 KB | 5.46 s | 561.3 MB |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 745 ms | 766 ms | 134.9 MB | 243 KB | 2 KB | 530 ms | 561.3 MB |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) (first-party, 10 packages) | 804 ms | 953 ms | 173.2 MB | 580 KB | 4 KB | 3.10 s | 158.7 MB |
| Java | OpenJDK HotSpot | 890 ms | 906 ms | 132.8 MB | 19.7 MB | 6 KB | 353 ms | 4 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 897 ms | 906 ms | 132.9 MB | 20.1 MB | 6 KB | 2.91 s | 5.7 MB |
| Rust | iced (third-party, 165 packages) | 976 ms | 781 ms | 175.7 MB | 2.8 MB | 6 KB | 1.66 s | 10.8 MB |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 1.13 s | 2.19 s | 212.4 MB | 25.6 MB | 3 KB | 1.39 s | 9.2 MB |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | 1.18 s | 2.03 s | 205.5 MB | 2.8 MB | 3 KB | 2.75 s | 76.1 MB |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 1.19 s | 1.73 s | 290.2 MB | 27.1 MB | 8 KB | 6.45 s | 33.8 MB |
| C | GTK 4 (third-party, 1 package) | 1.20 s | 1.97 s | 201.3 MB | 2.4 MB | 3 KB | 3.85 s | 67 KB |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | 1.32 s | 2.30 s | 200.0 MB | 2.5 MB | 43 KB | 490 ms | 85 KB |

### `ui-list` — GUI list with 100,000 items

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C++ | wxWidgets (third-party, 1 package) | 135 ms | 109 ms | 43.5 MB | 2.8 MB | 126 B | 2.01 s | 13.0 MB |
| C++ | Qt Widgets (third-party, 1 package) | 206 ms | 219 ms | 65.2 MB | 3.0 MB | 134 B | 2.06 s | 44.7 MB |
| Perl | Prima (third-party, 1 package) | 313 ms | 313 ms | 72.2 MB | 3.3 MB | 126 B | — | 2 KB |
| Java | SWT (third-party, 1 package) | 325 ms | 609 ms | 100.1 MB | 19.9 MB | 122 B | 1.39 s | 2.9 MB |
| Python | PySide6 (third-party, 2 packages) | 371 ms | 344 ms | 106.2 MB | 5.1 MB | 134 B | 160 ms | 215.9 MB |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) (first-party, 1 package) | 377 ms | 453 ms | 148.1 MB | 3.0 MB | 4 KB | 527 ms | 37.3 MB |
| Go | Fyne (third-party, 25 packages) | 484 ms | 422 ms | 170.8 MB | 4.7 MB | 356 KB | 1.71 s | 42.4 MB |
| C | Clang -O2 (MSVC target) | 517 ms | 359 ms | 29.8 MB | 2.8 MB | 126 B | 238 ms | 161 KB |
| C# | WPF, .NET 11 (CoreCLR JIT) | 518 ms | 500 ms | 138.6 MB | 3.5 MB | 5 KB | 356 ms | 80 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 528 ms | 344 ms | 39.5 MB | 2.8 MB | 126 B | 1.12 s | 2.6 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 536 ms | 344 ms | 30.2 MB | 2.8 MB | 122 B | 1.33 s | 137 KB |
| C++ | clang++ -O2 (MSVC target) | 536 ms | 375 ms | 41.7 MB | 2.8 MB | 126 B | 829 ms | 294 KB |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | 536 ms | 531 ms | 138.2 MB | 3.5 MB | 6 KB | 358 ms | 80 KB |
| C | GCC -O2 (MinGW-w64, static) | 545 ms | 359 ms | 30.7 MB | 2.8 MB | 126 B | 514 ms | 70 KB |
| C++ | MSVC /O2 | 549 ms | 391 ms | 40.9 MB | 2.8 MB | 126 B | 715 ms | 277 KB |
| C++ | MFC, MSVC /O2 (static) | 549 ms | 391 ms | 42.4 MB | 2.8 MB | 126 B | 1.34 s | 2.5 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 561 ms | 375 ms | 27.4 MB | 2.8 MB | 122 B | 367 ms | 159 KB |
| Go | Go (gc) go build | 565 ms | 422 ms | 39.9 MB | 2.8 MB | 122 B | 494 ms | 2.6 MB |
| C | MSVC /O2 | 568 ms | 406 ms | 32.5 MB | 2.8 MB | 126 B | 219 ms | 157 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 583 ms | 422 ms | 39.3 MB | 2.8 MB | 122 B | 451 ms | 1.7 MB |
| Rust | eframe/egui (third-party, 180 packages) | 587 ms | 469 ms | 243.9 MB | 5.2 MB | 5 KB | 1.50 s | 13.9 MB |
| Swift | swiftc -O | 609 ms | 453 ms | 41.5 MB | 2.8 MB | 126 B | 1.63 s | 43 KB |
| TypeScript | Bun | 618 ms | 406 ms | 75.1 MB | 2.8 MB | 122 B | — | 18 KB |
| Swift | swiftc -O -static-stdlib | 620 ms | 422 ms | 39.1 MB | 2.8 MB | 126 B | 2.47 s | 49.9 MB |
| JavaScript | Bun | 627 ms | 500 ms | 75.6 MB | 2.8 MB | 122 B | — | 16 KB |
| Fortran | GNU Fortran -O2 | 627 ms | 406 ms | 28.1 MB | 2.8 MB | 126 B | 423 ms | 88 KB |
| Common Lisp | SBCL executable image | 645 ms | 484 ms | 113.5 MB | 38.4 MB | 122 B | 506 ms | 38.0 MB |
| JavaScript | Deno | 659 ms | 500 ms | 90.2 MB | 6.8 MB | 122 B | — | 16 KB |
| TypeScript | Deno | 660 ms | 484 ms | 90.9 MB | 7.0 MB | 122 B | — | 18 KB |
| Common Lisp | SBCL --script | 661 ms | 500 ms | 130.4 MB | 38.4 MB | 122 B | — | 16 KB |
| x86-64 Assembly | NASM win64 + gcc link | 680 ms | 422 ms | 30.3 MB | 2.8 MB | 126 B | 261 ms | 69 KB |
| PHP | PHP (Zend VM, no JIT) | 684 ms | 453 ms | 53.1 MB | 2.8 MB | 122 B | — | 22 KB |
| Haskell | GHC -O2 | 713 ms | 453 ms | 62.8 MB | 2.8 MB | 126 B | 1.02 s | 15.4 MB |
| TypeScript | Node.js (type stripping) | 713 ms | 641 ms | 99.4 MB | 2.8 MB | 289 B | — | 18 KB |
| PHP | PHP + OPcache tracing JIT | 721 ms | 500 ms | 61.8 MB | 2.8 MB | 122 B | — | 22 KB |
| JavaScript | Node.js | 723 ms | 500 ms | 83.5 MB | 2.8 MB | 289 B | — | 16 KB |
| Python | CPython + ctypes (OS GUI API) | 761 ms | 578 ms | 43.7 MB | 3.1 MB | 126 B | — | 16 KB |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 818 ms | 828 ms | 150.0 MB | 3.0 MB | 2 KB | 480 ms | 561.3 MB |
| C# | Avalonia (third-party, 25 packages) | 824 ms | 797 ms | 150.1 MB | 3.0 MB | 2 KB | 511 ms | 561.3 MB |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) (first-party, 10 packages) | 833 ms | 969 ms | 218.4 MB | 3.4 MB | 4 KB | 2.09 s | 158.7 MB |
| Java | OpenJDK HotSpot | 902 ms | 969 ms | 146.9 MB | 23.0 MB | 6 KB | 385 ms | 5 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 920 ms | 984 ms | 152.8 MB | 23.6 MB | 6 KB | 2.94 s | 5.7 MB |
| C | GTK 4 (third-party, 1 package) | 1.13 s | 1.97 s | 213.5 MB | 5.3 MB | 2 KB | 584 ms | 72 KB |
| Python | CPython | 1.16 s | 859 ms | 55.1 MB | 3.9 MB | 126 B | — | 1 KB |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | 1.17 s | 1.98 s | 248.6 MB | 5.6 MB | 2 KB | 2.64 s | 77.2 MB |
| JavaScript | Electron (third-party, 13 packages) | 1.18 s | 2.33 s | 999.5 MB | 12.7 MB | 6.6 MB | 2.10 s | 371.4 MB |
| TypeScript | Electron (third-party, 13 packages) | 1.20 s | 2.11 s | 1.0 GB | 12.7 MB | 6.6 MB | 2.08 s | 371.4 MB |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | 1.20 s | 2.09 s | 214.7 MB | 5.5 MB | 42 KB | 599 ms | 92 KB |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 1.21 s | 2.48 s | 224.4 MB | 28.7 MB | 2 KB | 1.38 s | 9.2 MB |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 1.23 s | 1.77 s | 310.8 MB | 30.4 MB | 7 KB | 5.58 s | 33.8 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.35 s | 1.14 s | 57.0 MB | 2.8 MB | 596 B | 6.44 s | 14.9 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.36 s | 1.19 s | 56.7 MB | 2.8 MB | 596 B | 6.49 s | 14.9 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.37 s | 1.27 s | 79.4 MB | 2.8 MB | 122 B | 362 ms | 80 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.41 s | 1.27 s | 79.0 MB | 2.8 MB | 122 B | 419 ms | 80 KB |
| R | Rscript | 1.49 s | 1.20 s | 288.9 MB | 9.3 MB | 126 B | — | 2 KB |
| Rust | iced (third-party, 165 packages) | 3.83 s | 3.66 s | 1.2 GB | 5.6 MB | 6 KB | 946 ms | 10.8 MB |
| Java | AWT, OpenJDK HotSpot | 11.1 s | 7.44 s | 172.1 MB | 21.3 MB | 5 KB | 417 ms | 5 KB |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 11.3 s | 7.58 s | 171.3 MB | 21.8 MB | 5 KB | 3.19 s | 5.7 MB |

### `biz-desktop` — Customer records desktop app

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Fortran | GNU Fortran -O2 | 147 ms | 94 ms | 22.8 MB | 659 B | 467 B | 923 ms | 132 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 157 ms | 94 ms | 29.2 MB | 659 B | 451 B | 953 ms | 6.6 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 162 ms | 78 ms | 25.2 MB | 659 B | 451 B | 2.02 s | 185 KB |
| Swift | swiftc -O -static-stdlib | 170 ms | 109 ms | 32.4 MB | 659 B | 451 B | 4.60 s | 51.3 MB |
| C | libcurl (third-party, 10 packages) | 174 ms | 109 ms | 25.9 MB | 659 B | 467 B | 2.09 s | 3.7 MB |
| JavaScript | Bun | 175 ms | 94 ms | 49.6 MB | 51 KB | 451 B | — | 25 KB |
| C++ | cpp-httplib (third-party, 1 package) | 175 ms | 109 ms | 26.4 MB | 659 B | 467 B | 9.64 s | 3.7 MB |
| Swift | swiftc -O | 176 ms | 141 ms | 35.8 MB | 659 B | 451 B | 3.75 s | 117 KB |
| C | MSVC /O2 | 179 ms | 109 ms | 26.6 MB | 659 B | 467 B | 371 ms | 213 KB |
| Go | Go (gc) go build | 183 ms | 125 ms | 32.1 MB | 659 B | 451 B | 950 ms | 9.6 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 183 ms | 109 ms | 25.1 MB | 659 B | 451 B | 742 ms | 222 KB |
| C | GCC -O2 (MinGW-w64, static) | 185 ms | 94 ms | 26.5 MB | 659 B | 467 B | 754 ms | 96 KB |
| TypeScript | Bun | 185 ms | 109 ms | 48.9 MB | 57 KB | 451 B | — | 29 KB |
| Common Lisp | SBCL executable image | 187 ms | 141 ms | 77.9 MB | 36.1 MB | 451 B | 588 ms | 38.6 MB |
| Haskell | GHC -O2 | 189 ms | 141 ms | 44.1 MB | 659 B | 451 B | 1.81 s | 15.6 MB |
| C++ | MSVC /O2 | 191 ms | 125 ms | 29.0 MB | 659 B | 467 B | 1.29 s | 346 KB |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 72 packages) | 192 ms | 109 ms | 26.5 MB | 659 B | 451 B | 1.04 s | 1.7 MB |
| C++ | MFC, MSVC /O2 (static) | 194 ms | 141 ms | 30.6 MB | 659 B | 467 B | 2.74 s | 2.6 MB |
| Haskell | http-client (third-party, 24 packages) | 197 ms | 141 ms | 43.2 MB | 659 B | 451 B | 2.47 s | 29.6 MB |
| C++ | g++ -O2 (MinGW-w64, static) | 199 ms | 125 ms | 28.5 MB | 659 B | 467 B | 2.30 s | 2.7 MB |
| PHP | PHP (Zend VM, no JIT) | 201 ms | 141 ms | 35.7 MB | 37 KB | 451 B | — | 36 KB |
| C | Clang -O2 (MSVC target) | 207 ms | 109 ms | 27.2 MB | 659 B | 467 B | 1.07 s | 218 KB |
| C++ | clang++ -O2 (MSVC target) | 208 ms | 109 ms | 28.8 MB | 659 B | 467 B | 1.23 s | 388 KB |
| PHP | Guzzle (third-party, 9 packages) | 212 ms | 156 ms | 39.1 MB | 957 KB | 451 B | 5.71 s | 1.9 MB |
| PHP | PHP + OPcache tracing JIT | 217 ms | 125 ms | 39.9 MB | 37 KB | 451 B | — | 36 KB |
| TypeScript | axios (third-party, 26 packages) | 223 ms | 188 ms | 67.0 MB | 989 KB | 451 B | 771 ms | 3.0 MB |
| JavaScript | Node.js | 228 ms | 203 ms | 67.4 MB | 37 KB | 617 B | — | 25 KB |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | 228 ms | 141 ms | 98.1 MB | 55.8 MB | 451 B | 2.64 s | 58.2 MB |
| JavaScript | axios (third-party, 26 packages) | 229 ms | 203 ms | 67.1 MB | 983 KB | 451 B | 809 ms | 3.0 MB |
| JavaScript | Deno | 232 ms | 172 ms | 63.9 MB | 4.1 MB | 451 B | — | 25 KB |
| x86-64 Assembly | NASM win64 + gcc link | 235 ms | 109 ms | 27.6 MB | 659 B | 467 B | 168 ms | 98 KB |
| TypeScript | Deno | 247 ms | 203 ms | 64.7 MB | 4.2 MB | 451 B | — | 29 KB |
| C++ | wxWidgets (third-party, 1 package) | 253 ms | 188 ms | 35.4 MB | 659 B | 467 B | 2.63 s | 13.7 MB |
| TypeScript | Node.js (type stripping) | 256 ms | 250 ms | 85.0 MB | 71 KB | 618 B | — | 29 KB |
| Common Lisp | SBCL --script | 283 ms | 219 ms | 112.1 MB | 36.1 MB | 451 B | — | 38 KB |
| JavaScript | axios (third-party, 26 packages) | 294 ms | 234 ms | 78.2 MB | 679 KB | 617 B | 795 ms | 3.0 MB |
| TypeScript | axios (third-party, 26 packages) | 295 ms | 266 ms | 72.1 MB | 5.2 MB | 451 B | 853 ms | 3.0 MB |
| JavaScript | axios (third-party, 26 packages) | 295 ms | 266 ms | 71.9 MB | 4.8 MB | 451 B | 787 ms | 3.0 MB |
| Python | CPython + ctypes (OS GUI API) | 304 ms | 188 ms | 43.6 MB | 1.7 MB | 467 B | — | 29 KB |
| TypeScript | axios (third-party, 26 packages) | 329 ms | 281 ms | 94.0 MB | 684 KB | 618 B | 807 ms | 3.0 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 420 ms | 281 ms | 42.3 MB | 659 B | 925 B | 6.58 s | 15.4 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 445 ms | 281 ms | 40.9 MB | 659 B | 925 B | 6.53 s | 15.1 MB |
| JavaScript | Electron (third-party, 13 packages) | 486 ms | 781 ms | 355.2 MB | 4.0 MB | 712 KB | 2.08 s | 371.4 MB |
| TypeScript | Electron (third-party, 13 packages) | 493 ms | 797 ms | 382.1 MB | 4.0 MB | 718 KB | 2.38 s | 371.4 MB |
| Perl | Prima (third-party, 1 package) | 501 ms | 469 ms | 67.8 MB | 1.3 MB | 910 B | — | 11 KB |
| Go | Fyne (third-party, 25 packages) | 542 ms | 516 ms | 170.4 MB | 11.0 MB | 356 KB | 1.63 s | 42.8 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 545 ms | 406 ms | 71.6 MB | 659 B | 451 B | 420 ms | 95 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 588 ms | 422 ms | 73.2 MB | 659 B | 451 B | 545 ms | 117 KB |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) (first-party, 1 package) | 592 ms | 750 ms | 161.6 MB | 248 KB | 5 KB | 2.67 s | 37.3 MB |
| Perl | libwww-perl + Prima (third-party, 19 packages) | 611 ms | 563 ms | 75.7 MB | 1.8 MB | 910 B | — | 11 KB |
| Rust | eframe/egui (third-party, 180 packages) | 655 ms | 516 ms | 239.9 MB | 2.4 MB | 6 KB | 1.53 s | 14.1 MB |
| C++ | Qt Widgets (third-party, 1 package) | 691 ms | 594 ms | 137.6 MB | 245 KB | 475 B | 2.77 s | 45.5 MB |
| Python | CPython | 732 ms | 344 ms | 55.0 MB | 2.2 MB | 467 B | — | 9 KB |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | 753 ms | 688 ms | 140.1 MB | 764 KB | 7 KB | 1.27 s | 97 KB |
| C# | WPF, .NET 11 (CoreCLR JIT) | 756 ms | 719 ms | 141.7 MB | 763 KB | 7 KB | 2.83 s | 118 KB |
| Python | requests + tkinter (third-party, 5 packages) | 820 ms | 375 ms | 61.5 MB | 4.6 MB | 467 B | 109 ms | 3.2 MB |
| Python | PySide6 (third-party, 2 packages) | 867 ms | 750 ms | 163.1 MB | 3.1 MB | 475 B | 106 ms | 215.9 MB |
| Java | SWT (third-party, 1 package) | 924 ms | 1.45 s | 129.7 MB | 19.7 MB | 451 B | 1.50 s | 2.9 MB |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 996 ms | 1.05 s | 193.1 MB | 244 KB | 3 KB | 493 ms | 561.3 MB |
| C# | Avalonia (third-party, 25 packages) | 1.01 s | 1.00 s | 193.9 MB | 243 KB | 3 KB | 514 ms | 561.3 MB |
| R | Rscript | 1.01 s | 625 ms | 114.9 MB | 6.5 MB | 467 B | — | 13 KB |
| Rust | iced (third-party, 165 packages) | 1.07 s | 859 ms | 199.0 MB | 2.8 MB | 7 KB | 966 ms | 11.2 MB |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) (first-party, 10 packages) | 1.09 s | 1.17 s | 203.1 MB | 581 KB | 5 KB | 2.21 s | 158.7 MB |
| R | httr2 + tcltk (third-party, 13 packages) | 1.26 s | 813 ms | 142.8 MB | 11.1 MB | 581 B | — | 13 KB |
| C | GTK 4 (third-party, 1 package) | 1.27 s | 2.09 s | 222.8 MB | 2.8 MB | 3 KB | 789 ms | 98 KB |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | 1.28 s | 2.13 s | 245.5 MB | 3.1 MB | 3 KB | 2.91 s | 79.5 MB |
| Java | OpenJDK HotSpot | 1.29 s | 1.97 s | 219.3 MB | 29.3 MB | 7 KB | 519 ms | 30 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 1.31 s | 1.98 s | 228.1 MB | 30.0 MB | 7 KB | 4.34 s | 5.7 MB |
| Kotlin | OkHttp (third-party, 3 packages) | 1.31 s | 1.88 s | 217.8 MB | 29.8 MB | 7 KB | 5.08 s | 7.0 MB |
| Java | OkHttp (third-party, 4 packages) | 1.33 s | 1.86 s | 214.9 MB | 29.5 MB | 7 KB | 1.46 s | 3.0 MB |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | 1.41 s | 2.34 s | 221.8 MB | 3.0 MB | 43 KB | 1.53 s | 147 KB |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 1.56 s | 3.91 s | 279.8 MB | 30.2 MB | 4 KB | 1.45 s | 9.2 MB |
| Java | AWT, OpenJDK HotSpot | 2.01 s | 1.80 s | 166.8 MB | 21.9 MB | 7 KB | 626 ms | 29 KB |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 2.02 s | 3.52 s | 401.0 MB | 32.1 MB | 8 KB | 7.29 s | 33.8 MB |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 2.08 s | 1.80 s | 170.5 MB | 22.7 MB | 7 KB | 5.71 s | 5.7 MB |

### `biz-web` — Customer records web app

| Language | Variant | req/s | p50 | p99 | CPU / 1k req | ready | peak mem | bytes on wire |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | MSVC /O2 | 10875 | 0.7 ms | 1.1 ms | 52 ms | 62 ms | 14.2 MB | 38.1 MB |
| C++ | cpp-httplib (third-party, 1 package) | 10867 | 0.7 ms | 1.2 ms | 114 ms | 61 ms | 19.0 MB | 38.1 MB |
| C | GCC -O2 (MinGW-w64, static) | 10723 | 0.7 ms | 1.2 ms | 48 ms | 47 ms | 14.0 MB | 38.0 MB |
| C | Clang -O2 (MSVC target) | 10474 | 0.7 ms | 1.2 ms | 53 ms | 48 ms | 14.2 MB | 38.0 MB |
| JavaScript | Node.js | 10408 | 0.7 ms | 1.5 ms | 114 ms | 94 ms | 128.7 MB | 38.3 MB |
| Rust | actix-web (third-party, 104 packages) | 10254 | 0.8 ms | 1.2 ms | 147 ms | 47 ms | 25.6 MB | 38.3 MB |
| Rust | axum + tokio (third-party, 54 packages) | 10221 | 0.7 ms | 1.2 ms | 131 ms | 61 ms | 17.9 MB | 38.4 MB |
| Fortran | GNU Fortran -O2 | 10203 | 0.7 ms | 1.2 ms | 63 ms | 48 ms | 17.0 MB | 38.0 MB |
| C++ | Drogon (third-party, 4 packages) | 10111 | 0.8 ms | 1.2 ms | 159 ms | 61 ms | 32.2 MB | 38.6 MB |
| C++ | clang++ -O2 (MSVC target) | 10076 | 0.8 ms | 1.2 ms | 148 ms | 47 ms | 17.2 MB | 38.1 MB |
| C | GNU libmicrohttpd (third-party, 1 package) | 9901 | 0.8 ms | 1.2 ms | 61 ms | 47 ms | 14.3 MB | 38.3 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 9889 | 0.8 ms | 1.3 ms | 145 ms | 60 ms | 17.3 MB | 38.0 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 9665 | 0.8 ms | 1.3 ms | 150 ms | 61 ms | 17.0 MB | 38.0 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 9587 | 0.8 ms | 1.4 ms | 147 ms | 61 ms | 49.6 MB | 44.6 MB |
| C++ | g++ -O2 (MinGW-w64, static) | 9579 | 0.8 ms | 1.3 ms | 150 ms | 60 ms | 16.6 MB | 38.0 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 9524 | 0.8 ms | 1.5 ms | 144 ms | 62 ms | 49.8 MB | 44.6 MB |
| Haskell | GHC -O2 | 9421 | 0.8 ms | 1.3 ms | 77 ms | 47 ms | 50.4 MB | 38.0 MB |
| TypeScript | Node.js (type stripping) | 9413 | 0.8 ms | 1.6 ms | 128 ms | 139 ms | 146.0 MB | 38.4 MB |
| JavaScript | Express (third-party, 65 packages) | 9359 | 0.8 ms | 1.7 ms | 130 ms | 186 ms | 132.4 MB | 38.3 MB |
| Go | Echo (third-party, 1 package) | 9262 | 0.8 ms | 1.6 ms | 272 ms | 62 ms | 30.4 MB | 38.6 MB |
| PHP | PHP (Zend VM, no JIT) | 9261 | 0.8 ms | 1.3 ms | 73 ms | 47 ms | 28.5 MB | 38.0 MB |
| TypeScript | Express (third-party, 65 packages) | 9204 | 0.8 ms | 1.7 ms | 138 ms | 187 ms | 146.8 MB | 38.3 MB |
| PHP | PHP + OPcache tracing JIT | 9158 | 0.8 ms | 2.0 ms | 78 ms | 62 ms | 35.9 MB | 38.1 MB |
| C++ | MSVC /O2 | 8964 | 0.9 ms | 1.4 ms | 156 ms | 62 ms | 17.4 MB | 38.1 MB |
| Go | Gin (third-party, 19 packages) | 8902 | 0.8 ms | 1.6 ms | 242 ms | 60 ms | 33.2 MB | 38.7 MB |
| Swift | swiftc -O | 8591 | 0.8 ms | 3.1 ms | 220 ms | 59 ms | 31.4 MB | 38.0 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 8478 | 0.9 ms | 1.7 ms | 288 ms | 46 ms | 29.7 MB | 38.7 MB |
| Go | Go (gc) go build | 8459 | 0.9 ms | 1.7 ms | 270 ms | 47 ms | 29.8 MB | 38.6 MB |
| Swift | swiftc -O -static-stdlib | 8383 | 0.8 ms | 3.1 ms | 203 ms | 52 ms | 28.8 MB | 38.1 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 8109 | 0.9 ms | 1.8 ms | 388 ms | 154 ms | 77.7 MB | 44.6 MB |
| Java | OpenJDK HotSpot | 8074 | 0.9 ms | 1.8 ms | 406 ms | 94 ms | 615.3 MB | 38.1 MB |
| JavaScript | Bun | 8064 | 0.9 ms | 2.4 ms | 133 ms | 61 ms | 81.6 MB | 38.3 MB |
| Haskell | servant-server + Warp + lucid (third-party, 131 packages) | 8057 | 0.9 ms | 1.7 ms | 283 ms | 60 ms | 70.9 MB | 38.5 MB |
| x86-64 Assembly | NASM win64 + gcc link | 8009 | 0.9 ms | 1.8 ms | 53 ms | 61 ms | 14.8 MB | 38.0 MB |
| Common Lisp | SBCL executable image | 7978 | 0.9 ms | 1.6 ms | 261 ms | 61 ms | 113.0 MB | 38.0 MB |
| TypeScript | Bun | 7926 | 0.9 ms | 2.4 ms | 131 ms | 47 ms | 82.6 MB | 38.4 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 7800 | 1.0 ms | 1.8 ms | 388 ms | 154 ms | 78.0 MB | 44.6 MB |
| Common Lisp | SBCL --script | 7712 | 1.0 ms | 1.7 ms | 273 ms | 139 ms | 113.7 MB | 38.0 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 7682 | 1.0 ms | 2.1 ms | 411 ms | 140 ms | 700.0 MB | 38.1 MB |
| TypeScript | Fastify (third-party, 50 packages) | 7556 | 1.0 ms | 2.1 ms | 170 ms | 341 ms | 149.8 MB | 38.4 MB |
| JavaScript | Fastify (third-party, 50 packages) | 7554 | 1.0 ms | 2.0 ms | 166 ms | 295 ms | 129.4 MB | 38.4 MB |
| JavaScript | Deno | 7485 | 1.0 ms | 1.8 ms | 136 ms | 107 ms | 132.2 MB | 38.3 MB |
| Lua | Pegasus (third-party, 6 packages) | 7483 | 1.0 ms | 1.6 ms | 114 ms | 47 ms | 18.9 MB | 38.2 MB |
| JavaScript | Express (third-party, 65 packages) | 7313 | 1.0 ms | 2.7 ms | 158 ms | 94 ms | 102.1 MB | 38.3 MB |
| TypeScript | Deno | 7078 | 1.1 ms | 1.9 ms | 141 ms | 109 ms | 133.0 MB | 38.4 MB |
| Perl | perl | 7032 | 1.1 ms | 1.7 ms | 138 ms | 93 ms | 27.9 MB | 37.9 MB |
| Kotlin | Spring Boot (third-party, 40 packages) | 7030 | 1.0 ms | 3.0 ms | 1.29 s | 1.36 s | 599.6 MB | 38.3 MB |
| Java | Spring Boot (third-party, 39 packages) | 6907 | 1.0 ms | 3.0 ms | 1.23 s | 1.32 s | 582.0 MB | 38.2 MB |
| TypeScript | Express (third-party, 65 packages) | 6897 | 1.1 ms | 2.8 ms | 178 ms | 107 ms | 101.8 MB | 38.3 MB |
| JavaScript | Express (third-party, 65 packages) | 6800 | 1.1 ms | 2.1 ms | 167 ms | 203 ms | 152.8 MB | 38.3 MB |
| TypeScript | Fastify (third-party, 50 packages) | 6628 | 1.1 ms | 2.7 ms | 161 ms | 155 ms | 106.9 MB | 38.4 MB |
| TypeScript | Express (third-party, 65 packages) | 6609 | 1.1 ms | 2.2 ms | 167 ms | 218 ms | 152.6 MB | 38.3 MB |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | 6522 | 1.1 ms | 2.1 ms | 336 ms | 94 ms | 129.7 MB | 38.7 MB |
| TypeScript | Fastify (third-party, 50 packages) | 6310 | 1.2 ms | 2.2 ms | 178 ms | 343 ms | 146.4 MB | 38.4 MB |
| JavaScript | Fastify (third-party, 50 packages) | 6010 | 1.3 ms | 3.0 ms | 169 ms | 169 ms | 105.4 MB | 38.4 MB |
| Java | Quarkus (third-party, 103 packages) | 5735 | 1.3 ms | 3.4 ms | 1.23 s | 715 ms | 323.4 MB | 37.8 MB |
| JavaScript | Fastify (third-party, 50 packages) | 5733 | 1.3 ms | 2.5 ms | 186 ms | 346 ms | 146.6 MB | 38.4 MB |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | 5123 | 1.4 ms | 3.6 ms | 1.15 s | 296 ms | 581.3 MB | 38.0 MB |
| Python | CPython | 3985 | 2.0 ms | 2.4 ms | 378 ms | 108 ms | 32.6 MB | 38.5 MB |
| Python | FastAPI + uvicorn (third-party, 17 packages) | 3025 | 2.6 ms | 4.5 ms | 363 ms | 435 ms | 66.7 MB | 38.5 MB |
| Python | Flask on waitress (third-party, 8 packages) | 2792 | 2.8 ms | 4.3 ms | 463 ms | 342 ms | 56.3 MB | 38.4 MB |
| Python | Django on waitress (third-party, 5 packages) | 2155 | 3.3 ms | 7.3 ms | 591 ms | 435 ms | 60.6 MB | 38.4 MB |
| Perl | Mojolicious (third-party, 1 package) | 1811 | 4.4 ms | 8.3 ms | 589 ms | 373 ms | 73.6 MB | 38.4 MB |
| R | Rscript | 1762 | 4.0 ms | 10 ms | 564 ms | 251 ms | 107.4 MB | 37.8 MB |
| Perl | Dancer2 (third-party, 2 packages) | 1221 | 6.1 ms | 11 ms | 791 ms | 436 ms | 70.0 MB | 38.2 MB |
| R | plumber (third-party, 20 packages) | 778 | 9.7 ms | 22 ms | 1.43 s | 480 ms | 153.7 MB | 38.1 MB |
| PHP | Symfony (third-party, 25 packages) | 193 | 39 ms | 97 ms | 4.67 s | 12.1 s | 61.8 MB | 39.0 MB |
| PHP | Laravel (third-party, 75 packages) | 150 | 46 ms | 94 ms | 6.92 s | 3.10 s | 99.7 MB | 39.0 MB |

### `photo-edit` — Photo editing GUI

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Fortran | GNU Fortran -O2 | 74 ms | 63 ms | 60.3 MB | 5.9 MB | 4.1 MB | 467 ms | 95 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 86 ms | 63 ms | 47.9 MB | 5.9 MB | 4.1 MB | 393 ms | 170 KB |
| Rust | image-rs (third-party, 7 packages) | 88 ms | 63 ms | 53.7 MB | 5.9 MB | 4.1 MB | 215 ms | 272 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 90 ms | 78 ms | 47.9 MB | 5.9 MB | 4.1 MB | 1.45 s | 150 KB |
| C | Clang -O2 (MSVC target) | 93 ms | 78 ms | 35.9 MB | 5.9 MB | 4.1 MB | 262 ms | 165 KB |
| x86-64 Assembly | NASM win64 + gcc link | 96 ms | 78 ms | 67.5 MB | 5.9 MB | 4.1 MB | 119 ms | 73 KB |
| C | MSVC /O2 | 97 ms | 63 ms | 35.5 MB | 5.9 MB | 4.1 MB | 230 ms | 161 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 98 ms | 78 ms | 71.1 MB | 5.9 MB | 4.1 MB | 451 ms | 1.7 MB |
| C | GCC -O2 (MinGW-w64, static) | 99 ms | 94 ms | 42.9 MB | 5.9 MB | 4.1 MB | 537 ms | 75 KB |
| Swift | swiftc -O -static-stdlib | 99 ms | 78 ms | 59.0 MB | 5.9 MB | 4.1 MB | 2.75 s | 49.9 MB |
| Haskell | GHC -O2 | 100 ms | 63 ms | 55.7 MB | 5.9 MB | 4.1 MB | 1.27 s | 15.7 MB |
| C++ | OpenCV (third-party, 3 packages) | 102 ms | 78 ms | 78.8 MB | 11.8 MB | 4.1 MB | 1.95 s | 25.5 MB |
| Swift | swiftc -O | 106 ms | 125 ms | 59.8 MB | 5.9 MB | 4.1 MB | 1.97 s | 47 KB |
| Common Lisp | SBCL executable image | 114 ms | 94 ms | 102.2 MB | 41.6 MB | 4.1 MB | 529 ms | 38.1 MB |
| C++ | g++ -O2 (MinGW-w64, static) | 114 ms | 78 ms | 45.1 MB | 5.9 MB | 4.1 MB | 1.40 s | 2.7 MB |
| C++ | clang++ -O2 (MSVC target) | 123 ms | 94 ms | 44.8 MB | 5.9 MB | 4.1 MB | 1.13 s | 300 KB |
| C++ | MSVC /O2 | 123 ms | 78 ms | 44.8 MB | 5.9 MB | 4.1 MB | 1.19 s | 281 KB |
| JavaScript | Bun | 126 ms | 141 ms | 97.6 MB | 6.0 MB | 4.1 MB | — | 23 KB |
| C++ | MFC, MSVC /O2 (static) | 130 ms | 125 ms | 49.6 MB | 5.9 MB | 4.1 MB | 1.69 s | 2.5 MB |
| Go | Go (gc) go build | 136 ms | 94 ms | 73.8 MB | 5.9 MB | 4.1 MB | 454 ms | 2.6 MB |
| JavaScript | Node.js | 136 ms | 141 ms | 77.0 MB | 6.0 MB | 4.1 MB | — | 23 KB |
| TypeScript | Bun | 140 ms | 188 ms | 97.2 MB | 6.0 MB | 4.1 MB | — | 26 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 148 ms | 125 ms | 85.7 MB | 5.9 MB | 4.1 MB | 5.76 s | 13.9 MB |
| Common Lisp | SBCL --script | 164 ms | 156 ms | 125.7 MB | 41.6 MB | 4.1 MB | — | 27 KB |
| C++ | wxWidgets (third-party, 1 package) | 165 ms | 141 ms | 53.4 MB | 5.9 MB | 4.1 MB | 2.48 s | 13.1 MB |
| TypeScript | sharp (third-party, 9 packages) | 171 ms | 203 ms | 123.1 MB | 6.6 MB | 4.1 MB | 818 ms | 20.3 MB |
| JavaScript | sharp (third-party, 9 packages) | 175 ms | 203 ms | 122.7 MB | 6.6 MB | 4.1 MB | 830 ms | 20.3 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 186 ms | 172 ms | 85.7 MB | 5.9 MB | 4.1 MB | 6.02 s | 13.9 MB |
| C | libvips (third-party, 36 packages) | 188 ms | 188 ms | 42.5 MB | 4 KB | 4.1 MB | 774 ms | 29.6 MB |
| TypeScript | Node.js (type stripping) | 190 ms | 203 ms | 93.7 MB | 6.0 MB | 4.1 MB | — | 26 KB |
| JavaScript | Deno | 191 ms | 188 ms | 105.3 MB | 10.0 MB | 4.1 MB | — | 23 KB |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | 203 ms | 188 ms | 120.7 MB | 59.9 MB | 4.1 MB | 1.88 s | 56.4 MB |
| TypeScript | Deno | 205 ms | 156 ms | 105.7 MB | 10.2 MB | 4.1 MB | — | 26 KB |
| JavaScript | sharp (third-party, 9 packages) | 218 ms | 188 ms | 119.8 MB | 6.3 MB | 4.1 MB | 799 ms | 20.3 MB |
| TypeScript | sharp (third-party, 9 packages) | 243 ms | 234 ms | 123.7 MB | 10.9 MB | 4.1 MB | 777 ms | 20.3 MB |
| TypeScript | sharp (third-party, 9 packages) | 247 ms | 281 ms | 135.4 MB | 6.3 MB | 4.1 MB | 838 ms | 20.3 MB |
| JavaScript | sharp (third-party, 9 packages) | 251 ms | 281 ms | 124.0 MB | 10.7 MB | 4.1 MB | 781 ms | 20.3 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 254 ms | 203 ms | 112.6 MB | 5.9 MB | 4.1 MB | 410 ms | 83 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 269 ms | 250 ms | 113.7 MB | 5.9 MB | 4.1 MB | 337 ms | 83 KB |
| C# | Magick.NET-Q8 (third-party, 2 packages) | 276 ms | 266 ms | 122.9 MB | 48 KB | 4.1 MB | 410 ms | 237.1 MB |
| C++ | Qt Widgets (third-party, 1 package) | 277 ms | 250 ms | 62.2 MB | 6.2 MB | 4.1 MB | 1.91 s | 44.9 MB |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | 324 ms | 313 ms | 118.4 MB | 48 KB | 4.1 MB | 418 ms | 237.1 MB |
| Go | Fyne (third-party, 25 packages) | 354 ms | 281 ms | 145.9 MB | 6.5 MB | 4.1 MB | 1.72 s | 42.3 MB |
| PHP | PHP + OPcache tracing JIT | 412 ms | 406 ms | 183.4 MB | 6.0 MB | 4.1 MB | — | 31 KB |
| JavaScript | Electron (third-party, 13 packages) | 476 ms | 844 ms | 394.8 MB | 20.8 MB | 15.7 MB | 2.11 s | 371.4 MB |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) (first-party, 1 package) | 495 ms | 641 ms | 202.3 MB | 6.2 MB | 4.1 MB | 781 ms | 37.3 MB |
| Java | SWT (third-party, 1 package) | 500 ms | 828 ms | 176.6 MB | 23.1 MB | 4.1 MB | 1.42 s | 2.9 MB |
| TypeScript | Electron (third-party, 13 packages) | 561 ms | 922 ms | 402.9 MB | 20.8 MB | 15.7 MB | 2.07 s | 371.4 MB |
| Rust | eframe/egui (third-party, 180 packages) | 647 ms | 516 ms | 260.3 MB | 8.3 MB | 4.1 MB | 1.23 s | 13.8 MB |
| C# | WPF, .NET 11 (CoreCLR JIT) | 659 ms | 594 ms | 187.7 MB | 6.7 MB | 4.1 MB | 770 ms | 83 KB |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | 688 ms | 641 ms | 186.9 MB | 6.7 MB | 4.1 MB | 500 ms | 83 KB |
| C# | Avalonia (third-party, 25 packages) | 716 ms | 734 ms | 185.3 MB | 6.2 MB | 4.1 MB | 440 ms | 561.3 MB |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 761 ms | 781 ms | 185.5 MB | 6.2 MB | 4.1 MB | 470 ms | 561.3 MB |
| Java | AWT, OpenJDK HotSpot | 765 ms | 750 ms | 199.1 MB | 24.5 MB | 4.1 MB | 520 ms | 7 KB |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 846 ms | 750 ms | 199.6 MB | 25.2 MB | 4.1 MB | 4.34 s | 5.7 MB |
| PHP | PHP (Zend VM, no JIT) | 872 ms | 844 ms | 178.7 MB | 6.0 MB | 4.1 MB | — | 31 KB |
| Rust | iced (third-party, 165 packages) | 873 ms | 703 ms | 219.1 MB | 8.7 MB | 4.1 MB | 923 ms | 10.7 MB |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) (first-party, 10 packages) | 876 ms | 1.06 s | 240.4 MB | 6.5 MB | 4.1 MB | 1.81 s | 158.7 MB |
| Java | OpenJDK HotSpot | 1.00 s | 969 ms | 205.7 MB | 25.1 MB | 4.1 MB | 425 ms | 7 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 1.02 s | 1.00 s | 206.4 MB | 25.8 MB | 4.1 MB | 3.69 s | 5.7 MB |
| R | magick + tcltk (third-party, 4 packages) | 1.04 s | 1.72 s | 325.5 MB | 9.3 MB | 4.1 MB | — | 4 KB |
| PHP | Imagick ⚠ (third-party, 2 packages) | 1.05 s | 891 ms | 180.3 MB | 80 KB | 4.1 MB | 197 ms | 30.4 MB |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 1.06 s | 1.09 s | 234.5 MB | 25.7 MB | 4.1 MB | 1.43 s | 457 KB |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 1.08 s | 1.14 s | 237.2 MB | 26.3 MB | 4.1 MB | 4.61 s | 6.1 MB |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 1.17 s | 2.09 s | 272.6 MB | 30.4 MB | 4.1 MB | 1.39 s | 9.2 MB |
| C | GTK 4 (third-party, 1 package) | 1.21 s | 2.06 s | 219.3 MB | 8.7 MB | 4.1 MB | 725 ms | 74 KB |
| Python | CPython + ctypes (OS GUI API) | 1.23 s | 1.22 s | 319.3 MB | 6.2 MB | 4.1 MB | — | 25 KB |
| Python | CPython | 1.25 s | 1.19 s | 321.2 MB | 7.0 MB | 4.1 MB | — | 4 KB |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | 1.25 s | 2.11 s | 241.5 MB | 9.0 MB | 4.1 MB | 2.68 s | 75.6 MB |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 1.27 s | 1.58 s | 354.0 MB | 32.1 MB | 4.1 MB | 5.72 s | 33.8 MB |
| Python | Pillow (third-party, 1 package) | 1.28 s | 1.23 s | 333.8 MB | 8.8 MB | 4.1 MB | 95 ms | 15.7 MB |
| R | Rscript | 1.37 s | 1.33 s | 295.1 MB | 12.5 MB | 4.1 MB | — | 4 KB |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | 1.38 s | 2.38 s | 246.1 MB | 8.5 MB | 4.2 MB | 626 ms | 98 KB |
| Python | PySide6 (third-party, 2 packages) | 1.40 s | 1.34 s | 335.4 MB | 8.2 MB | 4.1 MB | 109 ms | 215.9 MB |
| Perl | Prima (third-party, 1 package) | 2.62 s | 2.58 s | 68.7 MB | 6.3 MB | 4.1 MB | — | 5 KB |

### `orders-api` — Orders REST API with journal

| Language | Variant | req/s | p50 | p99 | CPU / 1k req | ready | restart | peak mem | bytes on wire |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| JavaScript | Node.js | 10425 | 0.7 ms | 1.5 ms | 107 ms | 107 ms | 93 ms | 97.0 MB | 3.0 MB |
| Rust | actix-web (third-party, 104 packages) | 10389 | 0.7 ms | 1.3 ms | 141 ms | 47 ms | 47 ms | 22.1 MB | 3.0 MB |
| Fortran | GNU Fortran -O2 | 10349 | 0.7 ms | 1.3 ms | 55 ms | 46 ms | 47 ms | 15.8 MB | 2.7 MB |
| C | MSVC /O2 | 10215 | 0.7 ms | 1.3 ms | 57 ms | 61 ms | 48 ms | 13.6 MB | 2.7 MB |
| Go | Echo (third-party, 1 package) | 10154 | 0.7 ms | 1.4 ms | 188 ms | 61 ms | 62 ms | 27.6 MB | 3.0 MB |
| C | Clang -O2 (MSVC target) | 10067 | 0.7 ms | 1.3 ms | 55 ms | 60 ms | 61 ms | 13.7 MB | 2.7 MB |
| C++ | cpp-httplib (third-party, 1 package) | 9971 | 0.8 ms | 1.4 ms | 102 ms | 61 ms | 61 ms | 17.3 MB | 2.7 MB |
| C | GCC -O2 (MinGW-w64, static) | 9970 | 0.8 ms | 1.4 ms | 49 ms | 46 ms | 47 ms | 13.5 MB | 2.7 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 9859 | 0.8 ms | 1.3 ms | 133 ms | 52 ms | 48 ms | 16.1 MB | 2.7 MB |
| C++ | Drogon (third-party, 4 packages) | 9824 | 0.8 ms | 1.4 ms | 148 ms | 47 ms | 60 ms | 25.9 MB | 3.1 MB |
| C | GNU libmicrohttpd (third-party, 1 package) | 9781 | 0.8 ms | 1.3 ms | 57 ms | 60 ms | 46 ms | 13.7 MB | 3.0 MB |
| TypeScript | Express (third-party, 65 packages) | 9731 | 0.8 ms | 1.6 ms | 154 ms | 186 ms | 188 ms | 114.4 MB | 3.0 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 9654 | 0.8 ms | 1.4 ms | 138 ms | 58 ms | 61 ms | 16.1 MB | 2.7 MB |
| C++ | g++ -O2 (MinGW-w64, static) | 9548 | 0.8 ms | 1.4 ms | 159 ms | 47 ms | 47 ms | 14.8 MB | 2.7 MB |
| Rust | axum + tokio (third-party, 54 packages) | 9433 | 0.8 ms | 1.5 ms | 146 ms | 61 ms | 62 ms | 16.5 MB | 3.0 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 9411 | 0.8 ms | 1.4 ms | 180 ms | 61 ms | 47 ms | 26.8 MB | 3.0 MB |
| PHP | PHP (Zend VM, no JIT) | 9404 | 0.8 ms | 1.3 ms | 81 ms | 47 ms | 60 ms | 28.5 MB | 2.7 MB |
| Go | Gin (third-party, 19 packages) | 9365 | 0.8 ms | 1.5 ms | 148 ms | 61 ms | 46 ms | 28.5 MB | 3.0 MB |
| JavaScript | Express (third-party, 65 packages) | 9309 | 0.8 ms | 1.6 ms | 154 ms | 156 ms | 184 ms | 99.3 MB | 3.0 MB |
| TypeScript | Node.js (type stripping) | 9306 | 0.8 ms | 1.7 ms | 135 ms | 152 ms | 111 ms | 112.7 MB | 3.0 MB |
| PHP | PHP + OPcache tracing JIT | 9158 | 0.8 ms | 1.7 ms | 81 ms | 91 ms | 92 ms | 35.9 MB | 2.7 MB |
| Haskell | servant-server + Warp + lucid (third-party, 131 packages) | 9118 | 0.8 ms | 1.4 ms | 232 ms | 62 ms | 61 ms | 51.8 MB | 3.1 MB |
| C++ | MSVC /O2 | 9101 | 0.8 ms | 1.4 ms | 148 ms | 60 ms | 47 ms | 15.0 MB | 2.7 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 9075 | 0.8 ms | 1.9 ms | 151 ms | 61 ms | 47 ms | 47.1 MB | 3.0 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 8871 | 0.8 ms | 1.8 ms | 148 ms | 47 ms | 62 ms | 46.6 MB | 3.2 MB |
| Swift | swiftc -O | 8863 | 0.8 ms | 2.3 ms | 201 ms | 60 ms | 53 ms | 26.5 MB | 2.7 MB |
| Haskell | GHC -O2 | 8835 | 0.8 ms | 1.4 ms | 78 ms | 61 ms | 62 ms | 32.6 MB | 2.7 MB |
| x86-64 Assembly | NASM win64 + gcc link | 8808 | 0.8 ms | 1.5 ms | 52 ms | 60 ms | 47 ms | 14.4 MB | 2.7 MB |
| C++ | clang++ -O2 (MSVC target) | 8743 | 0.9 ms | 1.6 ms | 141 ms | 59 ms | 47 ms | 14.9 MB | 2.7 MB |
| Go | Go (gc) go build | 8556 | 0.9 ms | 1.6 ms | 172 ms | 47 ms | 61 ms | 26.9 MB | 3.0 MB |
| Swift | swiftc -O -static-stdlib | 8476 | 0.9 ms | 2.1 ms | 193 ms | 54 ms | 62 ms | 23.9 MB | 2.7 MB |
| JavaScript | Bun | 8460 | 0.9 ms | 1.9 ms | 130 ms | 61 ms | 62 ms | 69.9 MB | 3.0 MB |
| TypeScript | Bun | 8274 | 0.9 ms | 1.8 ms | 120 ms | 61 ms | 47 ms | 70.4 MB | 3.0 MB |
| Perl | perl | 8231 | 0.9 ms | 1.5 ms | 115 ms | 107 ms | 140 ms | 26.8 MB | 2.7 MB |
| JavaScript | Fastify (third-party, 50 packages) | 8085 | 0.9 ms | 2.0 ms | 182 ms | 296 ms | 327 ms | 102.0 MB | 3.0 MB |
| Common Lisp | SBCL --script | 8055 | 0.9 ms | 1.7 ms | 240 ms | 140 ms | 140 ms | 107.9 MB | 2.7 MB |
| Common Lisp | SBCL executable image | 7987 | 1.0 ms | 1.7 ms | 234 ms | 61 ms | 62 ms | 107.7 MB | 2.7 MB |
| Lua | Pegasus (third-party, 6 packages) | 7944 | 1.0 ms | 1.5 ms | 104 ms | 61 ms | 93 ms | 18.2 MB | 2.8 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 7754 | 0.9 ms | 1.8 ms | 367 ms | 152 ms | 154 ms | 75.4 MB | 3.0 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 7700 | 1.0 ms | 2.2 ms | 409 ms | 153 ms | 155 ms | 76.2 MB | 3.2 MB |
| TypeScript | Express (third-party, 65 packages) | 7655 | 1.0 ms | 2.4 ms | 151 ms | 107 ms | 109 ms | 87.0 MB | 3.0 MB |
| JavaScript | Express (third-party, 65 packages) | 7636 | 1.0 ms | 2.4 ms | 164 ms | 107 ms | 109 ms | 88.0 MB | 3.0 MB |
| Java | OpenJDK HotSpot | 7540 | 1.0 ms | 2.0 ms | 518 ms | 94 ms | 109 ms | 370.8 MB | 2.8 MB |
| JavaScript | Deno | 7538 | 1.0 ms | 1.8 ms | 128 ms | 109 ms | 109 ms | 96.6 MB | 3.0 MB |
| TypeScript | Fastify (third-party, 50 packages) | 7525 | 0.9 ms | 2.1 ms | 190 ms | 340 ms | 340 ms | 115.9 MB | 3.0 MB |
| TypeScript | Deno | 7421 | 1.0 ms | 1.8 ms | 128 ms | 108 ms | 108 ms | 95.8 MB | 3.0 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 7350 | 1.0 ms | 2.1 ms | 497 ms | 138 ms | 155 ms | 387.2 MB | 2.8 MB |
| TypeScript | Fastify (third-party, 50 packages) | 7313 | 1.0 ms | 2.2 ms | 161 ms | 155 ms | 155 ms | 87.3 MB | 3.0 MB |
| JavaScript | Express (third-party, 65 packages) | 7139 | 1.1 ms | 2.1 ms | 172 ms | 201 ms | 202 ms | 108.8 MB | 3.0 MB |
| TypeScript | Fastify (third-party, 50 packages) | 7106 | 1.0 ms | 2.1 ms | 174 ms | 292 ms | 297 ms | 119.9 MB | 3.0 MB |
| TypeScript | Express (third-party, 65 packages) | 7032 | 1.1 ms | 2.1 ms | 185 ms | 233 ms | 203 ms | 114.4 MB | 3.0 MB |
| Kotlin | Spring Boot (third-party, 40 packages) | 6693 | 1.1 ms | 2.6 ms | 1.80 s | 1.36 s | 1.41 s | 294.2 MB | 2.9 MB |
| Java | Spring Boot (third-party, 39 packages) | 6618 | 1.1 ms | 2.7 ms | 1.73 s | 1.35 s | 1.38 s | 288.5 MB | 2.9 MB |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | 6584 | 1.2 ms | 2.1 ms | 323 ms | 93 ms | 93 ms | 123.6 MB | 3.1 MB |
| JavaScript | Fastify (third-party, 50 packages) | 6011 | 1.2 ms | 2.8 ms | 203 ms | 157 ms | 170 ms | 86.2 MB | 3.0 MB |
| JavaScript | Fastify (third-party, 50 packages) | 5827 | 1.3 ms | 3.0 ms | 219 ms | 343 ms | 341 ms | 113.3 MB | 3.0 MB |
| Java | Quarkus (third-party, 103 packages) | 5537 | 1.3 ms | 3.3 ms | 1.43 s | 693 ms | 744 ms | 277.9 MB | 2.7 MB |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | 4905 | 1.5 ms | 3.3 ms | 1.43 s | 296 ms | 298 ms | 339.4 MB | 2.7 MB |
| Python | CPython | 4208 | 1.9 ms | 2.3 ms | 375 ms | 107 ms | 108 ms | 31.5 MB | 3.2 MB |
| Python | FastAPI + uvicorn (third-party, 17 packages) | 3771 | 2.1 ms | 3.3 ms | 315 ms | 433 ms | 435 ms | 65.7 MB | 3.0 MB |
| Python | Flask on waitress (third-party, 8 packages) | 3651 | 2.1 ms | 3.1 ms | 396 ms | 341 ms | 343 ms | 53.9 MB | 3.1 MB |
| Python | Django on waitress (third-party, 5 packages) | 3550 | 2.2 ms | 3.2 ms | 424 ms | 447 ms | 477 ms | 58.5 MB | 3.1 MB |
| R | Rscript | 2469 | 3.0 ms | 7.5 ms | 417 ms | 249 ms | 482 ms | 103.6 MB | 2.7 MB |
| Perl | Mojolicious (third-party, 1 package) | 1897 | 4.2 ms | 7.5 ms | 586 ms | 387 ms | 431 ms | 73.5 MB | 3.0 MB |
| Perl | Dancer2 (third-party, 2 packages) | 1484 | 5.1 ms | 9.0 ms | 708 ms | 479 ms | 529 ms | 70.0 MB | 3.0 MB |
| R | plumber (third-party, 20 packages) | 932 | 8.2 ms | 15 ms | 1.27 s | 481 ms | 669 ms | 151.8 MB | 2.9 MB |
| PHP | Laravel (third-party, 75 packages) | 169 | 47 ms | 60 ms | 6.02 s | 1.34 s | 1.99 s | 98.5 MB | 3.4 MB |
| PHP | Symfony (third-party, 25 packages) | 163 | 46 ms | 112 ms | 4.23 s | 711 ms | 5.24 s | 60.4 MB | 3.4 MB |

### `invoice` — Invoice run with exact money

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| x86-64 Assembly | NASM win64 + gcc link | 190 ms | 188 ms | 90.6 MB | 38.6 MB | 46.0 MB | 117 ms | 68 KB |
| C | GCC -O2 (MinGW-w64, static) | 227 ms | 219 ms | 201.5 MB | 38.6 MB | 46.0 MB | 385 ms | 76 KB |
| C | Clang -O2 (MSVC target) | 228 ms | 203 ms | 201.2 MB | 38.6 MB | 46.0 MB | 232 ms | 170 KB |
| C | MSVC /O2 | 229 ms | 219 ms | 201.2 MB | 38.6 MB | 46.0 MB | 317 ms | 163 KB |
| Fortran | GNU Fortran -O2 | 290 ms | 266 ms | 152.7 MB | 38.6 MB | 46.0 MB | 473 ms | 86 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 350 ms | 344 ms | 210.9 MB | 38.6 MB | 46.0 MB | 1.43 s | 2.7 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 391 ms | 531 ms | 235.3 MB | 38.6 MB | 46.0 MB | 476 ms | 1.7 MB |
| C++ | clang++ -O2 (MSVC target) | 393 ms | 359 ms | 200.5 MB | 38.6 MB | 46.0 MB | 1.17 s | 295 KB |
| Go | Go (gc) go build | 398 ms | 578 ms | 237.9 MB | 38.6 MB | 46.0 MB | 445 ms | 2.6 MB |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | 401 ms | 406 ms | 233.9 MB | 1.1 MB | 46.0 MB | 4.62 s | 2.9 MB |
| C++ | MSVC /O2 | 433 ms | 406 ms | 200.3 MB | 38.6 MB | 46.0 MB | 1.21 s | 261 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 469 ms | 469 ms | 164.7 MB | 38.6 MB | 46.0 MB | 496 ms | 201 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 475 ms | 469 ms | 164.6 MB | 38.6 MB | 46.0 MB | 1.90 s | 173 KB |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | 696 ms | 688 ms | 209.5 MB | 38.6 MB | 46.0 MB | 364 ms | 270 KB |
| Java | OpenJDK HotSpot | 815 ms | 2.30 s | 688.1 MB | 53.6 MB | 46.0 MB | 390 ms | 13 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 850 ms | 1.98 s | 819.9 MB | 54.4 MB | 46.0 MB | 3.40 s | 5.7 MB |
| Java | Jackson + Commons CSV (third-party, 6 packages) | 937 ms | 2.08 s | 667.1 MB | 53.9 MB | 46.0 MB | 1.30 s | 3.3 MB |
| Go | shopspring/decimal (third-party, 1 package) | 975 ms | 1.41 s | 454.1 MB | 38.6 MB | 46.0 MB | 687 ms | 3.0 MB |
| Swift | swiftc -O -static-stdlib | 982 ms | 938 ms | 268.9 MB | 38.6 MB | 46.0 MB | 3.10 s | 49.9 MB |
| Swift | swiftc -O | 992 ms | 984 ms | 271.5 MB | 38.6 MB | 46.0 MB | 2.31 s | 62 KB |
| JavaScript | Node.js | 1.02 s | 1.38 s | 394.7 MB | 38.6 MB | 46.0 MB | — | 6 KB |
| TypeScript | Node.js (type stripping) | 1.03 s | 1.41 s | 445.9 MB | 38.6 MB | 46.0 MB | — | 6 KB |
| Kotlin | kotlin-csv (third-party, 5 packages) | 1.05 s | 2.42 s | 829.0 MB | 54.5 MB | 46.0 MB | 5.16 s | 7.4 MB |
| TypeScript | Deno | 1.08 s | 1.48 s | 362.5 MB | 42.7 MB | 46.0 MB | — | 6 KB |
| JavaScript | Deno | 1.09 s | 1.38 s | 359.3 MB | 42.7 MB | 46.0 MB | — | 6 KB |
| PHP | PHP + OPcache tracing JIT | 1.11 s | 1.11 s | 359.5 MB | 38.6 MB | 46.0 MB | — | 5 KB |
| TypeScript | Bun | 1.11 s | 1.42 s | 691.7 MB | 38.6 MB | 46.0 MB | — | 6 KB |
| JavaScript | Bun | 1.13 s | 1.50 s | 678.8 MB | 38.6 MB | 46.0 MB | — | 6 KB |
| Common Lisp | SBCL executable image | 1.25 s | 1.25 s | 325.2 MB | 74.2 MB | 46.0 MB | 507 ms | 38.1 MB |
| Common Lisp | SBCL --script | 1.32 s | 1.28 s | 313.5 MB | 74.2 MB | 46.0 MB | — | 8 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.38 s | 1.33 s | 252.9 MB | 38.6 MB | 46.0 MB | 1.42 s | 1.5 MB |
| PHP | PHP (Zend VM, no JIT) | 1.44 s | 1.42 s | 352.2 MB | 38.6 MB | 46.0 MB | — | 5 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.48 s | 1.44 s | 253.4 MB | 38.6 MB | 46.0 MB | 1.31 s | 1.5 MB |
| C# | CsvHelper (third-party, 1 package) | 1.59 s | 1.63 s | 279.2 MB | 38.6 MB | 46.0 MB | 462 ms | 384 KB |
| JavaScript | csv-parse (third-party, 1 package) | 1.64 s | 2.14 s | 410.3 MB | 38.7 MB | 46.0 MB | 713 ms | 1.5 MB |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | 1.67 s | 1.72 s | 277.4 MB | 38.6 MB | 46.0 MB | 345 ms | 380 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.68 s | 1.73 s | 283.4 MB | 38.6 MB | 46.0 MB | 466 ms | 86 KB |
| TypeScript | csv-parse (third-party, 1 package) | 1.78 s | 2.52 s | 387.4 MB | 38.7 MB | 46.0 MB | 679 ms | 1.5 MB |
| Python | CPython | 1.79 s | 1.77 s | 300.0 MB | 38.7 MB | 46.0 MB | — | 4 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.81 s | 1.88 s | 283.2 MB | 38.6 MB | 46.0 MB | 302 ms | 83 KB |
| JavaScript | csv-parse (third-party, 1 package) | 1.83 s | 2.44 s | 451.5 MB | 42.7 MB | 46.0 MB | 655 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 1.86 s | 2.55 s | 455.0 MB | 42.8 MB | 46.0 MB | 657 ms | 1.5 MB |
| Haskell | GHC -O2 | 1.89 s | 1.86 s | 759.5 MB | 38.6 MB | 46.0 MB | 1.46 s | 16.7 MB |
| JavaScript | csv-parse (third-party, 1 package) | 2.11 s | 2.80 s | 574.7 MB | 38.8 MB | 46.0 MB | 657 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 2.11 s | 2.69 s | 521.9 MB | 38.8 MB | 46.0 MB | 684 ms | 1.5 MB |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | 2.89 s | 2.83 s | 1.0 GB | 38.6 MB | 46.0 MB | 2.45 s | 32.1 MB |
| PHP | league/csv (third-party, 1 package) | 3.34 s | 3.33 s | 351.9 MB | 38.8 MB | 46.0 MB | 3.38 s | 542 KB |
| Python | pandas (third-party, 4 packages) | 3.43 s | 3.33 s | 610.0 MB | 18.9 MB | 46.0 MB | 94 ms | 124.2 MB |
| Perl | perl | 3.64 s | 3.63 s | 658.9 MB | 38.7 MB | 46.0 MB | — | 5 KB |
| Perl | Text::CSV_XS (third-party, 1 package) | 3.84 s | 3.83 s | 660.6 MB | 38.8 MB | 46.0 MB | — | 5 KB |
| R | Rscript | 4.23 s | 4.17 s | 451.4 MB | 44.6 MB | 46.0 MB | — | 5 KB |
| Lua | Lua (PUC-Rio) | 4.28 s | 4.25 s | 372.2 MB | 38.6 MB | 46.0 MB | — | 5 KB |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 4.52 s | 5.19 s | 665.4 MB | 14.1 MB | 46.0 MB | — | 6 KB |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 4.52 s | 4.53 s | 339.0 MB | 38.7 MB | 46.0 MB | — | 5 KB |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | 5.48 s | 5.39 s | 307.4 MB | 77.2 MB | 46.0 MB | 505 ms | 785 KB |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 6.41 s | 6.38 s | 416.8 MB | 99.1 MB | 46.0 MB | 1.29 s | 62.9 MB |

### `log-analyzer` — Web log analysis

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | MSVC /O2 | 225 ms | 219 ms | 23.4 MB | 160.8 MB | 3 KB | 197 ms | 155 KB |
| C | cJSON + PCRE2 (third-party, 2 packages) | 272 ms | 266 ms | 24.2 MB | 160.8 MB | 3 KB | 703 ms | 789 KB |
| x86-64 Assembly | NASM win64 + gcc link | 278 ms | 266 ms | 23.7 MB | 160.8 MB | 3 KB | 136 ms | 69 KB |
| C | GCC -O2 (MinGW-w64, static) | 283 ms | 266 ms | 23.7 MB | 160.8 MB | 3 KB | 274 ms | 69 KB |
| C | Clang -O2 (MSVC target) | 287 ms | 281 ms | 23.3 MB | 160.8 MB | 3 KB | 205 ms | 162 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 292 ms | 297 ms | 23.9 MB | 160.8 MB | 3 KB | 1.99 s | 168 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 303 ms | 297 ms | 24.0 MB | 160.8 MB | 3 KB | 529 ms | 195 KB |
| Fortran | GNU Fortran -O2 | 485 ms | 453 ms | 21.1 MB | 160.8 MB | 3 KB | 423 ms | 83 KB |
| TypeScript | Bun | 817 ms | 875 ms | 159.1 MB | 160.8 MB | 3 KB | — | 4 KB |
| JavaScript | Bun | 840 ms | 875 ms | 158.6 MB | 160.8 MB | 3 KB | — | 4 KB |
| JavaScript | Deno | 961 ms | 953 ms | 188.9 MB | 164.8 MB | 3 KB | — | 4 KB |
| TypeScript | Deno | 964 ms | 984 ms | 189.1 MB | 164.8 MB | 3 KB | — | 4 KB |
| JavaScript | Node.js | 968 ms | 984 ms | 204.6 MB | 160.8 MB | 3 KB | — | 4 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 969 ms | 969 ms | 42.6 MB | 160.8 MB | 3 KB | 1.37 s | 1.5 MB |
| TypeScript | Node.js (type stripping) | 1000 ms | 1.03 s | 230.6 MB | 160.8 MB | 3 KB | — | 4 KB |
| PHP | PHP + OPcache tracing JIT | 1.07 s | 1.08 s | 61.1 MB | 160.8 MB | 3 KB | — | 4 KB |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | 1.14 s | 1.14 s | 24.6 MB | 160.8 MB | 3 KB | 244 ms | 1.7 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.16 s | 1.23 s | 70.4 MB | 160.8 MB | 3 KB | 450 ms | 88 KB |
| PHP | PHP (Zend VM, no JIT) | 1.20 s | 1.20 s | 54.0 MB | 160.8 MB | 3 KB | — | 4 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.37 s | 1.36 s | 43.3 MB | 160.8 MB | 3 KB | 1.85 s | 2.4 MB |
| Java | OpenJDK HotSpot | 1.42 s | 1.97 s | 550.3 MB | 175.8 MB | 3 KB | 418 ms | 10 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 1.46 s | 1.45 s | 38.1 MB | 160.8 MB | 3 KB | 448 ms | 2.0 MB |
| Go | Go (gc) go build | 1.47 s | 1.48 s | 38.3 MB | 160.8 MB | 3 KB | 473 ms | 2.9 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.48 s | 1.55 s | 71.3 MB | 160.8 MB | 3 KB | 318 ms | 83 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 1.56 s | 2.13 s | 691.3 MB | 176.6 MB | 3 KB | 3.33 s | 5.7 MB |
| Common Lisp | SBCL executable image | 1.73 s | 1.72 s | 119.4 MB | 196.3 MB | 3 KB | 511 ms | 38.0 MB |
| Common Lisp | SBCL --script | 1.81 s | 1.81 s | 120.3 MB | 196.4 MB | 3 KB | — | 10 KB |
| Python | CPython | 2.08 s | 2.06 s | 62.0 MB | 161.1 MB | 3 KB | — | 3 KB |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 2.42 s | 2.39 s | 125.7 MB | 202.3 MB | 3 KB | 958 ms | 44.0 MB |
| Perl | perl | 2.80 s | 2.78 s | 63.8 MB | 160.8 MB | 3 KB | — | 3 KB |
| Haskell | GHC -O2 | 2.95 s | 2.88 s | 165.4 MB | 160.8 MB | 3 KB | 1.28 s | 16.6 MB |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 3.37 s | 3.36 s | 426.4 MB | 10.9 MB | 3 KB | — | 3 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 3.49 s | 3.45 s | 23.2 MB | 160.8 MB | 3 KB | 3.34 s | 2.9 MB |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 3.68 s | 3.67 s | 24.8 MB | 160.8 MB | 3 KB | — | 4 KB |
| Lua | Lua (PUC-Rio) | 4.03 s | 4.02 s | 24.2 MB | 160.8 MB | 3 KB | — | 4 KB |
| Python | pandas (third-party, 4 packages) | 4.87 s | 4.72 s | 348.5 MB | 175.2 MB | 3 KB | 105 ms | 124.2 MB |
| R | Rscript | 5.48 s | 5.42 s | 281.2 MB | 166.7 MB | 3 KB | — | 4 KB |
| C++ | clang++ -O2 (MSVC target) | 8.28 s | 8.23 s | 22.8 MB | 160.8 MB | 3 KB | 1.33 s | 338 KB |
| C++ | MSVC /O2 | 9.04 s | 8.95 s | 22.7 MB | 160.8 MB | 3 KB | 1.28 s | 299 KB |
| Swift | swiftc -O -static-stdlib | 10.9 s | 10.9 s | 34.8 MB | 160.8 MB | 3 KB | 3.30 s | 49.9 MB |
| Swift | swiftc -O | 10.9 s | 10.9 s | 37.5 MB | 160.8 MB | 3 KB | 2.50 s | 67 KB |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | 18.8 s | 18.6 s | 156.5 MB | 160.8 MB | 3 KB | 2.66 s | 25.5 MB |

### `spreadsheet` — Spreadsheet formula engine

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 (MSVC target) | 176 ms | 172 ms | 90.2 MB | 5.2 MB | 45 KB | 227 ms | 196 KB |
| C | MSVC /O2 | 182 ms | 172 ms | 90.2 MB | 5.2 MB | 45 KB | 218 ms | 193 KB |
| x86-64 Assembly | NASM win64 + gcc link | 191 ms | 188 ms | 84.1 MB | 5.2 MB | 45 KB | 140 ms | 77 KB |
| C | GCC -O2 (MinGW-w64, static) | 191 ms | 188 ms | 90.5 MB | 5.2 MB | 45 KB | 359 ms | 76 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 264 ms | 266 ms | 128.6 MB | 5.2 MB | 43 KB | 2.33 s | 215 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 273 ms | 266 ms | 128.5 MB | 5.2 MB | 43 KB | 682 ms | 250 KB |
| Fortran | GNU Fortran -O2 | 336 ms | 328 ms | 82.3 MB | 5.2 MB | 45 KB | 610 ms | 99 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 360 ms | 344 ms | 171.9 MB | 5.2 MB | 45 KB | 1.61 s | 2.7 MB |
| C++ | MSVC /O2 | 448 ms | 438 ms | 174.0 MB | 5.2 MB | 45 KB | 1.09 s | 311 KB |
| C++ | clang++ -O2 (MSVC target) | 493 ms | 438 ms | 174.0 MB | 5.2 MB | 45 KB | 951 ms | 329 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 514 ms | 484 ms | 125.0 MB | 5.2 MB | 43 KB | 1.28 s | 1.2 MB |
| Go | Go (gc) go build | 521 ms | 719 ms | 224.5 MB | 5.2 MB | 43 KB | 483 ms | 2.6 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 529 ms | 516 ms | 220.7 MB | 5.2 MB | 43 KB | 461 ms | 1.7 MB |
| Swift | swiftc -O -static-stdlib | 546 ms | 531 ms | 165.5 MB | 5.2 MB | 43 KB | 3.18 s | 50.0 MB |
| Swift | swiftc -O | 563 ms | 563 ms | 168.2 MB | 5.2 MB | 43 KB | 2.42 s | 69 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 615 ms | 563 ms | 128.6 MB | 5.2 MB | 43 KB | 1.28 s | 1.2 MB |
| JavaScript | Node.js | 651 ms | 844 ms | 304.7 MB | 5.2 MB | 43 KB | — | 12 KB |
| JavaScript | Deno | 684 ms | 969 ms | 311.7 MB | 9.2 MB | 43 KB | — | 12 KB |
| TypeScript | Bun | 688 ms | 1.11 s | 526.8 MB | 5.2 MB | 43 KB | — | 14 KB |
| TypeScript | Deno | 690 ms | 922 ms | 321.3 MB | 9.3 MB | 43 KB | — | 14 KB |
| JavaScript | Bun | 701 ms | 1.00 s | 515.0 MB | 5.2 MB | 43 KB | — | 12 KB |
| TypeScript | Node.js (type stripping) | 717 ms | 953 ms | 332.6 MB | 5.2 MB | 43 KB | — | 14 KB |
| Common Lisp | SBCL executable image | 842 ms | 828 ms | 236.4 MB | 40.8 MB | 43 KB | 540 ms | 38.1 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 851 ms | 844 ms | 149.6 MB | 5.2 MB | 43 KB | 412 ms | 99 KB |
| Java | OpenJDK HotSpot | 910 ms | 2.06 s | 448.3 MB | 20.4 MB | 43 KB | 491 ms | 29 KB |
| Common Lisp | SBCL --script | 930 ms | 922 ms | 229.0 MB | 40.8 MB | 43 KB | — | 18 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.01 s | 1.00 s | 161.7 MB | 5.2 MB | 43 KB | 344 ms | 88 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 1.05 s | 2.53 s | 543.9 MB | 21.2 MB | 43 KB | 3.93 s | 5.7 MB |
| PHP | PHP + OPcache tracing JIT | 1.86 s | 1.84 s | 335.6 MB | 5.2 MB | 43 KB | — | 15 KB |
| Haskell | GHC -O2 | 1.93 s | 1.89 s | 381.7 MB | 5.2 MB | 43 KB | 1.95 s | 17.2 MB |
| PHP | PHP (Zend VM, no JIT) | 2.41 s | 2.39 s | 328.3 MB | 5.2 MB | 43 KB | — | 15 KB |
| Lua | Lua (PUC-Rio) | 2.95 s | 2.92 s | 362.2 MB | 5.2 MB | 45 KB | — | 12 KB |
| Python | CPython | 3.73 s | 3.69 s | 353.1 MB | 5.6 MB | 45 KB | — | 10 KB |
| Perl | perl | 6.37 s | 6.30 s | 834.0 MB | 5.3 MB | 43 KB | — | 10 KB |
| R | Rscript | 12.8 s | 12.7 s | 623.5 MB | 11.2 MB | 45 KB | — | 10 KB |

### `chat-server` — Chat server, many connections

| Language | Variant | msg/s | p50 | p99 | CPU / 1k msg | ready | peak mem | bytes on wire |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 5082830 | 28 ms | 46 ms | 55 ms | 93 ms | 93.9 MB | 15.5 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 5049444 | 8.1 ms | 43 ms | 47 ms | 47 ms | 75.5 MB | 15.5 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 4761742 | 29 ms | 49 ms | 47 ms | 60 ms | 39.9 MB | 15.5 MB |
| PHP | PHP (Zend VM, no JIT) | 4758895 | 34 ms | 46 ms | 42 ms | 60 ms | 40.9 MB | 15.5 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 4675860 | 10 ms | 45 ms | 64 ms | 93 ms | 96.2 MB | 15.5 MB |
| Go | Go (gc) go build | 4657384 | 32 ms | 49 ms | 39 ms | 60 ms | 39.9 MB | 15.5 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 4621730 | 10 ms | 46 ms | 52 ms | 60 ms | 78.6 MB | 15.5 MB |
| PHP | PHP + OPcache tracing JIT | 4301046 | 34 ms | 49 ms | 44 ms | 47 ms | 47.8 MB | 15.5 MB |
| C++ | g++ -O2 (MinGW-w64, static) | 3232810 | 4.4 ms | 59 ms | 125 ms | 47 ms | 46.7 MB | 15.5 MB |
| C++ | MSVC /O2 | 3078651 | 4.3 ms | 62 ms | 148 ms | 47 ms | 47.4 MB | 15.5 MB |
| C++ | clang++ -O2 (MSVC target) | 3077647 | 4.4 ms | 63 ms | 131 ms | 47 ms | 47.1 MB | 15.5 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 2614467 | 58 ms | 86 ms | 294 ms | 94 ms | 216.6 MB | 15.5 MB |
| Java | OpenJDK HotSpot | 2486169 | 57 ms | 90 ms | 292 ms | 92 ms | 213.3 MB | 15.5 MB |
| R | Rscript | 1385822 | 154 ms | 175 ms | 72 ms | 295 ms | 228.5 MB | 15.5 MB |
| Common Lisp | SBCL --script | 719785 | 121 ms | 300 ms | 747 ms | 108 ms | 171.3 MB | 15.5 MB |
| Swift | swiftc -O | 718679 | 133 ms | 297 ms | 634 ms | 62 ms | 66.9 MB | 15.5 MB |
| Common Lisp | SBCL executable image | 717092 | 116 ms | 294 ms | 741 ms | 48 ms | 154.1 MB | 15.5 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 714445 | 135 ms | 297 ms | 628 ms | 61 ms | 27.3 MB | 15.5 MB |
| Swift | swiftc -O -static-stdlib | 701672 | 138 ms | 298 ms | 642 ms | 59 ms | 64.1 MB | 15.5 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 671626 | 134 ms | 290 ms | 627 ms | 47 ms | 27.2 MB | 15.5 MB |
| Perl | perl | 314579 | 704 ms | 781 ms | 128 ms | 141 ms | 146.3 MB | 15.5 MB |
| Python | CPython | 199827 | 588 ms | 1.20 s | 767 ms | 63 ms | 107.8 MB | 15.5 MB |
| C | MSVC /O2 | 128762 | 966 ms | 1.91 s | 200 ms | 48 ms | 15.2 MB | 15.5 MB |
| C | Clang -O2 (MSVC target) | 127645 | 975 ms | 1.93 s | 205 ms | 62 ms | 15.2 MB | 15.5 MB |
| C | GCC -O2 (MinGW-w64, static) | 127099 | 975 ms | 1.94 s | 205 ms | 47 ms | 15.0 MB | 15.5 MB |
| x86-64 Assembly | NASM win64 + gcc link | 126837 | 985 ms | 1.94 s | 208 ms | 61 ms | 15.0 MB | 15.5 MB |
| Haskell | GHC -O2 | 124478 | 995 ms | 1.97 s | 213 ms | 60 ms | 26.6 MB | 15.5 MB |
| Fortran | GNU Fortran -O2 | 123729 | 1.00 s | 1.99 s | 209 ms | 46 ms | 14.8 MB | 15.5 MB |
| JavaScript | Bun | 117278 | 1.07 s | 2.10 s | 233 ms | 62 ms | 59.6 MB | 15.5 MB |
| TypeScript | Bun | 117031 | 1.07 s | 2.10 s | 230 ms | 61 ms | 59.4 MB | 15.5 MB |
| JavaScript | Node.js | 116810 | 1.07 s | 2.11 s | 234 ms | 61 ms | 58.9 MB | 15.5 MB |
| TypeScript | Node.js (type stripping) | 116129 | 1.07 s | 2.12 s | 234 ms | 107 ms | 73.7 MB | 15.5 MB |
| TypeScript | Deno | 113159 | 1.11 s | 2.17 s | 239 ms | 108 ms | 62.7 MB | 15.5 MB |
| JavaScript | Deno | 111338 | 1.11 s | 2.21 s | 244 ms | 108 ms | 62.3 MB | 15.5 MB |

### `backup-sync` — Backup sync of a folder tree

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Go | Go (gc) -ldflags="-s -w" -trimpath | 885 ms | 922 ms | 23.8 MB | 88.1 MB | 9.7 MB | 432 ms | 2.0 MB |
| Go | Go (gc) go build | 920 ms | 938 ms | 23.7 MB | 88.1 MB | 9.7 MB | 487 ms | 2.9 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 952 ms | 859 ms | 41.0 MB | 88.1 MB | 9.7 MB | 1.35 s | 1.4 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 969 ms | 828 ms | 39.6 MB | 88.1 MB | 9.7 MB | 1.32 s | 1.5 MB |
| TypeScript | Bun | 979 ms | 984 ms | 60.4 MB | 88.1 MB | 9.7 MB | — | 3 KB |
| JavaScript | Bun | 986 ms | 906 ms | 60.3 MB | 88.1 MB | 9.7 MB | — | 3 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 1.03 s | 1.00 s | 16.3 MB | 88.1 MB | 9.7 MB | 371 ms | 188 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 1.03 s | 984 ms | 16.3 MB | 88.1 MB | 9.7 MB | 1.63 s | 165 KB |
| C | GCC -O2 (MinGW-w64, static) | 1.04 s | 1.02 s | 15.4 MB | 79.0 MB | 9.7 MB | 548 ms | 70 KB |
| C | MSVC /O2 | 1.04 s | 1.02 s | 15.3 MB | 79.0 MB | 9.7 MB | 279 ms | 163 KB |
| C | Clang -O2 (MSVC target) | 1.04 s | 1.02 s | 15.3 MB | 79.0 MB | 9.7 MB | 249 ms | 164 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.05 s | 1.09 s | 60.1 MB | 88.1 MB | 9.7 MB | 358 ms | 80 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.06 s | 1.00 s | 62.7 MB | 88.1 MB | 9.7 MB | 317 ms | 80 KB |
| x86-64 Assembly | NASM win64 + gcc link | 1.06 s | 1.06 s | 17.9 MB | 88.1 MB | 9.7 MB | 123 ms | 70 KB |
| JavaScript | Node.js | 1.10 s | 1.03 s | 67.7 MB | 88.1 MB | 9.7 MB | — | 3 KB |
| Fortran | GNU Fortran -O2 | 1.11 s | 1.11 s | 17.2 MB | 88.1 MB | 9.7 MB | 603 ms | 94 KB |
| TypeScript | Node.js (type stripping) | 1.14 s | 1.16 s | 84.4 MB | 88.1 MB | 9.7 MB | — | 3 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 1.16 s | 1.14 s | 16.6 MB | 79.0 MB | 9.7 MB | 1.53 s | 3.0 MB |
| Python | CPython | 1.18 s | 1.14 s | 29.4 MB | 88.6 MB | 9.7 MB | — | 2 KB |
| Java | OpenJDK HotSpot | 1.29 s | 1.84 s | 123.1 MB | 103.3 MB | 9.7 MB | 385 ms | 6 KB |
| C++ | clang++ -O2 (MSVC target) | 1.42 s | 1.41 s | 15.6 MB | 79.0 MB | 9.7 MB | 1.27 s | 317 KB |
| C++ | MSVC /O2 | 1.48 s | 1.47 s | 15.5 MB | 79.0 MB | 9.7 MB | 1.33 s | 274 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 1.59 s | 2.50 s | 134.2 MB | 104.2 MB | 9.7 MB | 2.99 s | 5.7 MB |
| R | Rscript | 1.60 s | 1.59 s | 91.8 MB | 96.3 MB | 9.7 MB | — | 3 KB |
| PHP | PHP (Zend VM, no JIT) | 1.79 s | 1.78 s | 31.5 MB | 79.0 MB | 9.7 MB | — | 3 KB |
| PHP | PHP + OPcache tracing JIT | 1.82 s | 1.80 s | 38.8 MB | 79.0 MB | 9.7 MB | — | 3 KB |
| TypeScript | Deno | 1.84 s | 1.81 s | 81.2 MB | 92.1 MB | 9.7 MB | — | 3 KB |
| JavaScript | Deno | 1.86 s | 1.84 s | 81.8 MB | 92.1 MB | 9.7 MB | — | 3 KB |
| Swift | swiftc -O | 3.07 s | 2.17 s | 28.2 MB | 88.1 MB | 9.7 MB | 1.93 s | 46 KB |
| Swift | swiftc -O -static-stdlib | 3.08 s | 2.23 s | 25.5 MB | 88.1 MB | 9.7 MB | 2.70 s | 49.9 MB |
| Common Lisp | SBCL --script | 3.86 s | 3.86 s | 131.7 MB | 123.7 MB | 9.7 MB | — | 10 KB |
| Common Lisp | SBCL executable image | 3.91 s | 3.86 s | 129.7 MB | 123.6 MB | 9.7 MB | 511 ms | 38.0 MB |
| Haskell | GHC -O2 | 7.84 s | 7.77 s | 94.9 MB | 88.1 MB | 9.7 MB | 1.37 s | 20.1 MB |

### `sensor-decode` — Sensor packet stream decoder

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| x86-64 Assembly | NASM win64 + gcc link | 168 ms | 156 ms | 12.0 MB | 143.1 MB | 395 B | 117 ms | 64 KB |
| C++ | g++ -O2 (MinGW-w64, static) | 178 ms | 172 ms | 12.3 MB | 143.1 MB | 395 B | 844 ms | 2.7 MB |
| C | Clang -O2 (MSVC target) | 179 ms | 172 ms | 11.8 MB | 143.1 MB | 395 B | 163 ms | 162 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 183 ms | 172 ms | 12.2 MB | 143.1 MB | 384 B | 330 ms | 157 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 190 ms | 172 ms | 12.2 MB | 143.1 MB | 384 B | 1.26 s | 134 KB |
| C | MSVC /O2 | 192 ms | 188 ms | 11.8 MB | 143.1 MB | 395 B | 174 ms | 155 KB |
| C | GCC -O2 (MinGW-w64, static) | 203 ms | 203 ms | 12.0 MB | 143.1 MB | 395 B | 194 ms | 66 KB |
| C++ | clang++ -O2 (MSVC target) | 225 ms | 219 ms | 11.9 MB | 143.1 MB | 395 B | 715 ms | 263 KB |
| Fortran | GNU Fortran -O2 | 234 ms | 219 ms | 13.5 MB | 143.1 MB | 395 B | 291 ms | 76 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 241 ms | 234 ms | 16.2 MB | 143.1 MB | 384 B | 1.18 s | 1.1 MB |
| Go | Go (gc) go build | 242 ms | 234 ms | 14.4 MB | 143.1 MB | 384 B | 455 ms | 2.5 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 242 ms | 234 ms | 14.4 MB | 143.1 MB | 384 B | 433 ms | 1.6 MB |
| C++ | MSVC /O2 | 251 ms | 250 ms | 11.9 MB | 143.1 MB | 395 B | 832 ms | 233 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 262 ms | 250 ms | 40.9 MB | 143.1 MB | 384 B | 416 ms | 82 KB |
| JavaScript | Bun | 289 ms | 297 ms | 40.0 MB | 143.1 MB | 384 B | — | 5 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 291 ms | 297 ms | 16.6 MB | 143.1 MB | 384 B | 1.11 s | 1.1 MB |
| TypeScript | Bun | 293 ms | 297 ms | 40.5 MB | 143.1 MB | 384 B | — | 5 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 335 ms | 406 ms | 59.8 MB | 158.6 MB | 384 B | 3.33 s | 5.7 MB |
| Java | OpenJDK HotSpot | 339 ms | 438 ms | 59.0 MB | 158.0 MB | 384 B | 356 ms | 6 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 340 ms | 344 ms | 36.7 MB | 143.1 MB | 384 B | 341 ms | 81 KB |
| Common Lisp | SBCL executable image | 343 ms | 328 ms | 53.4 MB | 178.6 MB | 384 B | 512 ms | 38.0 MB |
| JavaScript | Node.js | 366 ms | 375 ms | 51.6 MB | 143.1 MB | 384 B | — | 5 KB |
| Haskell | GHC -O2 | 377 ms | 375 ms | 24.2 MB | 143.1 MB | 384 B | 1.26 s | 15.7 MB |
| Common Lisp | SBCL --script | 378 ms | 375 ms | 73.5 MB | 178.6 MB | 384 B | — | 8 KB |
| TypeScript | Node.js (type stripping) | 404 ms | 484 ms | 67.5 MB | 143.1 MB | 384 B | — | 5 KB |
| TypeScript | Deno | 409 ms | 422 ms | 56.1 MB | 147.1 MB | 384 B | — | 5 KB |
| JavaScript | Deno | 412 ms | 406 ms | 55.8 MB | 147.1 MB | 384 B | — | 5 KB |
| Swift | swiftc -O -static-stdlib | 438 ms | 438 ms | 20.9 MB | 143.1 MB | 384 B | 2.32 s | 49.9 MB |
| Swift | swiftc -O | 524 ms | 516 ms | 22.8 MB | 143.1 MB | 384 B | 1.54 s | 35 KB |
| PHP | PHP + OPcache tracing JIT | 3.19 s | 3.17 s | 32.6 MB | 143.1 MB | 384 B | — | 7 KB |
| R | Rscript | 4.61 s | 4.58 s | 163.4 MB | 149.0 MB | 395 B | — | 8 KB |
| Lua | Lua (PUC-Rio) | 6.21 s | 6.19 s | 12.7 MB | 143.1 MB | 395 B | — | 5 KB |
| PHP | PHP (Zend VM, no JIT) | 8.14 s | 8.08 s | 24.8 MB | 143.1 MB | 384 B | — | 7 KB |
| Python | CPython | 16.4 s | 16.3 s | 20.4 MB | 143.1 MB | 395 B | — | 5 KB |
| Perl | perl | 29.5 s | 29.3 s | 18.5 MB | 143.1 MB | 395 B | — | 5 KB |

### Running cost per 1M executions — General VM (4 vCPU, 16 GB)

Batch tasks: cost of running the program one million times. `http`: cost of serving one million requests. See [config/costs.json](../config/costs.json).

| Language | Variant | hello | primes | matmul | sort | wordfreq | fileio | image | http | json | csv | fswalk | gunzip | ui-window | ui-list | biz-desktop | biz-web | photo-edit | orders-api | invoice | log-analyzer | spreadsheet | chat-server | backup-sync | sensor-decode |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| x86-64 Assembly | NASM win64 + gcc link | $0.208 | $1.04 | $0.417 | $1.46 | $1.46 | $1.04 | $0.417 | $0.0006 | $1.46 | $1.04 | $0.625 | $2.29 | $0.833 | $5.63 | $1.46 | $0.0007 | $1.04 | $0.0007 | $2.50 | $3.54 | $2.50 | $0.0028 | $14.17 | $2.08 |
| C | GCC -O2 (MinGW-w64, static) | $0.208 | $0.833 | $0.417 | $2.71 | $1.67 | $1.04 | $0.208 | $0.0007 | $1.46 | $1.04 | $0.625 | $2.50 | $0.625 | $4.79 | $1.25 | $0.0006 | $1.25 | $0.0007 | $2.92 | $3.54 | $2.50 | $0.0027 | $13.54 | $2.71 |
| C | Clang -O2 (MSVC target) | $0.208 | $0.833 | $0.208 | $2.29 | $1.67 | $1.04 | $0.417 | $0.0006 | $1.25 | $1.04 | $0.625 | $2.29 | $0.625 | $4.79 | $1.46 | $0.0007 | $1.04 | $0.0007 | $2.71 | $3.75 | $2.29 | $0.0027 | $13.54 | $2.29 |
| C | MSVC /O2 | $0.208 | $0.833 | $0.208 | $2.29 | $1.67 | $0.833 | $0.417 | $0.0007 | $1.46 | $1.04 | $0.833 | $2.50 | $0.625 | $5.42 | $1.46 | $0.0007 | $0.833 | $0.0008 | $2.92 | $2.92 | $2.29 | $0.0027 | $13.54 | $2.50 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $26.25 | $26.25 | $27.92 | — | $27.50 | — | — | — | — | — | — | — |
| C | libcurl (third-party, 10 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.46 | — | — | — | — | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | — | — | — | — | $0.0010 | — | — | — | — | — | — | — | $0.0008 | — | $0.0008 | — | — | — | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — | — | — | — | $3.96 | — | — | — | — | — | — | — | — | — | — | $3.54 | — | — | — | — |
| C | libvips (third-party, 36 packages) | — | — | — | — | — | — | $0.833 | — | — | — | — | — | — | — | — | — | $2.50 | — | — | — | — | — | — | — |
| C++ | g++ -O2 (MinGW-w64, static) | $0.208 | $1.04 | $0.208 | $1.46 | $2.08 | $1.04 | $0.417 | $0.0007 | $4.38 | $1.46 | $2.92 | $2.92 | $0.833 | $4.58 | $1.67 | $0.0020 | $1.04 | $0.0021 | $4.58 | $46.04 | $4.58 | $0.0017 | $15.21 | $2.29 |
| C++ | clang++ -O2 (MSVC target) | $0.208 | $0.833 | $0.208 | $1.46 | $1.88 | $1.04 | $0.417 | $0.0006 | $3.54 | $2.29 | $0.833 | $3.33 | $0.833 | $5.00 | $1.46 | $0.0020 | $1.25 | $0.0019 | $4.79 | $110 | $5.83 | $0.0018 | $18.75 | $2.92 |
| C++ | MSVC /O2 | $0.208 | $0.833 | $0.417 | $1.67 | $2.50 | $1.04 | $0.417 | $0.0007 | $3.75 | $2.50 | $0.833 | $2.92 | $0.625 | $5.21 | $1.67 | $0.0021 | $1.04 | $0.0020 | $5.42 | $119 | $5.83 | $0.0020 | $19.58 | $3.33 |
| C++ | MFC, MSVC /O2 (static) | — | — | — | — | — | — | — | — | — | — | — | — | $0.833 | $5.21 | $1.88 | — | $1.67 | — | — | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — | — | — | — | $6.67 | $1.67 | — | — | — | — | — | — | — | — | $5.42 | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — | — | — | $0.0011 | — | — | — | — | — | — | — | $0.0015 | — | $0.0014 | — | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.46 | — | — | — | — | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $2.71 | $2.92 | $7.92 | — | $3.33 | — | — | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — | — | $0.417 | — | — | — | — | — | — | — | — | — | $1.04 | — | — | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | — | — | — | — | $0.0018 | — | — | — | — | — | — | — | $0.0021 | — | $0.0020 | — | — | — | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $1.04 | $1.46 | $2.50 | — | $1.88 | — | — | — | — | — | — | — |
| Rust | rustc -C opt-level=3 (= cargo --release) | $0.208 | $1.25 | $0.208 | $0.625 | $1.88 | $1.04 | $0.208 | $0.0006 | $3.13 | $1.25 | $0.625 | $2.71 | $0.625 | $5.00 | $1.46 | $0.0020 | $0.833 | $0.0018 | $6.25 | $3.96 | $3.54 | $0.0084 | $13.33 | $2.29 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | $0.208 | $1.04 | $0.208 | $0.417 | $1.88 | $1.04 | $0.208 | $0.0006 | $3.13 | $1.25 | $0.625 | $2.92 | $0.625 | $4.58 | $1.04 | $0.0019 | $1.04 | $0.0018 | $6.25 | $3.96 | $3.54 | $0.0084 | $13.13 | $2.29 |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — | — | — | — | $1.25 | $1.46 | — | — | — | — | — | — | — | — | $9.17 | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $15.21 | — | — | — | — |
| Rust | axum + tokio (third-party, 54 packages) | — | — | — | — | — | — | — | $0.0019 | — | — | — | — | — | — | — | $0.0018 | — | $0.0019 | — | — | — | — | — | — |
| Rust | eframe/egui (third-party, 180 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $6.67 | $6.25 | $6.88 | — | $6.88 | — | — | — | — | — | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 72 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.46 | — | — | — | — | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — | — | $0.417 | — | — | — | — | — | — | — | — | — | $0.833 | — | — | — | — | — | — | — |
| Rust | actix-web (third-party, 104 packages) | — | — | — | — | — | — | — | $0.0014 | — | — | — | — | — | — | — | $0.0020 | — | $0.0019 | — | — | — | — | — | — |
| Rust | iced (third-party, 165 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $10.42 | $48.75 | $11.46 | — | $9.38 | — | — | — | — | — | — | — |
| Go | Go (gc) go build | $0.208 | $0.833 | $0.208 | $1.67 | $2.29 | $1.04 | $0.625 | $0.0021 | $2.50 | $1.46 | $0.833 | $2.50 | $0.833 | $5.63 | $1.67 | $0.0036 | $1.25 | $0.0023 | $7.71 | $19.79 | $9.58 | $0.0005 | $12.50 | $3.13 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | $0.208 | $0.833 | $0.417 | $1.67 | $2.29 | $1.04 | $0.625 | $0.0019 | $2.50 | $1.46 | $0.833 | $2.50 | $0.625 | $5.63 | $1.25 | $0.0038 | $1.04 | $0.0024 | $7.08 | $19.38 | $6.88 | $0.0006 | $12.29 | $3.13 |
| Go | Gin (third-party, 19 packages) | — | — | — | — | — | — | — | $0.0021 | — | — | — | — | — | — | — | $0.0032 | — | $0.0020 | — | — | — | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $18.75 | — | — | — | — | — |
| Go | Fyne (third-party, 25 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $6.46 | $5.63 | $6.88 | — | $3.75 | — | — | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | — | — | — | — | $0.0020 | — | — | — | — | — | — | — | $0.0036 | — | $0.0025 | — | — | — | — | — | — |
| Swift | swiftc -O | $0.208 | $1.88 | $1.04 | $2.50 | $3.54 | $1.67 | $0.833 | $0.0010 | $16.88 | $4.79 | $7.50 | $3.75 | $0.625 | $6.04 | $1.88 | $0.0029 | $1.67 | $0.0027 | $13.13 | $145 | $7.50 | $0.0085 | $28.96 | $6.88 |
| Swift | swiftc -O -static-stdlib | $0.208 | $1.46 | $0.833 | $2.50 | $3.54 | $1.46 | $0.625 | $0.0008 | $15.63 | $4.79 | $7.50 | $3.54 | $0.417 | $5.63 | $1.46 | $0.0027 | $1.04 | $0.0026 | $12.50 | $145 | $7.08 | $0.0086 | $29.79 | $5.83 |
| Fortran | GNU Fortran -O2 | $0.208 | $0.833 | $0.208 | $1.46 | $1.88 | $1.04 | $0.208 | $0.0008 | $1.67 | $1.04 | $0.833 | $3.33 | $0.417 | $5.42 | $1.25 | $0.0008 | $0.833 | $0.0007 | $3.54 | $6.04 | $4.38 | $0.0028 | $14.79 | $2.92 |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — | — | — | — | $16.04 | — | — | — | — | — | — | — | — | — | $71.88 | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | — | — | — | — | — | — | — | — | — | — | — | — | $30.63 | $27.92 | $31.25 | — | $31.67 | — | — | — | — | — | — | — |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | $0.625 | $1.46 | $0.833 | $2.29 | $2.92 | $1.67 | $0.833 | $0.0024 | $5.42 | $3.75 | $1.46 | $1.88 | $1.88 | $16.88 | $5.63 | $0.0052 | $2.71 | $0.0055 | $23.13 | $16.46 | $11.25 | $0.0007 | $14.58 | $3.33 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | $0.417 | $1.04 | $0.417 | $2.08 | $2.29 | $1.04 | $0.417 | $0.0009 | $1.88 | $2.29 | $0.625 | $1.25 | $1.04 | $15.21 | $3.75 | $0.0019 | $1.67 | $0.0020 | $17.71 | $12.92 | $6.46 | $0.0006 | $11.46 | $3.13 |
| C# | WPF, .NET 11 (CoreCLR JIT) | — | — | — | — | — | — | — | — | — | — | — | — | $6.04 | $6.67 | $9.58 | — | $7.92 | — | — | — | — | — | — | — |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) (first-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $5.63 | $6.04 | $10.00 | — | $8.54 | — | — | — | — | — | — | — |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) (first-party, 10 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $12.71 | $12.92 | $15.63 | — | $14.17 | — | — | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $2.71 | — | — | — | — | — | — | — | — | $21.67 | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $9.58 | $10.63 | $13.33 | — | $9.79 | — | — | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — | — | $1.46 | — | — | — | — | — | — | — | — | — | $3.54 | — | — | — | — | — | — | — |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | $0.625 | $1.46 | $1.04 | $2.08 | $5.00 | $1.67 | $1.25 | $0.0020 | $5.63 | $24.38 | $1.67 | $2.08 | $2.08 | $16.88 | $5.42 | $0.0052 | $3.33 | $0.0049 | $25.00 | $20.63 | $13.33 | $0.0009 | $13.33 | $4.58 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | $0.417 | $1.25 | $0.625 | $2.08 | $4.17 | $1.04 | $0.417 | $0.0007 | $2.08 | $18.54 | $0.625 | $1.67 | $0.833 | $15.83 | $3.75 | $0.0020 | $2.29 | $0.0020 | $19.17 | $18.13 | $7.50 | $0.0007 | $11.04 | $3.96 |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | — | — | — | — | — | — | — | — | — | — | — | — | $6.46 | $7.08 | $9.17 | — | $8.54 | — | — | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $2.92 | — | — | — | — | — | — | — | — | $22.92 | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $10.21 | $11.04 | $13.96 | — | $10.42 | — | — | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — | — | $1.67 | — | — | — | — | — | — | — | — | — | $4.17 | — | — | — | — | — | — | — |
| Java | OpenJDK HotSpot | $0.625 | $1.88 | $1.46 | $8.75 | $4.79 | $1.67 | $1.88 | $0.0061 | $15.21 | $7.71 | $3.75 | $3.13 | $12.08 | $12.92 | $26.25 | $0.0054 | $12.92 | $0.0069 | $30.63 | $26.25 | $27.50 | $0.0039 | $24.58 | $5.83 |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — | — | — | — | — | — | — | — | $5.83 | $99.17 | $23.96 | — | $10.00 | — | — | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — | — | — | — | $16.88 | $8.75 | — | — | — | — | — | — | — | — | $27.71 | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $24.79 | — | — | — | — | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | — | — | — | — | $0.026 | — | — | — | — | — | — | — | $0.016 | — | $0.023 | — | — | — | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $29.17 | $33.13 | $52.08 | — | $27.92 | — | — | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — | — | $3.33 | — | — | — | — | — | — | — | — | — | $14.58 | — | — | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | — | — | — | — | $0.023 | — | — | — | — | — | — | — | $0.016 | — | $0.019 | — | — | — | — | — | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $7.71 | $8.13 | $19.38 | — | $11.04 | — | — | — | — | — | — | — |
| Kotlin | Kotlin/JVM (HotSpot) | $1.04 | $1.67 | $1.46 | $9.17 | $4.79 | $1.88 | $1.67 | $0.0071 | $22.08 | $9.58 | $3.96 | $2.92 | $12.08 | $13.13 | $26.46 | $0.0055 | $13.33 | $0.0066 | $26.46 | $28.33 | $33.75 | $0.0039 | $33.33 | $5.42 |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — | — | — | — | — | — | — | — | $6.25 | $101 | $23.96 | — | $10.00 | — | — | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — | — | — | — | $24.58 | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — | — | — | — | — | $10.83 | — | — | — | — | — | — | — | — | $32.29 | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $25.00 | — | — | — | — | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | — | — | — | — | $0.027 | — | — | — | — | — | — | — | $0.017 | — | $0.024 | — | — | — | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $23.13 | $23.54 | $46.88 | — | $21.04 | — | — | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — | — | $4.17 | — | — | — | — | — | — | — | — | — | $15.21 | — | — | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | — | — | — | — | $0.021 | — | — | — | — | — | — | — | $0.015 | — | $0.019 | — | — | — | — | — | — |
| JavaScript | Node.js | $0.625 | $1.67 | $1.46 | $8.33 | $5.63 | $1.46 | $1.04 | $0.0016 | $2.92 | $4.17 | $1.88 | $2.29 | $1.04 | $6.67 | $2.71 | $0.0015 | $1.88 | $0.0014 | $18.33 | $13.13 | $11.25 | $0.0031 | $13.75 | $5.00 |
| JavaScript | Deno | $0.625 | $2.50 | $1.46 | $8.96 | $6.46 | $2.29 | $1.67 | $0.0017 | $4.58 | $4.58 | $7.29 | $3.75 | $1.67 | $6.67 | $2.29 | $0.0018 | $2.50 | $0.0017 | $18.33 | $12.71 | $12.92 | $0.0033 | $24.58 | $5.42 |
| JavaScript | Bun | $0.417 | $1.25 | $0.833 | $5.00 | $5.21 | $1.25 | $1.04 | $0.0017 | $3.33 | $3.33 | $1.25 | $1.88 | $1.04 | $6.67 | $1.25 | $0.0018 | $1.88 | $0.0017 | $20.00 | $11.67 | $13.33 | $0.0031 | $12.08 | $3.96 |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0018 | — | — | — | — | — | — | — | $0.0017 | — | $0.0020 | — | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0022 | — | — | — | — | — | — | — | $0.0022 | — | $0.0023 | — | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0019 | — | — | — | — | — | — | — | $0.0021 | — | $0.0022 | — | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $10.83 | — | — | — | — | — | — | — | — | $28.54 | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $12.08 | — | — | — | — | — | — | — | — | $32.50 | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $11.88 | — | — | — | — | — | — | — | — | $37.29 | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.13 | — | — | — | — | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.54 | — | — | — | — | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.71 | — | — | — | — | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $8.75 | $31.04 | $10.42 | — | $11.25 | — | — | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.50 | — | — | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.75 | — | — | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.71 | — | — | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0023 | — | — | — | — | — | — | — | $0.0022 | — | $0.0024 | — | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0030 | — | — | — | — | — | — | — | $0.0025 | — | $0.0029 | — | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0024 | — | — | — | — | — | — | — | $0.0023 | — | $0.0027 | — | — | — | — | — | — |
| TypeScript | Node.js (type stripping) | $0.833 | $2.08 | $1.46 | $8.96 | $6.04 | $2.71 | $1.88 | $0.0017 | $3.96 | $4.38 | $2.50 | $2.71 | $1.88 | $8.54 | $3.33 | $0.0017 | $2.71 | $0.0018 | $18.75 | $13.75 | $12.71 | $0.0031 | $15.42 | $6.46 |
| TypeScript | Deno | $1.04 | $1.88 | $1.46 | $8.75 | $6.46 | $2.08 | $1.67 | $0.0020 | $4.38 | $5.00 | $7.08 | $3.96 | $1.88 | $6.46 | $2.71 | $0.0019 | $2.08 | $0.0017 | $19.79 | $13.13 | $12.29 | $0.0032 | $24.17 | $5.63 |
| TypeScript | Bun | $0.208 | $1.67 | $0.417 | $5.21 | $5.42 | $1.04 | $0.833 | $0.0017 | $2.50 | $3.33 | $1.25 | $1.88 | $0.833 | $5.42 | $1.46 | $0.0018 | $2.50 | $0.0016 | $18.96 | $11.67 | $14.79 | $0.0031 | $13.13 | $3.96 |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0021 | — | — | — | — | — | — | — | $0.0018 | — | $0.0020 | — | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0024 | — | — | — | — | — | — | — | $0.0022 | — | $0.0025 | — | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0020 | — | — | — | — | — | — | — | $0.0024 | — | $0.0020 | — | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $12.50 | — | — | — | — | — | — | — | — | $33.54 | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $12.29 | — | — | — | — | — | — | — | — | $33.96 | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $12.50 | — | — | — | — | — | — | — | — | $35.83 | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.75 | — | — | — | — | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.54 | — | — | — | — | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.50 | — | — | — | — | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $8.33 | $28.13 | $10.63 | — | $12.29 | — | — | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.75 | — | — | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.13 | — | — | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.71 | — | — | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0030 | — | — | — | — | — | — | — | $0.0023 | — | $0.0025 | — | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0030 | — | — | — | — | — | — | — | $0.0024 | — | $0.0023 | — | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0020 | — | — | — | — | — | — | — | $0.0021 | — | $0.0022 | — | — | — | — | — | — |
| Common Lisp | SBCL --script | $0.417 | $1.67 | $0.833 | $12.71 | $3.96 | $1.46 | $1.04 | $0.0009 | $6.88 | $5.42 | $8.33 | $5.83 | $1.25 | $6.67 | $2.92 | $0.0036 | $2.08 | $0.0032 | $17.08 | $24.17 | $12.29 | $0.0100 | $51.46 | $5.00 |
| Common Lisp | SBCL executable image | $0.625 | $1.25 | $0.833 | $12.50 | $3.96 | $1.46 | $0.625 | $0.0009 | $6.67 | $5.21 | $7.92 | $5.21 | $0.833 | $6.46 | $1.88 | $0.0035 | $1.25 | $0.0031 | $16.67 | $22.92 | $11.04 | $0.0099 | $51.46 | $4.38 |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — | — | — | — | $17.08 | $72.71 | — | — | — | — | — | — | — | — | $85.00 | $31.88 | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | — | — | — | — | $0.0041 | — | — | — | — | — | — | — | $0.0045 | — | $0.0043 | — | — | — | — | — | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.88 | — | — | — | — | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — | — | $1.25 | — | — | — | — | — | — | — | — | — | $2.50 | — | — | — | — | — | — | — |
| Haskell | GHC -O2 | $0.208 | $1.04 | $0.625 | $46.67 | $16.46 | $1.46 | $0.833 | $0.0008 | $8.13 | $2.92 | $10.83 | $3.96 | $0.417 | $6.04 | $1.88 | $0.0010 | $0.833 | $0.0010 | $24.79 | $38.33 | $25.21 | $0.0028 | $104 | $5.00 |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | — | — | — | — | — | — | — | — | $7.71 | $7.29 | — | — | — | — | — | — | — | — | $37.71 | $248 | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 131 packages) | — | — | — | — | — | — | — | $0.0027 | — | — | — | — | — | — | — | $0.0038 | — | $0.0031 | — | — | — | — | — | — |
| Haskell | http-client (third-party, 24 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.88 | — | — | — | — | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $27.08 | $26.46 | $28.33 | — | $28.13 | — | — | — | — | — | — | — |
| Python | CPython | $0.417 | $3.33 | $6.04 | $12.50 | $9.17 | $30.42 | $6.04 | $0.0019 | $5.21 | $7.50 | $1.04 | $32.29 | $1.25 | $11.46 | $4.58 | $0.0050 | $15.83 | $0.0050 | $23.54 | $27.50 | $49.17 | $0.010 | $15.21 | $218 |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — | — | — | — | — | — | — | — | $1.04 | $7.71 | $2.50 | — | $16.25 | — | — | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | — | — | — | — | $0.0041 | — | — | — | — | — | — | — | $0.0048 | — | $0.0042 | — | — | — | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | — | — | — | — | $0.0052 | — | — | — | — | — | — | — | $0.0062 | — | $0.0053 | — | — | — | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | — | — | — | — | $0.0053 | — | — | — | — | — | — | — | $0.0079 | — | $0.0057 | — | — | — | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $5.00 | — | — | — | — | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $4.38 | $4.58 | $10.00 | — | $17.92 | — | — | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — | — | — | — | — | $9.17 | — | — | — | — | — | — | — | — | $44.38 | $62.92 | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — | — | $6.88 | — | — | — | — | — | — | — | — | — | $16.46 | — | — | — | — | — | — | — |
| PHP | PHP (Zend VM, no JIT) | $0.417 | $7.50 | $5.00 | $6.88 | $6.46 | $15.63 | $6.04 | $0.0009 | $4.79 | $10.42 | $9.58 | $17.71 | $1.04 | $6.04 | $1.88 | $0.0010 | $11.25 | $0.0011 | $18.96 | $16.04 | $31.88 | $0.0006 | $23.75 | $108 |
| PHP | PHP + OPcache tracing JIT | $0.625 | $3.96 | $1.04 | $6.25 | $5.83 | $9.58 | $3.54 | $0.0008 | $5.21 | $9.79 | $9.79 | $11.25 | $1.04 | $6.67 | $1.67 | $0.0010 | $5.42 | $0.0011 | $14.79 | $14.38 | $24.58 | $0.0006 | $23.96 | $42.29 |
| PHP | Laravel (third-party, 75 packages) | — | — | — | — | — | — | — | $0.068 | — | — | — | — | — | — | — | $0.092 | — | $0.080 | — | — | — | — | — | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.08 | — | — | — | — | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $17.50 | — | — | — | — | — | — | — | — | $44.38 | — | — | — | — | — |
| PHP | Imagick ⚠ (third-party, 2 packages) | — | — | — | — | — | — | $6.46 | — | — | — | — | — | — | — | — | — | $11.88 | — | — | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | — | — | — | — | $0.014 | — | — | — | — | — | — | — | $0.062 | — | $0.056 | — | — | — | — | — | — |
| Perl | perl | $0.208 | $30.21 | $14.79 | $10.21 | $14.79 | $38.75 | $12.71 | $0.0014 | $39.17 | $29.79 | — | $2.92 | — | — | — | $0.0018 | — | $0.0015 | $48.33 | $37.08 | $83.96 | $0.0017 | — | $391 |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $9.17 | — | — | — | — | — | — | — | — | $51.04 | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | — | — | — | — | $0.0070 | — | — | — | — | — | — | — | $0.0079 | — | $0.0078 | — | — | — | — | — | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $3.54 | $4.17 | $6.25 | — | $34.38 | — | — | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $7.50 | — | — | — | — | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — | — | $13.75 | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | — | — | — | — | $0.0084 | — | — | — | — | — | — | — | $0.011 | — | $0.0094 | — | — | — | — | — | — |
| Lua | Lua (PUC-Rio) | $0.208 | $7.08 | $3.13 | $8.33 | $6.67 | $6.04 | $2.50 | — | $25.63 | $16.04 | — | $37.08 | — | — | — | — | — | — | $56.67 | $53.54 | $38.96 | — | — | $82.50 |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — | — | — | — | $5.21 | $25.42 | — | — | — | — | — | — | — | — | $60.42 | $48.96 | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | — | — | — | — | $0.0013 | — | — | — | — | — | — | — | $0.0015 | — | $0.0014 | — | — | — | — | — | — |
| R | Rscript | $1.67 | $5.00 | $3.75 | $5.83 | $26.88 | $328 | $4.17 | $0.0034 | $109 | $12.71 | $8.96 | $4.38 | $3.13 | $16.04 | $8.33 | $0.0075 | $17.71 | $0.0056 | $55.63 | $72.29 | $170 | $0.0010 | $21.25 | $61.04 |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — | — | — | — | $158 | $13.54 | — | — | — | — | — | — | — | — | $69.17 | $44.79 | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | — | — | — | — | $0.012 | — | — | — | — | — | — | — | $0.019 | — | $0.017 | — | — | — | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $10.83 | — | — | — | — | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — | — | $7.71 | — | — | — | — | — | — | — | — | — | $22.92 | — | — | — | — | — | — | — |

## Machine: `darwin-arm64-apple-m4`

Apple M4 · 10 logical cores · 16 GB RAM · macOS 26.7.2 (arm64) · 5 measured runs + 1 warm-up · input size `default` · updated 2026-12-11

### Wall time (median)

geo-mean × = geometric mean over all 24 tasks of the row's time ÷ the fastest time.

| Language | Variant | hello | primes | matmul | sort | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| C | Clang -O2 | 1.2 ms ×1.0 | 34 ms ×1.0 | 7.6 ms ×1.0 | 146 ms ×5.1 | ×1.3 |
| Fortran | GNU Fortran -O2 | 4.4 ms ×3.8 | 40 ms ×1.2 | 12 ms ×1.5 | 110 ms ×3.8 | ×1.6 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 4.0 ms ×3.4 | 42 ms ×1.2 | 9.0 ms ×1.2 | 29 ms ×1.0 | ×1.6 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 3.7 ms ×3.1 | 43 ms ×1.3 | 8.5 ms ×1.1 | 29 ms ×1.0 | ×1.6 |
| C++ | clang++ -O2 | 4.0 ms ×3.4 | 41 ms ×1.2 | 8.6 ms ×1.1 | 38 ms ×1.3 | ×1.9 |
| Go | Go (gc) go build | 4.5 ms ×3.8 | 42 ms ×1.2 | 12 ms ×1.6 | 123 ms ×4.3 | ×2.1 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 5.3 ms ×4.5 | 41 ms ×1.2 | 12 ms ×1.6 | 123 ms ×4.3 | ×2.1 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 4.6 ms ×3.9 | 48 ms ×1.4 | 12 ms ×1.6 | 134 ms ×4.7 | ×2.1 |
| TypeScript | Bun | 4.5 ms ×3.8 | 59 ms ×1.7 | 30 ms ×3.9 | 457 ms ×16 | ×2.3 |
| JavaScript | Bun | 4.5 ms ×3.8 | 57 ms ×1.7 | 31 ms ×4.2 | 461 ms ×16 | ×2.3 |
| Objective-C | Apple clang -O2 -fobjc-arc | 4.3 ms ×3.7 | 42 ms ×1.3 | 9.0 ms ×1.2 | 1.03 s ×36 | ×2.7 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 4.7 ms ×4.0 | 55 ms ×1.6 | 25 ms ×3.2 | 134 ms ×4.7 | ×2.8 |
| JavaScript | Deno | 9.3 ms ×7.9 | 70 ms ×2.1 | 41 ms ×5.5 | 586 ms ×20 | ×3.1 |
| TypeScript | Deno | 10 ms ×8.8 | 68 ms ×2.0 | 41 ms ×5.5 | 583 ms ×20 | ×3.1 |
| Swift | swiftc -O | 3.8 ms ×3.2 | 78 ms ×2.3 | 47 ms ×6.3 | 178 ms ×6.2 | ×3.2 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 17 ms ×14 | 73 ms ×2.2 | 33 ms ×4.4 | 135 ms ×4.7 | ×3.4 |
| JavaScript | Node.js | 42 ms ×35 | 100 ms ×3.0 | 76 ms ×10 | 692 ms ×24 | ×3.6 |
| Common Lisp | SBCL executable image | 12 ms ×10 | 52 ms ×1.5 | 38 ms ×5.1 | 1.30 s ×45 | ×3.7 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 20 ms ×17 | 67 ms ×2.0 | 42 ms ×5.6 | 126 ms ×4.4 | ×4.0 |
| Haskell | GHC -O2 | 23 ms ×19 | 93 ms ×2.8 | 34 ms ×4.4 | 2.31 s ×81 | ×4.1 |
| Common Lisp | SBCL --script | 12 ms ×10 | 60 ms ×1.8 | 47 ms ×6.2 | 1.28 s ×45 | ×4.1 |
| TypeScript | Node.js (type stripping) | 69 ms ×58 | 128 ms ×3.8 | 104 ms ×14 | 720 ms ×25 | ×4.2 |
| PHP | PHP + OPcache tracing JIT | 38 ms ×32 | 224 ms ×6.6 | 69 ms ×9.1 | 404 ms ×14 | ×4.3 |
| Java | OpenJDK HotSpot | 18 ms ×15 | 64 ms ×1.9 | 51 ms ×6.7 | 350 ms ×12 | ×4.4 |
| Kotlin | Kotlin/JVM (HotSpot) | 26 ms ×22 | 76 ms ×2.3 | 61 ms ×8.0 | 369 ms ×13 | ×4.9 |
| PHP | PHP (Zend VM, no JIT) | 38 ms ×32 | 397 ms ×12 | 217 ms ×29 | 413 ms ×14 | ×5.3 |
| Python | CPython | 13 ms ×11 | 209 ms ×6.2 | 379 ms ×50 | 828 ms ×29 | ×10 |
| Perl | perl | 3.0 ms ×2.5 | 1.25 s ×37 | 691 ms ×91 | 589 ms ×20 | ×10 |
| Lua | Lua (PUC-Rio) | 1.4 ms ×1.2 | 390 ms ×12 | 218 ms ×29 | 581 ms ×20 | ×15 |
| R | Rscript | 80 ms ×68 | 306 ms ×9.0 | 244 ms ×32 | 296 ms ×10 | ×21 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — |
| C | libcurl (third-party, 1 package) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — |
| C | libvips (third-party, 1 package) | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 1 package) | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 55 packages) | — | — | — | — | — |
| Rust | eframe/egui (third-party, 179 packages) | — | — | — | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 70 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — |
| Rust | actix-web (third-party, 105 packages) | — | — | — | — | — |
| Rust | iced (third-party, 158 packages) | — | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 26 packages) | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | — | — |
| Swift | SwiftUI, swiftc -O | — | — | — | — | — |
| Swift | Vapor (third-party, 29 packages) | — | — | — | — | — |
| Swift | Alamofire for customer A + the std row's AppKit GUI (third-party, 1 package) | — | — | — | — | — |
| Swift | Hummingbird (third-party, 24 packages) | — | — | — | — | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | — | — | — | — | — |
| C# | .NET MAUI 11 (Mac Catalyst), .NET 11 (CoreCLR JIT) (first-party, 6 packages) | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | — | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | — | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | — | — | — |
| Common Lisp | McCLIM (third-party, 45 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | — | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 123 packages) | — | — | — | — | — |
| Haskell | http-client (third-party, 22 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | — | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | — | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | — | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | — | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | — | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | — | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — |

| Language | Variant | wordfreq | fileio | image | http | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| C | Clang -O2 | 76 ms ×1.0 | 72 ms ×1.1 | 6.8 ms ×1.0 | 100 ms ×1.2 | ×1.3 |
| Fortran | GNU Fortran -O2 | 94 ms ×1.2 | 73 ms ×1.1 | 9.2 ms ×1.4 | 99 ms ×1.2 | ×1.6 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 94 ms ×1.2 | 67 ms ×1.0 | 8.3 ms ×1.2 | 94 ms ×1.1 | ×1.6 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 92 ms ×1.2 | 80 ms ×1.2 | 8.9 ms ×1.3 | 97 ms ×1.1 | ×1.6 |
| C++ | clang++ -O2 | 115 ms ×1.5 | 88 ms ×1.3 | 9.7 ms ×1.4 | 98 ms ×1.2 | ×1.9 |
| Go | Go (gc) go build | 131 ms ×1.7 | 72 ms ×1.1 | 25 ms ×3.8 | 114 ms ×1.3 | ×2.1 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 131 ms ×1.7 | 74 ms ×1.1 | 26 ms ×3.8 | 113 ms ×1.3 | ×2.1 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 142 ms ×1.9 | 74 ms ×1.1 | 12 ms ×1.7 | 152 ms ×1.8 | ×2.1 |
| TypeScript | Bun | 260 ms ×3.4 | 77 ms ×1.1 | 22 ms ×3.2 | 133 ms ×1.6 | ×2.3 |
| JavaScript | Bun | 264 ms ×3.5 | 78 ms ×1.2 | 27 ms ×3.9 | 135 ms ×1.6 | ×2.3 |
| Objective-C | Apple clang -O2 -fobjc-arc | 316 ms ×4.2 | 69 ms ×1.0 | 8.9 ms ×1.3 | 106 ms ×1.2 | ×2.7 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 277 ms ×3.7 | 90 ms ×1.3 | 17 ms ×2.5 | 155 ms ×1.8 | ×2.8 |
| JavaScript | Deno | 416 ms ×5.5 | 92 ms ×1.4 | 35 ms ×5.2 | 398 ms ×4.7 | ×3.1 |
| TypeScript | Deno | 418 ms ×5.5 | 91 ms ×1.4 | 35 ms ×5.2 | 400 ms ×4.7 | ×3.1 |
| Swift | swiftc -O | 227 ms ×3.0 | 70 ms ×1.0 | 18 ms ×2.7 | 113 ms ×1.3 | ×3.2 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 168 ms ×2.2 | 122 ms ×1.8 | 37 ms ×5.4 | 192 ms ×2.3 | ×3.4 |
| JavaScript | Node.js | 443 ms ×5.9 | 115 ms ×1.7 | 67 ms ×9.9 | 180 ms ×2.1 | ×3.6 |
| Common Lisp | SBCL executable image | 279 ms ×3.7 | 105 ms ×1.6 | 24 ms ×3.5 | 123 ms ×1.4 | ×3.7 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 240 ms ×3.2 | 116 ms ×1.7 | 40 ms ×5.9 | 185 ms ×2.2 | ×4.0 |
| Haskell | GHC -O2 | 995 ms ×13 | 124 ms ×1.9 | 34 ms ×5.1 | 105 ms ×1.2 | ×4.1 |
| Common Lisp | SBCL --script | 286 ms ×3.8 | 111 ms ×1.7 | 38 ms ×5.6 | 138 ms ×1.6 | ×4.1 |
| TypeScript | Node.js (type stripping) | 475 ms ×6.3 | 143 ms ×2.1 | 97 ms ×14 | 202 ms ×2.4 | ×4.2 |
| PHP | PHP + OPcache tracing JIT | 338 ms ×4.5 | 297 ms ×4.4 | 112 ms ×17 | 133 ms ×1.6 | ×4.3 |
| Java | OpenJDK HotSpot | 221 ms ×2.9 | 110 ms ×1.6 | 48 ms ×7.1 | 267 ms ×3.1 | ×4.4 |
| Kotlin | Kotlin/JVM (HotSpot) | 228 ms ×3.0 | 110 ms ×1.6 | 52 ms ×7.7 | 281 ms ×3.3 | ×4.9 |
| PHP | PHP (Zend VM, no JIT) | 362 ms ×4.8 | 451 ms ×6.7 | 193 ms ×29 | 131 ms ×1.5 | ×5.3 |
| Python | CPython | 594 ms ×7.8 | 1.88 s ×28 | 338 ms ×50 | 224 ms ×2.6 | ×10 |
| Perl | perl | 731 ms ×9.7 | 2.05 s ×31 | 727 ms ×107 | 109 ms ×1.3 | ×10 |
| Lua | Lua (PUC-Rio) | 391 ms ×5.2 | 459 ms ×6.8 | 168 ms ×25 | n/a | ×15 |
| R | Rscript | 1.65 s ×22 | 18.5 s ×276 | 188 ms ×28 | 3.29 s ×39 | ×21 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — |
| C | libcurl (third-party, 1 package) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | 101 ms ×1.2 | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — |
| C | libvips (third-party, 1 package) | — | — | 61 ms ×9.0 | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | 109 ms ×1.3 | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 1 package) | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | 9.0 ms ×1.3 | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | 101 ms ×1.2 | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 55 packages) | — | — | — | 108 ms ×1.3 | — |
| Rust | eframe/egui (third-party, 179 packages) | — | — | — | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 70 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | 10 ms ×1.5 | — | — |
| Rust | actix-web (third-party, 105 packages) | — | — | — | 85 ms ×1.0 | — |
| Rust | iced (third-party, 158 packages) | — | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | 115 ms ×1.4 | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 26 packages) | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | 89 ms ×1.0 | — |
| Swift | SwiftUI, swiftc -O | — | — | — | — | — |
| Swift | Vapor (third-party, 29 packages) | — | — | — | 169 ms ×2.0 | — |
| Swift | Alamofire for customer A + the std row's AppKit GUI (third-party, 1 package) | — | — | — | — | — |
| Swift | Hummingbird (third-party, 24 packages) | — | — | — | 143 ms ×1.7 | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | — | — | — | — | — |
| C# | .NET MAUI 11 (Mac Catalyst), .NET 11 (CoreCLR JIT) (first-party, 6 packages) | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | 61 ms ×9.0 | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | 64 ms ×9.5 | — | — |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | 1.06 s ×13 | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | 102 ms ×15 | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | 815 ms ×9.6 | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | 1.18 s ×14 | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | 107 ms ×16 | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | 570 ms ×6.7 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 199 ms ×2.3 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 439 ms ×5.2 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 167 ms ×2.0 | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 190 ms ×2.2 | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 181 ms ×2.1 | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 157 ms ×1.8 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 228 ms ×2.7 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 435 ms ×5.1 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 167 ms ×2.0 | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 226 ms ×2.7 | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 183 ms ×2.2 | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 161 ms ×1.9 | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | 265 ms ×3.1 | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | — | — | — |
| Common Lisp | McCLIM (third-party, 45 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | 57 ms ×8.4 | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | — | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 123 packages) | — | — | — | 140 ms ×1.7 | — |
| Haskell | http-client (third-party, 22 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | — | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | 911 ms ×11 | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | 587 ms ×6.9 | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | 627 ms ×7.4 | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | 380 ms ×56 | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | 3.85 s ×45 | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | 998 ms ×12 | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | 972 ms ×11 | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | 751 ms ×111 | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | 930 ms ×11 | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | 112 ms ×1.3 | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | 1.97 s ×23 | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | 262 ms ×39 | — | — |

| Language | Variant | json | csv | fswalk | gunzip | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| C | Clang -O2 | 53 ms ×1.0 | 42 ms ×1.0 | 23 ms ×1.0 | 188 ms ×3.0 | ×1.3 |
| Fortran | GNU Fortran -O2 | 86 ms ×1.6 | 56 ms ×1.3 | 38 ms ×1.7 | 249 ms ×4.0 | ×1.6 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 138 ms ×2.6 | 78 ms ×1.9 | 27 ms ×1.2 | 204 ms ×3.2 | ×1.6 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 134 ms ×2.6 | 77 ms ×1.8 | 26 ms ×1.2 | 204 ms ×3.2 | ×1.6 |
| C++ | clang++ -O2 | 164 ms ×3.1 | 133 ms ×3.2 | 37 ms ×1.6 | 224 ms ×3.6 | ×1.9 |
| Go | Go (gc) go build | 140 ms ×2.7 | 86 ms ×2.1 | 35 ms ×1.6 | 191 ms ×3.0 | ×2.1 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 140 ms ×2.7 | 86 ms ×2.1 | 36 ms ×1.6 | 192 ms ×3.1 | ×2.1 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 128 ms ×2.4 | 110 ms ×2.6 | 33 ms ×1.5 | 99 ms ×1.6 | ×2.1 |
| TypeScript | Bun | 85 ms ×1.6 | 143 ms ×3.4 | 37 ms ×1.6 | 118 ms ×1.9 | ×2.3 |
| JavaScript | Bun | 85 ms ×1.6 | 144 ms ×3.4 | 38 ms ×1.7 | 119 ms ×1.9 | ×2.3 |
| Objective-C | Apple clang -O2 -fobjc-arc | 293 ms ×5.6 | 144 ms ×3.4 | 400 ms ×18 | 188 ms ×3.0 | ×2.7 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 127 ms ×2.4 | 1.05 s ×25 | 33 ms ×1.5 | 117 ms ×1.9 | ×2.8 |
| JavaScript | Deno | 148 ms ×2.8 | 206 ms ×4.9 | 117 ms ×5.2 | 110 ms ×1.8 | ×3.1 |
| TypeScript | Deno | 148 ms ×2.8 | 207 ms ×4.9 | 115 ms ×5.1 | 110 ms ×1.8 | ×3.1 |
| Swift | swiftc -O | 363 ms ×6.9 | 247 ms ×5.9 | 314 ms ×14 | 234 ms ×3.7 | ×3.2 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 310 ms ×5.9 | 194 ms ×4.6 | 70 ms ×3.1 | 116 ms ×1.8 | ×3.4 |
| JavaScript | Node.js | 153 ms ×2.9 | 221 ms ×5.3 | 77 ms ×3.4 | 135 ms ×2.1 | ×3.6 |
| Common Lisp | SBCL executable image | 302 ms ×5.8 | 251 ms ×6.0 | 192 ms ×8.4 | 427 ms ×6.8 | ×3.7 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 313 ms ×6.0 | 1.61 s ×39 | 67 ms ×3.0 | 134 ms ×2.1 | ×4.0 |
| Haskell | GHC -O2 | 471 ms ×9.0 | 170 ms ×4.0 | 80 ms ×3.5 | 365 ms ×5.8 | ×4.1 |
| Common Lisp | SBCL --script | 343 ms ×6.5 | 269 ms ×6.4 | 201 ms ×8.9 | 457 ms ×7.2 | ×4.1 |
| TypeScript | Node.js (type stripping) | 203 ms ×3.9 | 252 ms ×6.0 | 108 ms ×4.8 | 164 ms ×2.6 | ×4.2 |
| PHP | PHP + OPcache tracing JIT | 231 ms ×4.4 | 464 ms ×11 | 74 ms ×3.2 | 363 ms ×5.8 | ×4.3 |
| Java | OpenJDK HotSpot | 302 ms ×5.7 | 252 ms ×6.0 | 80 ms ×3.5 | 99 ms ×1.6 | ×4.4 |
| Kotlin | Kotlin/JVM (HotSpot) | 471 ms ×9.0 | 337 ms ×8.1 | 91 ms ×4.0 | 140 ms ×2.2 | ×4.9 |
| PHP | PHP (Zend VM, no JIT) | 230 ms ×4.4 | 492 ms ×12 | 72 ms ×3.2 | 524 ms ×8.3 | ×5.3 |
| Python | CPython | 329 ms ×6.3 | 451 ms ×11 | 48 ms ×2.1 | 2.05 s ×33 | ×10 |
| Perl | perl | 2.04 s ×39 | 1.50 s ×36 | 40 ms ×1.8 | 63 ms ×1.0 | ×10 |
| Lua | Lua (PUC-Rio) | 1.35 s ×26 | 965 ms ×23 | n/a | 2.81 s ×45 | ×15 |
| R | Rscript | 6.19 s ×118 | 774 ms ×18 | 216 ms ×9.5 | 287 ms ×4.6 | ×21 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — |
| C | libcurl (third-party, 1 package) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | 136 ms ×2.6 | — | — | — | — |
| C | libvips (third-party, 1 package) | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | 232 ms ×4.4 | 95 ms ×2.3 | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 1 package) | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | 68 ms ×1.3 | 80 ms ×1.9 | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 55 packages) | — | — | — | — | — |
| Rust | eframe/egui (third-party, 179 packages) | — | — | — | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 70 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — |
| Rust | actix-web (third-party, 105 packages) | — | — | — | — | — |
| Rust | iced (third-party, 158 packages) | — | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 26 packages) | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | — | — |
| Swift | SwiftUI, swiftc -O | — | — | — | — | — |
| Swift | Vapor (third-party, 29 packages) | — | — | — | — | — |
| Swift | Alamofire for customer A + the std row's AppKit GUI (third-party, 1 package) | — | — | — | — | — |
| Swift | Hummingbird (third-party, 24 packages) | — | — | — | — | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | 631 ms ×12 | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | — | — | — | — | — |
| C# | .NET MAUI 11 (Mac Catalyst), .NET 11 (CoreCLR JIT) (first-party, 6 packages) | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | 189 ms ×4.5 | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | 166 ms ×4.0 | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | 352 ms ×6.7 | 299 ms ×7.1 | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | — | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | 522 ms ×9.9 | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | 303 ms ×7.2 | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | 645 ms ×15 | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | 596 ms ×14 | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | 644 ms ×15 | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | 728 ms ×17 | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | 597 ms ×14 | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | 642 ms ×15 | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 902 ms ×17 | 6.79 s ×162 | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | — | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | — | — | — |
| Common Lisp | McCLIM (third-party, 45 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | 489 ms ×9.3 | 470 ms ×11 | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 123 packages) | — | — | — | — | — |
| Haskell | http-client (third-party, 22 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | — | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | 482 ms ×12 | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | — | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | 793 ms ×19 | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | — | — |
| Perl | Text::CSV_XS (third-party, 1 package) | n/a | 445 ms ×11 | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | — | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | — | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 218 ms ×4.2 | 1.44 s ×34 | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | — | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 6.78 s ×129 | 730 ms ×17 | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — |

| Language | Variant | ui-window | ui-list | biz-desktop | biz-web | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| C | Clang -O2 | 123 ms ×1.6 | 125 ms ×1.1 | 185 ms ×1.8 | 297 ms ×1.1 | ×1.3 |
| Fortran | GNU Fortran -O2 | 94 ms ×1.2 | 117 ms ×1.0 | 132 ms ×1.2 | 304 ms ×1.1 | ×1.6 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 125 ms ×1.6 | 133 ms ×1.1 | 193 ms ×1.8 | 335 ms ×1.2 | ×1.6 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 131 ms ×1.7 | 132 ms ×1.1 | 193 ms ×1.8 | 333 ms ×1.2 | ×1.6 |
| C++ | clang++ -O2 | 115 ms ×1.5 | 126 ms ×1.1 | 181 ms ×1.7 | 334 ms ×1.2 | ×1.9 |
| Go | Go (gc) go build | n/a | n/a | n/a | 507 ms ×1.9 | ×2.1 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | n/a | n/a | n/a | 515 ms ×1.9 | ×2.1 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | n/a | n/a | n/a | 409 ms ×1.5 | ×2.1 |
| TypeScript | Bun | 96 ms ×1.2 | 120 ms ×1.0 | 148 ms ×1.4 | 400 ms ×1.5 | ×2.3 |
| JavaScript | Bun | 90 ms ×1.1 | 119 ms ×1.0 | 151 ms ×1.4 | 428 ms ×1.6 | ×2.3 |
| Objective-C | Apple clang -O2 -fobjc-arc | 88 ms ×1.1 | 120 ms ×1.0 | 146 ms ×1.4 | 345 ms ×1.3 | ×2.7 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | n/a | n/a | n/a | 403 ms ×1.5 | ×2.8 |
| JavaScript | Deno | 109 ms ×1.4 | 161 ms ×1.4 | 152 ms ×1.4 | 417 ms ×1.5 | ×3.1 |
| TypeScript | Deno | 110 ms ×1.4 | 163 ms ×1.4 | 163 ms ×1.5 | 418 ms ×1.5 | ×3.1 |
| Swift | swiftc -O | 79 ms ×1.0 | 134 ms ×1.1 | 141 ms ×1.3 | 438 ms ×1.6 | ×3.2 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | n/a | n/a | n/a | 604 ms ×2.2 | ×3.4 |
| JavaScript | Node.js | 148 ms ×1.9 | 209 ms ×1.8 | 216 ms ×2.0 | 433 ms ×1.6 | ×3.6 |
| Common Lisp | SBCL executable image | 97 ms ×1.2 | 140 ms ×1.2 | 160 ms ×1.5 | 654 ms ×2.4 | ×3.7 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | n/a | n/a | n/a | 567 ms ×2.1 | ×4.0 |
| Haskell | GHC -O2 | 106 ms ×1.3 | 126 ms ×1.1 | 160 ms ×1.5 | 388 ms ×1.4 | ×4.1 |
| Common Lisp | SBCL --script | 118 ms ×1.5 | 153 ms ×1.3 | 224 ms ×2.1 | 702 ms ×2.6 | ×4.1 |
| TypeScript | Node.js (type stripping) | 195 ms ×2.5 | 249 ms ×2.1 | 259 ms ×2.4 | 462 ms ×1.7 | ×4.2 |
| PHP | PHP + OPcache tracing JIT | 128 ms ×1.6 | 132 ms ×1.1 | 171 ms ×1.6 | 361 ms ×1.3 | ×4.3 |
| Java | OpenJDK HotSpot | 734 ms ×9.3 | 463 ms ×4.0 | 1.05 s ×9.9 | 633 ms ×2.3 | ×4.4 |
| Kotlin | Kotlin/JVM (HotSpot) | 495 ms ×6.3 | 498 ms ×4.3 | 1.06 s ×10.0 | 642 ms ×2.3 | ×4.9 |
| PHP | PHP (Zend VM, no JIT) | 126 ms ×1.6 | 128 ms ×1.1 | 165 ms ×1.6 | 351 ms ×1.3 | ×5.3 |
| Python | CPython | 284 ms ×3.6 | 653 ms ×5.6 | 354 ms ×3.3 | 1.16 s ×4.3 | ×10 |
| Perl | perl | n/a | n/a | n/a | 604 ms ×2.2 | ×10 |
| Lua | Lua (PUC-Rio) | n/a | n/a | n/a | n/a | ×15 |
| R | Rscript | 426 ms ×5.4 | 1.23 s ×11 | 764 ms ×7.2 | 18.8 s ×69 | ×21 |
| C | GTK 4 (third-party, 1 package) | 280 ms ×3.5 | 262 ms ×2.2 | 411 ms ×3.9 | — | — |
| C | libcurl (third-party, 1 package) | — | — | 188 ms ×1.8 | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | 300 ms ×1.1 | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — |
| C | libvips (third-party, 1 package) | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | 327 ms ×1.2 | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | 181 ms ×1.7 | — | — |
| C++ | Qt Widgets (third-party, 1 package) | 207 ms ×2.6 | 207 ms ×1.8 | 275 ms ×2.6 | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | 330 ms ×1.2 | — |
| C++ | wxWidgets (third-party, 1 package) | 139 ms ×1.8 | 159 ms ×1.4 | 241 ms ×2.3 | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 55 packages) | — | — | — | 318 ms ×1.2 | — |
| Rust | eframe/egui (third-party, 179 packages) | 156 ms ×2.0 | 165 ms ×1.4 | 212 ms ×2.0 | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 70 packages) | — | — | 193 ms ×1.8 | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — |
| Rust | actix-web (third-party, 105 packages) | — | — | — | 274 ms ×1.0 | — |
| Rust | iced (third-party, 158 packages) | 174 ms ×2.2 | 2.03 s ×17 | 285 ms ×2.7 | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | 492 ms ×1.8 | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 26 packages) | 348 ms ×4.4 | 372 ms ×3.2 | 366 ms ×3.5 | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | 430 ms ×1.6 | — |
| Swift | SwiftUI, swiftc -O | 136 ms ×1.7 | 669 ms ×5.7 | 299 ms ×2.8 | — | — |
| Swift | Vapor (third-party, 29 packages) | — | — | — | n/a | — |
| Swift | Alamofire for customer A + the std row's AppKit GUI (third-party, 1 package) | — | — | 106 ms ×1.0 | — | — |
| Swift | Hummingbird (third-party, 24 packages) | — | — | — | 486 ms ×1.8 | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 294 ms ×3.7 | 274 ms ×2.4 | 385 ms ×3.6 | — | — |
| C# | .NET MAUI 11 (Mac Catalyst), .NET 11 (CoreCLR JIT) (first-party, 6 packages) | 258 ms ×3.3 | 8.44 s ×72 | 693 ms ×6.5 | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | 395 ms ×5.0 | 486 ms ×4.2 | 571 ms ×5.4 | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 409 ms ×5.2 | 496 ms ×4.3 | 574 ms ×5.4 | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | 441 ms ×5.6 | 569 ms ×4.9 | 1.07 s ×10 | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | 1.07 s ×10 | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | 1.54 s ×5.6 | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 804 ms ×10 | 894 ms ×7.7 | 1.19 s ×11 | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | 1.17 s ×4.3 | — |
| Java | SWT (third-party, 1 package) | 452 ms ×5.7 | 499 ms ×4.3 | 1.03 s ×9.7 | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 457 ms ×5.8 | 581 ms ×5.0 | 1.10 s ×10 | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | 1.08 s ×10 | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | 1.62 s ×5.9 | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 620 ms ×7.8 | 716 ms ×6.1 | 1.34 s ×13 | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | 1.12 s ×4.1 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 505 ms ×1.8 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 771 ms ×2.8 | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | 479 ms ×1.7 | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | 234 ms ×2.2 | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | 196 ms ×1.8 | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | 167 ms ×1.6 | — | — |
| JavaScript | Electron (third-party, 13 packages) | 290 ms ×3.7 | 1.09 s ×9.3 | 358 ms ×3.4 | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 439 ms ×1.6 | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 473 ms ×1.7 | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | 414 ms ×1.5 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 526 ms ×1.9 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 780 ms ×2.8 | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | 487 ms ×1.8 | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | 270 ms ×2.5 | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | 199 ms ×1.9 | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | 172 ms ×1.6 | — | — |
| TypeScript | Electron (third-party, 13 packages) | 310 ms ×3.9 | 1.11 s ×9.5 | 379 ms ×3.6 | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 525 ms ×1.9 | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 486 ms ×1.8 | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | 433 ms ×1.6 | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | 725 ms ×2.6 | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | 182 ms ×1.7 | — | — |
| Common Lisp | McCLIM (third-party, 45 packages) | 231 ms ×2.9 | 516 ms ×4.4 | 480 ms ×4.5 | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | — | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 123 packages) | — | — | — | 435 ms ×1.6 | — |
| Haskell | http-client (third-party, 22 packages) | — | — | 167 ms ×1.6 | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | 319 ms ×4.0 | 307 ms ×2.6 | 470 ms ×4.4 | — | — |
| Python | CPython + ctypes (OS GUI API) | 139 ms ×1.8 | 143 ms ×1.2 | 192 ms ×1.8 | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | 2.22 s ×8.1 | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | 1.94 s ×7.1 | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | 2.68 s ×9.8 | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | 371 ms ×3.5 | — | — |
| Python | PySide6 (third-party, 2 packages) | 275 ms ×3.5 | 306 ms ×2.6 | 427 ms ×4.0 | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | 12.8 s ×47 | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | 184 ms ×1.7 | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | 4.89 s ×18 | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | 2.85 s ×10 | — |
| Perl | Prima (third-party, 1 package) | 559 ms ×7.1 | 221 ms ×1.9 | 302 ms ×2.9 | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | 716 ms ×6.8 | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | 2.67 s ×9.8 | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | 586 ms ×2.1 | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | 6.75 s ×25 | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | 992 ms ×9.4 | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — |

| Language | Variant | photo-edit | orders-api | invoice | log-analyzer | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| C | Clang -O2 | 127 ms ×1.3 | 171 ms ×1.1 | 123 ms ×1.0 | 167 ms ×1.0 | ×1.3 |
| Fortran | GNU Fortran -O2 | 112 ms ×1.2 | 169 ms ×1.1 | 233 ms ×1.9 | 483 ms ×2.9 | ×1.6 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 139 ms ×1.5 | 190 ms ×1.3 | 317 ms ×2.6 | 245 ms ×1.5 | ×1.6 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 147 ms ×1.5 | 186 ms ×1.2 | 306 ms ×2.5 | 233 ms ×1.4 | ×1.6 |
| C++ | clang++ -O2 | 136 ms ×1.4 | 185 ms ×1.2 | 319 ms ×2.6 | 7.92 s ×47 | ×1.9 |
| Go | Go (gc) go build | n/a | 193 ms ×1.3 | 265 ms ×2.2 | 1.35 s ×8.1 | ×2.1 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | n/a | 196 ms ×1.3 | 266 ms ×2.2 | 1.35 s ×8.1 | ×2.1 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | n/a | 219 ms ×1.5 | 1.06 s ×8.7 | 697 ms ×4.2 | ×2.1 |
| TypeScript | Bun | 149 ms ×1.6 | 233 ms ×1.5 | 592 ms ×4.8 | 496 ms ×3.0 | ×2.3 |
| JavaScript | Bun | 142 ms ×1.5 | 226 ms ×1.5 | 628 ms ×5.1 | 496 ms ×3.0 | ×2.3 |
| Objective-C | Apple clang -O2 -fobjc-arc | 96 ms ×1.0 | 207 ms ×1.4 | 507 ms ×4.1 | 3.81 s ×23 | ×2.7 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | n/a | 223 ms ×1.5 | 1.13 s ×9.2 | 1.08 s ×6.5 | ×2.8 |
| JavaScript | Deno | 158 ms ×1.7 | 243 ms ×1.6 | 814 ms ×6.6 | 643 ms ×3.8 | ×3.1 |
| TypeScript | Deno | 162 ms ×1.7 | 236 ms ×1.6 | 804 ms ×6.6 | 646 ms ×3.9 | ×3.1 |
| Swift | swiftc -O | 106 ms ×1.1 | 227 ms ×1.5 | 763 ms ×6.2 | 6.49 s ×39 | ×3.2 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | n/a | 359 ms ×2.4 | 1.22 s ×10.0 | 1.02 s ×6.1 | ×3.4 |
| JavaScript | Node.js | 190 ms ×2.0 | 258 ms ×1.7 | 851 ms ×6.9 | 693 ms ×4.1 | ×3.6 |
| Common Lisp | SBCL executable image | 147 ms ×1.5 | 339 ms ×2.2 | 1.02 s ×8.4 | 1.72 s ×10 | ×3.7 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | n/a | 331 ms ×2.2 | 1.39 s ×11 | 1.26 s ×7.5 | ×4.0 |
| Haskell | GHC -O2 | 136 ms ×1.4 | 191 ms ×1.3 | 1.31 s ×11 | 2.07 s ×12 | ×4.1 |
| Common Lisp | SBCL --script | 185 ms ×1.9 | 403 ms ×2.7 | 1.09 s ×8.9 | 1.74 s ×10 | ×4.1 |
| TypeScript | Node.js (type stripping) | 231 ms ×2.4 | 291 ms ×1.9 | 801 ms ×6.5 | 721 ms ×4.3 | ×4.2 |
| PHP | PHP + OPcache tracing JIT | 268 ms ×2.8 | 211 ms ×1.4 | 705 ms ×5.7 | 701 ms ×4.2 | ×4.3 |
| Java | OpenJDK HotSpot | 808 ms ×8.4 | 401 ms ×2.7 | 623 ms ×5.1 | 1.13 s ×6.7 | ×4.4 |
| Kotlin | Kotlin/JVM (HotSpot) | 820 ms ×8.6 | 426 ms ×2.8 | 718 ms ×5.9 | 1.21 s ×7.3 | ×4.9 |
| PHP | PHP (Zend VM, no JIT) | 493 ms ×5.1 | 205 ms ×1.4 | 863 ms ×7.0 | 775 ms ×4.6 | ×5.3 |
| Python | CPython | 1.21 s ×13 | 625 ms ×4.1 | 1.29 s ×11 | 1.49 s ×8.9 | ×10 |
| Perl | perl | n/a | 220 ms ×1.5 | 1.98 s ×16 | 1.69 s ×10 | ×10 |
| Lua | Lua (PUC-Rio) | n/a | n/a | 2.36 s ×19 | 1.49 s ×8.9 | ×15 |
| R | Rscript | 1.25 s ×13 | 9.42 s ×62 | 2.71 s ×22 | 4.88 s ×29 | ×21 |
| C | GTK 4 (third-party, 1 package) | 221 ms ×2.3 | — | — | — | — |
| C | libcurl (third-party, 1 package) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | 177 ms ×1.2 | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | 196 ms ×1.2 | — |
| C | libvips (third-party, 1 package) | 298 ms ×3.1 | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | 290 ms ×2.4 | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | 183 ms ×1.2 | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 1 package) | 191 ms ×2.0 | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | 133 ms ×1.4 | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | 170 ms ×1.1 | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | 163 ms ×1.7 | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | 410 ms ×3.3 | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | 1.31 s ×7.8 | — |
| Rust | axum + tokio (third-party, 55 packages) | — | 183 ms ×1.2 | — | — | — |
| Rust | eframe/egui (third-party, 179 packages) | 178 ms ×1.9 | — | — | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 70 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | 142 ms ×1.5 | — | — | — | — |
| Rust | actix-web (third-party, 105 packages) | — | 151 ms ×1.0 | — | — | — |
| Rust | iced (third-party, 158 packages) | 176 ms ×1.8 | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | 214 ms ×1.4 | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | 692 ms ×5.6 | — | — |
| Go | Fyne (third-party, 26 packages) | 317 ms ×3.3 | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | 183 ms ×1.2 | — | — | — |
| Swift | SwiftUI, swiftc -O | 160 ms ×1.7 | — | — | — | — |
| Swift | Vapor (third-party, 29 packages) | — | 293 ms ×1.9 | — | — | — |
| Swift | Alamofire for customer A + the std row's AppKit GUI (third-party, 1 package) | — | — | — | — | — |
| Swift | Hummingbird (third-party, 24 packages) | — | 249 ms ×1.6 | — | — | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | 1.25 s ×10 | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 229 ms ×2.4 | — | — | — | — |
| C# | .NET MAUI 11 (Mac Catalyst), .NET 11 (CoreCLR JIT) (first-party, 6 packages) | 330 ms ×3.5 | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | 1.20 s ×9.7 | — | — |
| C# | Avalonia (third-party, 25 packages) | 438 ms ×4.6 | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | n/a | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | 1.39 s ×11 | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 495 ms ×5.2 | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | n/a | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | 435 ms ×4.5 | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | 860 ms ×7.0 | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | 1.29 s ×8.6 | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 815 ms ×8.5 | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 834 ms ×8.7 | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | 1.03 s ×6.8 | — | — | — |
| Java | SWT (third-party, 1 package) | 558 ms ×5.8 | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 462 ms ×4.8 | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | 880 ms ×7.2 | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | 1.39 s ×9.2 | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 680 ms ×7.1 | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 851 ms ×8.9 | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | 781 ms ×5.2 | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | 312 ms ×2.1 | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | 561 ms ×3.7 | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | 280 ms ×1.9 | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | 1.45 s ×12 | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | 1.42 s ×12 | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | 1.41 s ×11 | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | 359 ms ×3.8 | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | 215 ms ×2.2 | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | 179 ms ×1.9 | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | 163 ms ×1.7 | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | 269 ms ×1.8 | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | 269 ms ×1.8 | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | 236 ms ×1.6 | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | 334 ms ×2.2 | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | 564 ms ×3.7 | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | 286 ms ×1.9 | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | 1.57 s ×13 | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | 1.41 s ×12 | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | 1.40 s ×11 | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | 391 ms ×4.1 | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | 248 ms ×2.6 | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | 178 ms ×1.9 | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | 164 ms ×1.7 | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | 302 ms ×2.0 | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | 280 ms ×1.9 | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | 238 ms ×1.6 | — | — | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | 7.82 s ×64 | 2.41 s ×14 | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | 415 ms ×2.7 | — | — | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | — | — | — |
| Common Lisp | McCLIM (third-party, 45 packages) | 759 ms ×7.9 | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | 225 ms ×2.4 | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | — | — | 1.96 s ×16 | 24.5 s ×147 | — |
| Haskell | servant-server + Warp + lucid (third-party, 123 packages) | — | 227 ms ×1.5 | — | — | — |
| Haskell | http-client (third-party, 22 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | 269 ms ×2.8 | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | 1.02 s ×11 | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | 1.23 s ×8.1 | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | 901 ms ×6.0 | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | 914 ms ×6.1 | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | 1.15 s ×12 | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | 2.58 s ×21 | 3.81 s ×23 | — |
| Python | Pillow (third-party, 1 package) | 1.25 s ×13 | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | 7.00 s ×46 | — | — | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | 1.99 s ×16 | — | — |
| PHP | Symfony (third-party, 25 packages) | — | 2.55 s ×17 | — | — | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | 2.26 s ×18 | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | 1.57 s ×10 | — | — | — |
| Perl | Prima (third-party, 1 package) | 2.74 s ×29 | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | 1.45 s ×9.6 | — | — | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | 3.14 s ×26 | 1.35 s ×8.1 | — |
| Lua | Pegasus (third-party, 6 packages) | — | 231 ms ×1.5 | — | — | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | 2.98 s ×24 | 2.73 s ×16 | — |
| R | plumber (third-party, 20 packages) | — | 3.48 s ×23 | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | 1.10 s ×11 | — | — | — | — |

| Language | Variant | spreadsheet | chat-server | backup-sync | sensor-decode | geo-mean × (all tasks) |
|---|---|---:|---:|---:|---:|---:|
| C | Clang -O2 | 104 ms ×1.0 | 236 ms ×1.8 | 440 ms ×1.5 | 145 ms ×1.0 | ×1.3 |
| Fortran | GNU Fortran -O2 | 166 ms ×1.6 | 253 ms ×2.0 | 575 ms ×2.0 | 179 ms ×1.2 | ×1.6 |
| Rust | rustc -C opt-level=3 (= cargo --release) | 137 ms ×1.3 | 1.99 s ×15 | 438 ms ×1.5 | 153 ms ×1.1 | ×1.6 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 135 ms ×1.3 | 1.90 s ×15 | 450 ms ×1.5 | 152 ms ×1.1 | ×1.6 |
| C++ | clang++ -O2 | 174 ms ×1.7 | 128 ms ×1.0 | 607 ms ×2.1 | 157 ms ×1.1 | ×1.9 |
| Go | Go (gc) go build | 265 ms ×2.5 | 207 ms ×1.6 | 294 ms ×1.0 | 191 ms ×1.3 | ×2.1 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 267 ms ×2.6 | 197 ms ×1.5 | 290 ms ×1.0 | 191 ms ×1.3 | ×2.1 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 365 ms ×3.5 | 200 ms ×1.6 | 361 ms ×1.2 | 212 ms ×1.5 | ×2.1 |
| TypeScript | Bun | 377 ms ×3.6 | 644 ms ×5.0 | 304 ms ×1.0 | 230 ms ×1.6 | ×2.3 |
| JavaScript | Bun | 381 ms ×3.7 | 665 ms ×5.2 | 304 ms ×1.0 | 230 ms ×1.6 | ×2.3 |
| Objective-C | Apple clang -O2 -fobjc-arc | 129 ms ×1.2 | 1.50 s ×12 | 816 ms ×2.8 | 153 ms ×1.1 | ×2.7 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 424 ms ×4.1 | 216 ms ×1.7 | 356 ms ×1.2 | 234 ms ×1.6 | ×2.8 |
| JavaScript | Deno | 442 ms ×4.3 | 327 ms ×2.5 | 514 ms ×1.8 | 280 ms ×1.9 | ×3.1 |
| TypeScript | Deno | 440 ms ×4.2 | 393 ms ×3.1 | 517 ms ×1.8 | 280 ms ×1.9 | ×3.1 |
| Swift | swiftc -O | 294 ms ×2.8 | 1.73 s ×13 | 776 ms ×2.7 | 381 ms ×2.6 | ×3.2 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 693 ms ×6.7 | 245 ms ×1.9 | 381 ms ×1.3 | 205 ms ×1.4 | ×3.4 |
| JavaScript | Node.js | 472 ms ×4.5 | 267 ms ×2.1 | 363 ms ×1.3 | 321 ms ×2.2 | ×3.6 |
| Common Lisp | SBCL executable image | 720 ms ×6.9 | 360 ms ×2.8 | 892 ms ×3.1 | 306 ms ×2.1 | ×3.7 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 795 ms ×7.7 | 218 ms ×1.7 | 380 ms ×1.3 | 283 ms ×2.0 | ×4.0 |
| Haskell | GHC -O2 | 1.46 s ×14 | 246 ms ×1.9 | 1.29 s ×4.4 | 317 ms ×2.2 | ×4.1 |
| Common Lisp | SBCL --script | 763 ms ×7.3 | 356 ms ×2.8 | 927 ms ×3.2 | 338 ms ×2.3 | ×4.1 |
| TypeScript | Node.js (type stripping) | 499 ms ×4.8 | 301 ms ×2.3 | 395 ms ×1.4 | 363 ms ×2.5 | ×4.2 |
| PHP | PHP + OPcache tracing JIT | 932 ms ×9.0 | 230 ms ×1.8 | 530 ms ×1.8 | 1.66 s ×12 | ×4.3 |
| Java | OpenJDK HotSpot | 610 ms ×5.9 | 614 ms ×4.8 | 460 ms ×1.6 | 276 ms ×1.9 | ×4.4 |
| Kotlin | Kotlin/JVM (HotSpot) | 650 ms ×6.3 | 617 ms ×4.8 | 541 ms ×1.9 | 291 ms ×2.0 | ×4.9 |
| PHP | PHP (Zend VM, no JIT) | 1.19 s ×11 | 180 ms ×1.4 | 532 ms ×1.8 | 4.25 s ×29 | ×5.3 |
| Python | CPython | 2.36 s ×23 | 3.38 s ×26 | 383 ms ×1.3 | 12.8 s ×89 | ×10 |
| Perl | perl | 3.81 s ×37 | 261 ms ×2.0 | 518 ms ×1.8 | 22.6 s ×157 | ×10 |
| Lua | Lua (PUC-Rio) | 1.86 s ×18 | n/a | n/a | 5.39 s ×37 | ×15 |
| R | Rscript | 10.1 s ×98 | 768 ms ×6.0 | 656 ms ×2.3 | 4.24 s ×29 | ×21 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — |
| C | libcurl (third-party, 1 package) | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — |
| C | libvips (third-party, 1 package) | — | — | — | — | — |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 1 package) | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — |
| Rust | axum + tokio (third-party, 55 packages) | — | — | — | — | — |
| Rust | eframe/egui (third-party, 179 packages) | — | — | — | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 70 packages) | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — |
| Rust | actix-web (third-party, 105 packages) | — | — | — | — | — |
| Rust | iced (third-party, 158 packages) | — | — | — | — | — |
| Go | Gin (third-party, 19 packages) | — | — | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — |
| Go | Fyne (third-party, 26 packages) | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | — | — |
| Swift | SwiftUI, swiftc -O | — | — | — | — | — |
| Swift | Vapor (third-party, 29 packages) | — | — | — | — | — |
| Swift | Alamofire for customer A + the std row's AppKit GUI (third-party, 1 package) | — | — | — | — | — |
| Swift | Hummingbird (third-party, 24 packages) | — | — | — | — | — |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | — | — | — | — | — |
| C# | .NET MAUI 11 (Mac Catalyst), .NET 11 (CoreCLR JIT) (first-party, 6 packages) | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | — | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | — | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | — | — | — |
| Common Lisp | McCLIM (third-party, 45 packages) | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | — | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 123 packages) | — | — | — | — | — |
| Haskell | http-client (third-party, 22 packages) | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | — | — | — | — | — |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — |
| PHP | Laravel (third-party, 75 packages) | — | — | — | — | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | — | — |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | — | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | — | — |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | — | — |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — |

### `hello` — Hello, World! (start-up)

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 1.2 ms | 0.8 ms | 1.3 MB | — | — | 59 ms | 33 KB |
| Lua | Lua (PUC-Rio) | 1.4 ms | 1.1 ms | 1.6 MB | — | — | — | 98 B |
| Perl | perl | 3.0 ms | 2.6 ms | 4.2 MB | — | — | — | 136 B |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 3.7 ms | 2.7 ms | 1.4 MB | — | — | 1.30 s | 295 KB |
| Swift | swiftc -O | 3.8 ms | 3.0 ms | 1.6 MB | — | — | 220 ms | 49 KB |
| C++ | clang++ -O2 | 4.0 ms | 2.8 ms | 1.3 MB | — | — | 409 ms | 35 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 4.0 ms | 2.9 ms | 1.5 MB | — | — | 354 ms | 426 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 4.3 ms | 3.5 ms | 5.5 MB | — | — | 262 ms | 49 KB |
| Fortran | GNU Fortran -O2 | 4.4 ms | 3.7 ms | 1.6 MB | — | — | 201 ms | 33 KB |
| TypeScript | Bun | 4.5 ms | 3.6 ms | 12.8 MB | — | — | — | 378 B |
| JavaScript | Bun | 4.5 ms | 3.7 ms | 12.7 MB | — | — | — | 226 B |
| Go | Go (gc) go build | 4.5 ms | 3.6 ms | 4.0 MB | — | — | 323 ms | 2.3 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 4.6 ms | 4.0 ms | 6.8 MB | — | — | 1.42 s | 1.2 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 4.7 ms | 4.0 ms | 6.8 MB | — | — | 1.22 s | 1.2 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 5.3 ms | 4.1 ms | 3.9 MB | — | — | 213 ms | 1.5 MB |
| JavaScript | Deno | 9.3 ms | 10.0 ms | 33.2 MB | 8 KB | 40 KB | — | 226 B |
| TypeScript | Deno | 10 ms | 10 ms | 33.3 MB | 8 KB | 40 KB | — | 378 B |
| Common Lisp | SBCL executable image | 12 ms | 10 ms | 40.5 MB | — | — | 130 ms | 36.1 MB |
| Common Lisp | SBCL --script | 12 ms | 11 ms | 40.8 MB | — | — | — | 566 B |
| Python | CPython | 13 ms | 11 ms | 13.1 MB | — | — | — | 96 B |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 17 ms | 16 ms | 42.5 MB | — | — | 1.20 s | 76 KB |
| Java | OpenJDK HotSpot | 18 ms | 20 ms | 39.8 MB | — | 32 KB | 218 ms | 417 B |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 20 ms | 19 ms | 42.5 MB | — | — | 335 ms | 76 KB |
| Haskell | GHC -O2 | 23 ms | 7.3 ms | 10.9 MB | — | — | 738 ms | 12.8 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 26 ms | 34 ms | 42.6 MB | — | 32 KB | 1.86 s | 5.7 MB |
| PHP | PHP + OPcache tracing JIT | 38 ms | 35 ms | 28.4 MB | — | — | — | 125 B |
| PHP | PHP (Zend VM, no JIT) | 38 ms | 36 ms | 24.9 MB | — | — | — | 125 B |
| JavaScript | Node.js | 42 ms | 41 ms | 40.4 MB | — | — | — | 226 B |
| TypeScript | Node.js (type stripping) | 69 ms | 75 ms | 64.3 MB | — | — | — | 378 B |
| R | Rscript | 80 ms | 73 ms | 71.0 MB | — | 4 KB | — | 181 B |

### `primes` — Prime sieve

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 34 ms | 33 ms | 20.4 MB | — | — | 54 ms | 33 KB |
| Fortran | GNU Fortran -O2 | 40 ms | 39 ms | 20.8 MB | — | — | 110 ms | 34 KB |
| C++ | clang++ -O2 | 41 ms | 40 ms | 20.4 MB | — | — | 328 ms | 35 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 41 ms | 41 ms | 23.6 MB | — | — | 79 ms | 1.5 MB |
| Go | Go (gc) go build | 42 ms | 41 ms | 23.5 MB | — | — | 89 ms | 2.3 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 42 ms | 41 ms | 20.6 MB | — | — | 275 ms | 446 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 42 ms | 41 ms | 24.6 MB | — | — | 210 ms | 50 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 43 ms | 42 ms | 20.5 MB | — | — | 1.35 s | 296 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 48 ms | 47 ms | 25.9 MB | — | — | 957 ms | 1.2 MB |
| Common Lisp | SBCL executable image | 52 ms | 51 ms | 59.5 MB | — | — | 139 ms | 36.1 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 55 ms | 54 ms | 25.9 MB | — | — | 958 ms | 1.2 MB |
| JavaScript | Bun | 57 ms | 62 ms | 42.2 MB | — | — | — | 974 B |
| TypeScript | Bun | 59 ms | 62 ms | 42.2 MB | — | — | — | 1 KB |
| Common Lisp | SBCL --script | 60 ms | 58 ms | 61.7 MB | — | — | — | 2 KB |
| Java | OpenJDK HotSpot | 64 ms | 76 ms | 61.9 MB | — | 32 KB | 191 ms | 1 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 67 ms | 65 ms | 57.7 MB | — | — | 210 ms | 76 KB |
| TypeScript | Deno | 68 ms | 72 ms | 67.3 MB | 8 KB | 8 KB | — | 1 KB |
| JavaScript | Deno | 70 ms | 75 ms | 68.0 MB | 20 KB | 20 KB | — | 974 B |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 73 ms | 72 ms | 60.6 MB | — | — | 281 ms | 76 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 76 ms | 91 ms | 63.0 MB | — | 32 KB | 1.96 s | 5.7 MB |
| Swift | swiftc -O | 78 ms | 77 ms | 20.7 MB | — | — | 303 ms | 54 KB |
| Haskell | GHC -O2 | 93 ms | 83 ms | 14.1 MB | — | — | 334 ms | 12.8 MB |
| JavaScript | Node.js | 100 ms | 102 ms | 65.8 MB | — | — | — | 974 B |
| TypeScript | Node.js (type stripping) | 128 ms | 137 ms | 89.8 MB | — | — | — | 1 KB |
| Python | CPython | 209 ms | 208 ms | 64.4 MB | — | — | — | 894 B |
| PHP | PHP + OPcache tracing JIT | 224 ms | 221 ms | 47.9 MB | — | — | — | 1 KB |
| R | Rscript | 306 ms | 296 ms | 292.7 MB | — | 4 KB | — | 893 B |
| Lua | Lua (PUC-Rio) | 390 ms | 387 ms | 173.3 MB | — | — | — | 968 B |
| PHP | PHP (Zend VM, no JIT) | 397 ms | 394 ms | 44.2 MB | — | — | — | 1 KB |
| Perl | perl | 1.25 s | 1.25 s | 23.3 MB | — | — | — | 1 KB |

### `matmul` — Matrix multiply

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 7.6 ms | 7.1 ms | 3.4 MB | — | — | 50 ms | 33 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 8.5 ms | 8.0 ms | 3.6 MB | — | — | 1.45 s | 312 KB |
| C++ | clang++ -O2 | 8.6 ms | 8.0 ms | 3.4 MB | — | — | 254 ms | 34 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 9.0 ms | 8.4 ms | 7.6 MB | — | — | 200 ms | 50 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 9.0 ms | 8.5 ms | 3.7 MB | — | — | 156 ms | 465 KB |
| Fortran | GNU Fortran -O2 | 12 ms | 11 ms | 3.8 MB | — | — | 102 ms | 34 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 12 ms | 12 ms | 6.1 MB | — | — | 68 ms | 1.5 MB |
| Go | Go (gc) go build | 12 ms | 12 ms | 6.0 MB | — | — | 80 ms | 2.3 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 12 ms | 12 ms | 8.9 MB | — | — | 960 ms | 1.2 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 25 ms | 24 ms | 8.9 MB | — | — | 928 ms | 1.2 MB |
| TypeScript | Bun | 30 ms | 33 ms | 25.0 MB | — | — | — | 2 KB |
| JavaScript | Bun | 31 ms | 37 ms | 26.4 MB | — | — | — | 1 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 33 ms | 32 ms | 42.5 MB | — | — | 266 ms | 77 KB |
| Haskell | GHC -O2 | 34 ms | 27 ms | 18.5 MB | — | — | 355 ms | 13.5 MB |
| Common Lisp | SBCL executable image | 38 ms | 37 ms | 42.4 MB | — | — | 134 ms | 35.9 MB |
| TypeScript | Deno | 41 ms | 47 ms | 52.7 MB | 20 KB | 20 KB | — | 2 KB |
| JavaScript | Deno | 41 ms | 47 ms | 51.1 MB | 8 KB | 8 KB | — | 1 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 42 ms | 41 ms | 42.5 MB | — | — | 158 ms | 76 KB |
| Common Lisp | SBCL --script | 47 ms | 45 ms | 47.1 MB | — | — | — | 2 KB |
| Swift | swiftc -O | 47 ms | 47 ms | 7.7 MB | — | — | 474 ms | 55 KB |
| Java | OpenJDK HotSpot | 51 ms | 83 ms | 48.1 MB | — | 32 KB | 198 ms | 2 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 61 ms | 97 ms | 55.2 MB | — | 32 KB | 2.06 s | 5.7 MB |
| PHP | PHP + OPcache tracing JIT | 69 ms | 67 ms | 39.7 MB | — | — | — | 1 KB |
| JavaScript | Node.js | 76 ms | 79 ms | 49.0 MB | — | — | — | 1 KB |
| TypeScript | Node.js (type stripping) | 104 ms | 115 ms | 74.2 MB | — | — | — | 2 KB |
| PHP | PHP (Zend VM, no JIT) | 217 ms | 215 ms | 35.8 MB | — | — | — | 1 KB |
| Lua | Lua (PUC-Rio) | 218 ms | 218 ms | 6.4 MB | — | — | — | 1 KB |
| R | Rscript | 244 ms | 236 ms | 151.7 MB | — | 4 KB | — | 1 KB |
| Python | CPython | 379 ms | 378 ms | 21.4 MB | — | — | — | 1 KB |
| Perl | perl | 691 ms | 691 ms | 13.3 MB | — | — | — | 1 KB |

### `sort` — Sort integers

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 29 ms | 28 ms | 16.7 MB | — | — | 1.39 s | 296 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 29 ms | 28 ms | 16.9 MB | — | — | 186 ms | 447 KB |
| C++ | clang++ -O2 | 38 ms | 37 ms | 9.0 MB | — | — | 320 ms | 36 KB |
| Fortran | GNU Fortran -O2 | 110 ms | 109 ms | 9.4 MB | — | — | 103 ms | 34 KB |
| Go | Go (gc) go build | 123 ms | 122 ms | 19.8 MB | — | — | 77 ms | 2.3 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 123 ms | 123 ms | 19.8 MB | — | — | 63 ms | 1.5 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 126 ms | 125 ms | 55.2 MB | — | — | 152 ms | 76 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 134 ms | 133 ms | 22.8 MB | — | — | 940 ms | 1.2 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 134 ms | 133 ms | 22.8 MB | — | — | 959 ms | 1.2 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 135 ms | 134 ms | 58.4 MB | — | — | 229 ms | 76 KB |
| C | Clang -O2 | 146 ms | 145 ms | 9.0 MB | — | — | 52 ms | 33 KB |
| Swift | swiftc -O | 178 ms | 177 ms | 41.0 MB | — | — | 384 ms | 55 KB |
| R | Rscript | 296 ms | 288 ms | 164.2 MB | — | 4 KB | — | 1 KB |
| Java | OpenJDK HotSpot | 350 ms | 467 ms | 111.1 MB | — | 32 KB | 198 ms | 2 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 369 ms | 497 ms | 115.3 MB | — | 32 KB | 2.00 s | 5.7 MB |
| PHP | PHP + OPcache tracing JIT | 404 ms | 401 ms | 141.8 MB | — | — | — | 892 B |
| PHP | PHP (Zend VM, no JIT) | 413 ms | 411 ms | 138.0 MB | — | — | — | 892 B |
| TypeScript | Bun | 457 ms | 462 ms | 82.4 MB | — | — | — | 1 KB |
| JavaScript | Bun | 461 ms | 467 ms | 82.3 MB | — | — | — | 1 KB |
| Lua | Lua (PUC-Rio) | 581 ms | 580 ms | 37.2 MB | — | — | — | 867 B |
| TypeScript | Deno | 583 ms | 600 ms | 212.8 MB | 20 KB | 20 KB | — | 1 KB |
| JavaScript | Deno | 586 ms | 605 ms | 212.5 MB | 20 KB | 20 KB | — | 1 KB |
| Perl | perl | 589 ms | 587 ms | 100.8 MB | — | — | — | 917 B |
| JavaScript | Node.js | 692 ms | 710 ms | 219.2 MB | — | — | — | 1 KB |
| TypeScript | Node.js (type stripping) | 720 ms | 748 ms | 251.0 MB | — | — | — | 1 KB |
| Python | CPython | 828 ms | 826 ms | 103.4 MB | — | — | — | 650 B |
| Objective-C | Apple clang -O2 -fobjc-arc | 1.03 s | 1.03 s | 101.3 MB | — | — | 203 ms | 50 KB |
| Common Lisp | SBCL --script | 1.28 s | 1.28 s | 74.3 MB | — | — | — | 2 KB |
| Common Lisp | SBCL executable image | 1.30 s | 1.30 s | 71.7 MB | — | — | 133 ms | 35.9 MB |
| Haskell | GHC -O2 | 2.31 s | 2.31 s | 294.3 MB | — | — | 338 ms | 13.3 MB |

### `wordfreq` — Word frequency

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 76 ms | 75 ms | 35.5 MB | — | — | 58 ms | 33 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 92 ms | 92 ms | 34.4 MB | — | — | 1.52 s | 312 KB |
| Fortran | GNU Fortran -O2 | 94 ms | 93 ms | 35.1 MB | — | — | 138 ms | 34 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 94 ms | 93 ms | 34.5 MB | — | — | 221 ms | 467 KB |
| C++ | clang++ -O2 | 115 ms | 114 ms | 34.2 MB | — | — | 452 ms | 40 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 131 ms | 130 ms | 69.2 MB | — | — | 64 ms | 1.5 MB |
| Go | Go (gc) go build | 131 ms | 131 ms | 69.2 MB | — | — | 79 ms | 2.4 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 142 ms | 141 ms | 39.9 MB | — | — | 989 ms | 1.2 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 168 ms | 167 ms | 77.4 MB | — | — | 213 ms | 78 KB |
| Java | OpenJDK HotSpot | 221 ms | 269 ms | 162.9 MB | — | 32 KB | 230 ms | 3 KB |
| Swift | swiftc -O | 227 ms | 226 ms | 70.6 MB | — | — | 490 ms | 59 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 228 ms | 279 ms | 198.3 MB | — | 32 KB | 2.14 s | 5.7 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 240 ms | 239 ms | 90.2 MB | — | — | 168 ms | 77 KB |
| TypeScript | Bun | 260 ms | 272 ms | 347.5 MB | — | — | — | 2 KB |
| JavaScript | Bun | 264 ms | 273 ms | 197.9 MB | — | — | — | 2 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 277 ms | 276 ms | 52.0 MB | — | — | 963 ms | 1.2 MB |
| Common Lisp | SBCL executable image | 279 ms | 277 ms | 74.5 MB | — | — | 135 ms | 36.1 MB |
| Common Lisp | SBCL --script | 286 ms | 284 ms | 78.6 MB | — | — | — | 3 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 316 ms | 315 ms | 71.4 MB | — | — | 205 ms | 50 KB |
| PHP | PHP + OPcache tracing JIT | 338 ms | 335 ms | 31.0 MB | — | — | — | 1 KB |
| PHP | PHP (Zend VM, no JIT) | 362 ms | 359 ms | 27.1 MB | — | — | — | 1 KB |
| Lua | Lua (PUC-Rio) | 391 ms | 390 ms | 68.2 MB | — | — | — | 1 KB |
| JavaScript | Deno | 416 ms | 424 ms | 196.3 MB | 8 KB | 8 KB | — | 2 KB |
| TypeScript | Deno | 418 ms | 426 ms | 196.3 MB | 20 KB | 20 KB | — | 2 KB |
| JavaScript | Node.js | 443 ms | 448 ms | 146.4 MB | — | — | — | 2 KB |
| TypeScript | Node.js (type stripping) | 475 ms | 486 ms | 171.1 MB | — | — | — | 2 KB |
| Python | CPython | 594 ms | 591 ms | 324.6 MB | — | — | — | 825 B |
| Perl | perl | 731 ms | 730 ms | 6.4 MB | — | — | — | 996 B |
| Haskell | GHC -O2 | 995 ms | 990 ms | 79.7 MB | — | — | 367 ms | 20.6 MB |
| R | Rscript | 1.65 s | 1.64 s | 383.0 MB | — | 4 KB | — | 1 KB |

### `fileio` — Binary file copy + CRC-32

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Rust | rustc -C opt-level=3 (= cargo --release) | 67 ms | 64 ms | 1.6 MB | — | 32.0 MB | 148 ms | 448 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 69 ms | 67 ms | 5.9 MB | — | 32.0 MB | 200 ms | 50 KB |
| Swift | swiftc -O | 70 ms | 67 ms | 38.0 MB | — | 32.0 MB | 362 ms | 56 KB |
| C | Clang -O2 | 72 ms | 65 ms | 1.4 MB | 144 KB | 32.0 MB | 47 ms | 33 KB |
| Go | Go (gc) go build | 72 ms | 70 ms | 4.1 MB | — | 32.0 MB | 79 ms | 2.3 MB |
| Fortran | GNU Fortran -O2 | 73 ms | 70 ms | 2.1 MB | — | 32.0 MB | 99 ms | 34 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 74 ms | 71 ms | 4.1 MB | — | 32.0 MB | 65 ms | 1.5 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 74 ms | 71 ms | 6.9 MB | — | 32.0 MB | 978 ms | 1.3 MB |
| TypeScript | Bun | 77 ms | 75 ms | 22.6 MB | — | 32.0 MB | — | 2 KB |
| JavaScript | Bun | 78 ms | 81 ms | 26.0 MB | — | 32.0 MB | — | 2 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 80 ms | 65 ms | 1.5 MB | 244 KB | 32.0 MB | 1.38 s | 296 KB |
| C++ | clang++ -O2 | 88 ms | 85 ms | 1.5 MB | — | 32.0 MB | 347 ms | 38 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 90 ms | 73 ms | 7.0 MB | 228 KB | 32.0 MB | 969 ms | 1.3 MB |
| TypeScript | Deno | 91 ms | 94 ms | 52.9 MB | 8 KB | 32.0 MB | — | 2 KB |
| JavaScript | Deno | 92 ms | 96 ms | 53.0 MB | 20 KB | 32.0 MB | — | 2 KB |
| Common Lisp | SBCL executable image | 105 ms | 102 ms | 40.4 MB | — | 32.0 MB | 131 ms | 35.9 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 110 ms | 122 ms | 43.5 MB | — | 32.0 MB | 2.02 s | 5.7 MB |
| Java | OpenJDK HotSpot | 110 ms | 119 ms | 42.6 MB | 4 KB | 32.0 MB | 196 ms | 2 KB |
| Common Lisp | SBCL --script | 111 ms | 108 ms | 43.3 MB | — | 32.0 MB | — | 2 KB |
| JavaScript | Node.js | 115 ms | 116 ms | 46.3 MB | — | 32.0 MB | — | 2 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 116 ms | 110 ms | 42.5 MB | — | 32.0 MB | 155 ms | 76 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 122 ms | 119 ms | 43.3 MB | — | 32.0 MB | 173 ms | 77 KB |
| Haskell | GHC -O2 | 124 ms | 114 ms | 16.7 MB | — | 32.0 MB | 321 ms | 19.2 MB |
| TypeScript | Node.js (type stripping) | 143 ms | 150 ms | 71.1 MB | — | 32.0 MB | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 297 ms | 292 ms | 31.2 MB | — | 32.0 MB | — | 2 KB |
| PHP | PHP (Zend VM, no JIT) | 451 ms | 443 ms | 27.3 MB | 20 KB | 32.0 MB | — | 2 KB |
| Lua | Lua (PUC-Rio) | 459 ms | 454 ms | 38.3 MB | 12 KB | 32.0 MB | — | 2 KB |
| Python | CPython | 1.88 s | 1.88 s | 13.7 MB | — | 32.0 MB | — | 967 B |
| Perl | perl | 2.05 s | 2.04 s | 7.2 MB | 8 KB | 32.0 MB | — | 1 KB |
| R | Rscript | 18.5 s | 18.5 s | 89.5 MB | — | 29.0 MB | — | 2 KB |

### `image` — Image grayscale + blur

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 6.8 ms | 5.9 ms | 23.4 MB | — | 1.8 MB | 64 ms | 33 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 8.3 ms | 7.6 ms | 12.7 MB | — | 1.8 MB | 193 ms | 450 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 8.9 ms | 7.9 ms | 29.5 MB | — | 1.8 MB | 213 ms | 50 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 8.9 ms | 7.9 ms | 12.6 MB | 16 KB | 1.8 MB | 1.42 s | 312 KB |
| C++ | OpenCV (third-party, 3 packages) | 9.0 ms | 8.1 ms | 25.9 MB | — | 1.8 MB | 583 ms | 5.8 MB |
| Fortran | GNU Fortran -O2 | 9.2 ms | 8.5 ms | 24.0 MB | — | 1.8 MB | 135 ms | 34 KB |
| C++ | clang++ -O2 | 9.7 ms | 8.7 ms | 29.0 MB | 4 KB | 1.8 MB | 405 ms | 39 KB |
| Rust | image-rs (third-party, 7 packages) | 10 ms | 10 ms | 18.3 MB | — | 1.8 MB | 97 ms | 602 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 12 ms | 11 ms | 29.1 MB | — | 1.8 MB | 968 ms | 1.2 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 17 ms | 15 ms | 29.1 MB | 16 KB | 1.8 MB | 959 ms | 1.2 MB |
| Swift | swiftc -O | 18 ms | 17 ms | 51.7 MB | — | 1.8 MB | 558 ms | 77 KB |
| TypeScript | Bun | 22 ms | 32 ms | 42.8 MB | — | 1.8 MB | — | 3 KB |
| Common Lisp | SBCL executable image | 24 ms | 22 ms | 64.3 MB | — | 1.8 MB | 145 ms | 36.0 MB |
| Go | Go (gc) go build | 25 ms | 25 ms | 15.7 MB | — | 1.8 MB | 80 ms | 2.4 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 26 ms | 26 ms | 15.7 MB | — | 1.8 MB | 64 ms | 1.5 MB |
| JavaScript | Bun | 27 ms | 39 ms | 43.2 MB | 8 KB | 1.8 MB | — | 3 KB |
| Haskell | GHC -O2 | 34 ms | 22 ms | 49.6 MB | 4 KB | 1.8 MB | 455 ms | 19.2 MB |
| TypeScript | Deno | 35 ms | 40 ms | 69.3 MB | 8 KB | 1.9 MB | — | 3 KB |
| JavaScript | Deno | 35 ms | 40 ms | 69.1 MB | 8 KB | 1.9 MB | — | 3 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 37 ms | 35 ms | 67.6 MB | — | 1.8 MB | 188 ms | 78 KB |
| Common Lisp | SBCL --script | 38 ms | 36 ms | 73.3 MB | — | 1.8 MB | — | 4 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 40 ms | 39 ms | 66.9 MB | — | 1.8 MB | 145 ms | 77 KB |
| Java | OpenJDK HotSpot | 48 ms | 73 ms | 68.0 MB | — | 1.9 MB | 214 ms | 4 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 52 ms | 79 ms | 74.7 MB | — | 1.9 MB | 2.20 s | 5.7 MB |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | 57 ms | 55 ms | 83.6 MB | — | 1.8 MB | 608 ms | 55.3 MB |
| C | libvips (third-party, 1 package) | 61 ms | 59 ms | 45.1 MB | — | 1.8 MB | 122 ms | 34 KB |
| C# | Magick.NET-Q8 (third-party, 2 packages) | 61 ms | 59 ms | 91.9 MB | — | 1.8 MB | 176 ms | 237.1 MB |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | 64 ms | 62 ms | 89.9 MB | — | 1.8 MB | 182 ms | 237.1 MB |
| JavaScript | Node.js | 67 ms | 71 ms | 61.7 MB | — | 1.8 MB | — | 3 KB |
| TypeScript | Node.js (type stripping) | 97 ms | 113 ms | 84.2 MB | 4 KB | 1.8 MB | — | 3 KB |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 102 ms | 195 ms | 95.5 MB | — | 1.9 MB | 969 ms | 453 KB |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 107 ms | 196 ms | 95.4 MB | — | 1.9 MB | 2.87 s | 6.1 MB |
| PHP | PHP + OPcache tracing JIT | 112 ms | 110 ms | 154.7 MB | — | 1.8 MB | — | 3 KB |
| Lua | Lua (PUC-Rio) | 168 ms | 166 ms | 61.2 MB | — | 1.8 MB | — | 2 KB |
| R | Rscript | 188 ms | 179 ms | 197.6 MB | — | 1.8 MB | — | 2 KB |
| PHP | PHP (Zend VM, no JIT) | 193 ms | 191 ms | 150.8 MB | — | 1.8 MB | — | 3 KB |
| R | magick + tcltk (third-party, 4 packages) | 262 ms | 251 ms | 297.0 MB | — | 1.8 MB | — | 2 KB |
| Python | CPython | 338 ms | 336 ms | 107.5 MB | — | 1.8 MB | — | 2 KB |
| Python | Pillow (third-party, 1 package) | 380 ms | 378 ms | 121.5 MB | — | 1.8 MB | 24 ms | 13.0 MB |
| Perl | perl | 727 ms | 724 ms | 12.6 MB | — | 1.8 MB | — | 2 KB |
| Perl | Imager (third-party, 1 package) | 751 ms | 750 ms | 20.1 MB | — | 1.8 MB | — | 2 KB |

### `http` — HTTP server

| Language | Variant | req/s | p50 | p99 | CPU / 1k req | ready | peak mem | bytes on wire |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Rust | actix-web (third-party, 105 packages) | 51521 | 0.1 ms | 0.4 ms | 26 ms | 6.7 ms | 4.6 MB | 4.5 MB |
| Go | Echo (third-party, 1 package) | 49338 | 0.2 ms | 0.4 ms | 36 ms | 6.8 ms | 18.7 MB | 4.5 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 46444 | 0.2 ms | 0.4 ms | 9.9 ms | 6.6 ms | 1.7 MB | 4.4 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 44730 | 0.2 ms | 0.5 ms | 9.7 ms | 6.7 ms | 1.6 MB | 4.4 MB |
| C++ | clang++ -O2 | 44226 | 0.2 ms | 0.5 ms | 10 ms | 6.7 ms | 1.5 MB | 4.4 MB |
| PHP | PHP (Zend VM, no JIT) | 44065 | 0.2 ms | 0.5 ms | 20 ms | 38 ms | 25.5 MB | 4.4 MB |
| PHP | PHP + OPcache tracing JIT | 43691 | 0.2 ms | 0.5 ms | 21 ms | 38 ms | 29.5 MB | 4.4 MB |
| C++ | Drogon (third-party, 4 packages) | 43634 | 0.2 ms | 0.5 ms | 54 ms | 6.8 ms | 8.0 MB | 4.6 MB |
| Fortran | GNU Fortran -O2 | 43630 | 0.2 ms | 0.5 ms | 14 ms | 6.7 ms | 2.2 MB | 4.4 MB |
| Haskell | GHC -O2 | 43457 | 0.2 ms | 0.5 ms | 13 ms | 6.8 ms | 16.8 MB | 4.4 MB |
| C | Clang -O2 | 43222 | 0.2 ms | 0.5 ms | 12 ms | 6.7 ms | 1.4 MB | 4.4 MB |
| C | GNU libmicrohttpd (third-party, 1 package) | 43050 | 0.2 ms | 0.5 ms | 14 ms | 6.7 ms | 2.1 MB | 4.5 MB |
| Perl | perl | 41827 | 0.2 ms | 0.5 ms | 23 ms | 13 ms | 7.2 MB | 4.4 MB |
| Common Lisp | SBCL executable image | 41787 | 0.2 ms | 0.5 ms | 25 ms | 13 ms | 96.5 MB | 4.4 MB |
| Objective-C | Apple clang -O2 -fobjc-arc | 40939 | 0.2 ms | 0.5 ms | 23 ms | 6.6 ms | 6.3 MB | 4.4 MB |
| Common Lisp | SBCL --script | 40685 | 0.2 ms | 0.5 ms | 29 ms | 26 ms | 97.1 MB | 4.4 MB |
| JavaScript | Fastify (third-party, 50 packages) | 40572 | 0.2 ms | 0.8 ms | 57 ms | 51 ms | 73.0 MB | 4.5 MB |
| JavaScript | Fastify (third-party, 50 packages) | 40453 | 0.1 ms | 0.7 ms | 58 ms | 82 ms | 99.0 MB | 4.5 MB |
| Rust | axum + tokio (third-party, 55 packages) | 39799 | 0.2 ms | 0.5 ms | 39 ms | 6.7 ms | 3.4 MB | 4.5 MB |
| C++ | cpp-httplib (third-party, 1 package) | 39482 | 0.2 ms | 0.5 ms | 39 ms | 6.7 ms | 2.4 MB | 4.4 MB |
| TypeScript | Fastify (third-party, 50 packages) | 39115 | 0.2 ms | 0.8 ms | 56 ms | 52 ms | 73.8 MB | 4.5 MB |
| TypeScript | Fastify (third-party, 50 packages) | 38749 | 0.1 ms | 0.7 ms | 67 ms | 115 ms | 121.3 MB | 4.5 MB |
| Lua | Pegasus (third-party, 6 packages) | 38493 | 0.2 ms | 0.5 ms | 26 ms | 6.7 ms | 4.0 MB | 4.4 MB |
| Swift | swiftc -O | 38122 | 0.2 ms | 0.5 ms | 26 ms | 6.7 ms | 2.5 MB | 4.4 MB |
| Go | Go (gc) go build | 38069 | 0.2 ms | 0.5 ms | 41 ms | 6.8 ms | 18.5 MB | 4.5 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 38047 | 0.2 ms | 0.6 ms | 42 ms | 6.7 ms | 18.5 MB | 4.5 MB |
| Go | Gin (third-party, 19 packages) | 37448 | 0.2 ms | 0.7 ms | 44 ms | 6.9 ms | 21.0 MB | 4.5 MB |
| TypeScript | Fastify (third-party, 50 packages) | 37378 | 0.2 ms | 0.7 ms | 55 ms | 64 ms | 105.9 MB | 4.5 MB |
| JavaScript | Fastify (third-party, 50 packages) | 36723 | 0.2 ms | 0.7 ms | 55 ms | 64 ms | 106.1 MB | 4.5 MB |
| TypeScript | Node.js (type stripping) | 35597 | 0.2 ms | 0.7 ms | 59 ms | 83 ms | 112.6 MB | 4.5 MB |
| Haskell | servant-server + Warp + lucid (third-party, 123 packages) | 35246 | 0.2 ms | 0.6 ms | 65 ms | 14 ms | 76.7 MB | 4.7 MB |
| TypeScript | Bun | 34533 | 0.2 ms | 0.7 ms | 47 ms | 13 ms | 57.5 MB | 4.5 MB |
| JavaScript | Node.js | 34499 | 0.2 ms | 0.7 ms | 50 ms | 57 ms | 86.8 MB | 4.5 MB |
| JavaScript | Bun | 34439 | 0.2 ms | 0.7 ms | 47 ms | 13 ms | 57.9 MB | 4.5 MB |
| TypeScript | Express (third-party, 65 packages) | 33407 | 0.2 ms | 0.7 ms | 71 ms | 102 ms | 115.3 MB | 4.6 MB |
| JavaScript | Express (third-party, 65 packages) | 32369 | 0.2 ms | 0.8 ms | 63 ms | 69 ms | 93.4 MB | 4.6 MB |
| TypeScript | Express (third-party, 65 packages) | 31413 | 0.2 ms | 0.9 ms | 64 ms | 38 ms | 69.3 MB | 4.6 MB |
| TypeScript | Deno | 31355 | 0.2 ms | 0.8 ms | 54 ms | 53 ms | 88.2 MB | 4.5 MB |
| JavaScript | Deno | 31352 | 0.2 ms | 0.8 ms | 54 ms | 48 ms | 88.7 MB | 4.5 MB |
| JavaScript | Express (third-party, 65 packages) | 31249 | 0.2 ms | 0.9 ms | 65 ms | 33 ms | 69.0 MB | 4.6 MB |
| JavaScript | Express (third-party, 65 packages) | 30506 | 0.2 ms | 0.8 ms | 70 ms | 88 ms | 100.5 MB | 4.6 MB |
| TypeScript | Express (third-party, 65 packages) | 30104 | 0.2 ms | 0.8 ms | 70 ms | 86 ms | 100.8 MB | 4.6 MB |
| Swift | Hummingbird (third-party, 24 packages) | 29917 | 0.3 ms | 0.7 ms | 165 ms | 6.8 ms | 13.8 MB | 4.4 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 29046 | 0.2 ms | 2.1 ms | 75 ms | 12 ms | 22.4 MB | 4.6 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 28635 | 0.2 ms | 2.2 ms | 97 ms | 13 ms | 22.6 MB | 4.6 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 27744 | 0.2 ms | 2.1 ms | 129 ms | 32 ms | 61.2 MB | 4.6 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 26473 | 0.2 ms | 2.2 ms | 132 ms | 32 ms | 64.1 MB | 4.6 MB |
| Swift | Vapor (third-party, 29 packages) | 25146 | 0.3 ms | 0.7 ms | 172 ms | 7.0 ms | 14.4 MB | 4.5 MB |
| Python | CPython | 21474 | 0.2 ms | 0.5 ms | 47 ms | 32 ms | 21.4 MB | 4.7 MB |
| Java | OpenJDK HotSpot | 21322 | 0.3 ms | 1.0 ms | 312 ms | 39 ms | 147.1 MB | 4.4 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 20491 | 0.3 ms | 1.1 ms | 336 ms | 44 ms | 151.0 MB | 4.4 MB |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | 19341 | 0.4 ms | 1.7 ms | 124 ms | 20 ms | 130.6 MB | 4.6 MB |
| Java | Spring Boot (third-party, 39 packages) | 11977 | 0.6 ms | 1.8 ms | 1.25 s | 660 ms | 232.6 MB | 4.5 MB |
| Kotlin | Spring Boot (third-party, 40 packages) | 11349 | 0.7 ms | 1.8 ms | 1.37 s | 733 ms | 276.7 MB | 4.5 MB |
| Java | Quarkus (third-party, 103 packages) | 11343 | 0.5 ms | 1.9 ms | 980 ms | 301 ms | 216.7 MB | 4.4 MB |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | 9932 | 0.6 ms | 2.5 ms | 946 ms | 114 ms | 176.4 MB | 4.4 MB |
| Python | Flask on waitress (third-party, 8 packages) | 8166 | 1.0 ms | 1.6 ms | 168 ms | 82 ms | 40.0 MB | 4.6 MB |
| Python | Django on waitress (third-party, 5 packages) | 7905 | 1.0 ms | 1.4 ms | 176 ms | 101 ms | 45.7 MB | 4.6 MB |
| Python | FastAPI + uvicorn (third-party, 17 packages) | 7536 | 1.0 ms | 1.2 ms | 181 ms | 147 ms | 54.0 MB | 4.6 MB |
| Perl | Dancer2 (third-party, 2 packages) | 5035 | 1.6 ms | 1.7 ms | 231 ms | 127 ms | 46.4 MB | 4.6 MB |
| PHP | Symfony (third-party, 25 packages) | 4924 | 1.6 ms | 1.9 ms | 229 ms | 89 ms | 33.7 MB | 4.8 MB |
| Perl | Mojolicious (third-party, 1 package) | 4589 | 1.7 ms | 3.0 ms | 238 ms | 96 ms | 45.0 MB | 4.6 MB |
| R | plumber (third-party, 20 packages) | 2795 | 2.7 ms | 3.9 ms | 465 ms | 255 ms | 139.3 MB | 4.5 MB |
| R | Rscript | 1279 | 5.4 ms | 13 ms | 299 ms | 110 ms | 88.0 MB | 4.4 MB |
| PHP | Laravel (third-party, 75 packages) | 1120 | 7.2 ms | 7.9 ms | 945 ms | 128 ms | 50.0 MB | 4.8 MB |

### `json` — JSON parse, query and serialize

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 53 ms | 51 ms | 92.5 MB | — | 464 KB | 104 ms | 35 KB |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | 68 ms | 67 ms | 57.3 MB | — | 456 KB | 331 ms | 593 KB |
| TypeScript | Bun | 85 ms | 120 ms | 136.7 MB | — | 456 KB | — | 3 KB |
| JavaScript | Bun | 85 ms | 120 ms | 136.5 MB | — | 456 KB | — | 2 KB |
| Fortran | GNU Fortran -O2 | 86 ms | 84 ms | 95.8 MB | — | 580 KB | 363 ms | 51 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 127 ms | 126 ms | 113.2 MB | — | 484 KB | 1.13 s | 1.7 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 128 ms | 126 ms | 113.2 MB | — | 484 KB | 1.19 s | 1.7 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 134 ms | 132 ms | 197.6 MB | — | 456 KB | 1.83 s | 360 KB |
| C | cJSON + PCRE2 (third-party, 2 packages) | 136 ms | 134 ms | 168.2 MB | — | 456 KB | 170 ms | 72 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 138 ms | 136 ms | 197.7 MB | — | 456 KB | 318 ms | 543 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 140 ms | 143 ms | 80.8 MB | — | 456 KB | 115 ms | 2.4 MB |
| Go | Go (gc) go build | 140 ms | 143 ms | 80.9 MB | 4 KB | 456 KB | 127 ms | 3.7 MB |
| TypeScript | Deno | 148 ms | 197 ms | 297.6 MB | 8 KB | 464 KB | — | 3 KB |
| JavaScript | Deno | 148 ms | 195 ms | 297.2 MB | 20 KB | 464 KB | — | 2 KB |
| JavaScript | Node.js | 153 ms | 175 ms | 207.8 MB | — | 456 KB | — | 2 KB |
| C++ | clang++ -O2 | 164 ms | 162 ms | 204.0 MB | — | 464 KB | 734 ms | 85 KB |
| TypeScript | Node.js (type stripping) | 203 ms | 257 ms | 224.1 MB | — | 456 KB | — | 3 KB |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 218 ms | 217 ms | 124.4 MB | — | 480 KB | — | 2 KB |
| PHP | PHP (Zend VM, no JIT) | 230 ms | 226 ms | 256.7 MB | 8 KB | 456 KB | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 231 ms | 228 ms | 260.2 MB | — | 456 KB | — | 2 KB |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | 232 ms | 230 ms | 146.6 MB | — | 456 KB | 1.43 s | 234 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 293 ms | 291 ms | 97.7 MB | — | 544 KB | 215 ms | 52 KB |
| Java | OpenJDK HotSpot | 302 ms | 887 ms | 401.4 MB | — | 488 KB | 315 ms | 14 KB |
| Common Lisp | SBCL executable image | 302 ms | 297 ms | 493.5 MB | — | 456 KB | 162 ms | 36.1 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 310 ms | 308 ms | 160.2 MB | — | 484 KB | 200 ms | 80 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 313 ms | 311 ms | 160.4 MB | — | 484 KB | 162 ms | 80 KB |
| Python | CPython | 329 ms | 328 ms | 270.7 MB | — | 512 KB | — | 2 KB |
| Common Lisp | SBCL --script | 343 ms | 337 ms | 495.2 MB | — | 456 KB | — | 12 KB |
| Java | Jackson + Commons CSV (third-party, 6 packages) | 352 ms | 1.13 s | 264.9 MB | — | 488 KB | 1.03 s | 3.3 MB |
| Swift | swiftc -O | 363 ms | 355 ms | 134.0 MB | — | 456 KB | 724 ms | 127 KB |
| Haskell | GHC -O2 | 471 ms | 461 ms | 451.5 MB | — | 456 KB | 973 ms | 27.4 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 471 ms | 1.24 s | 402.1 MB | — | 488 KB | 2.63 s | 5.7 MB |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | 489 ms | 481 ms | 451.4 MB | — | 456 KB | 299 ms | 50.6 MB |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | 522 ms | 1.52 s | 440.4 MB | 8 KB | 488 KB | 2.98 s | 6.4 MB |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | 631 ms | 626 ms | 227.3 MB | — | 780 KB | 273 ms | 287 KB |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 902 ms | 894 ms | 723.7 MB | — | 456 KB | 348 ms | 42.0 MB |
| Lua | Lua (PUC-Rio) | 1.35 s | 1.35 s | 136.0 MB | — | 456 KB | — | 8 KB |
| Perl | perl | 2.04 s | 2.04 s | 196.2 MB | — | 456 KB | — | 5 KB |
| R | Rscript | 6.19 s | 6.18 s | 1.5 GB | — | 460 KB | — | 10 KB |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 6.78 s | 6.77 s | 521.8 MB | — | 464 KB | — | 2 KB |

### `csv` — CSV parse and group-by

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 42 ms | 41 ms | 35.3 MB | — | — | 73 ms | 34 KB |
| Fortran | GNU Fortran -O2 | 56 ms | 55 ms | 33.8 MB | — | — | 216 ms | 35 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 77 ms | 76 ms | 33.5 MB | — | — | 1.58 s | 328 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 78 ms | 77 ms | 33.6 MB | — | — | 223 ms | 493 KB |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | 80 ms | 80 ms | 1.8 MB | — | — | 245 ms | 514 KB |
| Go | Go (gc) go build | 86 ms | 87 ms | 9.7 MB | — | — | 80 ms | 2.4 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 86 ms | 87 ms | 10.0 MB | — | — | 67 ms | 1.6 MB |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | 95 ms | 94 ms | 53.4 MB | — | — | 1.42 s | 181 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 110 ms | 103 ms | 143.0 MB | — | — | 1.10 s | 1.6 MB |
| C++ | clang++ -O2 | 133 ms | 132 ms | 81.4 MB | — | — | 454 ms | 42 KB |
| TypeScript | Bun | 143 ms | 163 ms | 121.6 MB | — | — | — | 4 KB |
| JavaScript | Bun | 144 ms | 162 ms | 124.3 MB | — | — | — | 4 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 144 ms | 143 ms | 38.7 MB | — | — | 211 ms | 52 KB |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | 166 ms | 164 ms | 58.9 MB | — | — | 158 ms | 376 KB |
| Haskell | GHC -O2 | 170 ms | 162 ms | 45.7 MB | — | — | 556 ms | 20.7 MB |
| C# | CsvHelper (third-party, 1 package) | 189 ms | 188 ms | 57.6 MB | — | — | 187 ms | 376 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 194 ms | 187 ms | 175.8 MB | — | — | 159 ms | 80 KB |
| JavaScript | Deno | 206 ms | 224 ms | 252.3 MB | 20 KB | 20 KB | — | 4 KB |
| TypeScript | Deno | 207 ms | 221 ms | 251.9 MB | 8 KB | 8 KB | — | 4 KB |
| JavaScript | Node.js | 221 ms | 230 ms | 143.9 MB | — | — | — | 4 KB |
| Swift | swiftc -O | 247 ms | 245 ms | 69.7 MB | — | — | 847 ms | 81 KB |
| Common Lisp | SBCL executable image | 251 ms | 248 ms | 345.4 MB | — | — | 149 ms | 36.1 MB |
| Java | OpenJDK HotSpot | 252 ms | 437 ms | 251.0 MB | — | 32 KB | 256 ms | 7 KB |
| TypeScript | Node.js (type stripping) | 252 ms | 276 ms | 171.7 MB | — | — | — | 4 KB |
| Common Lisp | SBCL --script | 269 ms | 265 ms | 346.2 MB | — | — | — | 6 KB |
| Java | Jackson + Commons CSV (third-party, 6 packages) | 299 ms | 533 ms | 130.9 MB | — | 32 KB | 965 ms | 3.3 MB |
| Kotlin | kotlin-csv (third-party, 5 packages) | 303 ms | 590 ms | 156.8 MB | 8 KB | 32 KB | 2.95 s | 7.4 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 337 ms | 588 ms | 268.0 MB | — | 32 KB | 2.38 s | 5.7 MB |
| Perl | Text::CSV_XS (third-party, 1 package) | 445 ms | 444 ms | 7.7 MB | — | — | — | 2 KB |
| Python | CPython | 451 ms | 450 ms | 13.9 MB | — | — | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 464 ms | 462 ms | 29.6 MB | — | — | — | 2 KB |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | 470 ms | 465 ms | 15.9 MB | — | — | 149 ms | 39.3 MB |
| Python | pandas (third-party, 4 packages) | 482 ms | 479 ms | 204.7 MB | — | — | 29 ms | 108.1 MB |
| PHP | PHP (Zend VM, no JIT) | 492 ms | 489 ms | 25.5 MB | — | — | — | 2 KB |
| JavaScript | csv-parse (third-party, 1 package) | 596 ms | 660 ms | 66.2 MB | 20 KB | 8 KB | 197 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 597 ms | 661 ms | 66.6 MB | 8 KB | 8 KB | 234 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 642 ms | 731 ms | 77.5 MB | — | — | 199 ms | 1.5 MB |
| JavaScript | csv-parse (third-party, 1 package) | 644 ms | 727 ms | 75.8 MB | — | — | 198 ms | 1.5 MB |
| JavaScript | csv-parse (third-party, 1 package) | 645 ms | 704 ms | 57.9 MB | — | — | 203 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 728 ms | 803 ms | 81.6 MB | — | — | 201 ms | 1.5 MB |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 730 ms | 719 ms | 251.9 MB | — | 8 KB | — | 2 KB |
| R | Rscript | 774 ms | 765 ms | 209.8 MB | — | 4 KB | — | 2 KB |
| PHP | league/csv (third-party, 1 package) | 793 ms | 790 ms | 26.0 MB | — | — | 698 ms | 538 KB |
| Lua | Lua (PUC-Rio) | 965 ms | 965 ms | 35.8 MB | — | — | — | 3 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.05 s | 1.05 s | 20.5 MB | — | — | 1.25 s | 2.0 MB |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 1.44 s | 1.44 s | 53.9 MB | — | — | — | 2 KB |
| Perl | perl | 1.50 s | 1.50 s | 36.4 MB | — | — | — | 3 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.61 s | 1.70 s | 61.0 MB | — | — | 144 ms | 79 KB |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 6.79 s | 6.79 s | 122.2 MB | — | — | 538 ms | 61.6 MB |

### `fswalk` — Directory tree walk

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 23 ms | 22 ms | 1.4 MB | — | — | 59 ms | 50 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 26 ms | 26 ms | 1.9 MB | — | — | 1.55 s | 328 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 27 ms | 26 ms | 2.0 MB | — | — | 196 ms | 489 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 33 ms | 33 ms | 12.7 MB | — | — | 1.08 s | 1.5 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 33 ms | 33 ms | 12.7 MB | — | — | 1.18 s | 1.5 MB |
| Go | Go (gc) go build | 35 ms | 35 ms | 9.3 MB | — | — | 81 ms | 2.4 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 36 ms | 36 ms | 9.3 MB | — | — | 65 ms | 1.6 MB |
| C++ | clang++ -O2 | 37 ms | 37 ms | 1.6 MB | — | — | 510 ms | 62 KB |
| TypeScript | Bun | 37 ms | 37 ms | 30.8 MB | — | — | — | 3 KB |
| Fortran | GNU Fortran -O2 | 38 ms | 37 ms | 2.2 MB | — | — | 348 ms | 71 KB |
| JavaScript | Bun | 38 ms | 38 ms | 30.8 MB | — | — | — | 3 KB |
| Perl | perl | 40 ms | 39 ms | 4.4 MB | — | — | — | 3 KB |
| Python | CPython | 48 ms | 48 ms | 13.5 MB | — | — | — | 2 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 67 ms | 66 ms | 53.5 MB | — | — | 143 ms | 79 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 70 ms | 69 ms | 55.0 MB | — | — | 178 ms | 80 KB |
| PHP | PHP (Zend VM, no JIT) | 72 ms | 69 ms | 25.5 MB | — | — | — | 3 KB |
| PHP | PHP + OPcache tracing JIT | 74 ms | 71 ms | 29.7 MB | — | — | — | 3 KB |
| JavaScript | Node.js | 77 ms | 85 ms | 49.3 MB | — | — | — | 3 KB |
| Java | OpenJDK HotSpot | 80 ms | 195 ms | 58.8 MB | — | 32 KB | 250 ms | 8 KB |
| Haskell | GHC -O2 | 80 ms | 67 ms | 12.5 MB | — | — | 467 ms | 24.8 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 91 ms | 228 ms | 64.5 MB | — | 32 KB | 2.26 s | 5.7 MB |
| TypeScript | Node.js (type stripping) | 108 ms | 124 ms | 76.5 MB | — | — | — | 3 KB |
| TypeScript | Deno | 115 ms | 126 ms | 59.4 MB | 8 KB | 40 KB | — | 3 KB |
| JavaScript | Deno | 117 ms | 130 ms | 59.3 MB | 20 KB | 20 KB | — | 3 KB |
| Common Lisp | SBCL executable image | 192 ms | 190 ms | 94.3 MB | — | — | 137 ms | 36.1 MB |
| Common Lisp | SBCL --script | 201 ms | 199 ms | 95.0 MB | — | — | — | 4 KB |
| R | Rscript | 216 ms | 208 ms | 159.0 MB | — | 4 KB | — | 2 KB |
| Swift | swiftc -O | 314 ms | 312 ms | 8.9 MB | — | — | 593 ms | 89 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 400 ms | 398 ms | 27.6 MB | — | — | 200 ms | 52 KB |

### `gunzip` — gzip decompression

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Perl | perl | 63 ms | 62 ms | 28.9 MB | — | — | — | 2 KB |
| Java | OpenJDK HotSpot | 99 ms | 112 ms | 61.9 MB | — | 32 KB | 206 ms | 3 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 99 ms | 99 ms | 7.1 MB | — | — | 1.04 s | 1.5 MB |
| TypeScript | Deno | 110 ms | 121 ms | 159.8 MB | 8 KB | 8 KB | — | 2 KB |
| JavaScript | Deno | 110 ms | 121 ms | 159.5 MB | 8 KB | 8 KB | — | 2 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 116 ms | 115 ms | 42.5 MB | — | — | 164 ms | 78 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 117 ms | 117 ms | 7.1 MB | — | — | 1.04 s | 1.5 MB |
| TypeScript | Bun | 118 ms | 119 ms | 114.0 MB | — | — | — | 2 KB |
| JavaScript | Bun | 119 ms | 120 ms | 114.0 MB | — | — | — | 2 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 134 ms | 133 ms | 44.3 MB | — | — | 146 ms | 78 KB |
| JavaScript | Node.js | 135 ms | 143 ms | 135.9 MB | — | — | — | 2 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 140 ms | 156 ms | 81.0 MB | — | 32 KB | 2.08 s | 5.7 MB |
| TypeScript | Node.js (type stripping) | 164 ms | 179 ms | 158.3 MB | — | — | — | 2 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 188 ms | 187 ms | 57.8 MB | — | — | 255 ms | 51 KB |
| C | Clang -O2 | 188 ms | 187 ms | 55.4 MB | — | — | 113 ms | 35 KB |
| Go | Go (gc) go build | 191 ms | 191 ms | 4.5 MB | — | — | 83 ms | 2.5 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 192 ms | 192 ms | 4.6 MB | — | — | 69 ms | 1.6 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 204 ms | 203 ms | 53.7 MB | — | — | 1.47 s | 312 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 204 ms | 203 ms | 53.8 MB | — | — | 218 ms | 466 KB |
| C++ | clang++ -O2 | 224 ms | 223 ms | 85.5 MB | — | — | 479 ms | 56 KB |
| Swift | swiftc -O | 234 ms | 233 ms | 76.0 MB | — | — | 805 ms | 82 KB |
| Fortran | GNU Fortran -O2 | 249 ms | 248 ms | 54.1 MB | — | — | 194 ms | 35 KB |
| R | Rscript | 287 ms | 278 ms | 384.7 MB | — | 4 KB | — | 2 KB |
| PHP | PHP + OPcache tracing JIT | 363 ms | 361 ms | 54.4 MB | — | — | — | 3 KB |
| Haskell | GHC -O2 | 365 ms | 350 ms | 66.1 MB | — | — | 878 ms | 19.4 MB |
| Common Lisp | SBCL executable image | 427 ms | 425 ms | 126.0 MB | — | — | 166 ms | 36.1 MB |
| Common Lisp | SBCL --script | 457 ms | 454 ms | 128.7 MB | — | — | — | 13 KB |
| PHP | PHP (Zend VM, no JIT) | 524 ms | 521 ms | 50.4 MB | — | — | — | 3 KB |
| Python | CPython | 2.05 s | 2.05 s | 41.8 MB | — | — | — | 2 KB |
| Lua | Lua (PUC-Rio) | 2.81 s | 2.80 s | 83.0 MB | — | — | — | 8 KB |

### `ui-window` — GUI window start-up

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Swift | swiftc -O | 79 ms | 54 ms | 46.9 MB | — | — | 555 ms | 58 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 88 ms | 51 ms | 46.3 MB | — | — | 371 ms | 51 KB |
| JavaScript | Bun | 90 ms | 62 ms | 67.2 MB | — | — | — | 17 KB |
| Fortran | GNU Fortran -O2 | 94 ms | 59 ms | 73.2 MB | — | — | 260 ms | 69 KB |
| TypeScript | Bun | 96 ms | 63 ms | 67.2 MB | — | — | — | 19 KB |
| Common Lisp | SBCL executable image | 97 ms | 72 ms | 112.0 MB | — | — | 142 ms | 36.1 MB |
| Haskell | GHC -O2 | 106 ms | 63 ms | 82.4 MB | — | — | 445 ms | 12.8 MB |
| JavaScript | Deno | 109 ms | 84 ms | 89.4 MB | 24 KB | 40 KB | — | 17 KB |
| TypeScript | Deno | 110 ms | 81 ms | 89.7 MB | 20 KB | 40 KB | — | 19 KB |
| C++ | clang++ -O2 | 115 ms | 76 ms | 74.0 MB | — | — | 393 ms | 36 KB |
| Common Lisp | SBCL --script | 118 ms | 79 ms | 120.8 MB | — | — | — | 21 KB |
| C | Clang -O2 | 123 ms | 80 ms | 73.9 MB | — | — | 112 ms | 33 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 125 ms | 79 ms | 73.9 MB | — | — | 190 ms | 444 KB |
| PHP | PHP (Zend VM, no JIT) | 126 ms | 102 ms | 67.9 MB | — | — | — | 22 KB |
| PHP | PHP + OPcache tracing JIT | 128 ms | 106 ms | 71.5 MB | — | — | — | 22 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 131 ms | 80 ms | 74.2 MB | — | — | 1.42 s | 296 KB |
| Swift | SwiftUI, swiftc -O | 136 ms | 86 ms | 80.8 MB | — | — | 620 ms | 97 KB |
| C++ | wxWidgets (third-party, 1 package) | 139 ms | 91 ms | 64.0 MB | — | — | 1.04 s | 5.9 MB |
| Python | CPython + ctypes (OS GUI API) | 139 ms | 102 ms | 88.1 MB | — | — | — | 19 KB |
| JavaScript | Node.js | 148 ms | 113 ms | 86.9 MB | — | — | — | 17 KB |
| Rust | eframe/egui (third-party, 179 packages) | 156 ms | 124 ms | 100.9 MB | — | — | 596 ms | 13.8 MB |
| Rust | iced (third-party, 158 packages) | 174 ms | 115 ms | 93.0 MB | — | — | 590 ms | 10.9 MB |
| TypeScript | Node.js (type stripping) | 195 ms | 186 ms | 122.8 MB | — | — | — | 19 KB |
| C++ | Qt Widgets (third-party, 1 package) | 207 ms | 140 ms | 97.5 MB | — | — | 782 ms | 56 KB |
| Common Lisp | McCLIM (third-party, 45 packages) | 231 ms | 231 ms | 186.9 MB | — | — | 1.68 s | 100.7 MB |
| C# | .NET MAUI 11 (Mac Catalyst), .NET 11 (CoreCLR JIT) (first-party, 6 packages) | 258 ms | 227 ms | 100.7 MB | — | — | 21.5 s | 75.7 MB |
| Python | PySide6 (third-party, 2 packages) | 275 ms | 225 ms | 122.3 MB | — | — | 27 ms | 344.0 MB |
| C | GTK 4 (third-party, 1 package) | 280 ms | 233 ms | 94.6 MB | — | — | 311 ms | 34 KB |
| Python | CPython | 284 ms | 205 ms | 115.2 MB | — | 12 KB | — | 1 KB |
| JavaScript | Electron (third-party, 13 packages) | 290 ms | 426 ms | 153.4 MB | — | 92 KB | 1.26 s | 575.1 MB |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 294 ms | 242 ms | 95.2 MB | — | — | 379 ms | 56 KB |
| TypeScript | Electron (third-party, 13 packages) | 310 ms | 450 ms | 168.3 MB | — | 92 KB | 1.21 s | 575.1 MB |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | 319 ms | 253 ms | 110.0 MB | — | — | 216 ms | 99.0 MB |
| Go | Fyne (third-party, 26 packages) | 348 ms | 293 ms | 164.7 MB | — | 100 KB | 1.97 s | 31.1 MB |
| C# | Avalonia (third-party, 25 packages) | 395 ms | 335 ms | 158.2 MB | — | — | 334 ms | 561.3 MB |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 409 ms | 340 ms | 158.1 MB | — | — | 202 ms | 561.3 MB |
| R | Rscript | 426 ms | 330 ms | 174.9 MB | — | 16 KB | — | 2 KB |
| Java | AWT, OpenJDK HotSpot | 441 ms | 460 ms | 178.1 MB | 16 KB | 32 KB | 236 ms | 4 KB |
| Java | SWT (third-party, 1 package) | 452 ms | 580 ms | 153.7 MB | — | 32 KB | 1.04 s | 2.6 MB |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 457 ms | 487 ms | 180.2 MB | — | 32 KB | 2.31 s | 5.7 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 495 ms | 509 ms | 180.6 MB | — | 32 KB | 2.14 s | 5.7 MB |
| Perl | Prima (third-party, 1 package) | 559 ms | 126 ms | 63.2 MB | — | — | — | 1 KB |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 620 ms | 990 ms | 215.3 MB | — | 32 KB | 3.12 s | 32.4 MB |
| Java | OpenJDK HotSpot | 734 ms | 499 ms | 179.4 MB | — | 32 KB | 235 ms | 4 KB |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 804 ms | 855 ms | 197.5 MB | — | 32 KB | 1.00 s | 8.6 MB |

### `ui-list` — GUI list with 100,000 items

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Fortran | GNU Fortran -O2 | 117 ms | 79 ms | 82.2 MB | — | — | 320 ms | 70 KB |
| JavaScript | Bun | 119 ms | 84 ms | 99.9 MB | — | — | — | 16 KB |
| TypeScript | Bun | 120 ms | 84 ms | 99.8 MB | — | — | — | 18 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 120 ms | 81 ms | 56.6 MB | — | — | 341 ms | 56 KB |
| C | Clang -O2 | 125 ms | 80 ms | 78.9 MB | — | — | 122 ms | 34 KB |
| C++ | clang++ -O2 | 126 ms | 86 ms | 87.9 MB | — | — | 466 ms | 39 KB |
| Haskell | GHC -O2 | 126 ms | 90 ms | 112.4 MB | — | — | 564 ms | 18.7 MB |
| PHP | PHP (Zend VM, no JIT) | 128 ms | 105 ms | 74.0 MB | — | — | — | 22 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 132 ms | 83 ms | 83.7 MB | — | — | 1.52 s | 312 KB |
| PHP | PHP + OPcache tracing JIT | 132 ms | 109 ms | 78.1 MB | — | — | — | 22 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 133 ms | 84 ms | 83.8 MB | — | — | 255 ms | 466 KB |
| Swift | swiftc -O | 134 ms | 91 ms | 66.1 MB | — | — | 645 ms | 86 KB |
| Common Lisp | SBCL executable image | 140 ms | 97 ms | 153.5 MB | — | — | 147 ms | 36.1 MB |
| Python | CPython + ctypes (OS GUI API) | 143 ms | 107 ms | 101.8 MB | — | — | — | 16 KB |
| Common Lisp | SBCL --script | 153 ms | 108 ms | 164.5 MB | — | — | — | 16 KB |
| C++ | wxWidgets (third-party, 1 package) | 159 ms | 109 ms | 90.7 MB | — | — | 1.07 s | 5.9 MB |
| JavaScript | Deno | 161 ms | 134 ms | 137.0 MB | 8 KB | 8 KB | — | 16 KB |
| TypeScript | Deno | 163 ms | 132 ms | 137.4 MB | 8 KB | 40 KB | — | 18 KB |
| Rust | eframe/egui (third-party, 179 packages) | 165 ms | 133 ms | 110.5 MB | — | — | 383 ms | 13.7 MB |
| C++ | Qt Widgets (third-party, 1 package) | 207 ms | 148 ms | 114.3 MB | — | — | 841 ms | 62 KB |
| JavaScript | Node.js | 209 ms | 179 ms | 118.0 MB | — | — | — | 16 KB |
| Perl | Prima (third-party, 1 package) | 221 ms | 122 ms | 80.2 MB | — | — | — | 2 KB |
| TypeScript | Node.js (type stripping) | 249 ms | 249 ms | 142.0 MB | — | — | — | 18 KB |
| C | GTK 4 (third-party, 1 package) | 262 ms | 211 ms | 106.3 MB | — | — | 229 ms | 36 KB |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 274 ms | 218 ms | 109.8 MB | — | — | 275 ms | 73 KB |
| Python | PySide6 (third-party, 2 packages) | 306 ms | 252 ms | 162.9 MB | — | — | 29 ms | 344.0 MB |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | 307 ms | 247 ms | 152.8 MB | — | — | 234 ms | 100.5 MB |
| Go | Fyne (third-party, 26 packages) | 372 ms | 312 ms | 177.4 MB | — | 96 KB | 1.46 s | 31.2 MB |
| Java | OpenJDK HotSpot | 463 ms | 548 ms | 199.8 MB | — | 32 KB | 277 ms | 5 KB |
| C# | Avalonia (third-party, 25 packages) | 486 ms | 418 ms | 174.8 MB | — | — | 211 ms | 561.3 MB |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 496 ms | 420 ms | 174.8 MB | — | — | 176 ms | 561.3 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 498 ms | 579 ms | 202.5 MB | — | 32 KB | 2.13 s | 5.7 MB |
| Java | SWT (third-party, 1 package) | 499 ms | 644 ms | 177.5 MB | — | 32 KB | 985 ms | 2.6 MB |
| Common Lisp | McCLIM (third-party, 45 packages) | 516 ms | 514 ms | 216.4 MB | — | — | 1.58 s | 100.6 MB |
| Java | AWT, OpenJDK HotSpot | 569 ms | 926 ms | 208.4 MB | — | 32 KB | 263 ms | 5 KB |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 581 ms | 937 ms | 210.0 MB | — | 32 KB | 2.23 s | 5.7 MB |
| Python | CPython | 653 ms | 554 ms | 154.5 MB | — | 12 KB | — | 1 KB |
| Swift | SwiftUI, swiftc -O | 669 ms | 606 ms | 206.1 MB | — | — | 832 ms | 127 KB |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 716 ms | 1.31 s | 248.8 MB | — | 32 KB | 3.18 s | 32.4 MB |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 894 ms | 1.09 s | 235.7 MB | — | 32 KB | 1.05 s | 8.6 MB |
| JavaScript | Electron (third-party, 13 packages) | 1.09 s | 1.60 s | 757.9 MB | — | 92 KB | 1.12 s | 575.1 MB |
| TypeScript | Electron (third-party, 13 packages) | 1.11 s | 1.62 s | 757.2 MB | — | 92 KB | 1.11 s | 575.1 MB |
| R | Rscript | 1.23 s | 1.13 s | 365.7 MB | — | 16 KB | — | 2 KB |
| Rust | iced (third-party, 158 packages) | 2.03 s | 1.97 s | 1.1 GB | — | — | 379 ms | 10.9 MB |
| C# | .NET MAUI 11 (Mac Catalyst), .NET 11 (CoreCLR JIT) (first-party, 6 packages) | 8.44 s | 8.39 s | 448.6 MB | — | 8 KB | 21.0 s | 75.6 MB |

### `biz-desktop` — Customer records desktop app

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Swift | Alamofire for customer A + the std row's AppKit GUI (third-party, 1 package) | 106 ms | 74 ms | 57.2 MB | 8 KB | 320 KB | 1.56 s | 2.9 MB |
| Fortran | GNU Fortran -O2 | 132 ms | 82 ms | 85.2 MB | — | — | 803 ms | 109 KB |
| Swift | swiftc -O | 141 ms | 93 ms | 83.7 MB | 8 KB | 320 KB | 1.46 s | 173 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 146 ms | 94 ms | 83.7 MB | 8 KB | 320 KB | 392 ms | 77 KB |
| TypeScript | Bun | 148 ms | 99 ms | 111.9 MB | — | — | — | 29 KB |
| JavaScript | Bun | 151 ms | 98 ms | 111.6 MB | — | — | — | 25 KB |
| JavaScript | Deno | 152 ms | 125 ms | 133.3 MB | 12 KB | 12 KB | — | 25 KB |
| Common Lisp | SBCL executable image | 160 ms | 114 ms | 144.0 MB | — | — | 202 ms | 36.6 MB |
| Haskell | GHC -O2 | 160 ms | 106 ms | 110.9 MB | — | — | 1.60 s | 19.1 MB |
| TypeScript | Deno | 163 ms | 119 ms | 133.6 MB | 12 KB | 12 KB | — | 29 KB |
| PHP | PHP (Zend VM, no JIT) | 165 ms | 136 ms | 102.0 MB | — | — | — | 36 KB |
| Haskell | http-client (third-party, 22 packages) | 167 ms | 104 ms | 111.4 MB | — | — | 114 ms | 36.7 MB |
| JavaScript | axios (third-party, 26 packages) | 167 ms | 141 ms | 130.1 MB | — | — | 243 ms | 3.0 MB |
| PHP | PHP + OPcache tracing JIT | 171 ms | 140 ms | 106.3 MB | — | — | — | 36 KB |
| TypeScript | axios (third-party, 26 packages) | 172 ms | 138 ms | 130.4 MB | — | — | 236 ms | 3.0 MB |
| C++ | cpp-httplib (third-party, 1 package) | 181 ms | 142 ms | 109.0 MB | — | — | 2.51 s | 445 KB |
| C++ | clang++ -O2 | 181 ms | 141 ms | 111.8 MB | — | — | 838 ms | 102 KB |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | 182 ms | 132 ms | 176.5 MB | — | — | 744 ms | 57.8 MB |
| PHP | Guzzle (third-party, 9 packages) | 184 ms | 152 ms | 105.9 MB | — | — | 742 ms | 1.9 MB |
| C | Clang -O2 | 185 ms | 146 ms | 110.6 MB | — | — | 217 ms | 54 KB |
| C | libcurl (third-party, 1 package) | 188 ms | 141 ms | 108.5 MB | — | — | 212 ms | 54 KB |
| Python | CPython + ctypes (OS GUI API) | 192 ms | 158 ms | 110.0 MB | — | — | — | 29 KB |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 70 packages) | 193 ms | 143 ms | 110.2 MB | — | — | 320 ms | 2.3 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 193 ms | 142 ms | 109.0 MB | — | — | 1.87 s | 361 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 193 ms | 143 ms | 109.1 MB | — | — | 496 ms | 529 KB |
| JavaScript | axios (third-party, 26 packages) | 196 ms | 159 ms | 141.8 MB | 12 KB | 12 KB | 232 ms | 3.0 MB |
| TypeScript | axios (third-party, 26 packages) | 199 ms | 156 ms | 142.2 MB | 12 KB | 12 KB | 230 ms | 3.0 MB |
| Rust | eframe/egui (third-party, 179 packages) | 212 ms | 146 ms | 107.2 MB | — | — | 408 ms | 13.9 MB |
| JavaScript | Node.js | 216 ms | 177 ms | 140.0 MB | — | — | — | 25 KB |
| Common Lisp | SBCL --script | 224 ms | 171 ms | 178.3 MB | — | — | — | 38 KB |
| JavaScript | axios (third-party, 26 packages) | 234 ms | 219 ms | 147.5 MB | — | — | 234 ms | 3.0 MB |
| C++ | wxWidgets (third-party, 1 package) | 241 ms | 187 ms | 115.9 MB | — | — | 1.59 s | 6.2 MB |
| TypeScript | Node.js (type stripping) | 259 ms | 261 ms | 173.3 MB | — | — | — | 29 KB |
| TypeScript | axios (third-party, 26 packages) | 270 ms | 277 ms | 175.6 MB | — | — | 228 ms | 3.0 MB |
| C++ | Qt Widgets (third-party, 1 package) | 275 ms | 209 ms | 118.9 MB | — | — | 1.48 s | 155 KB |
| Rust | iced (third-party, 158 packages) | 285 ms | 169 ms | 113.1 MB | — | — | 358 ms | 11.2 MB |
| Swift | SwiftUI, swiftc -O | 299 ms | 252 ms | 113.8 MB | 8 KB | 320 KB | 2.35 s | 300 KB |
| Perl | Prima (third-party, 1 package) | 302 ms | 144 ms | 77.9 MB | — | — | — | 11 KB |
| Python | CPython | 354 ms | 259 ms | 132.2 MB | — | 12 KB | — | 9 KB |
| JavaScript | Electron (third-party, 13 packages) | 358 ms | 511 ms | 168.1 MB | — | 92 KB | 1.14 s | 575.1 MB |
| Go | Fyne (third-party, 26 packages) | 366 ms | 320 ms | 172.0 MB | — | 96 KB | 1.47 s | 31.4 MB |
| Python | requests + tkinter (third-party, 5 packages) | 371 ms | 290 ms | 140.5 MB | — | 12 KB | 24 ms | 3.6 MB |
| TypeScript | Electron (third-party, 13 packages) | 379 ms | 530 ms | 183.5 MB | — | 92 KB | 1.10 s | 575.1 MB |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 385 ms | 324 ms | 108.8 MB | — | — | 988 ms | 115 KB |
| C | GTK 4 (third-party, 1 package) | 411 ms | 356 ms | 109.3 MB | — | — | 302 ms | 58 KB |
| Python | PySide6 (third-party, 2 packages) | 427 ms | 345 ms | 158.7 MB | — | — | 28 ms | 344.0 MB |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | 470 ms | 402 ms | 142.7 MB | — | — | 235 ms | 103.7 MB |
| Common Lisp | McCLIM (third-party, 45 packages) | 480 ms | 477 ms | 206.0 MB | — | — | 1.69 s | 100.8 MB |
| C# | Avalonia (third-party, 25 packages) | 571 ms | 515 ms | 190.8 MB | — | — | 206 ms | 561.3 MB |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 574 ms | 527 ms | 194.6 MB | — | — | 193 ms | 561.3 MB |
| C# | .NET MAUI 11 (Mac Catalyst), .NET 11 (CoreCLR JIT) (first-party, 6 packages) | 693 ms | 656 ms | 134.7 MB | — | 4 KB | 22.0 s | 86.0 MB |
| Perl | libwww-perl + Prima (third-party, 19 packages) | 716 ms | 221 ms | 86.2 MB | — | — | — | 11 KB |
| R | Rscript | 764 ms | 687 ms | 197.8 MB | — | 16 KB | — | 13 KB |
| R | httr2 + tcltk (third-party, 13 packages) | 992 ms | 965 ms | 222.5 MB | — | 20 KB | — | 13 KB |
| Java | SWT (third-party, 1 package) | 1.03 s | 1.13 s | 208.2 MB | — | 32 KB | 1.07 s | 2.7 MB |
| Java | OpenJDK HotSpot | 1.05 s | 1.40 s | 255.9 MB | — | 32 KB | 502 ms | 30 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 1.06 s | 1.24 s | 242.0 MB | — | 32 KB | 3.04 s | 5.7 MB |
| Java | OkHttp (third-party, 4 packages) | 1.07 s | 1.25 s | 235.5 MB | — | 32 KB | 1.07 s | 3.0 MB |
| Java | AWT, OpenJDK HotSpot | 1.07 s | 1.47 s | 249.0 MB | — | 32 KB | 357 ms | 29 KB |
| Kotlin | OkHttp (third-party, 3 packages) | 1.08 s | 1.22 s | 238.5 MB | — | 32 KB | 3.73 s | 7.0 MB |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 1.10 s | 1.52 s | 252.0 MB | — | 32 KB | 3.17 s | 5.7 MB |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 1.19 s | 2.02 s | 661.9 MB | — | 32 KB | 1.13 s | 8.7 MB |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 1.34 s | 2.29 s | 319.7 MB | — | 32 KB | 4.22 s | 32.4 MB |

### `biz-web` — Customer records web app

| Language | Variant | req/s | p50 | p99 | CPU / 1k req | ready | peak mem | bytes on wire |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Rust | actix-web (third-party, 105 packages) | 39282 | 0.2 ms | 0.6 ms | 40 ms | 6.7 ms | 6.8 MB | 38.4 MB |
| C | Clang -O2 | 35962 | 0.2 ms | 0.6 ms | 14 ms | 6.7 ms | 4.4 MB | 38.1 MB |
| C | GNU libmicrohttpd (third-party, 1 package) | 35613 | 0.2 ms | 0.7 ms | 16 ms | 6.7 ms | 5.1 MB | 38.5 MB |
| Fortran | GNU Fortran -O2 | 35047 | 0.2 ms | 0.6 ms | 17 ms | 6.7 ms | 6.9 MB | 38.0 MB |
| PHP | PHP (Zend VM, no JIT) | 34083 | 0.2 ms | 0.7 ms | 23 ms | 39 ms | 28.8 MB | 38.1 MB |
| Rust | axum + tokio (third-party, 55 packages) | 33447 | 0.2 ms | 0.7 ms | 52 ms | 6.7 ms | 5.7 MB | 38.5 MB |
| C++ | Drogon (third-party, 4 packages) | 33216 | 0.2 ms | 0.7 ms | 64 ms | 6.8 ms | 18.2 MB | 38.6 MB |
| PHP | PHP + OPcache tracing JIT | 33122 | 0.2 ms | 0.7 ms | 23 ms | 44 ms | 32.9 MB | 38.1 MB |
| C++ | cpp-httplib (third-party, 1 package) | 32537 | 0.2 ms | 0.7 ms | 47 ms | 6.7 ms | 6.8 MB | 38.1 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 31949 | 0.2 ms | 0.7 ms | 53 ms | 6.7 ms | 5.6 MB | 38.1 MB |
| C++ | clang++ -O2 | 31925 | 0.2 ms | 0.7 ms | 43 ms | 6.7 ms | 6.8 MB | 38.2 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 31718 | 0.2 ms | 0.7 ms | 53 ms | 6.7 ms | 5.8 MB | 38.1 MB |
| Objective-C | Apple clang -O2 -fobjc-arc | 31413 | 0.2 ms | 0.7 ms | 90 ms | 12 ms | 11.3 MB | 38.1 MB |
| JavaScript | Fastify (third-party, 50 packages) | 30302 | 0.2 ms | 0.8 ms | 52 ms | 88 ms | 146.3 MB | 38.5 MB |
| Haskell | GHC -O2 | 29624 | 0.2 ms | 0.7 ms | 29 ms | 25 ms | 41.4 MB | 38.1 MB |
| JavaScript | Fastify (third-party, 50 packages) | 29144 | 0.2 ms | 1.0 ms | 58 ms | 51 ms | 100.5 MB | 38.5 MB |
| JavaScript | Node.js | 28701 | 0.2 ms | 0.8 ms | 48 ms | 56 ms | 138.1 MB | 38.3 MB |
| TypeScript | Node.js (type stripping) | 28082 | 0.2 ms | 0.8 ms | 53 ms | 88 ms | 165.4 MB | 38.3 MB |
| TypeScript | Fastify (third-party, 50 packages) | 27726 | 0.2 ms | 1.0 ms | 59 ms | 51 ms | 102.1 MB | 38.5 MB |
| TypeScript | Bun | 27594 | 0.2 ms | 0.9 ms | 49 ms | 20 ms | 79.0 MB | 38.4 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 26948 | 0.2 ms | 0.9 ms | 117 ms | 13 ms | 29.9 MB | 44.8 MB |
| JavaScript | Deno | 26829 | 0.2 ms | 0.8 ms | 46 ms | 26 ms | 122.7 MB | 38.3 MB |
| TypeScript | Deno | 26720 | 0.2 ms | 0.8 ms | 46 ms | 26 ms | 122.9 MB | 38.4 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 26569 | 0.2 ms | 0.8 ms | 118 ms | 13 ms | 30.2 MB | 44.7 MB |
| JavaScript | Fastify (third-party, 50 packages) | 26229 | 0.2 ms | 0.9 ms | 54 ms | 69 ms | 169.8 MB | 38.5 MB |
| TypeScript | Fastify (third-party, 50 packages) | 26084 | 0.2 ms | 0.8 ms | 56 ms | 121 ms | 170.1 MB | 38.5 MB |
| Haskell | servant-server + Warp + lucid (third-party, 123 packages) | 25931 | 0.2 ms | 0.9 ms | 109 ms | 14 ms | 80.5 MB | 38.4 MB |
| TypeScript | Fastify (third-party, 50 packages) | 25791 | 0.2 ms | 0.9 ms | 54 ms | 70 ms | 170.2 MB | 38.4 MB |
| JavaScript | Bun | 25513 | 0.2 ms | 0.9 ms | 50 ms | 20 ms | 80.4 MB | 38.3 MB |
| TypeScript | Express (third-party, 65 packages) | 24875 | 0.2 ms | 0.9 ms | 63 ms | 101 ms | 164.8 MB | 38.3 MB |
| Go | Echo (third-party, 1 package) | 24681 | 0.2 ms | 1.0 ms | 158 ms | 6.8 ms | 23.8 MB | 38.6 MB |
| Swift | swiftc -O | 24461 | 0.3 ms | 0.9 ms | 151 ms | 13 ms | 10.7 MB | 38.2 MB |
| JavaScript | Express (third-party, 65 packages) | 24088 | 0.2 ms | 1.0 ms | 59 ms | 69 ms | 141.3 MB | 38.4 MB |
| JavaScript | Express (third-party, 65 packages) | 23637 | 0.2 ms | 1.1 ms | 70 ms | 39 ms | 102.1 MB | 38.4 MB |
| TypeScript | Express (third-party, 65 packages) | 23246 | 0.3 ms | 1.0 ms | 67 ms | 80 ms | 160.4 MB | 38.3 MB |
| TypeScript | Express (third-party, 65 packages) | 23227 | 0.2 ms | 1.1 ms | 72 ms | 39 ms | 102.5 MB | 38.4 MB |
| JavaScript | Express (third-party, 65 packages) | 22485 | 0.3 ms | 1.0 ms | 67 ms | 82 ms | 160.5 MB | 38.3 MB |
| Swift | Hummingbird (third-party, 24 packages) | 21989 | 0.3 ms | 0.8 ms | 203 ms | 13 ms | 18.4 MB | 38.2 MB |
| Go | Gin (third-party, 19 packages) | 21811 | 0.2 ms | 1.2 ms | 164 ms | 13 ms | 28.1 MB | 38.7 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 21495 | 0.3 ms | 1.0 ms | 204 ms | 58 ms | 91.4 MB | 44.7 MB |
| Go | Go (gc) go build | 20812 | 0.3 ms | 1.2 ms | 168 ms | 6.8 ms | 23.2 MB | 38.6 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 20418 | 0.3 ms | 1.1 ms | 197 ms | 63 ms | 90.5 MB | 44.7 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 20415 | 0.3 ms | 1.3 ms | 166 ms | 6.8 ms | 23.5 MB | 38.6 MB |
| Java | OpenJDK HotSpot | 19365 | 0.3 ms | 1.3 ms | 301 ms | 57 ms | 330.6 MB | 38.3 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 19115 | 0.3 ms | 1.3 ms | 313 ms | 64 ms | 371.7 MB | 38.2 MB |
| Lua | Pegasus (third-party, 6 packages) | 18475 | 0.4 ms | 0.8 ms | 54 ms | 26 ms | 9.4 MB | 38.2 MB |
| Perl | perl | 18213 | 0.4 ms | 0.8 ms | 55 ms | 38 ms | 12.6 MB | 37.9 MB |
| Common Lisp | SBCL --script | 16615 | 0.4 ms | 1.7 ms | 155 ms | 70 ms | 128.2 MB | 38.0 MB |
| Common Lisp | SBCL executable image | 16527 | 0.4 ms | 1.5 ms | 151 ms | 20 ms | 128.1 MB | 38.0 MB |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | 15438 | 0.4 ms | 2.1 ms | 161 ms | 26 ms | 147.4 MB | 38.6 MB |
| Java | Quarkus (third-party, 103 packages) | 14612 | 0.4 ms | 1.9 ms | 637 ms | 366 ms | 391.6 MB | 38.0 MB |
| Kotlin | Spring Boot (third-party, 40 packages) | 13943 | 0.4 ms | 2.2 ms | 794 ms | 795 ms | 478.7 MB | 38.4 MB |
| Java | Spring Boot (third-party, 39 packages) | 13764 | 0.4 ms | 1.9 ms | 743 ms | 732 ms | 410.9 MB | 38.3 MB |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | 11104 | 0.5 ms | 2.7 ms | 765 ms | 147 ms | 245.3 MB | 38.2 MB |
| Python | CPython | 9079 | 0.9 ms | 1.3 ms | 140 ms | 38 ms | 26.7 MB | 38.6 MB |
| Python | Flask on waitress (third-party, 8 packages) | 5498 | 1.4 ms | 2.2 ms | 213 ms | 83 ms | 45.0 MB | 38.4 MB |
| Python | FastAPI + uvicorn (third-party, 17 packages) | 5321 | 1.4 ms | 2.1 ms | 204 ms | 159 ms | 60.3 MB | 38.3 MB |
| Perl | Dancer2 (third-party, 2 packages) | 3985 | 2.0 ms | 2.4 ms | 264 ms | 134 ms | 50.1 MB | 38.2 MB |
| Python | Django on waitress (third-party, 5 packages) | 3970 | 1.9 ms | 3.8 ms | 279 ms | 103 ms | 50.3 MB | 38.5 MB |
| Perl | Mojolicious (third-party, 1 package) | 3699 | 2.1 ms | 3.8 ms | 279 ms | 121 ms | 49.3 MB | 38.6 MB |
| PHP | Symfony (third-party, 25 packages) | 2309 | 2.8 ms | 8.3 ms | 472 ms | 396 ms | 35.0 MB | 38.8 MB |
| R | plumber (third-party, 20 packages) | 1646 | 4.5 ms | 10 ms | 686 ms | 337 ms | 161.6 MB | 38.1 MB |
| PHP | Laravel (third-party, 75 packages) | 830 | 8.2 ms | 17 ms | 1.27 s | 507 ms | 50.8 MB | 38.8 MB |
| R | Rscript | 542 | 13 ms | 40 ms | 1.15 s | 202 ms | 113.5 MB | 37.8 MB |

### `photo-edit` — Photo editing GUI

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Objective-C | Apple clang -O2 -fobjc-arc | 96 ms | 57 ms | 82.9 MB | — | 4.1 MB | 366 ms | 53 KB |
| Swift | swiftc -O | 106 ms | 80 ms | 97.3 MB | — | 4.1 MB | 900 ms | 81 KB |
| Fortran | GNU Fortran -O2 | 112 ms | 72 ms | 137.6 MB | — | 4.1 MB | 403 ms | 70 KB |
| C | Clang -O2 | 127 ms | 89 ms | 127.0 MB | — | 4.1 MB | 159 ms | 34 KB |
| C++ | OpenCV (third-party, 3 packages) | 133 ms | 118 ms | 149.4 MB | — | 4.1 MB | 605 ms | 5.8 MB |
| C++ | clang++ -O2 | 136 ms | 102 ms | 133.0 MB | — | 4.1 MB | 523 ms | 39 KB |
| Haskell | GHC -O2 | 136 ms | 93 ms | 120.8 MB | — | 4.1 MB | 768 ms | 19.2 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 139 ms | 92 ms | 125.3 MB | — | 4.1 MB | 276 ms | 467 KB |
| JavaScript | Bun | 142 ms | 128 ms | 127.1 MB | — | 4.1 MB | — | 23 KB |
| Rust | image-rs (third-party, 7 packages) | 142 ms | 92 ms | 131.6 MB | — | 4.1 MB | 99 ms | 599 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 147 ms | 91 ms | 125.3 MB | — | 4.1 MB | 1.65 s | 312 KB |
| Common Lisp | SBCL executable image | 147 ms | 111 ms | 154.2 MB | — | 4.1 MB | 160 ms | 36.1 MB |
| TypeScript | Bun | 149 ms | 132 ms | 128.4 MB | — | 4.1 MB | — | 26 KB |
| JavaScript | Deno | 158 ms | 120 ms | 142.2 MB | 8 KB | 4.2 MB | — | 23 KB |
| Swift | SwiftUI, swiftc -O | 160 ms | 115 ms | 122.9 MB | — | 4.1 MB | 1.01 s | 117 KB |
| TypeScript | Deno | 162 ms | 120 ms | 142.7 MB | 8 KB | 4.2 MB | — | 26 KB |
| JavaScript | sharp (third-party, 9 packages) | 163 ms | 149 ms | 150.8 MB | — | 4.1 MB | 256 ms | 19.0 MB |
| C++ | wxWidgets (third-party, 1 package) | 163 ms | 119 ms | 133.0 MB | — | 4.1 MB | 1.12 s | 5.9 MB |
| TypeScript | sharp (third-party, 9 packages) | 164 ms | 148 ms | 150.1 MB | — | 4.1 MB | 256 ms | 19.0 MB |
| Rust | iced (third-party, 158 packages) | 176 ms | 125 ms | 140.7 MB | — | 4.1 MB | 388 ms | 10.8 MB |
| Rust | eframe/egui (third-party, 179 packages) | 178 ms | 146 ms | 150.8 MB | — | 4.1 MB | 412 ms | 13.7 MB |
| TypeScript | sharp (third-party, 9 packages) | 178 ms | 153 ms | 162.6 MB | 36 KB | 4.2 MB | 257 ms | 19.0 MB |
| JavaScript | sharp (third-party, 9 packages) | 179 ms | 150 ms | 161.6 MB | 36 KB | 4.2 MB | 254 ms | 19.0 MB |
| Common Lisp | SBCL --script | 185 ms | 135 ms | 176.4 MB | — | 4.1 MB | — | 27 KB |
| JavaScript | Node.js | 190 ms | 153 ms | 131.2 MB | — | 4.1 MB | — | 23 KB |
| C++ | Qt Widgets (third-party, 1 package) | 191 ms | 141 ms | 144.3 MB | — | 4.1 MB | 851 ms | 61 KB |
| JavaScript | sharp (third-party, 9 packages) | 215 ms | 186 ms | 154.2 MB | — | 4.1 MB | 272 ms | 19.0 MB |
| C | GTK 4 (third-party, 1 package) | 221 ms | 169 ms | 140.5 MB | — | 4.1 MB | 257 ms | 36 KB |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | 225 ms | 176 ms | 173.6 MB | — | 4.1 MB | 627 ms | 55.4 MB |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 229 ms | 178 ms | 167.0 MB | — | 4.1 MB | 309 ms | 74 KB |
| TypeScript | Node.js (type stripping) | 231 ms | 231 ms | 160.6 MB | — | 4.1 MB | — | 26 KB |
| TypeScript | sharp (third-party, 9 packages) | 248 ms | 250 ms | 184.6 MB | — | 4.1 MB | 270 ms | 19.0 MB |
| PHP | PHP + OPcache tracing JIT | 268 ms | 241 ms | 159.7 MB | — | 4.1 MB | — | 31 KB |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | 269 ms | 208 ms | 157.3 MB | — | 4.1 MB | 242 ms | 98.5 MB |
| C | libvips (third-party, 1 package) | 298 ms | 256 ms | 114.8 MB | — | 4.1 MB | 170 ms | 35 KB |
| Go | Fyne (third-party, 26 packages) | 317 ms | 271 ms | 155.4 MB | — | 4.1 MB | 1.44 s | 31.1 MB |
| C# | .NET MAUI 11 (Mac Catalyst), .NET 11 (CoreCLR JIT) (first-party, 6 packages) | 330 ms | 276 ms | 154.7 MB | 20 KB | 4.1 MB | 20.6 s | 75.6 MB |
| JavaScript | Electron (third-party, 13 packages) | 359 ms | 508 ms | 214.1 MB | 12 KB | 4.2 MB | 1.11 s | 575.1 MB |
| TypeScript | Electron (third-party, 13 packages) | 391 ms | 533 ms | 252.8 MB | — | 4.2 MB | 1.11 s | 575.1 MB |
| Java | AWT, OpenJDK HotSpot | 435 ms | 490 ms | 212.3 MB | — | 4.2 MB | 284 ms | 7 KB |
| C# | Avalonia (third-party, 25 packages) | 438 ms | 370 ms | 207.1 MB | — | 4.1 MB | 185 ms | 561.3 MB |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | 462 ms | 549 ms | 218.8 MB | — | 4.2 MB | 2.58 s | 5.7 MB |
| PHP | PHP (Zend VM, no JIT) | 493 ms | 452 ms | 155.7 MB | — | 4.1 MB | — | 31 KB |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | 495 ms | 418 ms | 208.5 MB | — | 4.1 MB | 187 ms | 561.3 MB |
| Java | SWT (third-party, 1 package) | 558 ms | 764 ms | 222.7 MB | — | 4.2 MB | 1.00 s | 2.6 MB |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | 680 ms | 1.04 s | 249.9 MB | — | 4.2 MB | 3.45 s | 32.4 MB |
| Common Lisp | McCLIM (third-party, 45 packages) | 759 ms | 747 ms | 218.7 MB | — | 4.1 MB | 1.59 s | 100.8 MB |
| Java | OpenJDK HotSpot | 808 ms | 636 ms | 214.8 MB | — | 4.2 MB | 265 ms | 7 KB |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | 815 ms | 755 ms | 224.1 MB | — | 4.2 MB | 1.04 s | 8.6 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 820 ms | 625 ms | 219.7 MB | — | 4.2 MB | 2.67 s | 5.7 MB |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 834 ms | 682 ms | 212.5 MB | — | 4.2 MB | 984 ms | 457 KB |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | 851 ms | 714 ms | 250.6 MB | — | 4.2 MB | 3.35 s | 6.1 MB |
| Python | CPython + ctypes (OS GUI API) | 1.02 s | 965 ms | 329.7 MB | — | 4.1 MB | — | 25 KB |
| R | magick + tcltk (third-party, 4 packages) | 1.10 s | 1.01 s | 465.6 MB | — | 4.1 MB | — | 4 KB |
| Python | PySide6 (third-party, 2 packages) | 1.15 s | 1.08 s | 353.4 MB | — | 4.1 MB | 28 ms | 344.0 MB |
| Python | CPython | 1.21 s | 1.11 s | 329.6 MB | — | 4.1 MB | — | 4 KB |
| Python | Pillow (third-party, 1 package) | 1.25 s | 1.13 s | 339.3 MB | — | 4.1 MB | 24 ms | 13.0 MB |
| R | Rscript | 1.25 s | 1.14 s | 472.2 MB | — | 4.1 MB | — | 4 KB |
| Perl | Prima (third-party, 1 package) | 2.74 s | 2.03 s | 194.4 MB | — | 4.1 MB | — | 5 KB |

### `orders-api` — Orders REST API with journal

| Language | Variant | req/s | p50 | p99 | CPU / 1k req | ready | restart | peak mem | bytes on wire |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Rust | actix-web (third-party, 105 packages) | 43883 | 0.1 ms | 0.6 ms | 33 ms | 6.7 ms | 6.7 ms | 5.7 MB | 3.0 MB |
| Fortran | GNU Fortran -O2 | 40057 | 0.2 ms | 0.7 ms | 13 ms | 6.7 ms | 11 ms | 6.1 MB | 2.7 MB |
| C++ | Drogon (third-party, 4 packages) | 38864 | 0.2 ms | 0.7 ms | 60 ms | 6.7 ms | 6.8 ms | 13.4 MB | 3.1 MB |
| C | Clang -O2 | 38584 | 0.2 ms | 0.7 ms | 13 ms | 6.7 ms | 6.7 ms | 3.8 MB | 2.7 MB |
| PHP | PHP + OPcache tracing JIT | 38137 | 0.2 ms | 0.7 ms | 21 ms | 44 ms | 45 ms | 32.9 MB | 2.7 MB |
| PHP | PHP (Zend VM, no JIT) | 38136 | 0.2 ms | 0.7 ms | 20 ms | 39 ms | 44 ms | 28.9 MB | 2.7 MB |
| Haskell | GHC -O2 | 37796 | 0.2 ms | 0.7 ms | 18 ms | 20 ms | 32 ms | 21.7 MB | 2.7 MB |
| C | GNU libmicrohttpd (third-party, 1 package) | 36912 | 0.2 ms | 0.7 ms | 14 ms | 6.7 ms | 6.7 ms | 4.6 MB | 3.0 MB |
| Rust | axum + tokio (third-party, 55 packages) | 35478 | 0.2 ms | 0.7 ms | 46 ms | 6.8 ms | 6.7 ms | 4.7 MB | 3.0 MB |
| JavaScript | Fastify (third-party, 50 packages) | 35346 | 0.2 ms | 0.8 ms | 53 ms | 85 ms | 88 ms | 112.4 MB | 3.0 MB |
| C++ | clang++ -O2 | 35276 | 0.2 ms | 0.7 ms | 39 ms | 6.6 ms | 6.7 ms | 5.2 MB | 2.7 MB |
| C++ | cpp-httplib (third-party, 1 package) | 35273 | 0.2 ms | 0.7 ms | 43 ms | 6.7 ms | 6.7 ms | 5.5 MB | 2.7 MB |
| Go | Echo (third-party, 1 package) | 35042 | 0.2 ms | 0.7 ms | 56 ms | 6.8 ms | 6.8 ms | 20.2 MB | 3.0 MB |
| JavaScript | Fastify (third-party, 50 packages) | 34975 | 0.2 ms | 0.9 ms | 55 ms | 50 ms | 51 ms | 82.8 MB | 3.0 MB |
| TypeScript | Fastify (third-party, 50 packages) | 34972 | 0.2 ms | 0.7 ms | 60 ms | 114 ms | 119 ms | 136.3 MB | 3.0 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 34771 | 0.2 ms | 0.7 ms | 46 ms | 6.7 ms | 6.7 ms | 4.9 MB | 2.7 MB |
| TypeScript | Fastify (third-party, 50 packages) | 34324 | 0.2 ms | 0.9 ms | 56 ms | 51 ms | 51 ms | 82.4 MB | 3.0 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 34037 | 0.2 ms | 0.7 ms | 47 ms | 6.6 ms | 6.7 ms | 5.1 MB | 2.7 MB |
| Perl | perl | 33915 | 0.2 ms | 0.7 ms | 29 ms | 32 ms | 64 ms | 11.4 MB | 2.7 MB |
| Go | Go (gc) go build | 33788 | 0.2 ms | 0.7 ms | 62 ms | 6.8 ms | 12 ms | 20.4 MB | 3.0 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 33513 | 0.2 ms | 0.7 ms | 63 ms | 6.7 ms | 12 ms | 20.0 MB | 3.0 MB |
| JavaScript | Fastify (third-party, 50 packages) | 32631 | 0.2 ms | 0.8 ms | 54 ms | 70 ms | 69 ms | 121.4 MB | 3.0 MB |
| TypeScript | Node.js (type stripping) | 32239 | 0.2 ms | 0.8 ms | 56 ms | 89 ms | 90 ms | 132.3 MB | 3.0 MB |
| JavaScript | Node.js | 32141 | 0.2 ms | 0.7 ms | 47 ms | 57 ms | 57 ms | 103.8 MB | 3.0 MB |
| Objective-C | Apple clang -O2 -fobjc-arc | 32071 | 0.2 ms | 0.7 ms | 82 ms | 13 ms | 19 ms | 10.5 MB | 2.7 MB |
| Lua | Pegasus (third-party, 6 packages) | 31461 | 0.2 ms | 0.7 ms | 31 ms | 25 ms | 51 ms | 9.2 MB | 2.8 MB |
| JavaScript | Bun | 30909 | 0.2 ms | 0.9 ms | 46 ms | 20 ms | 20 ms | 63.0 MB | 3.0 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 30584 | 0.2 ms | 0.9 ms | 111 ms | 13 ms | 13 ms | 28.8 MB | 3.2 MB |
| Go | Gin (third-party, 19 packages) | 30498 | 0.2 ms | 0.9 ms | 66 ms | 6.9 ms | 13 ms | 21.8 MB | 3.0 MB |
| Haskell | servant-server + Warp + lucid (third-party, 123 packages) | 30310 | 0.2 ms | 0.8 ms | 72 ms | 13 ms | 20 ms | 80.2 MB | 3.1 MB |
| JavaScript | Deno | 30294 | 0.2 ms | 0.8 ms | 43 ms | 26 ms | 26 ms | 100.8 MB | 3.0 MB |
| TypeScript | Deno | 30261 | 0.2 ms | 0.8 ms | 43 ms | 26 ms | 26 ms | 101.4 MB | 3.0 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 30130 | 0.2 ms | 0.9 ms | 111 ms | 13 ms | 13 ms | 27.6 MB | 3.0 MB |
| TypeScript | Fastify (third-party, 50 packages) | 29937 | 0.2 ms | 0.9 ms | 54 ms | 70 ms | 70 ms | 121.0 MB | 3.0 MB |
| TypeScript | Bun | 29869 | 0.2 ms | 0.9 ms | 45 ms | 20 ms | 19 ms | 63.1 MB | 3.0 MB |
| Swift | swiftc -O | 29261 | 0.2 ms | 0.8 ms | 103 ms | 12 ms | 13 ms | 9.4 MB | 2.7 MB |
| JavaScript | Express (third-party, 65 packages) | 27481 | 0.2 ms | 1.0 ms | 62 ms | 70 ms | 70 ms | 109.7 MB | 3.0 MB |
| TypeScript | Express (third-party, 65 packages) | 27369 | 0.2 ms | 0.9 ms | 70 ms | 99 ms | 102 ms | 134.9 MB | 3.0 MB |
| Swift | Hummingbird (third-party, 24 packages) | 26620 | 0.3 ms | 0.8 ms | 170 ms | 13 ms | 19 ms | 16.4 MB | 2.8 MB |
| JavaScript | Express (third-party, 65 packages) | 26613 | 0.2 ms | 1.1 ms | 71 ms | 39 ms | 39 ms | 81.2 MB | 3.0 MB |
| TypeScript | Express (third-party, 65 packages) | 26016 | 0.2 ms | 1.1 ms | 72 ms | 39 ms | 39 ms | 82.8 MB | 3.0 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 25511 | 0.2 ms | 1.0 ms | 182 ms | 57 ms | 64 ms | 87.9 MB | 3.0 MB |
| TypeScript | Express (third-party, 65 packages) | 24916 | 0.2 ms | 1.0 ms | 69 ms | 87 ms | 85 ms | 115.9 MB | 3.0 MB |
| JavaScript | Express (third-party, 65 packages) | 24635 | 0.2 ms | 1.0 ms | 69 ms | 87 ms | 86 ms | 113.7 MB | 3.0 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 24122 | 0.3 ms | 1.2 ms | 192 ms | 58 ms | 64 ms | 89.3 MB | 3.2 MB |
| Swift | Vapor (third-party, 29 packages) | 22317 | 0.3 ms | 0.8 ms | 171 ms | 13 ms | 20 ms | 17.0 MB | 3.0 MB |
| Java | OpenJDK HotSpot | 19881 | 0.3 ms | 1.4 ms | 320 ms | 57 ms | 64 ms | 160.2 MB | 2.8 MB |
| Common Lisp | SBCL executable image | 19758 | 0.3 ms | 1.3 ms | 98 ms | 20 ms | 20 ms | 116.4 MB | 2.7 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 19629 | 0.3 ms | 1.3 ms | 320 ms | 70 ms | 77 ms | 167.3 MB | 2.8 MB |
| Common Lisp | SBCL --script | 18664 | 0.3 ms | 1.6 ms | 107 ms | 64 ms | 70 ms | 116.0 MB | 2.7 MB |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | 17596 | 0.4 ms | 2.0 ms | 128 ms | 26 ms | 26 ms | 132.9 MB | 3.1 MB |
| Java | Spring Boot (third-party, 39 packages) | 12503 | 0.5 ms | 2.2 ms | 1.04 s | 734 ms | 749 ms | 251.0 MB | 2.9 MB |
| Kotlin | Spring Boot (third-party, 40 packages) | 12317 | 0.5 ms | 2.2 ms | 1.11 s | 788 ms | 817 ms | 309.3 MB | 2.9 MB |
| Java | Quarkus (third-party, 103 packages) | 12264 | 0.5 ms | 2.2 ms | 895 ms | 366 ms | 394 ms | 257.4 MB | 2.7 MB |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | 10569 | 0.6 ms | 3.0 ms | 868 ms | 145 ms | 161 ms | 199.3 MB | 2.7 MB |
| Python | CPython | 10341 | 0.7 ms | 1.2 ms | 129 ms | 32 ms | 38 ms | 25.7 MB | 3.2 MB |
| Python | Django on waitress (third-party, 5 packages) | 7701 | 1.0 ms | 1.7 ms | 172 ms | 106 ms | 108 ms | 49.0 MB | 3.1 MB |
| Python | Flask on waitress (third-party, 8 packages) | 7601 | 1.0 ms | 1.8 ms | 170 ms | 83 ms | 89 ms | 43.3 MB | 3.1 MB |
| Python | FastAPI + uvicorn (third-party, 17 packages) | 7480 | 1.0 ms | 1.5 ms | 165 ms | 153 ms | 159 ms | 60.1 MB | 3.0 MB |
| Perl | Dancer2 (third-party, 2 packages) | 4678 | 1.7 ms | 2.0 ms | 239 ms | 152 ms | 176 ms | 50.2 MB | 3.0 MB |
| Perl | Mojolicious (third-party, 1 package) | 4193 | 1.9 ms | 3.4 ms | 255 ms | 121 ms | 147 ms | 48.8 MB | 3.0 MB |
| PHP | Symfony (third-party, 25 packages) | 2617 | 2.9 ms | 5.3 ms | 398 ms | 140 ms | 273 ms | 34.2 MB | 3.3 MB |
| R | plumber (third-party, 20 packages) | 2133 | 3.4 ms | 7.4 ms | 572 ms | 338 ms | 490 ms | 151.0 MB | 2.9 MB |
| PHP | Laravel (third-party, 75 packages) | 917 | 8.6 ms | 13 ms | 1.14 s | 255 ms | 357 ms | 50.8 MB | 3.3 MB |
| R | Rscript | 657 | 13 ms | 30 ms | 778 ms | 190 ms | 350 ms | 101.5 MB | 2.7 MB |

### `invoice` — Invoice run with exact money

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 123 ms | 116 ms | 182.5 MB | 48 KB | 46.0 MB | 134 ms | 36 KB |
| Fortran | GNU Fortran -O2 | 233 ms | 226 ms | 194.1 MB | 16 KB | 46.0 MB | 366 ms | 51 KB |
| Go | Go (gc) go build | 265 ms | 380 ms | 219.2 MB | 52 KB | 46.0 MB | 82 ms | 2.5 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 266 ms | 401 ms | 217.9 MB | — | 46.0 MB | 67 ms | 1.6 MB |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | 290 ms | 283 ms | 288.3 MB | 28 KB | 46.0 MB | 1.84 s | 235 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 306 ms | 297 ms | 168.0 MB | 24 KB | 46.0 MB | 1.82 s | 328 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 317 ms | 309 ms | 168.1 MB | 48 KB | 46.0 MB | 298 ms | 512 KB |
| C++ | clang++ -O2 | 319 ms | 309 ms | 262.3 MB | 12 KB | 46.0 MB | 848 ms | 95 KB |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | 410 ms | 405 ms | 213.0 MB | 48 KB | 46.0 MB | 111 ms | 583 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 507 ms | 501 ms | 208.8 MB | — | 46.0 MB | 233 ms | 52 KB |
| TypeScript | Bun | 592 ms | 904 ms | 680.2 MB | — | 46.0 MB | — | 6 KB |
| Java | OpenJDK HotSpot | 623 ms | 1.48 s | 431.0 MB | 4 KB | 46.0 MB | 256 ms | 13 KB |
| JavaScript | Bun | 628 ms | 950 ms | 669.2 MB | 272 KB | 46.0 MB | — | 6 KB |
| Go | shopspring/decimal (third-party, 1 package) | 692 ms | 1.19 s | 446.3 MB | 4 KB | 46.0 MB | 104 ms | 2.9 MB |
| PHP | PHP + OPcache tracing JIT | 705 ms | 700 ms | 358.7 MB | — | 46.0 MB | — | 5 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 718 ms | 1.61 s | 846.2 MB | 4 KB | 46.0 MB | 2.45 s | 5.7 MB |
| Swift | swiftc -O | 763 ms | 755 ms | 361.5 MB | — | 46.0 MB | 1.14 s | 102 KB |
| TypeScript | Node.js (type stripping) | 801 ms | 1.17 s | 509.9 MB | — | 46.0 MB | — | 6 KB |
| TypeScript | Deno | 804 ms | 1.06 s | 429.0 MB | 8 KB | 46.0 MB | — | 6 KB |
| JavaScript | Deno | 814 ms | 1.08 s | 428.8 MB | 8 KB | 46.0 MB | — | 6 KB |
| JavaScript | Node.js | 851 ms | 1.14 s | 433.1 MB | — | 46.0 MB | — | 6 KB |
| Java | Jackson + Commons CSV (third-party, 6 packages) | 860 ms | 1.84 s | 427.6 MB | — | 46.0 MB | 988 ms | 3.3 MB |
| PHP | PHP (Zend VM, no JIT) | 863 ms | 849 ms | 354.3 MB | 32 KB | 46.0 MB | — | 5 KB |
| Kotlin | kotlin-csv (third-party, 5 packages) | 880 ms | 1.80 s | 718.5 MB | 36 KB | 46.0 MB | 3.13 s | 7.4 MB |
| Common Lisp | SBCL executable image | 1.02 s | 1.02 s | 339.6 MB | — | 46.0 MB | 162 ms | 36.0 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.06 s | 1.06 s | 239.1 MB | — | 46.0 MB | 1.20 s | 1.6 MB |
| Common Lisp | SBCL --script | 1.09 s | 1.08 s | 326.3 MB | — | 46.0 MB | — | 8 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.13 s | 1.13 s | 239.2 MB | — | 46.0 MB | 1.10 s | 1.6 MB |
| C# | CsvHelper (third-party, 1 package) | 1.20 s | 1.25 s | 301.7 MB | — | 46.0 MB | 169 ms | 382 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.22 s | 1.27 s | 289.0 MB | — | 46.0 MB | 246 ms | 84 KB |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | 1.25 s | 1.24 s | 384.0 MB | — | 46.0 MB | 361 ms | 104 KB |
| Python | CPython | 1.29 s | 1.29 s | 292.8 MB | — | 46.0 MB | — | 4 KB |
| Haskell | GHC -O2 | 1.31 s | 1.30 s | 750.0 MB | — | 46.0 MB | 1.15 s | 20.8 MB |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | 1.39 s | 1.46 s | 299.4 MB | — | 46.0 MB | 153 ms | 379 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.39 s | 1.47 s | 285.8 MB | 8 KB | 46.0 MB | 155 ms | 81 KB |
| TypeScript | csv-parse (third-party, 1 package) | 1.40 s | 1.87 s | 631.2 MB | — | 46.0 MB | 200 ms | 1.5 MB |
| JavaScript | csv-parse (third-party, 1 package) | 1.41 s | 1.89 s | 598.4 MB | — | 46.0 MB | 199 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 1.41 s | 1.96 s | 411.2 MB | 8 KB | 46.0 MB | 201 ms | 1.5 MB |
| JavaScript | csv-parse (third-party, 1 package) | 1.42 s | 1.97 s | 411.6 MB | 20 KB | 46.0 MB | 203 ms | 1.5 MB |
| JavaScript | csv-parse (third-party, 1 package) | 1.45 s | 1.90 s | 417.0 MB | 496 KB | 46.0 MB | 198 ms | 1.5 MB |
| TypeScript | csv-parse (third-party, 1 package) | 1.57 s | 2.18 s | 406.6 MB | — | 46.0 MB | 200 ms | 1.5 MB |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | 1.96 s | 1.95 s | 939.1 MB | — | 46.0 MB | 147 ms | 39.5 MB |
| Perl | perl | 1.98 s | 1.95 s | 458.7 MB | 56 KB | 46.0 MB | — | 5 KB |
| PHP | league/csv (third-party, 1 package) | 1.99 s | 1.97 s | 353.5 MB | 268 KB | 46.0 MB | 672 ms | 542 KB |
| Perl | Text::CSV_XS (third-party, 1 package) | 2.26 s | 2.25 s | 460.5 MB | 16 KB | 46.0 MB | — | 5 KB |
| Lua | Lua (PUC-Rio) | 2.36 s | 2.35 s | 341.5 MB | — | 46.0 MB | — | 5 KB |
| Python | pandas (third-party, 4 packages) | 2.58 s | 2.60 s | 700.9 MB | — | 46.0 MB | 25 ms | 108.1 MB |
| R | Rscript | 2.71 s | 2.69 s | 501.6 MB | — | 46.0 MB | — | 5 KB |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 2.98 s | 3.82 s | 710.0 MB | — | 46.0 MB | — | 6 KB |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 3.14 s | 3.13 s | 341.7 MB | — | 46.0 MB | — | 5 KB |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 7.82 s | 7.81 s | 444.4 MB | — | 46.0 MB | 534 ms | 61.7 MB |

### `log-analyzer` — Web log analysis

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 167 ms | 166 ms | 15.2 MB | — | — | 113 ms | 34 KB |
| C | cJSON + PCRE2 (third-party, 2 packages) | 196 ms | 195 ms | 15.7 MB | — | — | 194 ms | 638 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 233 ms | 233 ms | 15.5 MB | — | — | 1.78 s | 328 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 245 ms | 244 ms | 15.7 MB | — | — | 307 ms | 508 KB |
| Fortran | GNU Fortran -O2 | 483 ms | 482 ms | 10.1 MB | — | — | 350 ms | 51 KB |
| TypeScript | Bun | 496 ms | 531 ms | 152.3 MB | — | — | — | 4 KB |
| JavaScript | Bun | 496 ms | 531 ms | 152.4 MB | — | — | — | 4 KB |
| JavaScript | Deno | 643 ms | 669 ms | 192.9 MB | 8 KB | 8 KB | — | 4 KB |
| TypeScript | Deno | 646 ms | 672 ms | 193.1 MB | 20 KB | 20 KB | — | 4 KB |
| JavaScript | Node.js | 693 ms | 730 ms | 202.6 MB | — | — | — | 4 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 697 ms | 695 ms | 23.4 MB | — | — | 1.15 s | 1.6 MB |
| PHP | PHP + OPcache tracing JIT | 701 ms | 699 ms | 61.3 MB | — | — | — | 4 KB |
| TypeScript | Node.js (type stripping) | 721 ms | 777 ms | 236.0 MB | — | — | — | 4 KB |
| PHP | PHP (Zend VM, no JIT) | 775 ms | 773 ms | 57.3 MB | — | — | — | 4 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.02 s | 1.08 s | 71.5 MB | — | — | 240 ms | 87 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1.08 s | 1.08 s | 23.8 MB | — | — | 1.43 s | 2.5 MB |
| Java | OpenJDK HotSpot | 1.13 s | 1.60 s | 151.6 MB | — | 32 KB | 272 ms | 10 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 1.21 s | 1.67 s | 162.8 MB | — | 32 KB | 2.38 s | 5.7 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1.26 s | 1.31 s | 72.0 MB | — | — | 142 ms | 81 KB |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | 1.31 s | 1.30 s | 16.8 MB | — | — | 128 ms | 2.2 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 1.35 s | 1.37 s | 26.6 MB | — | — | 70 ms | 1.9 MB |
| Go | Go (gc) go build | 1.35 s | 1.37 s | 26.3 MB | — | — | 90 ms | 2.8 MB |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | 1.35 s | 1.35 s | 18.6 MB | — | — | — | 4 KB |
| Lua | Lua (PUC-Rio) | 1.49 s | 1.49 s | 18.1 MB | — | — | — | 4 KB |
| Python | CPython | 1.49 s | 1.49 s | 61.8 MB | — | — | — | 3 KB |
| Perl | perl | 1.69 s | 1.69 s | 53.9 MB | — | — | — | 3 KB |
| Common Lisp | SBCL executable image | 1.72 s | 1.71 s | 113.2 MB | — | — | 166 ms | 36.0 MB |
| Common Lisp | SBCL --script | 1.74 s | 1.74 s | 112.5 MB | — | — | — | 10 KB |
| Haskell | GHC -O2 | 2.07 s | 2.06 s | 147.8 MB | — | — | 837 ms | 20.7 MB |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | 2.41 s | 2.41 s | 116.9 MB | — | — | 372 ms | 42.6 MB |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | 2.73 s | 2.72 s | 429.9 MB | — | 8 KB | — | 3 KB |
| Python | pandas (third-party, 4 packages) | 3.81 s | 3.80 s | 568.5 MB | — | — | 25 ms | 108.1 MB |
| Objective-C | Apple clang -O2 -fobjc-arc | 3.81 s | 3.81 s | 33.3 MB | — | — | 210 ms | 52 KB |
| R | Rscript | 4.88 s | 4.88 s | 300.4 MB | — | 4 KB | — | 4 KB |
| Swift | swiftc -O | 6.49 s | 6.49 s | 25.0 MB | — | — | 1.22 s | 105 KB |
| C++ | clang++ -O2 | 7.92 s | 7.92 s | 14.5 MB | — | — | 1.17 s | 150 KB |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | 24.5 s | 24.5 s | 142.7 MB | — | — | 144 ms | 32.1 MB |

### `spreadsheet` — Spreadsheet formula engine

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 104 ms | 102 ms | 101.5 MB | — | — | 113 ms | 36 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 129 ms | 128 ms | 120.9 MB | — | — | 273 ms | 51 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 135 ms | 133 ms | 110.9 MB | — | — | 1.99 s | 377 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 137 ms | 136 ms | 111.0 MB | — | — | 407 ms | 543 KB |
| Fortran | GNU Fortran -O2 | 166 ms | 164 ms | 93.8 MB | — | — | 506 ms | 52 KB |
| C++ | clang++ -O2 | 174 ms | 172 ms | 160.7 MB | — | — | 673 ms | 76 KB |
| Go | Go (gc) go build | 265 ms | 410 ms | 204.5 MB | — | — | 82 ms | 2.5 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 267 ms | 412 ms | 204.6 MB | — | — | 66 ms | 1.6 MB |
| Swift | swiftc -O | 294 ms | 292 ms | 170.9 MB | — | — | 1.11 s | 117 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 365 ms | 369 ms | 108.0 MB | — | — | 1.06 s | 1.4 MB |
| TypeScript | Bun | 377 ms | 706 ms | 524.2 MB | — | — | — | 14 KB |
| JavaScript | Bun | 381 ms | 714 ms | 524.2 MB | — | — | — | 12 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 424 ms | 424 ms | 120.9 MB | — | — | 1.03 s | 1.4 MB |
| TypeScript | Deno | 440 ms | 695 ms | 334.5 MB | 20 KB | 20 KB | — | 14 KB |
| JavaScript | Deno | 442 ms | 685 ms | 327.0 MB | 20 KB | 20 KB | — | 12 KB |
| JavaScript | Node.js | 472 ms | 717 ms | 318.0 MB | — | — | — | 12 KB |
| TypeScript | Node.js (type stripping) | 499 ms | 754 ms | 353.1 MB | — | — | — | 14 KB |
| Java | OpenJDK HotSpot | 610 ms | 1.57 s | 349.9 MB | — | 32 KB | 316 ms | 29 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 650 ms | 1.74 s | 350.7 MB | — | 32 KB | 2.86 s | 5.7 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 693 ms | 717 ms | 150.8 MB | — | — | 194 ms | 98 KB |
| Common Lisp | SBCL executable image | 720 ms | 716 ms | 226.1 MB | — | — | 174 ms | 36.1 MB |
| Common Lisp | SBCL --script | 763 ms | 759 ms | 218.7 MB | — | — | — | 18 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 795 ms | 813 ms | 163.9 MB | — | — | 146 ms | 87 KB |
| PHP | PHP + OPcache tracing JIT | 932 ms | 930 ms | 336.8 MB | — | — | — | 15 KB |
| PHP | PHP (Zend VM, no JIT) | 1.19 s | 1.19 s | 331.2 MB | — | — | — | 15 KB |
| Haskell | GHC -O2 | 1.46 s | 1.45 s | 317.6 MB | — | — | 1.43 s | 21.2 MB |
| Lua | Lua (PUC-Rio) | 1.86 s | 1.85 s | 327.3 MB | — | — | — | 12 KB |
| Python | CPython | 2.36 s | 2.36 s | 355.7 MB | — | — | — | 10 KB |
| Perl | perl | 3.81 s | 3.80 s | 609.8 MB | — | — | — | 10 KB |
| R | Rscript | 10.1 s | 10.1 s | 711.6 MB | — | 4 KB | — | 10 KB |

### `chat-server` — Chat server, many connections

| Language | Variant | msg/s | p50 | p99 | CPU / 1k msg | ready | peak mem | bytes on wire |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| PHP | PHP (Zend VM, no JIT) | 4364938 | 33 ms | 51 ms | 11 ms | 38 ms | 36.9 MB | 16.0 MB |
| C++ | clang++ -O2 | 3895509 | 19 ms | 55 ms | 29 ms | 6.7 ms | 39.6 MB | 16.0 MB |
| PHP | PHP + OPcache tracing JIT | 2177359 | 33 ms | 109 ms | 10.0 ms | 38 ms | 39.5 MB | 16.0 MB |
| Kotlin | Kotlin/JVM (HotSpot) | 2160765 | 70 ms | 105 ms | 101 ms | 66 ms | 142.8 MB | 16.0 MB |
| Perl | perl | 2055777 | 59 ms | 116 ms | 17 ms | 13 ms | 90.0 MB | 16.0 MB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1929996 | 47 ms | 113 ms | 38 ms | 19 ms | 100.8 MB | 16.0 MB |
| Java | OpenJDK HotSpot | 1925585 | 92 ms | 122 ms | 107 ms | 60 ms | 147.5 MB | 16.0 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1886536 | 63 ms | 120 ms | 41 ms | 6.8 ms | 61.5 MB | 16.0 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 1816860 | 42 ms | 125 ms | 38 ms | 19 ms | 98.2 MB | 16.0 MB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 1794985 | 63 ms | 125 ms | 26 ms | 6.7 ms | 21.5 MB | 16.0 MB |
| Go | Go (gc) go build | 1750660 | 103 ms | 133 ms | 29 ms | 6.8 ms | 21.3 MB | 16.0 MB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 1685738 | 115 ms | 142 ms | 34 ms | 6.7 ms | 63.0 MB | 16.0 MB |
| R | Rscript | 1682224 | 107 ms | 141 ms | 48 ms | 206 ms | 138.9 MB | 16.0 MB |
| Haskell | GHC -O2 | 1645376 | 72 ms | 136 ms | 20 ms | 6.8 ms | 17.8 MB | 16.0 MB |
| C | Clang -O2 | 1577457 | 72 ms | 143 ms | 20 ms | 6.7 ms | 3.4 MB | 16.0 MB |
| JavaScript | Node.js | 1521412 | 82 ms | 157 ms | 25 ms | 44 ms | 55.2 MB | 16.0 MB |
| TypeScript | Node.js (type stripping) | 1471667 | 86 ms | 160 ms | 30 ms | 75 ms | 81.5 MB | 16.0 MB |
| Fortran | GNU Fortran -O2 | 1437055 | 84 ms | 156 ms | 22 ms | 6.7 ms | 2.8 MB | 16.0 MB |
| Common Lisp | SBCL --script | 1126538 | 96 ms | 171 ms | 175 ms | 37 ms | 1.1 GB | 16.0 MB |
| Common Lisp | SBCL executable image | 1076355 | 59 ms | 162 ms | 208 ms | 13 ms | 854.9 MB | 16.0 MB |
| JavaScript | Deno | 1029110 | 119 ms | 226 ms | 32 ms | 20 ms | 60.6 MB | 16.0 MB |
| TypeScript | Deno | 805008 | 123 ms | 293 ms | 37 ms | 20 ms | 60.7 MB | 16.0 MB |
| TypeScript | Bun | 434594 | 267 ms | 561 ms | 66 ms | 13 ms | 51.9 MB | 16.0 MB |
| JavaScript | Bun | 419251 | 301 ms | 584 ms | 67 ms | 13 ms | 51.7 MB | 16.0 MB |
| Objective-C | Apple clang -O2 -fobjc-arc | 180557 | 596 ms | 1.27 s | 259 ms | 7.4 ms | 29.3 MB | 16.0 MB |
| Swift | swiftc -O | 156136 | 615 ms | 1.40 s | 258 ms | 7.4 ms | 53.8 MB | 16.0 MB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 139743 | 605 ms | 1.35 s | 255 ms | 6.5 ms | 14.9 MB | 16.0 MB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 133822 | 701 ms | 1.65 s | 264 ms | 7.4 ms | 15.0 MB | 16.0 MB |
| Python | CPython | 77411 | 1.61 s | 3.19 s | 1.03 s | 19 ms | 46.8 MB | 16.0 MB |

### `backup-sync` — Backup sync of a folder tree

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Go | Go (gc) -ldflags="-s -w" -trimpath | 290 ms | 319 ms | 12.9 MB | 8 KB | 12.4 MB | 76 ms | 1.8 MB |
| Go | Go (gc) go build | 294 ms | 320 ms | 13.3 MB | 64 KB | 12.4 MB | 92 ms | 2.7 MB |
| TypeScript | Bun | 304 ms | 311 ms | 54.0 MB | 4 KB | 11.0 MB | — | 3 KB |
| JavaScript | Bun | 304 ms | 311 ms | 53.7 MB | — | 11.0 MB | — | 3 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 356 ms | 354 ms | 21.9 MB | — | — | 1.08 s | 1.7 MB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 361 ms | 352 ms | 22.0 MB | — | — | 1.08 s | 1.7 MB |
| JavaScript | Node.js | 363 ms | 376 ms | 74.2 MB | 72 KB | 12.4 MB | — | 3 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 380 ms | 378 ms | 58.7 MB | — | — | 139 ms | 78 KB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 381 ms | 379 ms | 57.1 MB | — | — | 166 ms | 79 KB |
| Python | CPython | 383 ms | 378 ms | 25.5 MB | 144 KB | 12.4 MB | — | 2 KB |
| TypeScript | Node.js (type stripping) | 395 ms | 433 ms | 100.1 MB | 64 KB | 12.4 MB | — | 3 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 438 ms | 435 ms | 6.3 MB | 8 KB | 12.4 MB | 208 ms | 470 KB |
| C | Clang -O2 | 440 ms | 434 ms | 4.7 MB | 72 KB | 12.4 MB | 72 ms | 34 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 450 ms | 437 ms | 6.3 MB | 76 KB | 12.4 MB | 1.62 s | 312 KB |
| Java | OpenJDK HotSpot | 460 ms | 955 ms | 90.5 MB | 56 KB | 12.4 MB | 259 ms | 6 KB |
| JavaScript | Deno | 514 ms | 533 ms | 86.3 MB | 12 KB | 11.0 MB | — | 3 KB |
| TypeScript | Deno | 517 ms | 535 ms | 86.4 MB | 64 KB | 11.0 MB | — | 3 KB |
| Perl | perl | 518 ms | 514 ms | 13.4 MB | 48 KB | 12.4 MB | — | 3 KB |
| PHP | PHP + OPcache tracing JIT | 530 ms | 527 ms | 34.9 MB | 12 KB | 12.4 MB | — | 3 KB |
| PHP | PHP (Zend VM, no JIT) | 532 ms | 527 ms | 31.0 MB | 20 KB | 12.4 MB | — | 3 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 541 ms | 1.13 s | 95.7 MB | 8 KB | 12.4 MB | 2.20 s | 5.7 MB |
| Fortran | GNU Fortran -O2 | 575 ms | 572 ms | 8.7 MB | 24 KB | 12.4 MB | 437 ms | 70 KB |
| C++ | clang++ -O2 | 607 ms | 604 ms | 7.8 MB | 124 KB | 12.4 MB | 506 ms | 62 KB |
| R | Rscript | 656 ms | 647 ms | 91.9 MB | 48 KB | 12.4 MB | — | 3 KB |
| Swift | swiftc -O | 776 ms | 773 ms | 14.8 MB | 44 KB | 12.4 MB | 888 ms | 91 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 816 ms | 813 ms | 28.1 MB | — | 12.4 MB | 227 ms | 52 KB |
| Common Lisp | SBCL executable image | 892 ms | 889 ms | 140.8 MB | 4 KB | 12.4 MB | 169 ms | 36.1 MB |
| Common Lisp | SBCL --script | 927 ms | 924 ms | 142.8 MB | — | 12.4 MB | — | 10 KB |
| Haskell | GHC -O2 | 1.29 s | 1.27 s | 153.3 MB | 64 KB | 12.4 MB | 751 ms | 25.4 MB |

### `sensor-decode` — Sensor packet stream decoder

| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | 145 ms | 143 ms | 1.4 MB | — | — | 69 ms | 33 KB |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | 152 ms | 152 ms | 1.6 MB | — | — | 1.41 s | 312 KB |
| Rust | rustc -C opt-level=3 (= cargo --release) | 153 ms | 152 ms | 1.7 MB | — | — | 188 ms | 449 KB |
| Objective-C | Apple clang -O2 -fobjc-arc | 153 ms | 152 ms | 5.9 MB | — | — | 225 ms | 50 KB |
| C++ | clang++ -O2 | 157 ms | 157 ms | 1.5 MB | — | — | 460 ms | 53 KB |
| Fortran | GNU Fortran -O2 | 179 ms | 178 ms | 2.0 MB | — | — | 213 ms | 35 KB |
| Go | Go (gc) -ldflags="-s -w" -trimpath | 191 ms | 191 ms | 4.2 MB | — | — | 64 ms | 1.5 MB |
| Go | Go (gc) go build | 191 ms | 191 ms | 4.2 MB | — | — | 79 ms | 2.4 MB |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 205 ms | 202 ms | 48.6 MB | — | — | 183 ms | 81 KB |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 212 ms | 212 ms | 6.9 MB | — | — | 1.02 s | 1.3 MB |
| JavaScript | Bun | 230 ms | 241 ms | 30.6 MB | — | — | — | 5 KB |
| TypeScript | Bun | 230 ms | 241 ms | 30.5 MB | — | — | — | 5 KB |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 234 ms | 233 ms | 6.9 MB | — | — | 968 ms | 1.3 MB |
| Java | OpenJDK HotSpot | 276 ms | 344 ms | 51.4 MB | — | 32 KB | 234 ms | 6 KB |
| TypeScript | Deno | 280 ms | 288 ms | 55.1 MB | 20 KB | 20 KB | — | 5 KB |
| JavaScript | Deno | 280 ms | 288 ms | 54.8 MB | 8 KB | 8 KB | — | 5 KB |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 283 ms | 287 ms | 43.1 MB | — | — | 158 ms | 80 KB |
| Kotlin | Kotlin/JVM (HotSpot) | 291 ms | 366 ms | 51.3 MB | — | 32 KB | 2.37 s | 5.7 MB |
| Common Lisp | SBCL executable image | 306 ms | 305 ms | 40.4 MB | — | — | 159 ms | 35.9 MB |
| Haskell | GHC -O2 | 317 ms | 309 ms | 16.4 MB | — | — | 640 ms | 19.1 MB |
| JavaScript | Node.js | 321 ms | 328 ms | 48.7 MB | — | — | — | 5 KB |
| Common Lisp | SBCL --script | 338 ms | 336 ms | 61.9 MB | — | — | — | 8 KB |
| TypeScript | Node.js (type stripping) | 363 ms | 396 ms | 80.3 MB | — | — | — | 5 KB |
| Swift | swiftc -O | 381 ms | 380 ms | 6.1 MB | — | — | 666 ms | 76 KB |
| PHP | PHP + OPcache tracing JIT | 1.66 s | 1.66 s | 30.1 MB | — | — | — | 7 KB |
| R | Rscript | 4.24 s | 4.23 s | 164.2 MB | — | 4 KB | — | 8 KB |
| PHP | PHP (Zend VM, no JIT) | 4.25 s | 4.24 s | 25.7 MB | — | — | — | 7 KB |
| Lua | Lua (PUC-Rio) | 5.39 s | 5.39 s | 2.3 MB | — | — | — | 5 KB |
| Python | CPython | 12.8 s | 12.8 s | 14.4 MB | — | — | — | 5 KB |
| Perl | perl | 22.6 s | 22.6 s | 5.4 MB | — | — | — | 5 KB |

### Running cost per 1M executions — General VM (4 vCPU, 16 GB)

Batch tasks: cost of running the program one million times. `http`: cost of serving one million requests. See [config/costs.json](../config/costs.json).

| Language | Variant | hello | primes | matmul | sort | wordfreq | fileio | image | http | json | csv | fswalk | gunzip | ui-window | ui-list | biz-desktop | biz-web | photo-edit | orders-api | invoice | log-analyzer | spreadsheet | chat-server | backup-sync | sensor-decode |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| C | Clang -O2 | $0.011 | $0.441 | $0.094 | $1.93 | $0.997 | $0.861 | $0.079 | $0.0002 | $0.684 | $0.548 | $0.297 | $2.50 | $1.06 | $1.07 | $1.95 | $0.0002 | $1.19 | $0.0002 | $1.55 | $2.22 | $1.36 | $0.0003 | $5.78 | $1.91 |
| C | GTK 4 (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $3.10 | $2.81 | $4.74 | — | $2.25 | — | — | — | — | — | — | — |
| C | libcurl (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.88 | — | — | — | — | — | — | — | — | — |
| C | GNU libmicrohttpd (third-party, 1 package) | — | — | — | — | — | — | — | $0.0002 | — | — | — | — | — | — | — | $0.0002 | — | $0.0002 | — | — | — | — | — | — |
| C | cJSON + PCRE2 (third-party, 2 packages) | — | — | — | — | — | — | — | — | $1.79 | — | — | — | — | — | — | — | — | — | — | $2.61 | — | — | — | — |
| C | libvips (third-party, 1 package) | — | — | — | — | — | — | $0.787 | — | — | — | — | — | — | — | — | — | $3.41 | — | — | — | — | — | — | — |
| C++ | clang++ -O2 | $0.038 | $0.534 | $0.107 | $0.498 | $1.52 | $1.14 | $0.116 | $0.0001 | $2.17 | $1.76 | $0.488 | $2.97 | $1.02 | $1.15 | $1.89 | $0.0006 | $1.36 | $0.0005 | $4.12 | $106 | $2.30 | $0.0004 | $8.05 | $2.09 |
| C++ | nlohmann/json + csv-parser (third-party, 2 packages) | — | — | — | — | — | — | — | — | $3.07 | $1.26 | — | — | — | — | — | — | — | — | $3.77 | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — | — | — | $0.0005 | — | — | — | — | — | — | — | $0.0006 | — | $0.0006 | — | — | — | — | — | — |
| C++ | cpp-httplib (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.90 | — | — | — | — | — | — | — | — | — |
| C++ | Qt Widgets (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $1.87 | $1.98 | $2.79 | — | $1.88 | — | — | — | — | — | — | — |
| C++ | OpenCV (third-party, 3 packages) | — | — | — | — | — | — | $0.108 | — | — | — | — | — | — | — | — | — | $1.58 | — | — | — | — | — | — | — |
| C++ | Drogon (third-party, 4 packages) | — | — | — | — | — | — | — | $0.0007 | — | — | — | — | — | — | — | $0.0008 | — | $0.0008 | — | — | — | — | — | — |
| C++ | wxWidgets (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $1.22 | $1.45 | $2.49 | — | $1.58 | — | — | — | — | — | — | — |
| Rust | rustc -C opt-level=3 (= cargo --release) | $0.039 | $0.552 | $0.113 | $0.379 | $1.25 | $0.858 | $0.101 | $0.0001 | $1.82 | $1.03 | $0.352 | $2.71 | $1.06 | $1.12 | $1.90 | $0.0007 | $1.23 | $0.0006 | $4.12 | $3.26 | $1.81 | $0.0035 | $5.81 | $2.03 |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | $0.036 | $0.565 | $0.106 | $0.376 | $1.22 | $0.861 | $0.105 | $0.0001 | $1.76 | $1.01 | $0.343 | $2.70 | $1.07 | $1.11 | $1.89 | $0.0007 | $1.22 | $0.0006 | $3.96 | $3.10 | $1.78 | $0.0034 | $5.82 | $2.02 |
| Rust | serde_json + csv + regex + rust_decimal (third-party, 18 packages) | — | — | — | — | — | — | — | — | $0.890 | $1.07 | — | — | — | — | — | — | — | — | $5.40 | — | — | — | — | — |
| Rust | regex 1.13.2 (Rust project), cargo --release (first-party, 5 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $17.39 | — | — | — | — |
| Rust | axum + tokio (third-party, 55 packages) | — | — | — | — | — | — | — | $0.0005 | — | — | — | — | — | — | — | $0.0007 | — | $0.0006 | — | — | — | — | — | — |
| Rust | eframe/egui (third-party, 179 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $1.65 | $1.78 | $1.95 | — | $1.95 | — | — | — | — | — | — | — |
| Rust | reqwest for customer A + the std row's Win32/AppKit GUI (third-party, 70 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.91 | — | — | — | — | — | — | — | — | — |
| Rust | image-rs (third-party, 7 packages) | — | — | — | — | — | — | $0.133 | — | — | — | — | — | — | — | — | — | $1.23 | — | — | — | — | — | — | — |
| Rust | actix-web (third-party, 105 packages) | — | — | — | — | — | — | — | $0.0003 | — | — | — | — | — | — | — | $0.0005 | — | $0.0004 | — | — | — | — | — | — |
| Rust | iced (third-party, 158 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $1.54 | $26.24 | $2.25 | — | $1.67 | — | — | — | — | — | — | — |
| Go | Go (gc) go build | $0.048 | $0.547 | $0.158 | $1.63 | $1.75 | $0.935 | $0.338 | $0.0005 | $1.91 | $1.16 | $0.471 | $2.55 | — | — | — | $0.0022 | — | $0.0008 | $5.07 | $18.24 | $5.47 | $0.0004 | $4.27 | $2.55 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | $0.055 | $0.545 | $0.157 | $1.63 | $1.74 | $0.945 | $0.343 | $0.0006 | $1.91 | $1.16 | $0.484 | $2.56 | — | — | — | $0.0022 | — | $0.0008 | $5.34 | $18.21 | $5.49 | $0.0003 | $4.25 | $2.54 |
| Go | Gin (third-party, 19 packages) | — | — | — | — | — | — | — | $0.0006 | — | — | — | — | — | — | — | $0.0022 | — | $0.0009 | — | — | — | — | — | — |
| Go | shopspring/decimal (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $15.89 | — | — | — | — | — |
| Go | Fyne (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $3.90 | $4.17 | $4.27 | — | $3.61 | — | — | — | — | — | — | — |
| Go | Echo (third-party, 1 package) | — | — | — | — | — | — | — | $0.0005 | — | — | — | — | — | — | — | $0.0021 | — | $0.0007 | — | — | — | — | — | — |
| Swift | swiftc -O | $0.040 | $1.03 | $0.626 | $2.36 | $3.01 | $0.890 | $0.227 | $0.0003 | $4.73 | $3.27 | $4.16 | $3.11 | $0.715 | $1.21 | $1.25 | $0.0020 | $1.07 | $0.0014 | $10.07 | $86.52 | $3.89 | $0.0034 | $10.30 | $5.07 |
| Swift | SwiftUI, swiftc -O | — | — | — | — | — | — | — | — | — | — | — | — | $1.15 | $8.08 | $3.36 | — | $1.54 | — | — | — | — | — | — | — |
| Swift | Vapor (third-party, 29 packages) | — | — | — | — | — | — | — | $0.0023 | — | — | — | — | — | — | — | — | — | $0.0023 | — | — | — | — | — | — |
| Swift | Alamofire for customer A + the std row's AppKit GUI (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $0.985 | — | — | — | — | — | — | — | — | — |
| Swift | Hummingbird (third-party, 24 packages) | — | — | — | — | — | — | — | $0.0022 | — | — | — | — | — | — | — | $0.0027 | — | $0.0023 | — | — | — | — | — | — |
| Objective-C | Apple clang -O2 -fobjc-arc | $0.047 | $0.552 | $0.112 | $13.74 | $4.20 | $0.888 | $0.105 | $0.0003 | $3.88 | $1.91 | $5.31 | $2.49 | $0.686 | $1.08 | $1.25 | $0.0012 | $0.766 | $0.0011 | $6.68 | $50.81 | $1.70 | $0.0035 | $10.84 | $2.03 |
| Fortran | GNU Fortran -O2 | $0.049 | $0.526 | $0.150 | $1.45 | $1.24 | $0.936 | $0.114 | $0.0002 | $1.13 | $0.735 | $0.494 | $3.31 | $0.782 | $1.06 | $1.10 | $0.0002 | $0.963 | $0.0002 | $3.02 | $6.43 | $2.19 | $0.0003 | $7.63 | $2.38 |
| Fortran | json-fortran + csv-fortran (third-party, 2 packages) | — | — | — | — | — | — | — | — | $8.35 | — | — | — | — | — | — | — | — | — | $16.51 | — | — | — | — | — |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | — | — | — | — | — | — | — | — | — | — | — | — | $3.23 | $2.91 | $4.32 | — | $2.37 | — | — | — | — | — | — | — |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | $0.213 | $0.961 | $0.427 | $1.79 | $2.23 | $1.58 | $0.472 | $0.0018 | $4.11 | $2.50 | $0.915 | $1.53 | — | — | — | $0.0026 | — | $0.0026 | $16.94 | $14.36 | $9.56 | $0.0005 | $5.06 | $2.70 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | $0.053 | $0.624 | $0.159 | $1.78 | $1.88 | $0.942 | $0.147 | $0.0010 | $1.68 | $1.37 | $0.435 | $1.32 | — | — | — | $0.0016 | — | $0.0015 | $14.16 | $9.27 | $4.92 | $0.0005 | $4.70 | $2.82 |
| C# | .NET MAUI 11 (Mac Catalyst), .NET 11 (CoreCLR JIT) (first-party, 6 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $3.03 | $112 | $8.74 | — | $3.68 | — | — | — | — | — | — | — |
| C# | CsvHelper (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $2.51 | — | — | — | — | — | — | — | — | $16.62 | — | — | — | — | — |
| C# | Avalonia (third-party, 25 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $4.47 | $5.58 | $6.86 | — | $4.93 | — | — | — | — | — | — | — |
| C# | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — | — | $0.791 | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | $0.260 | $0.873 | $0.546 | $1.67 | $3.19 | $1.47 | $0.516 | $0.0017 | $4.14 | $22.63 | $0.879 | $1.77 | — | — | — | $0.0027 | — | $0.0024 | $19.57 | $17.46 | $10.84 | $0.0005 | $5.04 | $3.82 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | $0.053 | $0.723 | $0.321 | $1.77 | $3.68 | $0.976 | $0.199 | $0.0013 | $1.68 | $13.97 | $0.435 | $1.56 | — | — | — | $0.0016 | — | $0.0015 | $15.10 | $14.45 | $5.65 | $0.0005 | $4.72 | $3.11 |
| Visual Basic .NET | CsvHelper (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $2.19 | — | — | — | — | — | — | — | — | $19.48 | — | — | — | — | — |
| Visual Basic .NET | Avalonia (third-party, 25 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $4.53 | $5.60 | $7.03 | — | $5.57 | — | — | — | — | — | — | — |
| Visual Basic .NET | Magick.NET-Q8 (third-party, 2 packages) | — | — | — | — | — | — | $0.825 | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — |
| Java | OpenJDK HotSpot | $0.272 | $1.01 | $1.10 | $6.22 | $3.59 | $1.58 | $0.967 | $0.0042 | $11.83 | $5.82 | $2.61 | $1.49 | $6.66 | $7.31 | $18.66 | $0.0040 | $8.49 | $0.0043 | $19.67 | $21.33 | $20.95 | $0.0014 | $12.73 | $4.58 |
| Java | AWT, OpenJDK HotSpot | — | — | — | — | — | — | — | — | — | — | — | — | $6.13 | $12.35 | $19.64 | — | $6.53 | — | — | — | — | — | — | — |
| Java | Jackson + Commons CSV (third-party, 6 packages) | — | — | — | — | — | — | — | — | $15.06 | $7.11 | — | — | — | — | — | — | — | — | $24.60 | — | — | — | — | — |
| Java | OkHttp (third-party, 4 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $16.69 | — | — | — | — | — | — | — | — | — |
| Java | Spring Boot (third-party, 39 packages) | — | — | — | — | — | — | — | $0.017 | — | — | — | — | — | — | — | $0.0099 | — | $0.014 | — | — | — | — | — | — |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot (first-party, 3 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $11.40 | $14.53 | $26.96 | — | $10.07 | — | — | — | — | — | — | — |
| Java | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — | — | $2.60 | — | — | — | — | — | — | — | — | — | $9.10 | — | — | — | — | — | — | — |
| Java | Quarkus (third-party, 103 packages) | — | — | — | — | — | — | — | $0.013 | — | — | — | — | — | — | — | $0.0085 | — | $0.012 | — | — | — | — | — | — |
| Java | SWT (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $7.73 | $8.59 | $15.12 | — | $10.18 | — | — | — | — | — | — | — |
| Kotlin | Kotlin/JVM (HotSpot) | $0.453 | $1.21 | $1.30 | $6.63 | $3.72 | $1.62 | $1.05 | $0.0045 | $16.52 | $7.84 | $3.04 | $2.08 | $6.79 | $7.72 | $16.59 | $0.0042 | $8.33 | $0.0043 | $21.43 | $22.26 | $23.25 | $0.0013 | $15.04 | $4.87 |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | — | — | — | — | — | — | — | — | — | — | — | — | $6.49 | $12.49 | $20.27 | — | $7.33 | — | — | — | — | — | — | — |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) (first-party, 2 packages) | — | — | — | — | — | — | — | — | $20.32 | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — |
| Kotlin | kotlin-csv (third-party, 5 packages) | — | — | — | — | — | — | — | — | — | $7.87 | — | — | — | — | — | — | — | — | $24.05 | — | — | — | — | — |
| Kotlin | OkHttp (third-party, 3 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $16.21 | — | — | — | — | — | — | — | — | — |
| Kotlin | Spring Boot (third-party, 40 packages) | — | — | — | — | — | — | — | $0.018 | — | — | — | — | — | — | — | $0.011 | — | $0.015 | — | — | — | — | — | — |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) (first-party, 48 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $13.20 | $17.45 | $30.51 | — | $13.81 | — | — | — | — | — | — | — |
| Kotlin | TwelveMonkeys imageio-pnm (third-party, 5 packages) | — | — | — | — | — | — | $2.62 | — | — | — | — | — | — | — | — | — | $9.52 | — | — | — | — | — | — | — |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) (first-party, 19 packages) | — | — | — | — | — | — | — | $0.013 | — | — | — | — | — | — | — | $0.010 | — | $0.012 | — | — | — | — | — | — |
| JavaScript | Node.js | $0.551 | $1.36 | $1.06 | $9.47 | $5.97 | $1.55 | $0.945 | $0.0007 | $2.34 | $3.07 | $1.13 | $1.90 | $1.51 | $2.39 | $2.36 | $0.0006 | $2.04 | $0.0006 | $15.17 | $9.73 | $9.56 | $0.0003 | $5.01 | $4.37 |
| JavaScript | Deno | $0.133 | $0.995 | $0.626 | $8.07 | $5.66 | $1.28 | $0.539 | $0.0007 | $2.61 | $2.99 | $1.73 | $1.61 | $1.12 | $1.78 | $1.67 | $0.0006 | $1.61 | $0.0006 | $14.37 | $8.92 | $9.13 | $0.0004 | $7.11 | $3.84 |
| JavaScript | Bun | $0.049 | $0.829 | $0.491 | $6.22 | $3.64 | $1.08 | $0.516 | $0.0006 | $1.60 | $2.16 | $0.507 | $1.60 | $0.832 | $1.12 | $1.31 | $0.0007 | $1.71 | $0.0006 | $12.66 | $7.09 | $9.51 | $0.0009 | $4.14 | $3.21 |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0008 | — | — | — | — | — | — | — | $0.0008 | — | $0.0008 | — | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0009 | — | — | — | — | — | — | — | $0.0009 | — | $0.0009 | — | — | — | — | — | — |
| JavaScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0009 | — | — | — | — | — | — | — | $0.0009 | — | $0.0009 | — | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $9.39 | — | — | — | — | — | — | — | — | $25.36 | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $8.80 | — | — | — | — | — | — | — | — | $26.31 | — | — | — | — | — |
| JavaScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $9.69 | — | — | — | — | — | — | — | — | $25.20 | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.92 | — | — | — | — | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.12 | — | — | — | — | — | — | — | — | — |
| JavaScript | axios (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.88 | — | — | — | — | — | — | — | — | — |
| JavaScript | Electron (third-party, 13 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $5.68 | $21.28 | $6.81 | — | $6.78 | — | — | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.49 | — | — | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.00 | — | — | — | — | — | — | — |
| JavaScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.98 | — | — | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0008 | — | — | — | — | — | — | — | $0.0007 | — | $0.0007 | — | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0007 | — | — | — | — | — | — | — | $0.0007 | — | $0.0007 | — | — | — | — | — | — |
| JavaScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0008 | — | — | — | — | — | — | — | $0.0008 | — | $0.0007 | — | — | — | — | — | — |
| TypeScript | Node.js (type stripping) | $1.00 | $1.83 | $1.53 | $9.97 | $6.48 | $2.00 | $1.51 | $0.0008 | $3.43 | $3.69 | $1.66 | $2.39 | $2.48 | $3.32 | $3.48 | $0.0007 | $3.09 | $0.0007 | $15.62 | $10.36 | $10.06 | $0.0004 | $5.77 | $5.28 |
| TypeScript | Deno | $0.139 | $0.961 | $0.624 | $8.00 | $5.68 | $1.25 | $0.537 | $0.0007 | $2.62 | $2.95 | $1.68 | $1.61 | $1.09 | $1.76 | $1.59 | $0.0006 | $1.61 | $0.0006 | $14.13 | $8.96 | $9.27 | $0.0005 | $7.13 | $3.84 |
| TypeScript | Bun | $0.048 | $0.822 | $0.438 | $6.16 | $3.62 | $0.998 | $0.425 | $0.0006 | $1.60 | $2.17 | $0.498 | $1.59 | $0.840 | $1.12 | $1.32 | $0.0007 | $1.76 | $0.0006 | $12.05 | $7.07 | $9.41 | $0.0009 | $4.15 | $3.21 |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0009 | — | — | — | — | — | — | — | $0.0008 | — | $0.0009 | — | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0009 | — | — | — | — | — | — | — | $0.0009 | — | $0.0009 | — | — | — | — | — | — |
| TypeScript | Express (third-party, 65 packages) | — | — | — | — | — | — | — | $0.0009 | — | — | — | — | — | — | — | $0.0010 | — | $0.0010 | — | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $10.71 | — | — | — | — | — | — | — | — | $29.11 | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $8.82 | — | — | — | — | — | — | — | — | $26.11 | — | — | — | — | — |
| TypeScript | csv-parse (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $9.74 | — | — | — | — | — | — | — | — | $24.90 | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.70 | — | — | — | — | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.09 | — | — | — | — | — | — | — | — | — |
| TypeScript | axios (third-party, 26 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.83 | — | — | — | — | — | — | — | — | — |
| TypeScript | Electron (third-party, 13 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $6.00 | $21.58 | $7.06 | — | $7.10 | — | — | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.34 | — | — | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.04 | — | — | — | — | — | — | — |
| TypeScript | sharp (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.98 | — | — | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0009 | — | — | — | — | — | — | — | $0.0007 | — | $0.0008 | — | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0007 | — | — | — | — | — | — | — | $0.0007 | — | $0.0007 | — | — | — | — | — | — |
| TypeScript | Fastify (third-party, 50 packages) | — | — | — | — | — | — | — | $0.0008 | — | — | — | — | — | — | — | $0.0008 | — | $0.0007 | — | — | — | — | — | — |
| Common Lisp | SBCL --script | $0.142 | $0.774 | $0.602 | $17.08 | $3.79 | $1.44 | $0.481 | $0.0004 | $4.49 | $3.54 | $2.66 | $6.05 | $1.06 | $1.44 | $2.28 | $0.0021 | $1.80 | $0.0014 | $14.34 | $23.21 | $10.13 | $0.0023 | $12.32 | $4.49 |
| Common Lisp | SBCL executable image | $0.138 | $0.681 | $0.496 | $17.33 | $3.70 | $1.36 | $0.297 | $0.0003 | $3.96 | $3.30 | $2.53 | $5.67 | $0.958 | $1.29 | $1.52 | $0.0020 | $1.48 | $0.0013 | $13.58 | $22.86 | $9.55 | $0.0028 | $11.86 | $4.06 |
| Common Lisp | yason + cl-csv + cl-ppcre ⚠ (third-party, 10 packages) | — | — | — | — | — | — | — | — | $11.92 | $90.57 | — | — | — | — | — | — | — | — | $104 | $32.09 | — | — | — | — |
| Common Lisp | Hunchentoot ⚠ (third-party, 18 packages) | — | — | — | — | — | — | — | $0.0017 | — | — | — | — | — | — | — | $0.0021 | — | $0.0017 | — | — | — | — | — | — |
| Common Lisp | Dexador + SB-ALIEN GUI (third-party, 30 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.76 | — | — | — | — | — | — | — | — | — |
| Common Lisp | McCLIM (third-party, 45 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $3.08 | $6.86 | $6.36 | — | $9.95 | — | — | — | — | — | — | — |
| Common Lisp | opticl 20220220-git ⚠ (third-party, 28 packages) | — | — | — | — | — | — | $0.734 | — | — | — | — | — | — | — | — | — | $2.35 | — | — | — | — | — | — | — |
| Haskell | GHC -O2 | $0.097 | $1.10 | $0.361 | $30.77 | $13.20 | $1.52 | $0.296 | $0.0002 | $6.15 | $2.16 | $0.893 | $4.67 | $0.842 | $1.20 | $1.42 | $0.0004 | $1.23 | $0.0002 | $17.35 | $27.42 | $19.33 | $0.0003 | $16.99 | $4.12 |
| Haskell | aeson + cassava + regex-tdfa (third-party, 53 packages) | — | — | — | — | — | — | — | — | $6.41 | $6.20 | — | — | — | — | — | — | — | — | $25.94 | $327 | — | — | — | — |
| Haskell | servant-server + Warp + lucid (third-party, 123 packages) | — | — | — | — | — | — | — | $0.0009 | — | — | — | — | — | — | — | $0.0014 | — | $0.0010 | — | — | — | — | — | — |
| Haskell | http-client (third-party, 22 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $1.39 | — | — | — | — | — | — | — | — | — |
| Haskell | GTK 4 via gi-gtk4 (third-party, 67 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $3.37 | $3.29 | $5.36 | — | $2.78 | — | — | — | — | — | — | — |
| Python | CPython | $0.152 | $2.77 | $5.04 | $11.01 | $7.89 | $25.07 | $4.48 | $0.0006 | $4.37 | $6.00 | $0.634 | $27.28 | $2.73 | $7.38 | $3.45 | $0.0019 | $14.74 | $0.0017 | $17.18 | $19.88 | $31.44 | $0.014 | $5.04 | $171 |
| Python | CPython + ctypes (OS GUI API) | — | — | — | — | — | — | — | — | — | — | — | — | $1.36 | $1.42 | $2.10 | — | $12.86 | — | — | — | — | — | — | — |
| Python | FastAPI + uvicorn (third-party, 17 packages) | — | — | — | — | — | — | — | $0.0024 | — | — | — | — | — | — | — | $0.0027 | — | $0.0022 | — | — | — | — | — | — |
| Python | Flask on waitress (third-party, 8 packages) | — | — | — | — | — | — | — | $0.0022 | — | — | — | — | — | — | — | $0.0028 | — | $0.0023 | — | — | — | — | — | — |
| Python | Django on waitress (third-party, 5 packages) | — | — | — | — | — | — | — | $0.0023 | — | — | — | — | — | — | — | $0.0037 | — | $0.0023 | — | — | — | — | — | — |
| Python | requests + tkinter (third-party, 5 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $3.86 | — | — | — | — | — | — | — | — | — |
| Python | PySide6 (third-party, 2 packages) | — | — | — | — | — | — | — | — | — | — | — | — | $3.00 | $3.36 | $4.61 | — | $14.35 | — | — | — | — | — | — | — |
| Python | pandas (third-party, 4 packages) | — | — | — | — | — | — | — | — | — | $6.38 | — | — | — | — | — | — | — | — | $34.61 | $50.73 | — | — | — | — |
| Python | Pillow (third-party, 1 package) | — | — | — | — | — | — | $5.04 | — | — | — | — | — | — | — | — | — | $15.02 | — | — | — | — | — | — | — |
| PHP | PHP (Zend VM, no JIT) | $0.473 | $5.26 | $2.86 | $5.48 | $4.79 | $5.91 | $2.54 | $0.0003 | $3.02 | $6.53 | $0.927 | $6.95 | $1.36 | $1.39 | $1.82 | $0.0003 | $6.02 | $0.0003 | $11.32 | $10.30 | $15.81 | $0.0001 | $7.03 | $56.59 |
| PHP | PHP + OPcache tracing JIT | $0.473 | $2.94 | $0.895 | $5.35 | $4.47 | $3.90 | $1.46 | $0.0003 | $3.04 | $6.15 | $0.947 | $4.81 | $1.41 | $1.45 | $1.87 | $0.0003 | $3.22 | $0.0003 | $9.33 | $9.32 | $12.40 | $0.0001 | $7.03 | $22.13 |
| PHP | Laravel (third-party, 75 packages) | — | — | — | — | — | — | — | $0.013 | — | — | — | — | — | — | — | $0.017 | — | $0.015 | — | — | — | — | — | — |
| PHP | Guzzle (third-party, 9 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.02 | — | — | — | — | — | — | — | — | — |
| PHP | league/csv (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $10.53 | — | — | — | — | — | — | — | — | $26.26 | — | — | — | — | — |
| PHP | Symfony (third-party, 25 packages) | — | — | — | — | — | — | — | $0.0031 | — | — | — | — | — | — | — | $0.0063 | — | $0.0053 | — | — | — | — | — | — |
| Perl | perl | $0.035 | $16.68 | $9.21 | $7.83 | $9.74 | $27.26 | $9.65 | $0.0003 | $27.22 | $20.00 | $0.523 | $0.822 | — | — | — | $0.0007 | — | $0.0004 | $26.00 | $22.50 | $50.72 | $0.0002 | $6.85 | $302 |
| Perl | Text::CSV_XS (third-party, 1 package) | — | — | — | — | — | — | — | — | — | $5.92 | — | — | — | — | — | — | — | — | $30.01 | — | — | — | — | — |
| Perl | Mojolicious (third-party, 1 package) | — | — | — | — | — | — | — | $0.0032 | — | — | — | — | — | — | — | $0.0037 | — | $0.0034 | — | — | — | — | — | — |
| Perl | Prima (third-party, 1 package) | — | — | — | — | — | — | — | — | — | — | — | — | $1.67 | $1.62 | $1.91 | — | $27.11 | — | — | — | — | — | — | — |
| Perl | libwww-perl + Prima (third-party, 19 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $2.95 | — | — | — | — | — | — | — | — | — |
| Perl | Imager (third-party, 1 package) | — | — | — | — | — | — | $10.01 | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — | — |
| Perl | Dancer2 (third-party, 2 packages) | — | — | — | — | — | — | — | $0.0031 | — | — | — | — | — | — | — | $0.0035 | — | $0.0032 | — | — | — | — | — | — |
| Lua | Lua (PUC-Rio) | $0.014 | $5.16 | $2.90 | $7.73 | $5.20 | $6.05 | $2.21 | — | $18.00 | $12.86 | — | $37.40 | — | — | — | — | — | — | $31.30 | $19.84 | $24.71 | — | — | $71.91 |
| Lua | lua-cjson + lrexlib-pcre2 + ftcsv (third-party, 4 packages) | — | — | — | — | — | — | — | — | $2.89 | $19.25 | — | — | — | — | — | — | — | — | $41.72 | $18.05 | — | — | — | — |
| Lua | Pegasus (third-party, 6 packages) | — | — | — | — | — | — | — | $0.0003 | — | — | — | — | — | — | — | $0.0007 | — | $0.0004 | — | — | — | — | — | — |
| R | Rscript | $0.972 | $3.95 | $3.14 | $3.84 | $21.83 | $246 | $2.39 | $0.0040 | $82.41 | $10.20 | $2.77 | $3.70 | $4.40 | $15.01 | $9.16 | $0.015 | $15.25 | $0.010 | $35.90 | $65.01 | $135 | $0.0006 | $8.62 | $56.43 |
| R | jsonlite ⚠ + readr + dplyr (third-party, 27 packages) | — | — | — | — | — | — | — | — | $90.20 | $9.58 | — | — | — | — | — | — | — | — | $50.91 | $36.24 | — | — | — | — |
| R | plumber (third-party, 20 packages) | — | — | — | — | — | — | — | $0.0062 | — | — | — | — | — | — | — | $0.0091 | — | $0.0076 | — | — | — | — | — | — |
| R | httr2 + tcltk (third-party, 13 packages) | — | — | — | — | — | — | — | — | — | — | — | — | — | — | $12.87 | — | — | — | — | — | — | — | — | — |
| R | magick + tcltk (third-party, 4 packages) | — | — | — | — | — | — | $3.34 | — | — | — | — | — | — | — | — | — | $13.48 | — | — | — | — | — | — | — |

## Code size, dependencies and cost to write

Summed over the tasks each language implements. Developer cost assumes 20 finished lines/hour + 0.5 h per task at the hourly rate in `config/costs.json`. AI cost assumes 3 generation attempts per task (prices: 2026-12-10, standard (non-batch, short-context) list prices per million tokens, from each vendor's pricing page (see 'source'). Prices change often - re-check before relying on them.).

| Language | Tasks | Code lines | Comment lines | Avg lines/task | Est. tokens | Imports (distinct) | 3rd-party deps | Developer cost | AI: Claude Opus 5.5 | AI: Claude Haiku 5.5 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| x86-64 Assembly | 24/24 | 19115 | 1459 | 796 | 157,893 | 105 | 0 | $87,098 | $12.46 | $0.312 |
| C | 24/24 | 8256 | 649 | 344 | 120,966 | 30 | 0 | $31,860 | $9.95 | $0.249 |
| C++ | 24/24 | 5811 | 496 | 242 | 99,448 | 50 | 0 | $24,204 | $8.49 | $0.212 |
| Rust | 24/24 | 5804 | 558 | 242 | 94,686 | 24 | 0 | $25,687 | $8.17 | $0.204 |
| Go | 24/24 | 4126 | 402 | 172 | 52,697 | 32 | 0 | $17,464 | $5.31 | $0.133 |
| Swift | 24/24 | 3809 | 508 | 159 | 69,031 | 8 | 0 | $15,184 | $6.42 | $0.161 |
| Objective-C | 24/24 | 4755 | 551 | 198 | 83,939 | 17 | 0 | $17,482 | $7.44 | $0.186 |
| Fortran | 24/24 | 13459 | 849 | 561 | 176,573 | 17 | 0 | $51,371 | $13.73 | $0.343 |
| C# | 24/24 | 2134 | 409 | 89 | 41,715 | 23 | 0 | $8,309 | $4.56 | $0.114 |
| Visual Basic .NET | 24/24 | 2431 | 430 | 101 | 43,788 | 26 | 0 | $8,013 | $4.71 | $0.118 |
| Java | 24/24 | 5008 | 720 | 209 | 90,470 | 83 | 0 | $18,893 | $7.88 | $0.197 |
| Kotlin | 24/24 | 2603 | 459 | 108 | 46,267 | 67 | 0 | $10,661 | $4.87 | $0.122 |
| JavaScript | 24/24 | 2697 | 478 | 112 | 63,282 | 7 | 0 | $9,545 | $6.03 | $0.151 |
| TypeScript | 24/24 | 3132 | 500 | 131 | 71,378 | 7 | 0 | $11,802 | $6.58 | $0.165 |
| Common Lisp | 24/24 | 3906 | 476 | 163 | 88,365 | 1 | 0 | $16,584 | $7.74 | $0.193 |
| Haskell | 24/24 | 4612 | 625 | 192 | 92,610 | 46 | 0 | $20,621 | $8.03 | $0.201 |
| Python | 24/24 | 1696 | 186 | 71 | 28,119 | 22 | 0 | $6,776 | $3.64 | $0.091 |
| PHP | 24/24 | 3741 | 538 | 156 | 74,208 | 0 | 0 | $10,948 | $6.77 | $0.169 |
| Perl | 20/24 | 1855 | 266 | 93 | 34,887 | 10 | 0 | $6,679 | $3.81 | $0.095 |
| Lua | 14/24 | 1349 | 169 | 96 | 20,934 | 0 | 0 | $4,467 | $2.43 | $0.061 |
| R | 24/24 | 1995 | 391 | 83 | 46,418 | 1 | 0 | $7,264 | $4.88 | $0.122 |

## Standard-library gaps

- **x86-64 Assembly** can do `ui-window` only on windows, linux: tier 3: Win32 user32 on Windows, Xlib (loaded with dlopen) on Linux; the macOS build is not supported (see README)
- **x86-64 Assembly** can do `ui-list` only on windows: tier 3 Win32 LISTBOX on Windows; Xlib (Linux's native API) has no list control and the task rules out a hand-made widget; the macOS build is not supported
- **x86-64 Assembly** can do `biz-desktop` only on windows: tier 3 Win32 on Windows; Linux's Xlib has no list control, text field or check box (a hand-drawn one would be a custom widget, which the task rules out), as in ui-list; the macOS build is not supported
- **C** can do `ui-list` only on windows, darwin: Linux: Xlib has no list control (or any widget); a list box needs Xt with Athena/Motif, which are separate libraries
- **C** can do `biz-desktop` only on windows, darwin: Linux: Xlib has no list control (or any widget), as in ui-list; a list box needs Xt with Athena/Motif, which are separate libraries
- **C++** can do `ui-list` only on windows, darwin: Linux: Xlib has no list control (or any widget); a list box needs Xt with Athena/Motif, which are separate libraries
- **C++** can do `biz-desktop` only on windows, darwin: Linux: Xlib has no list control (or any widget), as in ui-list; a list box needs Xt with Athena/Motif, which are separate libraries
- **Rust** can do `ui-list` only on windows, darwin: Rust's standard library has no GUI and every Rust GUI toolkit is a crate. Xlib, the only windowing API that ships on Linux, has no list control (Xaw/Motif lists are separate toolkits, and the task forbids a hand-written list widget)
- **Rust** can do `biz-desktop` only on windows, darwin: Linux: Xlib, the only windowing API that ships there, has no list control (or any widget); every Rust GUI toolkit is a crate
- **Go** can do `ui-window` only on windows: Go's standard library has no GUI toolkit; on Windows user32.dll is called through the syscall package, but on Linux (Xlib) and macOS (AppKit) Go can only call C through cgo, which needs an external C compiler and cannot share one source file with the Windows-only syscall DLL loader
- **Go** can do `ui-list` only on windows: Go's standard library has no GUI toolkit; on Windows user32.dll is called through the syscall package, but on Linux (Xlib) and macOS (AppKit) Go can only call C through cgo, which needs an external C compiler and cannot share one source file with the Windows-only syscall DLL loader
- **Go** can do `biz-desktop` only on windows: Go's standard library has no GUI toolkit; on Windows user32.dll is called through the syscall package, but on Linux (Xlib) and macOS (AppKit) Go can only call C through cgo, which needs an external C compiler and cannot share one source file with the Windows-only syscall DLL loader
- **Go** can do `photo-edit` only on windows: Go's standard library has no GUI toolkit; on Windows user32.dll and gdi32.dll are called through the syscall package, but on Linux (Xlib) and macOS (AppKit) Go can only call C through cgo, which needs an external C compiler and cannot share one source file with the Windows-only syscall DLL loader
- **Swift** can do `ui-list` only on windows, darwin: Linux: the only toolkit-free option is Xlib, which has no list control (or any widget); a list box needs Xt with Athena/Motif, separate libraries
- **Swift** can do `biz-desktop` only on windows, darwin: Linux: the only toolkit-free option is Xlib, which has no list control (or any widget), as in ui-list
- **Objective-C** can do `json` only on darwin: Linux: GNUstep Base 1.29's NSJSONSerialization rejects valid JSON (returns nil with no error) when a surrogate pair - a raw 4-byte UTF-8 character or an escaped \uD83D\uDE00 - lands on its 64-character internal boundary inside a string, e.g. a string of 63 ASCII characters followed by U+1F600; records-default.json contains such strings. The same source passes the small input there.
- **Fortran** can do `ui-list` only on windows, darwin: no list control on Linux: Fortran has no GUI library and Xlib (the tier-3 option) has no widgets
- **Fortran** can do `biz-desktop` only on windows, darwin: no list, edit or check-box controls on Linux: Fortran has no GUI library and Xlib (the tier-3 option) has no widgets
- **C#** can do `ui-window` only on windows: Windows Forms (tier 2) is Windows-only; Microsoft's cross-platform UI, .NET MAUI (the gui-maui variant), covers macOS but has no Linux target
- **C#** can do `ui-list` only on windows: Windows Forms (tier 2) is Windows-only; Microsoft's cross-platform UI, .NET MAUI (the gui-maui variant), covers macOS but has no Linux target
- **C#** can do `biz-desktop` only on windows: Windows Forms (tier 2) is Windows-only; Microsoft's cross-platform UI, .NET MAUI (the gui-maui variant), covers macOS but has no Linux target
- **C#** can do `photo-edit` only on windows: Windows Forms (tier 2) is Windows-only; Microsoft's cross-platform UI, .NET MAUI (the gui-maui variant), covers macOS but has no Linux target
- **Visual Basic .NET** can do `ui-window` only on windows: Windows Forms (tier 2) is Windows-only; .NET has no GUI toolkit for Linux or macOS
- **Visual Basic .NET** can do `ui-list` only on windows: Windows Forms (tier 2) is Windows-only; .NET has no GUI toolkit for Linux or macOS
- **Visual Basic .NET** can do `biz-desktop` only on windows: Windows Forms (tier 2) is Windows-only; .NET has no GUI toolkit for Linux or macOS
- **Visual Basic .NET** can do `photo-edit` only on windows: Windows Forms (tier 2) is Windows-only; .NET has no GUI toolkit for Linux or macOS
- **JavaScript** can do `ui-list` only on windows, darwin: Linux: Xlib, the only windowing library reachable through FFI without a third-party toolkit, has no list control (and the spec rules out a hand-made one)
- **JavaScript** can do `biz-desktop` only on windows, darwin: Linux: Xlib, the only windowing library reachable through FFI without a third-party toolkit, has no list or text-entry controls (as in ui-list)
- **TypeScript** can do `ui-list` only on windows, darwin: Linux: Xlib, the only windowing library reachable through FFI without a third-party toolkit, has no list control (and the spec rules out a hand-made one)
- **TypeScript** can do `biz-desktop` only on windows, darwin: Linux: Xlib, the only windowing library reachable through FFI without a third-party toolkit, has no list or text-entry controls (as in ui-list)
- **Common Lisp** can do `ui-list` only on windows, darwin: no list control on Linux: SBCL has no GUI toolkit and Xlib (the tier-3 option) has no widgets
- **Common Lisp** can do `biz-desktop` only on windows, darwin: no list, edit or check-box controls on Linux: SBCL has no GUI toolkit and Xlib (the tier-3 option) has no widgets
- **Haskell** can do `ui-list` only on windows, darwin: no list control on Linux: GHC ships no GUI toolkit and Xlib (the tier-3 option) has no widgets
- **Haskell** can do `biz-desktop` only on windows, darwin: no list, edit or check-box controls on Linux: GHC ships no GUI toolkit and Xlib (the tier-3 option) has no widgets
- **PHP** can do `ui-list` only on windows, darwin: Linux: Xlib, the only windowing API reachable through FFI without a toolkit, has no list control (and the spec rules out a hand-made one)
- **PHP** can do `biz-desktop` only on windows, darwin: Linux: Xlib, the only windowing API reachable through FFI without a toolkit, has no list or text-entry controls
- **Perl** can do `fswalk` only on linux, darwin: native Windows perl (Strawberry) implements readdir/stat with the ANSI code-page APIs: names outside the code page (e.g. Chinese on cp1252) come back as '?' and cannot be opened, and no core module wraps FindFirstFileW
- **Perl** cannot do `ui-window` with its standard library: no GUI toolkit in core Perl (Tk, Win32::GUI, Gtk are CPAN) and no FFI in core (Win32::API, FFI::Platypus are CPAN), so not even Win32/Xlib/AppKit can be called
- **Perl** cannot do `ui-list` with its standard library: no GUI toolkit in core Perl (Tk, Win32::GUI, Gtk are CPAN) and no FFI in core (Win32::API, FFI::Platypus are CPAN), so not even Win32/Xlib/AppKit can be called
- **Perl** cannot do `biz-desktop` with its standard library: no GUI toolkit in core Perl (Tk, Win32::GUI, Gtk are CPAN) and no FFI in core (Win32::API, FFI::Platypus are CPAN), so no window, list or form can be created on any OS
- **Perl** cannot do `photo-edit` with its standard library: no GUI toolkit in core Perl (Tk, Win32::GUI, Gtk are CPAN) and no FFI in core (Win32::API, FFI::Platypus are CPAN), so the image cannot be shown in a window on any OS
- **Perl** can do `backup-sync` only on linux, darwin: native Windows perl (Strawberry) implements readdir/stat/open with the ANSI code-page APIs: names outside the code page (e.g. 資料_1 on cp1252) come back as '?' and cannot be opened, and no core module wraps FindFirstFileW (as for fswalk)
- **Lua** cannot do `http` with its standard library: Lua's standard library (io, os, string, table, math, utf8, coroutine) has no networking at all; sockets need the third-party LuaSocket C module
- **Lua** cannot do `fswalk` with its standard library: Lua's standard library cannot list a directory: io/os only open, remove and rename paths by name. Directory enumeration needs the third-party LuaFileSystem C module (or io.popen of ls/dir, which is shelling out), and PUC Lua has no FFI to call opendir/FindFirstFileW
- **Lua** cannot do `ui-window` with its standard library: Lua's standard library has no GUI, and PUC Lua has no FFI to call user32/AppKit/Xlib; every GUI option (IUP, wxLua, LOVE, lua-ffi) is a third-party C module
- **Lua** cannot do `ui-list` with its standard library: Lua's standard library has no GUI, and PUC Lua has no FFI to call user32/AppKit/Xlib; every GUI option (IUP, wxLua, LOVE, lua-ffi) is a third-party C module
- **Lua** cannot do `biz-desktop` with its standard library: needs a GUI and a network client: Lua's standard library has neither (no GUI, no sockets), and PUC Lua has no FFI to reach user32/AppKit/Xlib or the OS socket API; IUP/wxLua and LuaSocket are third-party C modules
- **Lua** cannot do `biz-web` with its standard library: Lua's standard library has no networking at all (io, os, string, table, math, utf8, coroutine), so it cannot listen on a TCP port; a web server needs the third-party LuaSocket C module
- **Lua** cannot do `photo-edit` with its standard library: Lua's standard library has no GUI or image display, and PUC Lua has no FFI to call user32/AppKit/Xlib; every GUI option (IUP, wxLua, LOVE, lua-ffi) is a third-party C module
- **Lua** cannot do `orders-api` with its standard library: Lua's standard library has no networking at all (io, os, string, table, math, utf8, coroutine), so it cannot listen on a TCP port; an HTTP server needs the third-party LuaSocket C module
- **Lua** cannot do `chat-server` with its standard library: Lua's standard library has no networking at all (io, os, string, table, math, utf8, coroutine), so it cannot accept TCP connections; sockets need the third-party LuaSocket C module
- **Lua** cannot do `backup-sync` with its standard library: Lua's standard library cannot list a directory: io/os only open, remove and rename paths by name (as for fswalk). Directory enumeration needs the third-party LuaFileSystem C module, io.popen of ls/dir is shelling out, and PUC Lua has no FFI for opendir/FindFirstFileW

## GUI toolkit variants

Extra variants that run only the tasks listed, to compare a language's other UI systems. They appear in the per-task tables and have no overall geo-mean. Third-party packages are named; everything else ships with the language or the OS SDK.

| Language | Variant | Tasks | OS | Code lines | Third-party |
|---|---|---|---|---:|---|
| C | GTK 4 (MSYS2 UCRT64), GCC -O2 (MinGW-w64) | biz-desktop, photo-edit, ui-window, ui-list | windows, linux, darwin | 1216 | GTK 4.24.2 (system package: MSYS2 UCRT64 mingw-w64-ucrt-x86_64-gtk4 4.24.2-1, with its GLib 2.90.2, Pango, cairo and HarfBuzz) |
| C | libcurl 8.24.0 (curl-for-win DLL), GCC -O2 (MinGW-w64) | biz-desktop | windows, darwin, linux | 1218 | [10 packages](#packages-1) |
| C | GNU libmicrohttpd 1.0.11, GCC -O2 (MinGW-w64) | biz-web, orders-api, http | windows, linux, darwin | 1623 | libmicrohttpd 1.0.11 |
| C | cJSON 1.7.19 (last release over a year ago) + PCRE2 10.49, GCC -O2 (MinGW-w64, static) | json, log-analyzer | windows, linux, darwin | 531 | cJSON 1.7.19, PCRE2 10.49 |
| C | libvips 8.19.0, GCC -O2 (MinGW-w64) | image, photo-edit | windows, linux, darwin | 424 | [36 packages](#packages-2) |
| C++ | MFC, MSVC /O2 (static) | ui-window, ui-list, photo-edit, biz-desktop | windows | 1161 | none |
| C++ | nlohmann/json 3.12.0 (last release over a year ago) + csv-parser 5.9.1, g++ -O2 (MinGW-w64, static) | json, csv, invoice | windows, linux, darwin | 397 | nlohmann/json 3.12.0, vincentlaucsb/csv-parser 5.9.1 |
| C++ | cpp-httplib 0.70.0, g++ -O2 (MinGW-w64, static) | biz-web, orders-api, http | windows, linux, darwin | 1072 | cpp-httplib 0.70.0 |
| C++ | cpp-httplib 0.70.0 (client), g++ -O2 (MinGW-w64, static) | biz-desktop | windows, linux, darwin | 837 | cpp-httplib 0.70.0 |
| C++ | Qt 6.12.1 Widgets, MSVC /O2 | ui-window, ui-list, biz-desktop, photo-edit | windows, linux, darwin | 918 | Qt 6.12.1 (qtbase: Core, Gui, Widgets, Network) |
| C++ | OpenCV 5.1.0, g++ -O2 (MinGW-w64, static) | image, photo-edit | windows, linux, darwin | 418 | OpenCV 5.1.0 (core, imgproc, imgcodecs, geometry, flann; built from source), zlib 1.3.2 (OpenCV's bundled copy), HarfBuzz 14.2.1 (OpenCV's bundled copy) |
| C++ | Drogon 1.9.14, g++ -O2 (MinGW-w64, static) | biz-web, orders-api, http | windows, linux, darwin | 1141 | [4 packages](#packages-3) |
| C++ | wxWidgets 3.3.4 (wxMSW), MSVC /O2 | ui-window, ui-list, biz-desktop, photo-edit | windows, darwin, linux | 983 | wxWidgets 3.3.4 (base, net, core) |
| Rust | serde_json 1.0.157 + csv 1.4.0 (last release over a year ago) + rust_decimal 1.43.0, cargo --release | json, csv, invoice | windows, linux, darwin | 265 | [18 packages](#packages-4) |
| Rust | regex 1.13.2 (Rust project), cargo --release | log-analyzer | windows, linux, darwin | 101 | none |
| Rust | axum 0.8.9 + tokio 1.54.1 (multi-threaded runtime), cargo --release | biz-web, orders-api, http | windows, linux, darwin | 530 | [54 packages](#packages-5) |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | biz-desktop, photo-edit, ui-window, ui-list | windows, linux, darwin | 891 | [180 packages](#packages-6) |
| Rust | reqwest 0.13.5 (blocking, no TLS) for customer A + the std row's Win32/AppKit GUI, cargo --release | biz-desktop | windows, darwin | 1014 | [72 packages](#packages-7) |
| Rust | image-rs 0.25.10 (image crate, pnm codec only), cargo --release | image, photo-edit | windows, linux, darwin | 630 | [7 packages](#packages-8) |
| Rust | actix-web 4.22.0 (one single-threaded tokio runtime per worker), cargo --release | biz-web, orders-api, http | windows, linux, darwin | 553 | [104 packages](#packages-9) |
| Rust | iced 0.14.0 (winit + wgpu), cargo --release | biz-desktop, photo-edit, ui-window, ui-list | windows, linux, darwin | 937 | [165 packages](#packages-10) |
| Go | Gin 1.12 (net/http server underneath), go build | http, biz-web, orders-api | windows, linux, darwin | 641 | [19 packages](#packages-11) |
| Go | shopspring/decimal 1.6 (exact decimal money), go build | invoice | windows, linux, darwin | 199 | github.com/shopspring/decimal@v1.6.0 |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | ui-window, ui-list, photo-edit, biz-desktop | windows, linux, darwin | 686 | [25 packages](#packages-12) |
| Go | Echo 5.4 (net/http server underneath), go build | http, biz-web, orders-api | windows, linux, darwin | 627 | github.com/labstack/echo/v5@v5.4.7 |
| Swift | SwiftUI, swiftc -O | ui-window, ui-list, photo-edit, biz-desktop | darwin | 780 | none |
| Swift | Vapor 4.122.4 (SwiftNIO), swift build -c release | biz-web, orders-api, http | linux, darwin | 712 | [29 packages](#packages-13) |
| Swift | Alamofire 5.12.2 for customer A + the std row's AppKit GUI, swift build -c release | biz-desktop | darwin | 545 | alamofire@5.12.2 |
| Swift | Hummingbird 2.29.0 (SwiftNIO), swift build -c release | biz-web, orders-api, http | linux, darwin | 739 | [24 packages](#packages-14) |
| Fortran | json-fortran 9.3.1 + csv-fortran 4.0.1 (fpm 0.14.0), GNU Fortran -O2 | json, invoice | windows, linux, darwin | 734 | json-fortran 9.3.1, csv-fortran 4.0.1 |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | biz-desktop, photo-edit, ui-window, ui-list | windows, linux, darwin | 1556 | none |
| C# | WPF, .NET 11 (CoreCLR JIT) | ui-window, ui-list, photo-edit, biz-desktop | windows | 429 | none |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) | ui-window, ui-list, photo-edit, biz-desktop | windows | 551 | none |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) | ui-window, ui-list, photo-edit, biz-desktop | windows, darwin | 407 | none |
| C# | CsvHelper 34.1, .NET 11 (CoreCLR JIT) | csv, invoice | all | 117 | CsvHelper 34.1.0 |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-window, ui-list, photo-edit, biz-desktop | all | 468 | [25 packages](#packages-15) |
| C# | Magick.NET-Q8 15.1, .NET 11 (CoreCLR JIT) | image, photo-edit | all | 154 | Magick.NET-Q8-AnyCPU 15.1.2, Magick.NET.Core 15.1.2 |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | ui-window, ui-list, photo-edit, biz-desktop | windows | 478 | none |
| Visual Basic .NET | CsvHelper 34.1, .NET 11 (CoreCLR JIT) | csv, invoice | all | 159 | CsvHelper 34.1.0 |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-window, ui-list, photo-edit, biz-desktop | all | 517 | [25 packages](#packages-16) |
| Visual Basic .NET | Magick.NET-Q8 15.1, .NET 11 (CoreCLR JIT) | image, photo-edit | all | 169 | Magick.NET-Q8-AnyCPU 15.1.2, Magick.NET.Core 15.1.2 |
| Java | AWT, OpenJDK HotSpot | ui-window, ui-list, photo-edit, biz-desktop | all | 655 | none |
| Java | Jackson 2.23 + Commons CSV 1.14 (⚠ last release over a year ago), OpenJDK HotSpot | json, csv, invoice | all | 254 | [6 packages](#packages-17) |
| Java | OkHttp 5.5, Swing, OpenJDK HotSpot | biz-desktop | all | 438 | [4 packages](#packages-18) |
| Java | Spring Boot 4.2 (Spring MVC, embedded Tomcat 11), OpenJDK HotSpot | biz-web, orders-api, http | all | 500 | [39 packages](#packages-19) |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | ui-window, ui-list, photo-edit, biz-desktop | all | 759 | none |
| Java | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, OpenJDK HotSpot | image, photo-edit | all | 160 | [5 packages](#packages-20) |
| Java | Quarkus 4.0 (Quarkus REST on Vert.x), Java (HotSpot) | http, biz-web, orders-api | all | 531 | [103 packages](#packages-21) |
| Java | SWT 3.136 (Eclipse), OpenJDK HotSpot | ui-window, ui-list, photo-edit, biz-desktop | windows, linux, darwin | 591 | org.eclipse.platform:org.eclipse.swt.<platform>:3.136.0 |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | ui-window, ui-list, photo-edit, biz-desktop | all | 565 | none |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) | json | all | 68 | none |
| Kotlin | kotlin-csv 2.1, Kotlin/JVM (HotSpot) | csv, invoice | all | 139 | [5 packages](#packages-22) |
| Kotlin | OkHttp 5.5, Swing, Kotlin/JVM (HotSpot) | biz-desktop | all | 366 | com.squareup.okhttp3:okhttp-jvm:5.5.1, com.squareup.okio:okio-jvm:3.18.1, org.jetbrains:annotations:13.0 |
| Kotlin | Spring Boot 4.2 (Spring MVC, embedded Tomcat 11), Kotlin/JVM (HotSpot) | biz-web, orders-api, http | all | 399 | [40 packages](#packages-23) |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | ui-window, ui-list, photo-edit, biz-desktop | all | 624 | none |
| Kotlin | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, Kotlin/JVM (HotSpot) | image, photo-edit | all | 137 | [5 packages](#packages-24) |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) | http, biz-web, orders-api | all | 380 | none |
| JavaScript | Express 5.3.0, Node.js | http, biz-web, orders-api | all | 280 | [65 packages](#packages-25) |
| JavaScript | Express 5.3.0, Deno | http, biz-web, orders-api | all | 280 | [65 packages](#packages-26) |
| JavaScript | Express 5.3.0, Bun | http, biz-web, orders-api | all | 280 | [65 packages](#packages-27) |
| JavaScript | csv-parse 7.0.3, Node.js | csv, invoice | all | 167 | csv-parse@7.0.3 |
| JavaScript | csv-parse 7.0.3, Deno | csv, invoice | all | 167 | csv-parse@7.0.3 |
| JavaScript | csv-parse 7.0.3, Bun | csv, invoice | all | 167 | csv-parse@7.0.3 |
| JavaScript | axios 1.22.0, Node.js | biz-desktop | all | 397 | [26 packages](#packages-28) |
| JavaScript | axios 1.22.0, Deno | biz-desktop | all | 397 | [26 packages](#packages-29) |
| JavaScript | axios 1.22.0, Bun | biz-desktop | all | 397 | [26 packages](#packages-30) |
| JavaScript | Electron 45.7.0, Node.js | ui-window, ui-list, biz-desktop, photo-edit | windows, linux, darwin | 372 | [13 packages](#packages-31) |
| JavaScript | sharp 0.35.6, Node.js | photo-edit | all | 372 | [9 packages](#packages-32) |
| JavaScript | sharp 0.35.6, Deno | photo-edit | all | 372 | [9 packages](#packages-33) |
| JavaScript | sharp 0.35.6, Bun | photo-edit | all | 372 | [9 packages](#packages-34) |
| JavaScript | Fastify 5.12.9, Node.js | http, biz-web, orders-api | all | 253 | [50 packages](#packages-35) |
| JavaScript | Fastify 5.12.9, Deno | http, biz-web, orders-api | all | 253 | [50 packages](#packages-36) |
| JavaScript | Fastify 5.12.9, Bun | http, biz-web, orders-api | all | 253 | [50 packages](#packages-37) |
| TypeScript | Express 5.3.0, Node.js | http, biz-web, orders-api | all | 333 | [65 packages](#packages-38) |
| TypeScript | Express 5.3.0, Deno | http, biz-web, orders-api | all | 333 | [65 packages](#packages-39) |
| TypeScript | Express 5.3.0, Bun | http, biz-web, orders-api | all | 333 | [65 packages](#packages-40) |
| TypeScript | csv-parse 7.0.3, Node.js | csv, invoice | all | 196 | csv-parse@7.0.3 |
| TypeScript | csv-parse 7.0.3, Deno | csv, invoice | all | 196 | csv-parse@7.0.3 |
| TypeScript | csv-parse 7.0.3, Bun | csv, invoice | all | 196 | csv-parse@7.0.3 |
| TypeScript | axios 1.22.0, Node.js | biz-desktop | all | 488 | [26 packages](#packages-41) |
| TypeScript | axios 1.22.0, Deno | biz-desktop | all | 488 | [26 packages](#packages-42) |
| TypeScript | axios 1.22.0, Bun | biz-desktop | all | 488 | [26 packages](#packages-43) |
| TypeScript | Electron 45.7.0, Node.js | ui-window, ui-list, biz-desktop, photo-edit | windows, linux, darwin | 399 | [13 packages](#packages-44) |
| TypeScript | sharp 0.35.6, Node.js | photo-edit | all | 436 | [9 packages](#packages-45) |
| TypeScript | sharp 0.35.6, Deno | photo-edit | all | 436 | [9 packages](#packages-46) |
| TypeScript | sharp 0.35.6, Bun | photo-edit | all | 436 | [9 packages](#packages-47) |
| TypeScript | Fastify 5.12.9, Node.js | http, biz-web, orders-api | all | 305 | [50 packages](#packages-48) |
| TypeScript | Fastify 5.12.9, Deno | http, biz-web, orders-api | all | 305 | [50 packages](#packages-49) |
| TypeScript | Fastify 5.12.9, Bun | http, biz-web, orders-api | all | 305 | [50 packages](#packages-50) |
| Common Lisp | yason + cl-csv + cl-ppcre 2.1.2 ⚠ (Quicklisp 2026-11-29), SBCL image | json, csv, invoice, log-analyzer | all | 290 | [10 packages](#packages-51) |
| Common Lisp | Hunchentoot 1.3.1 ⚠ (Quicklisp 2026-11-29), SBCL image | biz-web, orders-api, http | all | 571 | [18 packages](#packages-52) |
| Common Lisp | Dexador (Quicklisp 2026-11-29) + SB-ALIEN GUI, SBCL image | biz-desktop | all | 594 | [30 packages](#packages-53) |
| Common Lisp | McCLIM (Quicklisp 2026-11-29, CLX backend), SBCL image | biz-desktop, photo-edit, ui-window, ui-list | linux, darwin | 611 | [45 packages](#packages-54) |
| Common Lisp | opticl 20220220-git ⚠ (Quicklisp 2026-11-29), SBCL image | image, photo-edit | all | 422 | [28 packages](#packages-55) |
| Haskell | aeson 2.3.3.0 + cassava 0.5.4.1 (last release over a year ago) + regex-tdfa 1.3.2.7, GHC -O2 (cabal) | json, csv, invoice, log-analyzer | windows, linux, darwin | 347 | [53 packages](#packages-56) |
| Haskell | servant-server 0.20.3.0 + Warp 3.4.22 + lucid 2.11 (threaded RTS, -N), GHC -O2 (cabal) | http, biz-web, orders-api | windows, linux, darwin | 467 | [131 packages](#packages-57) |
| Haskell | http-client 0.7.19 (last release over a year ago), GHC -O2 (cabal) | biz-desktop | windows, darwin | 721 | [24 packages](#packages-58) |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | ui-window, ui-list, photo-edit, biz-desktop | windows, linux, darwin | 813 | [67 packages](#packages-59) |
| Python | CPython + ctypes (OS GUI API) | ui-window, ui-list, photo-edit, biz-desktop | windows, darwin, linux | 1385 | none |
| Python | FastAPI 0.167 + uvicorn 0.56 (h11, asyncio), CPython | http, biz-web, orders-api | all | 274 | [17 packages](#packages-60) |
| Python | Flask 3.1 on waitress 3.0 (WSGI, 4 threads), CPython | http, biz-web, orders-api | all | 283 | [8 packages](#packages-61) |
| Python | Django 6.1 on waitress 3.0 (WSGI, 4 threads), CPython | http, biz-web, orders-api | all | 340 | [5 packages](#packages-62) |
| Python | requests 2.34 (HTTP client) + tkinter, CPython | biz-desktop | all | 176 | [5 packages](#packages-63) |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | ui-window, ui-list, photo-edit, biz-desktop | all | 347 | PySide6-Essentials==6.12.1, shiboken6==6.12.1 |
| Python | pandas 3.1 (+ NumPy 2.5), CPython | csv, invoice, log-analyzer | all | 149 | [4 packages](#packages-64) |
| Python | Pillow 13.0, CPython | image, photo-edit | all | 101 | Pillow==13.0.0 |
| PHP | Laravel 13.46.0 (php -S, OPcache, no JIT), PHP | http, biz-web, orders-api | windows, linux, darwin | 324 | [75 packages](#packages-65) |
| PHP | Guzzle 8.7.0, PHP (Zend VM, no JIT) | biz-desktop | windows, linux, darwin | 605 | [9 packages](#packages-66) |
| PHP | league/csv 9.31.1, PHP (Zend VM, no JIT) | csv, invoice | windows, linux, darwin | 158 | league/csv@9.31.1 |
| PHP | Imagick 3.8.1 ⚠ (Ubuntu: 3.7.0), PHP (Zend VM, no JIT) | image, photo-edit | windows, linux, darwin | 568 | Imagick 3.8.1 (PECL Windows build php_imagick-3.8.1-8.4-ts-vs17-x64.zip), ImageMagick 7.1.1-46 Q16 (DLLs in the same zip, with its bundled delegate libraries) |
| PHP | Symfony 7.4.26 (php -S, OPcache, no JIT), PHP | http, biz-web, orders-api | windows, linux, darwin | 388 | [25 packages](#packages-67) |
| Perl | Text::CSV_XS 1.65 (CPAN), perl | json, csv, invoice | all | 132 | Text::CSV_XS 1.65 |
| Perl | Mojolicious 9.55 (CPAN), perl | biz-web, orders-api, http | all | 408 | Mojolicious 9.55 |
| Perl | Prima 1.78 (CPAN), perl | biz-desktop, photo-edit, ui-window, ui-list | all | 368 | Prima 1.78 |
| Perl | libwww-perl 6.83 (LWP::UserAgent) + Prima 1.78 (CPAN), perl | biz-desktop | all | 234 | [19 packages](#packages-68) |
| Perl | Imager 1.041 (CPAN), perl | image | all | 47 | Imager 1.041 |
| Perl | Dancer2 2.3.0 (CPAN, HTTP::Server::PSGI), perl | biz-web, orders-api, http | all | 407 | Dancer2 2.3.0, Plack 1.0057 |
| Lua | lua-cjson 2.1.0.10 + lrexlib-pcre2 2.9.4 + ftcsv 1.5.0 (last release over a year ago) (LuaRocks), Lua (PUC-Rio) | json, csv, invoice, log-analyzer | all | 272 | [4 packages](#packages-69) |
| Lua | Pegasus 1.1.0 (LuaRocks), Lua (PUC-Rio) | biz-web, orders-api, http | all | 516 | [6 packages](#packages-70) |
| R | jsonlite 2.0.0 ⚠ + readr 2.2.0 + dplyr 1.2.1 (CRAN), Rscript | json, csv, invoice, log-analyzer | all | 173 | [27 packages](#packages-71) |
| R | plumber 1.3.3 (CRAN), Rscript | biz-web, orders-api, http | all | 478 | [20 packages](#packages-72) |
| R | httr2 1.3.0 (CRAN) + tcltk, Rscript | biz-desktop | all | 254 | [13 packages](#packages-73) |
| R | magick 2.9.1 (CRAN, ImageMagick) + tcltk, Rscript | image, photo-edit | all | 91 | [4 packages](#packages-74) |

<a id="packages-1"></a>
<details>
<summary>C &#183; libcurl 8.24.0 (curl-for-win DLL), GCC -O2 (MinGW-w64) (10 packages)</summary>

- `libcurl 8.24.0 (curl-for-win 8.24.0_1 DLL)`
- `LibreSSL 4.4.1`
- `zlib-ng (zlib 1.3.1 API)`
- `brotli 1.2.1`
- `zstd 1.6.0`
- `libpsl 0.23.3`
- `libssh2 1.11.1`
- `nghttp2 1.71.0`
- `ngtcp2 1.26.0`
- `nghttp3 1.19.0`

</details>

<a id="packages-2"></a>
<details>
<summary>C &#183; libvips 8.19.0, GCC -O2 (MinGW-w64) (36 packages)</summary>

- `libvips 8.19.0`
- `aom 3.15.3`
- `libarchive 3.8.11`
- `cairo 1.18.6`
- `cfitsio 4.7.0`
- `cgif 0.5.4`
- `libexif 0.6.26`
- `expat 2.11.0`
- `libffi 3.8.2`
- `fftw 3.3.11`
- `fontconfig 2.18.4`
- `freetype 2.15.0`
- `fribidi 1.0.18`
- `glib 2.91.0`
- `harfbuzz 15.2.0`
- `libheif 1.23.7`
- `highway 1.4.0`
- `libimagequant 2.4.1`
- `Little CMS 2.20`
- `matio 1.6.0`
- `mozjpeg 0826579`
- `nifti_clib 3.0.1`
- `openexr 3.1.13`
- `openjpeg 2.5.4`
- `pango 1.58.2`
- `pixman 0.46.4`
- `libpng 1.6.59`
- `LibRaw 0.22.3`
- `librsvg 2.63.4`
- `libtiff 4.7.2`
- `libultrahdr 2.0.2`
- `libwebp 1.6.0`
- `libxml2 2.15.4`
- `zlib-ng 2.3.3`
- `zstd 1.5.7`
- `libc++ and libunwind (the build's llvm-mingw runtime)`

</details>

<a id="packages-3"></a>
<details>
<summary>C++ &#183; Drogon 1.9.14, g++ -O2 (MinGW-w64, static) (4 packages)</summary>

- `drogon 1.9.14`
- `trantor 1.5.29`
- `jsoncpp 1.9.8`
- `zlib 1.4`

</details>

<a id="packages-4"></a>
<details>
<summary>Rust &#183; serde_json 1.0.157 + csv 1.4.0 (last release over a year ago) + rust_decimal 1.43.0, cargo --release (18 packages)</summary>

- `arrayvec@0.7.9`
- `autocfg@1.5.1`
- `csv@1.4.0`
- `csv-core@0.1.13`
- `itoa@1.0.19`
- `memchr@2.8.4`
- `num-traits@0.2.19`
- `proc-macro2@1.0.107`
- `quote@1.0.47`
- `rust_decimal@1.43.0`
- `ryu@1.0.23`
- `serde@1.0.230`
- `serde_core@1.0.230`
- `serde_derive@1.0.230`
- `serde_json@1.0.157`
- `syn@3.0.10`
- `unicode-ident@1.0.27`
- `zmij@1.0.23`

</details>

<a id="packages-5"></a>
<details>
<summary>Rust &#183; axum 0.8.9 + tokio 1.54.1 (multi-threaded runtime), cargo --release (54 packages)</summary>

- `atomic-waker@1.1.2`
- `axum@0.8.9`
- `axum-core@0.5.6`
- `bytes@1.12.2`
- `cfg-if@1.0.5`
- `form_urlencoded@1.2.3`
- `futures-core@0.3.34`
- `futures-task@0.3.34`
- `futures-util@0.3.34`
- `http@1.6.0`
- `http-body@1.1.0`
- `http-body-util@0.1.5`
- `httparse@1.10.1`
- `httpdate@1.0.3`
- `hyper@1.13.1`
- `hyper-util@0.1.22`
- `itoa@1.0.19`
- `lock_api@0.4.14`
- `log@0.4.35`
- `matchit@0.8.4`
- `memchr@2.8.4`
- `mime@0.3.18`
- `mio@1.2.5`
- `once_cell@1.21.4`
- `parking_lot@0.12.5`
- `parking_lot_core@0.9.12`
- `percent-encoding@2.3.2`
- `pin-project-lite@0.2.19`
- `proc-macro2@1.0.107`
- `quote@1.0.47`
- `ryu@1.0.23`
- `scopeguard@1.2.0`
- `serde@1.0.230`
- `serde_core@1.0.230`
- `serde_derive@1.0.230`
- `serde_json@1.0.157`
- `serde_path_to_error@0.1.20`
- `serde_urlencoded@0.7.1`
- `slab@0.4.12`
- `smallvec@1.16.6`
- `socket2@0.6.5`
- `syn@3.0.10`
- `sync_wrapper@1.0.3`
- `tokio@1.54.1`
- `tokio-macros@2.7.2`
- `tower@0.5.3`
- `tower-layer@0.3.3`
- `tower-service@0.3.3`
- `tracing@0.1.44`
- `tracing-core@0.1.36`
- `unicode-ident@1.0.27`
- `windows-link@0.2.1`
- `windows-sys@0.61.2`
- `zmij@1.0.23`

</details>

<a id="packages-6"></a>
<details>
<summary>Rust &#183; eframe/egui 0.38.0 (winit + wgpu), cargo --release (180 packages)</summary>

- `accesskit@0.25.2`
- `accesskit_consumer@0.39.3`
- `accesskit_windows@0.35.3`
- `accesskit_winit@0.34.3`
- `adler2@2.0.1`
- `ahash@0.8.17`
- `allocator-api2@0.2.22`
- `arboard@3.7.0`
- `arrayvec@0.7.9`
- `ash@0.38.0+1.3.281`
- `autocfg@1.5.1`
- `bit-set@0.10.0`
- `bit-vec@0.9.1`
- `bitflags@2.13.2`
- `bytemuck@1.25.2`
- `bytemuck_derive@1.12.1`
- `byteorder-lite@0.1.0`
- `cfg-if@1.0.5`
- `cfg_aliases@0.2.2`
- `clipboard-win@5.5.0`
- `codespan-reporting@0.13.1`
- `color@0.3.3`
- `crc32fast@1.5.6`
- `cursor-icon@1.2.0`
- `displaydoc@0.2.7`
- `document-features@0.2.12`
- `dpi@0.1.2`
- `ecolor@0.38.0`
- `eframe@0.38.0`
- `egui@0.38.0`
- `egui-wgpu@0.38.0`
- `egui-winit@0.38.0`
- `egui_system_font_provider@0.38.0`
- `either@1.19.0`
- `emath@0.38.0`
- `epaint@0.38.0`
- `epaint_default_fonts@0.38.0`
- `equivalent@1.0.3`
- `error-code@3.4.0`
- `euclid@0.22.14`
- `fdeflate@0.3.7`
- `fearless_simd@1.3.0`
- `fearless_simd_macros@0.1.0`
- `flate2@1.1.11`
- `foldhash@0.2.0`
- `font-types@0.12.7`
- `fontique@0.13.0`
- `form_urlencoded@1.2.3`
- `gl_generator@0.14.0`
- `glifo@0.5.0`
- `glow@0.17.0`
- `glutin_wgl_sys@0.6.1`
- `gpu-allocator@0.28.0`
- `guillotiere@0.7.0`
- `half@2.7.1`
- `harfrust@0.15.0`
- `hashbrown@0.16.1`
- `hashbrown@0.17.2`
- `icu_collections@2.4.0`
- `icu_locale_core@2.4.0`
- `icu_normalizer@2.4.0`
- `icu_normalizer_data@2.4.0`
- `icu_properties@2.4.0`
- `icu_properties_data@2.4.0`
- `icu_provider@2.4.0`
- `idna@1.1.0`
- `idna_adapter@1.2.2`
- `image@0.25.10`
- `indexmap@2.14.2`
- `itertools@0.15.0`
- `khronos-egl@6.0.0`
- `khronos_api@3.1.0`
- `kurbo@0.13.1`
- `libc@0.2.191`
- `libloading@0.8.9`
- `libm@0.2.16`
- `linebender_resource_handle@0.1.1`
- `litemap@0.8.3`
- `litrs@1.1.0`
- `lock_api@0.4.14`
- `log@0.4.35`
- `memmap2@0.9.12`
- `miniz_oxide@0.8.9`
- `miniz_oxide@0.9.1`
- `moxcms@0.8.1`
- `naga@30.0.2`
- `naga-types@30.0.2`
- `nohash-hasher@0.2.0`
- `num-traits@0.2.19`
- `once_cell@1.21.4`
- `ordered-float@5.5.1`
- `parking_lot@0.12.5`
- `parking_lot_core@0.9.12`
- `parlance@0.1.1`
- `peniko@0.6.1`
- `percent-encoding@2.3.2`
- `pin-project-lite@0.2.19`
- `png@0.18.1`
- `poll-promise@0.3.0`
- `pollster@1.0.3`
- `polycool@0.4.0`
- `potential_utf@0.1.6`
- `presser@0.3.1`
- `proc-macro2@1.0.107`
- `profiling@1.0.18`
- `pxfm@0.1.30`
- `quote@1.0.47`
- `range-alloc@0.1.5`
- `raw-window-handle@0.6.2`
- `read-fonts@0.46.0`
- `renderdoc-sys@1.1.0`
- `rustc-hash@1.1.0`
- `rustc-hash@2.1.4`
- `scopeguard@1.2.0`
- `self_cell@1.3.0`
- `simd-adler32@0.3.10`
- `skrifa@0.49.0`
- `smallvec@1.16.6`
- `smol_str@0.2.2`
- `spirv@0.4.0+sdk-1.4.341.0`
- `stable_deref_trait@1.2.1`
- `static_assertions@1.1.0`
- `syn@2.0.119`
- `syn@3.0.10`
- `synstructure@0.14.0`
- `sys-locale@0.3.2`
- `thiserror@2.0.21`
- `thiserror-impl@2.0.21`
- `tinystr@0.8.5`
- `tracing@0.1.44`
- `tracing-core@0.1.36`
- `type-map@0.5.1`
- `unicode-general-category@1.1.0`
- `unicode-ident@1.0.27`
- `unicode-properties@0.1.5`
- `unicode-script@0.5.9`
- `unicode-segmentation@1.14.0`
- `unicode-width@0.2.3`
- `url@2.5.9`
- `utf8_iter@1.1.0`
- `utf_types@1.0.0`
- `uuid@1.29.3`
- `vello_common@0.4.0`
- `vello_cpu@0.4.0`
- `version_check@0.9.5`
- `web-time@1.1.0`
- `webbrowser@1.2.8`
- `wgpu@30.0.2`
- `wgpu-core@30.0.2`
- `wgpu-core-deps-windows-linux-android@30.0.2`
- `wgpu-hal@30.0.2`
- `wgpu-naga-bridge@30.0.2`
- `wgpu-types@30.0.2`
- `windows@0.62.2`
- `windows-collections@0.3.2`
- `windows-core@0.62.2`
- `windows-future@0.3.2`
- `windows-implement@0.60.2`
- `windows-interface@0.59.3`
- `windows-link@0.2.1`
- `windows-numerics@0.3.1`
- `windows-result@0.4.1`
- `windows-strings@0.5.1`
- `windows-sys@0.52.0`
- `windows-sys@0.61.2`
- `windows-targets@0.52.6`
- `windows-threading@0.2.1`
- `windows_x86_64_msvc@0.52.6`
- `winit@0.30.13`
- `writeable@0.6.4`
- `xml-rs@0.8.29`
- `yoke@0.8.4`
- `yoke-derive@0.8.4`
- `zerocopy@0.8.66`
- `zerocopy-derive@0.8.66`
- `zerofrom@0.1.8`
- `zerofrom-derive@0.1.8`
- `zerotrie@0.2.5`
- `zerovec@0.11.9`
- `zerovec-derive@0.11.7`

</details>

<a id="packages-7"></a>
<details>
<summary>Rust &#183; reqwest 0.13.5 (blocking, no TLS) for customer A + the std row&#39;s Win32/AppKit GUI, cargo --release (72 packages)</summary>

- `atomic-waker@1.1.2`
- `base64@0.23.1`
- `bitflags@2.13.2`
- `bytes@1.12.2`
- `displaydoc@0.2.7`
- `form_urlencoded@1.2.3`
- `futures-channel@0.3.34`
- `futures-core@0.3.34`
- `futures-io@0.3.34`
- `futures-sink@0.3.34`
- `futures-task@0.3.34`
- `futures-util@0.3.34`
- `http@1.6.0`
- `http-body@1.1.0`
- `http-body-util@0.1.5`
- `httparse@1.10.1`
- `hyper@1.13.1`
- `hyper-util@0.1.22`
- `icu_collections@2.4.0`
- `icu_locale_core@2.4.0`
- `icu_normalizer@2.4.0`
- `icu_normalizer_data@2.4.0`
- `icu_properties@2.4.0`
- `icu_properties_data@2.4.0`
- `icu_provider@2.4.0`
- `idna@1.1.0`
- `idna_adapter@1.2.2`
- `ipnet@2.12.3`
- `itoa@1.0.19`
- `libc@0.2.191`
- `litemap@0.8.3`
- `log@0.4.35`
- `memchr@2.8.4`
- `mio@1.2.5`
- `once_cell@1.21.4`
- `percent-encoding@2.3.2`
- `pin-project-lite@0.2.19`
- `potential_utf@0.1.6`
- `proc-macro2@1.0.107`
- `quote@1.0.47`
- `reqwest@0.13.5`
- `slab@0.4.12`
- `smallvec@1.16.6`
- `socket2@0.6.5`
- `stable_deref_trait@1.2.1`
- `syn@3.0.10`
- `sync_wrapper@1.0.3`
- `synstructure@0.14.0`
- `tinystr@0.8.5`
- `tokio@1.54.1`
- `tower@0.5.3`
- `tower-http@0.6.11`
- `tower-layer@0.3.3`
- `tower-service@0.3.3`
- `tracing@0.1.44`
- `tracing-core@0.1.36`
- `try-lock@0.2.5`
- `unicode-ident@1.0.27`
- `url@2.5.9`
- `utf8_iter@1.1.0`
- `utf_types@1.0.0`
- `want@0.3.2`
- `windows-link@0.2.1`
- `windows-sys@0.61.2`
- `writeable@0.6.4`
- `yoke@0.8.4`
- `yoke-derive@0.8.4`
- `zerofrom@0.1.8`
- `zerofrom-derive@0.1.8`
- `zerotrie@0.2.5`
- `zerovec@0.11.9`
- `zerovec-derive@0.11.7`

</details>

<a id="packages-8"></a>
<details>
<summary>Rust &#183; image-rs 0.25.10 (image crate, pnm codec only), cargo --release (7 packages)</summary>

- `autocfg@1.5.1`
- `bytemuck@1.25.2`
- `byteorder-lite@0.1.0`
- `image@0.25.10`
- `moxcms@0.8.1`
- `num-traits@0.2.19`
- `pxfm@0.1.30`

</details>

<a id="packages-9"></a>
<details>
<summary>Rust &#183; actix-web 4.22.0 (one single-threaded tokio runtime per worker), cargo --release (104 packages)</summary>

- `actix-codec@0.5.4`
- `actix-http@3.22.5`
- `actix-macros@0.2.5`
- `actix-router@0.5.7`
- `actix-rt@2.16.0`
- `actix-server@2.10.0`
- `actix-service@2.0.3`
- `actix-utils@3.0.2`
- `actix-web-codegen@4.6.0`
- `actix-web@4.22.0`
- `bitflags@2.13.2`
- `bytes@1.12.2`
- `bytestring@1.6.1`
- `cfg-if@1.0.5`
- `convert_case@0.10.0`
- `core_detect@1.0.0`
- `deranged@0.5.9`
- `derive_more-impl@2.1.1`
- `derive_more@2.1.1`
- `displaydoc@0.2.7`
- `encoding_rs@0.8.44`
- `fnv@1.0.7`
- `foldhash@0.2.0`
- `form_urlencoded@1.2.3`
- `futures-core@0.3.34`
- `futures-sink@0.3.34`
- `futures-task@0.3.34`
- `futures-util@0.3.34`
- `hashify@0.3.2`
- `http@0.2.12`
- `httparse@1.10.1`
- `httpdate@1.0.3`
- `icu_collections@2.4.0`
- `icu_locale_core@2.4.0`
- `icu_normalizer@2.4.0`
- `icu_normalizer_data@2.4.0`
- `icu_properties@2.4.0`
- `icu_properties_data@2.4.0`
- `icu_provider@2.4.0`
- `idna@1.1.0`
- `idna_adapter@1.2.2`
- `impl-more@0.3.11`
- `itoa@1.0.19`
- `language-tags@0.3.2`
- `litemap@0.8.3`
- `local-waker@0.1.5`
- `lock_api@0.4.14`
- `log@0.4.35`
- `memchr@2.8.4`
- `mime@0.3.18`
- `mio@1.2.6`
- `multiversion_no_op@1.0.0`
- `num-conv@0.2.2`
- `once_cell@1.21.4`
- `parking_lot@0.12.5`
- `parking_lot_core@0.9.12`
- `percent-encoding@2.3.2`
- `pin-project-lite@0.2.19`
- `potential_utf@0.1.6`
- `powerfmt@0.2.1`
- `proc-macro2@1.0.107`
- `quote@1.0.47`
- `regex-lite@0.1.9`
- `ryu@1.0.23`
- `scopeguard@1.2.0`
- `serde@1.0.230`
- `serde_core@1.0.230`
- `serde_derive@1.0.230`
- `serde_json@1.0.157`
- `serde_urlencoded@0.7.1`
- `simdutf8@0.1.5`
- `slab@0.4.12`
- `smallvec@1.16.6`
- `socket2@0.6.7`
- `stable_deref_trait@1.2.1`
- `syn@2.0.119`
- `syn@3.0.10`
- `synstructure@0.14.0`
- `time-core@0.1.9`
- `time@0.3.55`
- `tinystr@0.8.5`
- `tokio-macros@2.7.2`
- `tokio-util@0.7.20`
- `tokio@1.54.1`
- `tracing-attributes@0.1.32`
- `tracing-core@0.1.37`
- `tracing@0.1.44`
- `unicode-ident@1.0.27`
- `unicode-segmentation@1.14.0`
- `unicode-xid@0.2.6`
- `url@2.5.9`
- `utf8_iter@1.1.0`
- `utf_types@1.0.0`
- `windows-link@0.2.1`
- `windows-sys@0.61.2`
- `writeable@0.6.4`
- `yoke-derive@0.8.4`
- `yoke@0.8.4`
- `zerofrom-derive@0.1.8`
- `zerofrom@0.1.8`
- `zerotrie@0.2.5`
- `zerovec-derive@0.11.7`
- `zerovec@0.11.9`
- `zmij@1.0.23`

</details>

<a id="packages-10"></a>
<details>
<summary>Rust &#183; iced 0.14.0 (winit + wgpu), cargo --release (165 packages)</summary>

- `arrayref@0.3.9`
- `arrayvec@0.7.9`
- `ash@0.38.0+1.3.281`
- `autocfg@1.5.1`
- `bit-set@0.8.0`
- `bit-vec@0.8.0`
- `bitflags@2.13.2`
- `bytemuck@1.25.2`
- `bytemuck_derive@1.12.1`
- `byteorder-lite@0.1.0`
- `bytes@1.12.2`
- `cfg-if@1.0.5`
- `cfg_aliases@0.2.2`
- `clipboard-win@5.5.0`
- `codespan-reporting@0.12.0`
- `core_maths@0.1.1`
- `cosmic-text@0.15.0`
- `cryoglyph@0.1.0`
- `cursor-icon@1.2.0`
- `document-features@0.2.12`
- `dpi@0.1.2`
- `equivalent@1.0.3`
- `error-code@3.4.0`
- `etagere@0.2.15`
- `euclid@0.22.14`
- `foldhash@0.1.5`
- `foldhash@0.2.0`
- `font-types@0.10.1`
- `font-types@0.12.7`
- `fontdb@0.23.0`
- `futures-channel@0.3.34`
- `futures-core@0.3.34`
- `futures-executor@0.3.34`
- `futures-io@0.3.34`
- `futures-macro@0.3.34`
- `futures-sink@0.3.34`
- `futures-task@0.3.34`
- `futures-util@0.3.34`
- `futures@0.3.34`
- `gl_generator@0.14.0`
- `glam@0.25.0`
- `glow@0.16.0`
- `glutin_wgl_sys@0.6.1`
- `gpu-alloc-types@0.3.1`
- `gpu-alloc@0.6.2`
- `gpu-allocator@0.27.0`
- `gpu-descriptor-types@0.2.0`
- `gpu-descriptor@0.3.2`
- `guillotiere@0.6.2`
- `half@2.7.1`
- `harfrust@0.3.2`
- `hashbrown@0.15.5`
- `hashbrown@0.16.1`
- `hashbrown@0.17.2`
- `hexf-parse@0.2.1`
- `iced@0.14.0`
- `iced_core@0.14.0`
- `iced_debug@0.14.0`
- `iced_futures@0.14.0`
- `iced_graphics@0.14.0`
- `iced_program@0.14.0`
- `iced_renderer@0.14.0`
- `iced_runtime@0.14.0`
- `iced_tiny_skia@0.14.1`
- `iced_wgpu@0.14.0`
- `iced_widget@0.14.2`
- `iced_winit@0.14.1`
- `image@0.25.10`
- `indexmap@2.15.0`
- `kamadak-exif@0.6.2`
- `khronos-egl@6.0.0`
- `khronos_api@3.1.0`
- `kurbo@0.10.4`
- `libc@0.2.191`
- `libloading@0.8.9`
- `libm@0.2.16`
- `lilt@0.8.2`
- `linebender_resource_handle@0.1.1`
- `litrs@1.1.0`
- `lock_api@0.4.14`
- `log@0.4.35`
- `lru@0.16.4`
- `memchr@2.8.4`
- `memmap2@0.9.12`
- `moxcms@0.8.2`
- `mutate_once@0.1.2`
- `naga@27.0.3`
- `num-traits@0.2.19`
- `once_cell@1.21.4`
- `ordered-float@5.5.1`
- `parking_lot@0.12.5`
- `parking_lot_core@0.9.12`
- `pin-project-lite@0.2.19`
- `presser@0.3.1`
- `proc-macro2@1.0.107`
- `profiling@1.0.18`
- `pxfm@0.2.1`
- `quote@1.0.47`
- `range-alloc@0.1.5`
- `rangemap@1.9.0`
- `raw-window-handle@0.6.2`
- `read-fonts@0.35.0`
- `read-fonts@0.41.0`
- `renderdoc-sys@1.1.0`
- `rustc-hash@1.1.0`
- `rustc-hash@2.1.4`
- `scopeguard@1.2.0`
- `self_cell@1.3.0`
- `skrifa@0.37.0`
- `skrifa@0.44.0`
- `slab@0.4.12`
- `slotmap@1.1.1`
- `smallvec@1.16.6`
- `smol_str@0.2.2`
- `softbuffer@0.4.8`
- `spirv@0.3.0+sdk-1.3.268.0`
- `static_assertions@1.1.0`
- `strict-num@0.1.1`
- `svg_fmt@0.4.5`
- `swash@0.2.10`
- `syn@2.0.119`
- `syn@3.0.10`
- `sys-locale@0.3.2`
- `thiserror-impl@1.0.69`
- `thiserror-impl@2.0.21`
- `thiserror@1.0.69`
- `thiserror@2.0.21`
- `tiny-skia-path@0.11.4`
- `tiny-skia@0.11.4`
- `tinyvec@1.13.3`
- `tracing-attributes@0.1.32`
- `tracing-core@0.1.37`
- `tracing@0.1.44`
- `ttf-parser@0.25.1`
- `unicode-bidi@0.3.18`
- `unicode-ident@1.0.27`
- `unicode-linebreak@0.1.5`
- `unicode-script@0.5.9`
- `unicode-segmentation@1.14.0`
- `unicode-width@0.2.3`
- `version_check@0.9.5`
- `web-time@1.1.0`
- `wgpu-core-deps-windows-linux-android@27.0.0`
- `wgpu-core@27.0.3`
- `wgpu-hal@27.0.4`
- `wgpu-types@27.0.1`
- `wgpu@27.0.1`
- `window_clipboard@0.5.1`
- `windows-core@0.58.0`
- `windows-implement@0.58.0`
- `windows-interface@0.58.0`
- `windows-link@0.2.1`
- `windows-result@0.2.0`
- `windows-strings@0.1.0`
- `windows-sys@0.52.0`
- `windows-sys@0.61.2`
- `windows-targets@0.52.6`
- `windows@0.58.0`
- `windows_x86_64_msvc@0.52.6`
- `winit@0.30.13`
- `xml-rs@0.8.29`
- `yazi@0.2.2`
- `zeno@0.3.3`
- `zerocopy-derive@0.8.66`
- `zerocopy@0.8.66`

</details>

<a id="packages-11"></a>
<details>
<summary>Go &#183; Gin 1.12 (net/http server underneath), go build (19 packages)</summary>

- `github.com/gabriel-vasile/mimetype@v1.4.12`
- `github.com/gin-contrib/sse@v1.1.0`
- `github.com/gin-gonic/gin@v1.12.0`
- `github.com/go-playground/locales@v0.14.1`
- `github.com/go-playground/universal-translator@v0.18.1`
- `github.com/go-playground/validator/v10@v10.30.1`
- `github.com/goccy/go-yaml@v1.19.2`
- `github.com/leodido/go-urn@v1.4.0`
- `github.com/mattn/go-isatty@v0.0.20`
- `github.com/pelletier/go-toml/v2@v2.2.4`
- `github.com/quic-go/qpack@v0.6.0`
- `github.com/quic-go/quic-go@v0.59.0`
- `github.com/ugorji/go/codec@v1.3.1`
- `go.mongodb.org/mongo-driver/v2@v2.5.0`
- `golang.org/x/crypto@v0.48.0`
- `golang.org/x/net@v0.51.0`
- `golang.org/x/sys@v0.41.0`
- `golang.org/x/text@v0.34.0`
- `google.golang.org/protobuf@v1.36.10`

</details>

<a id="packages-12"></a>
<details>
<summary>Go &#183; Fyne 2.8 (OpenGL via GLFW, cgo), go build (25 packages)</summary>

- `fyne.io/fyne/v2@v2.8.4`
- `fyne.io/systray@v1.12.3-0.20260810170012-af4e8e793ec4`
- `github.com/BurntSushi/toml@v1.6.0`
- `github.com/anthonynsimon/bild@v0.14.0`
- `github.com/clipperhouse/uax29/v2@v2.2.0`
- `github.com/fsnotify/fsnotify@v1.9.0`
- `github.com/fyne-io/image@v0.1.1`
- `github.com/fyne-io/oksvg@v0.2.1-0.20260918172519-a9af55fa95d9`
- `github.com/go-gl/gl@v0.0.0-20260331235117-4566fea9a276`
- `github.com/go-gl/glfw/v3.4/glfw@v0.1.0-pre.2`
- `github.com/go-text/render@v0.2.1`
- `github.com/go-text/typesetting@v0.3.5`
- `github.com/godbus/dbus/v5@v5.2.2`
- `github.com/jeandeaual/go-locale@v0.0.0-20250612000132-0ef82f21eade`
- `github.com/jsummers/gobmp@v0.0.0-20230614200233-a9de23ed2e25`
- `github.com/mattn/go-runewidth@v0.0.24`
- `github.com/nfnt/resize@v0.0.0-20180221191011-83c6a9932646`
- `github.com/nicksnyder/go-i18n/v2@v2.5.1`
- `github.com/srwiley/oksvg@v0.0.0-20221011165216-be6e8873101c`
- `github.com/srwiley/rasterx@v0.0.0-20220730225603-2ab79fcdd4ef`
- `github.com/yuin/goldmark@v1.8.2`
- `golang.org/x/image@v0.24.0`
- `golang.org/x/net@v0.35.0`
- `golang.org/x/sys@v0.30.0`
- `golang.org/x/text@v0.22.0`

</details>

<a id="packages-13"></a>
<details>
<summary>Swift &#183; Vapor 4.122.4 (SwiftNIO), swift build -c release (29 packages)</summary>

- `async-http-client@1.37.1`
- `async-kit@1.22.0`
- `console-kit@4.16.2`
- `multipart-kit@4.7.2`
- `routing-kit@4.9.3`
- `swift-algorithms@1.2.1`
- `swift-asn1@1.7.6`
- `swift-async-algorithms@1.1.7`
- `swift-atomics@1.3.1`
- `swift-certificates@1.22.0`
- `swift-collections@1.7.7`
- `swift-configuration@1.6.0`
- `swift-crypto@5.2.0`
- `swift-distributed-tracing@1.8.0`
- `swift-http-structured-headers@1.7.0`
- `swift-http-types@1.8.0`
- `swift-log@1.18.0`
- `swift-metrics@2.13.1`
- `swift-nio-extras@1.35.4`
- `swift-nio-http2@1.46.1`
- `swift-nio-ssl@2.38.1`
- `swift-nio-transport-services@1.28.0`
- `swift-nio@2.106.0`
- `swift-numerics@1.1.1`
- `swift-service-context@1.5.1`
- `swift-service-lifecycle@2.13.0`
- `swift-system@1.9.1`
- `vapor@4.122.4`
- `websocket-kit@2.16.2`

</details>

<a id="packages-14"></a>
<details>
<summary>Swift &#183; Hummingbird 2.29.0 (SwiftNIO), swift build -c release (24 packages)</summary>

- `async-http-client@1.37.1`
- `hummingbird@2.29.0`
- `swift-algorithms@1.2.1`
- `swift-asn1@1.7.6`
- `swift-async-algorithms@1.1.7`
- `swift-atomics@1.3.1`
- `swift-certificates@1.22.0`
- `swift-collections@1.7.7`
- `swift-configuration@1.6.0`
- `swift-crypto@5.2.0`
- `swift-distributed-tracing@1.8.0`
- `swift-http-structured-headers@1.7.0`
- `swift-http-types@1.8.0`
- `swift-log@1.18.0`
- `swift-metrics@2.13.1`
- `swift-nio-extras@1.35.4`
- `swift-nio-http2@1.46.1`
- `swift-nio-ssl@2.38.1`
- `swift-nio-transport-services@1.28.0`
- `swift-nio@2.106.0`
- `swift-numerics@1.1.1`
- `swift-service-context@1.5.1`
- `swift-service-lifecycle@2.13.0`
- `swift-system@1.9.1`

</details>

<a id="packages-15"></a>
<details>
<summary>C# &#183; Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) (25 packages)</summary>

- `Avalonia 12.2.1`
- `Avalonia.Angle.Windows.Natives 2.1.27548.20260419`
- `Avalonia.BuildServices 12.0.0`
- `Avalonia.Desktop 12.2.1`
- `Avalonia.FreeDesktop 12.2.1`
- `Avalonia.FreeDesktop.AtSpi 12.2.1`
- `Avalonia.HarfBuzz 12.2.1`
- `Avalonia.Native 12.2.1`
- `Avalonia.Remote.Protocol 12.2.1`
- `Avalonia.Skia 12.2.1`
- `Avalonia.Themes.Fluent 12.2.1`
- `Avalonia.Win32 12.2.1`
- `Avalonia.X11 12.2.1`
- `HarfBuzzSharp 8.3.1.3`
- `HarfBuzzSharp.NativeAssets.Linux 8.3.1.3`
- `HarfBuzzSharp.NativeAssets.WebAssembly 8.3.1.3`
- `HarfBuzzSharp.NativeAssets.Win32 8.3.1.3`
- `HarfBuzzSharp.NativeAssets.macOS 8.3.1.3`
- `MicroCom.Runtime 0.11.7`
- `SkiaSharp 3.119.4`
- `SkiaSharp.NativeAssets.Linux 3.119.4`
- `SkiaSharp.NativeAssets.WebAssembly 3.119.4`
- `SkiaSharp.NativeAssets.Win32 3.119.4`
- `SkiaSharp.NativeAssets.macOS 3.119.4`
- `Tmds.DBus.Protocol 0.94.1`

</details>

<a id="packages-16"></a>
<details>
<summary>Visual Basic .NET &#183; Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) (25 packages)</summary>

- `Avalonia 12.2.1`
- `Avalonia.Angle.Windows.Natives 2.1.27548.20260419`
- `Avalonia.BuildServices 12.0.0`
- `Avalonia.Desktop 12.2.1`
- `Avalonia.FreeDesktop 12.2.1`
- `Avalonia.FreeDesktop.AtSpi 12.2.1`
- `Avalonia.HarfBuzz 12.2.1`
- `Avalonia.Native 12.2.1`
- `Avalonia.Remote.Protocol 12.2.1`
- `Avalonia.Skia 12.2.1`
- `Avalonia.Themes.Fluent 12.2.1`
- `Avalonia.Win32 12.2.1`
- `Avalonia.X11 12.2.1`
- `HarfBuzzSharp 8.3.1.3`
- `HarfBuzzSharp.NativeAssets.Linux 8.3.1.3`
- `HarfBuzzSharp.NativeAssets.WebAssembly 8.3.1.3`
- `HarfBuzzSharp.NativeAssets.Win32 8.3.1.3`
- `HarfBuzzSharp.NativeAssets.macOS 8.3.1.3`
- `MicroCom.Runtime 0.11.7`
- `SkiaSharp 3.119.4`
- `SkiaSharp.NativeAssets.Linux 3.119.4`
- `SkiaSharp.NativeAssets.WebAssembly 3.119.4`
- `SkiaSharp.NativeAssets.Win32 3.119.4`
- `SkiaSharp.NativeAssets.macOS 3.119.4`
- `Tmds.DBus.Protocol 0.94.1`

</details>

<a id="packages-17"></a>
<details>
<summary>Java &#183; Jackson 2.23 + Commons CSV 1.14 (⚠ last release over a year ago), OpenJDK HotSpot (6 packages)</summary>

- `com.fasterxml.jackson.core:jackson-databind:2.23.0`
- `com.fasterxml.jackson.core:jackson-core:2.23.0`
- `com.fasterxml.jackson.core:jackson-annotations:2.23`
- `org.apache.commons:commons-csv:1.14.1`
- `commons-io:commons-io:2.20.0`
- `commons-codec:commons-codec:1.19.0`

</details>

<a id="packages-18"></a>
<details>
<summary>Java &#183; OkHttp 5.5, Swing, OpenJDK HotSpot (4 packages)</summary>

- `com.squareup.okhttp3:okhttp-jvm:5.5.1`
- `com.squareup.okio:okio-jvm:3.18.1`
- `org.jetbrains.kotlin:kotlin-stdlib:2.1.21`
- `org.jetbrains:annotations:13.0`

</details>

<a id="packages-19"></a>
<details>
<summary>Java &#183; Spring Boot 4.2 (Spring MVC, embedded Tomcat 11), OpenJDK HotSpot (39 packages)</summary>

- `ch.qos.logback:logback-classic:1.6.6`
- `ch.qos.logback:logback-core:1.6.6`
- `com.fasterxml.jackson.core:jackson-annotations:2.21`
- `commons-logging:commons-logging:1.3.5`
- `io.micrometer:micrometer-commons:1.18.0`
- `io.micrometer:micrometer-observation:1.18.0`
- `jakarta.annotation:jakarta.annotation-api:3.0.0`
- `org.apache.logging.log4j:log4j-api:2.26.1`
- `org.apache.logging.log4j:log4j-to-slf4j:2.26.1`
- `org.apache.tomcat.embed:tomcat-embed-core:11.0.27`
- `org.apache.tomcat.embed:tomcat-embed-el:11.0.27`
- `org.apache.tomcat.embed:tomcat-embed-websocket:11.0.27`
- `org.jspecify:jspecify:1.0.1`
- `org.slf4j:jul-to-slf4j:2.0.20`
- `org.slf4j:slf4j-api:2.0.20`
- `org.springframework:spring-aop:7.1.0`
- `org.springframework:spring-beans:7.1.0`
- `org.springframework:spring-context:7.1.0`
- `org.springframework:spring-core:7.1.0`
- `org.springframework:spring-expression:7.1.0`
- `org.springframework:spring-web:7.1.0`
- `org.springframework:spring-webmvc:7.1.0`
- `org.springframework.boot:spring-boot:4.2.0`
- `org.springframework.boot:spring-boot-autoconfigure:4.2.0`
- `org.springframework.boot:spring-boot-http-converter:4.2.0`
- `org.springframework.boot:spring-boot-jackson:4.2.0`
- `org.springframework.boot:spring-boot-servlet:4.2.0`
- `org.springframework.boot:spring-boot-starter:4.2.0`
- `org.springframework.boot:spring-boot-starter-jackson:4.2.0`
- `org.springframework.boot:spring-boot-starter-logging:4.2.0`
- `org.springframework.boot:spring-boot-starter-tomcat:4.2.0`
- `org.springframework.boot:spring-boot-starter-tomcat-runtime:4.2.0`
- `org.springframework.boot:spring-boot-starter-web:4.2.0`
- `org.springframework.boot:spring-boot-tomcat:4.2.0`
- `org.springframework.boot:spring-boot-web-server:4.2.0`
- `org.springframework.boot:spring-boot-webmvc:4.2.0`
- `org.yaml:snakeyaml:2.7`
- `tools.jackson.core:jackson-core:3.1.8`
- `tools.jackson.core:jackson-databind:3.1.8`

</details>

<a id="packages-20"></a>
<details>
<summary>Java &#183; TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, OpenJDK HotSpot (5 packages)</summary>

- `com.twelvemonkeys.imageio:imageio-pnm:3.15.3`
- `com.twelvemonkeys.imageio:imageio-core:3.15.3`
- `com.twelvemonkeys.common:common-lang:3.15.3`
- `com.twelvemonkeys.common:common-io:3.15.3`
- `com.twelvemonkeys.common:common-image:3.15.3`

</details>

<a id="packages-21"></a>
<details>
<summary>Java &#183; Quarkus 4.0 (Quarkus REST on Vert.x), Java (HotSpot) (103 packages)</summary>

- `com.fasterxml.jackson.core:jackson-annotations:2.21`
- `io.netty:netty-buffer:4.2.20.Final`
- `io.netty:netty-codec-base:4.2.20.Final`
- `io.netty:netty-codec-classes-quic:4.2.20.Final`
- `io.netty:netty-codec-compression:4.2.20.Final`
- `io.netty:netty-codec-dns:4.2.20.Final`
- `io.netty:netty-codec-haproxy:4.2.20.Final`
- `io.netty:netty-codec-http2:4.2.20.Final`
- `io.netty:netty-codec-http3:4.2.20.Final`
- `io.netty:netty-codec-http:4.2.20.Final`
- `io.netty:netty-codec-socks:4.2.20.Final`
- `io.netty:netty-common:4.2.20.Final`
- `io.netty:netty-handler-proxy:4.2.20.Final`
- `io.netty:netty-handler:4.2.20.Final`
- `io.netty:netty-resolver-dns:4.2.20.Final`
- `io.netty:netty-resolver:4.2.20.Final`
- `io.netty:netty-tcnative-classes:2.0.85.Final`
- `io.netty:netty-transport-native-unix-common:4.2.20.Final`
- `io.netty:netty-transport:4.2.20.Final`
- `io.quarkus.arc:arc:4.0.2`
- `io.quarkus.resteasy.reactive:resteasy-reactive-common-types:4.0.2`
- `io.quarkus.resteasy.reactive:resteasy-reactive-common:4.0.2`
- `io.quarkus.resteasy.reactive:resteasy-reactive-jackson:4.0.2`
- `io.quarkus.resteasy.reactive:resteasy-reactive-vertx:4.0.2`
- `io.quarkus.resteasy.reactive:resteasy-reactive:4.0.2`
- `io.quarkus.security:quarkus-security:2.3.2`
- `io.quarkus.vertx.utils:quarkus-vertx-utils:4.0.2`
- `io.quarkus:quarkus-arc:4.0.2`
- `io.quarkus:quarkus-core:4.0.2`
- `io.quarkus:quarkus-credentials:4.0.2`
- `io.quarkus:quarkus-fs-util:1.4.4`
- `io.quarkus:quarkus-jackson:4.0.2`
- `io.quarkus:quarkus-jsonp:4.0.2`
- `io.quarkus:quarkus-mutiny:4.0.2`
- `io.quarkus:quarkus-netty:4.0.2`
- `io.quarkus:quarkus-rest-common:4.0.2`
- `io.quarkus:quarkus-rest-jackson-common:4.0.2`
- `io.quarkus:quarkus-rest-jackson:4.0.2`
- `io.quarkus:quarkus-rest:4.0.2`
- `io.quarkus:quarkus-security-runtime-spi:4.0.2`
- `io.quarkus:quarkus-smallrye-context-propagation:4.0.2`
- `io.quarkus:quarkus-tls-registry-spi:4.0.2`
- `io.quarkus:quarkus-tls-registry:4.0.2`
- `io.quarkus:quarkus-vertx-http:4.0.2`
- `io.quarkus:quarkus-vertx:4.0.2`
- `io.quarkus:quarkus-virtual-threads:4.0.2`
- `io.smallrye.certs:smallrye-private-key-pem-parser:1.1.3`
- `io.smallrye.common:smallrye-common-annotation:2.20.0`
- `io.smallrye.common:smallrye-common-classloader:2.20.0`
- `io.smallrye.common:smallrye-common-search:2.20.0`
- `io.smallrye.common:smallrye-common-vertx5-context:2.20.0`
- `io.smallrye.config:smallrye-config-common:4.2.2`
- `io.smallrye.config:smallrye-config-core:4.2.2`
- `io.smallrye.config:smallrye-config-microprofile:4.2.2`
- `io.smallrye.config:smallrye-config:4.2.2`
- `io.smallrye.reactive:mutiny-smallrye-context-propagation:3.3.2`
- `io.smallrye.reactive:mutiny-zero-flow-adapters:1.3.1`
- `io.smallrye.reactive:mutiny:3.3.2`
- `io.smallrye.reactive:smallrye-mutiny-vertx-auth-common:4.1.2`
- `io.smallrye.reactive:smallrye-mutiny-vertx-bridge-common:4.1.2`
- `io.smallrye.reactive:smallrye-mutiny-vertx-core:4.1.2`
- `io.smallrye.reactive:smallrye-mutiny-vertx-health-check:4.1.2`
- `io.smallrye.reactive:smallrye-mutiny-vertx-runtime:4.1.2`
- `io.smallrye.reactive:smallrye-mutiny-vertx-uri-template:4.1.2`
- `io.smallrye.reactive:smallrye-mutiny-vertx-web-common:4.1.2`
- `io.smallrye.reactive:smallrye-mutiny-vertx-web:4.1.2`
- `io.smallrye:smallrye-context-propagation-api:2.4.0`
- `io.smallrye:smallrye-context-propagation-storage:2.4.0`
- `io.smallrye:smallrye-context-propagation:2.4.0`
- `io.smallrye:smallrye-fault-tolerance-vertx:7.1.1`
- `io.vertx:vertx-auth-common:5.2.3`
- `io.vertx:vertx-bridge-common:5.2.3`
- `io.vertx:vertx-codegen-api:5.2.3`
- `io.vertx:vertx-core-logging:5.2.3`
- `io.vertx:vertx-core:5.2.3`
- `io.vertx:vertx-eventbus-bridge-common:5.2.3`
- `io.vertx:vertx-health-check:5.2.3`
- `io.vertx:vertx-uri-template:5.2.3`
- `io.vertx:vertx-web-common:5.2.3`
- `io.vertx:vertx-web:5.2.3`
- `jakarta.activation:jakarta.activation-api:2.1.4`
- `jakarta.annotation:jakarta.annotation-api:3.0.0`
- `jakarta.cdi:jakarta.cdi-api:5.0.0`
- `jakarta.cdi:jakarta.cdi-lang-model-api:5.0.0`
- `jakarta.inject:jakarta.inject-api:2.0.1`
- `jakarta.interceptor:jakarta.interceptor-api:2.2.0`
- `jakarta.json:jakarta.json-api:2.1.3`
- `jakarta.transaction:jakarta.transaction-api:2.0.1`
- `jakarta.ws.rs:jakarta.ws.rs-api:4.0.0`
- `jakarta.xml.bind:jakarta.xml.bind-api:4.0.5`
- `org.eclipse.microprofile.config:microprofile-config-api:3.1.3`
- `org.eclipse.microprofile.context-propagation:microprofile-context-propagation-api:1.3`
- `org.eclipse.parsson:parsson:1.1.9`
- `org.jboss.logging:commons-logging-jboss-logging:2.0.0.Final`
- `org.jboss.slf4j:slf4j-jboss-logmanager:2.0.2.Final`
- `org.jboss.threads:jboss-threads:3.11.1`
- `org.jctools:jctools-core:4.0.5`
- `org.jspecify:jspecify:1.0.0`
- `org.reactivestreams:reactive-streams:1.0.4`
- `org.slf4j:slf4j-api:2.0.20`
- `org.wildfly.common:wildfly-common:2.0.1`
- `tools.jackson.core:jackson-core:3.1.9`
- `tools.jackson.core:jackson-databind:3.1.9`

</details>

<a id="packages-22"></a>
<details>
<summary>Kotlin &#183; kotlin-csv 2.1, Kotlin/JVM (HotSpot) (5 packages)</summary>

- `com.jsoizo:kotlin-csv-jvm:2.1.0`
- `org.jetbrains.kotlinx:kotlinx-coroutines-core-jvm:1.10.2`
- `org.jetbrains.kotlinx:kotlinx-io-core-jvm:0.9.0`
- `org.jetbrains.kotlinx:kotlinx-io-bytestring-jvm:0.9.0`
- `org.jetbrains:annotations:23.0.0`

</details>

<a id="packages-23"></a>
<details>
<summary>Kotlin &#183; Spring Boot 4.2 (Spring MVC, embedded Tomcat 11), Kotlin/JVM (HotSpot) (40 packages)</summary>

- `ch.qos.logback:logback-classic:1.6.6`
- `ch.qos.logback:logback-core:1.6.6`
- `com.fasterxml.jackson.core:jackson-annotations:2.21`
- `commons-logging:commons-logging:1.3.5`
- `io.micrometer:micrometer-commons:1.18.0`
- `io.micrometer:micrometer-observation:1.18.0`
- `jakarta.annotation:jakarta.annotation-api:3.0.0`
- `org.apache.logging.log4j:log4j-api:2.26.1`
- `org.apache.logging.log4j:log4j-to-slf4j:2.26.1`
- `org.apache.tomcat.embed:tomcat-embed-core:11.0.27`
- `org.apache.tomcat.embed:tomcat-embed-el:11.0.27`
- `org.apache.tomcat.embed:tomcat-embed-websocket:11.0.27`
- `org.jspecify:jspecify:1.0.1`
- `org.slf4j:jul-to-slf4j:2.0.20`
- `org.slf4j:slf4j-api:2.0.20`
- `org.springframework:spring-aop:7.1.0`
- `org.springframework:spring-beans:7.1.0`
- `org.springframework:spring-context:7.1.0`
- `org.springframework:spring-core:7.1.0`
- `org.springframework:spring-expression:7.1.0`
- `org.springframework:spring-web:7.1.0`
- `org.springframework:spring-webmvc:7.1.0`
- `org.springframework.boot:spring-boot:4.2.0`
- `org.springframework.boot:spring-boot-autoconfigure:4.2.0`
- `org.springframework.boot:spring-boot-http-converter:4.2.0`
- `org.springframework.boot:spring-boot-jackson:4.2.0`
- `org.springframework.boot:spring-boot-servlet:4.2.0`
- `org.springframework.boot:spring-boot-starter:4.2.0`
- `org.springframework.boot:spring-boot-starter-jackson:4.2.0`
- `org.springframework.boot:spring-boot-starter-logging:4.2.0`
- `org.springframework.boot:spring-boot-starter-tomcat:4.2.0`
- `org.springframework.boot:spring-boot-starter-tomcat-runtime:4.2.0`
- `org.springframework.boot:spring-boot-starter-web:4.2.0`
- `org.springframework.boot:spring-boot-tomcat:4.2.0`
- `org.springframework.boot:spring-boot-web-server:4.2.0`
- `org.springframework.boot:spring-boot-webmvc:4.2.0`
- `org.yaml:snakeyaml:2.7`
- `tools.jackson.core:jackson-core:3.1.8`
- `tools.jackson.core:jackson-databind:3.1.8`
- `org.jetbrains.kotlin:kotlin-reflect:2.5.0`

</details>

<a id="packages-24"></a>
<details>
<summary>Kotlin &#183; TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, Kotlin/JVM (HotSpot) (5 packages)</summary>

- `com.twelvemonkeys.imageio:imageio-pnm:3.15.3`
- `com.twelvemonkeys.imageio:imageio-core:3.15.3`
- `com.twelvemonkeys.common:common-lang:3.15.3`
- `com.twelvemonkeys.common:common-io:3.15.3`
- `com.twelvemonkeys.common:common-image:3.15.3`

</details>

<a id="packages-25"></a>
<details>
<summary>JavaScript &#183; Express 5.3.0, Node.js (65 packages)</summary>

- `accepts@2.0.0`
- `body-parser@2.4.0`
- `bytes@3.1.2`
- `call-bind-apply-helpers@1.0.2`
- `call-bound@1.0.4`
- `content-disposition@2.0.1`
- `content-type@2.1.0`
- `cookie-signature@1.2.2`
- `cookie@0.7.2`
- `debug@4.4.3`
- `depd@2.0.0`
- `dunder-proto@1.0.1`
- `ee-first@1.1.1`
- `encodeurl@2.0.3`
- `es-define-property@1.0.1`
- `es-errors@1.3.0`
- `es-object-atoms@1.1.2`
- `escape-html@1.0.3`
- `etag@1.8.1`
- `express@5.3.0`
- `finalhandler@2.1.1`
- `forwarded@0.2.0`
- `fresh@2.0.0`
- `function-bind@1.1.2`
- `get-intrinsic@1.3.0`
- `get-proto@1.0.1`
- `gopd@1.2.0`
- `has-symbols@1.1.0`
- `hasown@2.0.4`
- `http-errors@2.0.1`
- `iconv-lite@0.7.3`
- `inherits@2.0.4`
- `ipaddr.js@1.9.1`
- `is-promise@4.0.0`
- `math-intrinsics@1.1.0`
- `media-typer@1.1.1`
- `merge-descriptors@2.0.0`
- `mime-db@1.54.0`
- `mime-types@3.0.2`
- `ms@2.1.3`
- `negotiator@1.1.0`
- `object-inspect@1.14.0`
- `on-finished@2.4.2`
- `once@1.4.0`
- `parseurl@1.3.3`
- `path-to-regexp@8.4.2`
- `proxy-addr@2.0.8`
- `qs@6.17.2`
- `range-parser@1.3.0`
- `raw-body@3.0.2`
- `router@2.3.0`
- `safer-buffer@2.1.2`
- `send@1.2.1`
- `serve-static@2.2.1`
- `setprototypeof@1.2.0`
- `side-channel-list@1.0.1`
- `side-channel-map@1.0.1`
- `side-channel-weakmap@1.0.2`
- `side-channel@1.1.1`
- `statuses@2.0.2`
- `toidentifier@1.0.1`
- `type-is@2.1.0`
- `unpipe@1.0.0`
- `vary@1.1.2`
- `wrappy@1.0.2`

</details>

<a id="packages-26"></a>
<details>
<summary>JavaScript &#183; Express 5.3.0, Deno (65 packages)</summary>

- `accepts@2.0.0`
- `body-parser@2.4.0`
- `bytes@3.1.2`
- `call-bind-apply-helpers@1.0.2`
- `call-bound@1.0.4`
- `content-disposition@2.0.1`
- `content-type@2.1.0`
- `cookie-signature@1.2.2`
- `cookie@0.7.2`
- `debug@4.4.3`
- `depd@2.0.0`
- `dunder-proto@1.0.1`
- `ee-first@1.1.1`
- `encodeurl@2.0.3`
- `es-define-property@1.0.1`
- `es-errors@1.3.0`
- `es-object-atoms@1.1.2`
- `escape-html@1.0.3`
- `etag@1.8.1`
- `express@5.3.0`
- `finalhandler@2.1.1`
- `forwarded@0.2.0`
- `fresh@2.0.0`
- `function-bind@1.1.2`
- `get-intrinsic@1.3.0`
- `get-proto@1.0.1`
- `gopd@1.2.0`
- `has-symbols@1.1.0`
- `hasown@2.0.4`
- `http-errors@2.0.1`
- `iconv-lite@0.7.3`
- `inherits@2.0.4`
- `ipaddr.js@1.9.1`
- `is-promise@4.0.0`
- `math-intrinsics@1.1.0`
- `media-typer@1.1.1`
- `merge-descriptors@2.0.0`
- `mime-db@1.54.0`
- `mime-types@3.0.2`
- `ms@2.1.3`
- `negotiator@1.1.0`
- `object-inspect@1.14.0`
- `on-finished@2.4.2`
- `once@1.4.0`
- `parseurl@1.3.3`
- `path-to-regexp@8.4.2`
- `proxy-addr@2.0.8`
- `qs@6.17.2`
- `range-parser@1.3.0`
- `raw-body@3.0.2`
- `router@2.3.0`
- `safer-buffer@2.1.2`
- `send@1.2.1`
- `serve-static@2.2.1`
- `setprototypeof@1.2.0`
- `side-channel-list@1.0.1`
- `side-channel-map@1.0.1`
- `side-channel-weakmap@1.0.2`
- `side-channel@1.1.1`
- `statuses@2.0.2`
- `toidentifier@1.0.1`
- `type-is@2.1.0`
- `unpipe@1.0.0`
- `vary@1.1.2`
- `wrappy@1.0.2`

</details>

<a id="packages-27"></a>
<details>
<summary>JavaScript &#183; Express 5.3.0, Bun (65 packages)</summary>

- `accepts@2.0.0`
- `body-parser@2.4.0`
- `bytes@3.1.2`
- `call-bind-apply-helpers@1.0.2`
- `call-bound@1.0.4`
- `content-disposition@2.0.1`
- `content-type@2.1.0`
- `cookie-signature@1.2.2`
- `cookie@0.7.2`
- `debug@4.4.3`
- `depd@2.0.0`
- `dunder-proto@1.0.1`
- `ee-first@1.1.1`
- `encodeurl@2.0.3`
- `es-define-property@1.0.1`
- `es-errors@1.3.0`
- `es-object-atoms@1.1.2`
- `escape-html@1.0.3`
- `etag@1.8.1`
- `express@5.3.0`
- `finalhandler@2.1.1`
- `forwarded@0.2.0`
- `fresh@2.0.0`
- `function-bind@1.1.2`
- `get-intrinsic@1.3.0`
- `get-proto@1.0.1`
- `gopd@1.2.0`
- `has-symbols@1.1.0`
- `hasown@2.0.4`
- `http-errors@2.0.1`
- `iconv-lite@0.7.3`
- `inherits@2.0.4`
- `ipaddr.js@1.9.1`
- `is-promise@4.0.0`
- `math-intrinsics@1.1.0`
- `media-typer@1.1.1`
- `merge-descriptors@2.0.0`
- `mime-db@1.54.0`
- `mime-types@3.0.2`
- `ms@2.1.3`
- `negotiator@1.1.0`
- `object-inspect@1.14.0`
- `on-finished@2.4.2`
- `once@1.4.0`
- `parseurl@1.3.3`
- `path-to-regexp@8.4.2`
- `proxy-addr@2.0.8`
- `qs@6.17.2`
- `range-parser@1.3.0`
- `raw-body@3.0.2`
- `router@2.3.0`
- `safer-buffer@2.1.2`
- `send@1.2.1`
- `serve-static@2.2.1`
- `setprototypeof@1.2.0`
- `side-channel-list@1.0.1`
- `side-channel-map@1.0.1`
- `side-channel-weakmap@1.0.2`
- `side-channel@1.1.1`
- `statuses@2.0.2`
- `toidentifier@1.0.1`
- `type-is@2.1.0`
- `unpipe@1.0.0`
- `vary@1.1.2`
- `wrappy@1.0.2`

</details>

<a id="packages-28"></a>
<details>
<summary>JavaScript &#183; axios 1.22.0, Node.js (26 packages)</summary>

- `agent-base@6.0.2`
- `asynckit@0.4.0`
- `axios@1.22.0`
- `call-bind-apply-helpers@1.0.2`
- `combined-stream@1.0.8`
- `debug@4.4.3`
- `delayed-stream@1.0.0`
- `dunder-proto@1.0.1`
- `es-define-property@1.0.1`
- `es-errors@1.3.0`
- `es-object-atoms@1.1.2`
- `es-set-tostringtag@2.1.0`
- `follow-redirects@1.16.3`
- `form-data@4.0.7`
- `function-bind@1.1.2`
- `get-intrinsic@1.3.0`
- `get-proto@1.0.1`
- `gopd@1.2.0`
- `has-symbols@1.1.0`
- `has-tostringtag@1.0.2`
- `hasown@2.0.4`
- `https-proxy-agent@5.0.1`
- `math-intrinsics@1.1.0`
- `mime-db@1.52.0`
- `mime-types@2.1.35`
- `ms@2.1.3`

</details>

<a id="packages-29"></a>
<details>
<summary>JavaScript &#183; axios 1.22.0, Deno (26 packages)</summary>

- `agent-base@6.0.2`
- `asynckit@0.4.0`
- `axios@1.22.0`
- `call-bind-apply-helpers@1.0.2`
- `combined-stream@1.0.8`
- `debug@4.4.3`
- `delayed-stream@1.0.0`
- `dunder-proto@1.0.1`
- `es-define-property@1.0.1`
- `es-errors@1.3.0`
- `es-object-atoms@1.1.2`
- `es-set-tostringtag@2.1.0`
- `follow-redirects@1.16.3`
- `form-data@4.0.7`
- `function-bind@1.1.2`
- `get-intrinsic@1.3.0`
- `get-proto@1.0.1`
- `gopd@1.2.0`
- `has-symbols@1.1.0`
- `has-tostringtag@1.0.2`
- `hasown@2.0.4`
- `https-proxy-agent@5.0.1`
- `math-intrinsics@1.1.0`
- `mime-db@1.52.0`
- `mime-types@2.1.35`
- `ms@2.1.3`

</details>

<a id="packages-30"></a>
<details>
<summary>JavaScript &#183; axios 1.22.0, Bun (26 packages)</summary>

- `agent-base@6.0.2`
- `asynckit@0.4.0`
- `axios@1.22.0`
- `call-bind-apply-helpers@1.0.2`
- `combined-stream@1.0.8`
- `debug@4.4.3`
- `delayed-stream@1.0.0`
- `dunder-proto@1.0.1`
- `es-define-property@1.0.1`
- `es-errors@1.3.0`
- `es-object-atoms@1.1.2`
- `es-set-tostringtag@2.1.0`
- `follow-redirects@1.16.3`
- `form-data@4.0.7`
- `function-bind@1.1.2`
- `get-intrinsic@1.3.0`
- `get-proto@1.0.1`
- `gopd@1.2.0`
- `has-symbols@1.1.0`
- `has-tostringtag@1.0.2`
- `hasown@2.0.4`
- `https-proxy-agent@5.0.1`
- `math-intrinsics@1.1.0`
- `mime-db@1.52.0`
- `mime-types@2.1.35`
- `ms@2.1.3`

</details>

<a id="packages-31"></a>
<details>
<summary>JavaScript &#183; Electron 45.7.0, Node.js (13 packages)</summary>

- `@electron-internal/extract-zip@1.0.11`
- `@electron/get@5.1.0`
- `@types/node@24.19.5`
- `debug@4.4.3`
- `electron@45.7.0`
- `env-paths@3.0.0`
- `graceful-fs@4.2.12`
- `ms@2.1.3`
- `progress@2.0.3`
- `semver@7.8.6`
- `sumchecker@3.0.1`
- `undici-types@7.24.6`
- `undici@7.30.5`

</details>

<a id="packages-32"></a>
<details>
<summary>JavaScript &#183; sharp 0.35.6, Node.js (9 packages)</summary>

- `@img/colour@1.1.0`
- `@img/sharp-darwin-arm64@0.35.6`
- `@img/sharp-libvips-darwin-arm64@1.3.5`
- `@img/sharp-libvips-linux-x64@1.3.5`
- `@img/sharp-linux-x64@0.35.6`
- `@img/sharp-win32-x64@0.35.6`
- `detect-libc@2.1.2`
- `semver@7.8.6`
- `sharp@0.35.6`

</details>

<a id="packages-33"></a>
<details>
<summary>JavaScript &#183; sharp 0.35.6, Deno (9 packages)</summary>

- `@img/colour@1.1.0`
- `@img/sharp-darwin-arm64@0.35.6`
- `@img/sharp-libvips-darwin-arm64@1.3.5`
- `@img/sharp-libvips-linux-x64@1.3.5`
- `@img/sharp-linux-x64@0.35.6`
- `@img/sharp-win32-x64@0.35.6`
- `detect-libc@2.1.2`
- `semver@7.8.6`
- `sharp@0.35.6`

</details>

<a id="packages-34"></a>
<details>
<summary>JavaScript &#183; sharp 0.35.6, Bun (9 packages)</summary>

- `@img/colour@1.1.0`
- `@img/sharp-darwin-arm64@0.35.6`
- `@img/sharp-libvips-darwin-arm64@1.3.5`
- `@img/sharp-libvips-linux-x64@1.3.5`
- `@img/sharp-linux-x64@0.35.6`
- `@img/sharp-win32-x64@0.35.6`
- `detect-libc@2.1.2`
- `semver@7.8.6`
- `sharp@0.35.6`

</details>

<a id="packages-35"></a>
<details>
<summary>JavaScript &#183; Fastify 5.12.9, Node.js (50 packages)</summary>

- `@fastify/ajv-compiler@4.0.9`
- `@fastify/deepmerge@3.2.4`
- `@fastify/error@4.3.0`
- `@fastify/fast-json-stringify-compiler@5.2.0`
- `@fastify/formbody@9.0.2`
- `@fastify/forwarded@3.1.2`
- `@fastify/merge-json-schemas@0.2.2`
- `@fastify/proxy-addr@5.1.3`
- `@pinojs/redact@0.4.0`
- `abstract-logging@2.0.1`
- `ajv-formats@3.0.1`
- `ajv@8.20.0`
- `atomic-sleep@1.0.0`
- `avvio@9.3.1`
- `cookie@2.0.2`
- `dequal@2.0.3`
- `fast-decode-uri-component@1.0.1`
- `fast-deep-equal@3.1.3`
- `fast-json-stringify@7.4.1`
- `fast-querystring@1.1.2`
- `fast-uri@3.1.9`
- `fast-uri@4.2.4`
- `fastify-plugin@6.0.1`
- `fastify@5.12.9`
- `fastq@1.20.3`
- `find-my-way@9.10.2`
- `ipaddr.js@2.5.0`
- `json-schema-ref-resolver@3.0.1`
- `json-schema-traverse@1.0.0`
- `light-my-request@6.8.4`
- `on-exit-leak-free@2.1.2`
- `pino-abstract-transport@3.0.0`
- `pino-std-serializers@7.1.0`
- `pino@10.4.0`
- `process-warning@5.1.1`
- `quick-format-unescaped@4.0.4`
- `real-require@1.0.0`
- `require-from-string@2.0.2`
- `ret@0.5.1`
- `reusify@1.1.0`
- `rfdc@1.4.1`
- `safe-regex2@5.1.2`
- `safe-stable-stringify@2.5.0`
- `secure-json-parse@4.1.1`
- `semver@7.8.6`
- `set-cookie-parser@4.0.0`
- `sonic-boom@4.2.1`
- `split2@4.2.0`
- `thread-stream@4.2.1`
- `toad-cache@3.7.4`

</details>

<a id="packages-36"></a>
<details>
<summary>JavaScript &#183; Fastify 5.12.9, Deno (50 packages)</summary>

- `@fastify/ajv-compiler@4.0.9`
- `@fastify/deepmerge@3.2.4`
- `@fastify/error@4.3.0`
- `@fastify/fast-json-stringify-compiler@5.2.0`
- `@fastify/formbody@9.0.2`
- `@fastify/forwarded@3.1.2`
- `@fastify/merge-json-schemas@0.2.2`
- `@fastify/proxy-addr@5.1.3`
- `@pinojs/redact@0.4.0`
- `abstract-logging@2.0.1`
- `ajv-formats@3.0.1`
- `ajv@8.20.0`
- `atomic-sleep@1.0.0`
- `avvio@9.3.1`
- `cookie@2.0.2`
- `dequal@2.0.3`
- `fast-decode-uri-component@1.0.1`
- `fast-deep-equal@3.1.3`
- `fast-json-stringify@7.4.1`
- `fast-querystring@1.1.2`
- `fast-uri@3.1.9`
- `fast-uri@4.2.4`
- `fastify-plugin@6.0.1`
- `fastify@5.12.9`
- `fastq@1.20.3`
- `find-my-way@9.10.2`
- `ipaddr.js@2.5.0`
- `json-schema-ref-resolver@3.0.1`
- `json-schema-traverse@1.0.0`
- `light-my-request@6.8.4`
- `on-exit-leak-free@2.1.2`
- `pino-abstract-transport@3.0.0`
- `pino-std-serializers@7.1.0`
- `pino@10.4.0`
- `process-warning@5.1.1`
- `quick-format-unescaped@4.0.4`
- `real-require@1.0.0`
- `require-from-string@2.0.2`
- `ret@0.5.1`
- `reusify@1.1.0`
- `rfdc@1.4.1`
- `safe-regex2@5.1.2`
- `safe-stable-stringify@2.5.0`
- `secure-json-parse@4.1.1`
- `semver@7.8.6`
- `set-cookie-parser@4.0.0`
- `sonic-boom@4.2.1`
- `split2@4.2.0`
- `thread-stream@4.2.1`
- `toad-cache@3.7.4`

</details>

<a id="packages-37"></a>
<details>
<summary>JavaScript &#183; Fastify 5.12.9, Bun (50 packages)</summary>

- `@fastify/ajv-compiler@4.0.9`
- `@fastify/deepmerge@3.2.4`
- `@fastify/error@4.3.0`
- `@fastify/fast-json-stringify-compiler@5.2.0`
- `@fastify/formbody@9.0.2`
- `@fastify/forwarded@3.1.2`
- `@fastify/merge-json-schemas@0.2.2`
- `@fastify/proxy-addr@5.1.3`
- `@pinojs/redact@0.4.0`
- `abstract-logging@2.0.1`
- `ajv-formats@3.0.1`
- `ajv@8.20.0`
- `atomic-sleep@1.0.0`
- `avvio@9.3.1`
- `cookie@2.0.2`
- `dequal@2.0.3`
- `fast-decode-uri-component@1.0.1`
- `fast-deep-equal@3.1.3`
- `fast-json-stringify@7.4.1`
- `fast-querystring@1.1.2`
- `fast-uri@3.1.9`
- `fast-uri@4.2.4`
- `fastify-plugin@6.0.1`
- `fastify@5.12.9`
- `fastq@1.20.3`
- `find-my-way@9.10.2`
- `ipaddr.js@2.5.0`
- `json-schema-ref-resolver@3.0.1`
- `json-schema-traverse@1.0.0`
- `light-my-request@6.8.4`
- `on-exit-leak-free@2.1.2`
- `pino-abstract-transport@3.0.0`
- `pino-std-serializers@7.1.0`
- `pino@10.4.0`
- `process-warning@5.1.1`
- `quick-format-unescaped@4.0.4`
- `real-require@1.0.0`
- `require-from-string@2.0.2`
- `ret@0.5.1`
- `reusify@1.1.0`
- `rfdc@1.4.1`
- `safe-regex2@5.1.2`
- `safe-stable-stringify@2.5.0`
- `secure-json-parse@4.1.1`
- `semver@7.8.6`
- `set-cookie-parser@4.0.0`
- `sonic-boom@4.2.1`
- `split2@4.2.0`
- `thread-stream@4.2.1`
- `toad-cache@3.7.4`

</details>

<a id="packages-38"></a>
<details>
<summary>TypeScript &#183; Express 5.3.0, Node.js (65 packages)</summary>

- `accepts@2.0.0`
- `body-parser@2.4.0`
- `bytes@3.1.2`
- `call-bind-apply-helpers@1.0.2`
- `call-bound@1.0.4`
- `content-disposition@2.0.1`
- `content-type@2.1.0`
- `cookie-signature@1.2.2`
- `cookie@0.7.2`
- `debug@4.4.3`
- `depd@2.0.0`
- `dunder-proto@1.0.1`
- `ee-first@1.1.1`
- `encodeurl@2.0.3`
- `es-define-property@1.0.1`
- `es-errors@1.3.0`
- `es-object-atoms@1.1.2`
- `escape-html@1.0.3`
- `etag@1.8.1`
- `express@5.3.0`
- `finalhandler@2.1.1`
- `forwarded@0.2.0`
- `fresh@2.0.0`
- `function-bind@1.1.2`
- `get-intrinsic@1.3.0`
- `get-proto@1.0.1`
- `gopd@1.2.0`
- `has-symbols@1.1.0`
- `hasown@2.0.4`
- `http-errors@2.0.1`
- `iconv-lite@0.7.3`
- `inherits@2.0.4`
- `ipaddr.js@1.9.1`
- `is-promise@4.0.0`
- `math-intrinsics@1.1.0`
- `media-typer@1.1.1`
- `merge-descriptors@2.0.0`
- `mime-db@1.54.0`
- `mime-types@3.0.2`
- `ms@2.1.3`
- `negotiator@1.1.0`
- `object-inspect@1.14.0`
- `on-finished@2.4.2`
- `once@1.4.0`
- `parseurl@1.3.3`
- `path-to-regexp@8.4.2`
- `proxy-addr@2.0.8`
- `qs@6.17.2`
- `range-parser@1.3.0`
- `raw-body@3.0.2`
- `router@2.3.0`
- `safer-buffer@2.1.2`
- `send@1.2.1`
- `serve-static@2.2.1`
- `setprototypeof@1.2.0`
- `side-channel-list@1.0.1`
- `side-channel-map@1.0.1`
- `side-channel-weakmap@1.0.2`
- `side-channel@1.1.1`
- `statuses@2.0.2`
- `toidentifier@1.0.1`
- `type-is@2.1.0`
- `unpipe@1.0.0`
- `vary@1.1.2`
- `wrappy@1.0.2`

</details>

<a id="packages-39"></a>
<details>
<summary>TypeScript &#183; Express 5.3.0, Deno (65 packages)</summary>

- `accepts@2.0.0`
- `body-parser@2.4.0`
- `bytes@3.1.2`
- `call-bind-apply-helpers@1.0.2`
- `call-bound@1.0.4`
- `content-disposition@2.0.1`
- `content-type@2.1.0`
- `cookie-signature@1.2.2`
- `cookie@0.7.2`
- `debug@4.4.3`
- `depd@2.0.0`
- `dunder-proto@1.0.1`
- `ee-first@1.1.1`
- `encodeurl@2.0.3`
- `es-define-property@1.0.1`
- `es-errors@1.3.0`
- `es-object-atoms@1.1.2`
- `escape-html@1.0.3`
- `etag@1.8.1`
- `express@5.3.0`
- `finalhandler@2.1.1`
- `forwarded@0.2.0`
- `fresh@2.0.0`
- `function-bind@1.1.2`
- `get-intrinsic@1.3.0`
- `get-proto@1.0.1`
- `gopd@1.2.0`
- `has-symbols@1.1.0`
- `hasown@2.0.4`
- `http-errors@2.0.1`
- `iconv-lite@0.7.3`
- `inherits@2.0.4`
- `ipaddr.js@1.9.1`
- `is-promise@4.0.0`
- `math-intrinsics@1.1.0`
- `media-typer@1.1.1`
- `merge-descriptors@2.0.0`
- `mime-db@1.54.0`
- `mime-types@3.0.2`
- `ms@2.1.3`
- `negotiator@1.1.0`
- `object-inspect@1.14.0`
- `on-finished@2.4.2`
- `once@1.4.0`
- `parseurl@1.3.3`
- `path-to-regexp@8.4.2`
- `proxy-addr@2.0.8`
- `qs@6.17.2`
- `range-parser@1.3.0`
- `raw-body@3.0.2`
- `router@2.3.0`
- `safer-buffer@2.1.2`
- `send@1.2.1`
- `serve-static@2.2.1`
- `setprototypeof@1.2.0`
- `side-channel-list@1.0.1`
- `side-channel-map@1.0.1`
- `side-channel-weakmap@1.0.2`
- `side-channel@1.1.1`
- `statuses@2.0.2`
- `toidentifier@1.0.1`
- `type-is@2.1.0`
- `unpipe@1.0.0`
- `vary@1.1.2`
- `wrappy@1.0.2`

</details>

<a id="packages-40"></a>
<details>
<summary>TypeScript &#183; Express 5.3.0, Bun (65 packages)</summary>

- `accepts@2.0.0`
- `body-parser@2.4.0`
- `bytes@3.1.2`
- `call-bind-apply-helpers@1.0.2`
- `call-bound@1.0.4`
- `content-disposition@2.0.1`
- `content-type@2.1.0`
- `cookie-signature@1.2.2`
- `cookie@0.7.2`
- `debug@4.4.3`
- `depd@2.0.0`
- `dunder-proto@1.0.1`
- `ee-first@1.1.1`
- `encodeurl@2.0.3`
- `es-define-property@1.0.1`
- `es-errors@1.3.0`
- `es-object-atoms@1.1.2`
- `escape-html@1.0.3`
- `etag@1.8.1`
- `express@5.3.0`
- `finalhandler@2.1.1`
- `forwarded@0.2.0`
- `fresh@2.0.0`
- `function-bind@1.1.2`
- `get-intrinsic@1.3.0`
- `get-proto@1.0.1`
- `gopd@1.2.0`
- `has-symbols@1.1.0`
- `hasown@2.0.4`
- `http-errors@2.0.1`
- `iconv-lite@0.7.3`
- `inherits@2.0.4`
- `ipaddr.js@1.9.1`
- `is-promise@4.0.0`
- `math-intrinsics@1.1.0`
- `media-typer@1.1.1`
- `merge-descriptors@2.0.0`
- `mime-db@1.54.0`
- `mime-types@3.0.2`
- `ms@2.1.3`
- `negotiator@1.1.0`
- `object-inspect@1.14.0`
- `on-finished@2.4.2`
- `once@1.4.0`
- `parseurl@1.3.3`
- `path-to-regexp@8.4.2`
- `proxy-addr@2.0.8`
- `qs@6.17.2`
- `range-parser@1.3.0`
- `raw-body@3.0.2`
- `router@2.3.0`
- `safer-buffer@2.1.2`
- `send@1.2.1`
- `serve-static@2.2.1`
- `setprototypeof@1.2.0`
- `side-channel-list@1.0.1`
- `side-channel-map@1.0.1`
- `side-channel-weakmap@1.0.2`
- `side-channel@1.1.1`
- `statuses@2.0.2`
- `toidentifier@1.0.1`
- `type-is@2.1.0`
- `unpipe@1.0.0`
- `vary@1.1.2`
- `wrappy@1.0.2`

</details>

<a id="packages-41"></a>
<details>
<summary>TypeScript &#183; axios 1.22.0, Node.js (26 packages)</summary>

- `agent-base@6.0.2`
- `asynckit@0.4.0`
- `axios@1.22.0`
- `call-bind-apply-helpers@1.0.2`
- `combined-stream@1.0.8`
- `debug@4.4.3`
- `delayed-stream@1.0.0`
- `dunder-proto@1.0.1`
- `es-define-property@1.0.1`
- `es-errors@1.3.0`
- `es-object-atoms@1.1.2`
- `es-set-tostringtag@2.1.0`
- `follow-redirects@1.16.3`
- `form-data@4.0.7`
- `function-bind@1.1.2`
- `get-intrinsic@1.3.0`
- `get-proto@1.0.1`
- `gopd@1.2.0`
- `has-symbols@1.1.0`
- `has-tostringtag@1.0.2`
- `hasown@2.0.4`
- `https-proxy-agent@5.0.1`
- `math-intrinsics@1.1.0`
- `mime-db@1.52.0`
- `mime-types@2.1.35`
- `ms@2.1.3`

</details>

<a id="packages-42"></a>
<details>
<summary>TypeScript &#183; axios 1.22.0, Deno (26 packages)</summary>

- `agent-base@6.0.2`
- `asynckit@0.4.0`
- `axios@1.22.0`
- `call-bind-apply-helpers@1.0.2`
- `combined-stream@1.0.8`
- `debug@4.4.3`
- `delayed-stream@1.0.0`
- `dunder-proto@1.0.1`
- `es-define-property@1.0.1`
- `es-errors@1.3.0`
- `es-object-atoms@1.1.2`
- `es-set-tostringtag@2.1.0`
- `follow-redirects@1.16.3`
- `form-data@4.0.7`
- `function-bind@1.1.2`
- `get-intrinsic@1.3.0`
- `get-proto@1.0.1`
- `gopd@1.2.0`
- `has-symbols@1.1.0`
- `has-tostringtag@1.0.2`
- `hasown@2.0.4`
- `https-proxy-agent@5.0.1`
- `math-intrinsics@1.1.0`
- `mime-db@1.52.0`
- `mime-types@2.1.35`
- `ms@2.1.3`

</details>

<a id="packages-43"></a>
<details>
<summary>TypeScript &#183; axios 1.22.0, Bun (26 packages)</summary>

- `agent-base@6.0.2`
- `asynckit@0.4.0`
- `axios@1.22.0`
- `call-bind-apply-helpers@1.0.2`
- `combined-stream@1.0.8`
- `debug@4.4.3`
- `delayed-stream@1.0.0`
- `dunder-proto@1.0.1`
- `es-define-property@1.0.1`
- `es-errors@1.3.0`
- `es-object-atoms@1.1.2`
- `es-set-tostringtag@2.1.0`
- `follow-redirects@1.16.3`
- `form-data@4.0.7`
- `function-bind@1.1.2`
- `get-intrinsic@1.3.0`
- `get-proto@1.0.1`
- `gopd@1.2.0`
- `has-symbols@1.1.0`
- `has-tostringtag@1.0.2`
- `hasown@2.0.4`
- `https-proxy-agent@5.0.1`
- `math-intrinsics@1.1.0`
- `mime-db@1.52.0`
- `mime-types@2.1.35`
- `ms@2.1.3`

</details>

<a id="packages-44"></a>
<details>
<summary>TypeScript &#183; Electron 45.7.0, Node.js (13 packages)</summary>

- `@electron-internal/extract-zip@1.0.11`
- `@electron/get@5.1.0`
- `@types/node@24.19.5`
- `debug@4.4.3`
- `electron@45.7.0`
- `env-paths@3.0.0`
- `graceful-fs@4.2.12`
- `ms@2.1.3`
- `progress@2.0.3`
- `semver@7.8.6`
- `sumchecker@3.0.1`
- `undici-types@7.24.6`
- `undici@7.30.5`

</details>

<a id="packages-45"></a>
<details>
<summary>TypeScript &#183; sharp 0.35.6, Node.js (9 packages)</summary>

- `@img/colour@1.1.0`
- `@img/sharp-darwin-arm64@0.35.6`
- `@img/sharp-libvips-darwin-arm64@1.3.5`
- `@img/sharp-libvips-linux-x64@1.3.5`
- `@img/sharp-linux-x64@0.35.6`
- `@img/sharp-win32-x64@0.35.6`
- `detect-libc@2.1.2`
- `semver@7.8.6`
- `sharp@0.35.6`

</details>

<a id="packages-46"></a>
<details>
<summary>TypeScript &#183; sharp 0.35.6, Deno (9 packages)</summary>

- `@img/colour@1.1.0`
- `@img/sharp-darwin-arm64@0.35.6`
- `@img/sharp-libvips-darwin-arm64@1.3.5`
- `@img/sharp-libvips-linux-x64@1.3.5`
- `@img/sharp-linux-x64@0.35.6`
- `@img/sharp-win32-x64@0.35.6`
- `detect-libc@2.1.2`
- `semver@7.8.6`
- `sharp@0.35.6`

</details>

<a id="packages-47"></a>
<details>
<summary>TypeScript &#183; sharp 0.35.6, Bun (9 packages)</summary>

- `@img/colour@1.1.0`
- `@img/sharp-darwin-arm64@0.35.6`
- `@img/sharp-libvips-darwin-arm64@1.3.5`
- `@img/sharp-libvips-linux-x64@1.3.5`
- `@img/sharp-linux-x64@0.35.6`
- `@img/sharp-win32-x64@0.35.6`
- `detect-libc@2.1.2`
- `semver@7.8.6`
- `sharp@0.35.6`

</details>

<a id="packages-48"></a>
<details>
<summary>TypeScript &#183; Fastify 5.12.9, Node.js (50 packages)</summary>

- `@fastify/ajv-compiler@4.0.9`
- `@fastify/deepmerge@3.2.4`
- `@fastify/error@4.3.0`
- `@fastify/fast-json-stringify-compiler@5.2.0`
- `@fastify/formbody@9.0.2`
- `@fastify/forwarded@3.1.2`
- `@fastify/merge-json-schemas@0.2.2`
- `@fastify/proxy-addr@5.1.3`
- `@pinojs/redact@0.4.0`
- `abstract-logging@2.0.1`
- `ajv-formats@3.0.1`
- `ajv@8.20.0`
- `atomic-sleep@1.0.0`
- `avvio@9.3.1`
- `cookie@2.0.2`
- `dequal@2.0.3`
- `fast-decode-uri-component@1.0.1`
- `fast-deep-equal@3.1.3`
- `fast-json-stringify@7.4.1`
- `fast-querystring@1.1.2`
- `fast-uri@3.1.9`
- `fast-uri@4.2.4`
- `fastify-plugin@6.0.1`
- `fastify@5.12.9`
- `fastq@1.20.3`
- `find-my-way@9.10.2`
- `ipaddr.js@2.5.0`
- `json-schema-ref-resolver@3.0.1`
- `json-schema-traverse@1.0.0`
- `light-my-request@6.8.4`
- `on-exit-leak-free@2.1.2`
- `pino-abstract-transport@3.0.0`
- `pino-std-serializers@7.1.0`
- `pino@10.4.0`
- `process-warning@5.1.1`
- `quick-format-unescaped@4.0.4`
- `real-require@1.0.0`
- `require-from-string@2.0.2`
- `ret@0.5.1`
- `reusify@1.1.0`
- `rfdc@1.4.1`
- `safe-regex2@5.1.2`
- `safe-stable-stringify@2.5.0`
- `secure-json-parse@4.1.1`
- `semver@7.8.6`
- `set-cookie-parser@4.0.0`
- `sonic-boom@4.2.1`
- `split2@4.2.0`
- `thread-stream@4.2.1`
- `toad-cache@3.7.4`

</details>

<a id="packages-49"></a>
<details>
<summary>TypeScript &#183; Fastify 5.12.9, Deno (50 packages)</summary>

- `@fastify/ajv-compiler@4.0.9`
- `@fastify/deepmerge@3.2.4`
- `@fastify/error@4.3.0`
- `@fastify/fast-json-stringify-compiler@5.2.0`
- `@fastify/formbody@9.0.2`
- `@fastify/forwarded@3.1.2`
- `@fastify/merge-json-schemas@0.2.2`
- `@fastify/proxy-addr@5.1.3`
- `@pinojs/redact@0.4.0`
- `abstract-logging@2.0.1`
- `ajv-formats@3.0.1`
- `ajv@8.20.0`
- `atomic-sleep@1.0.0`
- `avvio@9.3.1`
- `cookie@2.0.2`
- `dequal@2.0.3`
- `fast-decode-uri-component@1.0.1`
- `fast-deep-equal@3.1.3`
- `fast-json-stringify@7.4.1`
- `fast-querystring@1.1.2`
- `fast-uri@3.1.9`
- `fast-uri@4.2.4`
- `fastify-plugin@6.0.1`
- `fastify@5.12.9`
- `fastq@1.20.3`
- `find-my-way@9.10.2`
- `ipaddr.js@2.5.0`
- `json-schema-ref-resolver@3.0.1`
- `json-schema-traverse@1.0.0`
- `light-my-request@6.8.4`
- `on-exit-leak-free@2.1.2`
- `pino-abstract-transport@3.0.0`
- `pino-std-serializers@7.1.0`
- `pino@10.4.0`
- `process-warning@5.1.1`
- `quick-format-unescaped@4.0.4`
- `real-require@1.0.0`
- `require-from-string@2.0.2`
- `ret@0.5.1`
- `reusify@1.1.0`
- `rfdc@1.4.1`
- `safe-regex2@5.1.2`
- `safe-stable-stringify@2.5.0`
- `secure-json-parse@4.1.1`
- `semver@7.8.6`
- `set-cookie-parser@4.0.0`
- `sonic-boom@4.2.1`
- `split2@4.2.0`
- `thread-stream@4.2.1`
- `toad-cache@3.7.4`

</details>

<a id="packages-50"></a>
<details>
<summary>TypeScript &#183; Fastify 5.12.9, Bun (50 packages)</summary>

- `@fastify/ajv-compiler@4.0.9`
- `@fastify/deepmerge@3.2.4`
- `@fastify/error@4.3.0`
- `@fastify/fast-json-stringify-compiler@5.2.0`
- `@fastify/formbody@9.0.2`
- `@fastify/forwarded@3.1.2`
- `@fastify/merge-json-schemas@0.2.2`
- `@fastify/proxy-addr@5.1.3`
- `@pinojs/redact@0.4.0`
- `abstract-logging@2.0.1`
- `ajv-formats@3.0.1`
- `ajv@8.20.0`
- `atomic-sleep@1.0.0`
- `avvio@9.3.1`
- `cookie@2.0.2`
- `dequal@2.0.3`
- `fast-decode-uri-component@1.0.1`
- `fast-deep-equal@3.1.3`
- `fast-json-stringify@7.4.1`
- `fast-querystring@1.1.2`
- `fast-uri@3.1.9`
- `fast-uri@4.2.4`
- `fastify-plugin@6.0.1`
- `fastify@5.12.9`
- `fastq@1.20.3`
- `find-my-way@9.10.2`
- `ipaddr.js@2.5.0`
- `json-schema-ref-resolver@3.0.1`
- `json-schema-traverse@1.0.0`
- `light-my-request@6.8.4`
- `on-exit-leak-free@2.1.2`
- `pino-abstract-transport@3.0.0`
- `pino-std-serializers@7.1.0`
- `pino@10.4.0`
- `process-warning@5.1.1`
- `quick-format-unescaped@4.0.4`
- `real-require@1.0.0`
- `require-from-string@2.0.2`
- `ret@0.5.1`
- `reusify@1.1.0`
- `rfdc@1.4.1`
- `safe-regex2@5.1.2`
- `safe-stable-stringify@2.5.0`
- `secure-json-parse@4.1.1`
- `semver@7.8.6`
- `set-cookie-parser@4.0.0`
- `sonic-boom@4.2.1`
- `split2@4.2.0`
- `thread-stream@4.2.1`
- `toad-cache@3.7.4`

</details>

<a id="packages-51"></a>
<details>
<summary>Common Lisp &#183; yason + cl-csv + cl-ppcre 2.1.2 ⚠ (Quicklisp 2026-11-29), SBCL image (10 packages)</summary>

- `yason 20261129-git`
- `cl-csv 20261129-git`
- `cl-ppcre 2.1.2 (20250622-git)`
- `alexandria 20261129-git`
- `trivial-gray-streams 20261129-git`
- `cl-interpol 20221106-git`
- `cl-unicode 20241012-git`
- `iterate release-d27d7ff4-git`
- `named-readtables 20261129-git`
- `mgl-pax 20261129-git`

</details>

<a id="packages-52"></a>
<details>
<summary>Common Lisp &#183; Hunchentoot 1.3.1 ⚠ (Quicklisp 2026-11-29), SBCL image (18 packages)</summary>

- `hunchentoot 1.3.1`
- `alexandria 20261129-git`
- `babel 20260101-git`
- `bordeaux-threads 0.9.4`
- `chunga 20260101-git`
- `cl-base64 20201016-git`
- `cl-fad 20261129-git`
- `cl-ppcre 2.1.2 (20250622-git)`
- `flexi-streams 20241012-git`
- `global-vars 20261129-git`
- `md5 20210630-git`
- `rfc2388 20180831-git`
- `split-sequence 2.0.1`
- `trivial-backtrace 20261129-git`
- `trivial-features 20261129-git`
- `trivial-garbage 20261129-git`
- `trivial-gray-streams 20261129-git`
- `usocket 0.9.0`

</details>

<a id="packages-53"></a>
<details>
<summary>Common Lisp &#183; Dexador (Quicklisp 2026-11-29) + SB-ALIEN GUI, SBCL image (30 packages)</summary>

- `dexador 20261129-git`
- `alexandria 20261129-git`
- `babel 20260101-git`
- `bordeaux-threads 0.9.4`
- `cffi 20261129-git`
- `chipz 20261129-git`
- `chunga 20260101-git`
- `cl-base64 20201016-git`
- `cl-cookie 20261129-git`
- `cl-ppcre 2.1.2 (20250622-git)`
- `cl-utilities 1.2.4`
- `fast-http 20261129-git`
- `fast-io 20221106-git`
- `flexi-streams 20241012-git`
- `global-vars 20261129-git`
- `idna 20261129-git`
- `local-time 20261129-git`
- `proc-parse 20190813-git`
- `quri 20260101-git`
- `smart-buffer 20211020-git`
- `split-sequence 2.0.1`
- `static-vectors 1.9.3`
- `trivial-features 20261129-git`
- `trivial-garbage 20261129-git`
- `trivial-gray-streams 20261129-git`
- `trivial-mimes 20260101-git`
- `usocket 0.9.0`
- `xsubseq 20170830-git`
- `winhttp 20241012-git (Windows only)`
- `cl+ssl 20261129-git (macOS only)`

</details>

<a id="packages-54"></a>
<details>
<summary>Common Lisp &#183; McCLIM (Quicklisp 2026-11-29, CLX backend), SBCL image (45 packages)</summary>

- `mcclim 20261129-git`
- `clx 20261129-git`
- `3bz 20261129-git`
- `acclimation 20241012-git`
- `alexandria 20261129-git`
- `babel 20260101-git`
- `bordeaux-threads 0.9.4`
- `cffi 20261129-git`
- `cl-dejavu 20210124-git`
- `cl-jpeg 20261129-git`
- `cl-pdf 20231021-git`
- `cl-ppcre 2.1.2 (20250622-git)`
- `cl-tga 20160318-git`
- `cl-unicode 20241012-git`
- `cl-vectors 20241012-git`
- `closer-mop 20261129-git`
- `cluffer 20241012-git`
- `clump 20160825-git`
- `deflate 20241012-git`
- `documentation-utils 20260101-git`
- `flexi-streams 20241012-git`
- `global-vars 20261129-git`
- `ieee-floats 20220220-git`
- `iterate release-d27d7ff4-git`
- `mmap 20261129-git`
- `monkeylib-binary-data 20111203-git`
- `nibbles 20261129-git`
- `opticl 20220220-git`
- `opticl-core 20171019-git`
- `parse-float 20260101-git`
- `pathname-utils 20261129-git`
- `pngload 20241012-git`
- `retrospectiff 20211209-git`
- `salza2 2.1`
- `skippy 1.3.12`
- `spatial-trees 20140826-git`
- `static-vectors 1.9.3`
- `swap-bytes 1.2`
- `trivial-features 20261129-git`
- `trivial-garbage 20261129-git`
- `trivial-gray-streams 20261129-git`
- `trivial-indent 20261129-git`
- `zpb-exif release-1.2.5`
- `zpb-ttf 20261129-git`
- `zpng 1.2.2`

</details>

<a id="packages-55"></a>
<details>
<summary>Common Lisp &#183; opticl 20220220-git ⚠ (Quicklisp 2026-11-29), SBCL image (28 packages)</summary>

- `opticl 20220220-git`
- `opticl-core 20171019-git`
- `alexandria 20261129-git`
- `babel 20260101-git`
- `cffi 20261129-git`
- `trivial-features 20261129-git`
- `cl-jpeg 20261129-git`
- `cl-tga 20160318-git`
- `pngload 20241012-git`
- `3bz 20261129-git`
- `nibbles 20261129-git`
- `mmap 20261129-git`
- `static-vectors v1.9.3`
- `swap-bytes v1.2`
- `documentation-utils 20260101-git`
- `trivial-indent 20261129-git`
- `zpng 1.2.2`
- `salza2 2.1`
- `retrospectiff 20211209-git`
- `deflate 20241012-git`
- `flexi-streams 20241012-git`
- `trivial-gray-streams 20261129-git`
- `ieee-floats 20220220-git`
- `monkeylib-binary-data 20111203-git`
- `parse-float 20260101-git`
- `pathname-utils 20261129-git`
- `skippy 1.3.12`
- `zpb-exif release-1.2.5`

</details>

<a id="packages-56"></a>
<details>
<summary>Haskell &#183; aeson 2.3.3.0 + cassava 0.5.4.1 (last release over a year ago) + regex-tdfa 1.3.2.7, GHC -O2 (cabal) (53 packages)</summary>

- `aeson@2.3.3.0`
- `ansi-terminal@1.1.5`
- `ansi-terminal-types@1.1.3`
- `assoc@1.1.1`
- `attoparsec@0.14.4`
- `base-orphans@0.9.4`
- `bifunctors@5.6.3`
- `cassava@0.5.4.1`
- `character-ps@0.1`
- `colour@2.3.7`
- `comonad@5.0.10`
- `contravariant@1.5.6`
- `data-fix@0.3.4`
- `distributive@0.6.3`
- `dlist@1.0`
- `hashable@1.5.1.0`
- `hsc2hs@0.68.10`
- `indexed-traversable@0.1.5`
- `indexed-traversable-instances@0.1.2.1`
- `integer-conversion@0.1.1`
- `integer-logarithms@1.0.5`
- `network-uri@2.6.4.2`
- `OneTuple@0.4.3`
- `Only@0.1`
- `optparse-applicative@0.19.0.0`
- `prettyprinter@1.7.2`
- `prettyprinter-ansi-terminal@1.1.4`
- `primitive@0.9.1.0`
- `QuickCheck@2.19.0.0`
- `random@1.3.1`
- `regex-base@0.94.0.3`
- `regex-tdfa@1.3.2.7`
- `scientific@0.3.10.0`
- `semialign@1.4`
- `semigroupoids@6.0.2`
- `splitmix@0.1.3.2`
- `StateVar@1.2.2`
- `strict@0.5.1`
- `tagged@0.8.11`
- `tasty@1.5.5`
- `terminal-size@0.3.4`
- `text-iso8601@0.2.0.0`
- `text-short@0.1.6.1`
- `th-abstraction@0.7.2.0`
- `th-compat@0.1.7`
- `these@1.2.1`
- `time-compat@1.9.9`
- `transformers-compat@0.8`
- `unordered-containers@0.2.21.1`
- `uuid-types@1.0.6.1`
- `vector@0.13.2.0`
- `vector-stream@0.1.0.1`
- `witherable@0.5`

</details>

<a id="packages-57"></a>
<details>
<summary>Haskell &#183; servant-server 0.20.3.0 + Warp 3.4.22 + lucid 2.11 (threaded RTS, -N), GHC -O2 (cabal) (131 packages)</summary>

- `aeson@2.3.3.0`
- `ansi-terminal@1.1.5`
- `ansi-terminal-types@1.1.3`
- `appar@0.1.8`
- `assoc@1.1.1`
- `async@2.2.6`
- `attoparsec@0.14.4`
- `auto-update@0.2.8`
- `base-compat@0.15.0`
- `base-orphans@0.9.4`
- `base16@2.0`
- `base64@2.1`
- `base64-bytestring@1.2.1.0`
- `bifunctors@5.6.3`
- `bitvec@1.1.6.0`
- `blaze-builder@0.4.4.1`
- `blaze-html@0.9.2.0`
- `blaze-markup@0.8.3.0`
- `boring@0.2.2.1`
- `bsb-http-chunked@0.0.0.4`
- `byteorder@1.0.4`
- `call-stack@0.4.0`
- `case-insensitive@1.2.2.0`
- `character-ps@0.1`
- `colour@2.3.7`
- `comonad@5.0.10`
- `conduit@1.3.6.1`
- `conduit-extra@1.3.8`
- `constraints@0.14.4`
- `contravariant@1.5.6`
- `cookie@0.5.1`
- `cryptohash-md5@0.11.101.0`
- `crypton@2.3.2`
- `crypton-asn1-encoding@0.11.0`
- `crypton-asn1-parse@0.10.0`
- `crypton-asn1-types@0.4.1`
- `crypton-pem@0.3.0`
- `crypton-x509@1.11.1`
- `data-default@0.8.0.2`
- `data-default-class@0.2.0.0`
- `data-fix@0.3.4`
- `dec@0.0.6`
- `distributive@0.6.3`
- `dlist@1.0`
- `easy-file@0.2.6`
- `fast-logger@3.3.0`
- `file-embed@0.0.16.0`
- `generics-sop@0.5.1.4`
- `hashable@1.5.1.0`
- `hsc2hs@0.68.10`
- `http-api-data@0.7`
- `http-date@0.0.13`
- `http-media@0.8.1.1`
- `http-semantics@0.4.2`
- `http-types@0.12.6`
- `http2@5.4.14`
- `HUnit@1.6.2.0`
- `indexed-traversable@0.1.5`
- `indexed-traversable-instances@0.1.2.1`
- `integer-conversion@0.1.1`
- `integer-logarithms@1.0.5`
- `iproute@1.8.0`
- `lucid@2.11.20260427`
- `mime-types@0.1.2.2`
- `mmorph@1.2.2`
- `monad-control@1.0.3.1`
- `mono-traversable@1.0.21.0`
- `network@3.2.16.0`
- `network-byte-order@0.1.10`
- `network-control@0.1.7`
- `network-uri@2.6.4.2`
- `old-locale@1.0.0.7`
- `OneTuple@0.4.3`
- `optparse-applicative@0.19.0.0`
- `prettyprinter@1.7.2`
- `prettyprinter-ansi-terminal@1.1.4`
- `primitive@0.9.1.0`
- `psqueues@0.2.8.3`
- `QuickCheck@2.18.0.0`
- `ram@0.22.1`
- `random@1.3.1`
- `recv@0.1.3`
- `resourcet@1.3.0`
- `scientific@0.3.10.0`
- `semialign@1.4`
- `semigroupoids@6.0.2`
- `servant@0.20.3.0`
- `servant-lucid@0.9.0.6`
- `servant-server@0.20.3.0`
- `simple-sendfile@0.2.34`
- `singleton-bool@0.1.8`
- `some@1.1`
- `sop-core@0.5.0.2`
- `split@0.2.5.1`
- `splitmix@0.1.3.2`
- `StateVar@1.2.2`
- `streaming-commons@0.2.3.1`
- `strict@0.5.1`
- `tagged@0.8.11`
- `tasty@1.5.5`
- `terminal-size@0.3.4`
- `text-iso8601@0.1.1.2`
- `text-short@0.1.6.1`
- `th-abstraction@0.7.2.0`
- `th-compat@0.1.7`
- `these@1.2.1`
- `time-compat@1.9.9`
- `time-hourglass@0.3.0`
- `time-manager@0.5.2`
- `transformers-base@0.4.6.1`
- `transformers-compat@0.7.2`
- `typed-process@0.2.13.0`
- `unix-compat@0.7.4.1`
- `unix-time@0.6.0`
- `unliftio-core@0.2.1.0`
- `unordered-containers@0.2.21.1`
- `utf8-string@1.0.2`
- `uuid-types@1.0.6.1`
- `vault@0.3.2.0`
- `vector@0.13.2.0`
- `vector-algorithms@0.9.1.1`
- `vector-stream@0.1.0.1`
- `wai@3.2.5`
- `wai-app-static@3.2.1`
- `wai-extra@3.1.18`
- `wai-logger@2.5.1`
- `warp@3.4.22`
- `witherable@0.5`
- `word8@0.1.4`
- `zlib@0.7.1.1`
- `zlib-clib@1.4`

</details>

<a id="packages-58"></a>
<details>
<summary>Haskell &#183; http-client 0.7.19 (last release over a year ago), GHC -O2 (cabal) (24 packages)</summary>

- `appar@0.1.8`
- `async@2.2.6`
- `base64-bytestring@1.2.1.0`
- `blaze-builder@0.4.4.1`
- `case-insensitive@1.2.2.0`
- `cookie@0.5.1`
- `data-default@0.8.0.2`
- `data-default-class@0.2.0.0`
- `hashable@1.5.1.0`
- `hsc2hs@0.68.10`
- `http-client@0.7.19`
- `http-types@0.12.6`
- `iproute@1.8.0`
- `mime-types@0.1.2.2`
- `network@3.2.16.0`
- `network-uri@2.6.4.2`
- `random@1.3.1`
- `safe@0.3.21`
- `splitmix@0.1.3.2`
- `streaming-commons@0.2.3.1`
- `th-compat@0.1.7`
- `unordered-containers@0.2.21.1`
- `zlib@0.7.1.1`
- `zlib-clib@1.4`

</details>

<a id="packages-59"></a>
<details>
<summary>Haskell &#183; GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) (67 packages)</summary>

- `ansi-terminal@1.1.5`
- `ansi-terminal-types@1.1.3`
- `async@2.2.6`
- `attoparsec@0.14.4`
- `bitvec@1.1.6.0`
- `blaze-builder@0.4.4.1`
- `blaze-html@0.9.2.0`
- `blaze-markup@0.8.3.0`
- `cabal-doctest@1.0.13`
- `colour@2.3.7`
- `conduit@1.3.6.1`
- `conduit-extra@1.3.8`
- `data-default@0.8.0.2`
- `gi-cairo@1.0.31`
- `gi-freetype2@2.0.6`
- `gi-gdk4@4.0.11`
- `gi-gdkpixbuf@2.0.33`
- `gi-gio@2.0.39`
- `gi-glib@2.0.31`
- `gi-gmodule@2.0.7`
- `gi-gobject@2.0.32`
- `gi-graphene@1.0.9`
- `gi-gsk@4.0.10`
- `gi-gtk4@4.0.13`
- `gi-harfbuzz@0.0.11`
- `gi-pango@1.0.32`
- `happy@2.2`
- `happy-lib@2.2`
- `hashable@1.5.1.0`
- `haskell-gi@0.27.0`
- `haskell-gi-base@0.26.9`
- `haskell-gi-overloading@1.0`
- `haskell-lexer@1.2.1`
- `hsc2hs@0.68.10`
- `indexed-profunctors@0.1.1.1`
- `indexed-traversable@0.1.5`
- `integer-logarithms@1.0.5`
- `mono-traversable@1.0.21.0`
- `network@3.2.16.0`
- `optics-core@0.4.2`
- `optparse-applicative@0.19.0.0`
- `pretty-show@1.10`
- `prettyprinter@1.7.2`
- `prettyprinter-ansi-terminal@1.1.4`
- `primitive@0.9.1.0`
- `random@1.3.1`
- `regex-base@0.94.0.3`
- `regex-tdfa@1.3.2.7`
- `resourcet@1.3.0`
- `safe@0.3.21`
- `scientific@0.3.10.0`
- `split@0.2.5.1`
- `splitmix@0.1.3.2`
- `streaming-commons@0.2.3.1`
- `tagged@0.9`
- `tasty@1.5.5`
- `terminal-size@0.3.4`
- `typed-process@0.2.13.0`
- `unliftio-core@0.2.1.0`
- `unordered-containers@0.2.21.1`
- `vector@0.13.2.0`
- `vector-algorithms@0.9.1.1`
- `vector-stream@0.1.0.1`
- `xdg-basedir@0.2.2`
- `xml-conduit@1.10.1.0`
- `xml-types@0.3.8`
- `zlib@0.7.1.1`

</details>

<a id="packages-60"></a>
<details>
<summary>Python &#183; FastAPI 0.167 + uvicorn 0.56 (h11, asyncio), CPython (17 packages)</summary>

- `fastapi==0.167.0`
- `uvicorn==0.56.0`
- `Jinja2==3.1.6`
- `python-multipart==0.0.34`
- `annotated-doc==0.0.7`
- `annotated-types==0.8.0`
- `anyio==4.16.0`
- `click==8.5.1`
- `h11==0.16.0`
- `idna==3.22`
- `MarkupSafe==3.0.4`
- `opentelemetry-api==1.46.1`
- `pydantic==2.14.4`
- `pydantic_core==2.50.5`
- `starlette==1.10.0`
- `typing_extensions==4.16.0`
- `typing-inspection==0.4.5`

</details>

<a id="packages-61"></a>
<details>
<summary>Python &#183; Flask 3.1 on waitress 3.0 (WSGI, 4 threads), CPython (8 packages)</summary>

- `Flask==3.1.3`
- `Werkzeug==3.1.9`
- `Jinja2==3.1.6`
- `MarkupSafe==3.0.4`
- `itsdangerous==2.2.0`
- `click==8.5.1`
- `blinker==1.9.0`
- `waitress==3.0.2`

</details>

<a id="packages-62"></a>
<details>
<summary>Python &#183; Django 6.1 on waitress 3.0 (WSGI, 4 threads), CPython (5 packages)</summary>

- `Django==6.1.4`
- `asgiref==3.13.0`
- `sqlparse==0.6.1`
- `tzdata==2026.6`
- `waitress==3.0.2`

</details>

<a id="packages-63"></a>
<details>
<summary>Python &#183; requests 2.34 (HTTP client) + tkinter, CPython (5 packages)</summary>

- `requests==2.34.2`
- `charset-normalizer==3.5.3`
- `idna==3.22`
- `urllib3==2.8.0`
- `certifi==2026.11.20`

</details>

<a id="packages-64"></a>
<details>
<summary>Python &#183; pandas 3.1 (+ NumPy 2.5), CPython (4 packages)</summary>

- `pandas==3.1.2`
- `numpy==2.5.5`
- `python-dateutil==4.0.0`
- `tzdata==2026.6`

</details>

<a id="packages-65"></a>
<details>
<summary>PHP &#183; Laravel 13.46.0 (php -S, OPcache, no JIT), PHP (75 packages)</summary>

- `brick/math@1.0.0`
- `carbonphp/carbon-doctrine-types@3.2.1`
- `dflydev/dot-access-data@3.0.3`
- `doctrine/inflector@2.1.1`
- `doctrine/lexer@3.0.3`
- `dragonmantank/cron-expression@3.6.1`
- `egulias/email-validator@4.0.5`
- `fruitcake/php-cors@1.4.0`
- `graham-campbell/result-type@1.2.0`
- `guzzlehttp/guzzle@8.7.0`
- `guzzlehttp/promises@3.2.0`
- `guzzlehttp/psr7@3.6.1`
- `guzzlehttp/uri-template@2.0.1`
- `laravel/framework@13.46.0`
- `laravel/prompts@0.3.29`
- `laravel/serializable-closure@2.2.0`
- `league/commonmark@2.10.12`
- `league/config@1.2.0`
- `league/flysystem-local@3.35.3`
- `league/flysystem@3.36.0`
- `league/mime-type-detection@1.17.0`
- `league/uri-interfaces@7.10.1`
- `league/uri@7.10.1`
- `monolog/monolog@3.13.0`
- `nesbot/carbon@3.15.2`
- `nette/schema@1.4.0`
- `nette/utils@4.1.6`
- `nunomaduro/termwind@2.4.1`
- `phpoption/phpoption@1.10.0`
- `psr/clock@1.0.0`
- `psr/container@2.0.2`
- `psr/event-dispatcher@1.0.0`
- `psr/http-client@1.0.3`
- `psr/http-factory@1.1.0`
- `psr/http-message@2.0`
- `psr/log@3.0.2`
- `psr/simple-cache@3.0.0`
- `ramsey/collection@2.1.1`
- `ramsey/uuid@4.10.0`
- `symfony/clock@7.4.21`
- `symfony/console@7.4.26`
- `symfony/css-selector@7.4.26`
- `symfony/deprecation-contracts@3.8.1`
- `symfony/error-handler@7.4.26`
- `symfony/event-dispatcher-contracts@3.8.1`
- `symfony/event-dispatcher@7.4.17`
- `symfony/finder@7.4.26`
- `symfony/http-foundation@7.4.26`
- `symfony/http-kernel@7.4.26`
- `symfony/mailer@7.4.26`
- `symfony/mime@7.4.26`
- `symfony/polyfill-ctype@1.37.0`
- `symfony/polyfill-intl-grapheme@1.44.1`
- `symfony/polyfill-intl-idn@1.43.0`
- `symfony/polyfill-intl-normalizer@1.43.0`
- `symfony/polyfill-mbstring@1.44.1`
- `symfony/polyfill-php80@1.43.0`
- `symfony/polyfill-php82@1.43.0`
- `symfony/polyfill-php83@1.44.1`
- `symfony/polyfill-php84@1.43.0`
- `symfony/polyfill-php85@1.44.0`
- `symfony/polyfill-php86@1.44.1`
- `symfony/polyfill-time@1.42.0`
- `symfony/polyfill-uuid@1.43.0`
- `symfony/process@7.4.26`
- `symfony/routing@7.4.26`
- `symfony/service-contracts@3.8.1`
- `symfony/string@7.4.26`
- `symfony/translation-contracts@3.8.1`
- `symfony/translation@7.4.26`
- `symfony/uid@7.4.26`
- `symfony/var-dumper@7.4.26`
- `tijsverkoyen/css-to-inline-styles@2.4.0`
- `vlucas/phpdotenv@5.8.1`
- `voku/portable-ascii@2.1.1`

</details>

<a id="packages-66"></a>
<details>
<summary>PHP &#183; Guzzle 8.7.0, PHP (Zend VM, no JIT) (9 packages)</summary>

- `guzzlehttp/guzzle@8.7.0`
- `guzzlehttp/promises@3.2.0`
- `guzzlehttp/psr7@3.6.1`
- `psr/http-client@1.0.3`
- `psr/http-factory@1.1.0`
- `psr/http-message@2.0`
- `symfony/deprecation-contracts@3.8.1`
- `symfony/polyfill-php80@1.43.0`
- `symfony/polyfill-php82@1.43.0`

</details>

<a id="packages-67"></a>
<details>
<summary>PHP &#183; Symfony 7.4.26 (php -S, OPcache, no JIT), PHP (25 packages)</summary>

- `psr/cache@3.0.0`
- `psr/container@2.0.2`
- `psr/event-dispatcher@1.0.0`
- `psr/log@3.0.2`
- `symfony/cache-contracts@3.8.1`
- `symfony/cache@7.4.26`
- `symfony/config@7.4.26`
- `symfony/dependency-injection@7.4.26`
- `symfony/deprecation-contracts@3.8.1`
- `symfony/error-handler@7.4.26`
- `symfony/event-dispatcher-contracts@3.8.1`
- `symfony/event-dispatcher@7.4.17`
- `symfony/filesystem@7.4.26`
- `symfony/finder@7.4.26`
- `symfony/framework-bundle@7.4.26`
- `symfony/http-foundation@7.4.26`
- `symfony/http-kernel@7.4.26`
- `symfony/polyfill-ctype@1.37.0`
- `symfony/polyfill-mbstring@1.44.1`
- `symfony/polyfill-php83@1.44.1`
- `symfony/polyfill-php85@1.44.0`
- `symfony/routing@7.4.26`
- `symfony/service-contracts@3.8.1`
- `symfony/var-dumper@7.4.26`
- `symfony/var-exporter@7.4.22`

</details>

<a id="packages-68"></a>
<details>
<summary>Perl &#183; libwww-perl 6.83 (LWP::UserAgent) + Prima 1.78 (CPAN), perl (19 packages)</summary>

- `libwww-perl 6.83`
- `HTTP::Message 7.04`
- `URI 5.40`
- `Net::HTTP 6.24`
- `HTML::Parser 3.87`
- `HTML::Tagset 3.24`
- `HTTP::Date 6.08`
- `TimeDate 2.36`
- `LWP::MediaTypes 6.05`
- `Encode::Locale 1.05`
- `IO::HTML 1.004`
- `Clone 0.51`
- `MIME::Base32 1.303`
- `File::Listing 6.16`
- `HTTP::Negotiate 6.01`
- `HTTP::Cookies 6.12`
- `WWW::RobotRules 6.03`
- `Try::Tiny 0.32`
- `Prima 1.78`

</details>

<a id="packages-69"></a>
<details>
<summary>Lua &#183; lua-cjson 2.1.0.10 + lrexlib-pcre2 2.9.4 + ftcsv 1.5.0 (last release over a year ago) (LuaRocks), Lua (PUC-Rio) (4 packages)</summary>

- `lua-cjson 2.1.0.10`
- `lrexlib-pcre2 2.9.4`
- `PCRE2 10.49 (C library; Ubuntu 10.42, macOS Homebrew 10.49)`
- `ftcsv 1.5.0`

</details>

<a id="packages-70"></a>
<details>
<summary>Lua &#183; Pegasus 1.1.0 (LuaRocks), Lua (PUC-Rio) (6 packages)</summary>

- `pegasus 1.1.0`
- `luasocket 3.1.0`
- `luafilesystem 1.9.0`
- `mimetypes 1.1.0`
- `lzlib 0.4.1.53`
- `zlib 1.3.1 (C library; system zlib on Ubuntu/macOS)`

</details>

<a id="packages-71"></a>
<details>
<summary>R &#183; jsonlite 2.0.0 ⚠ + readr 2.2.0 + dplyr 1.2.1 (CRAN), Rscript (27 packages)</summary>

- `jsonlite 2.0.0`
- `readr 2.2.0`
- `dplyr 1.2.1`
- `cli 3.6.6`
- `clipr 0.8.1`
- `crayon 1.5.3`
- `glue 1.8.1`
- `hms 1.1.4`
- `lifecycle 1.0.5`
- `R6 2.6.1`
- `rlang 1.3.0`
- `tibble 3.3.1`
- `vroom 1.7.1`
- `withr 3.0.3`
- `cpp11 0.5.5`
- `tzdb 0.5.0`
- `pkgconfig 2.0.3`
- `vctrs 0.7.3`
- `magrittr 2.0.5`
- `pillar 1.11.1`
- `bit64 4.8.6`
- `tidyselect 1.2.1`
- `progress 1.2.3`
- `bit 4.6.0`
- `utf8 1.2.6`
- `prettyunits 1.2.0`
- `generics 0.1.4`

</details>

<a id="packages-72"></a>
<details>
<summary>R &#183; plumber 1.3.3 (CRAN), Rscript (20 packages)</summary>

- `plumber 1.3.3`
- `httpuv 1.6.17`
- `later 1.4.8`
- `promises 1.5.0`
- `Rcpp 1.1.2`
- `R6 2.6.1`
- `rlang 1.3.0`
- `lifecycle 1.0.5`
- `cli 3.6.6`
- `crayon 1.5.3`
- `jsonlite 2.0.0`
- `magrittr 2.0.5`
- `mime 0.13`
- `sodium 1.4.0`
- `stringi 1.8.9`
- `swagger 5.36.0`
- `webutils 1.2.3`
- `fastmap 1.2.0`
- `otel 0.3.0`
- `curl 8.2.0`

</details>

<a id="packages-73"></a>
<details>
<summary>R &#183; httr2 1.3.0 (CRAN) + tcltk, Rscript (13 packages)</summary>

- `httr2 1.3.0`
- `curl 8.2.0`
- `openssl 3.0.0`
- `askpass 1.2.1`
- `sys 3.4.3`
- `cli 3.6.6`
- `glue 1.8.1`
- `lifecycle 1.0.5`
- `magrittr 2.0.5`
- `R6 2.6.1`
- `rlang 1.3.0`
- `vctrs 0.7.3`
- `withr 3.0.3`

</details>

<a id="packages-74"></a>
<details>
<summary>R &#183; magick 2.9.1 (CRAN, ImageMagick) + tcltk, Rscript (4 packages)</summary>

- `magick 2.9.1`
- `Rcpp 1.1.2`
- `magrittr 2.0.5`
- `curl 8.2.0`

</details>

## GUI and web options

How many real ways a language gives you to build a desktop GUI or a web server, counted from passing results only (config/options.json). Weights: first-party 1, first-party basic HTTP server 0.5, third-party 0.6, raw OS API or hand-written HTTP 0.2; each times the share of the area's tasks the option passed on that machine. Score = 0 → 0, 1 → 50, 2 → 75, 3 → 90, 4 → 100 (linear in between). A needed area with no option but raw ones costs 15 points off the total. The std count uses first-party and raw options only, the libs count all of them.

### Options on `linux-wsl2-x86-64-intel-core-i9-14900kf`

| Language | Desktop GUI (std / libs → score) | Web / API server (std / libs → score) | Desktop GUI options | Web / API server options |
|---|---:|---:|---|---|
| x86-64 Assembly | 0.1 / 0.1 → 5 **none** | 0.2 / 0.2 → 10 **none** | Win32 / Xlib (OS API) (raw OS API / sockets, 2/4) | HTTP on sockets (raw OS API / sockets, 3/3) |
| C | 0.1 / 0.7 → 35 | 0.2 / 0.8 → 40 | Win32 / AppKit / Xlib (OS API) (raw OS API / sockets, 2/4); GTK 4 (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); libmicrohttpd (third-party, 3/3) |
| C++ | 0.1 / 1.3 → 58 | 0.2 / 1.4 → 60 | Win32 / AppKit / Xlib (OS API) (raw OS API / sockets, 2/4); Qt (third-party, 4/4); wxWidgets (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); cpp-httplib (third-party, 3/3); Drogon (third-party, 3/3) |
| Rust | 0.1 / 1.3 → 58 | 0.2 / 1.4 → 60 | Win32 / AppKit / Xlib (FFI) (raw OS API / sockets, 2/4); egui (third-party, 4/4); iced (third-party, 4/4) | HTTP on std::net (raw OS API / sockets, 3/3); axum (third-party, 3/3); actix-web (third-party, 3/3) |
| Go | 0 / 0.6 → 30 | 1 / 2.2 → 78 | Win32 (OS API) (raw OS API / sockets, 0/4); Fyne (third-party, 4/4) | net/http + html/template (first-party, 3/3); Gin (third-party, 3/3); Echo (third-party, 3/3) |
| Swift | 0.1 / 0.1 → 5 **none** | 0.2 / 1.2 → 55 | Win32 / Xlib (OS API) (raw OS API / sockets, 2/4) | HTTP on sockets (raw OS API / sockets, 3/3); Vapor (third-party, 2/3); Hummingbird (third-party, 3/3) |
| Objective-C | 0 / 0.6 → 30 | 0.2 / 0.2 → 10 **none** | GNUstep GUI (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3) |
| Fortran | 0.1 / 0.7 → 35 | 0.2 / 0.2 → 10 **none** | Win32 / AppKit / Xlib (OS API) (raw OS API / sockets, 2/4); GTK 4 (gtk-fortran) (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3) |
| C# | 0 / 0.6 → 30 | 1 / 1 → 50 | Windows Forms (first-party, 0/4); Avalonia (third-party, 4/4) | ASP.NET Core (first-party, 3/3) |
| Visual Basic .NET | 0 / 0.6 → 30 | 1 / 1 → 50 | Windows Forms (first-party, 0/4); Avalonia (third-party, 4/4) | ASP.NET Core (first-party, 3/3) |
| Java | 3 / 3.6 → 96 | 0.5 / 1.7 → 68 | Swing (first-party, 4/4); AWT (first-party, 4/4); JavaFX (first-party, 4/4); SWT (third-party, 4/4) | JDK HttpServer (first-party, basic, 3/3); Spring Boot (third-party, 3/3); Quarkus (third-party, 3/3) |
| Kotlin | 3 / 3 → 90 | 1.5 / 2.1 → 77 | Swing (first-party, 4/4); AWT (first-party, 4/4); Compose Multiplatform (first-party, 4/4) | JDK HttpServer (first-party, basic, 3/3); Ktor (first-party, 3/3); Spring Boot (third-party, 3/3) |
| JavaScript | 0.1 / 0.7 → 35 | 0.5 / 1.7 → 68 | Win32 / AppKit / Xlib (FFI) (raw OS API / sockets, 2/4); Electron (third-party, 4/4) | node:http / Deno.serve / Bun.serve (first-party, basic, 3/3); Express (third-party, 3/3); Fastify (third-party, 3/3) |
| TypeScript | 0.1 / 0.7 → 35 | 0.5 / 1.7 → 68 | Win32 / AppKit / Xlib (FFI) (raw OS API / sockets, 2/4); Electron (third-party, 4/4) | node:http / Deno.serve / Bun.serve (first-party, basic, 3/3); Express (third-party, 3/3); Fastify (third-party, 3/3) |
| Common Lisp | 0.1 / 0.7 → 35 | 0.2 / 0.8 → 40 | Win32 / AppKit / Xlib (SB-ALIEN) (raw OS API / sockets, 2/4); McCLIM (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); Hunchentoot (third-party, 3/3) |
| Haskell | 0.1 / 0.7 → 35 | 0.2 / 0.8 → 40 | Win32 / AppKit / Xlib (OS API) (raw OS API / sockets, 2/4); GTK 4 (gi-gtk4) (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); Servant + Warp (third-party, 3/3) |
| Python | 1.1 / 1.7 → 68 | 0.5 / 2.3 → 80 | tkinter (first-party, 4/4); Win32 / AppKit / Xlib (ctypes) (raw OS API / sockets, 2/4); PySide6 (Qt) (third-party, 4/4) | http.server (first-party, basic, 3/3); FastAPI (third-party, 3/3); Django (third-party, 3/3); Flask (third-party, 3/3) |
| PHP | 0.1 / 0.1 → 5 **none** | 0.2 / 1.4 → 60 | Win32 / AppKit / Xlib (FFI) (raw OS API / sockets, 2/4) | HTTP on sockets (raw OS API / sockets, 3/3); Laravel (third-party, 3/3); Symfony (third-party, 3/3) |
| Perl | 0 / 0.45 → 23 | 0.2 / 1.4 → 60 | Prima (third-party, 3/4) | HTTP on sockets (raw OS API / sockets, 3/3); Mojolicious (third-party, 3/3); Dancer2 (third-party, 3/3) |
| Lua | 0 / 0 → 0 **none** | 0 / 0.6 → 30 |  | Pegasus (third-party, 3/3) |
| R | 1 / 1 → 50 | 0.2 / 0.8 → 40 | tcltk (first-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); plumber (third-party, 3/3) |

### Options on `windows-x86-64-intel-core-i9-14900kf`

| Language | Desktop GUI (std / libs → score) | Web / API server (std / libs → score) | Desktop GUI options | Web / API server options |
|---|---:|---:|---|---|
| x86-64 Assembly | 0.2 / 0.2 → 10 **none** | 0.2 / 0.2 → 10 **none** | Win32 / Xlib (OS API) (raw OS API / sockets, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3) |
| C | 0.2 / 0.8 → 40 | 0.2 / 0.8 → 40 | Win32 / AppKit / Xlib (OS API) (raw OS API / sockets, 4/4); GTK 4 (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); libmicrohttpd (third-party, 3/3) |
| C++ | 1.2 / 2.4 → 81 | 0.2 / 1.4 → 60 | Win32 / AppKit / Xlib (OS API) (raw OS API / sockets, 4/4); MFC (first-party, 4/4); Qt (third-party, 4/4); wxWidgets (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); cpp-httplib (third-party, 3/3); Drogon (third-party, 3/3) |
| Rust | 0.2 / 1.4 → 60 | 0.2 / 1.4 → 60 | Win32 / AppKit / Xlib (FFI) (raw OS API / sockets, 4/4); egui (third-party, 4/4); iced (third-party, 4/4) | HTTP on std::net (raw OS API / sockets, 3/3); axum (third-party, 3/3); actix-web (third-party, 3/3) |
| Go | 0.2 / 0.8 → 40 | 1 / 2.2 → 78 | Win32 (OS API) (raw OS API / sockets, 4/4); Fyne (third-party, 4/4) | net/http + html/template (first-party, 3/3); Gin (third-party, 3/3); Echo (third-party, 3/3) |
| Swift | 0.2 / 0.2 → 10 **none** | 0.2 / 0.2 → 10 **none** | Win32 / Xlib (OS API) (raw OS API / sockets, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3) |
| Objective-C | 0 / 0 → 0 **none** | 0 / 0 → 0 **none** |  |  |
| Fortran | 0.2 / 0.8 → 40 | 0.2 / 0.2 → 10 **none** | Win32 / AppKit / Xlib (OS API) (raw OS API / sockets, 4/4); GTK 4 (gtk-fortran) (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3) |
| C# | 4 / 4.6 → 100 | 1 / 1 → 50 | Windows Forms (first-party, 4/4); WPF (first-party, 4/4); WinUI 3 (first-party, 4/4); .NET MAUI (first-party, 4/4); Avalonia (third-party, 4/4) | ASP.NET Core (first-party, 3/3) |
| Visual Basic .NET | 2 / 2.6 → 84 | 1 / 1 → 50 | Windows Forms (first-party, 4/4); WPF (first-party, 4/4); Avalonia (third-party, 4/4) | ASP.NET Core (first-party, 3/3) |
| Java | 3 / 3.6 → 96 | 0.5 / 1.7 → 68 | Swing (first-party, 4/4); AWT (first-party, 4/4); JavaFX (first-party, 4/4); SWT (third-party, 4/4) | JDK HttpServer (first-party, basic, 3/3); Spring Boot (third-party, 3/3); Quarkus (third-party, 3/3) |
| Kotlin | 3 / 3 → 90 | 1.5 / 2.1 → 77 | Swing (first-party, 4/4); AWT (first-party, 4/4); Compose Multiplatform (first-party, 4/4) | JDK HttpServer (first-party, basic, 3/3); Ktor (first-party, 3/3); Spring Boot (third-party, 3/3) |
| JavaScript | 0.2 / 0.8 → 40 | 0.5 / 1.7 → 68 | Win32 / AppKit / Xlib (FFI) (raw OS API / sockets, 4/4); Electron (third-party, 4/4) | node:http / Deno.serve / Bun.serve (first-party, basic, 3/3); Express (third-party, 3/3); Fastify (third-party, 3/3) |
| TypeScript | 0.2 / 0.8 → 40 | 0.5 / 1.7 → 68 | Win32 / AppKit / Xlib (FFI) (raw OS API / sockets, 4/4); Electron (third-party, 4/4) | node:http / Deno.serve / Bun.serve (first-party, basic, 3/3); Express (third-party, 3/3); Fastify (third-party, 3/3) |
| Common Lisp | 0.2 / 0.2 → 10 **none** | 0.2 / 0.8 → 40 | Win32 / AppKit / Xlib (SB-ALIEN) (raw OS API / sockets, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); Hunchentoot (third-party, 3/3) |
| Haskell | 0.2 / 0.8 → 40 | 0.2 / 0.8 → 40 | Win32 / AppKit / Xlib (OS API) (raw OS API / sockets, 4/4); GTK 4 (gi-gtk4) (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); Servant + Warp (third-party, 3/3) |
| Python | 1.2 / 1.8 → 70 | 0.5 / 2.3 → 80 | tkinter (first-party, 4/4); Win32 / AppKit / Xlib (ctypes) (raw OS API / sockets, 4/4); PySide6 (Qt) (third-party, 4/4) | http.server (first-party, basic, 3/3); FastAPI (third-party, 3/3); Django (third-party, 3/3); Flask (third-party, 3/3) |
| PHP | 0.2 / 0.2 → 10 **none** | 0.2 / 1.4 → 60 | Win32 / AppKit / Xlib (FFI) (raw OS API / sockets, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); Laravel (third-party, 3/3); Symfony (third-party, 3/3) |
| Perl | 0 / 0.6 → 30 | 0.2 / 1.4 → 60 | Prima (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); Mojolicious (third-party, 3/3); Dancer2 (third-party, 3/3) |
| Lua | 0 / 0 → 0 **none** | 0 / 0.6 → 30 |  | Pegasus (third-party, 3/3) |
| R | 1 / 1 → 50 | 0.2 / 0.8 → 40 | tcltk (first-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); plumber (third-party, 3/3) |

### Options on `darwin-arm64-apple-m4`

| Language | Desktop GUI (std / libs → score) | Web / API server (std / libs → score) | Desktop GUI options | Web / API server options |
|---|---:|---:|---|---|
| x86-64 Assembly | 0 / 0 → 0 **none** | 0 / 0 → 0 **none** |  |  |
| C | 0.2 / 0.8 → 40 | 0.2 / 0.8 → 40 | Win32 / AppKit / Xlib (OS API) (raw OS API / sockets, 4/4); GTK 4 (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); libmicrohttpd (third-party, 3/3) |
| C++ | 0.2 / 1.4 → 60 | 0.2 / 1.4 → 60 | Win32 / AppKit / Xlib (OS API) (raw OS API / sockets, 4/4); Qt (third-party, 4/4); wxWidgets (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); cpp-httplib (third-party, 3/3); Drogon (third-party, 3/3) |
| Rust | 0.2 / 1.4 → 60 | 0.2 / 1.4 → 60 | Win32 / AppKit / Xlib (FFI) (raw OS API / sockets, 4/4); egui (third-party, 4/4); iced (third-party, 4/4) | HTTP on std::net (raw OS API / sockets, 3/3); axum (third-party, 3/3); actix-web (third-party, 3/3) |
| Go | 0 / 0.6 → 30 | 1 / 2.2 → 78 | Win32 (OS API) (raw OS API / sockets, 0/4); Fyne (third-party, 4/4) | net/http + html/template (first-party, 3/3); Gin (third-party, 3/3); Echo (third-party, 3/3) |
| Swift | 2 / 2 → 75 | 0.2 / 1.2 → 55 | AppKit (first-party, 4/4); SwiftUI (first-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); Vapor (third-party, 2/3); Hummingbird (third-party, 3/3) |
| Objective-C | 1 / 1 → 50 | 0.2 / 0.2 → 10 **none** | AppKit (first-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3) |
| Fortran | 0.2 / 0.8 → 40 | 0.2 / 0.2 → 10 **none** | Win32 / AppKit / Xlib (OS API) (raw OS API / sockets, 4/4); GTK 4 (gtk-fortran) (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3) |
| C# | 1 / 1.6 → 65 | 1 / 1 → 50 | Windows Forms (first-party, 0/4); .NET MAUI (first-party, 4/4); Avalonia (third-party, 4/4) | ASP.NET Core (first-party, 3/3) |
| Visual Basic .NET | 0 / 0.6 → 30 | 1 / 1 → 50 | Windows Forms (first-party, 0/4); Avalonia (third-party, 4/4) | ASP.NET Core (first-party, 3/3) |
| Java | 3 / 3.6 → 96 | 0.5 / 1.7 → 68 | Swing (first-party, 4/4); AWT (first-party, 4/4); JavaFX (first-party, 4/4); SWT (third-party, 4/4) | JDK HttpServer (first-party, basic, 3/3); Spring Boot (third-party, 3/3); Quarkus (third-party, 3/3) |
| Kotlin | 3 / 3 → 90 | 1.5 / 2.1 → 77 | Swing (first-party, 4/4); AWT (first-party, 4/4); Compose Multiplatform (first-party, 4/4) | JDK HttpServer (first-party, basic, 3/3); Ktor (first-party, 3/3); Spring Boot (third-party, 3/3) |
| JavaScript | 0.2 / 0.8 → 40 | 0.5 / 1.7 → 68 | Win32 / AppKit / Xlib (FFI) (raw OS API / sockets, 4/4); Electron (third-party, 4/4) | node:http / Deno.serve / Bun.serve (first-party, basic, 3/3); Express (third-party, 3/3); Fastify (third-party, 3/3) |
| TypeScript | 0.2 / 0.8 → 40 | 0.5 / 1.7 → 68 | Win32 / AppKit / Xlib (FFI) (raw OS API / sockets, 4/4); Electron (third-party, 4/4) | node:http / Deno.serve / Bun.serve (first-party, basic, 3/3); Express (third-party, 3/3); Fastify (third-party, 3/3) |
| Common Lisp | 0.2 / 0.8 → 40 | 0.2 / 0.8 → 40 | Win32 / AppKit / Xlib (SB-ALIEN) (raw OS API / sockets, 4/4); McCLIM (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); Hunchentoot (third-party, 3/3) |
| Haskell | 0.2 / 0.8 → 40 | 0.2 / 0.8 → 40 | Win32 / AppKit / Xlib (OS API) (raw OS API / sockets, 4/4); GTK 4 (gi-gtk4) (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); Servant + Warp (third-party, 3/3) |
| Python | 1.2 / 1.8 → 70 | 0.5 / 2.3 → 80 | tkinter (first-party, 4/4); Win32 / AppKit / Xlib (ctypes) (raw OS API / sockets, 4/4); PySide6 (Qt) (third-party, 4/4) | http.server (first-party, basic, 3/3); FastAPI (third-party, 3/3); Django (third-party, 3/3); Flask (third-party, 3/3) |
| PHP | 0.2 / 0.2 → 10 **none** | 0.2 / 1.4 → 60 | Win32 / AppKit / Xlib (FFI) (raw OS API / sockets, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); Laravel (third-party, 3/3); Symfony (third-party, 3/3) |
| Perl | 0 / 0.6 → 30 | 0.2 / 1.4 → 60 | Prima (third-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); Mojolicious (third-party, 3/3); Dancer2 (third-party, 3/3) |
| Lua | 0 / 0 → 0 **none** | 0 / 0.6 → 30 |  | Pegasus (third-party, 3/3) |
| R | 1 / 1 → 50 | 0.2 / 0.8 → 40 | tcltk (first-party, 4/4) | HTTP on sockets (raw OS API / sockets, 3/3); plumber (third-party, 3/3) |

## Capabilities: what each language is practical for

Editorial levels from [config/capabilities.json](../config/capabilities.json): ●●● first-class (standard library or vendor SDK), ●●○ solid third-party ecosystem, ●○○ possible but awkward, ○○○ not practical. The capability score and gap cost assume a project that needs: **Desktop GUI, Web / API server, CLI tools** (change `needed` in the file, or use the page).

| Language | Desktop GUI | Web / API server | Web front end | Mobile apps | CLI tools | Systems / embedded | Data / ML | Scripting / glue | Games | Score | Gap cost |
|---|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|---:|---:|
| C# | ●●● | ●●● | ●●○ | ●●● | ●●● | ●●○ | ●●○ | ●●○ | ●●● | 99 | $1,400 |
| Python | ●●○ | ●●● | ●○○ | ●○○ | ●●● | ○○○ | ●●● | ●●● | ●○○ | 89 | $3,360 |
| Java | ●●● | ●●● | ●○○ | ●●● | ●●○ | ●○○ | ●●○ | ●○○ | ●●○ | 84 | $3,312 |
| Visual Basic .NET | ●●● | ●●○ | ○○○ | ○○○ | ●●○ | ○○○ | ●○○ | ●●○ | ●○○ | 79 | $4,200 |
| Go | ●○○ | ●●● | ●○○ | ●○○ | ●●● | ●●○ | ●○○ | ●●○ | ●○○ | 77 | $12,800 |
| Kotlin | ●●○ | ●●● | ●●○ | ●●● | ●●○ | ●○○ | ●○○ | ●○○ | ●○○ | 76 | $5,850 |
| JavaScript | ●●○ | ●●● | ●●● | ●●○ | ●●○ | ○○○ | ●○○ | ●●● | ●●○ | 76 | $6,240 |
| TypeScript | ●●○ | ●●● | ●●● | ●●○ | ●●○ | ○○○ | ●○○ | ●●● | ●●○ | 76 | $6,720 |
| Swift | ●●● | ●●○ | ●○○ | ●●● | ●●○ | ●●○ | ●○○ | ●○○ | ●●○ | 75 | $7,050 |
| C++ | ●●● | ●●○ | ●○○ | ●●○ | ●●● | ●●● | ●●○ | ●○○ | ●●● | 72 | $16,320 |
| Rust | ●●○ | ●●○ | ●●○ | ●○○ | ●●● | ●●● | ●○○ | ●○○ | ●●○ | 64 | $18,700 |
| Objective-C | ●●● | ●○○ | ○○○ | ●●○ | ●●○ | ●○○ | ○○○ | ○○○ | ●○○ | 64 | $11,620 |
| Perl | ●○○ | ●●○ | ○○○ | ○○○ | ●●● | ○○○ | ●○○ | ●●● | ○○○ | 61 | $15,860 |
| PHP | ○○○ | ●●● | ●○○ | ○○○ | ●○○ | ○○○ | ○○○ | ●○○ | ○○○ | 50 | $14,080 |
| C | ●●○ | ●○○ | ●○○ | ●○○ | ●●● | ●●● | ●○○ | ●○○ | ●●○ | 49 | $24,000 |
| Haskell | ●○○ | ●●○ | ●○○ | ○○○ | ●●○ | ○○○ | ●○○ | ●○○ | ○○○ | 43 | $26,350 |
| R | ●○○ | ●○○ | ●○○ | ○○○ | ●○○ | ○○○ | ●●● | ●●○ | ○○○ | 35 | $18,720 |
| Common Lisp | ●○○ | ●○○ | ●○○ | ○○○ | ●●○ | ○○○ | ●○○ | ●●○ | ○○○ | 34 | $28,960 |
| Lua | ●○○ | ●○○ | ○○○ | ●○○ | ●○○ | ●○○ | ○○○ | ●●○ | ●●● | 22 | $24,240 |
| Fortran | ○○○ | ○○○ | ○○○ | ○○○ | ●●○ | ●○○ | ●●● | ○○○ | ○○○ | 17 | $39,150 |
| x86-64 Assembly | ●○○ | ○○○ | ○○○ | ○○○ | ●○○ | ●●● | ○○○ | ○○○ | ●○○ | 13 | $43,560 |

Gap cost = Σ over needed areas (gap factor for the level × hours) + Σ over standard-library features (missing share × hours), at the language's hourly rate from `config/costs.json`. It is a rough price for working around a weakness: integrating and vetting third-party code, or bringing in a second language and team for that part of the product.

### Standard-library features

| Language | JSON | CSV | Regex | gzip/deflate | HTTP client | HTTP server | TLS | SQLite | Threads | Unicode text | Date/time | GUI toolkit |
|---|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| x86-64 Assembly | — | — | — | — | — | — | — | — | — | — | — | — |
| C | — | — | — | — | — | — | — | — | ½ | ½ | ½ | — |
| C++ | — | — | ✓ | — | — | — | — | — | ✓ | ½ | ✓ | — |
| Rust | — | — | ✓ <sup title="regex (Rust project, crates.io)">pkg</sup> | ✓ <sup title="flate2 (Rust project, crates.io)">pkg</sup> | — | ½ | — | — | ✓ | ✓ | — | — |
| Go | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | — | ✓ | ✓ | ✓ | — |
| Swift | ✓ | — | ✓ | ½ | ✓ | ✓ <sup title="SwiftNIO (Apple, Swift Package Manager)">pkg</sup> | ✓ | ½ | ✓ | ✓ | ✓ | ½ |
| Objective-C | ✓ | — | ✓ | ½ | ✓ | — | ✓ | ½ | ✓ | ✓ | ✓ | ½ |
| Fortran | — | — | — | — | — | — | — | — | ½ | — | ½ | — |
| C# | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ <sup title="Microsoft.Data.Sqlite (Microsoft, NuGet)">pkg</sup> | ✓ | ✓ | ✓ | ½ <sup title=".NET MAUI (Microsoft workload): Windows, macOS, iOS, Android">pkg</sup> |
| Visual Basic .NET | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ <sup title="Microsoft.Data.Sqlite (Microsoft, NuGet)">pkg</sup> | ✓ | ✓ | ✓ | ½ |
| Java | — | — | ✓ | ✓ | ✓ | ✓ | ✓ | — | ✓ | ✓ | ✓ | ✓ |
| Kotlin | ✓ <sup title="kotlinx.serialization (JetBrains)">pkg</sup> | — | ✓ | ✓ | ✓ | ✓ | ✓ | — | ✓ | ✓ | ✓ | ✓ |
| JavaScript | ✓ | ½ <sup title="@std/csv (Deno team, JSR): Deno only">pkg</sup> | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ½ | — |
| TypeScript | ✓ | ½ <sup title="@std/csv (Deno team, JSR): Deno only">pkg</sup> | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ½ | — |
| Common Lisp | — | — | — | — | — | ½ | — | — | ✓ | ✓ | ½ | — |
| Haskell | — | — | — | — | — | — | — | — | ✓ | ✓ | ✓ | — |
| Python | ✓ | ✓ | ✓ | ✓ | ✓ | ½ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| PHP | ✓ | ✓ | ✓ | ✓ | ✓ | ½ | ✓ | ✓ | — | ½ | ✓ | — |
| Perl | ✓ | — | ✓ | ✓ | ✓ | ½ | ½ | — | ½ | ✓ | ½ | — |
| Lua | — | — | ½ | — | — | — | — | — | — | ½ | ½ | — |
| R | — | ✓ | ✓ | ✓ | ½ | ½ | ½ | — | ½ | ✓ | ✓ | ✓ |

✓ first-party on every OS, ½ partial or some OSes/runtimes only, — needs third-party code. **pkg** = provided by a first-party package: one published by the organization that develops the language (Microsoft, JetBrains, the Rust project, Apple, the Deno team), installed separately:

- Rust: Regex: regex (Rust project, crates.io); gzip/deflate: flate2 (Rust project, crates.io)
- Swift: HTTP server: SwiftNIO (Apple, Swift Package Manager)
- C#: SQLite: Microsoft.Data.Sqlite (Microsoft, NuGet); GUI toolkit: .NET MAUI (Microsoft workload): Windows, macOS, iOS, Android
- Visual Basic .NET: SQLite: Microsoft.Data.Sqlite (Microsoft, NuGet)
- Kotlin: JSON: kotlinx.serialization (JetBrains)
- JavaScript: CSV: @std/csv (Deno team, JSR): Deno only
- TypeScript: CSV: @std/csv (Deno team, JSR): Deno only

## Ecosystem: developers, documentation and training material

From [config/ecosystem.json](../config/ecosystem.json) (as of 2026-12). Estimated developers = Stack Overflow survey share × 48.4 M developers worldwide (SlashData): a rough order of magnitude, since survey respondents lean towards web development. Questions and repositories also stand in for how much training data an AI model has seen for the language.

| Language | Used (SO 2026) | Est. developers | Admired | TIOBE | SO questions | GitHub repos (≥10★) | Docs / learning / tooling | Ecosystem score |
|---|---:|---:|---:|---:|---:|---:|:---:|---:|
| Python | 58.0% | 28.1 M | 51% | #1 (22.49%) | 2,204,378 | 595,984 | 5/5/5 | 96 |
| Java | 27.6% | 13.4 M | 39% | #3 (9.39%) | 1,914,170 | 154,125 | 5/5/5 | 85 |
| JavaScript | 62.0% | 30.0 M | 42% | #6 (2.72%) | 2,521,469 | 357,205 | 5/5/5 | 85 |
| C# | 27.1% | 13.1 M | 50% | #5 (2.99%) | 1,621,661 | 99,971 | 5/5/5 | 82 |
| C++ | 24.3% | 11.8 M | 46% | #4 (8.04%) | 814,035 | 154,745 | 4/5/4 | 81 |
| Rust | 18.0% | 8.7 M | 67% | #9 (1.69%) | 43,986 | 75,480 | 5/5/5 | 79 |
| C | 21.8% | 10.6 M | 46% | #2 (12.13%) | 407,999 | 110,952 | 3/5/3 | 78 |
| TypeScript | 43.8% | 21.2 M | 53% | #42 (0.23%) | 234,084 | 200,552 | 5/5/5 | 78 |
| Go | 16.5% | 8.0 M | 50% | #13 (1.40%) | 74,448 | 100,232 | 5/4/5 | 73 |
| PHP | 17.7% | 8.6 M | 36% | #10 (1.65%) | 1,460,648 | 81,261 | 4/5/4 | 72 |
| R | 4.5% | 2.2 M | 41% | #7 (2.08%) | 510,360 | 19,556 | 4/5/4 | 67 |
| Swift | 5.9% | 2.9 M | 49% | #16 (0.97%) | 336,086 | 41,479 | 4/4/4 | 66 |
| Kotlin | 10.8% | 5.2 M | 43% | #35 (0.35%) | 97,578 | 37,166 | 4/4/5 | 65 |
| Lua | 9.4% | 4.5 M | 41% | #23 (0.68%) | 22,931 | 23,320 | 4/3/2 | 57 |
| Visual Basic .NET | 4.0% | 1.9 M | 26% | #11 (1.57%) | 139,862 | 1,218 | 4/3/4 | 54 |
| Perl | 3.8% | 1.8 M | 31% | #15 (1.14%) | 68,290 | 6,263 | 4/3/3 | 54 |
| Haskell | 2.3% | 1.1 M | 48% | #41 (0.24%) | 51,841 | 7,675 | 4/3/3 | 54 |
| x86-64 Assembly | 7.2% | 3.5 M | 48% | #19 (0.89%) | 45,069 | 5,882 | 2/2/2 | 52 |
| Common Lisp | 2.6% | 1.3 M | 55% | #34 (0.36%) | 13,489 | 2,535 | 3/3/3 | 52 |
| Objective-C | 2.5% | 1.2 M | 21% | #29 (0.55%) | 291,669 | 29,684 | 3/2/3 | 49 |
| Fortran | 1.7% | 0.8 M | 33% | #17 (0.95%) | 13,196 | 2,448 | 2/2/2 | 43 |

Score = weighted mean of popularity (log-scaled survey share and TIOBE rating), knowledge base (log-scaled Stack Overflow questions and GitHub repositories), documentation (editorial 1–5 ratings for official docs, learning material and tooling) and sentiment ("admired" share). Sources: [Stack Overflow Developer Survey 2026 (used / admired, n = 14,099)](https://survey.stackoverflow.co/2026/technology/data/languages), [TIOBE Index, December 2026](https://www.tiobe.com/tiobe-index/), [SlashData developer population (48.4 M, Q3 2025)](https://www.slashdata.co/), [Stack Exchange API: tag question counts, 2026-12-10](https://api.stackexchange.com/docs/info-by-tags), [GitHub search: repositories with ≥10 stars by primary language, 2026-12-10](https://docs.github.com/en/rest/search/search).

## Toolchains on `linux-wsl2-x86-64-intel-core-i9-14900kf`

| Language | Variant | Version |
|---|---|---|
| x86-64 Assembly | NASM elf64 + gcc link | NASM version 2.16.01 |
| C | GCC -O2 | gcc (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| C | Clang -O2 | clang version 21.0.0 (https://github.com/swiftlang/llvm-project.git fb5f84d903a3b4e7aea15cd5666598a46f56c833) |
| C | GTK 4 (system package), -O2 | 4.14.5 |
| C | libcurl (libcurl4-openssl-dev), GCC -O2 | gcc (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| C | GNU libmicrohttpd 1.0.11, -O2 | gcc (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| C | cJSON 1.7.19 (last release over a year ago) + PCRE2 10.49, -O2 | gcc (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| C | libvips (system package), -O2 | 8.15.1 |
| C++ | g++ -O2 | g++ (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| C++ | clang++ -O2 | clang version 21.0.0 (https://github.com/swiftlang/llvm-project.git fb5f84d903a3b4e7aea15cd5666598a46f56c833) |
| C++ | nlohmann/json 3.12.0 (last release over a year ago) + csv-parser 5.9.1, -O2 | g++ (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| C++ | cpp-httplib 0.70.0, -O2 | g++ (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| C++ | cpp-httplib 0.70.0 (client), -O2 | g++ (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| C++ | Qt 6.12.1 Widgets, g++ -O2 | 6.12.1 |
| C++ | OpenCV 5.1.0, -O2 | g++ (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| C++ | Drogon 1.9.14, -O2 | g++ (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| C++ | wxWidgets 3.3.4 (wxGTK 3, static), g++ -O2 | 3.3.4 |
| Rust | rustc -C opt-level=3 (= cargo --release) | rustc 1.100.1 (20ddd0171 2026-11-25) |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | rustc 1.100.1 (20ddd0171 2026-11-25) |
| Rust | serde_json 1.0.157 + csv 1.4.0 (last release over a year ago) + regex 1.13.2 + rust_decimal 1.43.0, cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | axum 0.8.9 + tokio 1.54.1 (multi-threaded runtime), cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | image-rs 0.25.10 (image crate, pnm codec only), cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | regex 1.13.2 (Rust project), cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | actix-web 4.22.0 (one single-threaded tokio runtime per worker), cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | iced 0.14.0 (winit + wgpu), cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Go | Go (gc) go build | go version go1.27.5 linux/amd64 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | go version go1.27.5 linux/amd64 |
| Go | Gin 1.12 (net/http server underneath), go build | go version go1.27.5 linux/amd64 |
| Go | shopspring/decimal 1.6 (exact decimal money), go build | go version go1.27.5 linux/amd64 |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | go version go1.27.5 linux/amd64 |
| Go | Echo 5.4 (net/http server underneath), go build | go version go1.27.5 linux/amd64 |
| Swift | swiftc -O | Swift version 6.4.3 (swift-6.4.3-RELEASE) |
| Swift | swiftc -O -static-stdlib | Swift version 6.4.3 (swift-6.4.3-RELEASE) |
| Swift | Vapor 4.122.4 (SwiftNIO), swift build -c release | Swift version 6.4.3 (swift-6.4.3-RELEASE) |
| Swift | Hummingbird 2.29.0 (SwiftNIO), swift build -c release | Swift version 6.4.3 (swift-6.4.3-RELEASE) |
| Objective-C | clang -O2 + GNUstep Base | clang version 21.0.0 (https://github.com/swiftlang/llvm-project.git fb5f84d903a3b4e7aea15cd5666598a46f56c833) |
| Fortran | GNU Fortran -O2 | GNU Fortran (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| Fortran | json-fortran 9.3.1 + csv-fortran 4.0.1 (fpm 0.14.0), GNU Fortran -O2 | GNU Fortran (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0 |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 4.14.5 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 11.0.101 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 11.0.101 |
| C# | CsvHelper 34.1, .NET 11 (CoreCLR JIT) | 11.0.101 |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | 11.0.101 |
| C# | Magick.NET-Q8 15.1, .NET 11 (CoreCLR JIT) | 11.0.101 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 11.0.101 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 11.0.101 |
| Visual Basic .NET | CsvHelper 34.1, .NET 11 (CoreCLR JIT) | 11.0.101 |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | 11.0.101 |
| Visual Basic .NET | Magick.NET-Q8 15.1, .NET 11 (CoreCLR JIT) | 11.0.101 |
| Java | OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 |
| Java | AWT, OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 |
| Java | Jackson 2.23 + Commons CSV 1.14 (⚠ last release over a year ago), OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 |
| Java | OkHttp 5.5, Swing, OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 |
| Java | Spring Boot 4.2 (Spring MVC, embedded Tomcat 11), OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 |
| Java | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 |
| Java | Quarkus 4.0 (Quarkus REST on Vert.x), Java (HotSpot) | openjdk version "25.0.5.1" 2026-11-17 |
| Java | SWT 3.136 (Eclipse), OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 |
| Kotlin | Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-1-24.04.1-Ubuntu) |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-1-24.04.1-Ubuntu) |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-1-24.04.1-Ubuntu) |
| Kotlin | OkHttp 5.5, Swing, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-1-24.04.1-Ubuntu) |
| Kotlin | Spring Boot 4.2 (Spring MVC, embedded Tomcat 11), Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-1-24.04.1-Ubuntu) |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-1-24.04.1-Ubuntu) |
| Kotlin | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-1-24.04.1-Ubuntu) |
| Kotlin | kotlin-csv 2.1, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-1-24.04.1-Ubuntu) |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-1-24.04.1-Ubuntu) |
| JavaScript | Node.js | v26.3.1 |
| JavaScript | Deno | deno 2.9.9 (stable, release, x86_64-unknown-linux-gnu) |
| JavaScript | Bun | 1.4.5 |
| JavaScript | Express 5.3.0, Node.js | v26.3.1 |
| JavaScript | Express 5.3.0, Deno | deno 2.9.9 (stable, release, x86_64-unknown-linux-gnu) |
| JavaScript | Express 5.3.0, Bun | 1.4.5 |
| JavaScript | csv-parse 7.0.3, Node.js | v26.3.1 |
| JavaScript | csv-parse 7.0.3, Deno | deno 2.9.9 (stable, release, x86_64-unknown-linux-gnu) |
| JavaScript | csv-parse 7.0.3, Bun | 1.4.5 |
| JavaScript | axios 1.22.0, Node.js | v26.3.1 |
| JavaScript | axios 1.22.0, Deno | deno 2.9.9 (stable, release, x86_64-unknown-linux-gnu) |
| JavaScript | axios 1.22.0, Bun | 1.4.5 |
| JavaScript | Electron 45.7.0, Node.js | Electron 45.7.0 (pinned in package-lock.json), installed with Node.js v26.3.1 |
| JavaScript | sharp 0.35.6, Node.js | v26.3.1 |
| JavaScript | sharp 0.35.6, Deno | deno 2.9.9 (stable, release, x86_64-unknown-linux-gnu) |
| JavaScript | sharp 0.35.6, Bun | 1.4.5 |
| JavaScript | Fastify 5.12.9, Node.js | v26.3.1 |
| JavaScript | Fastify 5.12.9, Deno | deno 2.9.9 (stable, release, x86_64-unknown-linux-gnu) |
| JavaScript | Fastify 5.12.9, Bun | 1.4.5 |
| TypeScript | Node.js (type stripping) | v26.3.1 |
| TypeScript | Deno | deno 2.9.9 (stable, release, x86_64-unknown-linux-gnu) |
| TypeScript | Bun | 1.4.5 |
| TypeScript | Express 5.3.0, Node.js | v26.3.1 |
| TypeScript | Express 5.3.0, Deno | deno 2.9.9 (stable, release, x86_64-unknown-linux-gnu) |
| TypeScript | Express 5.3.0, Bun | 1.4.5 |
| TypeScript | csv-parse 7.0.3, Node.js | v26.3.1 |
| TypeScript | csv-parse 7.0.3, Deno | deno 2.9.9 (stable, release, x86_64-unknown-linux-gnu) |
| TypeScript | csv-parse 7.0.3, Bun | 1.4.5 |
| TypeScript | axios 1.22.0, Node.js | v26.3.1 |
| TypeScript | axios 1.22.0, Deno | deno 2.9.9 (stable, release, x86_64-unknown-linux-gnu) |
| TypeScript | axios 1.22.0, Bun | 1.4.5 |
| TypeScript | Electron 45.7.0, Node.js | Electron 45.7.0 (pinned in package-lock.json), installed with Node.js v26.3.1 |
| TypeScript | sharp 0.35.6, Node.js | v26.3.1 |
| TypeScript | sharp 0.35.6, Deno | deno 2.9.9 (stable, release, x86_64-unknown-linux-gnu) |
| TypeScript | sharp 0.35.6, Bun | 1.4.5 |
| TypeScript | Fastify 5.12.9, Node.js | v26.3.1 |
| TypeScript | Fastify 5.12.9, Deno | deno 2.9.9 (stable, release, x86_64-unknown-linux-gnu) |
| TypeScript | Fastify 5.12.9, Bun | 1.4.5 |
| Common Lisp | SBCL --script | SBCL 2.2.9.debian |
| Common Lisp | SBCL executable image | SBCL 2.2.9.debian |
| Common Lisp | yason + cl-csv + cl-ppcre 2.1.2 ⚠ (Quicklisp 2026-11-29), SBCL image | SBCL 2.2.9.debian |
| Common Lisp | Hunchentoot 1.3.1 ⚠ (Quicklisp 2026-11-29), SBCL image | SBCL 2.2.9.debian |
| Common Lisp | Dexador (Quicklisp 2026-11-29) + SB-ALIEN GUI, SBCL image | SBCL 2.2.9.debian |
| Common Lisp | McCLIM (Quicklisp 2026-11-29, CLX backend), SBCL image | SBCL 2.2.9.debian |
| Common Lisp | opticl 20220220-git ⚠ (Quicklisp 2026-11-29), SBCL image | SBCL 2.2.9.debian |
| Haskell | GHC -O2 | The Glorious Glasgow Haskell Compilation System, version 9.4.7 |
| Haskell | aeson 2.3.3.0 + cassava 0.5.4.1 (last release over a year ago) + regex-tdfa 1.3.2.7, GHC -O2 (cabal) | The Glorious Glasgow Haskell Compilation System, version 9.4.7 |
| Haskell | servant-server 0.20.3.0 + Warp 3.4.22 + lucid 2.11 (threaded RTS, -N), GHC -O2 (cabal) | The Glorious Glasgow Haskell Compilation System, version 9.4.7 |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | The Glorious Glasgow Haskell Compilation System, version 9.4.7 |
| Python | CPython | Python 3.12.3 |
| Python | CPython + ctypes (OS GUI API) | Python 3.12.3 |
| Python | FastAPI 0.167 + uvicorn 0.56 (h11, asyncio), CPython | Python 3.12.3 |
| Python | requests 2.34 (HTTP client) + tkinter, CPython | Python 3.12.3 |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | Python 3.12.3 |
| Python | pandas 3.1 (+ NumPy 2.5), CPython | Python 3.12.3 |
| Python | Pillow 13.0, CPython | Python 3.12.3 |
| Python | Flask 3.1 on waitress 3.0 (WSGI, 4 threads), CPython | Python 3.12.3 |
| Python | Django 6.1 on waitress 3.0 (WSGI, 4 threads), CPython | Python 3.12.3 |
| PHP | PHP (Zend VM, no JIT) | PHP 8.3.6 (cli) (built: Nov 18 2026 23:42:07) (NTS) |
| PHP | PHP + OPcache tracing JIT | PHP 8.3.6 (cli) (built: Nov 18 2026 23:42:07) (NTS) |
| PHP | Laravel 13.46.0 (php -S, OPcache, no JIT), PHP | PHP 8.3.6 (cli) (built: Nov 18 2026 23:42:07) (NTS) |
| PHP | Guzzle 8.7.0, PHP (Zend VM, no JIT) | PHP 8.3.6 (cli) (built: Nov 18 2026 23:42:07) (NTS) |
| PHP | league/csv 9.31.1, PHP (Zend VM, no JIT) | PHP 8.3.6 (cli) (built: Nov 18 2026 23:42:07) (NTS) |
| PHP | Imagick 3.8.1 ⚠ (Ubuntu: 3.7.0), PHP (Zend VM, no JIT) | PHP 8.3.6 (cli) (built: Nov 18 2026 23:42:07) (NTS) |
| PHP | Symfony 7.4.26 (php -S, OPcache, no JIT), PHP | PHP 8.3.6 (cli) (built: Nov 18 2026 23:42:07) (NTS) |
| Perl | perl | perl v5.38.2 (linux) |
| Perl | Text::CSV_XS 1.65 (CPAN), perl | perl v5.38.2, Text::CSV_XS 1.65 |
| Perl | Mojolicious 9.55 (CPAN), perl | perl v5.38.2, Mojolicious 9.55 |
| Perl | Prima 1.78 (CPAN), perl | perl v5.38.2, Prima 1.78 |
| Perl | libwww-perl 6.83 (LWP::UserAgent) + Prima 1.78 (CPAN), perl | perl v5.38.2, libwww-perl 6.83, Prima 1.78 |
| Perl | Imager 1.041 (CPAN), perl | perl v5.38.2, Imager 1.041 |
| Perl | Dancer2 2.3.0 (CPAN, HTTP::Server::PSGI), perl | perl v5.38.2, Dancer2 2.3.0, Plack 1.0057 |
| Lua | Lua (PUC-Rio) | Lua 5.4.6  Copyright (C) 1994-2023 Lua.org, PUC-Rio |
| Lua | lua-cjson 2.1.0.10 + lrexlib-pcre2 2.9.4 + ftcsv 1.5.0 (last release over a year ago) (LuaRocks), Lua (PUC-Rio) | Lua 5.4, lua-cjson 2.1.0.10, ftcsv 1.5.0, PCRE2 10.42 2022-12-11 |
| Lua | Pegasus 1.1.0 (LuaRocks), Lua (PUC-Rio) | Lua 5.4, Pegasus 1.1.0, LuaSocket 3.0.0 |
| R | Rscript | Rscript (R) version 4.6.2 (2026-10-29) |
| R | jsonlite 2.0.0 ⚠ + readr 2.2.0 + dplyr 1.2.1 (CRAN), Rscript | R version 4.6.2 (2026-10-29), jsonlite 2.0.0, readr 2.2.0, dplyr 1.2.1 |
| R | plumber 1.3.3 (CRAN), Rscript | R version 4.6.2 (2026-10-29), plumber 1.3.3, httpuv 1.6.17 |
| R | httr2 1.3.0 (CRAN) + tcltk, Rscript | R version 4.6.2 (2026-10-29), httr2 1.3.0, curl 8.2.0 (libcurl 8.5.0) |
| R | magick 2.9.1 (CRAN, ImageMagick) + tcltk, Rscript | R version 4.6.2 (2026-10-29), magick 2.9.1 (ImageMagick 6.9.12.98) |

## Toolchains on `windows-x86-64-intel-core-i9-14900kf`

| Language | Variant | Version |
|---|---|---|
| x86-64 Assembly | NASM win64 + gcc link | NASM version 3.01 compiled on Oct 17 2026 |
| C | GCC -O2 (MinGW-w64, static) | gcc.exe (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| C | MSVC /O2 | Microsoft (R) C/C++ Optimizing Compiler Version 19.44.35230 for x64 |
| C | Clang -O2 (MSVC target) | clang version 23.1.7 (https://github.com/llvm/llvm-project 6532c21545b74e8dbc62183785d397da73e2442e) |
| C | GTK 4 (MSYS2 UCRT64), GCC -O2 (MinGW-w64) | 4.24.2 |
| C | libcurl 8.24.0 (curl-for-win DLL), GCC -O2 (MinGW-w64) | gcc.exe (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| C | GNU libmicrohttpd 1.0.11, GCC -O2 (MinGW-w64) | gcc.exe (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| C | cJSON 1.7.19 (last release over a year ago) + PCRE2 10.49, GCC -O2 (MinGW-w64, static) | gcc.exe (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| C | libvips 8.19.0, GCC -O2 (MinGW-w64) | gcc.exe (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| C++ | g++ -O2 (MinGW-w64, static) | g++.exe (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| C++ | MSVC /O2 | Microsoft (R) C/C++ Optimizing Compiler Version 19.44.35230 for x64 |
| C++ | MFC, MSVC /O2 (static) | Microsoft (R) C/C++ Optimizing Compiler Version 19.44.35230 for x64 |
| C++ | clang++ -O2 (MSVC target) | clang version 23.1.7 (https://github.com/llvm/llvm-project 6532c21545b74e8dbc62183785d397da73e2442e) |
| C++ | nlohmann/json 3.12.0 (last release over a year ago) + csv-parser 5.9.1, g++ -O2 (MinGW-w64, static) | g++.exe (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| C++ | cpp-httplib 0.70.0, g++ -O2 (MinGW-w64, static) | g++.exe (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| C++ | cpp-httplib 0.70.0 (client), g++ -O2 (MinGW-w64, static) | g++.exe (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| C++ | Qt 6.12.1 Widgets, MSVC /O2 | 6.12.1 |
| C++ | OpenCV 5.1.0, g++ -O2 (MinGW-w64, static) | g++.exe (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| C++ | Drogon 1.9.14, g++ -O2 (MinGW-w64, static) | g++.exe (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| C++ | wxWidgets 3.3.4 (wxMSW), MSVC /O2 | #define wxVERSION_STRING   wxT("wxWidgets 3.3.4") |
| Rust | rustc -C opt-level=3 (= cargo --release) | rustc 1.95.0 (59807616e 2026-04-14) |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | rustc 1.95.0 (59807616e 2026-04-14) |
| Rust | serde_json 1.0.157 + csv 1.4.0 (last release over a year ago) + regex 1.13.2 + rust_decimal 1.43.0, cargo --release | cargo 1.95.0 (f2d3ce0bd 2026-03-21) |
| Rust | axum 0.8.9 + tokio 1.54.1 (multi-threaded runtime), cargo --release | cargo 1.95.0 (f2d3ce0bd 2026-03-21) |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | cargo 1.95.0 (f2d3ce0bd 2026-03-21) |
| Rust | reqwest 0.13.5 (blocking, no TLS) for customer A + the std row's Win32/AppKit GUI, cargo --release | cargo 1.95.0 (f2d3ce0bd 2026-03-21) |
| Rust | image-rs 0.25.10 (image crate, pnm codec only), cargo --release | cargo 1.95.0 (f2d3ce0bd 2026-03-21) |
| Rust | regex 1.13.2 (Rust project), cargo --release | cargo 1.95.0 (f2d3ce0bd 2026-03-21) |
| Rust | actix-web 4.22.0 (one single-threaded tokio runtime per worker), cargo --release | cargo 1.95.0 (f2d3ce0bd 2026-03-21) |
| Rust | iced 0.14.0 (winit + wgpu), cargo --release | cargo 1.95.0 (f2d3ce0bd 2026-03-21) |
| Go | Go (gc) go build | go version go1.27.5 windows/amd64 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | go version go1.27.5 windows/amd64 |
| Go | Gin 1.12 (net/http server underneath), go build | go version go1.27.5 windows/amd64 |
| Go | shopspring/decimal 1.6 (exact decimal money), go build | go version go1.27.5 windows/amd64 |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | go version go1.27.5 windows/amd64 |
| Go | Echo 5.4 (net/http server underneath), go build | go version go1.27.5 windows/amd64 |
| Swift | swiftc -O | Swift version 6.4.3 (swift-6.4.3-RELEASE) |
| Swift | swiftc -O -static-stdlib | Swift version 6.4.3 (swift-6.4.3-RELEASE) |
| Fortran | GNU Fortran -O2 | GNU Fortran (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| Fortran | json-fortran 9.3.1 + csv-fortran 4.0.1 (fpm 0.14.0), GNU Fortran -O2 | GNU Fortran (MinGW-W64 x86_64-ucrt-posix-seh, built by Brecht Sanders, r3) 16.2.0 |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (MSYS2 UCRT64), GNU Fortran -O2 | 4.24.2 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 11.0.100 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 11.0.100 |
| C# | WPF, .NET 11 (CoreCLR JIT) | 11.0.100 |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) | 11.0.100 |
| C# | CsvHelper 34.1, .NET 11 (CoreCLR JIT) | 11.0.100 |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | 11.0.100 |
| C# | Magick.NET-Q8 15.1, .NET 11 (CoreCLR JIT) | 11.0.100 |
| C# | .NET MAUI 11 (WinUI 3, unpackaged), .NET 11 (CoreCLR JIT) | 11.0.100 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 11.0.100 |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | 11.0.100 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 11.0.100 |
| Visual Basic .NET | CsvHelper 34.1, .NET 11 (CoreCLR JIT) | 11.0.100 |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | 11.0.100 |
| Visual Basic .NET | Magick.NET-Q8 15.1, .NET 11 (CoreCLR JIT) | 11.0.100 |
| Java | OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 LTS |
| Java | AWT, OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 LTS |
| Java | Jackson 2.23 + Commons CSV 1.14 (⚠ last release over a year ago), OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 LTS |
| Java | OkHttp 5.5, Swing, OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 LTS |
| Java | Spring Boot 4.2 (Spring MVC, embedded Tomcat 11), OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 LTS |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 LTS |
| Java | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 LTS |
| Java | Quarkus 4.0 (Quarkus REST on Vert.x), Java (HotSpot) | openjdk version "25.0.5.1" 2026-11-17 LTS |
| Java | SWT 3.136 (Eclipse), OpenJDK HotSpot | openjdk version "25.0.5.1" 2026-11-17 LTS |
| Kotlin | Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-LTS) |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-LTS) |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-LTS) |
| Kotlin | OkHttp 5.5, Swing, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-LTS) |
| Kotlin | Spring Boot 4.2 (Spring MVC, embedded Tomcat 11), Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-LTS) |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-LTS) |
| Kotlin | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-LTS) |
| Kotlin | kotlin-csv 2.1, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-LTS) |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 25.0.5.1+2-LTS) |
| JavaScript | Node.js | v26.3.1 |
| JavaScript | Deno | deno 2.9.8 (stable, release, x86_64-pc-windows-msvc) |
| JavaScript | Bun | 1.4.5 |
| JavaScript | Express 5.3.0, Node.js | v26.3.1 |
| JavaScript | Express 5.3.0, Deno | deno 2.9.8 (stable, release, x86_64-pc-windows-msvc) |
| JavaScript | Express 5.3.0, Bun | 1.4.5 |
| JavaScript | csv-parse 7.0.3, Node.js | v26.3.1 |
| JavaScript | csv-parse 7.0.3, Deno | deno 2.9.8 (stable, release, x86_64-pc-windows-msvc) |
| JavaScript | csv-parse 7.0.3, Bun | 1.4.5 |
| JavaScript | axios 1.22.0, Node.js | v26.3.1 |
| JavaScript | axios 1.22.0, Deno | deno 2.9.8 (stable, release, x86_64-pc-windows-msvc) |
| JavaScript | axios 1.22.0, Bun | 1.4.5 |
| JavaScript | Electron 45.7.0, Node.js | Electron 45.7.0 (pinned in package-lock.json), installed with Node.js v26.3.1 |
| JavaScript | sharp 0.35.6, Node.js | v26.3.1 |
| JavaScript | sharp 0.35.6, Deno | deno 2.9.8 (stable, release, x86_64-pc-windows-msvc) |
| JavaScript | sharp 0.35.6, Bun | 1.4.5 |
| JavaScript | Fastify 5.12.9, Node.js | v26.3.1 |
| JavaScript | Fastify 5.12.9, Deno | deno 2.9.8 (stable, release, x86_64-pc-windows-msvc) |
| JavaScript | Fastify 5.12.9, Bun | 1.4.5 |
| TypeScript | Node.js (type stripping) | v26.3.1 |
| TypeScript | Deno | deno 2.9.8 (stable, release, x86_64-pc-windows-msvc) |
| TypeScript | Bun | 1.4.5 |
| TypeScript | Express 5.3.0, Node.js | v26.3.1 |
| TypeScript | Express 5.3.0, Deno | deno 2.9.8 (stable, release, x86_64-pc-windows-msvc) |
| TypeScript | Express 5.3.0, Bun | 1.4.5 |
| TypeScript | csv-parse 7.0.3, Node.js | v26.3.1 |
| TypeScript | csv-parse 7.0.3, Deno | deno 2.9.8 (stable, release, x86_64-pc-windows-msvc) |
| TypeScript | csv-parse 7.0.3, Bun | 1.4.5 |
| TypeScript | axios 1.22.0, Node.js | v26.3.1 |
| TypeScript | axios 1.22.0, Deno | deno 2.9.8 (stable, release, x86_64-pc-windows-msvc) |
| TypeScript | axios 1.22.0, Bun | 1.4.5 |
| TypeScript | Electron 45.7.0, Node.js | Electron 45.7.0 (pinned in package-lock.json), installed with Node.js v26.3.1 |
| TypeScript | sharp 0.35.6, Node.js | v26.3.1 |
| TypeScript | sharp 0.35.6, Deno | deno 2.9.8 (stable, release, x86_64-pc-windows-msvc) |
| TypeScript | sharp 0.35.6, Bun | 1.4.5 |
| TypeScript | Fastify 5.12.9, Node.js | v26.3.1 |
| TypeScript | Fastify 5.12.9, Deno | deno 2.9.8 (stable, release, x86_64-pc-windows-msvc) |
| TypeScript | Fastify 5.12.9, Bun | 1.4.5 |
| Common Lisp | SBCL --script | SBCL 2.6.11 |
| Common Lisp | SBCL executable image | SBCL 2.6.11 |
| Common Lisp | yason + cl-csv + cl-ppcre 2.1.2 ⚠ (Quicklisp 2026-11-29), SBCL image | SBCL 2.6.11 |
| Common Lisp | Hunchentoot 1.3.1 ⚠ (Quicklisp 2026-11-29), SBCL image | SBCL 2.6.11 |
| Common Lisp | Dexador (Quicklisp 2026-11-29) + SB-ALIEN GUI, SBCL image | SBCL 2.6.11 |
| Common Lisp | opticl 20220220-git ⚠ (Quicklisp 2026-11-29), SBCL image | SBCL 2.6.11 |
| Haskell | GHC -O2 | The Glorious Glasgow Haskell Compilation System, version 9.10.3 |
| Haskell | aeson 2.3.3.0 + cassava 0.5.4.1 (last release over a year ago) + regex-tdfa 1.3.2.7, GHC -O2 (cabal) | The Glorious Glasgow Haskell Compilation System, version 9.10.3 |
| Haskell | servant-server 0.20.3.0 + Warp 3.4.22 + lucid 2.11 (threaded RTS, -N), GHC -O2 (cabal) | The Glorious Glasgow Haskell Compilation System, version 9.10.3 |
| Haskell | http-client 0.7.19 (last release over a year ago), GHC -O2 (cabal) | The Glorious Glasgow Haskell Compilation System, version 9.10.3 |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | The Glorious Glasgow Haskell Compilation System, version 9.10.3 |
| Python | CPython | Python 3.14.6 |
| Python | CPython + ctypes (OS GUI API) | Python 3.14.6 |
| Python | FastAPI 0.167 + uvicorn 0.56 (h11, asyncio), CPython | Python 3.14.6 |
| Python | requests 2.34 (HTTP client) + tkinter, CPython | Python 3.14.6 |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | Python 3.14.6 |
| Python | pandas 3.1 (+ NumPy 2.5), CPython | Python 3.14.6 |
| Python | Pillow 13.0, CPython | Python 3.14.6 |
| Python | Flask 3.1 on waitress 3.0 (WSGI, 4 threads), CPython | Python 3.14.6 |
| Python | Django 6.1 on waitress 3.0 (WSGI, 4 threads), CPython | Python 3.14.6 |
| PHP | PHP (Zend VM, no JIT) | PHP 8.4.6 (cli) (built: Apr  9 2025 09:45:15) (ZTS Visual C++ 2022 x64) |
| PHP | PHP + OPcache tracing JIT | PHP 8.4.6 (cli) (built: Apr  9 2025 09:45:15) (ZTS Visual C++ 2022 x64) |
| PHP | Laravel 13.46.0 (php -S, OPcache, no JIT), PHP | PHP 8.4.6 (cli) (built: Apr  9 2025 09:45:15) (ZTS Visual C++ 2022 x64) |
| PHP | Guzzle 8.7.0, PHP (Zend VM, no JIT) | PHP 8.4.6 (cli) (built: Apr  9 2025 09:45:15) (ZTS Visual C++ 2022 x64) |
| PHP | league/csv 9.31.1, PHP (Zend VM, no JIT) | PHP 8.4.6 (cli) (built: Apr  9 2025 09:45:15) (ZTS Visual C++ 2022 x64) |
| PHP | Imagick 3.8.1 ⚠ (Ubuntu: 3.7.0), PHP (Zend VM, no JIT) | PHP 8.4.6 (cli) (built: Apr  9 2025 09:45:15) (ZTS Visual C++ 2022 x64) |
| PHP | Symfony 7.4.26 (php -S, OPcache, no JIT), PHP | PHP 8.4.6 (cli) (built: Apr  9 2025 09:45:15) (ZTS Visual C++ 2022 x64) |
| Perl | perl | perl v5.42.3 (MSWin32) |
| Perl | Text::CSV_XS 1.65 (CPAN), perl | perl v5.42.3, Text::CSV_XS 1.65 |
| Perl | Mojolicious 9.55 (CPAN), perl | perl v5.42.3, Mojolicious 9.55 |
| Perl | Prima 1.78 (CPAN), perl | perl v5.42.3, Prima 1.78 |
| Perl | libwww-perl 6.83 (LWP::UserAgent) + Prima 1.78 (CPAN), perl | perl v5.42.3, libwww-perl 6.83, Prima 1.78 |
| Perl | Imager 1.041 (CPAN), perl | perl v5.42.3, Imager 1.041 |
| Perl | Dancer2 2.3.0 (CPAN, HTTP::Server::PSGI), perl | perl v5.42.3, Dancer2 2.3.0, Plack 1.0057 |
| Lua | Lua (PUC-Rio) | Lua 5.5.0  Copyright (C) 1994-2025 Lua.org, PUC-Rio |
| Lua | lua-cjson 2.1.0.10 + lrexlib-pcre2 2.9.4 + ftcsv 1.5.0 (last release over a year ago) (LuaRocks), Lua (PUC-Rio) | Lua 5.5, lua-cjson 2.1.0.10, ftcsv 1.5.0, PCRE2 10.49 2026-09-28 |
| Lua | Pegasus 1.1.0 (LuaRocks), Lua (PUC-Rio) | Lua 5.5, Pegasus 1.1.0, LuaSocket 3.0.0 |
| R | Rscript | Rscript (R) version 4.6.2 (2026-10-29) |
| R | jsonlite 2.0.0 ⚠ + readr 2.2.0 + dplyr 1.2.1 (CRAN), Rscript | R version 4.6.2 (2026-10-29 ucrt), jsonlite 2.0.0, readr 2.2.0, dplyr 1.2.1 |
| R | plumber 1.3.3 (CRAN), Rscript | R version 4.6.2 (2026-10-29 ucrt), plumber 1.3.3, httpuv 1.6.17 |
| R | httr2 1.3.0 (CRAN) + tcltk, Rscript | R version 4.6.2 (2026-10-29 ucrt), httr2 1.3.0, curl 8.2.0 (libcurl 8.14.1-DEV) |
| R | magick 2.9.1 (CRAN, ImageMagick) + tcltk, Rscript | R version 4.6.2 (2026-10-29 ucrt), magick 2.9.1 (ImageMagick 6.9.13.29) |

## Toolchains on `darwin-arm64-apple-m4`

| Language | Variant | Version |
|---|---|---|
| C | Clang -O2 | Apple clang version 21.0.0 (clang-2100.4.1.1) |
| C | GTK 4 (system package), -O2 | 4.24.2 |
| C | libcurl (macOS SDK), Clang -O2 | Apple clang version 21.0.0 (clang-2100.4.1.1) |
| C | GNU libmicrohttpd 1.0.11, -O2 | Apple clang version 21.0.0 (clang-2100.4.1.1) |
| C | cJSON 1.7.19 (last release over a year ago) + PCRE2 10.49, -O2 | Apple clang version 21.0.0 (clang-2100.4.1.1) |
| C | libvips (system package), -O2 | 8.19.0 |
| C++ | clang++ -O2 | Apple clang version 21.0.0 (clang-2100.4.1.1) |
| C++ | nlohmann/json 3.12.0 (last release over a year ago) + csv-parser 5.9.1, -O2 | Apple clang version 21.0.0 (clang-2100.4.1.1) |
| C++ | cpp-httplib 0.70.0, -O2 | Apple clang version 21.0.0 (clang-2100.4.1.1) |
| C++ | cpp-httplib 0.70.0 (client), -O2 | Apple clang version 21.0.0 (clang-2100.4.1.1) |
| C++ | Qt 6.12.1 Widgets, clang++ -O2 | 6.12.1 |
| C++ | OpenCV 5.1.0, -O2 | Apple clang version 21.0.0 (clang-2100.4.1.1) |
| C++ | Drogon 1.9.14, -O2 | Apple clang version 21.0.0 (clang-2100.4.1.1) |
| C++ | wxWidgets 3.3.4 (wxOSX/Cocoa, static), clang++ -O2 | 3.3.4 |
| Rust | rustc -C opt-level=3 (= cargo --release) | rustc 1.100.1 (20ddd0171 2026-11-25) |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | rustc 1.100.1 (20ddd0171 2026-11-25) |
| Rust | serde_json 1.0.157 + csv 1.4.0 (last release over a year ago) + regex 1.13.2 + rust_decimal 1.43.0, cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | axum 0.8.9 + tokio 1.54.1 (multi-threaded runtime), cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | reqwest 0.13.5 (blocking, no TLS) for customer A + the std row's Win32/AppKit GUI, cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | image-rs 0.25.10 (image crate, pnm codec only), cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | regex 1.13.2 (Rust project), cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | actix-web 4.22.0 (one single-threaded tokio runtime per worker), cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Rust | iced 0.14.0 (winit + wgpu), cargo --release | cargo 1.100.1 (3acc79c0c 2026-11-05) |
| Go | Go (gc) go build | go version go1.27.5 darwin/arm64 |
| Go | Go (gc) -ldflags="-s -w" -trimpath | go version go1.27.5 darwin/arm64 |
| Go | Gin 1.12 (net/http server underneath), go build | go version go1.27.5 darwin/arm64 |
| Go | shopspring/decimal 1.6 (exact decimal money), go build | go version go1.27.5 darwin/arm64 |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | go version go1.27.5 darwin/arm64 |
| Go | Echo 5.4 (net/http server underneath), go build | go version go1.27.5 darwin/arm64 |
| Swift | swiftc -O | Apple Swift version 6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1) |
| Swift | SwiftUI, swiftc -O | Apple Swift version 6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1) |
| Swift | Vapor 4.122.4 (SwiftNIO), swift build -c release | Apple Swift version 6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1) |
| Swift | Alamofire 5.12.2 for customer A + the std row's AppKit GUI, swift build -c release | Apple Swift version 6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1) |
| Swift | Hummingbird 2.29.0 (SwiftNIO), swift build -c release | Apple Swift version 6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1) |
| Objective-C | Apple clang -O2 -fobjc-arc | Apple clang version 21.0.0 (clang-2100.4.1.1) |
| Fortran | GNU Fortran -O2 | GNU Fortran (Homebrew GCC 16.2.0) 16.2.0 |
| Fortran | json-fortran 9.3.1 + csv-fortran 4.0.1 (fpm 0.14.0), GNU Fortran -O2 | GNU Fortran (Homebrew GCC 16.2.0) 16.2.0 |
| Fortran | gtk-fortran 4.9.1 + GTK 4 (system package), GNU Fortran -O2 | 4.24.2 |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | 11.0.101 |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 11.0.101 |
| C# | CsvHelper 34.1, .NET 11 (CoreCLR JIT) | 11.0.101 |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | 11.0.101 |
| C# | Magick.NET-Q8 15.1, .NET 11 (CoreCLR JIT) | 11.0.101 |
| C# | .NET MAUI 11 (Mac Catalyst), .NET 11 (CoreCLR JIT) | 11.0.101 |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | 11.0.101 |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | 11.0.101 |
| Visual Basic .NET | CsvHelper 34.1, .NET 11 (CoreCLR JIT) | 11.0.101 |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | 11.0.101 |
| Visual Basic .NET | Magick.NET-Q8 15.1, .NET 11 (CoreCLR JIT) | 11.0.101 |
| Java | OpenJDK HotSpot | openjdk version "27.0.1.1" 2026-11-17 |
| Java | AWT, OpenJDK HotSpot | openjdk version "27.0.1.1" 2026-11-17 |
| Java | Jackson 2.23 + Commons CSV 1.14 (⚠ last release over a year ago), OpenJDK HotSpot | openjdk version "27.0.1.1" 2026-11-17 |
| Java | OkHttp 5.5, Swing, OpenJDK HotSpot | openjdk version "27.0.1.1" 2026-11-17 |
| Java | Spring Boot 4.2 (Spring MVC, embedded Tomcat 11), OpenJDK HotSpot | openjdk version "27.0.1.1" 2026-11-17 |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | openjdk version "27.0.1.1" 2026-11-17 |
| Java | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, OpenJDK HotSpot | openjdk version "27.0.1.1" 2026-11-17 |
| Java | Quarkus 4.0 (Quarkus REST on Vert.x), Java (HotSpot) | openjdk version "27.0.1.1" 2026-11-17 |
| Java | SWT 3.136 (Eclipse), OpenJDK HotSpot | openjdk version "27.0.1.1" 2026-11-17 |
| Kotlin | Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 27.0.1.1) |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 27.0.1.1) |
| Kotlin | kotlinx.serialization-json 1.13, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 27.0.1.1) |
| Kotlin | OkHttp 5.5, Swing, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 27.0.1.1) |
| Kotlin | Spring Boot 4.2 (Spring MVC, embedded Tomcat 11), Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 27.0.1.1) |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 27.0.1.1) |
| Kotlin | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 27.0.1.1) |
| Kotlin | kotlin-csv 2.1, Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 27.0.1.1) |
| Kotlin | Ktor 3.6 (CIO engine), Kotlin/JVM (HotSpot) | info: kotlinc-jvm 2.5.0 (JRE 27.0.1.1) |
| JavaScript | Node.js | v26.13.1 |
| JavaScript | Deno | deno 2.9.9 (stable, release, aarch64-apple-darwin) |
| JavaScript | Bun | 1.4.5 |
| JavaScript | Express 5.3.0, Node.js | v26.13.1 |
| JavaScript | Express 5.3.0, Deno | deno 2.9.9 (stable, release, aarch64-apple-darwin) |
| JavaScript | Express 5.3.0, Bun | 1.4.5 |
| JavaScript | csv-parse 7.0.3, Node.js | v26.13.1 |
| JavaScript | csv-parse 7.0.3, Deno | deno 2.9.9 (stable, release, aarch64-apple-darwin) |
| JavaScript | csv-parse 7.0.3, Bun | 1.4.5 |
| JavaScript | axios 1.22.0, Node.js | v26.13.1 |
| JavaScript | axios 1.22.0, Deno | deno 2.9.9 (stable, release, aarch64-apple-darwin) |
| JavaScript | axios 1.22.0, Bun | 1.4.5 |
| JavaScript | Electron 45.7.0, Node.js | Electron 45.7.0 (pinned in package-lock.json), installed with Node.js v26.13.1 |
| JavaScript | sharp 0.35.6, Node.js | v26.13.1 |
| JavaScript | sharp 0.35.6, Deno | deno 2.9.9 (stable, release, aarch64-apple-darwin) |
| JavaScript | sharp 0.35.6, Bun | 1.4.5 |
| JavaScript | Fastify 5.12.9, Node.js | v26.13.1 |
| JavaScript | Fastify 5.12.9, Deno | deno 2.9.9 (stable, release, aarch64-apple-darwin) |
| JavaScript | Fastify 5.12.9, Bun | 1.4.5 |
| TypeScript | Node.js (type stripping) | v26.13.1 |
| TypeScript | Deno | deno 2.9.9 (stable, release, aarch64-apple-darwin) |
| TypeScript | Bun | 1.4.5 |
| TypeScript | Express 5.3.0, Node.js | v26.13.1 |
| TypeScript | Express 5.3.0, Deno | deno 2.9.9 (stable, release, aarch64-apple-darwin) |
| TypeScript | Express 5.3.0, Bun | 1.4.5 |
| TypeScript | csv-parse 7.0.3, Node.js | v26.13.1 |
| TypeScript | csv-parse 7.0.3, Deno | deno 2.9.9 (stable, release, aarch64-apple-darwin) |
| TypeScript | csv-parse 7.0.3, Bun | 1.4.5 |
| TypeScript | axios 1.22.0, Node.js | v26.13.1 |
| TypeScript | axios 1.22.0, Deno | deno 2.9.9 (stable, release, aarch64-apple-darwin) |
| TypeScript | axios 1.22.0, Bun | 1.4.5 |
| TypeScript | Electron 45.7.0, Node.js | Electron 45.7.0 (pinned in package-lock.json), installed with Node.js v26.13.1 |
| TypeScript | sharp 0.35.6, Node.js | v26.13.1 |
| TypeScript | sharp 0.35.6, Deno | deno 2.9.9 (stable, release, aarch64-apple-darwin) |
| TypeScript | sharp 0.35.6, Bun | 1.4.5 |
| TypeScript | Fastify 5.12.9, Node.js | v26.13.1 |
| TypeScript | Fastify 5.12.9, Deno | deno 2.9.9 (stable, release, aarch64-apple-darwin) |
| TypeScript | Fastify 5.12.9, Bun | 1.4.5 |
| Common Lisp | SBCL --script | SBCL 2.6.11 |
| Common Lisp | SBCL executable image | SBCL 2.6.11 |
| Common Lisp | yason + cl-csv + cl-ppcre 2.1.2 ⚠ (Quicklisp 2026-11-29), SBCL image | SBCL 2.6.11 |
| Common Lisp | Hunchentoot 1.3.1 ⚠ (Quicklisp 2026-11-29), SBCL image | SBCL 2.6.11 |
| Common Lisp | Dexador (Quicklisp 2026-11-29) + SB-ALIEN GUI, SBCL image | SBCL 2.6.11 |
| Common Lisp | McCLIM (Quicklisp 2026-11-29, CLX backend), SBCL image | SBCL 2.6.11 |
| Common Lisp | opticl 20220220-git ⚠ (Quicklisp 2026-11-29), SBCL image | SBCL 2.6.11 |
| Haskell | GHC -O2 | The Glorious Glasgow Haskell Compilation System, version 9.14.1 |
| Haskell | aeson 2.3.3.0 + cassava 0.5.4.1 (last release over a year ago) + regex-tdfa 1.3.2.7, GHC -O2 (cabal) | The Glorious Glasgow Haskell Compilation System, version 9.14.1 |
| Haskell | servant-server 0.20.3.0 + Warp 3.4.22 + lucid 2.11 (threaded RTS, -N), GHC -O2 (cabal) | The Glorious Glasgow Haskell Compilation System, version 9.14.1 |
| Haskell | http-client 0.7.19 (last release over a year ago), GHC -O2 (cabal) | The Glorious Glasgow Haskell Compilation System, version 9.14.1 |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | The Glorious Glasgow Haskell Compilation System, version 9.14.1 |
| Python | CPython | Python 3.14.11 |
| Python | CPython + ctypes (OS GUI API) | Python 3.14.11 |
| Python | FastAPI 0.167 + uvicorn 0.56 (h11, asyncio), CPython | Python 3.14.11 |
| Python | requests 2.34 (HTTP client) + tkinter, CPython | Python 3.14.11 |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | Python 3.14.11 |
| Python | pandas 3.1 (+ NumPy 2.5), CPython | Python 3.14.11 |
| Python | Pillow 13.0, CPython | Python 3.14.11 |
| Python | Flask 3.1 on waitress 3.0 (WSGI, 4 threads), CPython | Python 3.14.11 |
| Python | Django 6.1 on waitress 3.0 (WSGI, 4 threads), CPython | Python 3.14.11 |
| PHP | PHP (Zend VM, no JIT) | PHP 8.6.0 (cli) (built: Nov 17 2026 14:21:54) (NTS) |
| PHP | PHP + OPcache tracing JIT | PHP 8.6.0 (cli) (built: Nov 17 2026 14:21:54) (NTS) |
| PHP | Laravel 13.46.0 (php -S, OPcache, no JIT), PHP | PHP 8.6.0 (cli) (built: Nov 17 2026 14:21:54) (NTS) |
| PHP | Guzzle 8.7.0, PHP (Zend VM, no JIT) | PHP 8.6.0 (cli) (built: Nov 17 2026 14:21:54) (NTS) |
| PHP | league/csv 9.31.1, PHP (Zend VM, no JIT) | PHP 8.6.0 (cli) (built: Nov 17 2026 14:21:54) (NTS) |
| PHP | Imagick 3.8.1 ⚠ (Ubuntu: 3.7.0), PHP (Zend VM, no JIT) | PHP 8.6.0 (cli) (built: Nov 17 2026 14:21:54) (NTS) |
| PHP | Symfony 7.4.26 (php -S, OPcache, no JIT), PHP | PHP 8.6.0 (cli) (built: Nov 17 2026 14:21:54) (NTS) |
| Perl | perl | perl v5.34.1 (darwin) |
| Perl | Text::CSV_XS 1.65 (CPAN), perl | perl v5.34.1, Text::CSV_XS 1.65 |
| Perl | Mojolicious 9.55 (CPAN), perl | perl v5.34.1, Mojolicious 9.55 |
| Perl | Prima 1.78 (CPAN), perl | perl v5.34.1, Prima 1.78 |
| Perl | libwww-perl 6.83 (LWP::UserAgent) + Prima 1.78 (CPAN), perl | perl v5.34.1, libwww-perl 6.83, Prima 1.78 |
| Perl | Imager 1.041 (CPAN), perl | perl v5.34.1, Imager 1.041 |
| Perl | Dancer2 2.3.0 (CPAN, HTTP::Server::PSGI), perl | perl v5.34.1, Dancer2 2.3.0, Plack 1.0057 |
| Lua | Lua (PUC-Rio) | Lua 5.5.1  Copyright (C) 1994-2026 Lua.org, PUC-Rio |
| Lua | lua-cjson 2.1.0.10 + lrexlib-pcre2 2.9.4 + ftcsv 1.5.0 (last release over a year ago) (LuaRocks), Lua (PUC-Rio) | Lua 5.5, lua-cjson 2.1.0.10, ftcsv 1.5.0, PCRE2 10.49 2026-09-28 |
| Lua | Pegasus 1.1.0 (LuaRocks), Lua (PUC-Rio) | Lua 5.5, Pegasus 1.1.0, LuaSocket 3.0.0 |
| R | Rscript | Rscript (R) version 4.6.2 (2026-10-29) |
| R | jsonlite 2.0.0 ⚠ + readr 2.2.0 + dplyr 1.2.1 (CRAN), Rscript | R version 4.6.2 (2026-10-29), jsonlite 2.0.0, readr 2.2.0, dplyr 1.2.1 |
| R | plumber 1.3.3 (CRAN), Rscript | R version 4.6.2 (2026-10-29), plumber 1.3.3, httpuv 1.6.17 |
| R | httr2 1.3.0 (CRAN) + tcltk, Rscript | R version 4.6.2 (2026-10-29), httr2 1.3.0, curl 8.2.0 (libcurl 8.14.1-DEV) |
| R | magick 2.9.1 (CRAN, ImageMagick) + tcltk, Rscript | R version 4.6.2 (2026-10-29), magick 2.9.1 (ImageMagick 7.1.2.37) |


## GUI screenshots

Each GUI task's window, captured by `bench shots` (small inputs, the window held open with `BENCH_HOLD_MS`).

### darwin-arm64-apple-m4

| Language | Variant | Task | Screenshot | Size | Captured | Toolkit |
|---|---|---|---|---|---|---|
| C | Clang -O2 | ui-window | [c--clang--ui-window.png](shots/darwin-arm64-apple-m4/c--clang--ui-window.png) | 480×352 | 2026-12-11 | GUI tier 3: Win32 user32/gdi32 on Windows, AppKit via the Objective-C runtime C API on macOS, Xlib on Linux |
| C | Clang -O2 | ui-list | [c--clang--ui-list.png](shots/darwin-arm64-apple-m4/c--clang--ui-list.png) | 480×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX on Windows, AppKit NSTableView with a runtime-built data source on macOS |
| C | Clang -O2 | biz-desktop | [c--clang--biz-desktop.png](shots/darwin-arm64-apple-m4/c--clang--biz-desktop.png) | 800×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX/EDIT/check box on Windows, AppKit NSTableView/NSTextField/NSTextView via the Objective-C runt… |
| C | Clang -O2 | photo-edit | [c--clang--photo-edit.png](shots/darwin-arm64-apple-m4/c--clang--photo-edit.png) | 640×392 | 2026-12-11 | GUI tier 3: Win32 DIB section on Windows, AppKit NSBitmapImageRep in an NSImageView via the Objective-C runtime C API o… |
| C | GTK 4 (system package), -O2 | ui-window | [c--gui-gtk4--ui-window.png](shots/darwin-arm64-apple-m4/c--gui-gtk4--ui-window.png) | 480×352 | 2026-12-11 | GTK 4 from the OS packages (MSYS2 UCRT64 on Windows, Homebrew on macOS, the distro on Linux), not counted in the artifa… |
| C | GTK 4 (system package), -O2 | ui-list | [c--gui-gtk4--ui-list.png](shots/darwin-arm64-apple-m4/c--gui-gtk4--ui-list.png) | 480×672 | 2026-12-11 | GtkListView over a GtkStringList: GTK has the list control that Xlib lacks, so this row covers Linux too |
| C | GTK 4 (system package), -O2 | biz-desktop | [c--gui-gtk4--biz-desktop.png](shots/darwin-arm64-apple-m4/c--gui-gtk4--biz-desktop.png) | 800×632 | 2026-12-11 | GtkListView, GtkEntry, GtkCheckButton, GtkTextView; hand-written HTTP/1.1 over GIO sockets for both customers (GTK has … |
| C | GTK 4 (system package), -O2 | photo-edit | [c--gui-gtk4--photo-edit.png](shots/darwin-arm64-apple-m4/c--gui-gtk4--photo-edit.png) | 640×392 | 2026-12-11 | GTK 4 from the OS packages (MSYS2 UCRT64 on Windows, Homebrew on macOS, the distro on Linux), not counted in the artifa… |
| C | libvips (system package), -O2 | photo-edit | [c--image-libvips--photo-edit.png](shots/darwin-arm64-apple-m4/c--image-libvips--photo-edit.png) | 640×392 | 2026-12-11 | photo-edit: every image step is libvips (ppmload; brightness+contrast as one vips_maplut table; vips_conv with the 5x5 … |
| C | libcurl (macOS SDK), Clang -O2 | biz-desktop | [c--net-libcurl--biz-desktop.png](shots/darwin-arm64-apple-m4/c--net-libcurl--biz-desktop.png) | 800×632 | 2026-12-11 | stdlib GUI (Win32 / AppKit via the objc runtime) and hand-written HTTP/1.1 for customer B; customer A through libcurl's… |
| C++ | clang++ -O2 | ui-window | [cpp--clang--ui-window.png](shots/darwin-arm64-apple-m4/cpp--clang--ui-window.png) | 480×352 | 2026-12-11 | GUI tier 3: Win32 user32/gdi32 on Windows, AppKit via the Objective-C runtime C API on macOS, Xlib on Linux |
| C++ | clang++ -O2 | ui-list | [cpp--clang--ui-list.png](shots/darwin-arm64-apple-m4/cpp--clang--ui-list.png) | 480×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX on Windows, AppKit NSTableView with a runtime-built data source on macOS |
| C++ | clang++ -O2 | biz-desktop | [cpp--clang--biz-desktop.png](shots/darwin-arm64-apple-m4/cpp--clang--biz-desktop.png) | 800×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX/EDIT/check box on Windows, AppKit NSTableView/NSTextField/NSTextView via the Objective-C runt… |
| C++ | clang++ -O2 | photo-edit | [cpp--clang--photo-edit.png](shots/darwin-arm64-apple-m4/cpp--clang--photo-edit.png) | 640×392 | 2026-12-11 | GUI tier 3 as in ui-window: Win32 DIB section / AppKit NSBitmapImageRep via the objc runtime / Xlib XImage |
| C++ | Qt 6.12.1 Widgets, clang++ -O2 | ui-window | [cpp--gui-qt--ui-window.png](shots/darwin-arm64-apple-m4/cpp--gui-qt--ui-window.png) | 480×352 | 2026-12-11 | Qt 6.12.1 qtbase prebuilt by the Qt Company, installed into build/qt by languages/cpp/deps/install.sh (aqtinstall 3.3.0… |
| C++ | Qt 6.12.1 Widgets, clang++ -O2 | ui-list | [cpp--gui-qt--ui-list.png](shots/darwin-arm64-apple-m4/cpp--gui-qt--ui-list.png) | 480×672 | 2026-12-11 | QListView + QStringListModel (uniformItemSizes): Qt has the list control that Xlib lacks, so this row covers Linux too |
| C++ | Qt 6.12.1 Widgets, clang++ -O2 | biz-desktop | [cpp--gui-qt--biz-desktop.png](shots/darwin-arm64-apple-m4/cpp--gui-qt--biz-desktop.png) | 800×632 | 2026-12-11 | Qt Widgets form; QNetworkAccessManager for customer A, raw HTTP/1.1 over QTcpSocket for customer B. Covers Linux too |
| C++ | Qt 6.12.1 Widgets, clang++ -O2 | photo-edit | [cpp--gui-qt--photo-edit.png](shots/darwin-arm64-apple-m4/cpp--gui-qt--photo-edit.png) | 640×392 | 2026-12-11 | Qt 6.12.1 qtbase prebuilt by the Qt Company, installed into build/qt by languages/cpp/deps/install.sh (aqtinstall 3.3.0… |
| C++ | OpenCV 5.1.0, -O2 | photo-edit | [cpp--image-opencv--photo-edit.png](shots/darwin-arm64-apple-m4/cpp--image-opencv--photo-edit.png) | 640×392 | 2026-12-11 | image: cv::imread (PPM decoder), grayscale by hand (the spec's integer weights; cv::cvtColor rounds differently), cv::b… |
| C++ | cpp-httplib 0.70.0 (client), -O2 | biz-desktop | [cpp--net-cpp-httplib--biz-desktop.png](shots/darwin-arm64-apple-m4/cpp--net-cpp-httplib--biz-desktop.png) | 800×632 | 2026-12-11 | Customer A over httplib::Client (a connection per request with Connection: close; no proxy lookup); customer B stays ha… |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | ui-window | [rust--gui-egui--ui-window.png](shots/darwin-arm64-apple-m4/rust--gui-egui--ui-window.png) | 480×352 | 2026-12-11 | egui is immediate mode: texts are read back from the widgets' AccessKit nodes (AccessKit is switched on), window titles… |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | ui-list | [rust--gui-egui--ui-list.png](shots/darwin-arm64-apple-m4/rust--gui-egui--ui-list.png) | 480×672 | 2026-12-11 | egui is immediate mode: texts are read back from the widgets' AccessKit nodes (AccessKit is switched on), window titles… |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | biz-desktop | [rust--gui-egui--biz-desktop.png](shots/darwin-arm64-apple-m4/rust--gui-egui--biz-desktop.png) | 800×632 | 2026-12-11 | egui is immediate mode: texts are read back from the widgets' AccessKit nodes (AccessKit is switched on), window titles… |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | photo-edit | [rust--gui-egui--photo-edit.png](shots/darwin-arm64-apple-m4/rust--gui-egui--photo-edit.png) | 640×392 | 2026-12-11 | egui is immediate mode: texts are read back from the widgets' AccessKit nodes (AccessKit is switched on), window titles… |
| Rust | image-rs 0.25.10 (image crate, pnm codec only), cargo --release | photo-edit | [rust--image-rs--photo-edit.png](shots/darwin-arm64-apple-m4/rust--image-rs--photo-edit.png) | 640×392 | 2026-12-11 | The image crate decodes the PPM (load_from_memory_with_format, into an RgbImage) and photo-edit crops with imageops::cr… |
| Rust | reqwest 0.13.5 (blocking, no TLS) for customer A + the std row's Win32/AppKit GUI, cargo --release | biz-desktop | [rust--net-reqwest--biz-desktop.png](shots/darwin-arm64-apple-m4/rust--net-reqwest--biz-desktop.png) | 800×632 | 2026-12-11 | biz-desktop with reqwest::blocking::Client for GET /customers and PUT A (one kept-alive connection); customer B stays t… |
| Rust | rustc -C opt-level=3 (= cargo --release) | ui-window | [rust--ui-window.png](shots/darwin-arm64-apple-m4/rust--ui-window.png) | 480×352 | 2026-12-11 | GUI tier 3: hand-written FFI to Win32 user32 (Windows), Xlib (Linux) and AppKit via the Objective-C runtime (macOS) |
| Rust | rustc -C opt-level=3 (= cargo --release) | ui-list | [rust--ui-list.png](shots/darwin-arm64-apple-m4/rust--ui-list.png) | 480×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX (LB_ADDSTRING, redraw off) on Windows, AppKit NSTableView with a runtime-built data source vi… |
| Rust | rustc -C opt-level=3 (= cargo --release) | biz-desktop | [rust--biz-desktop.png](shots/darwin-arm64-apple-m4/rust--biz-desktop.png) | 800×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX, EDIT, check box (Windows), AppKit NSTableView + NSTextField/NSTextView via the Objective-C r… |
| Rust | rustc -C opt-level=3 (= cargo --release) | photo-edit | [rust--photo-edit.png](shots/darwin-arm64-apple-m4/rust--photo-edit.png) | 640×392 | 2026-12-11 | GUI tier 3: Win32 DIB section BitBlt-ed in WM_PAINT (Windows), Xlib XImage + XPutImage (Linux), AppKit NSBitmapImageRep… |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | ui-window | [rust--rustc-lto--ui-window.png](shots/darwin-arm64-apple-m4/rust--rustc-lto--ui-window.png) | 480×352 | 2026-12-11 | GUI tier 3: hand-written FFI to Win32 user32 (Windows), Xlib (Linux) and AppKit via the Objective-C runtime (macOS) |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | ui-list | [rust--rustc-lto--ui-list.png](shots/darwin-arm64-apple-m4/rust--rustc-lto--ui-list.png) | 480×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX (LB_ADDSTRING, redraw off) on Windows, AppKit NSTableView with a runtime-built data source vi… |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | biz-desktop | [rust--rustc-lto--biz-desktop.png](shots/darwin-arm64-apple-m4/rust--rustc-lto--biz-desktop.png) | 800×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX, EDIT, check box (Windows), AppKit NSTableView + NSTextField/NSTextView via the Objective-C r… |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | photo-edit | [rust--rustc-lto--photo-edit.png](shots/darwin-arm64-apple-m4/rust--rustc-lto--photo-edit.png) | 640×392 | 2026-12-11 | GUI tier 3: Win32 DIB section BitBlt-ed in WM_PAINT (Windows), Xlib XImage + XPutImage (Linux), AppKit NSBitmapImageRep… |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | ui-window | [go--gui-fyne--ui-window.png](shots/darwin-arm64-apple-m4/go--gui-fyne--ui-window.png) | 480×352 | 2026-12-11 | Window + Label + Button in a VBox; first paint = the first call of a transparent canvas.Raster's generator (the GL pain… |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | ui-list | [go--gui-fyne--ui-list.png](shots/darwin-arm64-apple-m4/go--gui-fyne--ui-list.png) | 480×672 | 2026-12-11 | widget.List, Fyne's standard (virtual) list: Length/CreateItem/UpdateItem callbacks over the lines; values read back th… |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | biz-desktop | [go--gui-fyne--biz-desktop.png](shots/darwin-arm64-apple-m4/go--gui-fyne--biz-desktop.png) | 800×632 | 2026-12-11 | widget.List, Entry, Check, multi-line Entry, Button, Label in an HSplit; net/http Client for customer A and net.Dial fo… |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | photo-edit | [go--gui-fyne--photo-edit.png](shots/darwin-arm64-apple-m4/go--gui-fyne--photo-edit.png) | 640×392 | 2026-12-11 | the stdlib row's pixel maths; the crop shown as a canvas.Image (image.NRGBA, original size, pixel scaling); centre pixe… |
| Swift | Alamofire 5.12.2 for customer A + the std row's AppKit GUI, swift build -c release | biz-desktop | [swift--net-alamofire--biz-desktop.png](shots/darwin-arm64-apple-m4/swift--net-alamofire--biz-desktop.png) | 800×628 | 2026-12-11 | biz-desktop with AF.request (Alamofire on URLSession) for GET /customers and PUT A, waited for with a DispatchSemaphore… |
| Swift | swiftc -O | ui-window | [swift--ui-window.png](shots/darwin-arm64-apple-m4/swift--ui-window.png) | 480×352 | 2026-12-11 | AppKit on macOS (tier 2); Win32 STATIC + BUTTON via the toolchain's WinSDK module on Windows (tier 3); Xlib child windo… |
| Swift | swiftc -O | ui-list | [swift--ui-list.png](shots/darwin-arm64-apple-m4/swift--ui-list.png) | 480×672 | 2026-12-11 | AppKit view-based NSTableView with a data source on macOS (tier 2); Win32 LISTBOX via WinSDK on Windows (LB_INITSTORAGE… |
| Swift | swiftc -O | biz-desktop | [swift--biz-desktop.png](shots/darwin-arm64-apple-m4/swift--biz-desktop.png) | 800×632 | 2026-12-11 | URLSession (FoundationNetworking off Apple platforms) for the list and customer A, OS sockets for customer B; JSONDecod… |
| Swift | swiftc -O | photo-edit | [swift--photo-edit.png](shots/darwin-arm64-apple-m4/swift--photo-edit.png) | 640×392 | 2026-12-11 | lookup table + separable exact-sum blur over unsafe buffer pointers; shown with AppKit NSBitmapImageRep in an NSImageVi… |
| Swift | SwiftUI, swiftc -O | ui-window | [swift--swiftui--ui-window.png](shots/darwin-arm64-apple-m4/swift--swiftui--ui-window.png) | 480×352 | 2026-12-11 | SwiftUI (macOS SDK, GUI tier 2) instead of AppKit: a SwiftUI App with one Window scene, built with plain swiftc (-parse… |
| Swift | SwiftUI, swiftc -O | ui-list | [swift--swiftui--ui-list.png](shots/darwin-arm64-apple-m4/swift--swiftui--ui-list.png) | 480×672 | 2026-12-11 | SwiftUI (macOS SDK, GUI tier 2) instead of AppKit: a SwiftUI App with one Window scene, built with plain swiftc (-parse… |
| Objective-C | Apple clang -O2 -fobjc-arc | ui-window | [objc--ui-window.png](shots/darwin-arm64-apple-m4/objc--ui-window.png) | 480×352 | 2026-12-11 | AppKit (tier 2): Apple AppKit on macOS, GNUstep GUI on Linux |
| Objective-C | Apple clang -O2 -fobjc-arc | ui-list | [objc--ui-list.png](shots/darwin-arm64-apple-m4/objc--ui-list.png) | 480×672 | 2026-12-11 | AppKit view-based NSTableView with a data source (tier 2): Apple AppKit on macOS, GNUstep GUI on Linux |
| Objective-C | Apple clang -O2 -fobjc-arc | biz-desktop | [objc--biz-desktop.png](shots/darwin-arm64-apple-m4/objc--biz-desktop.png) | 800×632 | 2026-12-11 | NSURLConnection sendSynchronousRequest (the HTTP client API both Foundations share; NSURLSession needs blocks, which GN… |
| Objective-C | Apple clang -O2 -fobjc-arc | photo-edit | [objc--photo-edit.png](shots/darwin-arm64-apple-m4/objc--photo-edit.png) | 640×392 | 2026-12-11 | lookup table + separable exact-sum blur in C; shown with AppKit (tier 2: Apple AppKit on macOS, GNUstep GUI on Linux) a… |
| Fortran | GNU Fortran -O2 | ui-window | [fortran--ui-window.png](shots/darwin-arm64-apple-m4/fortran--ui-window.png) | 480×352 | 2026-12-11 | tier 3 through bind(C): Win32 user32/gdi32 on Windows, Xlib on Linux, AppKit via the Objective-C runtime (dlopen) on ma… |
| Fortran | GNU Fortran -O2 | ui-list | [fortran--ui-list.png](shots/darwin-arm64-apple-m4/fortran--ui-list.png) | 480×672 | 2026-12-11 | tier 3 through bind(C): Win32 LISTBOX on Windows, NSTableView with Cocoa bindings via the Objective-C runtime on macOS |
| Fortran | GNU Fortran -O2 | biz-desktop | [fortran--biz-desktop.png](shots/darwin-arm64-apple-m4/fortran--biz-desktop.png) | 800×632 | 2026-12-11 | tier 3 through bind(C): Win32 LISTBOX/EDIT/BUTTON controls on Windows, AppKit (NSTableView bound to an NSArrayControlle… |
| Fortran | GNU Fortran -O2 | photo-edit | [fortran--photo-edit.png](shots/darwin-arm64-apple-m4/fortran--photo-edit.png) | 640×392 | 2026-12-11 | tier 3 through bind(C): Win32 DIB section shown by a SS_BITMAP STATIC control on Windows, Xlib XImage + XPutImage on Li… |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-window | [csharp--gui-avalonia--ui-window.png](shots/darwin-arm64-apple-m4/csharp--gui-avalonia--ui-window.png) | 480×348 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-list | [csharp--gui-avalonia--ui-list.png](shots/darwin-arm64-apple-m4/csharp--gui-avalonia--ui-list.png) | 480×668 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | biz-desktop | [csharp--gui-avalonia--biz-desktop.png](shots/darwin-arm64-apple-m4/csharp--gui-avalonia--biz-desktop.png) | 800×628 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | photo-edit | [csharp--gui-avalonia--photo-edit.png](shots/darwin-arm64-apple-m4/csharp--gui-avalonia--photo-edit.png) | 640×388 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-window | [vb--gui-avalonia--ui-window.png](shots/darwin-arm64-apple-m4/vb--gui-avalonia--ui-window.png) | 480×348 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-list | [vb--gui-avalonia--ui-list.png](shots/darwin-arm64-apple-m4/vb--gui-avalonia--ui-list.png) | 480×668 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | biz-desktop | [vb--gui-avalonia--biz-desktop.png](shots/darwin-arm64-apple-m4/vb--gui-avalonia--biz-desktop.png) | 800×628 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | photo-edit | [vb--gui-avalonia--photo-edit.png](shots/darwin-arm64-apple-m4/vb--gui-avalonia--photo-edit.png) | 640×388 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Java | AWT, OpenJDK HotSpot | ui-window | [java--awt--ui-window.png](shots/darwin-arm64-apple-m4/java--awt--ui-window.png) | 480×352 | 2026-12-11 |  |
| Java | AWT, OpenJDK HotSpot | ui-list | [java--awt--ui-list.png](shots/darwin-arm64-apple-m4/java--awt--ui-list.png) | 480×672 | 2026-12-11 |  |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | ui-window | [java--gui-javafx--ui-window.png](shots/darwin-arm64-apple-m4/java--gui-javafx--ui-window.png) | 480×352 | 2026-12-11 | JavaFX controls (Stage/Scene, Label, Button, ListView over an ObservableList, TextField/CheckBox/TextArea in a GridPane… |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | ui-list | [java--gui-javafx--ui-list.png](shots/darwin-arm64-apple-m4/java--gui-javafx--ui-list.png) | 480×672 | 2026-12-11 | JavaFX controls (Stage/Scene, Label, Button, ListView over an ObservableList, TextField/CheckBox/TextArea in a GridPane… |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | biz-desktop | [java--gui-javafx--biz-desktop.png](shots/darwin-arm64-apple-m4/java--gui-javafx--biz-desktop.png) | 800×632 | 2026-12-11 | JavaFX controls (Stage/Scene, Label, Button, ListView over an ObservableList, TextField/CheckBox/TextArea in a GridPane… |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | photo-edit | [java--gui-javafx--photo-edit.png](shots/darwin-arm64-apple-m4/java--gui-javafx--photo-edit.png) | 640×392 | 2026-12-11 | JavaFX controls (Stage/Scene, Label, Button, ListView over an ObservableList, TextField/CheckBox/TextArea in a GridPane… |
| Java | OpenJDK HotSpot | ui-window | [java--ui-window.png](shots/darwin-arm64-apple-m4/java--ui-window.png) | 480×352 | 2026-12-11 | Swing (javax.swing, ships with the JDK): GUI tier 1 on Windows, macOS and Linux; the awt variant uses plain AWT (java.a… |
| Java | OpenJDK HotSpot | ui-list | [java--ui-list.png](shots/darwin-arm64-apple-m4/java--ui-list.png) | 480×672 | 2026-12-11 | Swing JList + DefaultListModel.addAll (tier 1); awt variant: java.awt.List filled before its peer exists (no addAll or … |
| Java | OpenJDK HotSpot | biz-desktop | [java--biz-desktop.png](shots/darwin-arm64-apple-m4/java--biz-desktop.png) | 800×632 | 2026-12-11 | Swing (tier 1): JList + DefaultListModel, JTextField/JCheckBox/JTextArea form; java.net.http.HttpClient (HTTP/1.1) for … |
| Java | OpenJDK HotSpot | photo-edit | [java--photo-edit.png](shots/darwin-arm64-apple-m4/java--photo-edit.png) | 640×392 | 2026-12-11 | Swing (tier 1): java.awt.image.BufferedImage (TYPE_INT_RGB) painted 1:1 by a JComponent; centre pixel read back with Bu… |
| Java | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, OpenJDK HotSpot | photo-edit | [java--image-twelvemonkeys--photo-edit.png](shots/darwin-arm64-apple-m4/java--image-twelvemonkeys--photo-edit.png) | 640×392 | 2026-12-11 | Decode only: ImageIO.read (TwelveMonkeys PNMImageReader) into a BufferedImage, Raster.getPixels for the RGB samples. Gr… |
| Java | OkHttp 5.5, Swing, OpenJDK HotSpot | biz-desktop | [java--net-okhttp--biz-desktop.png](shots/darwin-arm64-apple-m4/java--net-okhttp--biz-desktop.png) | 800×632 | 2026-12-11 | OkHttpClient + Call.execute (synchronous) for GET /customers and customer A's PUT; java.net.Socket with a hand-written … |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | ui-window | [kotlin--awt--ui-window.png](shots/darwin-arm64-apple-m4/kotlin--awt--ui-window.png) | 480×352 | 2026-12-11 |  |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | ui-list | [kotlin--awt--ui-list.png](shots/darwin-arm64-apple-m4/kotlin--awt--ui-list.png) | 480×672 | 2026-12-11 |  |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | ui-window | [kotlin--gui-compose--ui-window.png](shots/darwin-arm64-apple-m4/kotlin--gui-compose--ui-window.png) | 480×352 | 2026-12-11 | Compose Desktop (Skia through skiko, drawn into an AWT window): Material Text/Button/TextField/Checkbox, LazyColumn as … |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | ui-list | [kotlin--gui-compose--ui-list.png](shots/darwin-arm64-apple-m4/kotlin--gui-compose--ui-list.png) | 480×672 | 2026-12-11 | Compose Desktop (Skia through skiko, drawn into an AWT window): Material Text/Button/TextField/Checkbox, LazyColumn as … |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | biz-desktop | [kotlin--gui-compose--biz-desktop.png](shots/darwin-arm64-apple-m4/kotlin--gui-compose--biz-desktop.png) | 800×632 | 2026-12-11 | Compose Desktop (Skia through skiko, drawn into an AWT window): Material Text/Button/TextField/Checkbox, LazyColumn as … |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | photo-edit | [kotlin--gui-compose--photo-edit.png](shots/darwin-arm64-apple-m4/kotlin--gui-compose--photo-edit.png) | 640×392 | 2026-12-11 | Compose Desktop (Skia through skiko, drawn into an AWT window): Material Text/Button/TextField/Checkbox, LazyColumn as … |
| Kotlin | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, Kotlin/JVM (HotSpot) | photo-edit | [kotlin--image-twelvemonkeys--photo-edit.png](shots/darwin-arm64-apple-m4/kotlin--image-twelvemonkeys--photo-edit.png) | 640×392 | 2026-12-11 | Decode only: ImageIO.read (TwelveMonkeys PNMImageReader) into a BufferedImage, Raster.getPixels for the RGB samples. Gr… |
| Kotlin | Kotlin/JVM (HotSpot) | ui-window | [kotlin--ui-window.png](shots/darwin-arm64-apple-m4/kotlin--ui-window.png) | 480×352 | 2026-12-11 | Swing (javax.swing, part of the JDK = Kotlin/JVM's platform library): GUI tier 1 on Windows, macOS and Linux; the awt v… |
| Kotlin | Kotlin/JVM (HotSpot) | ui-list | [kotlin--ui-list.png](shots/darwin-arm64-apple-m4/kotlin--ui-list.png) | 480×672 | 2026-12-11 | Swing JList + DefaultListModel.addAll (tier 1); awt variant: java.awt.List filled before its peer exists (no addAll or … |
| Kotlin | Kotlin/JVM (HotSpot) | biz-desktop | [kotlin--biz-desktop.png](shots/darwin-arm64-apple-m4/kotlin--biz-desktop.png) | 800×632 | 2026-12-11 | Swing (tier 1): JList + DefaultListModel, JTextField/JCheckBox/JTextArea form; JDK java.net.http.HttpClient (HTTP/1.1) … |
| Kotlin | Kotlin/JVM (HotSpot) | photo-edit | [kotlin--photo-edit.png](shots/darwin-arm64-apple-m4/kotlin--photo-edit.png) | 640×392 | 2026-12-11 | Swing (tier 1): java.awt.image.BufferedImage (TYPE_INT_RGB) painted 1:1 by a JComponent; centre pixel read back with Bu… |
| Kotlin | OkHttp 5.5, Swing, Kotlin/JVM (HotSpot) | biz-desktop | [kotlin--net-okhttp--biz-desktop.png](shots/darwin-arm64-apple-m4/kotlin--net-okhttp--biz-desktop.png) | 800×632 | 2026-12-11 | OkHttpClient + Call.execute (synchronous) for GET /customers and customer A's PUT; java.net.Socket with a hand-written … |
| JavaScript | Bun | ui-window | [javascript--bun--ui-window.png](shots/darwin-arm64-apple-m4/javascript--bun--ui-window.png) | 480×352 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| JavaScript | Bun | ui-list | [javascript--bun--ui-list.png](shots/darwin-arm64-apple-m4/javascript--bun--ui-list.png) | 480×672 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING, redraw off) on Windows, Ap… |
| JavaScript | Bun | biz-desktop | [javascript--bun--biz-desktop.png](shots/darwin-arm64-apple-m4/javascript--bun--biz-desktop.png) | 800×632 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView (bou… |
| JavaScript | Bun | photo-edit | [javascript--bun--photo-edit.png](shots/darwin-arm64-apple-m4/javascript--bun--photo-edit.png) | 640×392 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| JavaScript | Deno | ui-window | [javascript--deno--ui-window.png](shots/darwin-arm64-apple-m4/javascript--deno--ui-window.png) | 480×352 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| JavaScript | Deno | ui-list | [javascript--deno--ui-list.png](shots/darwin-arm64-apple-m4/javascript--deno--ui-list.png) | 480×672 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING, redraw off) on Windows, Ap… |
| JavaScript | Deno | biz-desktop | [javascript--deno--biz-desktop.png](shots/darwin-arm64-apple-m4/javascript--deno--biz-desktop.png) | 800×632 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView (bou… |
| JavaScript | Deno | photo-edit | [javascript--deno--photo-edit.png](shots/darwin-arm64-apple-m4/javascript--deno--photo-edit.png) | 640×392 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| JavaScript | Electron 45.7.0, Node.js | ui-window | [javascript--gui-electron--ui-window.png](shots/darwin-arm64-apple-m4/javascript--gui-electron--ui-window.png) | 480×352 | 2026-12-11 | BrowserWindow with an inline page: <p> label + <button>; shown on ready-to-show, then two requestAnimationFrame callbac… |
| JavaScript | Electron 45.7.0, Node.js | ui-list | [javascript--gui-electron--ui-list.png](shots/darwin-arm64-apple-m4/javascript--gui-electron--ui-list.png) | 480×672 | 2026-12-11 | an HTML <select size> list box (Chromium's standard list control) filled through a DocumentFragment of Option elements;… |
| JavaScript | Electron 45.7.0, Node.js | biz-desktop | [javascript--gui-electron--biz-desktop.png](shots/darwin-arm64-apple-m4/javascript--gui-electron--biz-desktop.png) | 800×632 | 2026-12-11 | <select size> list + <input>/<textarea>/checkbox form in an inline page, values set and read back through executeJavaSc… |
| JavaScript | Electron 45.7.0, Node.js | photo-edit | [javascript--gui-electron--photo-edit.png](shots/darwin-arm64-apple-m4/javascript--gui-electron--photo-edit.png) | 640×392 | 2026-12-11 | integer image maths in the main process (as the standard-library source); the crop is shown 1:1 in a <canvas> (putImage… |
| JavaScript | sharp 0.35.6, Bun | photo-edit | [javascript--image-sharp-bun--photo-edit.png](shots/darwin-arm64-apple-m4/javascript--image-sharp-bun--photo-edit.png) | 640×392 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| JavaScript | sharp 0.35.6, Deno | photo-edit | [javascript--image-sharp-deno--photo-edit.png](shots/darwin-arm64-apple-m4/javascript--image-sharp-deno--photo-edit.png) | 640×392 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| JavaScript | sharp 0.35.6, Node.js | photo-edit | [javascript--image-sharp-node--photo-edit.png](shots/darwin-arm64-apple-m4/javascript--image-sharp-node--photo-edit.png) | 640×392 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| JavaScript | axios 1.22.0, Bun | biz-desktop | [javascript--net-axios-bun--biz-desktop.png](shots/darwin-arm64-apple-m4/javascript--net-axios-bun--biz-desktop.png) | 800×632 | 2026-12-11 | axios instance (node:http adapter) for GET /customers and customer A's PUT; the rest as the standard-library source |
| JavaScript | axios 1.22.0, Deno | biz-desktop | [javascript--net-axios-deno--biz-desktop.png](shots/darwin-arm64-apple-m4/javascript--net-axios-deno--biz-desktop.png) | 800×632 | 2026-12-11 | axios instance (node:http adapter) for GET /customers and customer A's PUT; the rest as the standard-library source |
| JavaScript | axios 1.22.0, Node.js | biz-desktop | [javascript--net-axios-node--biz-desktop.png](shots/darwin-arm64-apple-m4/javascript--net-axios-node--biz-desktop.png) | 800×632 | 2026-12-11 | axios instance (node:http adapter) for GET /customers and customer A's PUT; the rest as the standard-library source |
| JavaScript | Node.js | ui-window | [javascript--ui-window.png](shots/darwin-arm64-apple-m4/javascript--ui-window.png) | 480×352 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| JavaScript | Node.js | ui-list | [javascript--ui-list.png](shots/darwin-arm64-apple-m4/javascript--ui-list.png) | 480×672 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING, redraw off) on Windows, Ap… |
| JavaScript | Node.js | biz-desktop | [javascript--biz-desktop.png](shots/darwin-arm64-apple-m4/javascript--biz-desktop.png) | 800×632 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView (bou… |
| JavaScript | Node.js | photo-edit | [javascript--photo-edit.png](shots/darwin-arm64-apple-m4/javascript--photo-edit.png) | 640×392 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| TypeScript | Bun | ui-window | [typescript--bun--ui-window.png](shots/darwin-arm64-apple-m4/typescript--bun--ui-window.png) | 480×352 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| TypeScript | Bun | ui-list | [typescript--bun--ui-list.png](shots/darwin-arm64-apple-m4/typescript--bun--ui-list.png) | 480×672 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING, redraw off) on Windows, Ap… |
| TypeScript | Bun | biz-desktop | [typescript--bun--biz-desktop.png](shots/darwin-arm64-apple-m4/typescript--bun--biz-desktop.png) | 800×632 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView (bou… |
| TypeScript | Bun | photo-edit | [typescript--bun--photo-edit.png](shots/darwin-arm64-apple-m4/typescript--bun--photo-edit.png) | 640×392 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| TypeScript | Deno | ui-window | [typescript--deno--ui-window.png](shots/darwin-arm64-apple-m4/typescript--deno--ui-window.png) | 480×352 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| TypeScript | Deno | ui-list | [typescript--deno--ui-list.png](shots/darwin-arm64-apple-m4/typescript--deno--ui-list.png) | 480×672 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING, redraw off) on Windows, Ap… |
| TypeScript | Deno | biz-desktop | [typescript--deno--biz-desktop.png](shots/darwin-arm64-apple-m4/typescript--deno--biz-desktop.png) | 800×632 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView (bou… |
| TypeScript | Deno | photo-edit | [typescript--deno--photo-edit.png](shots/darwin-arm64-apple-m4/typescript--deno--photo-edit.png) | 640×392 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| TypeScript | Electron 45.7.0, Node.js | ui-window | [typescript--gui-electron--ui-window.png](shots/darwin-arm64-apple-m4/typescript--gui-electron--ui-window.png) | 480×352 | 2026-12-11 | BrowserWindow with an inline page: <p> label + <button>; shown on ready-to-show, then two requestAnimationFrame callbac… |
| TypeScript | Electron 45.7.0, Node.js | ui-list | [typescript--gui-electron--ui-list.png](shots/darwin-arm64-apple-m4/typescript--gui-electron--ui-list.png) | 480×672 | 2026-12-11 | an HTML <select size> list box (Chromium's standard list control) filled through a DocumentFragment of Option elements;… |
| TypeScript | Electron 45.7.0, Node.js | biz-desktop | [typescript--gui-electron--biz-desktop.png](shots/darwin-arm64-apple-m4/typescript--gui-electron--biz-desktop.png) | 800×632 | 2026-12-11 | <select size> list + <input>/<textarea>/checkbox form in an inline page, values set and read back through executeJavaSc… |
| TypeScript | Electron 45.7.0, Node.js | photo-edit | [typescript--gui-electron--photo-edit.png](shots/darwin-arm64-apple-m4/typescript--gui-electron--photo-edit.png) | 640×392 | 2026-12-11 | integer image maths in the main process (as the standard-library source); the crop is shown 1:1 in a <canvas> (putImage… |
| TypeScript | sharp 0.35.6, Bun | photo-edit | [typescript--image-sharp-bun--photo-edit.png](shots/darwin-arm64-apple-m4/typescript--image-sharp-bun--photo-edit.png) | 640×392 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| TypeScript | sharp 0.35.6, Deno | photo-edit | [typescript--image-sharp-deno--photo-edit.png](shots/darwin-arm64-apple-m4/typescript--image-sharp-deno--photo-edit.png) | 640×392 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| TypeScript | sharp 0.35.6, Node.js | photo-edit | [typescript--image-sharp-node--photo-edit.png](shots/darwin-arm64-apple-m4/typescript--image-sharp-node--photo-edit.png) | 640×392 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| TypeScript | axios 1.22.0, Bun | biz-desktop | [typescript--net-axios-bun--biz-desktop.png](shots/darwin-arm64-apple-m4/typescript--net-axios-bun--biz-desktop.png) | 800×632 | 2026-12-11 | axios instance (node:http adapter) for GET /customers and customer A's PUT; the rest as the standard-library source |
| TypeScript | axios 1.22.0, Deno | biz-desktop | [typescript--net-axios-deno--biz-desktop.png](shots/darwin-arm64-apple-m4/typescript--net-axios-deno--biz-desktop.png) | 800×632 | 2026-12-11 | axios instance (node:http adapter) for GET /customers and customer A's PUT; the rest as the standard-library source |
| TypeScript | axios 1.22.0, Node.js | biz-desktop | [typescript--net-axios-node--biz-desktop.png](shots/darwin-arm64-apple-m4/typescript--net-axios-node--biz-desktop.png) | 800×632 | 2026-12-11 | axios instance (node:http adapter) for GET /customers and customer A's PUT; the rest as the standard-library source |
| TypeScript | Node.js (type stripping) | ui-window | [typescript--ui-window.png](shots/darwin-arm64-apple-m4/typescript--ui-window.png) | 480×352 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| TypeScript | Node.js (type stripping) | ui-list | [typescript--ui-list.png](shots/darwin-arm64-apple-m4/typescript--ui-list.png) | 480×672 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING, redraw off) on Windows, Ap… |
| TypeScript | Node.js (type stripping) | biz-desktop | [typescript--biz-desktop.png](shots/darwin-arm64-apple-m4/typescript--biz-desktop.png) | 800×632 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView (bou… |
| TypeScript | Node.js (type stripping) | photo-edit | [typescript--photo-edit.png](shots/darwin-arm64-apple-m4/typescript--photo-edit.png) | 640×392 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| Common Lisp | McCLIM (Quicklisp 2026-11-29, CLX backend), SBCL image | ui-window | [lisp--gui-mcclim--ui-window.png](shots/darwin-arm64-apple-m4/lisp--gui-mcclim--ui-window.png) | 480×342 | 2026-12-11 | application frame with a LABEL-PANE and a PUSH-BUTTON; the frame's own top-level function dispatches events until the l… |
| Common Lisp | McCLIM (Quicklisp 2026-11-29, CLX backend), SBCL image | ui-list | [lisp--gui-mcclim--ui-list.png](shots/darwin-arm64-apple-m4/lisp--gui-mcclim--ui-list.png) | 480×662 | 2026-12-11 | LIST-PANE gadget given all items at once (measures every item's width, draws only the visible rows); value set to the m… |
| Common Lisp | McCLIM (Quicklisp 2026-11-29, CLX backend), SBCL image | biz-desktop | [lisp--gui-mcclim--biz-desktop.png](shots/darwin-arm64-apple-m4/lisp--gui-mcclim--biz-desktop.png) | 853×492 | 2026-12-11 | LIST-PANE, TEXT-FIELDs, TOGGLE-BUTTON, TEXT-EDITOR, PUSH-BUTTON; SBCL has no HTTP client, so both customers use the std… |
| Common Lisp | McCLIM (Quicklisp 2026-11-29, CLX backend), SBCL image | photo-edit | [lisp--gui-mcclim--photo-edit.png](shots/darwin-arm64-apple-m4/lisp--gui-mcclim--photo-edit.png) | 640×382 | 2026-12-11 | stdlib integer maths; the crop as a CLIME:IMAGE-PATTERN (ARGB array) drawn 1:1 with DRAW-PATTERN*, centre pixel read ba… |
| Common Lisp | opticl 20220220-git ⚠ (Quicklisp 2026-11-29), SBCL image | photo-edit | [lisp--image-opticl--photo-edit.png](shots/darwin-arm64-apple-m4/lisp--image-opticl--photo-edit.png) | 640×392 | 2026-12-11 | opticl decodes (READ-PNM-FILE) and crops (CROP-IMAGE); stdlib integer maths on the image's storage vector; hand-written… |
| Common Lisp | Dexador (Quicklisp 2026-11-29) + SB-ALIEN GUI, SBCL image | biz-desktop | [lisp--net-dexador--biz-desktop.png](shots/darwin-arm64-apple-m4/lisp--net-dexador--biz-desktop.png) | 800×632 | 2026-12-11 | Quicklisp releases from build/quicklisp, dist pinned to 2026-11-29. Dexador loads the customer list and sends customer … |
| Common Lisp | SBCL executable image | ui-window | [lisp--sbcl-image--ui-window.png](shots/darwin-arm64-apple-m4/lisp--sbcl-image--ui-window.png) | 480×352 | 2026-12-11 | tier 3 through SBCL's SB-ALIEN FFI: Win32 user32/gdi32 on Windows, Xlib on Linux, AppKit via the Objective-C runtime on… |
| Common Lisp | SBCL executable image | ui-list | [lisp--sbcl-image--ui-list.png](shots/darwin-arm64-apple-m4/lisp--sbcl-image--ui-list.png) | 480×672 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 LISTBOX on Windows, NSTableView with Cocoa bindings via the Objective-C runtime on macOS |
| Common Lisp | SBCL executable image | biz-desktop | [lisp--sbcl-image--biz-desktop.png](shots/darwin-arm64-apple-m4/lisp--sbcl-image--biz-desktop.png) | 800×632 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 LISTBOX, EDIT and BUTTON controls; AppKit NSTableView (Cocoa bindings), NSTextField, NSB… |
| Common Lisp | SBCL executable image | photo-edit | [lisp--sbcl-image--photo-edit.png](shots/darwin-arm64-apple-m4/lisp--sbcl-image--photo-edit.png) | 640×392 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 DIB section shown by a SS_BITMAP STATIC control, Xlib XImage + XPutImage on Linux, NSBit… |
| Common Lisp | SBCL --script | ui-window | [lisp--ui-window.png](shots/darwin-arm64-apple-m4/lisp--ui-window.png) | 480×352 | 2026-12-11 | tier 3 through SBCL's SB-ALIEN FFI: Win32 user32/gdi32 on Windows, Xlib on Linux, AppKit via the Objective-C runtime on… |
| Common Lisp | SBCL --script | ui-list | [lisp--ui-list.png](shots/darwin-arm64-apple-m4/lisp--ui-list.png) | 480×672 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 LISTBOX on Windows, NSTableView with Cocoa bindings via the Objective-C runtime on macOS |
| Common Lisp | SBCL --script | biz-desktop | [lisp--biz-desktop.png](shots/darwin-arm64-apple-m4/lisp--biz-desktop.png) | 800×632 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 LISTBOX, EDIT and BUTTON controls; AppKit NSTableView (Cocoa bindings), NSTextField, NSB… |
| Common Lisp | SBCL --script | photo-edit | [lisp--photo-edit.png](shots/darwin-arm64-apple-m4/lisp--photo-edit.png) | 640×392 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 DIB section shown by a SS_BITMAP STATIC control, Xlib XImage + XPutImage on Linux, NSBit… |
| Haskell | GHC -O2 | ui-window | [haskell--ui-window.png](shots/darwin-arm64-apple-m4/haskell--ui-window.png) | 480×352 | 2026-12-11 | tier 3 through the FFI in base: Win32 user32/gdi32 on Windows, Xlib (dlopen) on Linux, AppKit via the Objective-C runti… |
| Haskell | GHC -O2 | ui-list | [haskell--ui-list.png](shots/darwin-arm64-apple-m4/haskell--ui-list.png) | 480×672 | 2026-12-11 | tier 3 through the FFI in base: Win32 LISTBOX on Windows, NSTableView with Cocoa bindings via the Objective-C runtime o… |
| Haskell | GHC -O2 | biz-desktop | [haskell--biz-desktop.png](shots/darwin-arm64-apple-m4/haskell--biz-desktop.png) | 800×632 | 2026-12-11 | tier 3 through the FFI in base: Win32 LISTBOX/EDIT/BUTTON controls on Windows, NSTableView + NSTextField/NSTextView/NSB… |
| Haskell | GHC -O2 | photo-edit | [haskell--photo-edit.png](shots/darwin-arm64-apple-m4/haskell--photo-edit.png) | 640×392 | 2026-12-11 | tier 3 through the FFI in base: Win32 DIB section shown by a SS_BITMAP STATIC control, Xlib XImage + XPutImage on Linux… |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | ui-window | [haskell--gui-gi-gtk4--ui-window.png](shots/darwin-arm64-apple-m4/haskell--gui-gi-gtk4--ui-window.png) | 480×352 | 2026-12-11 | GtkWindow + GLib's default main context driven directly (no GtkApplication); painted = the window's GdkFrameClock after… |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | ui-list | [haskell--gui-gi-gtk4--ui-list.png](shots/darwin-arm64-apple-m4/haskell--gui-gi-gtk4--ui-list.png) | 480×672 | 2026-12-11 | GtkWindow + GLib's default main context driven directly (no GtkApplication); painted = the window's GdkFrameClock after… |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | biz-desktop | [haskell--gui-gi-gtk4--biz-desktop.png](shots/darwin-arm64-apple-m4/haskell--gui-gi-gtk4--biz-desktop.png) | 800×632 | 2026-12-11 | GtkWindow + GLib's default main context driven directly (no GtkApplication); painted = the window's GdkFrameClock after… |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | photo-edit | [haskell--gui-gi-gtk4--photo-edit.png](shots/darwin-arm64-apple-m4/haskell--gui-gi-gtk4--photo-edit.png) | 640×392 | 2026-12-11 | GtkWindow + GLib's default main context driven directly (no GtkApplication); painted = the window's GdkFrameClock after… |
| Haskell | http-client 0.7.19 (last release over a year ago), GHC -O2 (cabal) | biz-desktop | [haskell--net-http-client--biz-desktop.png](shots/darwin-arm64-apple-m4/haskell--net-http-client--biz-desktop.png) | 800×632 | 2026-12-11 | biz-desktop with http-client (one Manager, httpLbs) for GET /customers and PUT A, the pool keeping the connection alive… |
| Python | CPython | ui-window | [python--ui-window.png](shots/darwin-arm64-apple-m4/python--ui-window.png) | 480×352 | 2026-12-11 | tkinter (bundled with the python.org installers; python3-tk on Debian/Ubuntu) |
| Python | CPython | ui-list | [python--ui-list.png](shots/darwin-arm64-apple-m4/python--ui-list.png) | 480×672 | 2026-12-11 | tkinter Listbox |
| Python | CPython | biz-desktop | [python--biz-desktop.png](shots/darwin-arm64-apple-m4/python--biz-desktop.png) | 800×632 | 2026-12-11 | tkinter Listbox/Entry/Checkbutton/Text; urllib.request for the HTTP client path, socket for the raw path |
| Python | CPython | photo-edit | [python--photo-edit.png](shots/darwin-arm64-apple-m4/python--photo-edit.png) | 640×392 | 2026-12-11 | tkinter PhotoImage (Tk's PPM reader) for display and pixel read-back; bytes.translate for the tone curve, separable blu… |
| Python | CPython + ctypes (OS GUI API) | ui-window | [python--ctypes--ui-window.png](shots/darwin-arm64-apple-m4/python--ctypes--ui-window.png) | 480×352 | 2026-12-11 | GUI tier 3 without tkinter: the OS windowing API through the standard-library ctypes FFI. Windows: Win32 user32 STATIC/… |
| Python | CPython + ctypes (OS GUI API) | ui-list | [python--ctypes--ui-list.png](shots/darwin-arm64-apple-m4/python--ctypes--ui-list.png) | 480×672 | 2026-12-11 | GUI tier 3 without tkinter: the OS windowing API through the standard-library ctypes FFI. Windows: Win32 user32 STATIC/… |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | ui-window | [python--gui-pyside6--ui-window.png](shots/darwin-arm64-apple-m4/python--gui-pyside6--ui-window.png) | 480×352 | 2026-12-11 | QWidget + QLabel + QPushButton; first paint = the window's first QEvent.Paint, then a zero-time QTimer |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | ui-list | [python--gui-pyside6--ui-list.png](shots/darwin-arm64-apple-m4/python--gui-pyside6--ui-list.png) | 480×672 | 2026-12-11 | QListWidget.addItems (bulk), setUniformItemSizes(True) |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | biz-desktop | [python--gui-pyside6--biz-desktop.png](shots/darwin-arm64-apple-m4/python--gui-pyside6--biz-desktop.png) | 800×632 | 2026-12-11 | QListWidget, QLineEdit, QCheckBox, QPlainTextEdit; urllib.request for customer A, socket for customer B (as the stdlib … |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | photo-edit | [python--gui-pyside6--photo-edit.png](shots/darwin-arm64-apple-m4/python--gui-pyside6--photo-edit.png) | 640×392 | 2026-12-11 | the stdlib row's pixel maths; Qt's PPM reader (QImage.fromData) for display in a QLabel, centre pixel read from its QPi… |
| Python | Pillow 13.0, CPython | photo-edit | [python--image-pillow--photo-edit.png](shots/darwin-arm64-apple-m4/python--image-pillow--photo-edit.png) | 640×392 | 2026-12-11 | Image.open, Image.point (brightness + contrast table), Image.crop, Image.save; ImageTk.PhotoImage in a tkinter window, … |
| Python | requests 2.34 (HTTP client) + tkinter, CPython | biz-desktop | [python--net-requests--biz-desktop.png](shots/darwin-arm64-apple-m4/python--net-requests--biz-desktop.png) | 800×632 | 2026-12-11 | requests.Session (trust_env off) for GET /customers and customer A's PUT; customer B stays a hand-written HTTP/1.1 exch… |
| PHP | Guzzle 8.7.0, PHP (Zend VM, no JIT) | biz-desktop | [php--net-guzzle--biz-desktop.png](shots/darwin-arm64-apple-m4/php--net-guzzle--biz-desktop.png) | 800×632 | 2026-12-11 | a Guzzle Client (base_uri = the records server) for GET /customers and customer A's PUT (json request option); the rest… |
| PHP | PHP (Zend VM, no JIT) | ui-window | [php--ui-window.png](shots/darwin-arm64-apple-m4/php--ui-window.png) | 480×352 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 STATIC + BUTTON on Windows (php_ffi.dll loaded by the run command), Xlib on Linux, A… |
| PHP | PHP (Zend VM, no JIT) | ui-list | [php--ui-list.png](shots/darwin-arm64-apple-m4/php--ui-list.png) | 480×672 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING with WM_SETREDRAW off) on Windows, AppKit NST… |
| PHP | PHP (Zend VM, no JIT) | biz-desktop | [php--biz-desktop.png](shots/darwin-arm64-apple-m4/php--biz-desktop.png) | 800×632 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView bound to an NSArrayCon… |
| PHP | PHP (Zend VM, no JIT) | photo-edit | [php--photo-edit.png](shots/darwin-arm64-apple-m4/php--photo-edit.png) | 640×392 | 2026-12-11 | tier 3 via FFI (raw OS API): a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImage drawn with XPutI… |
| PHP | PHP + OPcache tracing JIT | ui-window | [php--php-jit--ui-window.png](shots/darwin-arm64-apple-m4/php--php-jit--ui-window.png) | 480×352 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 STATIC + BUTTON on Windows (php_ffi.dll loaded by the run command), Xlib on Linux, A… |
| PHP | PHP + OPcache tracing JIT | ui-list | [php--php-jit--ui-list.png](shots/darwin-arm64-apple-m4/php--php-jit--ui-list.png) | 480×672 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING with WM_SETREDRAW off) on Windows, AppKit NST… |
| PHP | PHP + OPcache tracing JIT | biz-desktop | [php--php-jit--biz-desktop.png](shots/darwin-arm64-apple-m4/php--php-jit--biz-desktop.png) | 800×632 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView bound to an NSArrayCon… |
| PHP | PHP + OPcache tracing JIT | photo-edit | [php--php-jit--photo-edit.png](shots/darwin-arm64-apple-m4/php--php-jit--photo-edit.png) | 640×392 | 2026-12-11 | tier 3 via FFI (raw OS API): a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImage drawn with XPutI… |
| Perl | Prima 1.78 (CPAN), perl | ui-window | [perl--gui-prima--ui-window.png](shots/darwin-arm64-apple-m4/perl--gui-prima--ui-window.png) | 480×342 | 2026-12-11 | Prima::MainWindow + Label + Button; painted = first onPaint |
| Perl | Prima 1.78 (CPAN), perl | ui-list | [perl--gui-prima--ui-list.png](shots/darwin-arm64-apple-m4/perl--gui-prima--ui-list.png) | 480×662 | 2026-12-11 | Prima::ListBox, items set in one call (measures every item's width, draws only the visible rows); focusedItem selects a… |
| Perl | Prima 1.78 (CPAN), perl | biz-desktop | [perl--gui-prima--biz-desktop.png](shots/darwin-arm64-apple-m4/perl--gui-prima--biz-desktop.png) | 800×622 | 2026-12-11 | Prima ListBox, InputLine, CheckBox, multi-line Edit; core HTTP::Tiny for A, raw IO::Socket::INET for B; hand-written \G… |
| Perl | Prima 1.78 (CPAN), perl | photo-edit | [perl--gui-prima--photo-edit.png](shots/darwin-arm64-apple-m4/perl--gui-prima--photo-edit.png) | 640×382 | 2026-12-11 | integer maths in Perl (tone curve via tr///, separable blur on packed rows); shown as a Prima::Image painted 1:1, centr… |
| Perl | libwww-perl 6.83 (LWP::UserAgent) + Prima 1.78 (CPAN), perl | biz-desktop | [perl--net-lwp--biz-desktop.png](shots/darwin-arm64-apple-m4/perl--net-lwp--biz-desktop.png) | 800×622 | 2026-12-11 | LWP::UserAgent (keep-alive) for the list load and customer A, raw IO::Socket::INET for B; Prima window as in gui-prima |
| R | magick 2.9.1 (CRAN, ImageMagick) + tcltk, Rscript | photo-edit | [r--image-magick--photo-edit.png](shots/darwin-arm64-apple-m4/r--image-magick--photo-edit.png) | 640×392 | 2026-12-11 | CRAN packages from build/R-lib (Posit Package Manager snapshot of 2026-12-09). magick decodes the PPM, crops (photo-edi… |
| R | httr2 1.3.0 (CRAN) + tcltk, Rscript | biz-desktop | [r--net-httr2--biz-desktop.png](shots/darwin-arm64-apple-m4/r--net-httr2--biz-desktop.png) | 800×632 | 2026-12-11 | CRAN packages from build/R-lib (Posit Package Manager snapshot of 2026-12-09). httr2 loads the customer list and sends … |
| R | Rscript | ui-window | [r--ui-window.png](shots/darwin-arm64-apple-m4/r--ui-window.png) | 480×352 | 2026-12-11 | GUI tier 1: tcltk (Tk), part of base R |
| R | Rscript | ui-list | [r--ui-list.png](shots/darwin-arm64-apple-m4/r--ui-list.png) | 480×672 | 2026-12-11 | GUI tier 1: tcltk listbox, bulk insert in one call |
| R | Rscript | biz-desktop | [r--biz-desktop.png](shots/darwin-arm64-apple-m4/r--biz-desktop.png) | 800×632 | 2026-12-11 | GUI tier 1: tcltk. Base R's HTTP client (url(), libcurl) can only GET, so it loads the list; customer A's PUT and both … |
| R | Rscript | photo-edit | [r--photo-edit.png](shots/darwin-arm64-apple-m4/r--photo-edit.png) | 640×392 | 2026-12-11 | GUI tier 1: tcltk photo image (image create photo -data <PPM bytes>, pixel read back with get); vectorised integer math… |

### linux-wsl2-x86-64-intel-core-i9-14900kf

| Language | Variant | Task | Screenshot | Size | Captured | Toolkit |
|---|---|---|---|---|---|---|
| x86-64 Assembly | NASM elf64 + gcc link | ui-window | [asm--nasm-elf64--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/asm--nasm-elf64--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3 (raw OS windowing API): Win32 STATIC + BUTTON controls on Windows; Xlib child windows on Linux |
| x86-64 Assembly | NASM elf64 + gcc link | photo-edit | [asm--nasm-elf64--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/asm--nasm-elf64--photo-edit.png) | 640×360 | 2026-12-11 | integer image maths in assembly; Win32 DIB section in a SS_BITMAP STATIC control / Xlib XImage via dlopen; pixel read b… |
| C | Clang -O2 | ui-window | [c--clang--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/c--clang--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3: Win32 user32/gdi32 on Windows, AppKit via the Objective-C runtime C API on macOS, Xlib on Linux |
| C | Clang -O2 | photo-edit | [c--clang--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/c--clang--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 3: Win32 DIB section on Windows, AppKit NSBitmapImageRep in an NSImageView via the Objective-C runtime C API o… |
| C | GCC -O2 | ui-window | [c--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/c--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3: Win32 user32/gdi32 on Windows, AppKit via the Objective-C runtime C API on macOS, Xlib on Linux |
| C | GCC -O2 | photo-edit | [c--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/c--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 3: Win32 DIB section on Windows, AppKit NSBitmapImageRep in an NSImageView via the Objective-C runtime C API o… |
| C | GTK 4 (system package), -O2 | ui-window | [c--gui-gtk4--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/c--gui-gtk4--ui-window.png) | 480×320 | 2026-12-11 | GTK 4 from the OS packages (MSYS2 UCRT64 on Windows, Homebrew on macOS, the distro on Linux), not counted in the artifa… |
| C | GTK 4 (system package), -O2 | ui-list | capture-failed: the captured image is blank | — | 2026-12-11 | GtkListView over a GtkStringList: GTK has the list control that Xlib lacks, so this row covers Linux too |
| C | GTK 4 (system package), -O2 | biz-desktop | [c--gui-gtk4--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/c--gui-gtk4--biz-desktop.png) | 800×600 | 2026-12-11 | GtkListView, GtkEntry, GtkCheckButton, GtkTextView; hand-written HTTP/1.1 over GIO sockets for both customers (GTK has … |
| C | GTK 4 (system package), -O2 | photo-edit | [c--gui-gtk4--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/c--gui-gtk4--photo-edit.png) | 640×360 | 2026-12-11 | GTK 4 from the OS packages (MSYS2 UCRT64 on Windows, Homebrew on macOS, the distro on Linux), not counted in the artifa… |
| C | libvips (system package), -O2 | photo-edit | [c--image-libvips--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/c--image-libvips--photo-edit.png) | 640×360 | 2026-12-11 | photo-edit: every image step is libvips (ppmload; brightness+contrast as one vips_maplut table; vips_conv with the 5x5 … |
| C++ | clang++ -O2 | ui-window | [cpp--clang--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/cpp--clang--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3: Win32 user32/gdi32 on Windows, AppKit via the Objective-C runtime C API on macOS, Xlib on Linux |
| C++ | clang++ -O2 | photo-edit | [cpp--clang--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/cpp--clang--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 3 as in ui-window: Win32 DIB section / AppKit NSBitmapImageRep via the objc runtime / Xlib XImage |
| C++ | g++ -O2 | ui-window | [cpp--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/cpp--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3: Win32 user32/gdi32 on Windows, AppKit via the Objective-C runtime C API on macOS, Xlib on Linux |
| C++ | g++ -O2 | photo-edit | [cpp--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/cpp--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 3 as in ui-window: Win32 DIB section / AppKit NSBitmapImageRep via the objc runtime / Xlib XImage |
| C++ | Qt 6.12.1 Widgets, g++ -O2 | ui-window | no-window: no viewable X11 window titled "Bench" | — | 2026-12-11 | Qt 6.12.1 qtbase prebuilt by the Qt Company, installed into build/qt by languages/cpp/deps/install.sh (aqtinstall 3.3.0… |
| C++ | Qt 6.12.1 Widgets, g++ -O2 | ui-list | no-window: no viewable X11 window titled "Bench List" | — | 2026-12-11 | QListView + QStringListModel (uniformItemSizes): Qt has the list control that Xlib lacks, so this row covers Linux too |
| C++ | Qt 6.12.1 Widgets, g++ -O2 | biz-desktop | no-window: no viewable X11 window titled "Customers" | — | 2026-12-11 | Qt Widgets form; QNetworkAccessManager for customer A, raw HTTP/1.1 over QTcpSocket for customer B. Covers Linux too |
| C++ | Qt 6.12.1 Widgets, g++ -O2 | photo-edit | no-window: no viewable X11 window titled "Photo" | — | 2026-12-11 | Qt 6.12.1 qtbase prebuilt by the Qt Company, installed into build/qt by languages/cpp/deps/install.sh (aqtinstall 3.3.0… |
| C++ | OpenCV 5.1.0, -O2 | photo-edit | [cpp--image-opencv--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/cpp--image-opencv--photo-edit.png) | 640×360 | 2026-12-11 | image: cv::imread (PPM decoder), grayscale by hand (the spec's integer weights; cv::cvtColor rounds differently), cv::b… |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | ui-window | no-window: no viewable X11 window titled "Bench" | — | 2026-12-11 | egui is immediate mode: texts are read back from the widgets' AccessKit nodes (AccessKit is switched on), window titles… |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | ui-list | no-window: no viewable X11 window titled "Bench List" | — | 2026-12-11 | egui is immediate mode: texts are read back from the widgets' AccessKit nodes (AccessKit is switched on), window titles… |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | biz-desktop | no-window: no viewable X11 window titled "Customers" | — | 2026-12-11 | egui is immediate mode: texts are read back from the widgets' AccessKit nodes (AccessKit is switched on), window titles… |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | photo-edit | no-window: no viewable X11 window titled "Photo" | — | 2026-12-11 | egui is immediate mode: texts are read back from the widgets' AccessKit nodes (AccessKit is switched on), window titles… |
| Rust | image-rs 0.25.10 (image crate, pnm codec only), cargo --release | photo-edit | [rust--image-rs--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/rust--image-rs--photo-edit.png) | 640×360 | 2026-12-11 | The image crate decodes the PPM (load_from_memory_with_format, into an RgbImage) and photo-edit crops with imageops::cr… |
| Rust | rustc -C opt-level=3 (= cargo --release) | ui-window | [rust--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/rust--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3: hand-written FFI to Win32 user32 (Windows), Xlib (Linux) and AppKit via the Objective-C runtime (macOS) |
| Rust | rustc -C opt-level=3 (= cargo --release) | photo-edit | [rust--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/rust--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 3: Win32 DIB section BitBlt-ed in WM_PAINT (Windows), Xlib XImage + XPutImage (Linux), AppKit NSBitmapImageRep… |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | ui-window | [rust--rustc-lto--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/rust--rustc-lto--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3: hand-written FFI to Win32 user32 (Windows), Xlib (Linux) and AppKit via the Objective-C runtime (macOS) |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | photo-edit | [rust--rustc-lto--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/rust--rustc-lto--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 3: Win32 DIB section BitBlt-ed in WM_PAINT (Windows), Xlib XImage + XPutImage (Linux), AppKit NSBitmapImageRep… |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | ui-window | [go--gui-fyne--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/go--gui-fyne--ui-window.png) | 480×320 | 2026-12-11 | Window + Label + Button in a VBox; first paint = the first call of a transparent canvas.Raster's generator (the GL pain… |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | ui-list | [go--gui-fyne--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/go--gui-fyne--ui-list.png) | 480×640 | 2026-12-11 | widget.List, Fyne's standard (virtual) list: Length/CreateItem/UpdateItem callbacks over the lines; values read back th… |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | biz-desktop | [go--gui-fyne--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/go--gui-fyne--biz-desktop.png) | 800×600 | 2026-12-11 | widget.List, Entry, Check, multi-line Entry, Button, Label in an HSplit; net/http Client for customer A and net.Dial fo… |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | photo-edit | [go--gui-fyne--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/go--gui-fyne--photo-edit.png) | 640×360 | 2026-12-11 | the stdlib row's pixel maths; the crop shown as a canvas.Image (image.NRGBA, original size, pixel scaling); centre pixe… |
| Swift | swiftc -O | ui-window | [swift--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/swift--ui-window.png) | 480×320 | 2026-12-11 | AppKit on macOS (tier 2); Win32 STATIC + BUTTON via the toolchain's WinSDK module on Windows (tier 3); Xlib child windo… |
| Swift | swiftc -O | photo-edit | [swift--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/swift--photo-edit.png) | 640×360 | 2026-12-11 | lookup table + separable exact-sum blur over unsafe buffer pointers; shown with AppKit NSBitmapImageRep in an NSImageVi… |
| Swift | swiftc -O -static-stdlib | ui-window | [swift--swiftc-static--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/swift--swiftc-static--ui-window.png) | 480×320 | 2026-12-11 | AppKit on macOS (tier 2); Win32 STATIC + BUTTON via the toolchain's WinSDK module on Windows (tier 3); Xlib child windo… |
| Swift | swiftc -O -static-stdlib | photo-edit | [swift--swiftc-static--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/swift--swiftc-static--photo-edit.png) | 640×360 | 2026-12-11 | lookup table + separable exact-sum blur over unsafe buffer pointers; shown with AppKit NSBitmapImageRep in an NSImageVi… |
| Objective-C | clang -O2 + GNUstep Base | ui-window | [objc--gnustep--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/objc--gnustep--ui-window.png) | 480×320 | 2026-12-11 | AppKit (tier 2): Apple AppKit on macOS, GNUstep GUI on Linux |
| Objective-C | clang -O2 + GNUstep Base | ui-list | [objc--gnustep--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/objc--gnustep--ui-list.png) | 480×640 | 2026-12-11 | AppKit view-based NSTableView with a data source (tier 2): Apple AppKit on macOS, GNUstep GUI on Linux |
| Objective-C | clang -O2 + GNUstep Base | biz-desktop | [objc--gnustep--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/objc--gnustep--biz-desktop.png) | 800×600 | 2026-12-11 | NSURLConnection sendSynchronousRequest (the HTTP client API both Foundations share; NSURLSession needs blocks, which GN… |
| Objective-C | clang -O2 + GNUstep Base | photo-edit | [objc--gnustep--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/objc--gnustep--photo-edit.png) | 640×360 | 2026-12-11 | lookup table + separable exact-sum blur in C; shown with AppKit (tier 2: Apple AppKit on macOS, GNUstep GUI on Linux) a… |
| Fortran | GNU Fortran -O2 | ui-window | [fortran--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/fortran--ui-window.png) | 480×320 | 2026-12-11 | tier 3 through bind(C): Win32 user32/gdi32 on Windows, Xlib on Linux, AppKit via the Objective-C runtime (dlopen) on ma… |
| Fortran | GNU Fortran -O2 | photo-edit | [fortran--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/fortran--photo-edit.png) | 640×360 | 2026-12-11 | tier 3 through bind(C): Win32 DIB section shown by a SS_BITMAP STATIC control on Windows, Xlib XImage + XPutImage on Li… |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-window | [csharp--gui-avalonia--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/csharp--gui-avalonia--ui-window.png) | 480×320 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-list | [csharp--gui-avalonia--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/csharp--gui-avalonia--ui-list.png) | 480×640 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | biz-desktop | [csharp--gui-avalonia--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/csharp--gui-avalonia--biz-desktop.png) | 800×600 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | photo-edit | [csharp--gui-avalonia--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/csharp--gui-avalonia--photo-edit.png) | 640×360 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-window | [vb--gui-avalonia--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/vb--gui-avalonia--ui-window.png) | 480×320 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-list | [vb--gui-avalonia--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/vb--gui-avalonia--ui-list.png) | 480×640 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | biz-desktop | [vb--gui-avalonia--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/vb--gui-avalonia--biz-desktop.png) | 800×600 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | photo-edit | [vb--gui-avalonia--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/vb--gui-avalonia--photo-edit.png) | 640×360 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Java | AWT, OpenJDK HotSpot | ui-window | [java--awt--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/java--awt--ui-window.png) | 414×253 | 2026-12-11 |  |
| Java | AWT, OpenJDK HotSpot | ui-list | [java--awt--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/java--awt--ui-list.png) | 414×573 | 2026-12-11 |  |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | ui-window | [java--gui-javafx--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/java--gui-javafx--ui-window.png) | 480×320 | 2026-12-11 | JavaFX controls (Stage/Scene, Label, Button, ListView over an ObservableList, TextField/CheckBox/TextArea in a GridPane… |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | ui-list | [java--gui-javafx--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/java--gui-javafx--ui-list.png) | 480×640 | 2026-12-11 | JavaFX controls (Stage/Scene, Label, Button, ListView over an ObservableList, TextField/CheckBox/TextArea in a GridPane… |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | biz-desktop | [java--gui-javafx--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/java--gui-javafx--biz-desktop.png) | 800×600 | 2026-12-11 | JavaFX controls (Stage/Scene, Label, Button, ListView over an ObservableList, TextField/CheckBox/TextArea in a GridPane… |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | photo-edit | [java--gui-javafx--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/java--gui-javafx--photo-edit.png) | 640×360 | 2026-12-11 | JavaFX controls (Stage/Scene, Label, Button, ListView over an ObservableList, TextField/CheckBox/TextArea in a GridPane… |
| Java | OpenJDK HotSpot | ui-window | [java--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/java--ui-window.png) | 480×320 | 2026-12-11 | Swing (javax.swing, ships with the JDK): GUI tier 1 on Windows, macOS and Linux; the awt variant uses plain AWT (java.a… |
| Java | OpenJDK HotSpot | ui-list | [java--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/java--ui-list.png) | 480×640 | 2026-12-11 | Swing JList + DefaultListModel.addAll (tier 1); awt variant: java.awt.List filled before its peer exists (no addAll or … |
| Java | OpenJDK HotSpot | biz-desktop | [java--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/java--biz-desktop.png) | 800×600 | 2026-12-11 | Swing (tier 1): JList + DefaultListModel, JTextField/JCheckBox/JTextArea form; java.net.http.HttpClient (HTTP/1.1) for … |
| Java | OpenJDK HotSpot | photo-edit | [java--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/java--photo-edit.png) | 640×360 | 2026-12-11 | Swing (tier 1): java.awt.image.BufferedImage (TYPE_INT_RGB) painted 1:1 by a JComponent; centre pixel read back with Bu… |
| Java | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, OpenJDK HotSpot | photo-edit | [java--image-twelvemonkeys--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/java--image-twelvemonkeys--photo-edit.png) | 640×360 | 2026-12-11 | Decode only: ImageIO.read (TwelveMonkeys PNMImageReader) into a BufferedImage, Raster.getPixels for the RGB samples. Gr… |
| Java | OkHttp 5.5, Swing, OpenJDK HotSpot | biz-desktop | [java--net-okhttp--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/java--net-okhttp--biz-desktop.png) | 800×600 | 2026-12-11 | OkHttpClient + Call.execute (synchronous) for GET /customers and customer A's PUT; java.net.Socket with a hand-written … |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | ui-window | [kotlin--awt--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/kotlin--awt--ui-window.png) | 414×253 | 2026-12-11 |  |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | ui-list | [kotlin--awt--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/kotlin--awt--ui-list.png) | 414×573 | 2026-12-11 |  |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | ui-window | [kotlin--gui-compose--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/kotlin--gui-compose--ui-window.png) | 414×253 | 2026-12-11 | Compose Desktop (Skia through skiko, drawn into an AWT window): Material Text/Button/TextField/Checkbox, LazyColumn as … |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | ui-list | [kotlin--gui-compose--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/kotlin--gui-compose--ui-list.png) | 414×573 | 2026-12-11 | Compose Desktop (Skia through skiko, drawn into an AWT window): Material Text/Button/TextField/Checkbox, LazyColumn as … |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | biz-desktop | [kotlin--gui-compose--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/kotlin--gui-compose--biz-desktop.png) | 734×533 | 2026-12-11 | Compose Desktop (Skia through skiko, drawn into an AWT window): Material Text/Button/TextField/Checkbox, LazyColumn as … |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | photo-edit | [kotlin--gui-compose--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/kotlin--gui-compose--photo-edit.png) | 574×293 | 2026-12-11 | Compose Desktop (Skia through skiko, drawn into an AWT window): Material Text/Button/TextField/Checkbox, LazyColumn as … |
| Kotlin | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, Kotlin/JVM (HotSpot) | photo-edit | [kotlin--image-twelvemonkeys--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/kotlin--image-twelvemonkeys--photo-edit.png) | 640×360 | 2026-12-11 | Decode only: ImageIO.read (TwelveMonkeys PNMImageReader) into a BufferedImage, Raster.getPixels for the RGB samples. Gr… |
| Kotlin | Kotlin/JVM (HotSpot) | ui-window | [kotlin--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/kotlin--ui-window.png) | 480×320 | 2026-12-11 | Swing (javax.swing, part of the JDK = Kotlin/JVM's platform library): GUI tier 1 on Windows, macOS and Linux; the awt v… |
| Kotlin | Kotlin/JVM (HotSpot) | ui-list | [kotlin--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/kotlin--ui-list.png) | 480×640 | 2026-12-11 | Swing JList + DefaultListModel.addAll (tier 1); awt variant: java.awt.List filled before its peer exists (no addAll or … |
| Kotlin | Kotlin/JVM (HotSpot) | biz-desktop | [kotlin--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/kotlin--biz-desktop.png) | 800×600 | 2026-12-11 | Swing (tier 1): JList + DefaultListModel, JTextField/JCheckBox/JTextArea form; JDK java.net.http.HttpClient (HTTP/1.1) … |
| Kotlin | Kotlin/JVM (HotSpot) | photo-edit | [kotlin--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/kotlin--photo-edit.png) | 640×360 | 2026-12-11 | Swing (tier 1): java.awt.image.BufferedImage (TYPE_INT_RGB) painted 1:1 by a JComponent; centre pixel read back with Bu… |
| Kotlin | OkHttp 5.5, Swing, Kotlin/JVM (HotSpot) | biz-desktop | [kotlin--net-okhttp--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/kotlin--net-okhttp--biz-desktop.png) | 800×600 | 2026-12-11 | OkHttpClient + Call.execute (synchronous) for GET /customers and customer A's PUT; java.net.Socket with a hand-written … |
| JavaScript | Bun | ui-window | [javascript--bun--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--bun--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| JavaScript | Bun | photo-edit | [javascript--bun--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--bun--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| JavaScript | Deno | ui-window | [javascript--deno--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--deno--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| JavaScript | Deno | photo-edit | [javascript--deno--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--deno--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| JavaScript | Electron 45.7.0, Node.js | ui-window | [javascript--gui-electron--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--gui-electron--ui-window.png) | 480×320 | 2026-12-11 | BrowserWindow with an inline page: <p> label + <button>; shown on ready-to-show, then two requestAnimationFrame callbac… |
| JavaScript | Electron 45.7.0, Node.js | ui-list | [javascript--gui-electron--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--gui-electron--ui-list.png) | 480×640 | 2026-12-11 | an HTML <select size> list box (Chromium's standard list control) filled through a DocumentFragment of Option elements;… |
| JavaScript | Electron 45.7.0, Node.js | biz-desktop | [javascript--gui-electron--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--gui-electron--biz-desktop.png) | 800×600 | 2026-12-11 | <select size> list + <input>/<textarea>/checkbox form in an inline page, values set and read back through executeJavaSc… |
| JavaScript | Electron 45.7.0, Node.js | photo-edit | [javascript--gui-electron--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--gui-electron--photo-edit.png) | 640×360 | 2026-12-11 | integer image maths in the main process (as the standard-library source); the crop is shown 1:1 in a <canvas> (putImage… |
| JavaScript | sharp 0.35.6, Bun | photo-edit | [javascript--image-sharp-bun--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--image-sharp-bun--photo-edit.png) | 640×360 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| JavaScript | sharp 0.35.6, Deno | photo-edit | [javascript--image-sharp-deno--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--image-sharp-deno--photo-edit.png) | 640×360 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| JavaScript | sharp 0.35.6, Node.js | photo-edit | [javascript--image-sharp-node--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--image-sharp-node--photo-edit.png) | 640×360 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| JavaScript | Node.js | ui-window | [javascript--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| JavaScript | Node.js | photo-edit | [javascript--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/javascript--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| TypeScript | Bun | ui-window | [typescript--bun--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--bun--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| TypeScript | Bun | photo-edit | [typescript--bun--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--bun--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| TypeScript | Deno | ui-window | [typescript--deno--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--deno--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| TypeScript | Deno | photo-edit | [typescript--deno--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--deno--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| TypeScript | Electron 45.7.0, Node.js | ui-window | [typescript--gui-electron--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--gui-electron--ui-window.png) | 480×320 | 2026-12-11 | BrowserWindow with an inline page: <p> label + <button>; shown on ready-to-show, then two requestAnimationFrame callbac… |
| TypeScript | Electron 45.7.0, Node.js | ui-list | [typescript--gui-electron--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--gui-electron--ui-list.png) | 480×640 | 2026-12-11 | an HTML <select size> list box (Chromium's standard list control) filled through a DocumentFragment of Option elements;… |
| TypeScript | Electron 45.7.0, Node.js | biz-desktop | [typescript--gui-electron--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--gui-electron--biz-desktop.png) | 800×600 | 2026-12-11 | <select size> list + <input>/<textarea>/checkbox form in an inline page, values set and read back through executeJavaSc… |
| TypeScript | Electron 45.7.0, Node.js | photo-edit | [typescript--gui-electron--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--gui-electron--photo-edit.png) | 640×360 | 2026-12-11 | integer image maths in the main process (as the standard-library source); the crop is shown 1:1 in a <canvas> (putImage… |
| TypeScript | sharp 0.35.6, Bun | photo-edit | [typescript--image-sharp-bun--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--image-sharp-bun--photo-edit.png) | 640×360 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| TypeScript | sharp 0.35.6, Deno | photo-edit | [typescript--image-sharp-deno--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--image-sharp-deno--photo-edit.png) | 640×360 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| TypeScript | sharp 0.35.6, Node.js | photo-edit | [typescript--image-sharp-node--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--image-sharp-node--photo-edit.png) | 640×360 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| TypeScript | Node.js (type stripping) | ui-window | [typescript--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| TypeScript | Node.js (type stripping) | photo-edit | [typescript--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/typescript--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| Common Lisp | McCLIM (Quicklisp 2026-11-29, CLX backend), SBCL image | ui-window | [lisp--gui-mcclim--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/lisp--gui-mcclim--ui-window.png) | 480×320 | 2026-12-11 | application frame with a LABEL-PANE and a PUSH-BUTTON; the frame's own top-level function dispatches events until the l… |
| Common Lisp | McCLIM (Quicklisp 2026-11-29, CLX backend), SBCL image | ui-list | [lisp--gui-mcclim--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/lisp--gui-mcclim--ui-list.png) | 480×640 | 2026-12-11 | LIST-PANE gadget given all items at once (measures every item's width, draws only the visible rows); value set to the m… |
| Common Lisp | McCLIM (Quicklisp 2026-11-29, CLX backend), SBCL image | biz-desktop | [lisp--gui-mcclim--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/lisp--gui-mcclim--biz-desktop.png) | 800×600 | 2026-12-11 | LIST-PANE, TEXT-FIELDs, TOGGLE-BUTTON, TEXT-EDITOR, PUSH-BUTTON; SBCL has no HTTP client, so both customers use the std… |
| Common Lisp | McCLIM (Quicklisp 2026-11-29, CLX backend), SBCL image | photo-edit | [lisp--gui-mcclim--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/lisp--gui-mcclim--photo-edit.png) | 640×360 | 2026-12-11 | stdlib integer maths; the crop as a CLIME:IMAGE-PATTERN (ARGB array) drawn 1:1 with DRAW-PATTERN*, centre pixel read ba… |
| Common Lisp | opticl 20220220-git ⚠ (Quicklisp 2026-11-29), SBCL image | photo-edit | [lisp--image-opticl--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/lisp--image-opticl--photo-edit.png) | 640×360 | 2026-12-11 | opticl decodes (READ-PNM-FILE) and crops (CROP-IMAGE); stdlib integer maths on the image's storage vector; hand-written… |
| Common Lisp | SBCL executable image | ui-window | [lisp--sbcl-image--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/lisp--sbcl-image--ui-window.png) | 480×320 | 2026-12-11 | tier 3 through SBCL's SB-ALIEN FFI: Win32 user32/gdi32 on Windows, Xlib on Linux, AppKit via the Objective-C runtime on… |
| Common Lisp | SBCL executable image | photo-edit | [lisp--sbcl-image--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/lisp--sbcl-image--photo-edit.png) | 640×360 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 DIB section shown by a SS_BITMAP STATIC control, Xlib XImage + XPutImage on Linux, NSBit… |
| Common Lisp | SBCL --script | ui-window | [lisp--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/lisp--ui-window.png) | 480×320 | 2026-12-11 | tier 3 through SBCL's SB-ALIEN FFI: Win32 user32/gdi32 on Windows, Xlib on Linux, AppKit via the Objective-C runtime on… |
| Common Lisp | SBCL --script | photo-edit | [lisp--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/lisp--photo-edit.png) | 640×360 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 DIB section shown by a SS_BITMAP STATIC control, Xlib XImage + XPutImage on Linux, NSBit… |
| Haskell | GHC -O2 | ui-window | [haskell--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/haskell--ui-window.png) | 480×320 | 2026-12-11 | tier 3 through the FFI in base: Win32 user32/gdi32 on Windows, Xlib (dlopen) on Linux, AppKit via the Objective-C runti… |
| Haskell | GHC -O2 | photo-edit | [haskell--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/haskell--photo-edit.png) | 640×360 | 2026-12-11 | tier 3 through the FFI in base: Win32 DIB section shown by a SS_BITMAP STATIC control, Xlib XImage + XPutImage on Linux… |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | ui-window | [haskell--gui-gi-gtk4--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/haskell--gui-gi-gtk4--ui-window.png) | 480×320 | 2026-12-11 | GtkWindow + GLib's default main context driven directly (no GtkApplication); painted = the window's GdkFrameClock after… |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | ui-list | [haskell--gui-gi-gtk4--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/haskell--gui-gi-gtk4--ui-list.png) | 480×640 | 2026-12-11 | GtkWindow + GLib's default main context driven directly (no GtkApplication); painted = the window's GdkFrameClock after… |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | biz-desktop | [haskell--gui-gi-gtk4--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/haskell--gui-gi-gtk4--biz-desktop.png) | 800×600 | 2026-12-11 | GtkWindow + GLib's default main context driven directly (no GtkApplication); painted = the window's GdkFrameClock after… |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | photo-edit | [haskell--gui-gi-gtk4--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/haskell--gui-gi-gtk4--photo-edit.png) | 640×360 | 2026-12-11 | GtkWindow + GLib's default main context driven directly (no GtkApplication); painted = the window's GdkFrameClock after… |
| Python | CPython | ui-window | [python--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/python--ui-window.png) | 480×320 | 2026-12-11 | tkinter (bundled with the python.org installers; python3-tk on Debian/Ubuntu) |
| Python | CPython | ui-list | [python--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/python--ui-list.png) | 480×640 | 2026-12-11 | tkinter Listbox |
| Python | CPython | biz-desktop | [python--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/python--biz-desktop.png) | 800×600 | 2026-12-11 | tkinter Listbox/Entry/Checkbutton/Text; urllib.request for the HTTP client path, socket for the raw path |
| Python | CPython | photo-edit | [python--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/python--photo-edit.png) | 640×360 | 2026-12-11 | tkinter PhotoImage (Tk's PPM reader) for display and pixel read-back; bytes.translate for the tone curve, separable blu… |
| Python | CPython + ctypes (OS GUI API) | ui-window | [python--ctypes--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/python--ctypes--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 3 without tkinter: Xlib (libX11) through the standard-library ctypes FFI; the label and button are child windo… |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | ui-window | no-window: no viewable X11 window titled "Bench" | — | 2026-12-11 | QWidget + QLabel + QPushButton; first paint = the window's first QEvent.Paint, then a zero-time QTimer |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | ui-list | no-window: no viewable X11 window titled "Bench List" | — | 2026-12-11 | QListWidget.addItems (bulk), setUniformItemSizes(True) |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | biz-desktop | no-window: no viewable X11 window titled "Customers" | — | 2026-12-11 | QListWidget, QLineEdit, QCheckBox, QPlainTextEdit; urllib.request for customer A, socket for customer B (as the stdlib … |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | photo-edit | no-window: no viewable X11 window titled "Photo" | — | 2026-12-11 | the stdlib row's pixel maths; Qt's PPM reader (QImage.fromData) for display in a QLabel, centre pixel read from its QPi… |
| Python | Pillow 13.0, CPython | photo-edit | [python--image-pillow--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/python--image-pillow--photo-edit.png) | 640×360 | 2026-12-11 | Image.open, Image.point (brightness + contrast table), Image.crop, Image.save; ImageTk.PhotoImage in a tkinter window, … |
| Python | requests 2.34 (HTTP client) + tkinter, CPython | biz-desktop | [python--net-requests--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/python--net-requests--biz-desktop.png) | 800×600 | 2026-12-11 | requests.Session (trust_env off) for GET /customers and customer A's PUT; customer B stays a hand-written HTTP/1.1 exch… |
| PHP | Imagick 3.8.1 ⚠ (Ubuntu: 3.7.0), PHP (Zend VM, no JIT) | photo-edit | [php--image-imagick--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/php--image-imagick--photo-edit.png) | 640×360 | 2026-12-11 | ImageMagick decodes the PPM, crops (cropImage + setImagePage) and writes the output PPM; tone table and separable Gauss… |
| PHP | PHP (Zend VM, no JIT) | ui-window | [php--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/php--ui-window.png) | 480×320 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 STATIC + BUTTON on Windows (php_ffi.dll loaded by the run command), Xlib on Linux, A… |
| PHP | PHP (Zend VM, no JIT) | photo-edit | [php--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/php--photo-edit.png) | 640×360 | 2026-12-11 | tier 3 via FFI (raw OS API): a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImage drawn with XPutI… |
| PHP | PHP + OPcache tracing JIT | ui-window | [php--php-jit--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/php--php-jit--ui-window.png) | 480×320 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 STATIC + BUTTON on Windows (php_ffi.dll loaded by the run command), Xlib on Linux, A… |
| PHP | PHP + OPcache tracing JIT | photo-edit | [php--php-jit--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/php--php-jit--photo-edit.png) | 640×360 | 2026-12-11 | tier 3 via FFI (raw OS API): a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImage drawn with XPutI… |
| Perl | Prima 1.78 (CPAN), perl | ui-window | [perl--gui-prima--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/perl--gui-prima--ui-window.png) | 480×320 | 2026-12-11 | Prima::MainWindow + Label + Button; painted = first onPaint |
| Perl | Prima 1.78 (CPAN), perl | ui-list | [perl--gui-prima--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/perl--gui-prima--ui-list.png) | 480×640 | 2026-12-11 | Prima::ListBox, items set in one call (measures every item's width, draws only the visible rows); focusedItem selects a… |
| Perl | Prima 1.78 (CPAN), perl | biz-desktop | [perl--gui-prima--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/perl--gui-prima--biz-desktop.png) | 800×600 | 2026-12-11 | Prima ListBox, InputLine, CheckBox, multi-line Edit; core HTTP::Tiny for A, raw IO::Socket::INET for B; hand-written \G… |
| Perl | Prima 1.78 (CPAN), perl | photo-edit | [perl--gui-prima--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/perl--gui-prima--photo-edit.png) | 640×360 | 2026-12-11 | integer maths in Perl (tone curve via tr///, separable blur on packed rows); shown as a Prima::Image painted 1:1, centr… |
| Perl | libwww-perl 6.83 (LWP::UserAgent) + Prima 1.78 (CPAN), perl | biz-desktop | [perl--net-lwp--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/perl--net-lwp--biz-desktop.png) | 800×600 | 2026-12-11 | LWP::UserAgent (keep-alive) for the list load and customer A, raw IO::Socket::INET for B; Prima window as in gui-prima |
| R | magick 2.9.1 (CRAN, ImageMagick) + tcltk, Rscript | photo-edit | [r--image-magick--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/r--image-magick--photo-edit.png) | 640×360 | 2026-12-11 | CRAN packages from build/R-lib (Posit Package Manager snapshot of 2026-12-09). magick decodes the PPM, crops (photo-edi… |
| R | httr2 1.3.0 (CRAN) + tcltk, Rscript | biz-desktop | [r--net-httr2--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/r--net-httr2--biz-desktop.png) | 800×600 | 2026-12-11 | CRAN packages from build/R-lib (Posit Package Manager snapshot of 2026-12-09). httr2 loads the customer list and sends … |
| R | Rscript | ui-window | [r--ui-window.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/r--ui-window.png) | 480×320 | 2026-12-11 | GUI tier 1: tcltk (Tk), part of base R |
| R | Rscript | ui-list | [r--ui-list.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/r--ui-list.png) | 480×640 | 2026-12-11 | GUI tier 1: tcltk listbox, bulk insert in one call |
| R | Rscript | biz-desktop | [r--biz-desktop.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/r--biz-desktop.png) | 800×600 | 2026-12-11 | GUI tier 1: tcltk. Base R's HTTP client (url(), libcurl) can only GET, so it loads the list; customer A's PUT and both … |
| R | Rscript | photo-edit | [r--photo-edit.png](shots/linux-wsl2-x86-64-intel-core-i9-14900kf/r--photo-edit.png) | 640×360 | 2026-12-11 | GUI tier 1: tcltk photo image (image create photo -data <PPM bytes>, pixel read back with get); vectorised integer math… |

### windows-x86-64-intel-core-i9-14900kf

| Language | Variant | Task | Screenshot | Size | Captured | Toolkit |
|---|---|---|---|---|---|---|
| x86-64 Assembly | NASM win64 + gcc link | ui-window | [asm--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/asm--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3 (raw OS windowing API): Win32 STATIC + BUTTON controls on Windows; Xlib child windows on Linux |
| x86-64 Assembly | NASM win64 + gcc link | ui-list | [asm--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/asm--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX filled with LB_ADDSTRING (redraw off, LB_INITSTORAGE) |
| x86-64 Assembly | NASM win64 + gcc link | biz-desktop | [asm--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/asm--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX/EDIT/STATIC/check box through the W functions (UTF-8 <-> UTF-16 with MultiByteToWideChar); Wi… |
| x86-64 Assembly | NASM win64 + gcc link | photo-edit | [asm--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/asm--photo-edit.png) | 642×392 | 2026-12-11 | integer image maths in assembly; Win32 DIB section in a SS_BITMAP STATIC control / Xlib XImage via dlopen; pixel read b… |
| C | Clang -O2 (MSVC target) | ui-window | [c--clang--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/c--clang--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3: Win32 user32/gdi32 on Windows, AppKit via the Objective-C runtime C API on macOS, Xlib on Linux |
| C | Clang -O2 (MSVC target) | ui-list | [c--clang--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/c--clang--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX on Windows, AppKit NSTableView with a runtime-built data source on macOS |
| C | Clang -O2 (MSVC target) | biz-desktop | [c--clang--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/c--clang--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX/EDIT/check box on Windows, AppKit NSTableView/NSTextField/NSTextView via the Objective-C runt… |
| C | Clang -O2 (MSVC target) | photo-edit | [c--clang--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/c--clang--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3: Win32 DIB section on Windows, AppKit NSBitmapImageRep in an NSImageView via the Objective-C runtime C API o… |
| C | GCC -O2 (MinGW-w64, static) | ui-window | [c--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/c--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3: Win32 user32/gdi32 on Windows, AppKit via the Objective-C runtime C API on macOS, Xlib on Linux |
| C | GCC -O2 (MinGW-w64, static) | ui-list | [c--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/c--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX on Windows, AppKit NSTableView with a runtime-built data source on macOS |
| C | GCC -O2 (MinGW-w64, static) | biz-desktop | [c--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/c--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX/EDIT/check box on Windows, AppKit NSTableView/NSTextField/NSTextView via the Objective-C runt… |
| C | GCC -O2 (MinGW-w64, static) | photo-edit | [c--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/c--photo-edit.png) | 642×387 | 2026-12-11 | GUI tier 3: Win32 DIB section on Windows, AppKit NSBitmapImageRep in an NSImageView via the Objective-C runtime C API o… |
| C | GTK 4 (MSYS2 UCRT64), GCC -O2 (MinGW-w64) | ui-window | [c--gui-gtk4--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/c--gui-gtk4--ui-window.png) | 508×349 | 2026-12-11 | GTK 4 from the OS packages (MSYS2 UCRT64 on Windows, Homebrew on macOS, the distro on Linux), not counted in the artifa… |
| C | GTK 4 (MSYS2 UCRT64), GCC -O2 (MinGW-w64) | ui-list | [c--gui-gtk4--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/c--gui-gtk4--ui-list.png) | 508×669 | 2026-12-11 | GtkListView over a GtkStringList: GTK has the list control that Xlib lacks, so this row covers Linux too |
| C | GTK 4 (MSYS2 UCRT64), GCC -O2 (MinGW-w64) | biz-desktop | [c--gui-gtk4--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/c--gui-gtk4--biz-desktop.png) | 828×629 | 2026-12-11 | GtkListView, GtkEntry, GtkCheckButton, GtkTextView; hand-written HTTP/1.1 over GIO sockets for both customers (GTK has … |
| C | GTK 4 (MSYS2 UCRT64), GCC -O2 (MinGW-w64) | photo-edit | [c--gui-gtk4--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/c--gui-gtk4--photo-edit.png) | 668×428 | 2026-12-11 | GTK 4 from the OS packages (MSYS2 UCRT64 on Windows, Homebrew on macOS, the distro on Linux), not counted in the artifa… |
| C | libvips 8.19.0, GCC -O2 (MinGW-w64) | photo-edit | [c--image-libvips--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/c--image-libvips--photo-edit.png) | 642×387 | 2026-12-11 | photo-edit: every image step is libvips (ppmload; brightness+contrast as one vips_maplut table; vips_conv with the 5x5 … |
| C | MSVC /O2 | ui-window | [c--msvc--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/c--msvc--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3: Win32 user32/gdi32 on Windows, AppKit via the Objective-C runtime C API on macOS, Xlib on Linux |
| C | MSVC /O2 | ui-list | [c--msvc--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/c--msvc--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX on Windows, AppKit NSTableView with a runtime-built data source on macOS |
| C | MSVC /O2 | biz-desktop | [c--msvc--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/c--msvc--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX/EDIT/check box on Windows, AppKit NSTableView/NSTextField/NSTextView via the Objective-C runt… |
| C | MSVC /O2 | photo-edit | [c--msvc--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/c--msvc--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3: Win32 DIB section on Windows, AppKit NSBitmapImageRep in an NSImageView via the Objective-C runtime C API o… |
| C | libcurl 8.24.0 (curl-for-win DLL), GCC -O2 (MinGW-w64) | biz-desktop | [c--net-libcurl--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/c--net-libcurl--biz-desktop.png) | 802×632 | 2026-12-11 | stdlib GUI (Win32 / AppKit via the objc runtime) and hand-written HTTP/1.1 for customer B; customer A through libcurl's… |
| C++ | clang++ -O2 (MSVC target) | ui-window | [cpp--clang--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--clang--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3: Win32 user32/gdi32 on Windows, AppKit via the Objective-C runtime C API on macOS, Xlib on Linux |
| C++ | clang++ -O2 (MSVC target) | ui-list | [cpp--clang--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--clang--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX on Windows, AppKit NSTableView with a runtime-built data source on macOS |
| C++ | clang++ -O2 (MSVC target) | biz-desktop | [cpp--clang--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--clang--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX/EDIT/check box on Windows, AppKit NSTableView/NSTextField/NSTextView via the Objective-C runt… |
| C++ | clang++ -O2 (MSVC target) | photo-edit | [cpp--clang--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--clang--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3 as in ui-window: Win32 DIB section / AppKit NSBitmapImageRep via the objc runtime / Xlib XImage |
| C++ | g++ -O2 (MinGW-w64, static) | ui-window | [cpp--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3: Win32 user32/gdi32 on Windows, AppKit via the Objective-C runtime C API on macOS, Xlib on Linux |
| C++ | g++ -O2 (MinGW-w64, static) | ui-list | [cpp--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX on Windows, AppKit NSTableView with a runtime-built data source on macOS |
| C++ | g++ -O2 (MinGW-w64, static) | biz-desktop | [cpp--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX/EDIT/check box on Windows, AppKit NSTableView/NSTextField/NSTextView via the Objective-C runt… |
| C++ | g++ -O2 (MinGW-w64, static) | photo-edit | [cpp--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--photo-edit.png) | 642×387 | 2026-12-11 | GUI tier 3 as in ui-window: Win32 DIB section / AppKit NSBitmapImageRep via the objc runtime / Xlib XImage |
| C++ | Qt 6.12.1 Widgets, MSVC /O2 | ui-window | [cpp--gui-qt--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--gui-qt--ui-window.png) | 482×352 | 2026-12-11 | Qt 6.12.1 qtbase prebuilt by the Qt Company, installed into build/qt by languages/cpp/deps/install.sh (aqtinstall 3.3.0… |
| C++ | Qt 6.12.1 Widgets, MSVC /O2 | ui-list | [cpp--gui-qt--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--gui-qt--ui-list.png) | 482×672 | 2026-12-11 | QListView + QStringListModel (uniformItemSizes): Qt has the list control that Xlib lacks, so this row covers Linux too |
| C++ | Qt 6.12.1 Widgets, MSVC /O2 | biz-desktop | [cpp--gui-qt--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--gui-qt--biz-desktop.png) | 802×632 | 2026-12-11 | Qt Widgets form; QNetworkAccessManager for customer A, raw HTTP/1.1 over QTcpSocket for customer B. Covers Linux too |
| C++ | Qt 6.12.1 Widgets, MSVC /O2 | photo-edit | [cpp--gui-qt--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--gui-qt--photo-edit.png) | 642×392 | 2026-12-11 | Qt 6.12.1 qtbase prebuilt by the Qt Company, installed into build/qt by languages/cpp/deps/install.sh (aqtinstall 3.3.0… |
| C++ | OpenCV 5.1.0, g++ -O2 (MinGW-w64, static) | photo-edit | [cpp--image-opencv--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--image-opencv--photo-edit.png) | 642×387 | 2026-12-11 | image: cv::imread (PPM decoder), grayscale by hand (the spec's integer weights; cv::cvtColor rounds differently), cv::b… |
| C++ | MFC, MSVC /O2 (static) | ui-window | [cpp--mfc--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--mfc--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 2: MFC (Microsoft Foundation Classes), the C++ class library over Win32 that ships with Visual Studio as the o… |
| C++ | MFC, MSVC /O2 (static) | ui-list | [cpp--mfc--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--mfc--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 2: MFC (Microsoft Foundation Classes), the C++ class library over Win32 that ships with Visual Studio as the o… |
| C++ | MSVC /O2 | ui-window | [cpp--msvc--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--msvc--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3: Win32 user32/gdi32 on Windows, AppKit via the Objective-C runtime C API on macOS, Xlib on Linux |
| C++ | MSVC /O2 | ui-list | [cpp--msvc--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--msvc--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX on Windows, AppKit NSTableView with a runtime-built data source on macOS |
| C++ | MSVC /O2 | biz-desktop | [cpp--msvc--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--msvc--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX/EDIT/check box on Windows, AppKit NSTableView/NSTextField/NSTextView via the Objective-C runt… |
| C++ | MSVC /O2 | photo-edit | [cpp--msvc--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--msvc--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3 as in ui-window: Win32 DIB section / AppKit NSBitmapImageRep via the objc runtime / Xlib XImage |
| C++ | cpp-httplib 0.70.0 (client), g++ -O2 (MinGW-w64, static) | biz-desktop | [cpp--net-cpp-httplib--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/cpp--net-cpp-httplib--biz-desktop.png) | 802×632 | 2026-12-11 | Customer A over httplib::Client (a connection per request with Connection: close; no proxy lookup); customer B stays ha… |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | ui-window | [rust--gui-egui--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--gui-egui--ui-window.png) | 482×352 | 2026-12-11 | egui is immediate mode: texts are read back from the widgets' AccessKit nodes (AccessKit is switched on), window titles… |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | ui-list | [rust--gui-egui--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--gui-egui--ui-list.png) | 482×672 | 2026-12-11 | egui is immediate mode: texts are read back from the widgets' AccessKit nodes (AccessKit is switched on), window titles… |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | biz-desktop | [rust--gui-egui--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--gui-egui--biz-desktop.png) | 802×632 | 2026-12-11 | egui is immediate mode: texts are read back from the widgets' AccessKit nodes (AccessKit is switched on), window titles… |
| Rust | eframe/egui 0.38.0 (winit + wgpu), cargo --release | photo-edit | [rust--gui-egui--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--gui-egui--photo-edit.png) | 642×392 | 2026-12-11 | egui is immediate mode: texts are read back from the widgets' AccessKit nodes (AccessKit is switched on), window titles… |
| Rust | image-rs 0.25.10 (image crate, pnm codec only), cargo --release | photo-edit | [rust--image-rs--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--image-rs--photo-edit.png) | 642×392 | 2026-12-11 | The image crate decodes the PPM (load_from_memory_with_format, into an RgbImage) and photo-edit crops with imageops::cr… |
| Rust | reqwest 0.13.5 (blocking, no TLS) for customer A + the std row's Win32/AppKit GUI, cargo --release | biz-desktop | [rust--net-reqwest--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--net-reqwest--biz-desktop.png) | 802×632 | 2026-12-11 | biz-desktop with reqwest::blocking::Client for GET /customers and PUT A (one kept-alive connection); customer B stays t… |
| Rust | rustc -C opt-level=3 (= cargo --release) | ui-window | [rust--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3: hand-written FFI to Win32 user32 (Windows), Xlib (Linux) and AppKit via the Objective-C runtime (macOS) |
| Rust | rustc -C opt-level=3 (= cargo --release) | ui-list | [rust--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX (LB_ADDSTRING, redraw off) on Windows, AppKit NSTableView with a runtime-built data source vi… |
| Rust | rustc -C opt-level=3 (= cargo --release) | biz-desktop | [rust--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX, EDIT, check box (Windows), AppKit NSTableView + NSTextField/NSTextView via the Objective-C r… |
| Rust | rustc -C opt-level=3 (= cargo --release) | photo-edit | [rust--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3: Win32 DIB section BitBlt-ed in WM_PAINT (Windows), Xlib XImage + XPutImage (Linux), AppKit NSBitmapImageRep… |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | ui-window | [rust--rustc-lto--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--rustc-lto--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3: hand-written FFI to Win32 user32 (Windows), Xlib (Linux) and AppKit via the Objective-C runtime (macOS) |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | ui-list | [rust--rustc-lto--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--rustc-lto--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX (LB_ADDSTRING, redraw off) on Windows, AppKit NSTableView with a runtime-built data source vi… |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | biz-desktop | [rust--rustc-lto--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--rustc-lto--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX, EDIT, check box (Windows), AppKit NSTableView + NSTextField/NSTextView via the Objective-C r… |
| Rust | rustc opt-level=3, fat LTO, 1 CGU, panic=abort | photo-edit | [rust--rustc-lto--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/rust--rustc-lto--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3: Win32 DIB section BitBlt-ed in WM_PAINT (Windows), Xlib XImage + XPutImage (Linux), AppKit NSBitmapImageRep… |
| Go | Go (gc) go build | ui-window | [go--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/go--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3: Win32 user32 via the stdlib syscall package (NewLazyDLL, NewCallback), no cgo |
| Go | Go (gc) go build | ui-list | [go--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/go--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX via the stdlib syscall package (LB_ADDSTRING with WM_SETREDRAW off) |
| Go | Go (gc) go build | biz-desktop | [go--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/go--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX, EDIT, check box via the stdlib syscall package; net/http Client for customer A, hand-written… |
| Go | Go (gc) go build | photo-edit | [go--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/go--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3: Win32 via the stdlib syscall package; the image is a 32-bit DIB section (gdi32 CreateDIBSection) BitBlt-ed … |
| Go | Go (gc) -ldflags="-s -w" -trimpath | ui-window | [go--gc-small--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/go--gc-small--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3: Win32 user32 via the stdlib syscall package (NewLazyDLL, NewCallback), no cgo |
| Go | Go (gc) -ldflags="-s -w" -trimpath | ui-list | [go--gc-small--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/go--gc-small--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3: Win32 LISTBOX via the stdlib syscall package (LB_ADDSTRING with WM_SETREDRAW off) |
| Go | Go (gc) -ldflags="-s -w" -trimpath | biz-desktop | [go--gc-small--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/go--gc-small--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3: Win32 LISTBOX, EDIT, check box via the stdlib syscall package; net/http Client for customer A, hand-written… |
| Go | Go (gc) -ldflags="-s -w" -trimpath | photo-edit | [go--gc-small--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/go--gc-small--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3: Win32 via the stdlib syscall package; the image is a 32-bit DIB section (gdi32 CreateDIBSection) BitBlt-ed … |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | ui-window | [go--gui-fyne--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/go--gui-fyne--ui-window.png) | 482×352 | 2026-12-11 | Window + Label + Button in a VBox; first paint = the first call of a transparent canvas.Raster's generator (the GL pain… |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | ui-list | [go--gui-fyne--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/go--gui-fyne--ui-list.png) | 482×672 | 2026-12-11 | widget.List, Fyne's standard (virtual) list: Length/CreateItem/UpdateItem callbacks over the lines; values read back th… |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | biz-desktop | [go--gui-fyne--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/go--gui-fyne--biz-desktop.png) | 802×632 | 2026-12-11 | widget.List, Entry, Check, multi-line Entry, Button, Label in an HSplit; net/http Client for customer A and net.Dial fo… |
| Go | Fyne 2.8 (OpenGL via GLFW, cgo), go build | photo-edit | [go--gui-fyne--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/go--gui-fyne--photo-edit.png) | 642×392 | 2026-12-11 | the stdlib row's pixel maths; the crop shown as a canvas.Image (image.NRGBA, original size, pixel scaling); centre pixe… |
| Swift | swiftc -O | ui-window | [swift--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/swift--ui-window.png) | 482×352 | 2026-12-11 | AppKit on macOS (tier 2); Win32 STATIC + BUTTON via the toolchain's WinSDK module on Windows (tier 3); Xlib child windo… |
| Swift | swiftc -O | ui-list | [swift--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/swift--ui-list.png) | 482×672 | 2026-12-11 | AppKit view-based NSTableView with a data source on macOS (tier 2); Win32 LISTBOX via WinSDK on Windows (LB_INITSTORAGE… |
| Swift | swiftc -O | biz-desktop | [swift--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/swift--biz-desktop.png) | 802×632 | 2026-12-11 | URLSession (FoundationNetworking off Apple platforms) for the list and customer A, OS sockets for customer B; JSONDecod… |
| Swift | swiftc -O | photo-edit | [swift--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/swift--photo-edit.png) | 642×392 | 2026-12-11 | lookup table + separable exact-sum blur over unsafe buffer pointers; shown with AppKit NSBitmapImageRep in an NSImageVi… |
| Swift | swiftc -O -static-stdlib | ui-window | [swift--swiftc-static--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/swift--swiftc-static--ui-window.png) | 482×352 | 2026-12-11 | AppKit on macOS (tier 2); Win32 STATIC + BUTTON via the toolchain's WinSDK module on Windows (tier 3); Xlib child windo… |
| Swift | swiftc -O -static-stdlib | ui-list | [swift--swiftc-static--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/swift--swiftc-static--ui-list.png) | 482×672 | 2026-12-11 | AppKit view-based NSTableView with a data source on macOS (tier 2); Win32 LISTBOX via WinSDK on Windows (LB_INITSTORAGE… |
| Swift | swiftc -O -static-stdlib | biz-desktop | [swift--swiftc-static--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/swift--swiftc-static--biz-desktop.png) | 802×632 | 2026-12-11 | URLSession (FoundationNetworking off Apple platforms) for the list and customer A, OS sockets for customer B; JSONDecod… |
| Swift | swiftc -O -static-stdlib | photo-edit | [swift--swiftc-static--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/swift--swiftc-static--photo-edit.png) | 642×392 | 2026-12-11 | lookup table + separable exact-sum blur over unsafe buffer pointers; shown with AppKit NSBitmapImageRep in an NSImageVi… |
| Fortran | GNU Fortran -O2 | ui-window | [fortran--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/fortran--ui-window.png) | 482×352 | 2026-12-11 | tier 3 through bind(C): Win32 user32/gdi32 on Windows, Xlib on Linux, AppKit via the Objective-C runtime (dlopen) on ma… |
| Fortran | GNU Fortran -O2 | ui-list | [fortran--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/fortran--ui-list.png) | 482×672 | 2026-12-11 | tier 3 through bind(C): Win32 LISTBOX on Windows, NSTableView with Cocoa bindings via the Objective-C runtime on macOS |
| Fortran | GNU Fortran -O2 | biz-desktop | [fortran--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/fortran--biz-desktop.png) | 802×632 | 2026-12-11 | tier 3 through bind(C): Win32 LISTBOX/EDIT/BUTTON controls on Windows, AppKit (NSTableView bound to an NSArrayControlle… |
| Fortran | GNU Fortran -O2 | photo-edit | [fortran--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/fortran--photo-edit.png) | 642×392 | 2026-12-11 | tier 3 through bind(C): Win32 DIB section shown by a SS_BITMAP STATIC control on Windows, Xlib XImage + XPutImage on Li… |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | ui-window | [csharp--aot--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--aot--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 2: Windows Forms (net11.0-windows, UseWindowsForms). Native AOT: works, but WinForms trimming/AOT is not offic… |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | ui-list | [csharp--aot--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--aot--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 2: Windows Forms ListBox, Items.AddRange inside BeginUpdate/EndUpdate |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | biz-desktop | [csharp--aot--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--aot--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 2: Windows Forms ListBox + TextBox/CheckBox form; HttpClient for A, Socket + hand-written HTTP/1.1 for B; sour… |
| C# | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | photo-edit | [csharp--aot--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--aot--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 2: System.Drawing.Bitmap (24bpp, filled via LockBits) in a WinForms PictureBox; centre pixel read back with Bi… |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-window | [csharp--gui-avalonia--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--gui-avalonia--ui-window.png) | 482×352 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-list | [csharp--gui-avalonia--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--gui-avalonia--ui-list.png) | 482×672 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | biz-desktop | [csharp--gui-avalonia--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--gui-avalonia--biz-desktop.png) | 802×632 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| C# | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | photo-edit | [csharp--gui-avalonia--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--gui-avalonia--photo-edit.png) | 642×392 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| C# | Magick.NET-Q8 15.1, .NET 11 (CoreCLR JIT) | photo-edit | [csharp--image-magicknet--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--image-magicknet--photo-edit.png) | 642×392 | 2026-12-11 | Magick.NET decodes the PPM (new MagickImage + GetPixels().ToByteArray), and writes the output PGM/PPM (raw bytes in thr… |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | ui-window | [csharp--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 2: Windows Forms (net11.0-windows, UseWindowsForms). Native AOT: works, but WinForms trimming/AOT is not offic… |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | ui-list | [csharp--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 2: Windows Forms ListBox, Items.AddRange inside BeginUpdate/EndUpdate |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | biz-desktop | [csharp--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 2: Windows Forms ListBox + TextBox/CheckBox form; HttpClient for A, Socket + hand-written HTTP/1.1 for B; sour… |
| C# | .NET 11 (CoreCLR JIT), dotnet build -c Release | photo-edit | [csharp--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 2: System.Drawing.Bitmap (24bpp, filled via LockBits) in a WinForms PictureBox; centre pixel read back with Bi… |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) | ui-window | [csharp--winui3--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--winui3--ui-window.png) | 482×352 | 2026-12-11 | WinUI 3 (Windows App SDK, NuGet), code-only (no XAML). Needs the Windows App Runtime 2.4 installed (winget install Micr… |
| C# | WinUI 3 (Windows App SDK 2.4, unpackaged, framework-dependent), .NET 11 (CoreCLR JIT) | ui-list | [csharp--winui3--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--winui3--ui-list.png) | 482×672 | 2026-12-11 | WinUI 3 (Windows App SDK, NuGet), code-only (no XAML). Needs the Windows App Runtime 2.4 installed (winget install Micr… |
| C# | WPF, .NET 11 (CoreCLR JIT) | ui-window | [csharp--wpf--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--wpf--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 2: WPF, code-only (no XAML). ui-list: ListBox with ItemsSource, UI-virtualized by default (VirtualizingStackPa… |
| C# | WPF, .NET 11 (CoreCLR JIT) | ui-list | [csharp--wpf--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/csharp--wpf--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 2: WPF, code-only (no XAML). ui-list: ListBox with ItemsSource, UI-virtualized by default (VirtualizingStackPa… |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | ui-window | [vb--aot--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--aot--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 2: Windows Forms (net11.0-windows, UseWindowsForms) |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | ui-list | [vb--aot--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--aot--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 2: Windows Forms ListBox, Items.AddRange inside BeginUpdate/EndUpdate |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | biz-desktop | [vb--aot--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--aot--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 2: Windows Forms ListBox + TextBox/CheckBox form; HttpClient for A, Socket + hand-written HTTP/1.1 for B; Json… |
| Visual Basic .NET | .NET 11 Native AOT, dotnet publish -p:PublishAot=true | photo-edit | [vb--aot--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--aot--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 2: System.Drawing.Bitmap (24bpp, filled via LockBits) in a WinForms PictureBox; centre pixel read back with Bi… |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-window | [vb--gui-avalonia--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--gui-avalonia--ui-window.png) | 482×352 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | ui-list | [vb--gui-avalonia--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--gui-avalonia--ui-list.png) | 482×672 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | biz-desktop | [vb--gui-avalonia--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--gui-avalonia--biz-desktop.png) | 802×632 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Visual Basic .NET | Avalonia 12.2 (code-only), .NET 11 (CoreCLR JIT) | photo-edit | [vb--gui-avalonia--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--gui-avalonia--photo-edit.png) | 642×392 | 2026-12-11 | Avalonia runs on Windows, Linux and macOS, so this variant lifts the stdlib row's Windows-only limit (Windows Forms) |
| Visual Basic .NET | Magick.NET-Q8 15.1, .NET 11 (CoreCLR JIT) | photo-edit | [vb--image-magicknet--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--image-magicknet--photo-edit.png) | 642×392 | 2026-12-11 | Magick.NET decodes the PPM (new MagickImage + GetPixels().ToByteArray), and writes the output PGM/PPM (raw bytes in thr… |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | ui-window | [vb--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 2: Windows Forms (net11.0-windows, UseWindowsForms) |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | ui-list | [vb--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 2: Windows Forms ListBox, Items.AddRange inside BeginUpdate/EndUpdate |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | biz-desktop | [vb--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 2: Windows Forms ListBox + TextBox/CheckBox form; HttpClient for A, Socket + hand-written HTTP/1.1 for B; Json… |
| Visual Basic .NET | .NET 11 (CoreCLR JIT), dotnet build -c Release | photo-edit | [vb--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 2: System.Drawing.Bitmap (24bpp, filled via LockBits) in a WinForms PictureBox; centre pixel read back with Bi… |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | ui-window | [vb--wpf--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--wpf--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 2: WPF, code-only (no XAML). ui-list: ListBox with ItemsSource, UI-virtualized by default (VirtualizingStackPa… |
| Visual Basic .NET | WPF, .NET 11 (CoreCLR JIT) | ui-list | [vb--wpf--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/vb--wpf--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 2: WPF, code-only (no XAML). ui-list: ListBox with ItemsSource, UI-virtualized by default (VirtualizingStackPa… |
| Java | AWT, OpenJDK HotSpot | ui-window | [java--awt--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/java--awt--ui-window.png) | 482×352 | 2026-12-11 |  |
| Java | AWT, OpenJDK HotSpot | ui-list | [java--awt--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/java--awt--ui-list.png) | 482×672 | 2026-12-11 |  |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | ui-window | [java--gui-javafx--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/java--gui-javafx--ui-window.png) | 482×352 | 2026-12-11 | JavaFX controls (Stage/Scene, Label, Button, ListView over an ObservableList, TextField/CheckBox/TextArea in a GridPane… |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | ui-list | [java--gui-javafx--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/java--gui-javafx--ui-list.png) | 482×672 | 2026-12-11 | JavaFX controls (Stage/Scene, Label, Button, ListView over an ObservableList, TextField/CheckBox/TextArea in a GridPane… |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | biz-desktop | [java--gui-javafx--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/java--gui-javafx--biz-desktop.png) | 802×632 | 2026-12-11 | JavaFX controls (Stage/Scene, Label, Button, ListView over an ObservableList, TextField/CheckBox/TextArea in a GridPane… |
| Java | JavaFX (OpenJFX 27.0.1), OpenJDK HotSpot | photo-edit | [java--gui-javafx--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/java--gui-javafx--photo-edit.png) | 642×392 | 2026-12-11 | JavaFX controls (Stage/Scene, Label, Button, ListView over an ObservableList, TextField/CheckBox/TextArea in a GridPane… |
| Java | OpenJDK HotSpot | ui-window | [java--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/java--ui-window.png) | 482×352 | 2026-12-11 | Swing (javax.swing, ships with the JDK): GUI tier 1 on Windows, macOS and Linux; the awt variant uses plain AWT (java.a… |
| Java | OpenJDK HotSpot | ui-list | [java--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/java--ui-list.png) | 482×672 | 2026-12-11 | Swing JList + DefaultListModel.addAll (tier 1); awt variant: java.awt.List filled before its peer exists (no addAll or … |
| Java | OpenJDK HotSpot | biz-desktop | [java--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/java--biz-desktop.png) | 802×632 | 2026-12-11 | Swing (tier 1): JList + DefaultListModel, JTextField/JCheckBox/JTextArea form; java.net.http.HttpClient (HTTP/1.1) for … |
| Java | OpenJDK HotSpot | photo-edit | [java--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/java--photo-edit.png) | 642×392 | 2026-12-11 | Swing (tier 1): java.awt.image.BufferedImage (TYPE_INT_RGB) painted 1:1 by a JComponent; centre pixel read back with Bu… |
| Java | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, OpenJDK HotSpot | photo-edit | [java--image-twelvemonkeys--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/java--image-twelvemonkeys--photo-edit.png) | 642×392 | 2026-12-11 | Decode only: ImageIO.read (TwelveMonkeys PNMImageReader) into a BufferedImage, Raster.getPixels for the RGB samples. Gr… |
| Java | OkHttp 5.5, Swing, OpenJDK HotSpot | biz-desktop | [java--net-okhttp--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/java--net-okhttp--biz-desktop.png) | 802×632 | 2026-12-11 | OkHttpClient + Call.execute (synchronous) for GET /customers and customer A's PUT; java.net.Socket with a hand-written … |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | ui-window | [kotlin--awt--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/kotlin--awt--ui-window.png) | 482×352 | 2026-12-11 |  |
| Kotlin | AWT, Kotlin/JVM (HotSpot) | ui-list | [kotlin--awt--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/kotlin--awt--ui-list.png) | 482×672 | 2026-12-11 |  |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | ui-window | [kotlin--gui-compose--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/kotlin--gui-compose--ui-window.png) | 482×352 | 2026-12-11 | Compose Desktop (Skia through skiko, drawn into an AWT window): Material Text/Button/TextField/Checkbox, LazyColumn as … |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | ui-list | [kotlin--gui-compose--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/kotlin--gui-compose--ui-list.png) | 482×672 | 2026-12-11 | Compose Desktop (Skia through skiko, drawn into an AWT window): Material Text/Button/TextField/Checkbox, LazyColumn as … |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | biz-desktop | [kotlin--gui-compose--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/kotlin--gui-compose--biz-desktop.png) | 802×632 | 2026-12-11 | Compose Desktop (Skia through skiko, drawn into an AWT window): Material Text/Button/TextField/Checkbox, LazyColumn as … |
| Kotlin | Compose Multiplatform 1.13 (desktop), Kotlin/JVM (HotSpot) | photo-edit | [kotlin--gui-compose--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/kotlin--gui-compose--photo-edit.png) | 642×392 | 2026-12-11 | Compose Desktop (Skia through skiko, drawn into an AWT window): Material Text/Button/TextField/Checkbox, LazyColumn as … |
| Kotlin | TwelveMonkeys imageio-pnm 3.15 (decode only), Swing, Kotlin/JVM (HotSpot) | photo-edit | [kotlin--image-twelvemonkeys--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/kotlin--image-twelvemonkeys--photo-edit.png) | 642×392 | 2026-12-11 | Decode only: ImageIO.read (TwelveMonkeys PNMImageReader) into a BufferedImage, Raster.getPixels for the RGB samples. Gr… |
| Kotlin | Kotlin/JVM (HotSpot) | ui-window | [kotlin--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/kotlin--ui-window.png) | 482×352 | 2026-12-11 | Swing (javax.swing, part of the JDK = Kotlin/JVM's platform library): GUI tier 1 on Windows, macOS and Linux; the awt v… |
| Kotlin | Kotlin/JVM (HotSpot) | ui-list | [kotlin--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/kotlin--ui-list.png) | 482×672 | 2026-12-11 | Swing JList + DefaultListModel.addAll (tier 1); awt variant: java.awt.List filled before its peer exists (no addAll or … |
| Kotlin | Kotlin/JVM (HotSpot) | biz-desktop | [kotlin--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/kotlin--biz-desktop.png) | 802×632 | 2026-12-11 | Swing (tier 1): JList + DefaultListModel, JTextField/JCheckBox/JTextArea form; JDK java.net.http.HttpClient (HTTP/1.1) … |
| Kotlin | Kotlin/JVM (HotSpot) | photo-edit | [kotlin--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/kotlin--photo-edit.png) | 642×392 | 2026-12-11 | Swing (tier 1): java.awt.image.BufferedImage (TYPE_INT_RGB) painted 1:1 by a JComponent; centre pixel read back with Bu… |
| Kotlin | OkHttp 5.5, Swing, Kotlin/JVM (HotSpot) | biz-desktop | [kotlin--net-okhttp--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/kotlin--net-okhttp--biz-desktop.png) | 802×632 | 2026-12-11 | OkHttpClient + Call.execute (synchronous) for GET /customers and customer A's PUT; java.net.Socket with a hand-written … |
| JavaScript | Bun | ui-window | [javascript--bun--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--bun--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| JavaScript | Bun | ui-list | [javascript--bun--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--bun--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING, redraw off) on Windows, Ap… |
| JavaScript | Bun | biz-desktop | [javascript--bun--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--bun--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView (bou… |
| JavaScript | Bun | photo-edit | [javascript--bun--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--bun--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| JavaScript | Deno | ui-window | [javascript--deno--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--deno--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| JavaScript | Deno | ui-list | [javascript--deno--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--deno--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING, redraw off) on Windows, Ap… |
| JavaScript | Deno | biz-desktop | [javascript--deno--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--deno--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView (bou… |
| JavaScript | Deno | photo-edit | [javascript--deno--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--deno--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| JavaScript | Electron 45.7.0, Node.js | ui-window | [javascript--gui-electron--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--gui-electron--ui-window.png) | 482×352 | 2026-12-11 | BrowserWindow with an inline page: <p> label + <button>; shown on ready-to-show, then two requestAnimationFrame callbac… |
| JavaScript | Electron 45.7.0, Node.js | ui-list | [javascript--gui-electron--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--gui-electron--ui-list.png) | 482×672 | 2026-12-11 | an HTML <select size> list box (Chromium's standard list control) filled through a DocumentFragment of Option elements;… |
| JavaScript | Electron 45.7.0, Node.js | biz-desktop | [javascript--gui-electron--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--gui-electron--biz-desktop.png) | 802×632 | 2026-12-11 | <select size> list + <input>/<textarea>/checkbox form in an inline page, values set and read back through executeJavaSc… |
| JavaScript | Electron 45.7.0, Node.js | photo-edit | [javascript--gui-electron--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--gui-electron--photo-edit.png) | 642×392 | 2026-12-11 | integer image maths in the main process (as the standard-library source); the crop is shown 1:1 in a <canvas> (putImage… |
| JavaScript | sharp 0.35.6, Bun | photo-edit | [javascript--image-sharp-bun--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--image-sharp-bun--photo-edit.png) | 642×392 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| JavaScript | sharp 0.35.6, Deno | photo-edit | [javascript--image-sharp-deno--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--image-sharp-deno--photo-edit.png) | 642×392 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| JavaScript | sharp 0.35.6, Node.js | photo-edit | [javascript--image-sharp-node--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--image-sharp-node--photo-edit.png) | 642×392 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| JavaScript | axios 1.22.0, Bun | biz-desktop | [javascript--net-axios-bun--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--net-axios-bun--biz-desktop.png) | 802×632 | 2026-12-11 | axios instance (node:http adapter) for GET /customers and customer A's PUT; the rest as the standard-library source |
| JavaScript | axios 1.22.0, Deno | biz-desktop | [javascript--net-axios-deno--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--net-axios-deno--biz-desktop.png) | 802×632 | 2026-12-11 | axios instance (node:http adapter) for GET /customers and customer A's PUT; the rest as the standard-library source |
| JavaScript | axios 1.22.0, Node.js | biz-desktop | [javascript--net-axios-node--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--net-axios-node--biz-desktop.png) | 802×632 | 2026-12-11 | axios instance (node:http adapter) for GET /customers and customer A's PUT; the rest as the standard-library source |
| JavaScript | Node.js | ui-window | [javascript--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| JavaScript | Node.js | ui-list | [javascript--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING, redraw off) on Windows, Ap… |
| JavaScript | Node.js | biz-desktop | [javascript--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView (bou… |
| JavaScript | Node.js | photo-edit | [javascript--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/javascript--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| TypeScript | Bun | ui-window | [typescript--bun--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--bun--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| TypeScript | Bun | ui-list | [typescript--bun--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--bun--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING, redraw off) on Windows, Ap… |
| TypeScript | Bun | biz-desktop | [typescript--bun--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--bun--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView (bou… |
| TypeScript | Bun | photo-edit | [typescript--bun--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--bun--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| TypeScript | Deno | ui-window | [typescript--deno--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--deno--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| TypeScript | Deno | ui-list | [typescript--deno--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--deno--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING, redraw off) on Windows, Ap… |
| TypeScript | Deno | biz-desktop | [typescript--deno--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--deno--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView (bou… |
| TypeScript | Deno | photo-edit | [typescript--deno--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--deno--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| TypeScript | Electron 45.7.0, Node.js | ui-window | [typescript--gui-electron--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--gui-electron--ui-window.png) | 482×352 | 2026-12-11 | BrowserWindow with an inline page: <p> label + <button>; shown on ready-to-show, then two requestAnimationFrame callbac… |
| TypeScript | Electron 45.7.0, Node.js | ui-list | [typescript--gui-electron--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--gui-electron--ui-list.png) | 482×672 | 2026-12-11 | an HTML <select size> list box (Chromium's standard list control) filled through a DocumentFragment of Option elements;… |
| TypeScript | Electron 45.7.0, Node.js | biz-desktop | [typescript--gui-electron--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--gui-electron--biz-desktop.png) | 802×632 | 2026-12-11 | <select size> list + <input>/<textarea>/checkbox form in an inline page, values set and read back through executeJavaSc… |
| TypeScript | Electron 45.7.0, Node.js | photo-edit | [typescript--gui-electron--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--gui-electron--photo-edit.png) | 642×392 | 2026-12-11 | integer image maths in the main process (as the standard-library source); the crop is shown 1:1 in a <canvas> (putImage… |
| TypeScript | sharp 0.35.6, Bun | photo-edit | [typescript--image-sharp-bun--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--image-sharp-bun--photo-edit.png) | 642×392 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| TypeScript | sharp 0.35.6, Deno | photo-edit | [typescript--image-sharp-deno--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--image-sharp-deno--photo-edit.png) | 642×392 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| TypeScript | sharp 0.35.6, Node.js | photo-edit | [typescript--image-sharp-node--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--image-sharp-node--photo-edit.png) | 642×392 | 2026-12-11 | sharp on raw RGB: linear(1, 20) for brightness and extract() for the crop (both checked byte-exact); hand-written PPM p… |
| TypeScript | axios 1.22.0, Bun | biz-desktop | [typescript--net-axios-bun--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--net-axios-bun--biz-desktop.png) | 802×632 | 2026-12-11 | axios instance (node:http adapter) for GET /customers and customer A's PUT; the rest as the standard-library source |
| TypeScript | axios 1.22.0, Deno | biz-desktop | [typescript--net-axios-deno--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--net-axios-deno--biz-desktop.png) | 802×632 | 2026-12-11 | axios instance (node:http adapter) for GET /customers and customer A's PUT; the rest as the standard-library source |
| TypeScript | axios 1.22.0, Node.js | biz-desktop | [typescript--net-axios-node--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--net-axios-node--biz-desktop.png) | 802×632 | 2026-12-11 | axios instance (node:http adapter) for GET /customers and customer A's PUT; the rest as the standard-library source |
| TypeScript | Node.js (type stripping) | ui-window | [typescript--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI (node:ffi, Node 26+ experimental, --experimental-ffi; Deno.dlopen, --allo… |
| TypeScript | Node.js (type stripping) | ui-list | [typescript--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING, redraw off) on Windows, Ap… |
| TypeScript | Node.js (type stripping) | biz-desktop | [typescript--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView (bou… |
| TypeScript | Node.js (type stripping) | photo-edit | [typescript--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/typescript--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 3 through the runtime's built-in FFI: a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImag… |
| Common Lisp | opticl 20220220-git ⚠ (Quicklisp 2026-11-29), SBCL image | photo-edit | [lisp--image-opticl--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/lisp--image-opticl--photo-edit.png) | 642×392 | 2026-12-11 | opticl decodes (READ-PNM-FILE) and crops (CROP-IMAGE); stdlib integer maths on the image's storage vector; hand-written… |
| Common Lisp | Dexador (Quicklisp 2026-11-29) + SB-ALIEN GUI, SBCL image | biz-desktop | [lisp--net-dexador--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/lisp--net-dexador--biz-desktop.png) | 802×632 | 2026-12-11 | Quicklisp releases from build/quicklisp, dist pinned to 2026-11-29. Dexador loads the customer list and sends customer … |
| Common Lisp | SBCL executable image | ui-window | [lisp--sbcl-image--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/lisp--sbcl-image--ui-window.png) | 482×352 | 2026-12-11 | tier 3 through SBCL's SB-ALIEN FFI: Win32 user32/gdi32 on Windows, Xlib on Linux, AppKit via the Objective-C runtime on… |
| Common Lisp | SBCL executable image | ui-list | [lisp--sbcl-image--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/lisp--sbcl-image--ui-list.png) | 482×672 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 LISTBOX on Windows, NSTableView with Cocoa bindings via the Objective-C runtime on macOS |
| Common Lisp | SBCL executable image | biz-desktop | [lisp--sbcl-image--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/lisp--sbcl-image--biz-desktop.png) | 802×632 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 LISTBOX, EDIT and BUTTON controls; AppKit NSTableView (Cocoa bindings), NSTextField, NSB… |
| Common Lisp | SBCL executable image | photo-edit | [lisp--sbcl-image--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/lisp--sbcl-image--photo-edit.png) | 642×392 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 DIB section shown by a SS_BITMAP STATIC control, Xlib XImage + XPutImage on Linux, NSBit… |
| Common Lisp | SBCL --script | ui-window | [lisp--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/lisp--ui-window.png) | 482×352 | 2026-12-11 | tier 3 through SBCL's SB-ALIEN FFI: Win32 user32/gdi32 on Windows, Xlib on Linux, AppKit via the Objective-C runtime on… |
| Common Lisp | SBCL --script | ui-list | [lisp--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/lisp--ui-list.png) | 482×672 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 LISTBOX on Windows, NSTableView with Cocoa bindings via the Objective-C runtime on macOS |
| Common Lisp | SBCL --script | biz-desktop | [lisp--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/lisp--biz-desktop.png) | 802×632 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 LISTBOX, EDIT and BUTTON controls; AppKit NSTableView (Cocoa bindings), NSTextField, NSB… |
| Common Lisp | SBCL --script | photo-edit | [lisp--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/lisp--photo-edit.png) | 642×392 | 2026-12-11 | tier 3 through SB-ALIEN: Win32 DIB section shown by a SS_BITMAP STATIC control, Xlib XImage + XPutImage on Linux, NSBit… |
| Haskell | GHC -O2 | ui-window | [haskell--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/haskell--ui-window.png) | 482×352 | 2026-12-11 | tier 3 through the FFI in base: Win32 user32/gdi32 on Windows, Xlib (dlopen) on Linux, AppKit via the Objective-C runti… |
| Haskell | GHC -O2 | ui-list | [haskell--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/haskell--ui-list.png) | 482×672 | 2026-12-11 | tier 3 through the FFI in base: Win32 LISTBOX on Windows, NSTableView with Cocoa bindings via the Objective-C runtime o… |
| Haskell | GHC -O2 | biz-desktop | [haskell--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/haskell--biz-desktop.png) | 802×632 | 2026-12-11 | tier 3 through the FFI in base: Win32 LISTBOX/EDIT/BUTTON controls on Windows, NSTableView + NSTextField/NSTextView/NSB… |
| Haskell | GHC -O2 | photo-edit | [haskell--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/haskell--photo-edit.png) | 642×392 | 2026-12-11 | tier 3 through the FFI in base: Win32 DIB section shown by a SS_BITMAP STATIC control, Xlib XImage + XPutImage on Linux… |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | ui-window | [haskell--gui-gi-gtk4--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/haskell--gui-gi-gtk4--ui-window.png) | 508×349 | 2026-12-11 | GtkWindow + GLib's default main context driven directly (no GtkApplication); painted = the window's GdkFrameClock after… |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | ui-list | [haskell--gui-gi-gtk4--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/haskell--gui-gi-gtk4--ui-list.png) | 508×669 | 2026-12-11 | GtkWindow + GLib's default main context driven directly (no GtkApplication); painted = the window's GdkFrameClock after… |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | biz-desktop | [haskell--gui-gi-gtk4--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/haskell--gui-gi-gtk4--biz-desktop.png) | 828×629 | 2026-12-11 | GtkWindow + GLib's default main context driven directly (no GtkApplication); painted = the window's GdkFrameClock after… |
| Haskell | GTK 4 via gi-gtk4 4.0.13 (haskell-gi), GHC -O2 (cabal) | photo-edit | [haskell--gui-gi-gtk4--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/haskell--gui-gi-gtk4--photo-edit.png) | 668×428 | 2026-12-11 | GtkWindow + GLib's default main context driven directly (no GtkApplication); painted = the window's GdkFrameClock after… |
| Haskell | http-client 0.7.19 (last release over a year ago), GHC -O2 (cabal) | biz-desktop | [haskell--net-http-client--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/haskell--net-http-client--biz-desktop.png) | 802×632 | 2026-12-11 | biz-desktop with http-client (one Manager, httpLbs) for GET /customers and PUT A, the pool keeping the connection alive… |
| Python | CPython | ui-window | [python--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/python--ui-window.png) | 482×352 | 2026-12-11 | tkinter (bundled with the python.org installers; python3-tk on Debian/Ubuntu) |
| Python | CPython | ui-list | [python--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/python--ui-list.png) | 482×672 | 2026-12-11 | tkinter Listbox |
| Python | CPython | biz-desktop | [python--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/python--biz-desktop.png) | 802×632 | 2026-12-11 | tkinter Listbox/Entry/Checkbutton/Text; urllib.request for the HTTP client path, socket for the raw path |
| Python | CPython | photo-edit | [python--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/python--photo-edit.png) | 642×392 | 2026-12-11 | tkinter PhotoImage (Tk's PPM reader) for display and pixel read-back; bytes.translate for the tone curve, separable blu… |
| Python | CPython + ctypes (OS GUI API) | ui-window | [python--ctypes--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/python--ctypes--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 3 without tkinter: the OS windowing API through the standard-library ctypes FFI. Windows: Win32 user32 STATIC/… |
| Python | CPython + ctypes (OS GUI API) | ui-list | [python--ctypes--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/python--ctypes--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 3 without tkinter: the OS windowing API through the standard-library ctypes FFI. Windows: Win32 user32 STATIC/… |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | ui-window | [python--gui-pyside6--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/python--gui-pyside6--ui-window.png) | 482×352 | 2026-12-11 | QWidget + QLabel + QPushButton; first paint = the window's first QEvent.Paint, then a zero-time QTimer |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | ui-list | [python--gui-pyside6--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/python--gui-pyside6--ui-list.png) | 482×672 | 2026-12-11 | QListWidget.addItems (bulk), setUniformItemSizes(True) |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | biz-desktop | [python--gui-pyside6--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/python--gui-pyside6--biz-desktop.png) | 802×632 | 2026-12-11 | QListWidget, QLineEdit, QCheckBox, QPlainTextEdit; urllib.request for customer A, socket for customer B (as the stdlib … |
| Python | PySide6 6.12 (Qt 6 Widgets), CPython | photo-edit | [python--gui-pyside6--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/python--gui-pyside6--photo-edit.png) | 642×392 | 2026-12-11 | the stdlib row's pixel maths; Qt's PPM reader (QImage.fromData) for display in a QLabel, centre pixel read from its QPi… |
| Python | Pillow 13.0, CPython | photo-edit | [python--image-pillow--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/python--image-pillow--photo-edit.png) | 642×392 | 2026-12-11 | Image.open, Image.point (brightness + contrast table), Image.crop, Image.save; ImageTk.PhotoImage in a tkinter window, … |
| Python | requests 2.34 (HTTP client) + tkinter, CPython | biz-desktop | [python--net-requests--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/python--net-requests--biz-desktop.png) | 802×632 | 2026-12-11 | requests.Session (trust_env off) for GET /customers and customer A's PUT; customer B stays a hand-written HTTP/1.1 exch… |
| PHP | Imagick 3.8.1 ⚠ (Ubuntu: 3.7.0), PHP (Zend VM, no JIT) | photo-edit | [php--image-imagick--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/php--image-imagick--photo-edit.png) | 642×392 | 2026-12-11 | ImageMagick decodes the PPM, crops (cropImage + setImagePage) and writes the output PPM; tone table and separable Gauss… |
| PHP | Guzzle 8.7.0, PHP (Zend VM, no JIT) | biz-desktop | [php--net-guzzle--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/php--net-guzzle--biz-desktop.png) | 802×632 | 2026-12-11 | a Guzzle Client (base_uri = the records server) for GET /customers and customer A's PUT (json request option); the rest… |
| PHP | PHP (Zend VM, no JIT) | ui-window | [php--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/php--ui-window.png) | 482×352 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 STATIC + BUTTON on Windows (php_ffi.dll loaded by the run command), Xlib on Linux, A… |
| PHP | PHP (Zend VM, no JIT) | ui-list | [php--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/php--ui-list.png) | 482×672 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING with WM_SETREDRAW off) on Windows, AppKit NST… |
| PHP | PHP (Zend VM, no JIT) | biz-desktop | [php--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/php--biz-desktop.png) | 802×632 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView bound to an NSArrayCon… |
| PHP | PHP (Zend VM, no JIT) | photo-edit | [php--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/php--photo-edit.png) | 642×392 | 2026-12-11 | tier 3 via FFI (raw OS API): a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImage drawn with XPutI… |
| PHP | PHP + OPcache tracing JIT | ui-window | [php--php-jit--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/php--php-jit--ui-window.png) | 482×352 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 STATIC + BUTTON on Windows (php_ffi.dll loaded by the run command), Xlib on Linux, A… |
| PHP | PHP + OPcache tracing JIT | ui-list | [php--php-jit--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/php--php-jit--ui-list.png) | 482×672 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 LISTBOX (LB_INITSTORAGE + LB_ADDSTRING with WM_SETREDRAW off) on Windows, AppKit NST… |
| PHP | PHP + OPcache tracing JIT | biz-desktop | [php--php-jit--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/php--php-jit--biz-desktop.png) | 802×632 | 2026-12-11 | tier 3 via FFI (raw OS API): Win32 LISTBOX + EDIT/BUTTON controls on Windows, AppKit NSTableView bound to an NSArrayCon… |
| PHP | PHP + OPcache tracing JIT | photo-edit | [php--php-jit--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/php--php-jit--photo-edit.png) | 642×392 | 2026-12-11 | tier 3 via FFI (raw OS API): a DIB section in a Win32 STATIC control (SS_BITMAP) on Windows, an XImage drawn with XPutI… |
| Perl | Prima 1.78 (CPAN), perl | ui-window | [perl--gui-prima--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/perl--gui-prima--ui-window.png) | 482×352 | 2026-12-11 | Prima::MainWindow + Label + Button; painted = first onPaint |
| Perl | Prima 1.78 (CPAN), perl | ui-list | [perl--gui-prima--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/perl--gui-prima--ui-list.png) | 482×672 | 2026-12-11 | Prima::ListBox, items set in one call (measures every item's width, draws only the visible rows); focusedItem selects a… |
| Perl | Prima 1.78 (CPAN), perl | biz-desktop | [perl--gui-prima--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/perl--gui-prima--biz-desktop.png) | 802×632 | 2026-12-11 | Prima ListBox, InputLine, CheckBox, multi-line Edit; core HTTP::Tiny for A, raw IO::Socket::INET for B; hand-written \G… |
| Perl | Prima 1.78 (CPAN), perl | photo-edit | [perl--gui-prima--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/perl--gui-prima--photo-edit.png) | 642×392 | 2026-12-11 | integer maths in Perl (tone curve via tr///, separable blur on packed rows); shown as a Prima::Image painted 1:1, centr… |
| Perl | libwww-perl 6.83 (LWP::UserAgent) + Prima 1.78 (CPAN), perl | biz-desktop | [perl--net-lwp--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/perl--net-lwp--biz-desktop.png) | 802×632 | 2026-12-11 | LWP::UserAgent (keep-alive) for the list load and customer A, raw IO::Socket::INET for B; Prima window as in gui-prima |
| R | magick 2.9.1 (CRAN, ImageMagick) + tcltk, Rscript | photo-edit | [r--image-magick--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/r--image-magick--photo-edit.png) | 642×392 | 2026-12-11 | CRAN packages from build/R-lib (Posit Package Manager snapshot of 2026-12-09). magick decodes the PPM, crops (photo-edi… |
| R | httr2 1.3.0 (CRAN) + tcltk, Rscript | biz-desktop | [r--net-httr2--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/r--net-httr2--biz-desktop.png) | 802×632 | 2026-12-11 | CRAN packages from build/R-lib (Posit Package Manager snapshot of 2026-12-09). httr2 loads the customer list and sends … |
| R | Rscript | ui-window | [r--ui-window.png](shots/windows-x86-64-intel-core-i9-14900kf/r--ui-window.png) | 482×352 | 2026-12-11 | GUI tier 1: tcltk (Tk), part of base R |
| R | Rscript | ui-list | [r--ui-list.png](shots/windows-x86-64-intel-core-i9-14900kf/r--ui-list.png) | 482×672 | 2026-12-11 | GUI tier 1: tcltk listbox, bulk insert in one call |
| R | Rscript | biz-desktop | [r--biz-desktop.png](shots/windows-x86-64-intel-core-i9-14900kf/r--biz-desktop.png) | 802×632 | 2026-12-11 | GUI tier 1: tcltk. Base R's HTTP client (url(), libcurl) can only GET, so it loads the list; customer A's PUT and both … |
| R | Rscript | photo-edit | [r--photo-edit.png](shots/windows-x86-64-intel-core-i9-14900kf/r--photo-edit.png) | 642×392 | 2026-12-11 | GUI tier 1: tcltk photo image (image create photo -data <PPM bytes>, pixel read back with get); vectorised integer math… |
