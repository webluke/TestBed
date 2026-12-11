"""Task: ui-window - open a window titled "Bench" with a label and a button, wait for the first
paint, read the texts back from the widgets, and exit.

GUI tier 3: no tkinter. The operating system's own windowing API is called directly through the
standard-library ctypes module (Python's built-in FFI), the same way languages/c/src/ui-window.c
does it in C:
  - Windows: Win32 (user32 + gdi32). The label is a STATIC control, the button a BUTTON control.
    ShowWindow + UpdateWindow paint the window (WM_PAINT handled synchronously), then the queued
    child paints are pumped. The window procedure is a ctypes WINFUNCTYPE callback. Texts are read
    back with GetWindowTextW.
  - macOS: AppKit through the Objective-C runtime's C API in libobjc (objc_getClass,
    sel_registerName, objc_msgSend). objc_msgSend is not a real variadic function, so it is called
    through a ctypes prototype built for the exact signature of each method (required on arm64).
    NSWindow, NSTextField label, NSButton; [window display] + displayIfNeeded draw it; texts come
    back from -title and -stringValue.
  - Linux and other X11 systems: Xlib (libX11.so.6). Xlib has no widgets, so the label and the
    button are child windows that carry their text in their WM_NAME property and draw it
    themselves on Expose. The program waits for the first Expose of all three windows, then reads
    the texts back with XFetchName.
"""
import ctypes
import os
import sys
from ctypes import c_char_p, c_int, c_long, c_uint, c_ulong, c_void_p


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

    WM_DESTROY, WM_SETFONT, WM_COMMAND, WM_TIMER = 0x0002, 0x0030, 0x0111, 0x0113
    WS_OVERLAPPEDWINDOW, WS_CHILD, WS_VISIBLE = 0x00CF0000, 0x40000000, 0x10000000
    SS_CENTER, BS_PUSHBUTTON = 0x1, 0x0
    CW_USEDEFAULT = -0x80000000
    SW_SHOWNORMAL, PM_REMOVE = 1, 1
    COLOR_BTNFACE, DEFAULT_GUI_FONT, IDC_ARROW = 15, 17, 32512
    ID_QUIT = 1

    # Exact prototypes, so 64-bit handles and LPARAMs are passed correctly.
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
    user32.ShowWindow.argtypes = [wintypes.HWND, c_int]
    user32.UpdateWindow.argtypes = [wintypes.HWND]
    user32.DestroyWindow.argtypes = [wintypes.HWND]
    user32.GetWindowTextLengthW.argtypes = [wintypes.HWND]
    user32.GetWindowTextW.argtypes = [wintypes.HWND, wintypes.LPWSTR, c_int]
    user32.PeekMessageW.argtypes = [ctypes.POINTER(wintypes.MSG), wintypes.HWND, c_uint, c_uint, c_uint]
    user32.GetMessageW.argtypes = [ctypes.POINTER(wintypes.MSG), wintypes.HWND, c_uint, c_uint]
    user32.TranslateMessage.argtypes = [ctypes.POINTER(wintypes.MSG)]
    user32.DispatchMessageW.restype = LRESULT
    user32.DispatchMessageW.argtypes = [ctypes.POINTER(wintypes.MSG)]
    user32.PostQuitMessage.argtypes = [c_int]
    user32.SetTimer.argtypes = [wintypes.HWND, ctypes.c_size_t, c_uint, c_void_p]
    gdi32.GetStockObject.restype = wintypes.HGDIOBJ
    gdi32.GetStockObject.argtypes = [c_int]

    @WNDPROC
    def window_proc(hwnd, msg, wp, lp):
        if (msg == WM_COMMAND and wp & 0xFFFF == ID_QUIT) or msg == WM_TIMER:   # WM_TIMER: BENCH_HOLD_MS ended
            user32.DestroyWindow(hwnd)
            return 0
        if msg == WM_DESTROY:
            user32.PostQuitMessage(0)
            return 0
        return user32.DefWindowProcW(hwnd, msg, wp, lp)

    def window_text(hwnd) -> str:
        buf = ctypes.create_unicode_buffer(user32.GetWindowTextLengthW(hwnd) + 1)
        user32.GetWindowTextW(hwnd, buf, len(buf))
        return buf.value

    def pump_messages() -> None:
        m = wintypes.MSG()
        while user32.PeekMessageW(ctypes.byref(m), None, 0, 0, PM_REMOVE):
            user32.TranslateMessage(ctypes.byref(m))
            user32.DispatchMessageW(ctypes.byref(m))

    def main() -> int:
        inst = kernel32.GetModuleHandleW(None)
        wc = WNDCLASSW(lpfnWndProc=window_proc, hInstance=inst, hCursor=user32.LoadCursorW(None, IDC_ARROW),
                       hbrBackground=COLOR_BTNFACE + 1, lpszClassName="BenchWindow")
        if not user32.RegisterClassW(ctypes.byref(wc)):
            sys.stderr.write("RegisterClass failed\n")
            return 1

        r = wintypes.RECT(0, 0, 480, 320)                       # inner size -> outer size
        user32.AdjustWindowRect(ctypes.byref(r), WS_OVERLAPPEDWINDOW, False)
        win = user32.CreateWindowExW(0, "BenchWindow", "Bench", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
                                     r.right - r.left, r.bottom - r.top, None, None, inst, None)
        label = user32.CreateWindowExW(0, "STATIC", "Hello, World!", WS_CHILD | WS_VISIBLE | SS_CENTER,
                                       140, 110, 200, 24, win, None, inst, None)
        button = user32.CreateWindowExW(0, "BUTTON", "Quit", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
                                        190, 160, 100, 30, win, ID_QUIT, inst, None)
        if not (win and label and button):
            sys.stderr.write("CreateWindow failed\n")
            return 1
        font = gdi32.GetStockObject(DEFAULT_GUI_FONT)
        user32.SendMessageW(label, WM_SETFONT, font, False)
        user32.SendMessageW(button, WM_SETFONT, font, False)

        user32.ShowWindow(win, SW_SHOWNORMAL)
        user32.UpdateWindow(win)                               # WM_PAINT of the frame, synchronously
        pump_messages()                                        # WM_PAINT of the label and the button

        sys.stdout.write(f"window={window_text(win)}\nlabel={window_text(label)}\nbutton={window_text(button)}\n")
        sys.stdout.flush()

        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up; its WM_TIMER then destroys it.
        if hold := os.environ.get("BENCH_HOLD_MS"):
            user32.SetTimer(win, 1, int(hold), None)
        else:
            user32.DestroyWindow(win)
        m = wintypes.MSG()
        while user32.GetMessageW(ctypes.byref(m), None, 0, 0) > 0:   # until WM_QUIT from WM_DESTROY
            user32.DispatchMessageW(ctypes.byref(m))
        user32.UnregisterClassW("BenchWindow", inst)
        return 0

