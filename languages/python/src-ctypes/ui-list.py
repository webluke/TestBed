"""Task: ui-list - fill the platform's standard list control with every line of a file, select and
scroll to the middle item, wait for the paint, read the control back, and exit.

GUI tier 3: no tkinter. The operating system's windowing API is called directly through the
standard-library ctypes module, as in ui-window.py and languages/c/src/ui-list.c:
  - Windows: a Win32 LISTBOX (user32). Redraw is switched off with WM_SETREDRAW, storage is
    reserved with LB_INITSTORAGE, then every line is added with LB_ADDSTRING (the standard bulk
    path; ctypes converts each str to a UTF-16 buffer for the call). LB_SETCURSEL selects the
    middle item and scrolls it into view. Everything is read back from the control: LB_GETCOUNT,
    LB_GETTEXT, LB_GETCURSEL.
  - macOS: an AppKit NSTableView in an NSScrollView, driven through the Objective-C runtime's C
    API in libobjc. A data source is the standard way to feed a long NSTableView, so a small class
    is built at run time (objc_allocateClassPair + class_addMethod) whose two methods are ctypes
    callbacks answering numberOfRowsInTableView: and tableView:objectValueForTableColumn:row:
    from the Python list of lines. The texts are read back through the table: -numberOfRows,
    -selectedRow and -preparedCellAtColumn:row:.
  - Linux: not supported. Xlib has no list control (or any widget); a list box would need Xt
    with Athena/Motif, which are separate libraries, or a hand-written widget, which the task
    forbids.
"""
import ctypes
import os
import sys
from ctypes import c_char_p, c_int, c_long, c_uint, c_ulong, c_void_p


