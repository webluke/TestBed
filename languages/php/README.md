# PHP

Tested with **PHP 8.4.6** (CLI, ZTS, Visual C++ 2022 x64, official windows.php.net build) on Windows 11 x64,
PHP 8.6.0 (Homebrew, macOS 26 arm64) and PHP 8.3.6 (Ubuntu 24.04 `php-cli`).
Any PHP 8.2+ should work (the code relies on `strtolower()` being ASCII-only, which is the case since 8.2).

## Install

| OS | Command |
|----|---------|
| Windows | `winget install PHP.PHP.8.4` or `scoop install php` (or unzip a build from windows.php.net) |
| macOS | `brew install php` |
| Linux (Debian/Ubuntu) | `sudo apt install php-cli` |

No `php.ini` is needed: every setting the benchmark depends on is passed with `-d`.

## Variants

| Variant | Command | Notes |
|---------|---------|-------|
| `php` | `php -d memory_limit=-1 [-d extension=<path>/php_ffi.dll] -d opcache.enable_cli=0 src/<task>.php` | Plain Zend VM, no JIT. |
| `php-jit` | `php -d memory_limit=-1 [-d zend_extension=<path>/php_opcache.dll -d extension=<path>/php_ffi.dll] -d opcache.enable_cli=1 -d opcache.jit=tracing -d opcache.jit_buffer_size=64M src/<task>.php` | OPcache tracing JIT. |

The bracketed parts are Windows only.

* `memory_limit=-1`: the default 128 MB limit is too small for some default-size inputs
  (`sort` keeps 2M ints in a PHP array, `image` unpacks 5.76M bytes into an int array).
* OPcache is not compiled into PHP 8.4; it is a Zend extension that `php.ini` normally loads.
  The Windows zip ships it as `ext/php_opcache.dll` but has no `php.ini`, so the Windows `php-jit`
  variant loads it by absolute path (the `opcache` tool in `lang.json`; it must belong to the same
  PHP build as `php.exe`). Debian/Ubuntu `php-cli` and Homebrew `php` already load OPcache from
  their ini files, so the Linux/macOS variant only enables it for the CLI and turns on the JIT.
  (Passing `zend_extension=opcache` there would print a warning to stdout if the extension is
  missing.) From PHP 8.5 OPcache is always built in.
* FFI (used by the GUI tasks) is the same story on Windows: the zip ships `ext/php_ffi.dll` but
  loads it only from `php.ini`, so both Windows variants load it by absolute path (the `ffi` tool
  in `lang.json`, from the same build as `php.exe`). `dl()` is not an alternative: the ZTS build
  has no `dl()`. The run command applies to every task, but the cost is about 1 ms of start-up
  (`hello`: 48 to 49 ms, averaged over 30 runs). Homebrew and Debian/Ubuntu load FFI already.

## Design notes

* Every file uses `declare(strict_types=1);` and only core/bundled-by-default functions
  (no ext/sockets, mbstring, gmp, ...). PHP ints are 64-bit, so the LCG, the prime sum and the
  CRC-32 are exact without masking or bignums.
* `primes`: the flags are a binary string (1 byte per flag) instead of an array (~16 bytes per
  zval); the final walk uses `strpos()` to jump between `"\1"` bytes.
* `matmul`: arrays of arrays, `B` transposed with `array_column()`, i-j-k loop.
* `sort`: `sort($values, SORT_NUMERIC)` (zend_sort, hybrid insertion sort + quicksort).
* `wordfreq`: line by line with `fgets()` + `preg_match_all('/[a-z]+/')`, counted in an array;
  `array_multisort()` sorts by count desc, word asc (`SORT_STRING` is byte-wise).
* `fileio`: CRC-32 written in PHP over `unpack('C*', $chunk)` (no `crc32()` / `hash()`).
* `image`: flat int arrays, separable box blur, output written with `pack('C*', ...$out)`.
* `http`: PHP has no embeddable HTTP server API (`php -S` is a development server that runs a
  script per request), so this is a sequential server on core streams
  (`stream_socket_server()` / `stream_socket_accept()`, backlog 128), closing after each response.

