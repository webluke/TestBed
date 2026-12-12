"""Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a window;
one pixel read back from the window's image object; the result saved as PPM.

Pixel maths: the tkinter row's (../src/photo-edit.py): one 256-entry lookup table applied with
bytes.translate for brightness +20 and contrast x1.2, then a separable blur with exact sums (a
horizontal pass over padded rows, a vertical pass over five clamped row sums, rounded once with
(sum + 128) >> 8), each over the whole image; then the crop.

GUI tier 3: no tkinter. The operating system's windowing API through the standard-library ctypes
module, as in ui-window.py here and languages/c/src/photo-edit.c:
  - Windows: Win32 + GDI. The cropped image is copied into a 32-bit top-down DIB section
    (CreateDIBSection) that the window procedure BitBlts in WM_PAINT; the centre pixel is read
    back from the DIB section's bits.
  - macOS: AppKit through libobjc's objc_msgSend: an NSBitmapImageRep (RGB, 8 bits per sample)
    in an NSImage shown 1:1 by an NSImageView; the pixel is read back with
    -[NSBitmapImageRep getPixel:atX:y:].
  - Linux and other X11 systems: Xlib. An XImage (ZPixmap, 32 bits per pixel in the default
    visual's format) drawn with XPutImage on Expose; the pixel is read back through the XImage's
    get_pixel function (XGetPixel is a C macro over it) and split with the visual's colour masks.
Each waits until the window has been painted before reading back.
"""
import ctypes
import os
import sys
from ctypes import c_char_p, c_int, c_long, c_uint, c_ulong, c_void_p


def read_ppm(path: str) -> tuple[int, int, bytes]:
    with open(path, "rb") as f:
        data = f.read()
    fields, pos = [], 0
    while len(fields) < 4:                       # magic, width, height, maxval
        while data[pos] in b" \t\r\n":
            pos += 1
        start = pos
        while data[pos] not in b" \t\r\n":
            pos += 1
        fields.append(data[start:pos])
    if fields[0] != b"P6" or fields[3] != b"255":
        raise ValueError("not a P6 PPM with maxval 255")
    w, h = int(fields[1]), int(fields[2])
    pos += 1                                     # exactly one whitespace byte
    return w, h, data[pos:pos + w * h * 3]


