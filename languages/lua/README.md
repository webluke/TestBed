# Lua

**Tested with:** Lua 5.5.0 (PUC-Rio reference interpreter) on Windows 11 x64 and macOS, Lua 5.4 on
Ubuntu 24.04. The sources
need Lua 5.3 or newer (64-bit integer subtype, native bitwise operators, `//`).
`table.create` (5.5) is used in `primes` when present and skipped otherwise.

## Install

| OS | Command |
|----|---------|
| Windows | `scoop install lua` (or the binaries from luabinaries.sourceforge.net) |
| macOS | `brew install lua` |
| Linux (Debian/Ubuntu) | `sudo apt install lua5.4` |

There is no build step: the harness runs `lua src/<task>.lua <args>`. It looks for `lua`,
then the versioned names (`lua5.5`, `lua5.4`, `lua54`, ...); on Linux the versioned names come
first because a plain `lua` there is often 5.1. Override with `config/local.json` if needed.

## Design notes

* **Standard library only.** Lua's library is intentionally tiny: `io`, `os`, `string`,
  `table`, `math`, `utf8`, `coroutine`. Everything here uses those.
* **http is unsupported**: there is no networking at all in the standard library. Sockets
  require the third-party LuaSocket C module (or another binding), which the rules exclude.
* **No LuaJIT variant.** LuaJIT implements Lua 5.1: no integer subtype, no `& | ~ >> <<`
  operators and no `//`. The 5.3+ sources (integer sums, CRC bit operations, integer floor
  division) cannot run on it unchanged, and the harness uses one source set per language.
* `primes`: a table of booleans (Lua has no byte array). `matmul`: tables of row tables,
  `i-k-j` loop order. `sort`: `table.sort` (C quicksort) with the built-in `<`.
* `wordfreq`: `string.lower` + `gmatch("[a-z]+")` (an explicit class; `%a` depends on the C
  locale) and a table as the hash map. String `<` uses `strcoll`, which is byte order in the
  "C" locale the standalone interpreter runs in.
* `fileio`: CRC-32 with native bit operators; bytes are fetched 4 KiB at a time with
  `string.byte(s, i, j)` (multiple returns packed into a table), about 2x faster than one
  `string.byte` call per byte.
* `image`: the PPM header is parsed with a single pattern whose `()` capture returns the pixel
  offset; output rows are built with `string.char(table.unpack(row))` and `table.concat`.

## Desktop and UI tasks

| Task | Status | How |
|------|--------|-----|
| `json` | implemented | No JSON in the standard library: a hand-written recursive-descent parser (RFC 8259, strict numbers and escapes, `\uXXXX` and surrogate pairs via `utf8.char`) and serializer. Tokens are found with anchored `string.find` patterns (`^` anchors at the init position), so most per-character work stays in the C pattern matcher. `null` is a sentinel table so that a key holding null stays present. Code points: `utf8.len`. |
| `csv` | implemented | No CSV reader: a hand-written RFC 4180 parser over the whole file (`string.find` to the next quote / separator, `""` unescaped with `gsub`). Integer cents with the 64-bit integer subtype. |
| `fswalk` | **unsupported** | The standard library cannot list a directory: `io`/`os` only open, remove and rename paths by name. Directory enumeration needs the third-party LuaFileSystem C module, `io.popen("dir")`/`ls` is shelling out, and PUC Lua has no FFI for `opendir`/`FindFirstFileW`. |
| `gunzip` | implemented | No compression in the standard library: a hand-written inflate (~150 lines: stored, fixed and dynamic Huffman blocks, one flat lookup table per Huffman code) plus gzip header/trailer handling and the table CRC-32 with native bit operators. Output bytes live in a table that is flushed (CRC + newline count) every 1 MiB, keeping the 32 KiB window. |
| `ui-window`, `ui-list` | **unsupported** | No GUI in the standard library, and PUC Lua has no FFI to call user32, AppKit or Xlib. Every GUI option (IUP, wxLua, LOVE, lua-ffi) is a third-party C module. GUI tier: none on any OS. |

## App tasks

| Task | Status | How |
|------|--------|-----|
| `invoice` | implemented | Lines split with `string.find`; 64-bit integer money with `//`. |
| `log-analyzer` | implemented | Lua has no regular expressions: one anchored Lua pattern per line plus a check of the bytes field, whose `(\d+\|-)` alternation patterns cannot express. |
| `spreadsheet` | implemented | `string.find` tokenizer, recursive-descent parser, Kahn's algorithm. Literals are forced to floats (`+ 0.0`) so integer arithmetic cannot wrap. `%.10g` on Windows (MSVCRT/UCRT) writes three-digit exponents (`1e+020`), so the exponent is normalised to two digits. |
| `sensor-decode` | implemented | `f:read(65536)` chunks, `string.find` to the next sync byte, table CRC-16 with native bit operators, `string.unpack` for the little-endian fields. |
| `biz-web`, `orders-api`, `chat-server` | **unsupported** | No networking in the standard library (as `http`): it cannot listen on a TCP port. LuaSocket is a third-party C module. |
| `biz-desktop` | **unsupported** | Needs a GUI and an HTTP client; the standard library has neither, and PUC Lua has no FFI. |
| `photo-edit` | **unsupported** | No GUI or image display (as `ui-window`). |
| `backup-sync` | **unsupported** | The standard library cannot list a directory (as `fswalk`). |