* `json`: ext/json (always compiled in since PHP 8.0): `json_decode(..., true)` into arrays,
  `json_encode()` with `JSON_UNESCAPED_UNICODE`. PHP strings are UTF-8 bytes, so the code-point
  count of a note is the number of non-continuation bytes (`preg_match_all('/[^\x80-\xBF]/')`);
  mbstring is not used because the Windows build does not load it by default.
* `csv`: `fgetcsv()` with the escape character switched off (`''`), which makes it strict
  RFC 4180 (the default `"\\"` escape is a PHP extension to the format). Money in integer cents.
* `fswalk`: SPL `FilesystemIterator` (`SKIP_DOTS`) per folder with an explicit stack, so each
  folder's entry count is known for `empty_dirs`. PHP 7.1+ uses the wide-character file APIs on
  Windows, so non-ASCII names work there too.
* `gunzip`: ext/zlib is compiled into the Windows, Debian/Ubuntu and Homebrew builds.
  `gzdecode()` hides the FNAME field and the trailer, so the header is parsed by hand and the raw
  deflate stream is inflated with `inflate_init(ZLIB_ENCODING_RAW)` / `inflate_add()` in 1 MiB
  chunks; `inflate_get_read_len()` locates the trailer. Raw inflate does not check it, so the
  CRC-32 is the same hand-written table loop as `fileio` (64 KiB slices), not `hash('crc32b')`.
* `ui-window`, `ui-list`: PHP has no GUI toolkit, but the bundled **FFI** extension (PHP 7.4+)
  calls C libraries directly, which gives a tier-3 path (the OS API, called with what ships with
  the language):

  | OS | `ui-window` | `ui-list` |
  |----|-------------|-----------|
  | macOS | tier 3: AppKit via the Objective-C runtime (`objc_msgSend` through FFI) | tier 3: `NSTableView` + a data-source class created at run time |
  | Linux | tier 3: Xlib (`libX11.so.6`) | unsupported: Xlib has no list control |
  | Windows | tier 3: Win32 `STATIC` + `BUTTON` controls (user32 through FFI) | tier 3: Win32 `LISTBOX` |

  - FFI's default `ffi.enable=preload` allows it in the CLI on every OS. On Windows the run
    command loads `php_ffi.dll` (see Variants).
  - Windows: one `Win32` helper class (the same in all four GUI files) declares user32, kernel32
    and gdi32 functions in one `FFI::cdef()` scope per DLL. There are no PHP callbacks: the window
    class's `lpfnWndProc` is `DefWindowProcW` itself (taken from `GetProcAddress`), and the
    programs drive standard controls with `SendMessageW`. Strings go through
    `MultiByteToWideChar` / `WideCharToMultiByte` (CP_UTF8) into `uint16_t` arrays. One trap:
    casting a pointer `CData` to `uintptr_t` dereferences it, so a handle's address is read with
    `cast('uintptr_t *', FFI::addr($p))[0]`. `ShowWindow` + `UpdateWindow` + `RedrawWindow`
    (`RDW_UPDATENOW | RDW_ALLCHILDREN`) and a `PeekMessageW` drain are the first-paint signal; texts
    are read back with `GetWindowTextW` / `LB_GETTEXT`. `ui-list` puts all lines into one UTF-16
    buffer and passes `LB_ADDSTRING` a pointer to each line inside it, with `LB_INITSTORAGE` and
    `WM_SETREDRAW` off around the loop. At the default size (100,000 lines) a run takes 8 to 24 s
    on the test machine, and in an instrumented run 13.2 of 13.3 s went to `LB_ADDSTRING` inside
    user32: that is the list box's own cost (the C version, with the same loop, takes about
    6.5 s). The PHP side of the loop takes a few ms.
  - macOS: `objc_msgSend` must be called with each method's exact C prototype (on arm64 a
    variadic declaration passes arguments differently), so the `ObjC` helper creates one small
    `FFI::cdef()` scope per prototype. FFI struct types are not shared between scopes, so
    `CGRect` arguments are passed as `[x, y, w, h]` and built in the right scope. `ui-list`
    registers `BenchListSource` with `objc_allocateClassPair` / `class_addMethod`; its
    `numberOfRowsInTableView:` and `tableView:objectValueForTableColumn:row:` are PHP closures,
    which FFI turns into C function pointers. Texts are read back from the control with
    `preparedCellAtColumn:row:` + `stringValue`. `[window display]` is the first-paint signal.
  - Linux: Xlib has no widgets, so the label and the button are child windows whose text is
    their `WM_NAME` (`XStoreName`), drawn with `XDrawString` on `Expose`; the program waits for the
    first `Expose` of all three windows, then reads the names back with `XFetchName`.
  - Screenshot hold: with `BENCH_HOLD_MS` set, every GUI program (these two and the GUI apps
    below) prints, `flush()`es, then keeps its event loop running that long: `NSRunLoop
    runUntilDate:` on macOS, and on Linux `poll()` (libc, through FFI) on the X connection with
    `XPending` / `XNextEvent`, redrawing on every `Expose` (Xlib has no timers); on Windows a
    `SetTimer` and a `GetMessageW` / `DispatchMessageW` loop that ends on that timer's `WM_TIMER`.

