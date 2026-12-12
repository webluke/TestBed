# Kotlin

**Toolchain tested:** kotlinc-jvm 2.5.0 running on OpenJDK 25.0.5.1 LTS (HotSpot), Windows 11 x64.
The `http` task uses virtual threads, so programs need a **Java 21+** runtime.

## Install

| OS | Command |
|----|---------|
| Windows | `scoop install kotlin` (plus a JDK: `winget install Microsoft.OpenJDK.25`) |
| macOS | `brew install kotlin` (pulls in `openjdk`) |
| Linux | `sdk install kotlin` via [SDKMAN!](https://sdkman.io) or `sudo snap install kotlin --classic`, plus `sudo apt install openjdk-25-jdk` (the full package: `-headless` cannot run the GUI tasks) |

`kotlinc` itself runs on the JVM found through `JAVA_HOME` (or `java` on `PATH`).

## Build and run

```
kotlinc src/<task>.kt -include-runtime -d <out>/<task>.jar
java -jar <out>/<task>.jar <args>
```

A top-level `main` in `wordfreq.kt` compiles to the class `WordfreqKt`, and `-include-runtime`
writes it as the jar's `Main-Class`. **The jar bundles the whole Kotlin standard library**
(about 5.9 MB, even for `hello`), which is why the artifact is much larger than Java's class files;
it still needs an installed JRE. The JVM runs with **default flags** (no `-Xmx`, GC or JIT tuning).
`kotlinc` is slow to start (about 3-4 s per file here), which shows up in build time.

## Design notes

* "Standard library" for Kotlin/JVM means kotlin-stdlib plus the JDK, so `java.io`, `java.util`
  and `com.sun.net.httpserver` are used directly, as Kotlin developers do.
* **Output:** each program builds its output with `buildString`/one string and prints it once;
  floats use `"%.6f".format(Locale.ROOT, ...)`.
* **sort:** `ArrayList<Int>` (boxed `Integer`s on the JVM) and `MutableList.sort()`, which delegates
  to `java.util.Collections.sort` (TimSort). An `IntArray` would avoid boxing but is not a growable list.
* **wordfreq:** bytes are lower-cased in place, words become `String`s via ISO-8859-1, counted with
  `HashMap.merge`, sorted with `compareByDescending { it.value }.thenBy { it.key }`.
* **fileio:** hand-written CRC-32 on a plain `Int` with `ushr`; `UIntArray` would read better but is
  still an experimental (opt-in) API.
* **http:** the JDK's `HttpServer` with a `when` router and an `HttpExchange.reply` extension
  function; handlers on virtual threads; `/shutdown` replies, then `server.stop(1)` and `exitProcess(0)`.

## Desktop and UI tasks

Kotlin/JVM's standard library is kotlin-stdlib **plus the JDK** (the platform library every Kotlin/JVM
program runs on), so the JDK's `java.nio.file`, `java.util.zip` and Swing count as standard library here,
as they do for Java. Libraries such as kotlinx.serialization or kotlinx-io are separate downloads and are not used.

| Task | Standard-library facility | Notes |
|------|---------------------------|-------|
| `json` | none: hand-written parser + serializer (`json.kt`) | Neither kotlin-stdlib nor the JDK has a JSON API. Recursive descent into `Map`/`List`/`Long`/`Double`/`String`/`Boolean`/`null`; serializer is a `StringBuilder.appendJson` extension. Aggregation with `count`, `sumOf`, `groupingBy().eachCount()`. |
| `csv` | none: hand-written RFC 4180 reader (`csv.kt`) | Exposed as a lazy `Sequence<List<String>>` built with `sequence { yield(...) }`. Money in `Long` cents. |
| `fswalk` | JDK `Files.walkFileTree` | `kotlin.io.path.walk()` exists but reports neither empty folders nor the attributes it read, so the JDK visitor is used. |
| `gunzip` | JDK `java.util.zip.GZIPInputStream` | Checks the trailer CRC-32 and size itself; header parsed by hand for `FNAME`. |
| `ui-window` | Swing (`javax.swing`) | Same approach as Java: EDT via `invokeAndWait`, `paintImmediately` + `Toolkit.sync`, read back, `dispose`, `exitProcess(0)`. |
| `ui-list` | Swing `JList` + `DefaultListModel.addAll` | Prototype cell value for fixed row sizes; `ensureIndexIsVisible` for the middle item. |