def read_lines(path: str) -> list[str]:
    with open(path, encoding="ascii") as f:
        return f.read().splitlines()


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
    LB_ADDSTRING, LB_SETCURSEL, LB_GETCURSEL, LB_GETTEXT, LB_GETTEXTLEN, LB_GETCOUNT, LB_INITSTORAGE = (
        0x0180, 0x0186, 0x0188, 0x0189, 0x018A, 0x018B, 0x01A8)
    LB_ERR, LB_ERRSPACE = -1, -2
    WS_OVERLAPPEDWINDOW, WS_CHILD, WS_VISIBLE, WS_VSCROLL = 0x00CF0000, 0x40000000, 0x10000000, 0x00200000
    WS_EX_CLIENTEDGE, LBS_NOTIFY, LBS_NOINTEGRALHEIGHT = 0x0200, 0x0001, 0x0100
    CW_USEDEFAULT = -0x80000000
    SW_SHOWNORMAL, PM_REMOVE = 1, 1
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
    # The same function with a string LPARAM, for LB_ADDSTRING (ctypes passes a str as LPCWSTR).
    send_string = ctypes.WINFUNCTYPE(LRESULT, wintypes.HWND, c_uint, wintypes.WPARAM, wintypes.LPCWSTR)(
        ("SendMessageW", user32))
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

    def item_text(listbox, i: int) -> str:
        """Text of list item i, read back from the control."""
        n = user32.SendMessageW(listbox, LB_GETTEXTLEN, i, 0)
        if n == LB_ERR:
            return ""
        buf = ctypes.create_unicode_buffer(n + 1)
        user32.SendMessageW(listbox, LB_GETTEXT, i, ctypes.addressof(buf))
        return buf.value

    def main() -> int:
        if len(sys.argv) < 2:
            sys.stderr.write("usage: ui-list list.txt\n")
            return 1
        lines = read_lines(sys.argv[1])

        inst = kernel32.GetModuleHandleW(None)
        wc = WNDCLASSW(lpfnWndProc=window_proc, hInstance=inst, hCursor=user32.LoadCursorW(None, IDC_ARROW),
                       hbrBackground=COLOR_BTNFACE + 1, lpszClassName="BenchListWindow")
        user32.RegisterClassW(ctypes.byref(wc))
        r = wintypes.RECT(0, 0, 480, 640)
        user32.AdjustWindowRect(ctypes.byref(r), WS_OVERLAPPEDWINDOW, False)
        win = user32.CreateWindowExW(0, "BenchListWindow", "Bench List", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT,
                                     CW_USEDEFAULT, r.right - r.left, r.bottom - r.top, None, None, inst, None)
        listbox = user32.CreateWindowExW(WS_EX_CLIENTEDGE, "LISTBOX", None,
                                         WS_CHILD | WS_VISIBLE | WS_VSCROLL | LBS_NOINTEGRALHEIGHT | LBS_NOTIFY,
                                         0, 0, 480, 640, win, 1, inst, None)
        if not (win and listbox):
            sys.stderr.write("CreateWindow failed\n")
            return 1
        user32.SendMessageW(listbox, WM_SETFONT, gdi32.GetStockObject(DEFAULT_GUI_FONT), False)

        user32.SendMessageW(listbox, WM_SETREDRAW, False, 0)
        chars = sum(len(s) + 1 for s in lines)
        user32.SendMessageW(listbox, LB_INITSTORAGE, len(lines), chars * 2)   # item count, bytes of UTF-16
        for i, line in enumerate(lines):
            res = send_string(listbox, LB_ADDSTRING, 0, line)
            if res == LB_ERR or res == LB_ERRSPACE:
                sys.stderr.write(f"LB_ADDSTRING failed at item {i}\n")
                return 1
        user32.SendMessageW(listbox, WM_SETREDRAW, True, 0)
        user32.SendMessageW(listbox, LB_SETCURSEL, len(lines) // 2, 0)       # selects and scrolls into view

        user32.ShowWindow(win, SW_SHOWNORMAL)
        user32.UpdateWindow(win)
        user32.UpdateWindow(listbox)                           # WM_PAINT of the list box, synchronously
        m = wintypes.MSG()
        while user32.PeekMessageW(ctypes.byref(m), None, 0, 0, PM_REMOVE):
            user32.TranslateMessage(ctypes.byref(m))
            user32.DispatchMessageW(ctypes.byref(m))

        count = user32.SendMessageW(listbox, LB_GETCOUNT, 0, 0)
        selected = user32.SendMessageW(listbox, LB_GETCURSEL, 0, 0)
        sys.stdout.write(f"items={count}\nfirst={item_text(listbox, 0)}\nlast={item_text(listbox, count - 1)}\n"
                         f"selected={item_text(listbox, selected)}\n")
        sys.stdout.flush()

        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up; its WM_TIMER then destroys it.
        if hold := os.environ.get("BENCH_HOLD_MS"):
            user32.SetTimer(win, 1, int(hold), None)
        else:
            user32.DestroyWindow(win)
        while user32.GetMessageW(ctypes.byref(m), None, 0, 0) > 0:
            user32.DispatchMessageW(ctypes.byref(m))
        user32.UnregisterClassW("BenchListWindow", inst)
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

    # The data source methods (C signatures q@:@ and @@:@@q), added to a class created at run time.
    ROWS_IMP = ctypes.CFUNCTYPE(c_long, c_void_p, c_void_p, c_void_p)
    VALUE_IMP = ctypes.CFUNCTYPE(c_void_p, c_void_p, c_void_p, c_void_p, c_void_p, c_long)

    def row_text(table, row: int) -> str:
        """Text of a row as the table shows it: the cell it prepares for drawing that row."""
        cell = send(table, "preparedCellAtColumn:row:", 0, row, types=(c_long, c_long))
        return utf8(msg(cell, "stringValue"))

    def main() -> int:
        if len(sys.argv) < 2:
            sys.stderr.write("usage: ui-list list.txt\n")
            return 1
        lines = read_lines(sys.argv[1])
        n = len(lines)

        pool = msg(msg(cls("NSAutoreleasePool"), "alloc"), "init")
        app = msg(cls("NSApplication"), "sharedApplication")
        send(app, "setActivationPolicy:", 0, ret=ctypes.c_byte, types=(c_long,))
        msg(app, "finishLaunching")

        rows_imp = ROWS_IMP(lambda self, cmd, table: n)
        value_imp = VALUE_IMP(lambda self, cmd, table, column, row: nsstring(lines[row]) if 0 <= row < n else None)
        source_class = objc.objc_allocateClassPair(cls("NSObject"), b"BenchListSource", 0)
        objc.class_addMethod(source_class, sel("numberOfRowsInTableView:"), ctypes.cast(rows_imp, c_void_p), b"q@:@")
        objc.class_addMethod(source_class, sel("tableView:objectValueForTableColumn:row:"),
                             ctypes.cast(value_imp, c_void_p), b"@@:@@q")
        proto = objc.objc_getProtocol(b"NSTableViewDataSource")
        if proto:
            objc.class_addProtocol(source_class, proto)
        objc.objc_registerClassPair(source_class)
        source = msg(msg(source_class, "alloc"), "init")

        frame = Rect(0, 0, 480, 640)
        win = send(msg(cls("NSWindow"), "alloc"), "initWithContentRect:styleMask:backing:defer:",
                   frame, 1 | 2 | 4, 2, 0, types=(Rect, c_ulong, c_ulong, ctypes.c_byte))
        msg_id(win, "setTitle:", nsstring("Bench List"))

        table = send(msg(cls("NSTableView"), "alloc"), "initWithFrame:", frame, types=(Rect,))
        column = msg_id(msg(cls("NSTableColumn"), "alloc"), "initWithIdentifier:", nsstring("line"))
        send(column, "setWidth:", 460.0, ret=None, types=(ctypes.c_double,))
        msg_id(table, "addTableColumn:", column)
        msg_id(table, "setHeaderView:", None)
        msg_id(table, "setDataSource:", source)

        scroll = send(msg(cls("NSScrollView"), "alloc"), "initWithFrame:", frame, types=(Rect,))
        send(scroll, "setHasVerticalScroller:", 1, ret=None, types=(ctypes.c_byte,))
        msg_id(scroll, "setDocumentView:", table)
        msg_id(win, "setContentView:", scroll)

        msg(table, "reloadData")
        mid = n // 2
        index = send(cls("NSIndexSet"), "indexSetWithIndex:", mid, types=(c_ulong,))
        send(table, "selectRowIndexes:byExtendingSelection:", index, 0, ret=None, types=(c_void_p, ctypes.c_byte))
        send(table, "scrollRowToVisible:", mid, ret=None, types=(c_long,))

        msg(win, "center")
        msg_id(win, "makeKeyAndOrderFront:", None)
        send(app, "activateIgnoringOtherApps:", 1, ret=None, types=(ctypes.c_byte,))
        msg(win, "display")
        msg(win, "displayIfNeeded")
        past = msg(cls("NSDate"), "distantPast")
        mode = nsstring("kCFRunLoopDefaultMode")              # = NSDefaultRunLoopMode
        while True:                                            # handle the queued events
            ev = send(app, "nextEventMatchingMask:untilDate:inMode:dequeue:", 2**64 - 1, past, mode, 1,
                      types=(ctypes.c_uint64, c_void_p, c_void_p, ctypes.c_byte))
            if not ev:
                break
            msg_id(app, "sendEvent:", ev)

        count = send(table, "numberOfRows", ret=c_long)
        selected = send(table, "selectedRow", ret=c_long)
        sys.stdout.write(f"items={count}\nfirst={row_text(table, 0)}\nlast={row_text(table, count - 1)}\n"
                         f"selected={row_text(table, selected)}\n")
        sys.stdout.flush()
        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with AppKit's event loop running.
        if hold := os.environ.get("BENCH_HOLD_MS"):
            until = send(cls("NSDate"), "dateWithTimeIntervalSinceNow:", int(hold) / 1000, types=(ctypes.c_double,))
            while ev := send(app, "nextEventMatchingMask:untilDate:inMode:dequeue:", 2**64 - 1, until,
                             nsstring("kCFRunLoopDefaultMode"), 1, types=(ctypes.c_uint64, c_void_p, c_void_p, ctypes.c_byte)):
                msg_id(app, "sendEvent:", ev)

        msg(win, "close")
        msg(pool, "drain")
        return 0

else:
    # ============================================================== no list control in Xlib
    def main() -> int:
        sys.stderr.write("ui-list: Xlib has no list control; not supported on this platform\n")
        return 1


if __name__ == "__main__":
    sys.exit(main())
