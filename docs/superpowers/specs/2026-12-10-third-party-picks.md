# Third-party variants: pick list for the owner's veto

> **Owner decisions (2026-12-10):** (1) picks whose last release is over 12 months old are kept
> and flagged in the report ("last release over a year ago"); (2) all listed system installs are
> approved on Windows, macOS and WSL; (3) image-processing libraries are **added** (one common pick
> per language, used by the `image` and `photo-edit` tasks, as a fifth need group `image`).


Date: 2026-12-10 · Plan: [2026-12-10-app-workloads.md](../plans/2026-12-10-app-workloads.md) Task 10 Step 1 ·
Policy and scope: [design, "Third-party variants"](2026-12-10-app-workloads-design.md#third-party-variants)

This list gives one pick per language per need group (`web`, `gui`, `data`, `net`, `image`), or "none" with
the reason. Nothing is installed yet. **The owner approves or vetoes each pick and each system
install (last section) before the stage-4 agents start.**

## How the picks were checked

All facts were fetched on 2026-12-10 from the registries, not from memory:

* Versions and release dates: PyPI, npm, crates.io, NuGet, Maven Central (Coursier), Go module proxy
  (deps.dev), Packagist, MetaCPAN, Hackage, CRAN (crandb), LuaRocks, the Quicklisp dist of
  2026-11-29, GitHub releases and tags, and ftp.gnu.org.
* Popularity: registry download counts (PyPI last month via pypistats, npm last week, crates.io
  last 90 days, NuGet total, CRAN last month via cranlogs, Packagist monthly, Hackage last 30 days,
  LuaRocks total, Quicklisp monthly stats for 2025-01, the newest published), MetaCPAN "river"
  (dependent distributions), GitHub stars, and surveys where a registry is ambiguous (JetBrains
  Python 2024, State of Kotlin 2026, State of Haskell 2025).
* Transitive dependency counts were resolved locally in the scratch area, with nothing installed
  into the project: `pip install --dry-run --report`, `npm install --package-lock-only`, `cargo tree`,
  `go list -deps`, `dotnet list package --include-transitive`, `coursier resolve`, a recursive
  Packagist walk, `tools::package_dependencies(recursive=TRUE)` in R, `cabal build --dry-run`, and
  the Quicklisp `systems.txt` graph. The counts exclude the pick itself. They are for the Windows
  host; other OSes differ by a few platform packages.
* **Maintained** means a release after 2025-12-10 (the policy's 12 months). A pick with an older
  release is marked **⚠ age** and listed under borderline picks.

Tasks changed per group (design scope): **web** → biz-web, orders-api, http · **gui** → biz-desktop,
photo-edit, ui-window, ui-list · **data** → json, csv, invoice, log-analyzer, spreadsheet (per row:
only the tasks the library actually changes) · **net** → biz-desktop (API path only) · **image** →
image, photo-edit (per row: only the tasks where the library does a byte-exact step; see
[image](#image-image-processing)).

Data-group task mapping: a JSON library changes `json`; a CSV library changes `csv` and `invoice`
(its inputs are CSV); a regex library changes `log-analyzer`; a dataframe library changes `csv`,
`invoice` and `log-analyzer`; a decimal library changes `invoice`. No picked library changes
`spreadsheet` (a formula engine), so for now no third-party variant runs it.

## Overview

| Language | web | gui | data | net | image |
|---|---|---|---|---|---|
| C | libmicrohttpd | GTK 4 | cJSON ⚠ + PCRE2 | libcurl | libvips ⚑ |
| C++ | cpp-httplib | Qt 6 | nlohmann/json ⚠ + csv-parser | cpp-httplib (client) | OpenCV |
| C# | none (ASP.NET Core is first-party) | Avalonia | CsvHelper | none (HttpClient) | Magick.NET ⚑ |
| VB | none (ASP.NET Core is first-party) | Avalonia (code-only) ⚑ | CsvHelper | none (HttpClient) | Magick.NET ⚑ |
| Java | Spring Boot | JavaFX ⚑ | Jackson + Commons CSV ⚠ | OkHttp ⚑ | TwelveMonkeys imageio-pnm |
| Kotlin | Spring Boot ⚑ | Compose Multiplatform | kotlinx.serialization + kotlin-csv | OkHttp | TwelveMonkeys imageio-pnm |
| JavaScript | Express | Electron ⚑ | csv-parse ⚑ | axios ⚑ | sharp ⚑ |
| TypeScript | Express | Electron ⚑ | csv-parse ⚑ | axios ⚑ | sharp ⚑ |
| Python | FastAPI (+ uvicorn) ⚑ | PySide6 | pandas | requests | Pillow |
| PHP | Laravel ⚑ | none | league/csv | Guzzle | Imagick ⚠ ⚑ |
| Go | Gin | Fyne | shopspring/decimal ⚑ | none (net/http) | none ⚑ |
| Swift | Vapor ⚑ | none | none | Alamofire ⚑ | none |
| Fortran | none | none | json-fortran + csv-fortran | none | none |
| Perl | Mojolicious | Prima ⚑ | JSON::XS + Text::CSV_XS | libwww-perl | Imager |
| x86-64 Assembly | none | none | none | none | none |
| R | plumber ⚑ | none | jsonlite ⚠ + readr + dplyr | httr2 | magick |
| Lua | Pegasus ⚑ | none | lua-cjson + lrexlib-pcre2 + ftcsv ⚠ | LuaSocket ⚠ | none |
| Common Lisp | Hunchentoot ⚠ | McCLIM ⚑ | yason + cl-csv + cl-ppcre ⚠ | Dexador | opticl ⚠ |
| Objective-C | none | none | none | none | none |
| Haskell | Servant (+ Warp) ⚑ | gi-gtk4 | aeson + cassava ⚠ + regex-tdfa | http-client ⚠ | none ⚑ |
| Rust | axum + tokio | egui/eframe ⚑ | serde_json + csv ⚠ + regex + rust_decimal | reqwest ⚑ | image |

⚠ = last release more than 12 months ago (policy borderline). ⚑ = other judgement call (popularity
tie, licence, platform, or a change from the draft table). Both are explained under
[Borderline picks](#borderline-picks-owner-decisions).

Totals: 16 web, 14 gui, 18 data, 15 net and 14 image variants, 77 in all. The "none" cells are listed with
their reasons [below](#none-cells-and-reasons).

---

## web: web framework

Tasks: biz-web, orders-api, http (the `http` task stays a raw stdlib server in the stdlib rows; the
framework variant re-implements it).

| Language | Pick | Version | Licence | Released | Popularity (source) | Project-local install | System install | Transitive deps |
|---|---|---|---|---|---|---|---|---|
| C | libmicrohttpd | 1.0.11 | LGPL-2.1+ (link dynamically) | 2026-11-19 | GNU project, in every major distro; the permissive alternatives are dead: CivetWeb's last release was 2023, and H2O has tagged "no more releases" (mongoose is GPL/commercial) | Windows: GNU `w32-bin` zip unpacked into `build/` | macOS `brew install libmicrohttpd`; Ubuntu `libmicrohttpd-dev` (24.04 ships 1.0.1 — pin the version or build 1.0.11 from source into `build/`) | 0 (GnuTLS is optional, leave it off) |
| C++ | cpp-httplib | 0.70.0 | MIT | 2026-12-05 | 17.0k ★, the most-starred C++ HTTP library (Drogon 14.5k, Crow 5.0k) | header-only; vendor the pinned `httplib.h` into `build/` | none | 0 |
| C# | none | – | – | – | ASP.NET Core ships in the .NET SDK (first-party per the design) | – | – | – |
| VB | none | – | – | – | as C# | – | – | – |
| Java | Spring Boot (`spring-boot-starter-web`, embedded Tomcat) | 4.2.0 | Apache-2.0 | 2026-11-19 | 81.9k ★; the most-used Java framework in JetBrains surveys | Coursier or a Maven/Gradle wrapper into `build/` | none | 39 jars |
| Kotlin | Spring Boot (as Java, plus `kotlin-reflect`; kotlinc's bundled all-open plugin) | 4.2.0 | Apache-2.0 | 2026-11-19 | State of Kotlin 2026: Spring used by 61% of Kotlin back-end developers, Ktor by 51% | as Java | none | 39 jars + kotlin-reflect |
| JavaScript | Express | 5.3.0 | MIT | 2026-10-09 | 225M/week on npm (Hono 123M, Fastify 25M) | `npm ci` in `build/` with a lock file; runs on Node, Deno (`npm:`), Bun | none | 65 |
| TypeScript | Express | 5.3.0 | MIT | 2026-10-09 | as JS | as JS; `@types/express` 5.0.6 is needed only for `deno check`, not at run time | none | 65 (+10 type packages, not loaded) |
| Python | FastAPI + uvicorn + Jinja2 + python-multipart | 0.167.0 / 0.56.0 / 3.1.6 / 0.0.34 | MIT / BSD-3 / BSD-3 / Apache-2.0 | 2026-12-10 / 2026-12-07 | 576M/month on PyPI (Flask 166M, Django 54M); JetBrains Python survey 2024: FastAPI 38%, Django 35%, Flask 34% | `pip install` into a venv under `build/` with pinned versions (not `fastapi[standard]`, which pulls 59) | none | 17 |
| PHP | Laravel (`laravel/framework`, served by `php artisan serve`) | 13.46.0 | MIT | 2026-12-08 | 32.0M/month on Packagist, 35.4k ★ | `composer install` (composer.phar kept in `build/`); needs PHP ≥ 8.3 (8.4 is installed) | none (extensions ctype, filter, mbstring, openssl, tokenizer are in the standard PHP builds) | ~73 Composer packages (upper bound; some polyfills are skipped on PHP 8.4) |
| Go | Gin | 1.12.0 | MIT | 2026-02-28 | 89.8k ★, the most-starred Go web framework (Fiber 40.5k, Echo 33.0k) | `go mod` with `go.sum` in the variant dir | none | 19 modules linked (55 in the module graph) |
| Swift | Vapor | 4.122.4 (5.0 is in beta) | MIT | 2026-11-17 | 26.2k ★ (Hummingbird 1.9k) | SwiftPM `Package.resolved` | none on macOS or Linux; **Windows not supported** (SwiftNIO) | ~23 SwiftPM packages (NIO, crypto, async-http-client, …) |
| Fortran | none | – | – | – | no maintained Fortran web framework exists | – | – | – |
| Perl | Mojolicious | 9.55 | Artistic-2.0 | 2026-12-06 | MetaCPAN river 1,306 (Catalyst 711, Dancer2 204) | `cpanm -L build/perl5` | none | 0 non-core |
| Assembly | none | – | – | – | no web libraries for assembly; calling a C library would measure C | – | – | – |
| R | plumber | 1.3.3 | MIT | 2026-01-28 | 62k/month on CRAN | `install.packages(lib="build/R-lib")`, pinned via a lock file (rv/renv style) | Ubuntu source builds need `libsodium-dev`, `libcurl4-openssl-dev`, `libssl-dev` (or use Posit PPM binaries for noble) | 19 |
| Lua | Pegasus | 1.1.0 | MIT | 2026-03-06 | 7.4k LuaRocks downloads (Lapis 4.0k, which needs OpenResty) | `luarocks --tree build/lua` | **zlib headers** for its `lzlib` dependency (Windows: build zlib into `build/`; Ubuntu `zlib1g-dev`; macOS SDK) | 4 rocks (luasocket, luafilesystem, mimetypes, lzlib) |
| Common Lisp | Hunchentoot | 1.3.1 | BSD-2 | 2024-04-27 ⚠ (Quicklisp 2026-11-29) | Quicklisp: rank 100, 3,050/month (Clack 1,633) | Quicklisp installed into `build/quicklisp/`, dist pinned to 2026-11-29 | none if built with the `:hunchentoot-no-ssl` feature (otherwise cl+ssl loads OpenSSL) | 19 projects |
| Objective-C | none | – | – | – | GCDWebServer (archived), CocoaHTTPServer (last tag 2013) | – | – | – |
| Haskell | servant-server + Warp (+ lucid / servant-lucid for HTML) | 0.20.3.0 / 3.4.22 | BSD-3 / MIT | 2026-08-21 / 2026-11-23 | State of Haskell 2025: Servant 45%, Scotty 14%, Yesod 13% | cabal `cabal.project.freeze`, store under `build/` | none | ~130 Hackage packages |
| Rust | axum + tokio (full) | 0.8.9 / 1.54.1 | MIT / MIT | 2026-04-14 / 2026-10-21 | 200M downloads in the last 90 days on crates.io (actix-web 14.7M) | Cargo with `Cargo.lock` (the stdlib rows use plain rustc) | none | 53 crates |

*Build note (2026-12-11), PHP Laravel:* the variant runs `php artisan bench:serve`, a command in the variant's app skeleton that starts PHP's built-in server with Laravel's `server.php` router as `artisan serve` does, plus the task's start-up step, the PHP settings for the server process (Windows has no php.ini) and a clean exit after `/shutdown`. Laravel requires `ext-mbstring` and `ext-dom`, which Ubuntu 24.04's PHP 8.3 does not load. Update 2026-12-11: the owner approved `php8.3-mbstring` and `php8.3-xml`; they are installed but disabled globally (`phpdismod`), and the Linux row loads only `mbstring` and `dom` by name on its own build and run lines (`-d extension=...`, also passed to the server process), so the stdlib PHP rows never see them. `check` passes for http, biz-web and orders-api on WSL.

*Build note (2026-12-11), C libmicrohttpd and C++ cpp-httplib:* libmicrohttpd 1.0.11 is built from the release tarball into `build/deps/c/<os>` on all three OSes (`languages/c/deps/install.sh`; HTTPS off), so Ubuntu also runs 1.0.11 instead of the distro's 1.0.1. cpp-httplib serves on its default thread pool, like the stdlib C++ rows' thread per connection; an error handler gives unrouted requests the spec's 404 body, and a pre-routing handler sends `HEAD` there too (httplib routes it to the `GET` handlers).

*Build note (2026-12-11), Swift Vapor:* the Swift web variant claims `http` and `orders-api` and runs on Linux and macOS only, because SwiftNIO does not support Windows. `biz-web` is `unsupported`. Vapor 4 parses every request target with `URI(path:)`, which collapses `//` to `/` before routing or any middleware runs. So `GET //` is served as the list page (200) instead of the contract's 404, and `Request` keeps no copy of the raw target. Vapor's `URLEncodedFormDecoder` neither lets the last repeated key win nor treats `[` in a key as text, so query strings and form bodies are decoded by hand from the raw query and the collected body. SwiftPM resolves 29 packages, not ~23.

*Build note (2026-12-11), Haskell Servant:* the Haskell web variant runs Warp with the threaded runtime (`+RTS -N`). Two WAI middlewares make the responses match the contract:

* Servant answers 405 for a known path with another method, and its router ignores empty path segments. The first middleware turns 404/405 and every path with an empty segment into the task's 404.
* Warp sends builder bodies chunked. The second middleware buffers each body and adds `Content-Length`.

lucid writes an empty attribute value as a bare attribute, so `biz-web` writes text inputs with an empty value as raw HTML. In `orders-api`, aeson reads every number as a `Scientific` and keeps no source text. The variant therefore counts a number as an integer when its normalised exponent is 0: `2.0` is refused as the contract requires, but `2e0` is accepted as 2. The `check` driver sends no exponent forms; the language README notes the difference. The resolved plan has 123–131 packages, depending on the OS.

## gui: desktop GUI toolkit

Tasks: biz-desktop, photo-edit, ui-window, ui-list.

| Language | Pick | Version | Licence | Released | Popularity (source) | Project-local install | System install | Transitive deps |
|---|---|---|---|---|---|---|---|---|
| C | GTK 4 | 4.24.2 (stable series) | LGPL-2.1+ | 2026-11-23 | the standard Linux C toolkit; no permissive C toolkit is more common | – | **Windows: MSYS2 `mingw-w64-ucrt-x86_64-gtk4` + `pkgconf`**; **macOS: `brew install gtk4 pkgconf`**; **Ubuntu: `libgtk-4-dev`** (24.04 ships 4.14; accept the distro version per OS) | ~30 system libraries (GLib, Pango, Cairo, HarfBuzz, …) |
| C++ | Qt 6 (Core, Gui, Widgets) | 6.12.1 | LGPL-3.0 (link dynamically) | 2026-11-23 | the most common C++ desktop toolkit; GPL PyQt aside, Qt is the reference toolkit in C++ surveys | **aqtinstall** (pip, into a venv under `build/`) downloads prebuilt Qt into `build/qt/` on all three OSes (Windows: the MSVC 2022 kit, which matches the `msvc` variant) | Ubuntu runtime: `libxcb-cursor0 libxkbcommon-x11-0 libegl1 libgl1-mesa-dev libfontconfig1` | 3 Qt modules (~1 GB of Qt download per OS) |
| C# | Avalonia (Desktop + Themes.Fluent) | 12.2.1 | MIT | 2026-12-01 | 32.9M NuGet downloads, 31.9k ★, the most common cross-platform .NET UI (Uno 12.4M) | NuGet with `packages.lock.json` | Ubuntu runtime: `libfontconfig1 libice6 libsm6` (normally present) | 25 packages |
| VB | Avalonia, code-only | 12.2.1 | MIT | 2026-12-01 | as C# | as C# | as C# | 25 |
| Java | JavaFX (OpenJFX: base, graphics, controls) | 27.0.1.1 | GPL-2.0 with Classpath Exception | 2026-11-17 | the de facto Java UI after Swing; openjdk/jfx 3.3k ★ | Maven Central jars with platform classifier (`win`/`mac-aarch64`/`linux`) into `build/` | Ubuntu runtime: `libgtk-3-0t64` (normally present) | 3 modules × platform jar = 6 jars |
| Kotlin | Compose Multiplatform (desktop) | 1.13.0 | Apache-2.0 | 2026-12-01 | 19.5k ★, the standard Kotlin desktop UI | Coursier/Gradle into `build/`; the Compose compiler plugin ships with kotlinc (`lib/compose-compiler-plugin.jar`) | none (Skia is bundled; falls back to software rendering) | ~50 jars + Skiko native library |
| JavaScript | Electron | 45.7.0 | MIT | 2026-12-09 | 14.4M/week on npm, 124k ★ | `npm ci`; the postinstall step downloads the ~110 MB Electron runtime into `node_modules` | Ubuntu runtime: `libnss3 libatk-bridge2.0-0t64 libgtk-3-0t64 libgbm1 libasound2t64` | 13 npm packages + Electron binary; **Node only** (not Deno/Bun) |
| TypeScript | Electron | 45.7.0 | MIT | 2026-12-09 | as JS | as JS | as JS | as JS |
| Python | PySide6 (install `PySide6-Essentials` only) | 6.12.1 | LGPL-3.0 | 2026-12-01 | 4.2M/month on PyPI (PyQt6 1.7M is GPL, so excluded; wxPython 0.18M, Kivy 0.19M) | pip into a venv under `build/` (Qt is inside the wheel) | Ubuntu runtime: `libxcb-cursor0 libxkbcommon-x11-0 libegl1` | 2 (shiboken6, PySide6-Essentials); full `PySide6` would be 6 with WebEngine |
| PHP | none | – | – | – | PHP-GTK is dead (2011); NativePHP and Boson wrap Electron or a webview, not a PHP toolkit | – | – | – |
| Go | Fyne | 2.8.4 | BSD-3 | 2026-12-01 | 28.9k ★ (Wails 37.3k is a webview framework; Gio less common) | `go mod`; **needs cgo** (gcc is present on Windows via winlibs) | **Ubuntu: `gcc libgl1-mesa-dev xorg-dev`**; macOS: Xcode CLT (present) | 25 modules linked |
| Swift | none | – | – | – | SwiftUI/AppKit are first-party on macOS (existing `swiftui` variant); the cross-platform option, swift-cross-ui 0.11 (2.0k ★), is pre-1.0 and niche | – | – | – |
| Fortran | none | – | – | – | no maintained, common Fortran GUI toolkit | – | – | – |
| Perl | Prima | 1.78 | BSD-2 | 2026-09-09 (CPAN) | MetaCPAN river 25; Perl/Tk has 186 but its last release was 2021 | `cpanm -L build/perl5` (compiles XS; Strawberry Perl has the compiler) | **Ubuntu: `libx11-dev libxft-dev libxrender-dev libfontconfig1-dev libfreetype-dev`** (+ jpeg/png/gif dev for images); **macOS: XQuartz** (Prima draws through X11 there; check) | 0 non-core |
| Assembly | none | – | – | – | n/a | – | – | – |
| R | none | – | – | – | tcltk ships with R (stdlib); RGtk2 was archived in 2021; gWidgets2 is GPL; Shiny is a web toolkit | – | – | – |
| Lua | none | – | – | – | lgi's last release was 2017; IUP's rock is stale (733 downloads) | – | – | – |
| Common Lisp | McCLIM | Quicklisp 2026-11-29 | LGPL-2.1 | 2026-11-29 (Quicklisp snapshot; the project moved from archived GitHub to Codeberg) | Quicklisp: rank 347, 142/month (LTk 77 but last release 2019; nodgui 56) | Quicklisp into `build/quicklisp/` | **Needs an X11 server**: Linux/WSLg works; **macOS needs XQuartz**; **Windows has no native backend**, so it is unsupported there | 44 projects |
| Objective-C | none | – | – | – | AppKit is first-party (macOS); GNUstep GUI is GNUstep's AppKit, so it is a toolkit variant, not third-party | – | – | – |
| Haskell | gi-gtk4 (via haskell-gi) | 4.0.13 | LGPL-2.1 | 2026-11-14 | 45k total downloads of gi-gtk; monomer's last release was 2024-01 | cabal freeze | **GTK 4 + gobject-introspection**: Windows MSYS2 (ghcup's `C:\ghcup\msys64` has pacman) `mingw-w64-x86_64-gtk4 gobject-introspection pkgconf`; macOS `brew install gtk4 gobject-introspection pkgconf`; Ubuntu `libgtk-4-dev libgirepository1.0-dev pkg-config` | ~25 Hackage packages + GTK system libraries |
| Rust | eframe/egui | 0.38.0 | MIT OR Apache-2.0 | 2026-12-01 | 12.7M downloads in the last 90 days on crates.io (Tauri 22.8M is a webview framework; iced 1.1M; slint's licence is not permissive) | Cargo + `Cargo.lock` | Ubuntu runtime: `libxkbcommon-x11-0 libgl1` (normally present with WSLg) | 174 crates |

*Build note (2026-12-11), JS/TS Electron:* Electron 45.7.0 has no postinstall script; the build step runs `node_modules/electron/install.js` after `npm ci` to fetch the runtime (checked against the package's `checksums.json`, cache in `build/electron-cache`).

*Build note (2026-12-11), C++ Qt:* aqtinstall 3.3.0 cannot read the Windows repository of Qt 6.8 and later (one `Updates.xml` per architecture), so on Windows `languages/cpp/deps/qt_windows.py` fetches the same qtbase archive for `win64_msvc2022_64` and checks it against Qt's SHA-1 and a pinned SHA-256. The qtbase archive also carries QtNetwork, which the Qt `biz-desktop` uses for customer A (`QNetworkAccessManager`). On Ubuntu, `python3-venv` is not installed, so aqtinstall goes into `build/deps/cpp/venv-aqt-linux` with `pip --target`. Qt's `xcb` plugin also needs `libxcb-icccm4` and `libxcb-keysyms1`, which are not in the approved list, so the Linux row sets `QT_QPA_PLATFORM=wayland;xcb` and runs on WSLg's Wayland compositor. GTK 4 and Qt both have a list control, so their `ui-list` and `biz-desktop` rows cover Linux, which the stdlib C and C++ rows (Xlib) do not.

*Build note (2026-12-11), Common Lisp McCLIM:* McCLIM runs on WSLg and on XQuartz. XQuartz sets `DISPLAY` to its launchd socket path (`/var/run/com.apple.launchd.…/org.xquartz:0` on the test Mac), which CLX's display-name parser cannot read (it takes the leading `/` for a `protocol/` separator and looks the rest up as a host name), so the Lisp sources give McCLIM that socket path as the host. Windows stays unsupported (no backend).

*Build note (2026-12-11), Haskell gi-gtk4:* on Windows the variant uses the MSYS2 install under `C:\msys64` (UCRT64 packages `gtk4` 4.24.2, `gobject-introspection` and `pkgconf`). It does not use ghcup's `mingw64` environment. GHC 9.10.3 links the UCRT64 import libraries as they are. The `lang.json` row puts `C:\msys64\ucrt64\bin` on the PATH and sets `PKG_CONFIG_PATH`. It also sets `XDG_DATA_DIRS=C:/msys64/ucrt64/share`, because haskell-gi finds the `gir-1.0` files only through it. `gtk_single_selection_new` and `gtk_list_view_new` take ownership of their argument, and haskell-gi then refuses the disowned Haskell reference. So the programs fetch the selection and model back from the view. The resolved plan has 67 packages on Windows and macOS and 69 on Linux, not ~25: the count includes every transitive package, among them the haskell-gi code generator that the gi-* packages run at build time.

## data: JSON / CSV / regex / dataframes / decimal

Each row is one variant. The "Changes" column lists the tasks it changes.

| Language | Picks (version, licence, released) | Popularity (source) | Project-local install | System install | Deps | Changes |
|---|---|---|---|---|---|---|
| C | **cJSON** 1.7.19, MIT, 2025-09-09 ⚠ · **PCRE2** 10.49, BSD-3 + exception, 2026-09-28 | cJSON 13.1k ★ (jansson 3.4k, yyjson 4.0k); PCRE2 is the standard C regex library | cJSON: vendor the 2 source files; PCRE2: CMake build into `build/` | none if built locally (else MSYS2 `pcre2`, brew `pcre2`, `libpcre2-dev`) | 0 | json, log-analyzer |
| C++ | **nlohmann/json** 3.12.0, MIT, 2025-04-11 ⚠ · **vincentlaucsb/csv-parser** 5.9.1, MIT, 2026-12-10 | nlohmann 51.2k ★; csv-parser 1.1k ★ (rapidcsv 1.1k; fast-cpp-csv-parser 2.4k but unmaintained since 2025-02). Regex: `std::regex` is stdlib, so no regex pick | header-only, vendored | none | 0 | json, csv, invoice |
| C# | **CsvHelper** 34.1.0, Apache-2.0 OR MS-PL, 2026-11-19 | 752M NuGet downloads | NuGet + lock file | none | 0 | csv, invoice |
| VB | **CsvHelper** 34.1.0 | as C# | as C# | none | 0 | csv, invoice |
| Java | **Jackson** (jackson-databind) 2.23.0, Apache-2.0, 2026-11-08 · **Apache Commons CSV** 1.14.1, Apache-2.0, 2025-07-30 ⚠ | Jackson is Java's de facto JSON library (Java has no stdlib JSON); Commons CSV and OpenCSV are both from 2025-07 | jars into `build/` | none | 3 + 3 jars | json, csv, invoice |
| Kotlin | **kotlinx.serialization-json** 1.13.0, Apache-2.0, 2026-11-11 · **kotlin-csv** (com.jsoizo) 2.1.0, Apache-2.0, 2026-11-12 | kotlinx.serialization 6.0k ★, the standard Kotlin JSON (its compiler plugin ships with kotlinc); kotlin-csv 754 ★ | jars into `build/` | none | 4 + 6 jars | json, csv, invoice |
| JavaScript | **csv-parse** 7.0.3, MIT, 2026-09-25 | 30.8M/week (fast-csv 34.0M, mostly pulled in by exceljs; papaparse 28.8M). Decimal: BigInt is built in, so no pick | npm lock file | none | 0 | csv, invoice |
| TypeScript | **csv-parse** 7.0.3 (ships its own types) | as JS | as JS | none | 0 | csv, invoice |
| Python | **pandas** 3.1.2, BSD-3, 2026-11-30 | 726M/month on PyPI (polars 80M). JSON, regex and decimal are stdlib | pip venv | none (wheels) | 3 (numpy, python-dateutil, tzdata) | csv, invoice, log-analyzer |
| PHP | **league/csv** 9.31.1, MIT, 2026-12-09 | 13.2M/month on Packagist. PHP ints are 64-bit and PCRE and JSON are built in, so no other picks | Composer | none | 0 | csv, invoice |
| Go | **shopspring/decimal** 1.6.0, MIT, 2026-10-18 | 7.5k ★. JSON, CSV and regex are stdlib (the common choice in Go) | `go mod` | none | 0 | invoice only |
| Swift | none | Foundation has JSON, Regex and Decimal; the CSV libraries are unmaintained (SwiftCSV 2024-05, CodableCSV 2021) | – | – | – | – |
| Fortran | **json-fortran** 9.3.1, BSD-style, 2026-04-09 · **csv-fortran** 4.0.1, BSD-style, 2026-12-06 | 385 ★ and 123 ★, the most used Fortran ones (fpm registry). fortran-regex's last release was 2023, so no regex pick | **fpm** 0.14.0 (single binary) in `build/` | none | 0 | json, csv, invoice |
| Perl | **JSON::XS** 4.06, "same terms as Perl" (MetaCPAN: unknown), 2026-11-18 · **Text::CSV_XS** 1.65, Artistic/GPL (perl_5), 2026-10-15 | river: JSON::XS 1,002 (Cpanel::JSON::XS 306); Text::CSV_XS 369 | `cpanm -L build/perl5` | none | 2 (common::sense, Types::Serialiser) | json, csv, invoice |
| Assembly | none | n/a | – | – | – | – |
| R | **jsonlite** 2.0.0, MIT, 2025-03-27 ⚠ · **readr** 2.2.0, MIT, 2026-02-19 · **dplyr** 1.2.1, MIT, 2026-04-03 | jsonlite 1.43M/month (R has no stdlib JSON); dplyr 1.66M, readr 674k (data.table 758k) | `build/R-lib` | none (CRAN binaries on Windows and macOS; Posit PPM binaries or `build-essential` on Ubuntu) | 0 + 24 | json, csv, invoice, log-analyzer |
| Lua | **lua-cjson** 2.1.0.10 rock (OpenResty fork, tag 2.1.0.20 on 2026-09-06), MIT · **lrexlib-pcre2** 2.9.4, MIT, 2026-08 · **ftcsv** 1.5.0, MIT, 2025-08-16 ⚠ | lua-cjson 4.6M LuaRocks downloads; lrexlib-pcre2 118k; ftcsv 2.0k | `luarocks --tree build/lua` (C modules compiled with the local gcc against Lua 5.5 headers) | **PCRE2** (shared with C; built into `build/` or a system package) | 0 | json, csv, invoice, log-analyzer |
| Common Lisp | **yason** (Quicklisp 2026-11-29), BSD-3 · **cl-csv** (2026-11-29), BSD-3 · **cl-ppcre** 2.1.2, BSD-2, 2024-04-27 ⚠ | Quicklisp 2025-01: cl-ppcre rank 8, yason rank 49 (12.5k/month; jzon, the draft pick, has 480), cl-csv rank 139 | Quicklisp into `build/quicklisp/` | none | 2 + 7 + 0 projects | json, csv, invoice, log-analyzer |
| Objective-C | none | Foundation has NSJSONSerialization, NSRegularExpression and NSDecimalNumber; CHCSVParser has not released since 2014 | – | – | – | – |
| Haskell | **aeson** 2.3.3.0, BSD-3, 2026-11-23 · **cassava** 0.5.4.1, BSD-3, 2025-09-02 ⚠ · **regex-tdfa** 1.3.2.7, BSD-3, 2026-10-20 | Hackage, last 30 days: aeson 1,160; regex-tdfa 409; cassava 250 | cabal freeze | none | ~46 | json, csv, invoice, log-analyzer |
| Rust | **serde_json** 1.0.157 + **serde** 1.0.230 · **csv** 1.4.0 (2025-10-17 ⚠) · **regex** 1.13.2 · **rust_decimal** 1.43.0; all MIT/Apache-2.0 (csv: MIT/Unlicense) | crates.io, last 90 days: serde_json 519M, regex 391M, csv 75M, rust_decimal 51M | Cargo + lock | none | ~25 crates together | json, csv, invoice, log-analyzer |

*Build note (2026-12-11), Fortran csv-fortran and C++ csv-parser:* csv-fortran 4.0.1 reads a file line by line, splits each line on every delimiter and only strips quotes around a whole cell, so quoted commas, doubled quotes and line breaks inside fields (the `csv` task's RFC 4180 input) come out wrong. The Fortran variant therefore claims `json` and `invoice` (whose spec guarantees unquoted fields), not `csv`. json-fortran with its default character kind keeps `\uXXXX` escapes as text by design; the variant decodes them after reading. csv-parser starts a read-ahead thread by default; the C++ variant is built with its `CSV_ENABLE_THREADS=0` switch so the batch tasks stay single-threaded.

*Build note (2026-12-11), Perl JSON::XS:* the Perl data variant claims `csv` and `invoice` (Text::CSV_XS) only. JSON::XS 4.06 converts numbers with a fraction or exponent with its own parser, which is not correctly rounded: `9999e-2` becomes 99.99000000000001 while `99.99` gives 99.99, so `json`'s score sort on `records-default.json` puts id 21863 before 19255 (Windows and macOS; the small input has no such pair). JSON::XS has no option that returns the number text, so `json` is `unsupported` in that variant with this reason.

*Build note (2026-12-11), Haskell cabal setup:* the three test machines run different GHCs: 9.10.3 (ghcup) on Windows, 9.4.7 (`apt`) on Ubuntu and 9.14.1 (`brew`) on macOS. Each GHC fixes different boot-package versions, so one `cabal.project.freeze` cannot serve all three. Each Haskell variant has a `cabal.project.<os>` with its own `.freeze`, all at index state `hackage.haskell.org 2026-12-10T00:00:00Z`. Ubuntu's and Homebrew's GHC come without a usable `cabal`. So the official cabal-install 3.16.1.0 binary, checked against the release's `SHA256SUMS`, is unpacked to `build/cabal-bin/` on those machines (project-local); Windows uses ghcup's 3.16.1.0. The data variant resolves 53–55 packages, not ~46: the count includes every transitive package.

## net: HTTP client

Task: biz-desktop (the API path only; the raw-socket half stays hand-written).

| Language | Pick | Version | Licence | Released | Popularity (source) | Project-local install | System install | Deps |
|---|---|---|---|---|---|---|---|---|
| C | libcurl | 8.24.0 | curl (MIT-style) | 2026-12-09 | 43.9k ★; the universal C HTTP client | Windows: the official curl-for-win zip (DLL + headers + import lib) into `build/` | macOS: in the SDK; **Ubuntu: `libcurl4-openssl-dev`** | 0 (its own TLS and zlib live inside the system or the curl-for-win DLL) |
| C++ | cpp-httplib (`httplib::Client`) | 0.70.0 | MIT | 2026-12-05 | 17.0k ★ (cpr 7.5k wraps libcurl) | vendored header | none | 0 |
| C# | none | – | – | – | `HttpClient` is in the BCL | – | – | – |
| VB | none | – | – | – | as C# | – | – | – |
| Java | OkHttp (okhttp-jvm) | 5.5.1 | Apache-2.0 | 2026-10-22 | 47.1k ★ | jars into `build/` | none | 4 jars (okio, kotlin-stdlib) |
| Kotlin | OkHttp | 5.5.1 | Apache-2.0 | 2026-10-22 | as Java; written in Kotlin | jars | none | 4 |
| JavaScript | axios | 1.22.0 | MIT | 2026-12-02 | 155.7M/week on npm, 109k ★ | npm lock | none | 26 |
| TypeScript | axios | 1.22.0 | MIT | 2026-12-02 | as JS | as JS | none | 26 |
| Python | requests | 2.34.2 | Apache-2.0 | 2026-05-14 | 1.49B/month on PyPI (httpx 895M) | pip venv | none | 4 |
| PHP | Guzzle | 8.7.0 | MIT | 2026-12-10 | 43.3M/month on Packagist | Composer | none | 8 |
| Go | none | – | – | – | `net/http` is the normal choice (resty 11.8k ★ is a thin wrapper) | – | – | – |
| Swift | Alamofire | 5.12.2 | MIT | 2026-09-10 | 42.4k ★ | SwiftPM | none | 0 |
| Fortran | none | – | – | – | fortran-lang/http-client: last release 2023-08 | – | – | – |
| Perl | libwww-perl (LWP::UserAgent) | 6.83 | perl_5 | 2026-05-12 | MetaCPAN river 7,111 (HTTP::Tiny, which is core, 3,959) | `cpanm -L build/perl5` | none | ~15 distributions (HTTP-Message, URI, Net-HTTP, HTML-Parser, …) |
| Assembly | none | – | – | – | n/a | – | – | – |
| R | httr2 | 1.3.0 | MIT | 2026-07-13 | 418k/month on CRAN (httr 738k is superseded by httr2) | `build/R-lib` | Ubuntu source builds: `libcurl4-openssl-dev libssl-dev` (or PPM binaries) | 12 |
| Lua | LuaSocket (`socket.http`) | 3.1.0 | MIT | 2022-07-27 ⚠ | 3.54M LuaRocks downloads; repo active (last push 2026-12-06) | luarocks tree | none | 0 |
| Common Lisp | Dexador | Quicklisp 2026-11-29 | MIT | 2026-11-29 (snapshot; no tags) | Quicklisp rank 56, 12.0k/month (Drakma 4.6k) | Quicklisp | Linux/macOS: OpenSSL runtime (present); Windows: uses WinHTTP | 28 projects |
| Objective-C | none | – | – | – | AFNetworking is archived (2023); NSURLSession is first-party | – | – | – |
| Haskell | http-client | 0.7.19 | MIT | 2025-03-21 ⚠ (sibling http-client-tls 0.4.0 released 2026-03-11) | Hackage 635 in the last 30 days, the base of req, wreq and http-conduit | cabal freeze | none | ~25 |
| Rust | reqwest (`blocking` feature) | 0.13.5 | MIT OR Apache-2.0 | 2026-09-08 | 315M downloads in the last 90 days (ureq 107M) | Cargo + lock | none | 100 crates |

*Build note (2026-12-11), Lua LuaSocket:* no `net` variant was built for Lua. The group's only task is `biz-desktop`'s HTTP-client path, and `biz-desktop` also needs a GUI; Lua has none in its standard library (the stdlib row is `unsupported`) and the gui group has no Lua pick, so a LuaSocket variant would have no task to claim. LuaSocket is still used, as Pegasus' dependency, by Lua's `web-pegasus`. The Perl (`net-lwp`) and Common Lisp (`net-dexador`) net variants carry their language's GUI for the same reason: Prima for Perl, the stdlib row's SB-ALIEN window for Lisp (so Linux stays unsupported there, as in the stdlib row). Dexador lists 30 Quicklisp releases, not 28: `winhttp` is loaded on Windows only and `cl+ssl` on macOS only.

*Build note (2026-12-11), Swift Alamofire:* the Swift net variant is macOS only. The stdlib `biz-desktop`, whose GUI it reuses, is AppKit-only, and Alamofire calls itself "building but unsupported" off Apple platforms. On the Windows test machine, SwiftPM also fails before Alamofire compiles: under `swift build`, clang cannot find `stdlib.h` for the SwiftShims module. Plain `swiftc`, which the stdlib rows use, works.

*Build note (2026-12-11), Rust reqwest:* reqwest 0.13.5 is built with `default-features = false` and only `blocking`. The plain-HTTP task needs no TLS stack, and this leaves 72 crates on Windows and 70 on macOS instead of ~100. The variant runs on Windows and macOS, like the stdlib `biz-desktop` whose GUI it reuses.

## image: image processing

Tasks: image, photo-edit. Added 2026-12-10 by owner decision (3); this section replaces the earlier
"Optional: image libraries" note and its "skip" recommendation.

Checked the same way as the other groups (registries, resolvers in the scratch area, 2026-12-10).
For this group the Homebrew formula API, Launchpad (Ubuntu 24.04 "noble" sources), PECL REST and the
PHP Windows PECL build index were also queried. The library sources were read where the checksum
depends on them: each library's PNM writer, and the rounding and edge handling of its filters.

**Why most of the work stays hand-written.** Both tasks are checked against exact bytes (stdout
sums and the SHA-256 of the output file). The libraries' own grayscale, blur and tone operations
round differently from the spec. Examples:

* Pillow `convert("L")` computes `(19595R + 38470G + 7471B + 0x8000) >> 16`, which rounds rather
  than floors.
* image-rs `to_luma8` uses Rec. 709 weights.
* OpenCV `cvtColor` rounds a fixed-point sum.
* Pillow's `ImageFilter.Kernel` copies the border pixels unfiltered instead of clamping.
* `BoxBlur` rounds after each separable pass.
* ImageMagick's convolve and level work in floating point.

**Claim rule.** A variant claims a task when the library does at least one step of it with
byte-exact output: PNM decode, PNM encode, crop, a 256-entry lookup table, the display bridge, or
an integer convolution that `check` has shown to be equal. Grayscale, the box blur's `/ 9`, and
anything not named below stay hand-written on the library's pixel buffer. A pixel buffer alone does
not count. Any library pixel operation marked "verify" is kept only if `check` passes with it.
Otherwise that step goes back to hand-written code, and the claim rests on decode, encode and crop.

**PNM headers.** The expected files start with exactly `P5\n<w> <h>\n255\n` (or `P6`). These writers
produce that header:

* Pillow, OpenCV, ImageMagick (and so Magick.NET, Imagick and R magick): ImageMagick adds a `#`
  line only when the image has a `comment` property, and the generated inputs have none.
* libvips, when saved with `keep = VIPS_FOREIGN_KEEP_NONE`. Otherwise it writes a
  `#vips2ppm - <date>` line.

These writers do not, so in those variants the header and bytes are written by hand:

* image-rs writes `P5\n<w> <h> 255\n` on one line.
* Imager always writes `#CREATOR: Imager`.
* TwelveMonkeys always writes `# CREATOR: …`.
* opticl puts width and height on separate lines.

| Language | Pick | Version | Licence | Released | Popularity (source) | Project-local install | System install | Transitive deps | Claims |
|---|---|---|---|---|---|---|---|---|---|
| C | libvips (C API) | 8.19.0 | LGPL-2.1+ (link dynamically) | 2026-11-30 | 11.9k ★; the C library under sharp, pyvips and ruby-vips. ImageMagick has 18.1k ★ (see ⚑ 30). stb (35.2k ★ for the whole collection) is a loader only: stb_image 2.34 reads binary PNM, and stb_image_write cannot write it | Windows: `vips-dev-x64-web-8.19.0-static.zip` (libvips/build-win64-mxe, 2026-11-30) unpacked into `build/`; link the DLL | **macOS `brew install vips`** (8.19.0); **Ubuntu `libvips-dev`** (24.04 ships 8.15.1; accept the distro version per OS, as for GTK) | Windows: 0 separate packages (GLib, expat, libjpeg-turbo, libpng, libwebp … are linked inside the one DLL); Homebrew: 28 direct formula deps; Ubuntu: GLib plus the distro's format libraries | image, photo-edit |
| C++ | OpenCV (`core`, `imgproc`, `imgcodecs` only) | 5.1.0 | Apache-2.0 | 2026-11-06 | 92.0k ★, the standard C++ image/vision library | CMake source build of those three modules into `build/opencv/` on all three OSes, other codecs off (the PNM codec is built in). The official Windows binaries are MSVC-only, so the `g++` (MinGW) row needs its own build. Ubuntu 24.04's `libopencv-dev` is 4.6.0 | none (CMake, as for PCRE2) | 0 with the other codecs off | image, photo-edit |
| C# | Magick.NET-Q8-AnyCPU | 15.1.2 | Apache-2.0 (the bundled ImageMagick: ImageMagick licence) | 2026-12-08 | NuGet: 34.5M (Q8-AnyCPU), 50.9M (Q16-AnyCPU), 70.2M (Magick.NET.Core); 4.0k ★. SkiaSharp (404M) has no PNM codec; ImageSharp (348M) is excluded (Six Labors Split License) | NuGet + lock file; the native ImageMagick for win-x64, osx-arm64 and linux-x64 ships inside the package | none | 1 (Magick.NET.Core) | image; photo-edit (Windows only, like the WinForms stdlib row) |
| VB | Magick.NET-Q8-AnyCPU | 15.1.2 | as C# | 2026-12-08 | as C# | as C# | none | 1 | as C# |
| Java | TwelveMonkeys `imageio-pnm` (ImageIO plugin) | 3.15.3 | BSD-3 | 2026-10-06 | 2.2k ★; the standard ImageIO plugin set (the JDK's ImageIO has no PNM reader) | jars into `build/` | none | 4 jars (imageio-core, common-lang, common-io, common-image) | image, photo-edit (decode only) |
| Kotlin | TwelveMonkeys `imageio-pnm` | 3.15.3 | BSD-3 | 2026-10-06 | as Java; no Kotlin-native image library is common | as Java | none | 4 jars | image, photo-edit (decode only) |
| JavaScript | sharp | 0.35.6 | Apache-2.0 (prebuilt libvips: LGPL-3.0-or-later, dynamic) | 2026-11-28 | 180.9M/week on npm (jimp 4.6M, which has no PNM codec either) | `npm ci` with a lock file; Node-API addon | none (prebuilt binaries) | 31 lock entries, almost all optional per-platform binaries. Installed: 4 on Windows (`@img/colour`, `detect-libc`, `semver`, `@img/sharp-win32-x64`), 5 on macOS and Linux (+ `@img/sharp-libvips-*`) | photo-edit only ⚑ |
| TypeScript | sharp (ships its own types) | 0.35.6 | as JS | 2026-11-28 | as JS | as JS | none | as JS | photo-edit only ⚑ |
| Python | Pillow | 13.0.0 | MIT-CMU | 2026-10-16 | 720M/month on PyPI | pip into a venv under `build/` | none (wheels) | 0 | image, photo-edit |
| PHP | Imagick (PECL extension) | 3.8.1 | PHP-3.01 (BSD-style) | 2025-11-26 ⚠ | 634 ★; the PHP ImageMagick binding. Bundled GD has no PNM; Intervention Image (10.9M/month on Packagist, MIT) wraps GD or Imagick and lists no PNM format | Windows: `php_imagick-3.8.1-8.4-ts-vs17-x64.zip` (matches the installed PHP 8.4.6 TS, VS17 build; ImageMagick DLLs inside) unpacked into `build/`, loaded by absolute path like FFI | **macOS: `brew install imagemagick` + `pecl install imagick`** (into Homebrew PHP); **Ubuntu: `php-imagick`** (24.04: 3.7.0 for PHP 8.3, on ImageMagick 6.9.12) | 0 PHP packages (ImageMagick libraries come with the DLL zip or the system package) | image, photo-edit |
| Go | none | – | – | – | see [none cells](#none-cells-and-reasons) | – | – | – | – |
| Swift | none | – | – | – | first-party (ImageIO / Core Image / AppKit on macOS) | – | – | – | – |
| Fortran | none | – | – | – | no Fortran image library | – | – | – | – |
| Perl | Imager | 1.041 | perl_5 (Artistic/GPL) | 2026-11-10 | MetaCPAN river 121 (GD 104 has no PNM; Image::Magick 66 needs a system ImageMagick) | `cpanm -L build/perl5` (XS; Strawberry Perl has the compiler) | none (the PNM codec is built in; no image libraries needed) | 0 non-core | image only (stdlib Perl has no photo-edit row: `unsupported`) |
| Assembly | none | – | – | – | n/a | – | – | – | – |
| R | magick | 2.9.1 | MIT | 2026-02-28 | 81k/month on CRAN (pixmap 44k is GPL-2; png and jpeg have no PNM) | `build/R-lib` | Windows and macOS CRAN binaries bundle ImageMagick: none. **Ubuntu: `libmagick++-dev`** (ImageMagick 6.9.12) for the source build | 3 (Rcpp, magrittr, curl) | image, photo-edit |
| Lua | none | – | – | – | no image library runs on PUC Lua 5.5 | – | – | – | – |
| Common Lisp | opticl | Quicklisp 2026-11-29 (archive 2022-02-20) | BSD-2 | 2022-02-07 ⚠ (last commit; no tags) | Quicklisp 2025-01: 1,230/month (imago 22) | Quicklisp into `build/quicklisp/` | none | 27 projects (cffi, pngload, cl-jpeg, retrospectiff, zpng, skippy, …), all loaded although only PNM is used | image, photo-edit (decode, crop) |
| Objective-C | none | – | – | – | first-party (ImageIO / Core Image / AppKit) | – | – | – | – |
| Haskell | none | – | – | – | see [none cells](#none-cells-and-reasons) | – | – | – | – |
| Rust | image (`default-features = false, features = ["pnm"]`) | 0.25.10 | MIT OR Apache-2.0 | 2026-03-10 | 102M downloads in the last 90 days on crates.io | Cargo + `Cargo.lock` | none | 5 crates with only `pnm` (bytemuck, byteorder-lite, moxcms, num-traits, pxfm); 87 with default features | image, photo-edit (decode, crop) |

*Build note (2026-12-11), C libvips on Windows:* the `web` builds of build-win64-mxe (`vips-dev-x64-web-8.19.0-static.zip` and the non-static one) are configured without the PPM loader and saver (`class "ppmload" not found`, as in sharp's libvips). The variant uses `vips-dev-x64-all-8.19.0.zip` instead. It has separate DLLs: libvips-42.dll loads 48 of them (GLib, cairo, pango, libheif, OpenEXR and others), which are copied next to the .exe and listed in `third_party` from the zip's `versions.json`. `vips_vector_set_enabled` is declared in `vips/vector.h`, which `vips/vips.h` does not include. With `keep=NONE` on the save and the SIMD path off for the blur, both tasks' checksums match on Windows (8.19.0), Ubuntu (8.15.1) and macOS (8.19.0), so the variant claims `image` and `photo-edit`.

*Build note (2026-12-11), C++ OpenCV:* `BUILD_LIST=core,imgproc,imgcodecs` also builds and installs `geometry` and `flann`, and OpenCV's bundled zlib 1.3.2 and HarfBuzz 14.2.1, so the static link line names seven libraries and `third_party` lists all of them. Ubuntu 24.04 and the Mac have no system CMake, so `languages/cpp/deps/opencv.sh` installs the PyPI wheel `cmake==4.5.1` into `build/deps/cpp/cmake-<os>` (project-local); Windows uses winlibs' cmake and Ninja. The MinGW static link also needs `ole32 oleaut32 uuid comdlg32` (`CoCreateGuid` in core), and on macOS imgcodecs needs `-framework AppKit`. Both steps marked "verify" in the table below hold: `boxFilter(..., CV_32S, normalize=false, BORDER_REPLICATE)` and `sepFilter2D` to `CV_32F` with `BORDER_REPLICATE` give the expected checksums on Windows, Ubuntu and macOS, so the variant claims `image` and `photo-edit`.

### What the library does in each variant

The "Hand-written" column is what stays in the variant's own code. Display in photo-edit stays on
the language's stdlib toolkit (the `gui` group is separate), fed from the library's buffer.

| Language | PNM decode | PNM encode (exact header) | Library steps with exact bytes | Hand-written | image | photo-edit |
|---|---|---|---|---|---|---|
| C (libvips) | ✓ `ppmload` | ✓ `ppmsave` with `keep = NONE` | photo-edit: brightness and contrast as one `vips_maplut` table. Gaussian through `vips_conv` with the 5×5 `[1 4 6 4 1]` outer-product mask, `scale = 256`, `precision = INTEGER`. The scalar path computes `(sum + 128) / 256` with edge-copy padding, which is the spec formula. The uchar vector path "can produce slightly different results" (libvips docs; the code accepts an error of 2), so the variant calls `vips_vector_set_enabled(FALSE)`. Then `vips_extract_area` for the crop. image: 3×3 sums via `vips_cast` to int, then `vips_conv` with scale 1 (int images take the exact scalar path) — verify | grayscale (`vips_colourspace` and `vips_recomb` are float), the `/ 9`, display from `vips_image_write_to_memory` | ✓ | ✓ |
| C++ (OpenCV) | ✓ `imread` (BGR order; swap with `cvtColor(COLOR_BGR2RGB)`, a pure copy) | ✓ `imwrite` writes `P%c\n%d %d\n255\n` | `cv::LUT` for brightness and contrast; ROI crop. With `BORDER_REPLICATE`: `sepFilter2D` to `CV_32F` for the Gaussian sums (integers ≤ 65,280 are exact in float) and `boxFilter(..., normalize=false)` for the 3×3 sums — verify. OpenCV's default border is `REFLECT_101`, which would not match | grayscale, the final `/ 9` and `(s + 128) >> 8`, display | ✓ | ✓ |
| C#, VB (Magick.NET) | ✓ | ✓ | `Crop` + `ResetPage`; `GetPixels().ToByteArray` / `new MagickImage(bytes, settings)` for the buffers | grayscale, blur, tone curve (ImageMagick's `Grayscale`, `Convolve` and `Level` are float), WinForms display | ✓ | ✓ (Windows) |
| Java, Kotlin (TwelveMonkeys) | ✓ `ImageIO.read` | ✗ (`# CREATOR` line) | decode only. `BufferedImage` and `getSubimage` are JDK | everything after decode, including the header | ✓ | ✓ |
| JS, TS (sharp) | ✗: sharp's libvips is built with `-Dppm=false` (sharp-libvips `build/posix.sh`) | ✗ | on `raw` input: `extract()` crop; `linear(1, 20)` for brightness — verify | parse, header, grayscale, blur, contrast (floor), Gaussian (sharp's `convolve` uses float precision), display | ✗ | ✓ ⚑ |
| Python (Pillow) | ✓ | ✓ `P5\n%d %d\n255\n` | `Image.point` table for brightness and contrast; `crop`. Display through `ImageTk.PhotoImage`, read back with `ImageTk.getimage` | grayscale, box blur, Gaussian (the `Kernel` filter's sums are exact, since its kernel values are multiples of 1/256, but it leaves a 2-pixel border unfiltered) | ✓ | ✓ |
| PHP (Imagick) | ✓ | ✓ | `cropImage` + `setImagePage`; `exportImagePixels` / `importImagePixels` (Ubuntu's ImageMagick 6 Q16 scales 8-bit by 257 and back, which is exact) | grayscale, blur, tone curve, FFI display | ✓ | ✓ |
| Perl (Imager) | ✓ | ✗ (`#CREATOR: Imager`) | decode; `getsamples` for the buffer | grayscale, blur, header | ✓ | – |
| R (magick) | ✓ | ✓ | `image_crop`; `image_data` / `image_read` of a raw array; PPM bytes for the tcltk photo through `image_write(format = "ppm")` | grayscale, blur, tone curve (vectorised R, as in the stdlib row) | ✓ | ✓ |
| Common Lisp (opticl) | ✓ | ✗ (width and height on separate lines) | `crop-image` | grayscale, blur, tone curve, header | ✓ | ✓ |
| Rust (image) | ✓ | ✗ (`P5\n<w> <h> 255\n`) | `imageops::crop_imm` | grayscale (`to_luma8` is Rec. 709), blur, header | ✓ | ✓ |

Count: `image` is claimed by 12 variants (all picks except sharp), `photo-edit` by 13 (all picks except Imager).

*Build note (2026-12-11), PHP Imagick on macOS:* `pecl install imagick-3.8.1` does not compile against Homebrew PHP 8.6 ("use of undeclared identifier 'zo'" in `php_imagick_defs.h`), so the PHP image variant is `unsupported` on macOS for image and photo-edit. Windows (the PECL DLL zip, ImageMagick 7.1.1-46 Q16) and Ubuntu (`php-imagick` 3.7.0, ImageMagick 6.9.12 Q16) pass `check` for both tasks; there the variant uses Imagick for decode, encode and the photo-edit crop, and moves pixels as raw 8-bit `rgb`/`gray` blobs (`getImageBlob` / `readImageBlob`) instead of `exportImagePixels` / `importImagePixels`.

*Build note (2026-12-11), JS/TS sharp:* `linear(1, 20)` and `extract()` on raw RGB were byte-exact on both photo-edit inputs on Windows, Ubuntu and macOS (Node, Deno and Bun), so the variant keeps both.

---

## Borderline picks: owner decisions

Age (no release in the last 12 months, but the de facto choice and the repository is still active):

1. **cJSON (C)** 1.7.19 from 2025-09-09; the repository was last pushed 2026-09. Alternative:
   jansson 2.15.1 (2026-07, MIT, 3.4k ★).
2. **nlohmann/json (C++)** 3.12.0 from 2025-04-11; the repository is pushed daily and the library is
   by far the most used. No maintained alternative is close in use.
3. **Commons CSV (Java)** 1.14.1 from 2025-07-30. OpenCSV has the same age. Keep it, or drop CSV
   from the Java data variant.
4. **jsonlite (R)** 2.0.0 from 2025-03-27. It is the de facto R JSON package; no alternative.
5. **cassava (Haskell)** 0.5.4.1 from 2025-09-02 on Hackage (a 0.5.5.0 tag exists on GitHub from
   2026-02).
6. **http-client (Haskell)** 0.7.19 from 2025-03-21; http-client-tls was released 2026-03.
7. **csv (Rust)** 1.4.0 from 2025-10-17, two months past the cutoff.
8. **Hunchentoot and cl-ppcre (Common Lisp)**: tags from 2024-04. Quicklisp re-snapshots them
   (2026-11-29). Yason, Dexador and cl-csv have only git snapshots, no tagged releases.
9. **LuaSocket** 3.1.0 from 2022-07; the repository is active. No maintained Lua HTTP client
   exists (lua-http's last release was 2021). The alternative is "none".
10. **ftcsv (Lua)** 1.5.0 from 2025-08-16. Drop it if the policy is strict; Lua then has no CSV
    pick.

Judgement calls (⚑):

11. **Python web: FastAPI instead of the draft's Flask.** FastAPI leads both in downloads (576M vs
    166M a month) and in the latest JetBrains survey (38% vs 34%). It also needs uvicorn as the
    server.
12. **Kotlin web: Spring Boot instead of the draft's Ktor.** Spring is used by 61% of Kotlin
    back-end developers, Ktor by 51%. Ktor 3.6.2 (CIO engine, 19 jars) is the Kotlin-native
    alternative if the owner prefers it.
13. **Haskell web: Servant instead of Scotty.** Servant 45% vs Scotty 14% (State of Haskell
    2025). Servant is API-first; HTML goes through servant-lucid and forms through `FromForm`.
    The cost is about 130 packages versus Scotty's ~114.
14. **R web: plumber, not Shiny.** Shiny is now MIT and has about 14× the downloads, but it is a
    websocket and client-JavaScript framework. It cannot serve the spec's plain HTML pages, 303
    redirects or 422 responses, so it fails the design's "no client-side JavaScript" non-goal.
15. **PHP web: Laravel under `php artisan serve`.** That command is PHP's built-in server: single
    process on Windows, multi-worker only with `PHP_CLI_SERVER_WORKERS` on Linux and macOS.
    Production Laravel runs under php-fpm or Octane, so this row will understate Laravel.
16. **Lua web: Pegasus rather than Lapis.** Lapis is more starred (3.4k vs 473), but it runs on
    OpenResty (nginx + LuaJIT), which replaces the measured runtime. Pegasus has more LuaRocks
    downloads and runs on PUC Lua 5.5. **Lua 5.5 compatibility of all Lua rocks is untested**;
    most declare 5.1–5.4.
17. **Swift web: Vapor has no Windows support.** It runs on macOS and Linux only.
18. **Swift net: Alamofire** describes itself as "building but unsupported" on Linux and Windows
    (swift-corelibs-foundation gaps). Expect macOS only, or "none".
19. **JavaFX licence**: GPL-2.0 with Classpath Exception. The exception allows linking, but the
    licence is not on the policy's list.
20. **Electron (JS/TS)** and the alternatives Tauri/Wails are webview UIs. The widgets are HTML,
    and reading values back means JavaScript in the renderer. Electron runs on Node only, so
    there are no Deno or Bun rows.
21. **Rust gui: egui, although Tauri has more downloads** (22.8M vs 12.7M in 90 days). Tauri is a
    webview framework (it needs WebView2 or WebKitGTK); egui is the most common native one.
22. **Perl gui: Prima instead of Tk.** Tk is far more common but its last release was 2021.
    Prima needs X11 libraries on Linux and probably XQuartz on macOS.
23. **Common Lisp gui: McCLIM** is X11-only: Linux/WSLg works, macOS needs XQuartz, Windows is
    unsupported. The alternative is "none".
24. **VB gui: Avalonia** works from VB only code-only (no XAML or VB templates). That is unusual;
    the alternative is "none".
25. **Java and Kotlin net: OkHttp** is optional in spirit, because `java.net.http.HttpClient` is
    in the JDK. Likewise **axios (JS/TS)**: Node, Deno and Bun all have `fetch`. Both are kept
    because they are still the dominant explicit choice; the owner can set them to "none".
26. **Go data: shopspring/decimal** changes only `invoice`, which is int64-friendly anyway. The
    owner may prefer "none".
27. **JS CSV:** csv-parse, fast-csv and papaparse are within 20% of each other in downloads.
    csv-parse was chosen: it has zero dependencies, is maintained, and is the draft pick.
28. **Python gui:** install `PySide6-Essentials`, not the `PySide6` meta-package (6 wheels with
    WebEngine, several hundred MB).
29. **LuaRocks.org reported a security incident in September 2026** (banner on the site). Pin
    exact rock versions and record checksums.

Image group (added 2026-12-10):

30. **C image: libvips, not ImageMagick's MagickWand and not stb_image.** stb_image reads binary
    PNM but cannot write it, and it has no image operations. MagickWand is more starred (18.1k vs
    11.9k). On Windows it needs ImageMagick's installer or MSYS2 packages, and its convolve and
    level operations are floating point. libvips unpacks into `build/` on Windows. It is LGPL,
    which the policy allows with dynamic linking. Its integer convolution reproduces photo-edit's
    Gaussian formula, including the clamped edges.
31. **libvips vector path.** The exact Gaussian needs `vips_vector_set_enabled(FALSE)`, which turns
    off libvips' SIMD path for that call. If the owner thinks that handicaps the row, keep the
    Gaussian hand-written. libvips then still does decode, the lookup table, crop and encode.
32. **C#/VB: Magick.NET instead of SkiaSharp** (the name in the earlier note). SkiaSharp
    4.159.0 (MIT, 404M downloads) has no PNM codec: `SKEncodedImageFormat` lists BMP, GIF, ICO,
    JPEG, PNG, WBMP, WebP, PKM, KTX, ASTC, DNG, HEIF, AVIF and JPEG XL. Its filters are also float,
    so a SkiaSharp variant could claim neither task. Q8 rather than the more downloaded Q16: an
    8-bit quantum matches the data with no scaling.
33. **JS/TS sharp is a thin variant.** Its prebuilt libvips is built with `-Dppm=false`, so it
    cannot read or write PNM. On raw pixels it does the crop, and perhaps the brightness step. It
    claims `photo-edit` only. The alternative is "none". It is still the de facto JS image library
    (180.9M/week), and jimp has no PNM either.
34. **PHP Imagick.** The last release (3.8.1) is from 2025-11-26, 14 days before the cutoff (⚠).
    The licence is PHP-3.01: BSD-style, but not named in the policy's list. It also needs
    ImageMagick system packages on macOS and Ubuntu. Ubuntu 24.04's `php-imagick` is 3.7.0 on
    ImageMagick 6. Alternatives: build Imagick 3.8.1 against `libmagickwand-dev` into `build/`,
    or "none". GD (bundled) and Intervention Image have no PNM support.
35. **Common Lisp: opticl** has no commit since 2022-02 (⚠). Quicklisp still ships it, and it is
    the only Lisp image library in use (imago: 22 downloads/month). It loads 27 projects for a
    PNM read and a crop.
36. **Go: "none".** golang.org/x/image v0.49.0 (2026-12-09) has no PNM codec. Its packages are
    bmp, ccitt, tiff, webp, vp8 and vp8l, plus draw, font, math and vector. Stdlib `image` already
    gives the buffer and the crop. disintegration/imaging (5.8k ★) last released v1.6.2 in
    2019-11 and has no PNM. spakin/netpbm v1.4.0 (2026-12-01, BSD-3) is a maintained PNM codec
    for `image.Decode`, but it has 27 ★. The owner can take it as a decode/encode variant.
37. **Haskell: "none" instead of JuicyPixels** (the name in the earlier note). JuicyPixels
    3.3.10 (2026-11-17, BSD-3, 247 downloads in the last 30 days, 5 dependencies) has no PNM
    codec: PNG, JPEG, BMP, GIF, TGA, TIFF and HDR only. A JuicyPixels variant would only change
    the array type. The PNM packages are unmaintained: netpbm 1.0.4 (2021, read-only, 35 in 30
    days), hip 1.5.6.0 (2020), massiv-io 1.0.0.1 (2021). The alternative is a buffer-only
    JuicyPixels variant.
38. **Decode-only variants.** Java/Kotlin (TwelveMonkeys), Perl (Imager), Common Lisp (opticl)
    and Rust (image) write a PNM header that differs from the expected bytes (see
    [image](#image-image-processing)). They use the library to decode (and, except
    TwelveMonkeys, to crop) and write the output by hand. The alternative is "none" for these
    rows. They are kept because decoding is a real library step and these are the common
    libraries.
39. **C++: OpenCV is built from source on every OS.** The MinGW `g++` row cannot use the MSVC
    binaries, and Ubuntu's 4.6.0 would make the version differ per OS. Three modules with the
    other codecs off is a short CMake build into `build/`. Homebrew's `opencv` 5.1.0 (22
    dependencies) is the fallback on the Mac.
40. **Library pixel operations marked "verify"** in the image section are claimed only after
    `check` shows byte equality on both inputs. These are the libvips int sums, the OpenCV
    `CV_32F`/box sums and sharp's `linear`. The expected files are not changed to fit a library.

## "none" cells and reasons

* **First-party exists and is the norm:** C#/VB web (ASP.NET Core) and net (HttpClient); Go net
  (net/http). Swift data and Objective-C data (Foundation), R gui (tcltk), Swift gui and
  Objective-C gui (SwiftUI/AppKit on macOS).
* **No maintained, common library:** Fortran web, gui and net; Objective-C web and net (GCDWebServer
  and AFNetworking archived); PHP gui; Lua gui (lgi 2017); Swift data (CSV libraries stale).
* **Not applicable:** x86-64 Assembly in every group. Calling a C library from assembly would
  measure the C library.
* **image (added 2026-12-10):**
  * Swift and Objective-C: first-party ImageIO, Core Image and AppKit on macOS. Swift's
    cross-platform libraries are niche or stale (swift-image 553 ★, last release 0.8.0 in
    2024-09; GPUImage2/3 last pushed in 2024).
  * Go: no common library has a PNM codec (⚑ 36).
  * Haskell: JuicyPixels has no PNM codec, and the PNM packages are unmaintained (⚑ 37).
  * Lua: the lua-vips 1.1-12 rock declares `lua >= 5.1, < 5.5`, and the benchmark runs Lua 5.5.
    It also needs an FFI. leafo/magick needs LuaJIT (`lua == 5.1`; last rock 2021).
    lua-imlib2's last release was 2014.
  * Fortran: no Fortran image library with a release since 2020 (GitHub search; nothing in the
    fpm registry).
  * Assembly: not applicable.

---

## System installs the owner must approve

Everything not listed here installs into `build/` (venvs, `node_modules`, Cargo/Go/NuGet/Maven
caches, `build/perl5`, `build/R-lib`, `build/lua`, `build/quicklisp`, vendored headers).

### Windows (i9-14900KF)

| Install | For | Notes |
|---|---|---|
| **MSYS2 + `mingw-w64-ucrt-x86_64-gtk4`, `pkgconf`** (or reuse ghcup's `C:\ghcup\msys64` with the `mingw64` packages) | C gui (GTK 4), Haskell gui (gi-gtk4; also `gobject-introspection`) | The largest system install; about 1 GB with dependencies |
| *(optional)* MSYS2 `pcre2`, `zlib` | C data, Lua data and web | Can instead be built with CMake into `build/` (preferred) |

**New tools (project-local, no system change, listed for awareness):** composer.phar (PHP),
fpm 0.14.0 (Fortran), LuaRocks 3.13.0 (Lua), Coursier or a Gradle wrapper (Java/Kotlin), Quicklisp
client (Common Lisp), aqtinstall 3.3.0 (Qt download), and the zips for curl-for-win and
libmicrohttpd. Note: Strawberry Perl already bundles LWP, JSON::XS and Text::CSV_XS. The Perl
variants must load the pinned copies from `build/perl5` (`-Mlocal::lib`/`PERL5LIB` first), and the
stdlib Perl rows must keep not using them.

**image group on Windows (added 2026-12-10 for image): no system install.** These are all
project-local:

* the libvips zip `vips-dev-x64-web-8.19.0-static.zip` (C);
* the PECL zip `php_imagick-3.8.1-8.4-ts-vs17-x64.zip` (PHP; loaded by absolute path);
* an OpenCV 5.1.0 CMake source build (C++);
* Magick.NET's native ImageMagick, which ships in the NuGet package;
* the CRAN Windows binary of magick, which bundles ImageMagick.

### macOS (Mac mini M4, Homebrew)

| Install | For |
|---|---|
| **`brew install gtk4 gobject-introspection pkgconf`** | C gui, Haskell gui |
| **`brew install libmicrohttpd`** | C web (or build into `build/`) |
| *(optional)* `brew install pcre2` | C/Lua data (or build into `build/`) |
| **XQuartz** (cask) | Common Lisp gui (McCLIM), Perl gui (Prima) |
| **`brew install vips`** (8.19.0) *(added 2026-12-10 for image)* | C image (libvips) |
| **`brew install imagemagick`** (7.1.2-37) **+ `pecl install imagick`** (3.8.1, into Homebrew PHP) *(added 2026-12-10 for image)* | PHP image (Imagick) |

libcurl comes from the macOS SDK. Qt (aqtinstall), Electron, PySide6, JavaFX, Compose, Avalonia
and egui need nothing system-wide. Fyne needs the Xcode command-line tools, which are already present.
For image, Pillow, sharp, Magick.NET, image-rs, Imager, opticl, TwelveMonkeys and the CRAN binary of
magick need nothing system-wide. OpenCV is a source build into `build/`; Homebrew `opencv` is only a
fallback (⚑ 39).

### Linux (WSL Ubuntu 24.04)

| `apt install` | For |
|---|---|
| **`libgtk-4-dev pkg-config`** | C gui |
| **`libgirepository1.0-dev`** (+ the GTK above) | Haskell gui |
| **`libmicrohttpd-dev`** (1.0.1; or build 1.0.11 into `build/`) | C web |
| **`libcurl4-openssl-dev`** | C net; also R (httr2, plumber) when building from source |
| **`libpcre2-dev`** (or build into `build/`) | C data, Lua data |
| **`zlib1g-dev`** | Lua web (Pegasus → lzlib) |
| **`libssl-dev libsodium-dev`** | R web/net source builds (skip if Posit PPM binaries are used) |
| **`gcc libgl1-mesa-dev xorg-dev`** | Go gui (Fyne) |
| **`libxcb-cursor0 libxkbcommon-x11-0 libegl1 libfontconfig1`** | C++ gui (Qt via aqt), Python gui (PySide6) |
| **`libnss3 libatk-bridge2.0-0t64 libgtk-3-0t64 libgbm1 libasound2t64`** | JS/TS gui (Electron); libgtk-3 also serves JavaFX |
| **`libgtk-3-dev`** *(added 2026-12-12)* | C++ gui (wxWidgets, wxGTK); with `libcurl4-openssl-dev` for wxWebRequest |
| **`uuid-dev`** *(added 2026-12-12)* | C++ web (Drogon) |
| **`libx11-dev libxft-dev libxrender-dev libfontconfig1-dev libfreetype-dev`** | Perl gui (Prima) |
| *(runtime, usually already present with WSLg)* `libgl1`, `libice6`, `libsm6` | egui, Compose, Avalonia |
| **`libvips-dev`** (8.15.1) *(added 2026-12-10 for image)* | C image (libvips) |
| **`php-imagick`** (3.7.0, for the distro's PHP 8.3; ImageMagick 6.9.12) *(added 2026-12-10 for image)* | PHP image (Imagick) |
| **`libmagick++-dev`** (ImageMagick 6.9.12) *(added 2026-12-10 for image)* | R image (magick source build; the Posit PPM binary also needs the `libmagick++-6.q16` runtime) |

## Breadth additions, 2026-12-11 (owner approved)

The owner asked for more than one pick where a language has several common GUI toolkits or web
frameworks, because the GUI/web options score (`config/options.json`, METHODOLOGY "GUI and web
options") counts how many real options a language has. Only the main ones are added; first-party
ones rank higher than third-party ones. Each is checked on Windows, WSL and the Mac before it is
listed in `config/options.json`; until it has saved passing results it counts 0.

| Language | Variant | Packages (pinned) | Last release | Kind | Status |
|---|---|---|---|---|---|
| Python | `web-flask` | Flask 3.1.3, Werkzeug 3.1.9, Jinja2 3.1.6, MarkupSafe 3.0.4, itsdangerous 2.2.0, click 8.5.1, blinker 1.9.0, waitress 3.0.2 | Flask 2026-02-19, Werkzeug 2026-09-27; waitress 2024-11-16 (still current) | third | `check` ok on Windows, WSL, Mac (2026-12-11) |
| Python | `web-django` | Django 6.1.4, asgiref 3.13.0, sqlparse 0.6.1, tzdata 2026.6, waitress 3.0.2 | Django 2026-12-02 | third | `check` ok on Windows, WSL, Mac (2026-12-11) |
| Kotlin | `web-ktor` | Ktor 3.6.2 (CIO engine) + kotlinx-coroutines 1.11.0, kotlinx-io 0.9.3, kotlinx-serialization 1.13.0 (19 jars, `deps/web-ktor.lock`) | Ktor 2026-11-25 | first (JetBrains) | `check` ok on Windows, WSL, Mac (2026-12-11) |
| Java | `web-quarkus` | Quarkus 4.0.2 (`quarkus-rest-jackson`; 103 jars), built with Apache Maven 3.9.16 (`deps/Maven.java`, project-local) | Quarkus 2026-12-09 | third | `check` ok on Windows, WSL, Mac (2026-12-11) |
| JavaScript, TypeScript | `web-fastify-{node,deno,bun}` | Fastify 5.12.9, @fastify/formbody 9.0.2 (50 packages, `package-lock.json`) | Fastify 2026-12-11, formbody 2026-11-14 | third | `check` ok on Windows, WSL, Mac (2026-12-11) |
| Go | `web-echo` | github.com/labstack/echo/v5 v5.4.7 (no other modules) | 2026-11-20 | third | `check` ok on Windows, WSL, Mac (2026-12-11) |
| PHP | `web-symfony` | symfony/framework-bundle 7.4.26 LTS + 24 Symfony, PSR and polyfill packages (`composer.lock`) | 2026-12-10 (Symfony 8 needs PHP 8.4; Ubuntu 24.04 has 8.3) | third | `check` ok on Windows, WSL, Mac (2026-12-11) |
| Rust | `web-actix` | actix-web 4.22.0 (`default-features = false`, `macros`), serde 1.0.230, serde_json 1.0.157, tokio 1.54.1 (`Cargo.lock`; 104 crates on Windows, 105 on Linux/macOS) | 2026-12-08 | third | `check` ok on Windows, WSL, Mac (2026-12-11) |
| C++ | `web-drogon` | Drogon 1.9.14, trantor 1.5.29, jsoncpp 1.9.8, zlib 1.4, built from source as static libraries (`deps/drogon.sh`, SHA-256 pinned); Linux links the system `uuid-dev` (approved 2026-12-12) | Drogon 2026-10-12, trantor 2026-10-08, jsoncpp 2026-06-14, zlib 2026-11-05 | third | `check` ok on Windows, WSL, Mac (2026-12-11) |
| Swift | `web-hummingbird` | Hummingbird 2.29.0 + swift-log, swift-service-lifecycle, swift-http-types (named directly), 24 SwiftPM packages in `Package.resolved` | 2026-11-19 | third | `check` ok on WSL and Mac (2026-12-11); no Windows (SwiftNIO) |
| Perl | `web-dancer2` | Dancer2 2.3.0, Plack 1.0057 (HTTP::Server::PSGI) and 72 more CPAN distributions, appended to `third-party/dists.txt` in install order | Dancer2 2026-10-27, Plack 2026-10-24 | third | `check` ok on Windows, WSL, Mac (2026-12-11) |
| C++ | `gui-wx` | wxWidgets 3.3.4: on Windows the project's prebuilt `vc14x_x64` DLLs (base, net, core); on macOS and Linux built from source as static libraries (`deps/wxwidgets.sh`, SHA-256 pinned) | 2026-10-10 (3.4.0 is at rc1) | third | `check` ok on Windows and Mac (2026-12-11); Linux (wxGTK, static, over the system GTK 3) after the owner approved `libgtk-3-dev` (2026-12-12): `check` and a saved run ok on WSL (2026-12-12) |
| Java | `gui-swt` | org.eclipse.swt.<platform> 3.136.0 (one self-contained jar per OS, `deps/gui-swt.lock`) | 2026-12-07 | third | `check` ok on Windows, WSL, Mac (2026-12-11) |
| Rust | `gui-iced` | iced 0.14.0 (`advanced`, `image-without-codecs`; `Cargo.lock`, 165 crates on Windows, 246 on Linux, 158 on macOS) | 2025-12-07 ⚠ over a year old; active on master (commits 2026-12), 32k stars | third | `check` ok on Windows, WSL, Mac (2026-12-11); one WSL `ui-list` run gave no output, three re-runs passed (the WSLg winit flake egui also has) |
| Fortran | `gui-gtk4` | gtk-fortran 4.9.1 (core binding modules, built by `deps/gtk-fortran.sh` with the variant's gfortran, SHA-256 pinned) over the approved GTK 4 system install | 2026-11-25 | third | `check` ok on Windows, WSL, Mac (2026-12-11) |
| Lua | *(IUP, dropped)* | IUP 3.32 / iuplua | 2025-01-10 (last source commit 2026-03-06) | third | **Dropped by the owner (2026-12-12):** no longer supported for this project's Lua. Prebuilt Lua bindings exist for Lua 5.1–5.4 only (this project runs Lua 5.5 on Windows and the Mac) and there are no macOS binaries. Lua keeps no GUI option |

Server choice: both run on waitress (pure Python, on Flask's deployment list) because gunicorn,
the usual Linux server for both, does not run on Windows.

## Sources

Registries (queried 2026-12-10): [PyPI](https://pypi.org) / [pypistats](https://pypistats.org),
[npm](https://www.npmjs.com) / [npm downloads API](https://api.npmjs.org/downloads/),
[crates.io](https://crates.io), [NuGet](https://www.nuget.org), [Maven Central](https://central.sonatype.com),
[deps.dev](https://deps.dev), [Packagist](https://packagist.org), [MetaCPAN](https://metacpan.org),
[Hackage](https://hackage.haskell.org), [CRAN](https://cran.r-project.org) / [cranlogs](https://cranlogs.r-pkg.org) / [crandb](https://crandb.r-pkg.org),
[LuaRocks](https://luarocks.org), [Quicklisp dist 2026-11-29](http://beta.quicklisp.org/dist/quicklisp.txt) and
[Quicklisp download stats 2025-01](https://www.quicklisp.org/stats/2025/2025-01.csv),
[GNU libmicrohttpd](https://ftp.gnu.org/gnu/libmicrohttpd/), GitHub repository metadata (stars,
licences, releases, tags, archived flags) via the GitHub API.

Surveys: [JetBrains Python Developers Survey 2024](https://lp.jetbrains.com/python-developers-survey-2024/),
[State of Kotlin 2026](https://kotlinlang.org/state-of-kotlin-2026/),
[State of Haskell 2025 results](https://discourse.haskell.org/t/state-of-haskell-2025-results/13755) (Q22, web frameworks),
[Stack Overflow Developer Survey 2025](https://survey.stackoverflow.co/2025/technology/).

Image group (queried 2026-12-10): [Homebrew formula API](https://formulae.brew.sh/api/formula/vips.json),
[Launchpad, Ubuntu noble sources](https://api.launchpad.net/1.0/ubuntu/+archive/primary),
[PECL imagick](https://pecl.php.net/package/imagick) and its
[Windows builds](https://downloads.php.net/~windows/pecl/releases/imagick/3.8.1/),
[libvips/build-win64-mxe releases](https://github.com/libvips/build-win64-mxe/releases),
[Maven Central imageio-pnm](https://repo1.maven.org/maven2/com/twelvemonkeys/imageio/imageio-pnm/).
Library source that decides the checksum: libvips
[`convi.c`](https://github.com/libvips/libvips/blob/master/libvips/convolution/convi.c) and
[`conv.c`](https://github.com/libvips/libvips/blob/master/libvips/convolution/conv.c) (integer rounding,
edge copy, vector path), [`ppmsave.c`](https://github.com/libvips/libvips/blob/master/libvips/foreign/ppmsave.c);
[sharp-libvips `build/posix.sh`](https://github.com/lovell/sharp-libvips/blob/main/build/posix.sh) (`-Dppm=false`);
Pillow [`Filter.c`](https://github.com/python-pillow/Pillow/blob/main/src/libImaging/Filter.c),
[`Convert.c`](https://github.com/python-pillow/Pillow/blob/main/src/libImaging/Convert.c) and
[`PpmImagePlugin.py`](https://github.com/python-pillow/Pillow/blob/main/src/PIL/PpmImagePlugin.py);
OpenCV [`grfmt_pxm.cpp`](https://github.com/opencv/opencv/blob/5.x/modules/imgcodecs/src/grfmt_pxm.cpp);
ImageMagick [`coders/pnm.c`](https://github.com/ImageMagick/ImageMagick/blob/main/coders/pnm.c);
image-rs [`pnm/header.rs`](https://github.com/image-rs/image/blob/main/src/codecs/pnm/header.rs);
Imager [`pnm.c`](https://github.com/tonycoz/imager/blob/master/pnm.c);
TwelveMonkeys [`HeaderWriter.java`](https://github.com/haraldk/TwelveMonkeys/blob/master/imageio/imageio-pnm/src/main/java/com/twelvemonkeys/imageio/plugins/pnm/HeaderWriter.java);
opticl [`pnm.lisp`](https://github.com/slyrus/opticl/blob/master/pnm.lisp);
[SkiaSharp `SKEncodedImageFormat`](https://learn.microsoft.com/en-us/dotnet/api/skiasharp.skencodedimageformat).

Platform notes: [Alamofire README (Linux/Windows "building but unsupported")](https://github.com/Alamofire/Alamofire#requirements),
[Shiny licence on CRAN (now MIT)](https://cran.r-project.org/package=shiny).
