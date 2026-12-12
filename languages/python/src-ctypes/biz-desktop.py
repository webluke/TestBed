"""Task: biz-desktop - customer records desktop client: load customers from the records server,
show them in a list and an edit form, validate and save two edits, read the widgets back.

GUI tier 3: no tkinter. The operating system's windowing API through the standard-library ctypes
module, as in ui-list.py here and languages/c/src/biz-desktop.c:
  - Windows: Win32 user32 controls: a LISTBOX (filled like ui-list: WM_SETREDRAW off,
    LB_INITSTORAGE, LB_ADDSTRING), STATIC labels, single-line EDIT fields, a BS_AUTOCHECKBOX
    BUTTON, a multi-line EDIT for the notes (it stores line ends as \r\n, so \n is converted on the
    way in and back on the way out) and a Save BUTTON. Values are set with SetWindowTextW /
    BM_SETCHECK and read back with GetWindowTextW / BM_GETCHECK; list items are replaced with
    LB_DELETESTRING + LB_INSERTSTRING and read back with LB_GETTEXT.
  - macOS: AppKit through libobjc's objc_msgSend: an NSTableView fed by a data-source class built
    at run time (as in ui-list.py), NSTextField labels and fields, an NSButton check box, an
    NSTextView for the notes and a Save NSButton. List items are read back through the table
    (-preparedCellAtColumn:row:), the form through -stringValue, -state and -string.
  - Linux: not supported. Xlib has no list control (or any widget), as in ui-list.
HTTP: urllib.request (the standard HTTP client API) for GET /customers and customer A's PUT;
customer B is loaded and saved with hand-written HTTP/1.1 requests over a plain socket. JSON: the
json module; request bodies are written with ensure_ascii=False, so non-ASCII text goes out as raw
UTF-8. The opener has an empty ProxyHandler, so system proxy settings never apply.
"""
import ctypes
import json
import os
import socket
import sys
import urllib.error
import urllib.request
from ctypes import c_char_p, c_int, c_long, c_uint, c_ulong, c_void_p

OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
FIELDS = ("name", "email", "phone", "credit_limit", "active", "notes")
TEXT_FIELDS = (("name", "Name"), ("email", "Email"), ("phone", "Phone"), ("credit_limit", "Credit limit"))


def validate(v: dict) -> list[str]:
    """The shared rules of biz-desktop and biz-web; returns failing fields in order."""
    errors = []
    if not 1 <= len(v["name"]) <= 100:            # len() counts code points
        errors.append("name")
    email = v["email"]
    at = email.find("@")
    if email.count("@") != 1 or at < 1 or "." not in email[at + 1:][1:-1]:
        errors.append("email")
    c = v["credit_limit"]
    if not (1 <= len(c) <= 7 and all("0" <= ch <= "9" for ch in c) and int(c) <= 1_000_000):
        errors.append("credit_limit")
    return errors


