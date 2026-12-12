# Python

CPython, run straight from source (`python -P -X utf8 task.py`). Python is also the reference
implementation the expected outputs are generated from.

## GUI toolkit variants

| Variant | Tasks | Toolkit | GUI tier |
|---------|-------|---------|----------|
| `cpython` | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` (all OSes) | tkinter (`src/`) | 1 (standard library) |
| `ctypes` | `ui-window`, `photo-edit` (all OSes); `ui-list`, `biz-desktop` (Windows, macOS) | the OS windowing API through `ctypes` (`src-ctypes/`) | 3 (raw OS API) |

The `ctypes` variant calls the operating system's GUI API directly through the standard-library
`ctypes` FFI, with no tkinter and no third-party packages. It mirrors the C programs
(`languages/c/src/ui-*.c`) call for call:

* **Windows:** Win32 `user32`/`gdi32`: a window class whose procedure is a `WINFUNCTYPE` callback,
  `STATIC` and `BUTTON` controls, and a `LISTBOX` filled with `LB_ADDSTRING` after `WM_SETREDRAW`
  off and `LB_INITSTORAGE`. Every function gets explicit `argtypes`/`restype`, so 64-bit handles
  and `LPARAM`s are passed correctly.
* **macOS:** AppKit through `libobjc`. `objc_msgSend` is not really variadic, so each call goes
  through a `CFUNCTYPE` prototype built for that method's exact signature (cached per signature);
  `NSRect` is a `ctypes.Structure` of four doubles passed by value. The `NSTableView` data source
  is a class created at run time with `objc_allocateClassPair`, whose two methods are `ctypes`
  callbacks over the Python list of lines.
* **Linux:** Xlib (`libX11.so.6`) for `ui-window`: the label and the button are child windows that
  draw their own `WM_NAME` on `Expose`. `ui-list` and `biz-desktop` are not available: Xlib has no
  list control, text field or check box, and Xt with Athena/Motif are separate libraries. The
  variant is therefore declared twice in `lang.json`, once for Windows/macOS and once for Linux,
  where those two tasks are marked `unsupported`.
* **photo-edit:** the tkinter program's pixel maths (one lookup table through `bytes.translate`,
  separable blur), then the crop goes into the platform's own image object and the centre pixel is
  read back from it: a 32-bit top-down DIB section `BitBlt`ed in `WM_PAINT` (Windows), an
  `NSBitmapImageRep` in an `NSImageView` read with `getPixel:atX:y:` (macOS), a ZPixmap `XImage`
  drawn with `XPutImage` on `Expose` and read through its `get_pixel` function pointer, which is
  what the `XGetPixel` macro calls (Linux).
* **biz-desktop:** the tkinter program's HTTP (`urllib.request` for A, a socket for B), JSON and
  validation, with a native form behind one small interface: a `LISTBOX` plus `STATIC`, `EDIT`,
  check-box and push `BUTTON` controls on Windows (the multi-line notes `EDIT` gets `\r\n` and is
  read back with `\n`; `EM_SETLIMITTEXT 0` lifts the 32K limit), or an `NSTableView` with the
  run-time data source, `NSTextField`s, an `NSButton` check box and an `NSTextView` on macOS.

On Windows, filling the Win32 `LISTBOX` with 100,000 items is slow (tens of seconds) for the reason
given in `tasks/ui-list/README.md`; the cost is in the control, not in `ctypes`.

**macOS interpreter:** `lang.json` prefers `python3.14` on macOS. That matches the Windows
version, and Homebrew's Tk support (`python-tk@3.14`) is built for it. A newer Homebrew `python3`
can arrive as another package's dependency without Tk.

## Third-party variants

The `src/` rows use the standard library only. These variants use one common third-party library
per need group (the pick list is `docs/superpowers/specs/2026-12-10-third-party-picks.md`), each
with its own sources in `src-<variant>/` and only the tasks that library changes:

| Variant | Library | Tasks | Why this one |
|---|---|---|---|
| `web-fastapi` | FastAPI 0.167.0 + uvicorn 0.56.0 + Jinja2 3.1.6 + python-multipart 0.0.34 (17 packages) | `http`, `biz-web`, `orders-api` | The most used Python web framework (576M PyPI downloads a month, ahead of Flask; 38% in the JetBrains 2024 survey) |
| `web-django` | Django 6.1.4 + asgiref, sqlparse, tzdata, on waitress 3.0.2 (5 packages) | `http`, `biz-web`, `orders-api` | Second web framework by survey (35% in JetBrains 2024), the batteries-included one; added 2026-12-11 for the GUI/web options score |
| `web-flask` | Flask 3.1.3 + Werkzeug, Jinja2, MarkupSafe, itsdangerous, click, blinker, on waitress 3.0.2 (8 packages) | `http`, `biz-web`, `orders-api` | Third (34%), the micro-framework; added 2026-12-11 for the GUI/web options score |
| `gui-pyside6` | PySide6-Essentials 6.12.1 + shiboken6 (Qt 6 Widgets) | `ui-window`, `ui-list`, `photo-edit`, `biz-desktop` | The LGPL Qt binding (PyQt6 is GPL); 4.2M downloads a month |
| `data-pandas` | pandas 3.1.2 + NumPy 2.5.5, python-dateutil, tzdata | `csv`, `invoice`, `log-analyzer` | The dataframe library (726M a month). `json` is not claimed: the pick list maps a dataframe library to the CSV and log tasks only |
| `net-requests` | requests 2.34.2 + urllib3, idna, charset-normalizer, certifi | `biz-desktop` (HTTP-client path only) | The HTTP client (1.49B a month) |
| `image-pillow` | Pillow 13.0.0 | `image`, `photo-edit` | The image library (720M a month), no dependencies |

None of these picks has a last release older than a year, except waitress 3.0.2 (2024-11-16), the WSGI server under Flask and Django, which is still the current release and maintained by the Pylons project.

**Install.** Each variant's build step runs `third-party/install.py`, which installs the exact
versions in `third-party/<variant>.txt` (every package, transitive ones included) with
`pip install --no-deps --only-binary=:all: --target build/python-tp/<variant>`. A stamp file
records the requirements, the interpreter version and the platform, so later tasks of the same
variant return at once. The run line is
`python -I -X utf8 -c "<bootstrap>" build/python-tp/<variant> <source>`: the bootstrap puts that
folder first on `sys.path` and runs the source with `runpy`, in the same process (a venv's
`python.exe` on Windows is a launcher that starts a second process). `-I` keeps user
site-packages and `PYTHON*` variables out. The stdlib rows never see these folders. The artifact
of a variant is its installed package folder (PySide6 is about 220 MB, pandas about 80 MB).
Wheels exist for all three machines: CPython 3.14 on Windows and the Mac (`python3.14`, as the
stdlib rows), 3.12 on WSL Ubuntu 24.04. PySide6 on Ubuntu needs `libxcb-cursor0
libxkbcommon-x11-0 libegl1` (approved system packages); nothing else is system-wide.

**What behaves differently.**

* `web-fastapi` runs uvicorn with its pure-Python `h11` protocol on one asyncio loop (no
  `uvicorn[standard]`, so no uvloop or httptools) and `async def` handlers, so the event loop is
  the only lock. FastAPI's trailing-slash redirect is off, and its JSON 404/405 bodies are replaced
  by the contract's. uvicorn gets the selector event loop on every OS: with the Windows default
  (Proactor), CPython's `_call_connection_lost` can raise on a connection the client reset (the
  harness closes with RST), which skips `Server._detach`, and uvicorn's final `wait_closed()` then
  never returns (seen in about 1 in 5 `biz-web` checks). `orders-api` validates bodies with
  pydantic strict models called by hand, because the contract checks the order id before the
  body and wants 400 where FastAPI's automatic body validation answers 422.
* `web-flask` and `web-django` are WSGI apps on waitress, a pure-Python production WSGI server
  (one asyncore I/O thread, 4 worker threads, its default) that is on Flask's deployment list.
  gunicorn, the usual choice on Linux, does not run on Windows, so the same server is used on all
  three machines. With worker threads the shared state needs a lock, as in the stdlib rows.
  waitress collapses extra leading slashes before the app sees the path, so both check the raw
  `REQUEST_URI` for `//` (404). Flask's 405 and Django's per-view method checks answer the
  contract's 404, and Flask reads repeated query and form keys with `getlist(...)[-1]` (the
  contract's last value wins; `.get()` returns the first). Django is configured in the source
  file (`settings.configure`: no database, no apps, `CommonMiddleware` for `Content-Length`), with
  the module itself as the URLconf and the Django template language for `biz-web`. `/shutdown`
  returns a response whose `close()`, called by waitress after the body is written, asks the I/O
  thread to close the listening socket; the server loop ends once the last connection is closed.