**GUI tier: 1 on Windows, macOS and Linux** (Swing ships with the JDK that Kotlin/JVM requires).

* **File names with `-`:** `ui-window.kt` compiles to the class `Ui_windowKt`. `@file:JvmName` would give a
  nicer name, but kotlinc's `-include-runtime` jar writer then cannot find the main class, so it is not used.
* **Strings and order:** Kotlin/JVM strings are UTF-16 Java strings; `json` and `csv` sort with a code-point
  comparator (= UTF-8 byte order) and count code points with `codePointCount`.
* **stdout encoding:** `json`, `csv` and `fswalk` write UTF-8 bytes (`System.out` uses the platform encoding on Windows).
* **`AWT_FORCE_HEADFUL=true`** is set for the variant (`set_env`): only the macOS toolkit reads it, and it lets
  Swing open windows from a process not launched from the desktop session (e.g. over SSH). See the Java README.

### `awt` variant: plain AWT (GUI tier 1)

A second, default variant runs the four GUI tasks from `src-awt/` with **AWT** (`java.awt`,
the JDK's original toolkit with heavyweight peers: native controls on Windows, X11 windows on Linux).
Same kotlinc/JDK, same build and run commands, same approach as the [Java `awt` variant](../java/README.md#awt-variant-plain-awt-gui-tier-1):
the `Frame`/`List` overrides `paint` to signal the first paint, and all lines go into the `java.awt.List`
before its peer is created, since AWT has no `addAll` or redraw switch. `java.awt.List` is imported as
`AwtList` so it does not shadow Kotlin's `List`. On Windows the native `LISTBOX` makes 100,000 items take
about 21 s (see the Java README). `photo-edit` and `biz-desktop` are the Swing programs with AWT
widgets, as in Java: a `Canvas` paints the image, and the form is `java.awt.List`, `Label`, `TextField`,
`Checkbox`, `TextArea` and `Button` in a `GridBagLayout`; `CustomersWindow` keeps a `painted` latch.

## App tasks (biz-desktop … sensor-decode)

All ten use kotlin-stdlib plus the JDK (no kotlinx library, no Ktor) and run on Windows, Linux and
macOS in the `jvm` variant. They follow the Java programs' design (see the
[Java README](../java/README.md#app-tasks-biz-desktop--sensor-decode)), written as Kotlin:

| Task | Facility | Kotlin specifics |
|------|----------|------------------|
| `biz-desktop` | Swing + JDK `HttpClient` (pinned to HTTP/1.1) + `java.net.Socket` | A `CustomersWindow` class; widget access through an `onEdt { }` helper (`invokeAndWait` + `runCatching` to carry the result or exception back). |
| `photo-edit` | Swing + `BufferedImage` | `coerceIn` for the edge clamping; `exitProcess(0)` at the end. |
| `biz-web`, `orders-api` | JDK `com.sun.net.httpserver.HttpServer` | A `when` router on exact path and method; handlers on virtual threads; `orders-api` state in an `OrderStore` class whose members all run under `synchronized(lock)`. |
| `invoice` | `Long` arithmetic, `useLines` | Money as `Long` in the spec's integer units. |
| `log-analyzer` | `kotlin.text.Regex` (a wrapper over `java.util.regex`) | `matchEntire` + `destructured` names the groups. |
| `spreadsheet` | sealed class hierarchy + exhaustive `when` | C's `%.10g` written out with `BigDecimal`, as in Java. |
| `chat-server` | `ServerSocket` + virtual threads | kotlinx.coroutines would be the usual choice but is a separate library; outgoing items are a sealed `Outgoing` (text or end marker). |
| `backup-sync` | `kotlin.io.path` `walk()`, `copyTo`, JDK `MessageDigest` | `invariantSeparatorsPathString` for `/` separators. |
| `sensor-decode` | JDK `InputStream.readNBytes` | A `Decoder` class with the buffer and per-type statistics. |

* **JSON:** neither kotlin-stdlib nor the JDK has a JSON API (kotlinx.serialization is a separate
  download), so the apps that need it carry a small parser. Integers without fraction or exponent
  stay `Long` (`toLongOrNull() ?: BigInteger`), so the strict integer check is an `is` test.

## Screenshot hold (`BENCH_HOLD_MS`)

Every GUI program keeps its window open for `BENCH_HOLD_MS` ms after printing (for `bench shots`,
tasks/ui-window/README.md). The Swing programs use a one-shot `javax.swing.Timer` while the main
thread waits on a latch; the `awt` programs sleep on the main thread (AWT has no timer class) while
the EDT keeps running and repainting. Unset or empty changes nothing.

## Library variants (first-party and third-party)

Seven more variants, each running only the tasks its library changes, from its own `src-<variant>/`
folder (`source` in `lang.json`). The `jvm` sources stay library-free. The picks come from the
third-party pick list (`docs/superpowers/specs/2026-12-10-third-party-picks.md`).

**First-party** (`first_party` in `lang.json`): packages JetBrains, the developer of Kotlin,
publishes. They count in the report's "first-party only" view and keep a full dependency score:
`data-kotlinx` (kotlinx.serialization), `web-ktor` (Ktor) and `gui-compose` (Compose Multiplatform). Compose's
transitive jars include 17 Google `androidx` libraries (Compose's runtime is shared with Jetpack
Compose) and `org.jspecify`; they come in with JetBrains' package and are counted with it. The
others are third-party.

| Variant | Library (version) | Tasks | Why this library |
|---|---|---|---|
| `data-kotlinx` (first-party) | kotlinx.serialization-json 1.13.0 | `json` | JetBrains' own JSON library. |
| `data-kotlin-csv` | kotlin-csv 2.1.0 (+ kotlinx-coroutines, kotlinx-io) | `csv`, `invoice` | The common Kotlin CSV reader (by a third party, so the JSON variant is split from it). |
| `net-okhttp` | OkHttp 5.5.1 (+ Okio) | `biz-desktop` | Written in Kotlin; the most used JVM HTTP client outside the JDK. |
| `web-spring` | Spring Boot 4.2.0 + kotlin-reflect 2.5.0 | `biz-web`, `orders-api`, `http` | The de facto JVM web framework, with first-class Kotlin support. |
| `web-ktor` (first-party) | Ktor 3.6.2 (CIO engine; 19 jars with kotlinx-coroutines, kotlinx-io, kotlinx-serialization) | `biz-web`, `orders-api`, `http` | JetBrains' own Kotlin web framework; added 2026-12-11 for the GUI/web options score. |
| `gui-compose` (first-party) | Compose Multiplatform 1.13.0 (desktop; Skia through skiko 0.156.1) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | The standard Kotlin desktop UI. |
| `image-twelvemonkeys` | TwelveMonkeys imageio-pnm 3.15.3 (decode only) | `image`, `photo-edit` | No Kotlin-native image library is common; this is the standard ImageIO plugin set. |

**Install (project-local, reproducible).** Same mechanism as Java: build step 1 runs the shared
`languages/java/deps/Fetch.java` on `deps/<variant>.lock`, a list of SHA-256-pinned jars. It
downloads them into `build/maven/`, copies them into `{out}/lib/` and writes the `{out}/lib.args`
@argfile (`-cp` with every jar). `kotlinc` reads that @argfile, because it does not expand a
`lib/*` classpath wildcard. The program jar is built with `-include-runtime`, so `kotlin-stdlib` is
not in the lockfiles. Programs run with `java -cp {out}/<task>.jar{pathsep}{out}/lib/* Main`; every
source carries `@file:JvmName("Main")`. Compose needs the Google Maven repository and Gradle module
metadata. Coursier could not resolve them, so `gui-compose.lock` was resolved once with Gradle 9.9.4
(in `build/gradle/`, not needed to build). Its 45 platform-independent jars come from Maven Central
and Google Maven. Instead of skiko's 45 MB all-platform runtime, the lock lists one native skiko jar
per platform (`windows-x64`, `linux-x64`, `macos-arm64`), filtered by `os=`/`arch=`.

**`kotlinc.cmd` and `=`.** On Windows `kotlinc` is a batch file, and cmd splits its arguments at
`=`, so `-Xplugin=<jar>` and `-P plugin:...=...` arrive broken. Such options go into the @argfile
instead: Fetch appends any extra arguments (here `-Xplugin={composeplugin}`) to `lib.args`. The
Compose compiler plugin is the one shipped with the Kotlin compiler
(`lib/compose-compiler-plugin.jar`, same version as `kotlinc`; the `composeplugin` tool in
`lang.json` finds it). The Spring all-open plugin is not used, for the same reason: classes stay
`final`, and `@SpringBootApplication(proxyBeanMethods = false)` avoids CGLIB proxies.

**Differences from the stdlib row:**

* **`data-kotlinx`:** `Json.parseToJsonElement` with `buildJsonArray`/`addJsonObject` for `json`.
* **`data-kotlin-csv`:** `csvReader().readFromFile`/`readAllFromFile` for `csv` and `invoice`
  (`src-data-kotlin-csv/`, `deps/data-kotlin-csv.lock`).
* **`net-okhttp`:** OkHttp (`toRequestBody`, `execute().use { it.code }`) for the load and
  customer A; customer B stays on the raw socket; Swing window.
* **`web-spring`:** as Java's `web-spring` (in-code properties, a 404 advice, `byte[]` bodies for
  `Content-Length`, graceful exit), compiled with `-jvm-target 21 -java-parameters`. Spring's
  component scan finds nothing in a `kotlinc` jar, which has no directory entries, so the
  controllers are registered with `@Import(Routes::class, NotFoundAdvice::class)`. Jackson 3's
  `JsonNode` has member `map`/`any` functions that shadow Kotlin's extensions, so nodes are cast
  to `Iterable<JsonNode>` first.
* **`web-ktor`:** `embeddedServer(CIO, ...)` on `127.0.0.1`, built with `kotlinc` from
  `deps/web-ktor.lock` like the other variants (kotlin-reflect pinned to the compiler's 2.5.0).
  An interceptor in the `Plugins` phase answers a path that starts with `//` with 404 (Ktor
  would otherwise match it to `/`), and a catch-all `route("{...}")` answers every other unknown
  path or method with the spec's 404. JSON is built and read as kotlinx `JsonElement`s; an
  integer is a non-string primitive whose text matches `-?(0|[1-9][0-9]*)`, so `2.0` and `2e0`
  are rejected as in the stdlib row. Form values come from `receiveParameters()`, taking the last
  of a repeated key. `/shutdown` stops the server from a new thread (`stop(100, 2000)`), so the
  reply is sent first.
* **`gui-compose`:** `application(exitProcessOnExit = false) { Window { ... } }`; the window wraps
  its content (480x320 dp and so on). "Painted" is the second `withFrameNanos` callback in a
  `LaunchedEffect`, and the hold is `delay()` on Compose's UI dispatcher. Compose widgets keep no
  text property, so `ui-window` reads the label and button text from the text layout Compose drew
  (`onTextLayout`). `ui-list` uses `LazyColumn`, Compose's standard (lazy) list, with a
  `selectable` row for the selection. The count comes from `LazyListLayoutInfo.totalItemsCount`,
  the selected text from the drawn row, and items 0 and N-1 (not composed) from the list's data.
  `photo-edit` puts the pixels in a Skia `Bitmap` shown as an `ImageBitmap` and reads them back
  with `readPixels`. `biz-desktop` uses Material `TextField`s backed by `TextFieldState` (set and
  read through the state) and a stateless `Checkbox` whose Boolean state is set and read. HTTP and
  JSON stay as in the stdlib row. The run line adds `--enable-native-access=ALL-UNNAMED` for
  skiko's native library. skiko logs with `println`; for example, on WSLg it prints "Fallback to
  next API" when it finds no usable OpenGL and switches to software rendering. Its `Logger` is
  `internal`, so each program keeps the real stdout for its report and points `System.out` at
  stderr before anything else runs.
* **`image-twelvemonkeys`:** as Java's: decode with `ImageIO.read`; everything else, including
  the output header, is hand-written; `photo-edit` keeps Swing.