def body_for(cid: int, v: dict) -> bytes:
    record = {"id": cid, "name": v["name"], "email": v["email"], "phone": v["phone"],
              "credit_limit": int(v["credit_limit"]), "active": v["active"], "notes": v["notes"]}
    return json.dumps(record, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


def raw_request(port: int, method: str, path: str, body: bytes | None = None) -> tuple[int, bytes]:
    """One hand-written HTTP/1.1 exchange on a new TCP connection."""
    head = f"{method} {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n"
    if body is not None:
        head += f"Content-Type: application/json\r\nContent-Length: {len(body)}\r\n"
    head += "Connection: close\r\n\r\n"
    with socket.create_connection(("127.0.0.1", port)) as s:
        s.sendall(head.encode("ascii") + (body or b""))
        data = b""
        while True:
            chunk = s.recv(65536)
            if not chunk:
                break
            data += chunk
            end = data.find(b"\r\n\r\n")
            if end >= 0:
                lines = data[:end].decode("latin-1").split("\r\n")
                headers = {k.strip().lower(): val.strip() for k, _, val in (l.partition(":") for l in lines[1:])}
                length = int(headers.get("content-length", "-1"))
                if 0 <= length <= len(data) - end - 4:
                    break
    end = data.index(b"\r\n\r\n")
    status = int(data[:end].split(b" ", 2)[1])
    lines = data[:end].decode("latin-1").split("\r\n")
    headers = {k.strip().lower(): val.strip() for k, _, val in (l.partition(":") for l in lines[1:])}
    length = int(headers.get("content-length", str(len(data) - end - 4)))
    return status, data[end + 4:end + 4 + length]


def esc(s: str) -> str:
    return s.replace("\\", "\\\\").replace("\n", "\\n").replace("\t", "\\t")


def load() -> tuple[int, list[dict], dict]:
    """Step 1 and the edits file."""
    port = int(sys.argv[1])
    with open(sys.argv[2], encoding="utf-8") as f:
        edits = json.load(f)
    with OPENER.open(f"http://127.0.0.1:{port}/customers") as resp:
        customers = json.load(resp)["customers"]
    return port, customers, edits


def run_script(form, port: int, customers: list[dict], edits: dict) -> list[str]:
    """Steps 3 to 5 on a toolkit-specific form; returns the output lines (unescaped)."""
    def fill(c: dict) -> None:
        form.set_id(str(c["id"]))
        form.set_fields({"name": c["name"], "email": c["email"], "phone": c["phone"],
                         "credit_limit": str(c["credit_limit"]), "active": c["active"], "notes": c["notes"]})

    a, b = edits["a"], edits["b"]
    # Customer A: HTTP client API.
    aid = a["id"]
    form.select(aid - 1)
    fill(customers[aid - 1])
    form.set_fields(a["invalid"])
    a_errors = validate(form.read())
    form.set_fields(a["valid"])
    v = form.read()
    if validate(v):
        raise SystemExit(f"customer {aid}: valid edit failed validation")
    req = urllib.request.Request(f"http://127.0.0.1:{port}/customers/{aid}", data=body_for(aid, v),
                                 method="PUT", headers={"Content-Type": "application/json"})
    try:
        with OPENER.open(req) as resp:
            resp.read()
            a_status = resp.status
    except urllib.error.HTTPError as e:
        a_status = e.code
    form.set_item(aid - 1, f"{aid} {v['name']}")

    # Customer B: hand-written HTTP/1.1 over a socket.
    bid = b["id"]
    form.select(bid - 1)
    status, body = raw_request(port, "GET", f"/customers/{bid}")
    if status != 200:
        raise SystemExit(f"GET /customers/{bid}: status {status}")
    fill(json.loads(body))
    form.set_fields(b["valid"])
    v = form.read()
    if validate(v):
        raise SystemExit(f"customer {bid}: valid edit failed validation")
    b_status, _ = raw_request(port, "PUT", f"/customers/{bid}", body_for(bid, v))
    form.set_item(bid - 1, f"{bid} {v['name']}")

    # Read everything back from the widgets.
    v = form.read()
    return [
        f"window={form.title()}",
        f"customers={form.count()}",
        f"a.id={aid}",
        f"a.errors={','.join(a_errors)}",
        f"a.status={a_status}",
        f"b.id={bid}",
        f"b.status={b_status}",
        f"list.a={form.item(aid - 1)}",
        f"list.b={form.item(bid - 1)}",
        f"form.id={form.get_id()}",
    ] + [f"form.{f}={'true' if v[f] is True else 'false' if v[f] is False else v[f]}" for f in FIELDS]


def print_lines(lines: list[str]) -> None:
    sys.stdout.write("".join(esc(line) + "\n" for line in lines))
    sys.stdout.flush()


if sys.platform == "win32":
    # ============================================================== Win32
    from ctypes import wintypes

    user32 = ctypes.WinDLL("user32", use_last_error=True)
    gdi32 = ctypes.WinDLL("gdi32")
    kernel32 = ctypes.WinDLL("kernel32")

    LRESULT = ctypes.c_ssize_t
    WNDPROC = ctypes.WINFUNCTYPE(LRESULT, wintypes.HWND, c_uint, wintypes.WPARAM, wintypes.LPARAM)

    class WNDCLASSW(ctypes.Structure):
        _fields_ = [("style", c_uint), ("lpfnWndProc", WNDPROC), ("cbClsExtra", c_int), ("cbWndExtra", c_int),
                    ("hInstance", wintypes.HINSTANCE), ("hIcon", wintypes.HICON), ("hCursor", wintypes.HANDLE),
                    ("hbrBackground", wintypes.HBRUSH), ("lpszMenuName", wintypes.LPCWSTR),
                    ("lpszClassName", wintypes.LPCWSTR)]

    WM_DESTROY, WM_SETREDRAW, WM_SETFONT, WM_TIMER = 0x0002, 0x000B, 0x0030, 0x0113
    LB_ADDSTRING, LB_INSERTSTRING, LB_DELETESTRING, LB_SETCURSEL = 0x0180, 0x0181, 0x0182, 0x0186
    LB_GETTEXT, LB_GETTEXTLEN, LB_GETCOUNT, LB_INITSTORAGE = 0x0189, 0x018A, 0x018B, 0x01A8
    LB_ERR, LB_ERRSPACE = -1, -2
    BM_GETCHECK, BM_SETCHECK, EM_SETLIMITTEXT = 0x00F0, 0x00F1, 0x00C5
    WS_OVERLAPPEDWINDOW, WS_CHILD, WS_VISIBLE = 0x00CF0000, 0x40000000, 0x10000000
    WS_VSCROLL, WS_HSCROLL, WS_TABSTOP, WS_EX_CLIENTEDGE = 0x00200000, 0x00100000, 0x00010000, 0x0200
    LBS_NOTIFY, LBS_NOINTEGRALHEIGHT = 0x0001, 0x0100
    ES_MULTILINE, ES_AUTOVSCROLL, ES_AUTOHSCROLL, ES_WANTRETURN = 0x0004, 0x0040, 0x0080, 0x1000
    BS_PUSHBUTTON, BS_AUTOCHECKBOX = 0x0000, 0x0003
    CW_USEDEFAULT, SW_SHOWNORMAL, PM_REMOVE = -0x80000000, 1, 1
    COLOR_BTNFACE, DEFAULT_GUI_FONT, IDC_ARROW = 15, 17, 32512

    kernel32.GetModuleHandleW.restype = wintypes.HMODULE
    kernel32.GetModuleHandleW.argtypes = [wintypes.LPCWSTR]
    user32.DefWindowProcW.restype = LRESULT
    user32.DefWindowProcW.argtypes = [wintypes.HWND, c_uint, wintypes.WPARAM, wintypes.LPARAM]
    user32.LoadCursorW.restype = wintypes.HANDLE
    user32.LoadCursorW.argtypes = [wintypes.HINSTANCE, c_void_p]
    user32.RegisterClassW.restype = wintypes.ATOM
    user32.RegisterClassW.argtypes = [ctypes.POINTER(WNDCLASSW)]
    user32.UnregisterClassW.argtypes = [wintypes.LPCWSTR, wintypes.HINSTANCE]
    user32.AdjustWindowRect.argtypes = [ctypes.POINTER(wintypes.RECT), wintypes.DWORD, wintypes.BOOL]
    user32.CreateWindowExW.restype = wintypes.HWND
    user32.CreateWindowExW.argtypes = [wintypes.DWORD, wintypes.LPCWSTR, wintypes.LPCWSTR, wintypes.DWORD,
                                       c_int, c_int, c_int, c_int, wintypes.HWND, wintypes.HMENU,
                                       wintypes.HINSTANCE, c_void_p]
    user32.SendMessageW.restype = LRESULT
    user32.SendMessageW.argtypes = [wintypes.HWND, c_uint, wintypes.WPARAM, wintypes.LPARAM]
    # The same function with a string LPARAM, for LB_ADDSTRING/LB_INSERTSTRING.
    send_string = ctypes.WINFUNCTYPE(LRESULT, wintypes.HWND, c_uint, wintypes.WPARAM, wintypes.LPCWSTR)(
        ("SendMessageW", user32))
    user32.SetWindowTextW.argtypes = [wintypes.HWND, wintypes.LPCWSTR]
    user32.GetWindowTextLengthW.argtypes = [wintypes.HWND]
    user32.GetWindowTextW.argtypes = [wintypes.HWND, wintypes.LPWSTR, c_int]
    user32.ShowWindow.argtypes = [wintypes.HWND, c_int]
    user32.UpdateWindow.argtypes = [wintypes.HWND]
    user32.DestroyWindow.argtypes = [wintypes.HWND]
    user32.SetTimer.argtypes = [wintypes.HWND, ctypes.c_size_t, c_uint, c_void_p]
    user32.PeekMessageW.argtypes = [ctypes.POINTER(wintypes.MSG), wintypes.HWND, c_uint, c_uint, c_uint]
    user32.GetMessageW.argtypes = [ctypes.POINTER(wintypes.MSG), wintypes.HWND, c_uint, c_uint]
    user32.TranslateMessage.argtypes = [ctypes.POINTER(wintypes.MSG)]
    user32.DispatchMessageW.restype = LRESULT
    user32.DispatchMessageW.argtypes = [ctypes.POINTER(wintypes.MSG)]
    user32.PostQuitMessage.argtypes = [c_int]
    gdi32.GetStockObject.restype = wintypes.HGDIOBJ
    gdi32.GetStockObject.argtypes = [c_int]

    @WNDPROC
    def window_proc(hwnd, msg, wp, lp):
        if msg == WM_TIMER:                                    # BENCH_HOLD_MS ended
            user32.DestroyWindow(hwnd)
            return 0
        if msg == WM_DESTROY:
            user32.PostQuitMessage(0)
            return 0
        return user32.DefWindowProcW(hwnd, msg, wp, lp)

    def get_text(hwnd) -> str:
        buf = ctypes.create_unicode_buffer(user32.GetWindowTextLengthW(hwnd) + 1)
        user32.GetWindowTextW(hwnd, buf, len(buf))
        return buf.value

    class Form:
        """The Customers window: Win32 controls, every value set into and read from them."""

        def __init__(self, inst, rows: list[str]) -> None:
            r = wintypes.RECT(0, 0, 800, 600)
            user32.AdjustWindowRect(ctypes.byref(r), WS_OVERLAPPEDWINDOW, False)
            self.win = user32.CreateWindowExW(0, "BenchBizWindow", "Customers", WS_OVERLAPPEDWINDOW,
                                              CW_USEDEFAULT, CW_USEDEFAULT, r.right - r.left, r.bottom - r.top,
                                              None, None, inst, None)
            if not self.win:
                raise SystemExit("CreateWindow failed")
            font = gdi32.GetStockObject(DEFAULT_GUI_FONT)

            def child(cls: str, text, style: int, x: int, y: int, w: int, h: int, ex: int = 0, cid: int = 0):
                hwnd = user32.CreateWindowExW(ex, cls, text, WS_CHILD | WS_VISIBLE | style, x, y, w, h,
                                              self.win, cid, inst, None)
                if not hwnd:
                    raise SystemExit(f"CreateWindow {cls} failed")
                user32.SendMessageW(hwnd, WM_SETFONT, font, False)
                return hwnd

            self.list = child("LISTBOX", None, WS_VSCROLL | WS_TABSTOP | LBS_NOINTEGRALHEIGHT | LBS_NOTIFY,
                              0, 0, 300, 600, WS_EX_CLIENTEDGE, 1)
            user32.SendMessageW(self.list, WM_SETREDRAW, False, 0)
            user32.SendMessageW(self.list, LB_INITSTORAGE, len(rows), sum(len(s) + 1 for s in rows) * 2)
            for i, row in enumerate(rows):
                res = send_string(self.list, LB_ADDSTRING, 0, row)
                if res == LB_ERR or res == LB_ERRSPACE:
                    raise SystemExit(f"LB_ADDSTRING failed at item {i}")
            user32.SendMessageW(self.list, WM_SETREDRAW, True, 0)

            lx, fx, fw = 316, 410, 370
            child("STATIC", "Id", 0, lx, 16, 90, 22)
            self.id_label = child("STATIC", "", 0, fx, 16, fw, 22)
            self.edits = {}
            for row, (field, title) in enumerate(TEXT_FIELDS, start=1):
                y = 16 + row * 32
                child("STATIC", title, 0, lx, y + 3, 90, 22)
                self.edits[field] = child("EDIT", "", WS_TABSTOP | ES_AUTOHSCROLL, fx, y, fw, 24,
                                          WS_EX_CLIENTEDGE, 10 + row)
            self.check = child("BUTTON", "Active", WS_TABSTOP | BS_AUTOCHECKBOX, fx, 176, fw, 22, 0, 20)
            child("STATIC", "Notes", 0, lx, 211, 90, 22)
            self.notes = child("EDIT", "", WS_TABSTOP | WS_VSCROLL | WS_HSCROLL | ES_MULTILINE | ES_AUTOVSCROLL
                               | ES_AUTOHSCROLL | ES_WANTRETURN, fx, 208, fw, 300, WS_EX_CLIENTEDGE, 21)
            user32.SendMessageW(self.notes, EM_SETLIMITTEXT, 0, 0)       # no 32K limit
            child("BUTTON", "Save", WS_TABSTOP | BS_PUSHBUTTON, fx + fw - 90, 524, 90, 28, 0, 22)

        def select(self, i: int) -> None:
            user32.SendMessageW(self.list, LB_SETCURSEL, i, 0)          # selects and scrolls into view

        def set_id(self, text: str) -> None:
            user32.SetWindowTextW(self.id_label, text)

        def set_fields(self, values: dict) -> None:
            for field, value in values.items():
                if field == "active":
                    user32.SendMessageW(self.check, BM_SETCHECK, 1 if value else 0, 0)
                elif field == "notes":
                    user32.SetWindowTextW(self.notes, value.replace("\n", "\r\n"))
                else:
                    user32.SetWindowTextW(self.edits[field], value)

        def read(self) -> dict:
            v = {f: get_text(e) for f, e in self.edits.items()}
            v["active"] = user32.SendMessageW(self.check, BM_GETCHECK, 0, 0) == 1
            v["notes"] = get_text(self.notes).replace("\r\n", "\n")
            return v

        def set_item(self, i: int, text: str) -> None:
            user32.SendMessageW(self.list, LB_DELETESTRING, i, 0)
            send_string(self.list, LB_INSERTSTRING, i, text)
            self.select(i)

        def item(self, i: int) -> str:
            n = user32.SendMessageW(self.list, LB_GETTEXTLEN, i, 0)
            if n == LB_ERR:
                return ""
            buf = ctypes.create_unicode_buffer(n + 1)
            user32.SendMessageW(self.list, LB_GETTEXT, i, ctypes.addressof(buf))
            return buf.value

        def count(self) -> int:
            return user32.SendMessageW(self.list, LB_GETCOUNT, 0, 0)

        def get_id(self) -> str:
            return get_text(self.id_label)

        def title(self) -> str:
            return get_text(self.win)

    def pump() -> None:
        m = wintypes.MSG()
        while user32.PeekMessageW(ctypes.byref(m), None, 0, 0, PM_REMOVE):
            user32.TranslateMessage(ctypes.byref(m))
            user32.DispatchMessageW(ctypes.byref(m))

    def main() -> int:
        port, customers, edits = load()
        inst = kernel32.GetModuleHandleW(None)
        wc = WNDCLASSW(lpfnWndProc=window_proc, hInstance=inst, hCursor=user32.LoadCursorW(None, IDC_ARROW),
                       hbrBackground=COLOR_BTNFACE + 1, lpszClassName="BenchBizWindow")
        if not user32.RegisterClassW(ctypes.byref(wc)):
            sys.stderr.write("RegisterClass failed\n")
            return 1
        form = Form(inst, [f"{c['id']} {c['name']}" for c in customers])
        user32.ShowWindow(form.win, SW_SHOWNORMAL)
        user32.UpdateWindow(form.win)                          # WM_PAINT, synchronously
        user32.UpdateWindow(form.list)
        pump()

        print_lines(run_script(form, port, customers, edits))

        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up; its WM_TIMER then destroys it.
        if hold := os.environ.get("BENCH_HOLD_MS"):
            user32.SetTimer(form.win, 1, int(hold), None)
        else:
            user32.DestroyWindow(form.win)
        m = wintypes.MSG()
        while user32.GetMessageW(ctypes.byref(m), None, 0, 0) > 0:   # until WM_QUIT from WM_DESTROY
            user32.TranslateMessage(ctypes.byref(m))
            user32.DispatchMessageW(ctypes.byref(m))
        user32.UnregisterClassW("BenchBizWindow", inst)
        return 0

elif sys.platform == "darwin":
    # ============================================================== AppKit via the objc runtime
    import functools

    objc = ctypes.CDLL("/usr/lib/libobjc.A.dylib")
    ctypes.CDLL("/System/Library/Frameworks/AppKit.framework/AppKit")   # registers the AppKit classes
    for name, restype, argtypes in [
        ("objc_getClass", c_void_p, [c_char_p]),
        ("sel_registerName", c_void_p, [c_char_p]),
        ("objc_allocateClassPair", c_void_p, [c_void_p, c_char_p, ctypes.c_size_t]),
        ("class_addMethod", ctypes.c_bool, [c_void_p, c_void_p, c_void_p, c_char_p]),
        ("objc_getProtocol", c_void_p, [c_char_p]),
        ("class_addProtocol", ctypes.c_bool, [c_void_p, c_void_p]),
        ("objc_registerClassPair", None, [c_void_p]),
    ]:
        fn = getattr(objc, name)
        fn.restype, fn.argtypes = restype, argtypes
    MSG_SEND = ctypes.cast(objc.objc_msgSend, c_void_p).value

    class Rect(ctypes.Structure):                              # = NSRect (CGFloat is double on 64-bit)
        _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double),
                    ("width", ctypes.c_double), ("height", ctypes.c_double)]

    @functools.lru_cache(maxsize=None)
    def _msg_send(ret, *types):
        """objc_msgSend cast to one exact signature: ret (*)(id, SEL, *types)."""
        return ctypes.CFUNCTYPE(ret, c_void_p, c_void_p, *types)(MSG_SEND)

    def send(obj, name: str, *args, ret=c_void_p, types=()):
        return _msg_send(ret, *types)(obj, sel(name), *args)

    def cls(name: str):
        return objc.objc_getClass(name.encode())

    def sel(name: str):
        return objc.sel_registerName(name.encode())

    def msg(obj, name: str):
        return send(obj, name)

    def msg_id(obj, name: str, arg):
        return send(obj, name, arg, types=(c_void_p,))

    def nsstring(text: str):
        return send(cls("NSString"), "stringWithUTF8String:", text.encode(), types=(c_char_p,))

    def utf8(nsstr) -> str:
        return send(nsstr, "UTF8String", ret=c_char_p).decode() if nsstr else ""

    def pump_events(app, until) -> None:
        """Handles queued events until `until` (an NSDate; distantPast: only what is queued)."""
        mode = nsstring("kCFRunLoopDefaultMode")              # = NSDefaultRunLoopMode
        while ev := send(app, "nextEventMatchingMask:untilDate:inMode:dequeue:", 2**64 - 1, until, mode, 1,
                         types=(ctypes.c_uint64, c_void_p, c_void_p, ctypes.c_byte)):
            msg_id(app, "sendEvent:", ev)

    # The data source methods (C signatures q@:@ and @@:@@q), added to a class created at run time.
    ROWS_IMP = ctypes.CFUNCTYPE(c_long, c_void_p, c_void_p, c_void_p)
    VALUE_IMP = ctypes.CFUNCTYPE(c_void_p, c_void_p, c_void_p, c_void_p, c_void_p, c_long)

    H = 600.0                                                  # content height: AppKit's y axis points up

    def frame(x: float, top: float, w: float, h: float) -> Rect:
        return Rect(x, H - top - h, w, h)

    class Form:
        """The Customers window: AppKit views, every value set into and read from them."""

        def __init__(self, rows: list[str]) -> None:
            self.rows = rows
            self.rows_imp = ROWS_IMP(lambda this, cmd, table: len(self.rows))
            self.value_imp = VALUE_IMP(lambda this, cmd, table, column, row:
                                       nsstring(self.rows[row]) if 0 <= row < len(self.rows) else None)
            source_class = objc.objc_allocateClassPair(cls("NSObject"), b"BenchBizSource", 0)
            objc.class_addMethod(source_class, sel("numberOfRowsInTableView:"),
                                 ctypes.cast(self.rows_imp, c_void_p), b"q@:@")
            objc.class_addMethod(source_class, sel("tableView:objectValueForTableColumn:row:"),
                                 ctypes.cast(self.value_imp, c_void_p), b"@@:@@q")
            proto = objc.objc_getProtocol(b"NSTableViewDataSource")
            if proto:
                objc.class_addProtocol(source_class, proto)
            objc.objc_registerClassPair(source_class)
            self.source = msg(msg(source_class, "alloc"), "init")

            # NSWindowStyleMaskTitled | Closable | Miniaturizable | Resizable, NSBackingStoreBuffered
            self.win = send(msg(cls("NSWindow"), "alloc"), "initWithContentRect:styleMask:backing:defer:",
                            Rect(0, 0, 800, H), 1 | 2 | 4 | 8, 2, 0, types=(Rect, c_ulong, c_ulong, ctypes.c_byte))
            msg_id(self.win, "setTitle:", nsstring("Customers"))
            content = msg(self.win, "contentView")

            def add(view, rect: Rect):
                send(view, "setFrame:", rect, ret=None, types=(Rect,))
                msg_id(content, "addSubview:", view)
                return view

            def label(text: str, rect: Rect):
                return add(msg_id(cls("NSTextField"), "labelWithString:", nsstring(text)), rect)

            self.table = send(msg(cls("NSTableView"), "alloc"), "initWithFrame:", Rect(0, 0, 300, H), types=(Rect,))
            column = msg_id(msg(cls("NSTableColumn"), "alloc"), "initWithIdentifier:", nsstring("customer"))
            send(column, "setWidth:", 280.0, ret=None, types=(ctypes.c_double,))
            msg_id(self.table, "addTableColumn:", column)
            msg_id(self.table, "setHeaderView:", None)
            msg_id(self.table, "setDataSource:", self.source)
            scroll = send(msg(cls("NSScrollView"), "alloc"), "initWithFrame:", Rect(0, 0, 300, H), types=(Rect,))
            send(scroll, "setHasVerticalScroller:", 1, ret=None, types=(ctypes.c_byte,))
            msg_id(scroll, "setDocumentView:", self.table)
            add(scroll, Rect(0, 0, 300, H))
            msg(self.table, "reloadData")

            lx, fx, fw = 316.0, 410.0, 370.0
            label("Id", frame(lx, 16, 90, 22))
            self.id_label = label("", frame(fx, 16, fw, 22))
            self.fields = {}
            for row, (field, title) in enumerate(TEXT_FIELDS, start=1):
                top = 16 + row * 32
                label(title, frame(lx, top + 2, 90, 22))
                self.fields[field] = add(send(msg(cls("NSTextField"), "alloc"), "initWithFrame:",
                                              frame(fx, top, fw, 24), types=(Rect,)), frame(fx, top, fw, 24))
            self.check = add(send(cls("NSButton"), "checkboxWithTitle:target:action:", nsstring("Active"), None, None,
                                  types=(c_void_p, c_void_p, c_void_p)), frame(fx, 176, fw, 22))
            label("Notes", frame(lx, 210, 90, 22))
            self.notes = send(msg(cls("NSTextView"), "alloc"), "initWithFrame:", Rect(0, 0, fw, 300), types=(Rect,))
            send(self.notes, "setRichText:", 0, ret=None, types=(ctypes.c_byte,))
            notes_scroll = send(msg(cls("NSScrollView"), "alloc"), "initWithFrame:", frame(fx, 208, fw, 300),
                                types=(Rect,))
            send(notes_scroll, "setHasVerticalScroller:", 1, ret=None, types=(ctypes.c_byte,))
            send(notes_scroll, "setBorderType:", 1, ret=None, types=(c_ulong,))   # NSLineBorder
            msg_id(notes_scroll, "setDocumentView:", self.notes)
            add(notes_scroll, frame(fx, 208, fw, 300))
            add(send(cls("NSButton"), "buttonWithTitle:target:action:", nsstring("Save"), None, None,
                     types=(c_void_p, c_void_p, c_void_p)), frame(fx + fw - 90, 524, 90, 28))

        def select(self, i: int) -> None:
            index = send(cls("NSIndexSet"), "indexSetWithIndex:", i, types=(c_ulong,))
            send(self.table, "selectRowIndexes:byExtendingSelection:", index, 0, ret=None,
                 types=(c_void_p, ctypes.c_byte))
            send(self.table, "scrollRowToVisible:", i, ret=None, types=(c_long,))

        def set_id(self, text: str) -> None:
            msg_id(self.id_label, "setStringValue:", nsstring(text))

        def set_fields(self, values: dict) -> None:
            for field, value in values.items():
                if field == "active":
                    send(self.check, "setState:", 1 if value else 0, ret=None, types=(c_long,))
                elif field == "notes":
                    msg_id(self.notes, "setString:", nsstring(value))
                else:
                    msg_id(self.fields[field], "setStringValue:", nsstring(value))

        def read(self) -> dict:
            v = {f: utf8(msg(e, "stringValue")) for f, e in self.fields.items()}
            v["active"] = send(self.check, "state", ret=c_long) == 1
            v["notes"] = utf8(msg(self.notes, "string"))
            return v

        def set_item(self, i: int, text: str) -> None:
            self.rows[i] = text
            rows = send(cls("NSIndexSet"), "indexSetWithIndex:", i, types=(c_ulong,))
            cols = send(cls("NSIndexSet"), "indexSetWithIndex:", 0, types=(c_ulong,))
            send(self.table, "reloadDataForRowIndexes:columnIndexes:", rows, cols, ret=None,
                 types=(c_void_p, c_void_p))
            self.select(i)

        def item(self, i: int) -> str:
            cell = send(self.table, "preparedCellAtColumn:row:", 0, i, types=(c_long, c_long))
            return utf8(msg(cell, "stringValue"))

        def count(self) -> int:
            return send(self.table, "numberOfRows", ret=c_long)

        def get_id(self) -> str:
            return utf8(msg(self.id_label, "stringValue"))

        def title(self) -> str:
            return utf8(msg(self.win, "title"))

    def main() -> int:
        port, customers, edits = load()
        pool = msg(msg(cls("NSAutoreleasePool"), "alloc"), "init")
        app = msg(cls("NSApplication"), "sharedApplication")
        send(app, "setActivationPolicy:", 0, ret=ctypes.c_byte, types=(c_long,))   # Regular
        msg(app, "finishLaunching")

        form = Form([f"{c['id']} {c['name']}" for c in customers])
        msg(form.win, "center")
        msg_id(form.win, "makeKeyAndOrderFront:", None)
        send(app, "activateIgnoringOtherApps:", 1, ret=None, types=(ctypes.c_byte,))
        msg(form.win, "display")                               # draws the whole view tree now
        msg(form.win, "displayIfNeeded")
        pump_events(app, msg(cls("NSDate"), "distantPast"))

        print_lines(run_script(form, port, customers, edits))

        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with AppKit's event loop running.
        if hold := os.environ.get("BENCH_HOLD_MS"):
            msg(form.win, "displayIfNeeded")
            pump_events(app, send(cls("NSDate"), "dateWithTimeIntervalSinceNow:", int(hold) / 1000,
                                  types=(ctypes.c_double,)))
        msg(form.win, "close")
        msg(pool, "drain")
        return 0

else:
    # ============================================================== no list control in Xlib
    def main() -> int:
        sys.stderr.write("biz-desktop: Xlib has no list control (or any widget); not supported on this platform\n")
        return 1


if __name__ == "__main__":
    sys.exit(main())