* `gui-pyside6` waits for the first paint with an event filter on the window's first
  `QEvent.Paint`, then a zero-time `QTimer`. `ui-list` is `QListWidget.addItems` with
  `setUniformItemSizes(True)`. Only the GUI changes: HTTP, JSON and the photo-edit maths are the
  stdlib row's code.
* `data-pandas` reads every column as text with NA detection off and keeps money in int64
  (cents, ten-thousandths), never floats. There is no pyarrow, so text columns use pandas'
  Python-backed string type; on these tasks the variant is slower than the plain-Python row
  (about 2x on `invoice` and `log-analyzer` at the default size on Windows).
* `net-requests` changes only customer A's two requests. The session has `trust_env = False`, and
  A's PUT uses `json=`, which sends non-ASCII as `\u` escapes (the contract allows any escaping).
* `image-pillow` uses Pillow only for steps with byte-exact output: PNM decode and encode,
  `Image.point` for the brightness/contrast table, `Image.crop`, and `ImageTk` for the tkinter
  display and the pixel read-back. Grayscale and both blurs stay hand-written on Pillow's bytes:
  `convert("L")` rounds instead of flooring, `BoxBlur` rounds per pass, and `ImageFilter.Kernel`
  leaves a 2-pixel border unfiltered instead of clamping.
