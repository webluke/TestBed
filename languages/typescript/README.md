# TypeScript

Strictly typed TypeScript (`src/<task>.ts`) using only the runtimes' built-in modules (`node:`
modules, and for the GUI tasks each runtime's FFI: `node:ffi`, `Deno.dlopen`, `bun:ffi`).
No npm packages, no `package.json`, no `tsc` build step: the `.ts` files run directly.

| Variant | How the types are removed | Run command | Tested here |
|---------|---------------------------|-------------|-------------|
| `node`  | built-in type stripping (types replaced by whitespace) | `node --experimental-ffi src/<task>.ts` | Node.js v26.3.1 (Windows 11 x64, Linux), v26.13.1 (macOS arm64) |
| `deno`  | built-in transpiler (swc) | `deno run --no-config --no-lock --allow-read --allow-write --allow-net --allow-ffi --allow-env=BENCH_HOLD_MS src/<task>.ts` | Deno 2.9.8 (Windows), 2.9.9 (Linux, macOS) |
| `bun`   | built-in transpiler | `bun run src/<task>.ts` | Bun 1.4.5 (Windows, Linux, macOS) |

See [`../javascript/README.md`](../javascript/README.md) for install commands (TypeScript needs
nothing extra) and for the Deno permission flags and Node's `--experimental-ffi` (both only
matter for the GUI tasks).

## Type-checking is not part of the run

All three runtimes only *erase* types; none of them type-checks when running. The code is
written to pass a strict check, which was verified with Deno's bundled compiler (it ships the
`node:` type definitions, so no `@types/node` download is needed):

```
deno check --no-config --no-lock languages/typescript/src/*.ts      # strict mode, 0 errors
```

Because Node.js only strips types, the sources use erasable syntax only: no `enum`, no
`namespace`, no constructor parameter properties, and type-only imports are marked with
`type` (`import { createServer, type IncomingMessage } from "node:http"`). No `any` is used.

## Design notes

* The algorithms, data structures and output code are the same as the JavaScript versions
  (typed arrays, flat `Float64Array` matrices, `number[]` + comparator sort, latin1 string scan +
  `Map<string, number>` for wordfreq, `Int32Array` CRC table, `node:http` server); see the
  JavaScript README for the reasoning. The TypeScript versions add interfaces/type aliases and
  split some programs into small typed functions.
* **Expected finding:** run-time performance should be practically identical to JavaScript,
  since the engine executes the same JavaScript after erasure. Any difference is load-time cost
  (stripping/transpiling a few KB) plus noise, and is visible mainly in the `hello` start-up time.

## Desktop and GUI tasks (json, csv, fswalk, gunzip, ui-window, ui-list)

Same facilities and algorithms as the JavaScript versions; see the tables in
[`../javascript/README.md`](../javascript/README.md):

| Task | Facility | GUI tier |
|------|----------|----------|
| `json` | `JSON.parse` / `JSON.stringify`; the parse result is assigned to declared interfaces (`JSON.parse` returns `any`, the one unchecked spot) | - |
| `csv` | hand-written RFC 4180 parser (no CSV reader in any of the runtimes) | - |
| `fswalk` | `node:fs` `readdirSync({ withFileTypes: true })` + `lstatSync` | - |
| `gunzip` | `node:zlib` `gunzipSync` (checks CRC-32 and size); header parsed by hand for `FNAME` | - |
| `ui-window` | Win32 `user32` (Windows), Xlib (Linux), AppKit via `objc_msgSend` (macOS), through the runtime's FFI | 3 on all three OSes |
| `ui-list` | Win32 `LISTBOX` (Windows), AppKit `NSTableView` + `NSArrayController` binding (macOS); **unsupported on Linux** (Xlib has no list control) | 3 on Windows and macOS |

TypeScript-specific points in the GUI files:

* The FFI layer types each bound C function from its signature: `bind(lib, { Name: [["ptr",
  "i32"], "ptr"] } as const)` yields `(a: Ptr, b: number) => Ptr` through a mapped type over the
  argument tuple, so a wrong argument count or kind is a compile error. `objc_msgSend` casts use a
  `const` type parameter (`msgSend(["f64", "f64", "f64", "f64"], "ptr")`).