## App tasks

Core functions and bundled-by-default extensions only (ext/json, ext/hash, PCRE, zlib, FFI):

| Task | Facility | Notes |
|------|----------|-------|
| `biz-web` | `stream_socket_server()` + a hand-written HTTP/1.1 server, one connection at a time | Not `php -S`: the built-in server runs a fresh copy of the script per request, so the edits the app keeps in memory would be lost (it would need a file or a database), and PHP has no embeddable server API. Query strings and form bodies are decoded by hand (`urldecode` per pair; `parse_str` would turn `a[b]` keys into arrays and mangle `.` and spaces in names). Heredoc templates with `htmlspecialchars(ENT_QUOTES \| ENT_SUBSTITUTE)`. |
| `orders-api` | the same server shape + ext/json | Serving one request at a time makes every change atomic (ids, state and journal line). `json_decode` without `assoc` keeps `{}` and `[]` apart; `2.0` and `2e0` decode to floats and are rejected. One deviation: an integer literal beyond 64 bits (say, 30 digits) also decodes to a float, so it gets 400 instead of 422 (no test input has one). Journal: `fwrite` + `fflush` per line. |
| `chat-server` | one `stream_select()` loop over non-blocking streams | No threads in the CLI and no `fork` on Windows, so select is the standard-library way. Each client has an output buffer, written after every read round, so slow readers never block the others. **Finding:** the Windows build's `select()` has `FD_SETSIZE` 256 and silently ignores every socket past the 256th (checked: a socket at index 256 is never reported ready), so 300 clients hung; sockets are now polled in groups of 250. |
| `invoice` | `fgets` + `explode` | 64-bit ints, so money (ten-thousandths, then cents) is exact; `intdiv` is the spec's `div`; one `fwrite` per invoice. |
| `log-analyzer` | `fgets` + `preg_match` | PCRE's `$` also matches before a final newline, so the expression is anchored with `\A...\z`. Numeric-string array keys become ints, so URLs are sorted with `strcmp`. |
| `spreadsheet` | one PCRE tokenizer expression + recursive descent into nested arrays | Kahn's algorithm; `sprintf('%.9e')` / `'%.NF'` for the output; dividing a float by `0.0` throws `DivisionByZeroError`, so the divisor is checked first. |
| `backup-sync` | `FilesystemIterator` + `hash_file('sha256')` + `copy()` | Integer-like path keys are cast back to strings before sorting with `SORT_STRING`. |
| `sensor-decode` | `fread` (64 KiB) + `strpos` to the next sync byte | Fields and the table-driven CRC-16 from `ord()` bytes; the slowest PHP app at default size (150 MB of bytes through the Zend VM). |
| `photo-edit` | `strtr` (tone curve) + unpacked rows (blur) + FFI | GUI tier 3: a 24-bit top-down DIB section (`CreateDIBSection`, filled with one `FFI::memcpy` after swapping R and B in the string) in a Win32 `STATIC` control with `SS_BITMAP` / `STM_SETIMAGE` on Windows, an `XImage` drawn with `XPutImage` on Linux, an `NSBitmapImageRep` in an `NSImageView` on macOS. |
| `biz-desktop` | the `http://` stream wrapper (customer A), `stream_socket_client` (customer B), FFI | GUI tier 3 on Windows and macOS, behind one `CustomerWindow` interface. Windows: Win32 `LISTBOX` (an edited row is replaced with `LB_DELETESTRING` + `LB_INSERTSTRING`), `EDIT` controls (multi-line for the notes, `\n` converted to `\r\n` and back), a `BS_AUTOCHECKBOX` button and a Save button. macOS: `NSTableView` bound to an `NSArrayController` (no data-source callbacks needed), `NSTextField`s, an `NSTextView` for the notes, `NSButton`s. Linux: Xlib has no list or text-entry controls. |

