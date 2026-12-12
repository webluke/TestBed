# Java

**Toolchain tested:** OpenJDK 25.0.5.1 LTS (Microsoft Build of OpenJDK, HotSpot), Windows 11 x64.
The code needs **Java 21 or newer** (records, switch expressions, `List.getFirst/getLast`, virtual threads).

## Install

| OS | Command |
|----|---------|
| Windows | `winget install Microsoft.OpenJDK.25` (or `scoop bucket add java; scoop install temurin-lts-jdk`) |
| macOS | `brew install openjdk` (then `export JAVA_HOME=$(brew --prefix openjdk)`) |
| Linux | `sudo apt install openjdk-25-jdk` (or `openjdk-21-jdk`). The GUI tasks need the full package: `openjdk-25-jdk-headless` has no Swing/AWT X11 library (`libawt_xawt.so`) |

## Build and run

```
javac -d <out> src/<Task>.java
java -cp <out> <Task> <args>
```

Each task is one public class named after the task in PascalCase (`Wordfreq`, `Fileio`, ...),
because Java requires the file name to match the public class. The artifact is the output
folder of `.class` files (it needs an installed JRE to run). The JVM runs with **default flags**
(no `-Xmx`, GC or JIT tuning), so heap sizing is HotSpot's ergonomic default for the machine.

**Tool lookup:** on Windows the JDK 2x install folders are searched before `$JAVA_HOME` and `PATH`,
because older JDKs (8, 11) are often still first on `PATH`. On macOS/Linux, `$JAVA_HOME` is used
first, then Homebrew's `openjdk`, then `java` on `PATH`. Pin a specific JDK in `config/local.json` if needed.

## Design notes

* **Output:** each program builds its output in one `String`/`StringBuilder` and prints it once.
  Floats are formatted with `Locale.ROOT` so the decimal separator is always `.`.
* **sort:** uses `ArrayList<Integer>` + `List.sort` (TimSort on boxed integers) because the task
  asks for the standard growable list. A primitive `int[]` + `Arrays.sort` would be faster.
* **wordfreq:** bytes are lower-cased in place and words become `String`s via ISO-8859-1 decoding
  (a plain byte copy); counting uses `HashMap.merge`.
* **fileio:** hand-written table CRC-32 (`java.util.zip.CRC32` is deliberately not used); `>>>`
  gives the unsigned shift Java's signed `int` needs.
* **http:** `com.sun.net.httpserver.HttpServer` from the `jdk.httpserver` module. It ships with
  every standard JDK and is an exported, supported API (unlike `sun.*` internals), so it counts as
  standard library. Handlers run on virtual threads; `/shutdown` replies, then the main thread
  calls `server.stop(1)` (returns once in-flight exchanges finish) and `System.exit(0)`.

## Desktop and UI tasks