* `node:ffi` and `bun:ffi` are loaded with `await import(specifier)` from a variable, so Deno's
  checker does not try to resolve modules that only exist in the other runtimes; their few
  functions are declared as small interfaces in the file. `Deno.dlopen` uses Deno's own types.
* Everything is erasable syntax (type aliases, `as const`, generics), so Node's type stripping
  runs these files unchanged.
* The GUI programs honour `BENCH_HOLD_MS` (the screenshot hold) exactly as the JavaScript
  versions do: each backend reports through a callback that writes stdout synchronously, then
  runs its event loop for that long, then closes.

## App tasks

The same facilities, algorithms and per-OS GUI backends as the JavaScript versions (see the "App
tasks" section of [`../javascript/README.md`](../javascript/README.md)), with types added:

* Records, form values and orders are interfaces; values from `JSON.parse` (which returns `any`)
  are assigned to them once, at the boundary, and checked by hand where the spec requires it
  (orders-api validates every field with type guards before using it).
* orders-api's source-text reviver (`context.source`) is newer than the `JSON.parse` signature in
  the bundled lib types, so the call goes through one cast to a reviver type with the `context`
  parameter.
* spreadsheet's syntax tree is a discriminated union (`{ k: "bin", op, a, b } | { k: "ref", ... }`),
  so `switch (node.k)` narrows each case; cell values are `number | CellError`.
* photo-edit and biz-desktop reuse the typed FFI layer of ui-window (`"u64"` added for Xlib's
  `unsigned long` results). biz-desktop's backends implement one `Ui` interface (list, form
  fields, title, hold, close), so the program logic is written once for Win32 and AppKit.
* `deno check --no-config --no-lock languages/typescript/src/*.ts` passes in strict mode for all
  the app files too.

## Third-party variants

The same libraries, versions, lock files, install step (`tp/setup.mjs`: `npm ci` into the build
folder, Electron's `install.js`) and behaviour as the JavaScript variants; see the
[JavaScript README](../javascript/README.md#third-party-variants) for the table, the reasons for
each pick and the differences (including the **Windows Electron empty first line**, which makes
`check` report `wrong-output` for `gui-electron` on Windows only). The sources are in
`src-<group>/<task>.ts`, derived from the TypeScript stdlib sources with the library calls typed.

| Variant | Library | Tasks |
|---|---|---|
| `web-express-{node,deno,bun}` | Express 5.3.0 (65 packages) | `http`, `biz-web`, `orders-api` |
| `web-fastify-{node,deno,bun}` | Fastify 5.12.9 + @fastify/formbody 9.0.2 (50 packages) | `http`, `biz-web`, `orders-api` |
| `gui-electron` (Node.js only) | Electron 45.7.0 ⚑ | `ui-window`, `ui-list`, `biz-desktop`, `photo-edit` |
| `data-csv-parse-{node,deno,bun}` | csv-parse 7.0.3 ⚑ | `csv`, `invoice` |
| `net-axios-{node,deno,bun}` | axios 1.22.0 ⚑ (26 packages) | `biz-desktop` (customer A's HTTP client only) |
| `image-sharp-{node,deno,bun}` | sharp 0.35.6 ⚑ | `photo-edit` only |

TypeScript specifics:

* Electron, csv-parse, axios and sharp ship their own type definitions. Express does not; the
  `@types/express` packages (10 more) are not installed, since all three runtimes only erase
  types. The Express sources import its types (`type Request`, `type Response`) all the same, so
  they read as typed code.
* Fastify ships its own types; the Fastify sources type their handlers with `FastifyRequest`
  and `FastifyReply` and pass `tsc --noEmit --strict` (checked outside the
  build).
* The Electron main process is a `.ts` file run directly: Electron 45's Node.js 24 strips the
  types at load time (`process.features.typescript` is `"strip"`), so there is no build step.
* Type-checking is not part of the run here either. `deno check --node-modules-dir=manual` passes
  for the Electron sources; for the npm packages with `/// <reference types>` directives
  (csv-parse, axios, sharp) Deno 2.9.8's checker stops with an internal error, so those sources
  were checked only by running them.