elif sys.platform == "darwin":
    # ============================================================== AppKit via the objc runtime
    import functools

    objc = ctypes.CDLL("/usr/lib/libobjc.A.dylib")
    ctypes.CDLL("/System/Library/Frameworks/AppKit.framework/AppKit")   # registers the AppKit classes
    objc.objc_getClass.restype = c_void_p
    objc.objc_getClass.argtypes = [c_char_p]
    objc.sel_registerName.restype = c_void_p
    objc.sel_registerName.argtypes = [c_char_p]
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

    def pump_events(app) -> None:
        """Handles every queued event without waiting."""
        past = msg(cls("NSDate"), "distantPast")
        mode = nsstring("kCFRunLoopDefaultMode")              # = NSDefaultRunLoopMode
        while True:
            ev = send(app, "nextEventMatchingMask:untilDate:inMode:dequeue:", 2**64 - 1, past, mode, 1,
                      types=(ctypes.c_uint64, c_void_p, c_void_p, ctypes.c_byte))
            if not ev:
                break
            msg_id(app, "sendEvent:", ev)

    def main() -> int:
        pool = msg(msg(cls("NSAutoreleasePool"), "alloc"), "init")
        app = msg(cls("NSApplication"), "sharedApplication")
        send(app, "setActivationPolicy:", 0, ret=ctypes.c_byte, types=(c_long,))   # Regular
        msg(app, "finishLaunching")

        # NSWindowStyleMaskTitled | Closable | Miniaturizable, NSBackingStoreBuffered
        win = send(msg(cls("NSWindow"), "alloc"), "initWithContentRect:styleMask:backing:defer:",
                   Rect(0, 0, 480, 320), 1 | 2 | 4, 2, 0, types=(Rect, c_ulong, c_ulong, ctypes.c_byte))
        msg_id(win, "setTitle:", nsstring("Bench"))

        label = msg_id(cls("NSTextField"), "labelWithString:", nsstring("Hello, World!"))
        send(label, "setFrame:", Rect(140, 190, 200, 24), ret=None, types=(Rect,))
        button = send(cls("NSButton"), "buttonWithTitle:target:action:", nsstring("Quit"), app, sel("terminate:"),
                      types=(c_void_p, c_void_p, c_void_p))
        send(button, "setFrame:", Rect(190, 130, 100, 32), ret=None, types=(Rect,))
        content = msg(win, "contentView")
        msg_id(content, "addSubview:", label)
        msg_id(content, "addSubview:", button)

        msg(win, "center")
        msg_id(win, "makeKeyAndOrderFront:", None)
        send(app, "activateIgnoringOtherApps:", 1, ret=None, types=(ctypes.c_byte,))
        msg(win, "display")                                    # draws the whole view tree now
        msg(win, "displayIfNeeded")
        pump_events(app)

        sys.stdout.write(f"window={utf8(msg(win, 'title'))}\nlabel={utf8(msg(label, 'stringValue'))}\n"
                         f"button={utf8(msg(button, 'title'))}\n")
        sys.stdout.flush()
        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with AppKit's event loop running.
        if hold := os.environ.get("BENCH_HOLD_MS"):
            until = send(cls("NSDate"), "dateWithTimeIntervalSinceNow:", int(hold) / 1000, types=(ctypes.c_double,))
            while ev := send(app, "nextEventMatchingMask:untilDate:inMode:dequeue:", 2**64 - 1, until,
                             nsstring("kCFRunLoopDefaultMode"), 1, types=(ctypes.c_uint64, c_void_p, c_void_p, ctypes.c_byte)):
                msg_id(app, "sendEvent:", ev)

        msg(win, "close")                                      # released when closed (the default)
        msg(pool, "drain")
        return 0