## Third-party variants

The `src/` rows use PUC Lua's standard library only. These variants use the common LuaRocks
modules of a need group (the pick list is `docs/superpowers/specs/2026-12-10-third-party-picks.md`),
each with its own sources in `src-<variant>/` and only the tasks those modules change:

| Variant | Library | Tasks | Why this one |
|---|---|---|---|
| `data-cjson-pcre2-ftcsv` | lua-cjson 2.1.0.10 + lrexlib-pcre2 2.9.4 + ftcsv 1.5.0 ⚠ (+ PCRE2 10.49, a C library) | `json`, `csv`, `invoice`, `log-analyzer` | lua-cjson is the JSON module (4.6M LuaRocks downloads), lrexlib-pcre2 the PCRE2 binding (118k), ftcsv the maintained CSV parser (2.0k) |
| `web-pegasus` | Pegasus 1.1.0 on LuaSocket 3.1.0 ⚠ (+ luafilesystem 1.9.0, mimetypes 1.1.0, lzlib 0.4.1.53) | `http`, `biz-web`, `orders-api` | The most downloaded Lua web server that runs on PUC Lua (7.4k; Lapis needs OpenResty) |

No variant for the other groups:

* **gui** and **image**: the pick list has none (lgi's last release was 2017, and no image library
  runs on PUC Lua 5.5). IUP was considered and dropped: its Lua bindings stop at Lua 5.4 and it
  has no macOS build, so it does not support this project's Lua 5.5.
* **net** (LuaSocket's `socket.http`): its only task is `biz-desktop`'s HTTP-client path, and
  `biz-desktop` also needs a GUI, which Lua has neither in its standard library nor in the pick
  list. With nothing to claim, no variant was built (see the dated note in the pick list).

⚠ ftcsv's last release was 2025-08-16 and LuaSocket's (a Pegasus dependency here) 2022-07-27,
both over a year ago. ftcsv is flagged in its variant's label; LuaSocket's repository is still
active.

**Install.** The rocks are pinned with their SHA-256 in `third-party/rocks.sha256` (LuaRocks.org
reported a security incident in 2026-09, so the downloaded `.src.rock` files are verified before
installing) and installed into the tree `build/lua/rocks` with LuaRocks 3.13.0. Linux and macOS:
`sh languages/lua/third-party/install.sh` builds LuaRocks into `build/lua/luarocks`, downloads and
checks the rocks and installs them, compiling the C modules against the interpreter the Lua rows
use (5.5 on macOS, 5.4 on Ubuntu; Lua headers from the system or the matching lua.org source
unpacked in `build/lua/deps`). It needs PCRE2 and zlib headers: Ubuntu `libpcre2-dev zlib1g-dev`,
macOS Homebrew `pcre2` and the SDK's zlib. Windows: PCRE2 10.49 and zlib 1.3.1 are built from
source with Strawberry Perl's MinGW gcc and CMake into `build/lua/deps` (static libraries; PCRE2
is linked into `rex_pcre2.dll`), and the LuaRocks 3.13.0 Windows binary installs the rocks with a
machine-local `build/lua/luarocks/config-5.5.lua` pointing at scoop's Lua 5.5 and those folders.
The run lines start with `lua -e "dofile[[languages/lua/third-party/paths.lua]]"`, which puts the
tree first on `package.path` and `package.cpath`; the stdlib rows never see it.

**What behaves differently.**

* `data-cjson-pcre2-ftcsv`: `json` decodes with `cjson.decode` (null is `cjson.null`) and writes
  each output object with `cjson.encode`, the array brackets by hand so an empty result is still
  `[]`. `csv` and `invoice` stream with `ftcsv.parseLine` (1 MiB buffers, one record at a time,
  keyed by the header). `log-analyzer` compiles the spec's regular expression unchanged with
  PCRE2, where the stdlib row needs a hand-written Lua pattern. Money stays in 64-bit integer
  cents.
* `web-pegasus`: Pegasus runs one blocking accept loop on LuaSocket (one request at a time),
  bound to 127.0.0.1; `Response:write` sends Content-Length and closes the connection. Routing
  uses the raw request target, because Pegasus' `path()` collapses `//` and the spec matches paths
  exactly. Its reason-phrase table has no 422, so phrases are given explicitly. Query and form
  decoding and the strict JSON (which keeps number text) stay hand-written; the `orders-api`
  journal is `f:write` + `f:flush` (no fsync). Pegasus' accept loop never returns, so `/shutdown`
  exits after its response is written. The rock does not declare Lua 5.5 support; it works on 5.5
  (Windows, macOS) and 5.4 (Ubuntu). lzlib/zlib come in through Pegasus' compress plugin and are
  not loaded by these programs.