* The `http://` stream wrapper is PHP's built-in HTTP client: `fopen` with a stream context
  (`method`, `header`, `content`, `ignore_errors` so a 4xx is still read); the status line comes
  from `stream_get_meta_data()['wrapper_data']`. It adds `Content-Length` for the PUT body.
* **PHP 8.5+ deprecations seen on macOS (8.6.0):** reading `$http_response_header` and calling
  `FFI::new()` statically both print a "Deprecated" notice to **stdout** in the CLI, which broke
  the output checks; the code uses `stream_get_meta_data()` and `FFI::cdef()->new()` instead.

## Third-party variants

The `src/` rows use PHP's bundled extensions only. These variants use one common third-party
library per need group (the pick list is `docs/superpowers/specs/2026-12-10-third-party-picks.md`),
each with its own sources in `src-<variant>/` and only the tasks that library changes. All of them
run on the plain Zend VM without the JIT (`opcache.enable_cli=0`, like the `php` row), except the
Laravel and Symfony web servers, which run with OPcache (see below).

| Variant | Library | Tasks | Why this one |
|---|---|---|---|
| `web-laravel` | Laravel 13.46.0 ⚑ (`laravel/framework`, 75 Composer packages) | `http`, `biz-web`, `orders-api` | The PHP web framework (32.0M Packagist installs a month, 35.4k ★) |
| `web-symfony` | Symfony 7.4.26 LTS (`symfony/framework-bundle`, 25 Composer packages) | `http`, `biz-web`, `orders-api` | The second PHP web framework (10.9M installs a month); added 2026-12-11 for the GUI/web options score |
| `data-league-csv` | league/csv 9.31.1 (no dependencies) | `csv`, `invoice` | The PHP CSV library (13.2M a month). JSON, PCRE and 64-bit ints are built in, so only the CSV tasks change |
| `net-guzzle` | Guzzle 8.7.0 (9 packages) | `biz-desktop` (customer A's HTTP client only) | The PHP HTTP client (43.3M a month) |
| `image-imagick` | Imagick 3.8.1 ⚠ (PECL; Ubuntu: 3.7.0) over ImageMagick | `image`, `photo-edit` | The PHP ImageMagick binding; the bundled GD has no PNM codec |

There is no GUI pick for PHP. ⚠ Imagick's last release (3.8.1) is from 2025-11-26, over a year
before the pick list (owner decision 34); ⚑ Laravel is served by PHP's built-in server as `php artisan serve`
does, not php-fpm or Octane, so it understates production Laravel (owner decision 15); Symfony is
served the same way for the same reason. Symfony is the 7.4 long-term-support line because
Symfony 8 needs PHP 8.4 and Ubuntu 24.04 has PHP 8.3; 7.4.26 is from 2026-12-10.

**Install.** The Composer variants' build step runs `tp/setup.php`: it copies the task source
(and, for Laravel and Symfony, the application skeleton in `src-web-<framework>/app/`), `composer.json` and the
pinned `composer.lock` into the build folder and runs `composer install --no-dev
--classmap-authoritative` there, inside the same PHP process, with composer.phar 2.11.4
(downloaded once into `build/composer/`, SHA-256 checked; Composer's cache and home are under
`build/composer/` too). `composer.json` pins the platform to PHP 8.3.6, so one lock file serves
8.3 (WSL), 8.4 (Windows) and 8.6 (macOS). The artifact is the program plus `vendor/`. On Windows
the build line loads openssl and zip (and for Laravel mbstring and fileinfo, which Composer's
platform check requires; on Ubuntu, for Symfony, xml) with `-d extension=...`, as the run lines load FFI. Composer installs
take about 80-100 s for Laravel's 75 packages on Windows (unpacking the zips), 2-3 s on the Mac.

Imagick is never enabled in a php.ini, so the stdlib rows do not load it: the variant's run line
loads it with `-d extension=...`. **Windows:** the build step runs `tp/imagick.php`, which
downloads `php_imagick-3.8.1-8.4-ts-vs17-x64.zip` (the PECL build for this PHP 8.4 TS, with
ImageMagick 7.1.1-46 Q16 inside) once into `build/deps/dl/` (SHA-256 checked), unpacks it into
`build/deps/php/windows/imagick/` and copies the DLLs (31 MB) into the build folder; Windows finds
ImageMagick's DLLs there because the harness runs the program in that folder, and the artifact
counts them. **Ubuntu:** the system package `php-imagick` 3.7.0 (ImageMagick 6.9.12 Q16; approved
in the pick list, disabled with `phpdismod`), loaded with `-d extension=imagick`. **macOS:**
`unsupported`: `pecl install imagick-3.8.1` does not compile against Homebrew PHP 8.6 ("use of
undeclared identifier 'zo'" in `php_imagick_defs.h`).

**What behaves differently.**

* `web-laravel` is served the way `php artisan serve` serves an app: PHP's built-in web server
  with Laravel's `server.php` router, one process answering one request at a time, a fresh PHP
  request (and Laravel boot) per HTTP request. The run line is `php artisan bench:serve <task>
  <args>`, a command in the skeleton (`routes/console.php`) that does what `artisan serve` does
  plus three things the harness needs: it runs the task's start-up step (`boot_state()`: load the
  customers, replay the journal) before the server starts, passes the PHP settings to the server
  process (`--ini`: on Windows the extensions and OPcache that a php.ini would load; `artisan
  serve` passes none), and stops the server and exits with 0 after `/shutdown` (php -S cannot
  stop itself). Because every request is a fresh PHP request, `biz-web` and `orders-api` keep
  their state in Laravel's cache (file store, `storage/framework/cache`): one entry per customer or
  order, plus the id lists and the next id; one server process makes every change atomic.
  `orders-api` appends and flushes its journal line (`fopen 'ab'`, `fwrite`, `fflush`, no fsync)
  before it updates the cache and answers. OPcache is on for the server process (as in any PHP web
  deployment; without it every request recompiles the framework), the JIT is off. There is no
  `config/` folder and no `artisan optimize` (the route file also defines the task's functions).
  Contract details: `TrimStrings` and `ConvertEmptyStringsToNull` are removed (form values are
  stored unchanged); every response sets `Content-Length` (the built-in server does not); 404 for
  unknown paths, other methods (Laravel would answer 405), a trailing `/` (Laravel's router
  ignores it) and HEAD (`ExactPaths` middleware and the exception handler in
  `bootstrap/app.php`); the 303 has an empty body. Symfony's Response adds `; charset=UTF-8` to
  `text/*` types and `Cache-Control`/`Date` headers, and PHP adds `X-Powered-By`. **Ubuntu:**
  Laravel needs `ext-mbstring` and `ext-dom`. The approved packages `php8.3-mbstring` and
  `php8.3-xml` are installed but disabled globally (`phpdismod`), so the Linux build and run lines
  load only those two by name (`-d extension=mbstring -d extension=dom`, passed on to the server
  with `--ini`), as the Imagick variant loads `imagick`; the stdlib rows never see them.
* `web-symfony` is built the same way as `web-laravel`, with the Symfony equivalents. The
  application (`src-web-symfony/app/`) is a `MicroKernelTrait` kernel with FrameworkBundle only
  (`kernel.php`, configured in code, no `config/` folder), Symfony's pre-runtime front controller
  (`public/index.php`) and a launcher, `serve.php`, in place of the artisan command: it boots the
  kernel once (compiling the container and the routes into `var/cache/prod`), runs the task's
  `boot_state()`, then starts `php -S` with `public/index.php` as the router script, passes the
  `--ini` settings on, and exits with 0 after `/shutdown`. The task file is a controller class
  with attribute routes (`#[Route]`), registered as an autowired service so it gets `cache.app`,
  the filesystem cache pool that holds `biz-web`'s and `orders-api`'s state between requests (one
  item per customer or order, as in the Laravel row). `/shutdown` creates the stop file from a
  `kernel.terminate` listener, after the response is sent. Contract details: one request
  listener answers HEAD and a trailing `/` with 404 (Symfony routes HEAD to GET routes and
  redirects a trailing slash), and one exception listener turns Symfony's 404 and 405 into the
  task's `not_found()`. Query and form values are read with `all()`, because `InputBag::get()`
  throws on an array value such as `page[]=1`; Symfony leaves form values untrimmed. Pages are
  the same heredoc templates as the Laravel row, escaped with `htmlspecialchars` (Twig is not
  installed). **Ubuntu:** Composer's platform check needs `ext-xml` (required by
  framework-bundle), so the build line loads it with `-d extension=xml`; the mbstring polyfill
  covers `ext-mbstring`, so the run line loads nothing.
* `data-league-csv`: `Reader::from()` with the header row as keys and escaping off (strict RFC
  4180), records streamed from `getRecords()`; money stays integer, as in the stdlib row.
* `net-guzzle`: a Guzzle `Client` (base URI = the records server) does customer A's
  `GET /customers` and `PUT` (`json` option); customer B stays hand-written HTTP/1.1 on a stream
  socket. ext/curl is loaded (on Windows by path, like FFI), so Guzzle uses its cURL handler.
  Linux is `unsupported`, as in the stdlib row (Xlib has no list or text-entry controls).
* `image-imagick` uses ImageMagick for the steps with byte-exact output: PNM decode, PNM encode
  (the PGM/PPM coders write exactly `P5`/`P6\n<w> <h>\n255\n`) and photo-edit's crop
  (`cropImage` + `setImagePage`). Pixels cross as raw 8-bit strings (`getImageBlob` /
  `readImageBlob` with the `rgb` and `gray` formats), which is exact on the Q16 builds (x257 and
  back). Grayscale, the blurs and the tone table stay the stdlib code: ImageMagick's own
  operators are floating point. The photo-edit display is the stdlib FFI code. On Windows,
  loading the extension's 27 ImageMagick DLLs adds about 0.2 s of wall time per run.

## Known issues

- **One unexplained segfault on Linux (8.3.6, plain `php`):** the first `photo-edit` default-size
  check on WSL exited with 139 (SIGSEGV) and empty output; the next 37 runs of the same script
  (harness and direct, both variants) all passed. Seen 2026-12-10; not reproduced.

- **`php-jit` crashes intermittently on Windows (PHP 8.4.6 ZTS, VC++ 2022 x64).** On the
  `fileio` task at default size, about 1 run in 20 exits with `0xC0000005` (access violation)
  inside `php.exe`; the same script never fails on the plain interpreter (`php` variant). A
  crash in native code cannot be caused by the PHP script, so this is a bug in the OPcache
  tracing JIT build, not in `src/fileio.php`. The harness reports it as `runtime-error` when it
  happens during a measured run, which is the honest result for that toolchain. Seen 2026-12-10.
  The same build also corrupted memory in 2 of about 22 `php-jit` runs of `csv` at default size
  (once `zend_mm_heap corrupted`, exit `0xC0000409`; once a bogus "Undefined array key 1" warning
  from `explode('.', ...)` on a well-formed price), never on the plain interpreter (`php`) and
  never with the JIT on macOS (8.6.0) or Linux (8.3.6). Seen 2026-12-10.