else:
    # ============================================================== Xlib
    import ctypes.util
    import select
    import time

    Window = Atom = XID = c_ulong

    class XExposeEvent(ctypes.Structure):
        _fields_ = [("type", c_int), ("serial", c_ulong), ("send_event", c_int), ("display", c_void_p),
                    ("window", Window), ("x", c_int), ("y", c_int), ("width", c_int), ("height", c_int),
                    ("count", c_int)]

    class XEvent(ctypes.Union):
        _fields_ = [("type", c_int), ("xexpose", XExposeEvent), ("pad", c_long * 24)]

    class XCharStruct(ctypes.Structure):
        _fields_ = [("lbearing", ctypes.c_short), ("rbearing", ctypes.c_short), ("width", ctypes.c_short),
                    ("ascent", ctypes.c_short), ("descent", ctypes.c_short), ("attributes", ctypes.c_ushort)]

    class XFontStruct(ctypes.Structure):
        _fields_ = [("ext_data", c_void_p), ("fid", XID), ("direction", c_uint), ("min_char_or_byte2", c_uint),
                    ("max_char_or_byte2", c_uint), ("min_byte1", c_uint), ("max_byte1", c_uint),
                    ("all_chars_exist", c_int), ("default_char", c_uint), ("n_properties", c_int),
                    ("properties", c_void_p), ("min_bounds", XCharStruct), ("max_bounds", XCharStruct),
                    ("per_char", c_void_p), ("ascent", c_int), ("descent", c_int)]

    EXPOSE, EXPOSURE_MASK, BUTTON_PRESS_MASK = 12, 1 << 15, 1 << 2

    x11 = ctypes.CDLL(ctypes.util.find_library("X11") or "libX11.so.6")
    for name, restype, argtypes in [
        ("XOpenDisplay", c_void_p, [c_char_p]),
        ("XDefaultScreen", c_int, [c_void_p]),
        ("XRootWindow", Window, [c_void_p, c_int]),
        ("XBlackPixel", c_ulong, [c_void_p, c_int]),
        ("XWhitePixel", c_ulong, [c_void_p, c_int]),
        ("XCreateSimpleWindow", Window, [c_void_p, Window, c_int, c_int, c_uint, c_uint, c_uint, c_ulong, c_ulong]),
        ("XStoreName", c_int, [c_void_p, Window, c_char_p]),
        ("XFetchName", c_int, [c_void_p, Window, ctypes.POINTER(c_void_p)]),
        ("XSelectInput", c_int, [c_void_p, Window, c_long]),
        ("XInternAtom", Atom, [c_void_p, c_char_p, c_int]),
        ("XSetWMProtocols", c_int, [c_void_p, Window, ctypes.POINTER(Atom), c_int]),
        ("XCreateGC", c_void_p, [c_void_p, Window, c_ulong, c_void_p]),
        ("XSetForeground", c_int, [c_void_p, c_void_p, c_ulong]),
        ("XGContextFromGC", XID, [c_void_p]),
        ("XQueryFont", ctypes.POINTER(XFontStruct), [c_void_p, XID]),
        ("XTextWidth", c_int, [ctypes.POINTER(XFontStruct), c_char_p, c_int]),
        ("XDrawString", c_int, [c_void_p, Window, c_void_p, c_int, c_int, c_char_p, c_int]),
        ("XMapSubwindows", c_int, [c_void_p, Window]),
        ("XMapWindow", c_int, [c_void_p, Window]),
        ("XNextEvent", c_int, [c_void_p, ctypes.POINTER(XEvent)]),
        ("XSync", c_int, [c_void_p, c_int]),
        ("XPending", c_int, [c_void_p]),
        ("XConnectionNumber", c_int, [c_void_p]),
        ("XFree", c_int, [c_void_p]),
        ("XFreeFontInfo", c_int, [c_void_p, ctypes.POINTER(XFontStruct), c_int]),
        ("XFreeGC", c_int, [c_void_p, c_void_p]),
        ("XDestroyWindow", c_int, [c_void_p, Window]),
        ("XCloseDisplay", c_int, [c_void_p]),
    ]:
        fn = getattr(x11, name)
        fn.restype, fn.argtypes = restype, argtypes

    def fetch_name(dpy, w) -> bytes:
        """The window's WM_NAME, read back from the X server."""
        ptr = c_void_p()
        if not x11.XFetchName(dpy, w, ctypes.byref(ptr)) or not ptr.value:
            return b""
        text = ctypes.string_at(ptr.value)
        x11.XFree(ptr)
        return text

    def draw(dpy, w, gc, font, width: int, height: int) -> None:
        """Draws a child window's own text (its WM_NAME) centred in it."""
        text = fetch_name(dpy, w)
        tw = x11.XTextWidth(font, text, len(text))
        f = font.contents
        x11.XDrawString(dpy, w, gc, (width - tw) // 2, (height + f.ascent - f.descent) // 2, text, len(text))

    def main() -> int:
        dpy = x11.XOpenDisplay(None)
        if not dpy:
            sys.stderr.write("cannot open the X display\n")
            return 1
        screen = x11.XDefaultScreen(dpy)
        black, white = x11.XBlackPixel(dpy, screen), x11.XWhitePixel(dpy, screen)

        win = x11.XCreateSimpleWindow(dpy, x11.XRootWindow(dpy, screen), 0, 0, 480, 320, 0, black, white)
        label = x11.XCreateSimpleWindow(dpy, win, 140, 110, 200, 24, 0, black, white)
        button = x11.XCreateSimpleWindow(dpy, win, 190, 160, 100, 30, 1, black, white)
        x11.XStoreName(dpy, win, b"Bench")
        x11.XStoreName(dpy, label, b"Hello, World!")
        x11.XStoreName(dpy, button, b"Quit")
        x11.XSelectInput(dpy, win, EXPOSURE_MASK)
        x11.XSelectInput(dpy, label, EXPOSURE_MASK)
        x11.XSelectInput(dpy, button, EXPOSURE_MASK | BUTTON_PRESS_MASK)
        wm_delete = Atom(x11.XInternAtom(dpy, b"WM_DELETE_WINDOW", 0))
        x11.XSetWMProtocols(dpy, win, ctypes.byref(wm_delete), 1)

        gc = x11.XCreateGC(dpy, win, 0, None)
        x11.XSetForeground(dpy, gc, black)
        font = x11.XQueryFont(dpy, x11.XGContextFromGC(gc))
        if not font:
            sys.stderr.write("no default font\n")
            return 1

        x11.XMapSubwindows(dpy, win)
        x11.XMapWindow(dpy, win)

        exposed = 0                                            # bit 0: window, 1: label, 2: button
        ev = XEvent()
        while exposed != 7:
            x11.XNextEvent(dpy, ctypes.byref(ev))
            if ev.type != EXPOSE or ev.xexpose.count != 0:
                continue
            w = ev.xexpose.window
            if w == win:
                exposed |= 1
            elif w == label:
                draw(dpy, label, gc, font, 200, 24)
                exposed |= 2
            elif w == button:
                draw(dpy, button, gc, font, 100, 30)
                exposed |= 4
        x11.XSync(dpy, 0)                                      # the drawing requests have been processed

        sys.stdout.write(f"window={fetch_name(dpy, win).decode()}\nlabel={fetch_name(dpy, label).decode()}\n"
                         f"button={fetch_name(dpy, button).decode()}\n")
        sys.stdout.flush()
        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up and redrawn. Xlib has no
        # timer, so wait on the connection's socket with a timeout between events.
        if hold := os.environ.get("BENCH_HOLD_MS"):
            end = time.monotonic() + int(hold) / 1000
            while (left := end - time.monotonic()) > 0:
                if not x11.XPending(dpy):
                    select.select([x11.XConnectionNumber(dpy)], [], [], left)
                    continue
                x11.XNextEvent(dpy, ctypes.byref(ev))
                if ev.type == EXPOSE and ev.xexpose.count == 0 and ev.xexpose.window in (label, button):
                    w = ev.xexpose.window
                    draw(dpy, w, gc, font, 200 if w == label else 100, 24 if w == label else 30)

        x11.XFreeFontInfo(None, font, 1)
        x11.XFreeGC(dpy, gc)
        x11.XDestroyWindow(dpy, win)
        x11.XCloseDisplay(dpy)
        return 0


if __name__ == "__main__":
    sys.exit(main())