def build_lut() -> bytes:
    """Brightness +20 (clamped), then contrast x1.2 around 128, as one table."""
    lut = bytearray(256)
    for v in range(256):
        b = min(255, v + 20)
        t = 6 * b - 128
        lut[v] = 0 if t <= 0 else min(255, t // 5)
    return bytes(lut)


def blur(w: int, h: int, px: bytes) -> list[list[int]]:
    """5x5 Gaussian ([1 4 6 4 1] x [1 4 6 4 1], sum 256) with edge clamping; returns rows."""
    stride = w * 3
    hsum = []
    for y in range(h):
        row = list(px[y * stride:(y + 1) * stride])
        r = row[:3] * 2 + row + row[-3:] * 2    # two copies of the edge pixel on each side
        hsum.append([a + 4 * (b + d) + 6 * c + e
                     for a, b, c, d, e in zip(r, r[3:], r[6:], r[9:], r[12:])])
    out = []
    last = h - 1
    for y in range(h):
        r0 = hsum[max(0, y - 2)]
        r1 = hsum[max(0, y - 1)]
        r2 = hsum[y]
        r3 = hsum[min(last, y + 1)]
        r4 = hsum[min(last, y + 2)]
        out.append([(a + 4 * (b + d) + 6 * c + e + 128) >> 8
                    for a, b, c, d, e in zip(r0, r1, r2, r3, r4)])
    return out


def edit() -> tuple[int, int, bytes, str]:
    """Steps 1-5 on the command line's image: (crop width, crop height, RGB bytes, output path)."""
    src, dst = sys.argv[1], sys.argv[2]
    cx, cy, cw, ch = (int(a) for a in sys.argv[3:7])
    w, h, px = read_ppm(src)
    px = px.translate(build_lut())               # steps 2 and 3 on the whole image
    rows = blur(w, h, px)                        # step 4 on the whole image
    cropped = bytearray()                        # step 5
    for y in range(cy, cy + ch):
        cropped += bytes(rows[y][cx * 3:(cx + cw) * 3])
    return cw, ch, bytes(cropped), dst


def report(title: str, cw: int, ch: int, cropped: bytes, dst: str, center: tuple[int, int, int]) -> None:
    """Steps 8 and 9: writes the PPM and prints the result."""
    with open(dst, "wb") as f:
        f.write(f"P6\n{cw} {ch}\n255\n".encode("ascii") + cropped)
    sums = [sum(cropped[k::3]) for k in range(3)]
    sys.stdout.write(f"window={title}\nwidth={cw}\nheight={ch}\n"
                     f"sum_r={sums[0]}\nsum_g={sums[1]}\nsum_b={sums[2]}\n"
                     f"center={cw // 2},{ch // 2}:{center[0]},{center[1]},{center[2]}\n")
    sys.stdout.flush()


if sys.platform == "win32":
    # ============================================================== Win32 + GDI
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

    class PAINTSTRUCT(ctypes.Structure):
        _fields_ = [("hdc", wintypes.HDC), ("fErase", wintypes.BOOL), ("rcPaint", wintypes.RECT),
                    ("fRestore", wintypes.BOOL), ("fIncUpdate", wintypes.BOOL), ("rgbReserved", ctypes.c_byte * 32)]

    class BITMAPINFOHEADER(ctypes.Structure):
        _fields_ = [("biSize", wintypes.DWORD), ("biWidth", c_long), ("biHeight", c_long), ("biPlanes", wintypes.WORD),
                    ("biBitCount", wintypes.WORD), ("biCompression", wintypes.DWORD), ("biSizeImage", wintypes.DWORD),
                    ("biXPelsPerMeter", c_long), ("biYPelsPerMeter", c_long), ("biClrUsed", wintypes.DWORD),
                    ("biClrImportant", wintypes.DWORD)]

    WM_DESTROY, WM_PAINT, WM_TIMER = 0x0002, 0x000F, 0x0113
    WS_OVERLAPPED, WS_CAPTION, WS_SYSMENU, WS_MINIMIZEBOX = 0x00000000, 0x00C00000, 0x00080000, 0x00020000
    CW_USEDEFAULT, SW_SHOWNORMAL, PM_REMOVE, IDC_ARROW, SRCCOPY = -0x80000000, 1, 1, 32512, 0x00CC0020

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
    user32.GetWindowTextLengthW.argtypes = [wintypes.HWND]
    user32.GetWindowTextW.argtypes = [wintypes.HWND, wintypes.LPWSTR, c_int]
    user32.BeginPaint.restype = wintypes.HDC
    user32.BeginPaint.argtypes = [wintypes.HWND, ctypes.POINTER(PAINTSTRUCT)]
    user32.EndPaint.argtypes = [wintypes.HWND, ctypes.POINTER(PAINTSTRUCT)]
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
    gdi32.CreateDIBSection.restype = wintypes.HBITMAP
    gdi32.CreateDIBSection.argtypes = [wintypes.HDC, ctypes.POINTER(BITMAPINFOHEADER), c_uint,
                                       ctypes.POINTER(c_void_p), wintypes.HANDLE, wintypes.DWORD]
    gdi32.CreateCompatibleDC.restype = wintypes.HDC
    gdi32.CreateCompatibleDC.argtypes = [wintypes.HDC]
    gdi32.SelectObject.restype = wintypes.HGDIOBJ
    gdi32.SelectObject.argtypes = [wintypes.HDC, wintypes.HGDIOBJ]
    gdi32.BitBlt.argtypes = [wintypes.HDC, c_int, c_int, c_int, c_int, wintypes.HDC, c_int, c_int, wintypes.DWORD]
    gdi32.DeleteDC.argtypes = [wintypes.HDC]
    gdi32.DeleteObject.argtypes = [wintypes.HGDIOBJ]

    state = {"dib": None, "w": 0, "h": 0, "painted": False}

    @WNDPROC
    def window_proc(hwnd, msg, wp, lp):
        if msg == WM_PAINT:                                    # BitBlt the DIB section 1:1
            ps = PAINTSTRUCT()
            hdc = user32.BeginPaint(hwnd, ctypes.byref(ps))
            mem = gdi32.CreateCompatibleDC(hdc)
            old = gdi32.SelectObject(mem, state["dib"])
            gdi32.BitBlt(hdc, 0, 0, state["w"], state["h"], mem, 0, 0, SRCCOPY)
            gdi32.SelectObject(mem, old)
            gdi32.DeleteDC(mem)
            user32.EndPaint(hwnd, ctypes.byref(ps))
            state["painted"] = True
            return 0
        if msg == WM_TIMER:                                    # BENCH_HOLD_MS ended
            user32.DestroyWindow(hwnd)
            return 0
        if msg == WM_DESTROY:
            user32.PostQuitMessage(0)
            return 0
        return user32.DefWindowProcW(hwnd, msg, wp, lp)

    def main() -> int:
        cw, ch, cropped, dst = edit()

        # The image: a 32-bit top-down DIB section, BGRX.
        bi = BITMAPINFOHEADER(biSize=ctypes.sizeof(BITMAPINFOHEADER), biWidth=cw, biHeight=-ch, biPlanes=1,
                              biBitCount=32, biCompression=0)
        bits = c_void_p()
        dib = gdi32.CreateDIBSection(None, ctypes.byref(bi), 0, ctypes.byref(bits), None, 0)
        if not dib or not bits.value:
            sys.stderr.write("CreateDIBSection failed\n")
            return 1
        bgrx = bytearray(cw * ch * 4)
        bgrx[0::4], bgrx[1::4], bgrx[2::4] = cropped[2::3], cropped[1::3], cropped[0::3]
        ctypes.memmove(bits.value, bytes(bgrx), len(bgrx))
        state.update(dib=dib, w=cw, h=ch)

        inst = kernel32.GetModuleHandleW(None)
        wc = WNDCLASSW(lpfnWndProc=window_proc, hInstance=inst, hCursor=user32.LoadCursorW(None, IDC_ARROW),
                       lpszClassName="BenchPhoto")
        if not user32.RegisterClassW(ctypes.byref(wc)):
            sys.stderr.write("RegisterClass failed\n")
            return 1
        style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX
        r = wintypes.RECT(0, 0, cw, ch)                        # inner size -> outer size
        user32.AdjustWindowRect(ctypes.byref(r), style, False)
        win = user32.CreateWindowExW(0, "BenchPhoto", "Photo", style, CW_USEDEFAULT, CW_USEDEFAULT,
                                     r.right - r.left, r.bottom - r.top, None, None, inst, None)
        if not win:
            sys.stderr.write("CreateWindow failed\n")
            return 1
        user32.ShowWindow(win, SW_SHOWNORMAL)
        user32.UpdateWindow(win)                               # WM_PAINT, synchronously
        if not state["painted"]:
            sys.stderr.write("the window was not painted\n")
            return 1

        # Read back the title and the centre pixel from the DIB section's bits (BGRX).
        title = ctypes.create_unicode_buffer(user32.GetWindowTextLengthW(win) + 1)
        user32.GetWindowTextW(win, title, len(title))
        b, g, r_ = ctypes.string_at(bits.value + ((ch // 2) * cw + cw // 2) * 4, 3)
        report(title.value, cw, ch, cropped, dst, (r_, g, b))

        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up; its WM_TIMER then destroys it.
        if hold := os.environ.get("BENCH_HOLD_MS"):
            user32.SetTimer(win, 1, int(hold), None)
        else:
            user32.DestroyWindow(win)
        m = wintypes.MSG()
        while user32.GetMessageW(ctypes.byref(m), None, 0, 0) > 0:   # until WM_QUIT from WM_DESTROY
            user32.DispatchMessageW(ctypes.byref(m))
        user32.UnregisterClassW("BenchPhoto", inst)
        gdi32.DeleteObject(dib)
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

    class Size(ctypes.Structure):                              # = NSSize
        _fields_ = [("width", ctypes.c_double), ("height", ctypes.c_double)]

    @functools.lru_cache(maxsize=None)
    def _msg_send(ret, *types):
        """objc_msgSend cast to one exact signature: ret (*)(id, SEL, *types)."""
        return ctypes.CFUNCTYPE(ret, c_void_p, c_void_p, *types)(MSG_SEND)

    def send(obj, name: str, *args, ret=c_void_p, types=()):
        return _msg_send(ret, *types)(obj, objc.sel_registerName(name.encode()), *args)

    def cls(name: str):
        return objc.objc_getClass(name.encode())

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

    def main() -> int:
        cw, ch, cropped, dst = edit()
        pool = msg(msg(cls("NSAutoreleasePool"), "alloc"), "init")
        app = msg(cls("NSApplication"), "sharedApplication")
        send(app, "setActivationPolicy:", 0, ret=ctypes.c_byte, types=(c_long,))   # Regular
        msg(app, "finishLaunching")

        # The image: an NSBitmapImageRep (RGB, 8 bits per sample, no alpha) in an NSImage.
        rep = send(msg(cls("NSBitmapImageRep"), "alloc"),
                   "initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:"
                   "colorSpaceName:bytesPerRow:bitsPerPixel:",
                   None, cw, ch, 8, 3, 0, 0, nsstring("NSDeviceRGBColorSpace"), cw * 3, 24,
                   types=(c_void_p, c_long, c_long, c_long, c_long, ctypes.c_byte, ctypes.c_byte, c_void_p, c_long, c_long))
        data = msg(rep, "bitmapData")
        if not rep or not data:
            sys.stderr.write("cannot create the bitmap\n")
            return 1
        ctypes.memmove(data, cropped, len(cropped))
        image = send(msg(cls("NSImage"), "alloc"), "initWithSize:", Size(cw, ch), types=(Size,))
        msg_id(image, "addRepresentation:", rep)

        # NSWindowStyleMaskTitled | Closable | Miniaturizable, NSBackingStoreBuffered
        win = send(msg(cls("NSWindow"), "alloc"), "initWithContentRect:styleMask:backing:defer:",
                   Rect(0, 0, cw, ch), 1 | 2 | 4, 2, 0, types=(Rect, c_ulong, c_ulong, ctypes.c_byte))
        msg_id(win, "setTitle:", nsstring("Photo"))
        view = send(msg(cls("NSImageView"), "alloc"), "initWithFrame:", Rect(0, 0, cw, ch), types=(Rect,))
        send(view, "setImageScaling:", 2, ret=None, types=(c_ulong,))    # NSImageScaleNone
        msg_id(view, "setImage:", image)
        msg_id(win, "setContentView:", view)

        msg(win, "center")
        msg_id(win, "makeKeyAndOrderFront:", None)
        send(app, "activateIgnoringOtherApps:", 1, ret=None, types=(ctypes.c_byte,))
        msg(win, "display")                                    # draws the whole view tree now
        msg(win, "displayIfNeeded")
        pump_events(app, msg(cls("NSDate"), "distantPast"))

        # Read back from the bitmap rep of the image the view shows.
        shown = send(send(msg(view, "image"), "representations"), "objectAtIndex:", 0, types=(c_ulong,))
        p = (c_ulong * 3)()
        send(shown, "getPixel:atX:y:", p, cw // 2, ch // 2, ret=None, types=(ctypes.POINTER(c_ulong), c_long, c_long))
        report(utf8(msg(win, "title")), cw, ch, cropped, dst, (p[0], p[1], p[2]))

        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with AppKit's event loop running.
        if hold := os.environ.get("BENCH_HOLD_MS"):
            pump_events(app, send(cls("NSDate"), "dateWithTimeIntervalSinceNow:", int(hold) / 1000, types=(ctypes.c_double,)))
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

    class XImage(ctypes.Structure):
        pass

    GET_PIXEL = ctypes.CFUNCTYPE(c_ulong, ctypes.POINTER(XImage), c_int, c_int)

    class ImageFuncs(ctypes.Structure):                       # struct funcs inside XImage
        _fields_ = [("create_image", c_void_p), ("destroy_image", c_void_p), ("get_pixel", GET_PIXEL),
                    ("put_pixel", c_void_p), ("sub_image", c_void_p), ("add_pixel", c_void_p)]

    XImage._fields_ = [("width", c_int), ("height", c_int), ("xoffset", c_int), ("format", c_int),
                       ("data", c_void_p), ("byte_order", c_int), ("bitmap_unit", c_int),
                       ("bitmap_bit_order", c_int), ("bitmap_pad", c_int), ("depth", c_int),
                       ("bytes_per_line", c_int), ("bits_per_pixel", c_int), ("red_mask", c_ulong),
                       ("green_mask", c_ulong), ("blue_mask", c_ulong), ("obdata", c_void_p), ("f", ImageFuncs)]

    EXPOSE, EXPOSURE_MASK, Z_PIXMAP = 12, 1 << 15, 2

    x11 = ctypes.CDLL(ctypes.util.find_library("X11") or "libX11.so.6")
    libc = ctypes.CDLL(None)
    libc.malloc.restype = c_void_p
    libc.malloc.argtypes = [ctypes.c_size_t]
    for name, restype, argtypes in [
        ("XOpenDisplay", c_void_p, [c_char_p]),
        ("XDefaultScreen", c_int, [c_void_p]),
        ("XRootWindow", Window, [c_void_p, c_int]),
        ("XDefaultVisual", c_void_p, [c_void_p, c_int]),
        ("XDefaultDepth", c_int, [c_void_p, c_int]),
        ("XDefaultGC", c_void_p, [c_void_p, c_int]),
        ("XBlackPixel", c_ulong, [c_void_p, c_int]),
        ("XWhitePixel", c_ulong, [c_void_p, c_int]),
        ("XCreateSimpleWindow", Window, [c_void_p, Window, c_int, c_int, c_uint, c_uint, c_uint, c_ulong, c_ulong]),
        ("XStoreName", c_int, [c_void_p, Window, c_char_p]),
        ("XFetchName", c_int, [c_void_p, Window, ctypes.POINTER(c_void_p)]),
        ("XSelectInput", c_int, [c_void_p, Window, c_long]),
        ("XInternAtom", Atom, [c_void_p, c_char_p, c_int]),
        ("XSetWMProtocols", c_int, [c_void_p, Window, ctypes.POINTER(Atom), c_int]),
        ("XCreateImage", ctypes.POINTER(XImage), [c_void_p, c_void_p, c_uint, c_int, c_int, c_void_p, c_uint, c_uint, c_int, c_int]),
        ("XPutImage", c_int, [c_void_p, Window, c_void_p, ctypes.POINTER(XImage), c_int, c_int, c_int, c_int, c_uint, c_uint]),
        ("XDestroyImage", c_int, [ctypes.POINTER(XImage)]),
        ("XMapWindow", c_int, [c_void_p, Window]),
        ("XNextEvent", c_int, [c_void_p, ctypes.POINTER(XEvent)]),
        ("XSync", c_int, [c_void_p, c_int]),
        ("XPending", c_int, [c_void_p]),
        ("XConnectionNumber", c_int, [c_void_p]),
        ("XFree", c_int, [c_void_p]),
        ("XDestroyWindow", c_int, [c_void_p, Window]),
        ("XCloseDisplay", c_int, [c_void_p]),
    ]:
        fn = getattr(x11, name)
        fn.restype, fn.argtypes = restype, argtypes

    def shift(mask: int) -> int:
        """Bit position of the lowest set bit of a colour mask."""
        return (mask & -mask).bit_length() - 1

    def main() -> int:
        cw, ch, cropped, dst = edit()
        dpy = x11.XOpenDisplay(None)
        if not dpy:
            sys.stderr.write("cannot open the X display\n")
            return 1
        screen = x11.XDefaultScreen(dpy)
        visual, depth = x11.XDefaultVisual(dpy, screen), x11.XDefaultDepth(dpy, screen)

        # The image: a ZPixmap XImage, 32 bits per pixel in the visual's format. XDestroyImage frees
        # its data with free(), so the buffer comes from malloc.
        buf = libc.malloc(cw * ch * 4)
        image = x11.XCreateImage(dpy, visual, depth, Z_PIXMAP, 0, buf, cw, ch, 32, 0)
        if not image:
            sys.stderr.write("XCreateImage failed\n")
            return 1
        img = image.contents
        rm, gm, bm = img.red_mask, img.green_mask, img.blue_mask
        if img.bits_per_pixel != 32 or img.bytes_per_line != cw * 4:
            sys.stderr.write("unexpected XImage layout\n")
            return 1
        order = "little" if img.byte_order == 0 else "big"     # LSBFirst / MSBFirst
        rs, gs, bs = shift(rm), shift(gm), shift(bm)
        out = bytearray(cw * ch * 4)
        for i in range(cw * ch):
            v = (cropped[i * 3] << rs) & rm | (cropped[i * 3 + 1] << gs) & gm | (cropped[i * 3 + 2] << bs) & bm
            out[i * 4:i * 4 + 4] = v.to_bytes(4, order)
        ctypes.memmove(buf, bytes(out), len(out))

        win = x11.XCreateSimpleWindow(dpy, x11.XRootWindow(dpy, screen), 0, 0, cw, ch, 0,
                                      x11.XBlackPixel(dpy, screen), x11.XWhitePixel(dpy, screen))
        x11.XStoreName(dpy, win, b"Photo")
        x11.XSelectInput(dpy, win, EXPOSURE_MASK)
        wm_delete = Atom(x11.XInternAtom(dpy, b"WM_DELETE_WINDOW", 0))
        x11.XSetWMProtocols(dpy, win, ctypes.byref(wm_delete), 1)
        gc = x11.XDefaultGC(dpy, screen)
        x11.XMapWindow(dpy, win)

        ev = XEvent()
        while True:                                            # the first Expose: draw the image
            x11.XNextEvent(dpy, ctypes.byref(ev))
            if ev.type == EXPOSE and ev.xexpose.window == win and ev.xexpose.count == 0:
                x11.XPutImage(dpy, win, gc, image, 0, 0, 0, 0, cw, ch)
                break
        x11.XSync(dpy, 0)                                      # the drawing requests have been processed

        # Read back the title and the centre pixel from the XImage (its get_pixel = XGetPixel).
        name = c_void_p()
        title = b""
        if x11.XFetchName(dpy, win, ctypes.byref(name)) and name.value:
            title = ctypes.string_at(name.value)
            x11.XFree(name)
        v = img.f.get_pixel(image, cw // 2, ch // 2)
        report(title.decode(), cw, ch, cropped, dst, ((v & rm) >> rs, (v & gm) >> gs, (v & bm) >> bs))

        # Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up and redrawn. Xlib has no
        # timer, so wait on the connection's socket with a timeout between events.
        if hold := os.environ.get("BENCH_HOLD_MS"):
            end = time.monotonic() + int(hold) / 1000
            while (left := end - time.monotonic()) > 0:
                if not x11.XPending(dpy):
                    select.select([x11.XConnectionNumber(dpy)], [], [], left)
                    continue
                x11.XNextEvent(dpy, ctypes.byref(ev))
                if ev.type == EXPOSE and ev.xexpose.count == 0:
                    x11.XPutImage(dpy, win, gc, image, 0, 0, 0, 0, cw, ch)

        x11.XDestroyImage(image)
        x11.XDestroyWindow(dpy, win)
        x11.XCloseDisplay(dpy)
        return 0


if __name__ == "__main__":
    sys.exit(main())