| Task | Standard-library facility | Notes |
|------|---------------------------|-------|
| `json` | none: hand-written parser + serializer (`Json.java`) | The JDK has no JSON API (JSON-P/Jakarta JSON is a separate library). Recursive descent into `LinkedHashMap`/`ArrayList`/`Long`/`Double`/`String`/`Boolean`/`null`; accepts any RFC 8259 text. |
| `csv` | none: hand-written RFC 4180 reader (`Csv.java`) | Character loop over the whole UTF-8 file; quoted fields, `""`, line breaks in quotes. Money in `long` cents. |
| `fswalk` | `java.nio.file.Files.walkFileTree` | `BasicFileAttributes` come with each entry (from the directory listing on Windows); a counter stack gives depth and empty folders. |
| `gunzip` | `java.util.zip.GZIPInputStream` | Checks the trailer CRC-32 and size itself. It skips `FNAME` without exposing it, so the header is also parsed by hand for the name. |
| `ui-window` | Swing (`javax.swing`) | `invokeAndWait` on the EDT, `setVisible(true)`, then `paintImmediately` + `Toolkit.sync` before reading the widgets back. |
| `ui-list` | Swing `JList` + `DefaultListModel.addAll` | One bulk insert; `setPrototypeCellValue` gives fixed row sizes (Swing's documented setting for long lists) so the list does not measure every row; `ensureIndexIsVisible` scrolls to the middle. |

**GUI tier: 1 on Windows, macOS and Linux.** Swing/AWT ships with every standard JDK.

* **Strings and order:** `String.compareTo` orders by UTF-16 unit, so `json` and `csv` sort with a small
  code-point comparator (= UTF-8 byte order). Code points in `json` are counted with `codePointCount`.
* **stdout encoding:** `System.out` uses the platform encoding on Windows (not UTF-8 when redirected), so
  `json`, `csv` and `fswalk` write their output as UTF-8 bytes with `System.out.writeBytes`.
* **Exit:** the GUI tasks `dispose()` the frame (after the screenshot hold, if set) and call `System.exit(0)`; AWT would also shut down by itself
  once no window is left, but only after a delay.
* **`AWT_FORCE_HEADFUL=true`** is set for the variant (`set_env` in `lang.json`). Only the macOS toolkit reads
  it: without it, the JDK refuses to open windows from a process that is not started from the logged-in
  desktop session (for example a benchmark run over SSH) with `HeadlessException` / "WindowServer is not
  available". It has no effect on Windows, Linux or the non-GUI tasks.
* **Linux:** Debian/Ubuntu split the JDK; `openjdk-*-jdk-headless` alone cannot run the GUI tasks
  (`HeadlessException: ... no headful library support was found`). Install `openjdk-25-jdk`.

### `awt` variant: plain AWT (GUI tier 1)

A second, default variant runs the four GUI tasks from `src-awt/` with **AWT**
(`java.awt`), the JDK's original toolkit that Swing sits on. Same JDK, same build and run commands.
Every AWT component has a heavyweight peer: on Windows the `Frame` is a Win32 window, `Button` a
native `BUTTON` and `java.awt.List` a native `LISTBOX`; on Linux (XToolkit) each component is its own
X11 window drawn by the JDK; on macOS (LWAWT) the components are drawn by the JDK inside one `NSWindow`.

* **First paint:** AWT has no `paintImmediately`, so the `Frame` (ui-window) or `List` (ui-list) overrides
  `paint(Graphics)`, which AWT calls when the OS asks it to paint; the first call releases a latch, then
  `Toolkit.sync` and the read-back run on the EDT.
* **Bulk insert:** `java.awt.List` has no `addAll` and no redraw switch. Items added before the peer
  exists are only stored in a Java `Vector`, and the peer gets them all at creation (`frame.pack()`; on
  Windows one `WListPeer.addItems` call), so all lines are added before packing.
* **Windows:** 100,000 items into the native `LISTBOX` took 21-26 s here (13 s CPU), against about 0.5 s
  on macOS and Linux: the Win32 `LISTBOX` slowdown described in the [ui-list task](../../tasks/ui-list/README.md#note-on-windows).
* **photo-edit:** the Swing program's pixel maths; the `BufferedImage` is drawn 1:1 by a `Canvas` whose
  `paint` releases the latch, and the centre pixel is read back with `getRGB`.
* **biz-desktop:** the Swing program's flow, HTTP and JSON with AWT widgets: `java.awt.List` (filled
  before `pack`, updated with `replaceItem`), `Label`, `TextField`, `Checkbox` (`setState`/`getState`),
  a `TextArea` for the notes (`\r\n` folded to `\n` on reading, to be safe) and a `Button`, laid out
  with `GridBagLayout`; the frame is sized from its insets to an 800x600 client area.

## App tasks (biz-desktop … sensor-decode)

All ten use the JDK only (no Maven dependency) and run on Windows, Linux and macOS in the
`hotspot` variant (the `awt` variant also runs `photo-edit` and `biz-desktop`).

| Task | JDK facility | Notes |
|------|--------------|-------|
| `biz-desktop` | Swing + `java.net.http.HttpClient` + `java.net.Socket` | `JList`/`DefaultListModel`, a `GridBagLayout` form, a `JTextArea` for the notes. The scripted flow runs on the main thread and touches widgets only through `invokeAndWait`; the network stays off the EDT. `HttpClient` is pinned to HTTP/1.1: its default HTTP/2 adds an `Upgrade: h2c` header on plain `http`. |
| `photo-edit` | Swing + `BufferedImage` | One 256-entry tone curve for brightness + contrast, separable integer blur, crop with `System.arraycopy`; the image is painted 1:1 by a small `JComponent`, the centre pixel read back with `getRGB`. |
| `biz-web`, `orders-api` | `com.sun.net.httpserver.HttpServer` | One context on `/` that routes by exact path and method (so a trailing `/`, another case or another method is 404); handlers on virtual threads. Bodies are always read to the end before replying. |
| `invoice` | `long` arithmetic, `TreeMap` | Money as `long` in the spec's integer units, half-up as `(x + d/2) / d`; prices parsed as integers, never via `double`. |
| `log-analyzer` | `java.util.regex` | `Matcher.matches()` matches the whole line, so no anchors are needed. |
| `spreadsheet` | sealed interface of records + pattern `switch` | Kahn's algorithm. C's `%.10g` written out with `BigDecimal` (exact binary value, 10 digits, half-even): Java's `%g` neither strips zeros nor rounds from the exact value. |
| `chat-server` | `ServerSocket` + virtual threads | A reader and a writer thread per connection, an unbounded `LinkedBlockingQueue` per client, one lock per room. The reader never closes the socket: QUIT and a lost connection enqueue an end marker, and the writer closes after sending `BYE`. |
| `backup-sync` | `Files.walkFileTree`, `MessageDigest` SHA-256, `HexFormat`, `Files.copy` | Output written as UTF-8 bytes (`System.out` uses the platform encoding on Windows). |
| `sensor-decode` | `InputStream.readNBytes` | 64 KiB chunks plus a carry-over of fewer than 13 bytes; table-driven CRC-16; signed bytes masked with `& 0xFF`. |

* **JSON:** the JDK has no JSON API, so the apps that need it carry a small RFC 8259 parser. It
  keeps a number without fraction or exponent as `Long` (or `BigInteger`), anything else as
  `Double`, so `orders-api`'s strict integer check is a type test. Pitfall: in
  `integer ? Long.valueOf(..) : Double.valueOf(..)` the conditional operator unboxes both sides
  and widens the `Long` to `double`; use `if`/`return`.
* **Form and query decoding:** `URLDecoder.decode(s, UTF_8)` after splitting on `&` and the first
  `=`; a repeated key keeps its last value.

## Screenshot hold (`BENCH_HOLD_MS`)

Every GUI program (`ui-window`, `ui-list`, `biz-desktop`, `photo-edit`, and the `awt` variant's
four) keeps its window open for `BENCH_HOLD_MS` ms after printing its output, for `bench shots`
(tasks/ui-window/README.md, "Screenshot hold"). Swing uses a one-shot `javax.swing.Timer` on the
EDT while the main thread waits on a latch, so the window keeps repainting. AWT has no timer class:
the `awt` programs sleep on the **main** thread while the EDT runs and repaints as usual. Unset or
empty changes nothing.

## Library variants (first-party and third-party)

Seven more variants, each running only the tasks its library changes, from its own `src-<variant>/`
folder (`source` in `lang.json`). The `hotspot` sources stay JDK-only. All picks come from the
third-party pick list (`docs/superpowers/specs/2026-12-10-third-party-picks.md`). `gui-javafx` is
first-party (`first_party` in `lang.json`): OpenJFX is an OpenJDK project, so it stays in the
report's "first-party only" view with a full dependency score, although it is downloaded on its own
since JavaFX left the JDK. The other six are third-party.

| Variant | Library (version) | Tasks | Why this library |
|---|---|---|---|
| `data-jackson` | Jackson databind 2.23.0 + Apache Commons CSV 1.14.1 ⚠ | `json`, `csv`, `invoice` | Jackson is the standard Java JSON library; Commons CSV the most used CSV reader. ⚠ Commons CSV: last release over a year ago. |
| `net-okhttp` | OkHttp 5.5.1 (+ Okio, kotlin-stdlib) | `biz-desktop` | The most used Java HTTP client outside the JDK. |
| `web-spring` | Spring Boot 4.2.0 (Spring MVC 7, embedded Tomcat 11, Jackson 3) | `biz-web`, `orders-api`, `http` | The de facto Java web framework. |
| `web-quarkus` | Quarkus 4.0.2 (Quarkus REST with Jackson, on Vert.x; 103 jars) | `biz-web`, `orders-api`, `http` | The second common Java web framework, built for fast start-up; added 2026-12-11 for the GUI/web options score. |
| `gui-javafx` (first-party) | OpenJFX 27.0.1.1 (base, graphics, controls) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | The Java UI after Swing. Licence: GPL-2.0 with Classpath Exception. |
| `gui-swt` | Eclipse SWT 3.136.0 (one platform jar: Win32, GTK 3 or Cocoa) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | The main Java toolkit outside OpenJDK, and the one with native widgets (Eclipse IDE's own); added 2026-12-11 for the GUI/web options score. Licence: EPL-2.0. |
| `image-twelvemonkeys` | TwelveMonkeys imageio-pnm 3.15.3 (decode only) | `image`, `photo-edit` | The standard ImageIO plugin set; the JDK's ImageIO has no PNM reader. |

**Install (project-local, reproducible).** No Maven or Gradle is needed to build. Each variant's
first build step runs `deps/Fetch.java` (JDK only), which reads `deps/<variant>.lock`: one line per
jar with its repository, `group:artifact:version[:classifier]` and SHA-256, plus optional
`os=`/`arch=` filters for per-platform jars. It downloads each jar into the shared cache
`build/maven/`, checks the SHA-256 (cache hits too), copies the jars into the task's `{out}/lib/`
and writes `{out}/lib.args`, a `-cp` @argfile for compilers that do not expand `lib/*`. The
lockfiles list every transitive jar, so `third_party` in `lang.json` matches them line for line.
They were generated once with Coursier 2.1.27 (`java Fetch.java lock <coords> build/maven` writes
the hashes). `javac`/`java` use `-cp {out}/lib/*`; JavaFX uses `--module-path {out}/lib`.

**Quarkus is built with Maven.** Quarkus does its work at build time (its Maven plugin generates
the application's bootstrap and indexes), so `web-quarkus` cannot be compiled with `javac` and a
classpath. Its build step runs `deps/Maven.java` (JDK only), which downloads Apache Maven 3.9.16
from Maven Central once into `build/maven-dist/`, checks its published SHA-512, and runs it in the
same JDK. Maven then builds `src-web-quarkus/pom.xml` for one task (`-Dbench.task`), with its
local repository in `build/m2/`; the pom pins the Quarkus BOM and every plugin version, so the
build is reproducible. The artifact is Quarkus's `fast-jar` layout, `{out}/quarkus-app/`, run
with `java -jar quarkus-run.jar`. `third_party` lists the 103 jars in `quarkus-app/lib/main`.

**Differences from the stdlib row:**

* **`data-jackson`:** `json` parses with `ObjectMapper.readTree` and builds the output from
  `ObjectNode`s; `csv` and `invoice` read through `CSVFormat.RFC4180`/`DEFAULT` with the header
  row. The money arithmetic and the sorting stay as in the stdlib row.
* **`net-okhttp`:** OkHttp's `Call.execute()` replaces `java.net.http.HttpClient` for the load and
  customer A's PUT. Customer B stays on the raw socket, and the window stays Swing.
* **`web-spring`:** the classes are in package `bench` (run as `bench.<Task>`) and are compiled
  with `-parameters`. Spring is configured in code (`setDefaultProperties`): `127.0.0.1`, no
  banner, `warn` logging, static resources off. Without static resources, an unknown path raises
  `NoHandlerFoundException`. A `@RestControllerAdvice` maps it and the method-not-supported error
  to the spec's 404 body. Responses are returned as `byte[]`/`String`, so `Content-Length` is set;
  Spring's streaming JSON converter would switch to chunked bodies above 8 KB. Shutdown calls
  `SpringApplication.exit` from a separate thread, so the in-flight response completes first.
  `orders-api` keeps one lock and an unbuffered `FileOutputStream` journal (flush without fsync, as
  in the stdlib row).
* **`web-quarkus`:** each task is one `@QuarkusMain` class with a nested JAX-RS resource
  (`@Path("/")`), in package `bench`. The port, `127.0.0.1`, no banner and `WARN` logging are set
  as system properties before `Quarkus.run`. An `ExceptionMapper` turns JAX-RS's not-found and
  method-not-allowed errors into the spec's 404. Bodies are returned as `byte[]` (JSON through the
  injected Jackson 3 `ObjectMapper`), so `Content-Length` is set rather than chunked; the
  `Location` header is set as given, because `Response.seeOther` would make it absolute.
  `/shutdown` calls `Quarkus.asyncExit` from the response's end handler, after the reply is sent.
  `orders-api` keeps the stdlib row's lock and flush-without-fsync journal. Start-up is about
  2 s on Windows, most of it the JVM loading Quarkus's runtime classes.
* **`gui-javafx`:** started with `Platform.startup`. "Painted" is the second `AnimationTimer` pulse
  after `show()`. `ListView` over an `ObservableList` uses `select` + `scrollTo`. `photo-edit` uses
  a `WritableImage` (byte RGB) in an `ImageView`, read back with `PixelReader.getArgb`. The hold is
  a `PauseTransition`. The run line adds `--enable-native-access=javafx.graphics`. On Windows the
  first start after boot spends about 3 s initialising Direct3D; later starts take about 0.7 s.
* **`gui-swt`:** SWT is single-threaded, so `main()` is the UI thread and runs the event loop
  itself (`readAndDispatch`/`sleep`); macOS needs `-XstartOnFirstThread`, so the macOS row has its
  own run line. "Painted" is the first `SWT.Paint` of the shell (`ui-window`), the table
  (`ui-list`, `biz-desktop`) or the canvas after it drew the image (`photo-edit`), then the events
  ready at that moment are handled too. The lists are virtual `Table`s (`SWT.VIRTUAL`, one
  column, rows filled by an `SWT.SetData` listener), SWT's control for many items; a replaced
  row is redrawn with `Table.clear`. `photo-edit` builds a 24-bit `ImageData`, draws the `Image`
  1:1 on a `Canvas` and reads the pixel back from it. `biz-desktop` keeps the JDK's `HttpClient`
  and the raw socket (SWT has no HTTP client) and makes the calls on the UI thread between event
  loop runs. The multi-line `Text` uses the platform's line delimiter (`\r\n` on Windows), so the
  notes are read back with it turned into `\n`. Linux uses SWT's GTK 3 port with the runtime
  `libgtk-3-0t64` already approved for JavaFX.
* **`image-twelvemonkeys`:** `ImageIO.read` decodes the PPM; `Raster.getPixels` gives the RGB
  samples. Grayscale, both blurs, the tone curve, the crop and the output header stay
  hand-written: TwelveMonkeys' PNM writer always adds a `# CREATOR` comment line, so it cannot
  write the expected bytes. `photo-edit` shows the result with Swing, as the stdlib row does.
