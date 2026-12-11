/*
 * Task: ui-window - open a window titled "Bench" with a label and a button, wait for the first
 * paint, read the texts back from the widgets, and exit.
 *
 * ISO C has no GUI, so this is GUI tier 3: the operating system's own windowing API, called
 * directly with only what ships with the toolchain (not the C standard library):
 *   - Windows: Win32 (user32 + gdi32). The label is a STATIC control, the button a BUTTON
 *     control. ShowWindow + UpdateWindow paint the window (WM_PAINT handled synchronously), then
 *     the queued child paints are pumped. Texts are read back with GetWindowTextW and converted
 *     from UTF-16 to UTF-8.
 *   - macOS: AppKit through the Objective-C runtime's C API (objc_getClass, sel_registerName,
 *     objc_msgSend cast to the exact prototype of each method). NSWindow, NSTextField label,
 *     NSButton; [window display] + displayIfNeeded draw it; texts come back from -title and
 *     -stringValue. Linked with -framework AppKit -lobjc.
 *   - Linux and other X11 systems: Xlib (-lX11). Xlib has no widgets, so the label and the button
 *     are child windows that carry their text in their WM_NAME property and draw it themselves on
 *     Expose. The program waits for the first Expose of all three windows, then reads the texts
 *     back with XFetchName.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(_WIN32)
/* ================================================================== Win32 */
#  define WIN32_LEAN_AND_MEAN
#  include <windows.h>

#define ID_QUIT 1

/* For screenshots only: with BENCH_HOLD_MS set, keep the window up that long with the message
   loop running (a thread timer; other components may own thread timers too, so match its id). */
static void hold_for_screenshot(void)
{
    const char *s = getenv("BENCH_HOLD_MS");
    long ms = s && *s ? strtol(s, NULL, 10) : 0;
    if (ms <= 0)
        return;
    UINT_PTR timer = SetTimer(NULL, 0, (UINT)ms, NULL);
    MSG m;
    while (GetMessageW(&m, NULL, 0, 0) > 0 && !(m.message == WM_TIMER && m.hwnd == NULL && m.wParam == timer)) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
}

static LRESULT CALLBACK window_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    switch (msg) {
    case WM_COMMAND:
        if (LOWORD(wp) == ID_QUIT) {
            DestroyWindow(hwnd);
            return 0;
        }
        break;
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

/* Prints key=<window text of hwnd>, converted from UTF-16 to UTF-8. */
static void print_text(const char *key, HWND hwnd)
{
    wchar_t wide[256];
    char utf8[1024];
    GetWindowTextW(hwnd, wide, 256);
    WideCharToMultiByte(CP_UTF8, 0, wide, -1, utf8, sizeof utf8, NULL, NULL);
    printf("%s=%s\n", key, utf8);
}

static void pump_messages(void)
{
    MSG m;
    while (PeekMessageW(&m, NULL, 0, 0, PM_REMOVE)) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
}

int main(void)
{
    HINSTANCE inst = GetModuleHandleW(NULL);
    WNDCLASSW wc = { 0 };
    wc.lpfnWndProc = window_proc;
    wc.hInstance = inst;
    wc.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    wc.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1);
    wc.lpszClassName = L"BenchWindow";
    if (!RegisterClassW(&wc)) {
        fprintf(stderr, "RegisterClass failed\n");
        return 1;
    }

    RECT r = { 0, 0, 480, 320 };                 /* inner size -> outer size */
    AdjustWindowRect(&r, WS_OVERLAPPEDWINDOW, FALSE);
    HWND win = CreateWindowExW(0, L"BenchWindow", L"Bench", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
                               r.right - r.left, r.bottom - r.top, NULL, NULL, inst, NULL);
    HWND label = CreateWindowExW(0, L"STATIC", L"Hello, World!", WS_CHILD | WS_VISIBLE | SS_CENTER,
                                 140, 110, 200, 24, win, NULL, inst, NULL);
    HWND button = CreateWindowExW(0, L"BUTTON", L"Quit", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
                                  190, 160, 100, 30, win, (HMENU)(INT_PTR)ID_QUIT, inst, NULL);
    if (!win || !label || !button) {
        fprintf(stderr, "CreateWindow failed\n");
        return 1;
    }
    HFONT font = (HFONT)GetStockObject(DEFAULT_GUI_FONT);
    SendMessageW(label, WM_SETFONT, (WPARAM)font, FALSE);
    SendMessageW(button, WM_SETFONT, (WPARAM)font, FALSE);

    ShowWindow(win, SW_SHOWNORMAL);
    UpdateWindow(win);                           /* WM_PAINT of the frame, synchronously */
    pump_messages();                             /* WM_PAINT of the label and the button */

    print_text("window", win);
    print_text("label", label);
    print_text("button", button);
    fflush(stdout);

    hold_for_screenshot();
    DestroyWindow(win);
    MSG m;
    while (GetMessageW(&m, NULL, 0, 0) > 0)      /* until WM_QUIT from WM_DESTROY */
        DispatchMessageW(&m);
    UnregisterClassW(L"BenchWindow", inst);
    return 0;
}

#elif defined(__APPLE__)
/* ================================================================== AppKit via the objc runtime */
#  include <objc/message.h>
#  include <objc/runtime.h>

typedef struct { double x, y, width, height; } Rect;   /* = NSRect (CGFloat is double on 64-bit) */

/* objc_msgSend must be cast to each method's exact signature (required on arm64). */
#define SEND(ret, ...) ((ret (*)(id, SEL, ##__VA_ARGS__))objc_msgSend)

static id cls(const char *name) { return (id)objc_getClass(name); }
static SEL sel(const char *name) { return sel_registerName(name); }
static id msg(id obj, const char *name) { return SEND(id)(obj, sel(name)); }
static id msg_id(id obj, const char *name, id arg) { return SEND(id, id)(obj, sel(name), arg); }
static id nsstring(const char *utf8) { return SEND(id, const char *)(cls("NSString"), sel("stringWithUTF8String:"), utf8); }
static const char *utf8(id nsstr) { return SEND(const char *)(nsstr, sel("UTF8String")); }

/* For screenshots only: with BENCH_HOLD_MS set, keep handling events (the window keeps
   repainting) until that many milliseconds have passed. */
static void hold_for_screenshot(id app)
{
    const char *s = getenv("BENCH_HOLD_MS");
    long ms = s && *s ? strtol(s, NULL, 10) : 0;
    if (ms <= 0)
        return;
    id until = SEND(id, double)(cls("NSDate"), sel("dateWithTimeIntervalSinceNow:"), ms / 1000.0);
    id mode = nsstring("kCFRunLoopDefaultMode");
    while (SEND(double)(until, sel("timeIntervalSinceNow")) > 0) {
        id ev = SEND(id, unsigned long long, id, id, signed char)(
            app, sel("nextEventMatchingMask:untilDate:inMode:dequeue:"), ~0ULL, until, mode, 1);
        if (ev)
            msg_id(app, "sendEvent:", ev);
    }
}

/* Handles every queued event without waiting. */
static void pump_events(id app)
{
    id past = msg(cls("NSDate"), "distantPast");
    id mode = nsstring("kCFRunLoopDefaultMode");             /* = NSDefaultRunLoopMode */
    for (;;) {
        id ev = SEND(id, unsigned long long, id, id, signed char)(
            app, sel("nextEventMatchingMask:untilDate:inMode:dequeue:"), ~0ULL, past, mode, 1);
        if (!ev)
            break;
        msg_id(app, "sendEvent:", ev);
    }
}

int main(void)
{
    id pool = msg(msg(cls("NSAutoreleasePool"), "alloc"), "init");
    id app = msg(cls("NSApplication"), "sharedApplication");
    SEND(signed char, long)(app, sel("setActivationPolicy:"), 0);   /* NSApplicationActivationPolicyRegular */
    msg(app, "finishLaunching");

    /* NSWindowStyleMaskTitled | Closable | Miniaturizable, NSBackingStoreBuffered */
    id win = SEND(id, Rect, unsigned long, unsigned long, signed char)(
        msg(cls("NSWindow"), "alloc"), sel("initWithContentRect:styleMask:backing:defer:"),
        (Rect){ 0, 0, 480, 320 }, 1 | 2 | 4, 2, 0);
    msg_id(win, "setTitle:", nsstring("Bench"));

    id label = msg_id(cls("NSTextField"), "labelWithString:", nsstring("Hello, World!"));
    SEND(void, Rect)(label, sel("setFrame:"), (Rect){ 140, 190, 200, 24 });
    id button = SEND(id, id, id, SEL)(cls("NSButton"), sel("buttonWithTitle:target:action:"),
                                      nsstring("Quit"), app, sel("terminate:"));
    SEND(void, Rect)(button, sel("setFrame:"), (Rect){ 190, 130, 100, 32 });
    id content = msg(win, "contentView");
    msg_id(content, "addSubview:", label);
    msg_id(content, "addSubview:", button);

    msg(win, "center");
    msg_id(win, "makeKeyAndOrderFront:", nil);
    SEND(void, signed char)(app, sel("activateIgnoringOtherApps:"), 1);
    msg(win, "display");                         /* draws the whole view tree now */
    msg(win, "displayIfNeeded");
    pump_events(app);

    printf("window=%s\n", utf8(msg(win, "title")));
    printf("label=%s\n", utf8(msg(label, "stringValue")));
    printf("button=%s\n", utf8(msg(button, "title")));
    fflush(stdout);

    hold_for_screenshot(app);
    msg(win, "close");                           /* released when closed (the default) */
    msg(pool, "drain");
    return 0;
}

#else
/* ================================================================== Xlib */
#  include <X11/Xlib.h>
#  include <X11/Xutil.h>
#  include <sys/select.h>
#  include <sys/time.h>

/* Draws a child window's own text (its WM_NAME) centred in it. */
static void draw(Display *dpy, Window w, GC gc, XFontStruct *font, int width, int height)
{
    char *text = NULL;
    if (!XFetchName(dpy, w, &text) || !text)
        return;
    int len = (int)strlen(text);
    int tw = XTextWidth(font, text, len);
    XDrawString(dpy, w, gc, (width - tw) / 2, (height + font->ascent - font->descent) / 2, text, len);
    XFree(text);
}

/* For screenshots only: with BENCH_HOLD_MS set, keep handling X events (redrawing on Expose)
   until that many milliseconds have passed; select() on the X connection waits between events. */
static void hold_for_screenshot(Display *dpy, Window label, Window button, GC gc, XFontStruct *font)
{
    const char *s = getenv("BENCH_HOLD_MS");
    long ms = s && *s ? strtol(s, NULL, 10) : 0;
    if (ms <= 0)
        return;
    struct timeval end, now;
    gettimeofday(&end, NULL);
    end.tv_sec += ms / 1000;
    end.tv_usec += (ms % 1000) * 1000;
    for (;;) {
        while (XPending(dpy)) {
            XEvent ev;
            XNextEvent(dpy, &ev);
            if (ev.type == Expose && ev.xexpose.count == 0 && ev.xexpose.window == label)
                draw(dpy, label, gc, font, 200, 24);
            else if (ev.type == Expose && ev.xexpose.count == 0 && ev.xexpose.window == button)
                draw(dpy, button, gc, font, 100, 30);
        }
        XFlush(dpy);
        gettimeofday(&now, NULL);
        long left = (end.tv_sec - now.tv_sec) * 1000000L + (end.tv_usec - now.tv_usec);
        if (left <= 0)
            return;
        struct timeval tv = { left / 1000000L, left % 1000000L };
        fd_set fds;
        FD_ZERO(&fds);
        FD_SET(ConnectionNumber(dpy), &fds);
        select(ConnectionNumber(dpy) + 1, &fds, NULL, NULL, &tv);
    }
}

static void print_name(Display *dpy, const char *key, Window w)
{
    char *text = NULL;
    XFetchName(dpy, w, &text);
    printf("%s=%s\n", key, text ? text : "");
    if (text)
        XFree(text);
}

int main(void)
{
    Display *dpy = XOpenDisplay(NULL);
    if (!dpy) {
        fprintf(stderr, "cannot open the X display\n");
        return 1;
    }
    int screen = DefaultScreen(dpy);
    unsigned long black = BlackPixel(dpy, screen), white = WhitePixel(dpy, screen);

    Window win = XCreateSimpleWindow(dpy, RootWindow(dpy, screen), 0, 0, 480, 320, 0, black, white);
    Window label = XCreateSimpleWindow(dpy, win, 140, 110, 200, 24, 0, black, white);
    Window button = XCreateSimpleWindow(dpy, win, 190, 160, 100, 30, 1, black, white);
    XStoreName(dpy, win, "Bench");
    XStoreName(dpy, label, "Hello, World!");
    XStoreName(dpy, button, "Quit");
    XSelectInput(dpy, win, ExposureMask);
    XSelectInput(dpy, label, ExposureMask);
    XSelectInput(dpy, button, ExposureMask | ButtonPressMask);
    Atom wm_delete = XInternAtom(dpy, "WM_DELETE_WINDOW", False);
    XSetWMProtocols(dpy, win, &wm_delete, 1);

    GC gc = XCreateGC(dpy, win, 0, NULL);
    XSetForeground(dpy, gc, black);
    XFontStruct *font = XQueryFont(dpy, XGContextFromGC(gc));
    if (!font) {
        fprintf(stderr, "no default font\n");
        return 1;
    }

    XMapSubwindows(dpy, win);
    XMapWindow(dpy, win);

    int exposed = 0;                              /* bit 0: window, 1: label, 2: button */
    while (exposed != 7) {
        XEvent ev;
        XNextEvent(dpy, &ev);
        if (ev.type != Expose || ev.xexpose.count != 0)
            continue;
        if (ev.xexpose.window == win) {
            exposed |= 1;
        } else if (ev.xexpose.window == label) {
            draw(dpy, label, gc, font, 200, 24);
            exposed |= 2;
        } else if (ev.xexpose.window == button) {
            draw(dpy, button, gc, font, 100, 30);
            exposed |= 4;
        }
    }
    XSync(dpy, False);                            /* the drawing requests have been processed */

    print_name(dpy, "window", win);
    print_name(dpy, "label", label);
    print_name(dpy, "button", button);
    fflush(stdout);

    hold_for_screenshot(dpy, label, button, gc, font);

    XFreeFontInfo(NULL, font, 1);
    XFreeGC(dpy, gc);
    XDestroyWindow(dpy, win);
    XCloseDisplay(dpy);
    return 0;
}
#endif
