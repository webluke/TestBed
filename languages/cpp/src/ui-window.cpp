// Task: ui-window - open a window titled "Bench" with a label and a button, wait for the first
// paint, read the texts back from the widgets, and exit.
//
// The C++ standard library has no GUI, so this is GUI tier 3: the operating system's windowing
// API, called directly with only what ships with the toolchain (not the C++ standard library):
//   - Windows: Win32 (user32 + gdi32): a STATIC label and a BUTTON control. ShowWindow +
//     UpdateWindow paint the frame (WM_PAINT handled synchronously), then the queued child
//     paints are pumped. Texts are read back with GetWindowTextW and converted to UTF-8.
//   - macOS: AppKit through the Objective-C runtime's C API. A variadic template, send<R>(obj,
//     "selector:", args...), casts objc_msgSend to the exact function type of each call, which
//     arm64 requires. NSWindow + NSTextField label + NSButton; [window display] and
//     displayIfNeeded draw it. Linked with -framework AppKit -lobjc.
//   - Linux and other X11 systems: Xlib (-lX11). Xlib has no widgets, so the label and the button
//     are child windows that keep their text in their WM_NAME property and draw it on Expose.
//     The program waits for the first Expose of all three windows, then reads the texts back with
//     XFetchName.
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// texts are printed, with the toolkit's event loop running (a Win32 thread timer, an NSDate deadline
// for nextEventMatchingMask:, select() on the X connection), then closes as usual.
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <string>

namespace {

// BENCH_HOLD_MS in milliseconds; 0 when unset or empty.
long hold_ms()
{
    const char* s = std::getenv("BENCH_HOLD_MS");
    return s && *s ? std::strtol(s, nullptr, 10) : 0;
}

}  // namespace

#if defined(_WIN32)
// ================================================================== Win32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define UNICODE                                     // IDC_ARROW etc. as wide strings
#include <windows.h>

namespace {

constexpr int kQuitId = 1;

LRESULT CALLBACK window_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    switch (msg) {
    case WM_COMMAND:
        if (LOWORD(wp) == kQuitId) {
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

// The window text of hwnd, converted from UTF-16 to UTF-8.
std::string window_text(HWND hwnd)
{
    std::wstring wide(static_cast<std::size_t>(GetWindowTextLengthW(hwnd)) + 1, L'\0');
    wide.resize(static_cast<std::size_t>(GetWindowTextW(hwnd, wide.data(), static_cast<int>(wide.size()))));
    const int n = WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0, nullptr, nullptr);
    std::string utf8(static_cast<std::size_t>(n), '\0');
    WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), utf8.data(), n, nullptr, nullptr);
    return utf8;
}

void pump_messages()
{
    MSG m;
    while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE)) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
}

// For screenshots only: keep the message loop running until a thread timer fires (other components
// may own thread timers too, so its id is matched).
void hold_for_screenshot()
{
    const long ms = hold_ms();
    if (ms <= 0) return;
    const UINT_PTR timer = SetTimer(nullptr, 0, static_cast<UINT>(ms), nullptr);
    MSG m;
    while (GetMessageW(&m, nullptr, 0, 0) > 0 && !(m.message == WM_TIMER && m.hwnd == nullptr && m.wParam == timer)) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
    KillTimer(nullptr, timer);
}

}  // namespace

int main()
{
    const HINSTANCE inst = GetModuleHandleW(nullptr);
    WNDCLASSW wc{};
    wc.lpfnWndProc = window_proc;
    wc.hInstance = inst;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_BTNFACE + 1);
    wc.lpszClassName = L"BenchWindow";
    if (!RegisterClassW(&wc)) {
        std::cerr << "RegisterClass failed\n";
        return 1;
    }

    RECT r{0, 0, 480, 320};                         // inner size -> outer size
    AdjustWindowRect(&r, WS_OVERLAPPEDWINDOW, FALSE);
    const HWND win = CreateWindowExW(0, L"BenchWindow", L"Bench", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
                                     r.right - r.left, r.bottom - r.top, nullptr, nullptr, inst, nullptr);
    const HWND label = CreateWindowExW(0, L"STATIC", L"Hello, World!", WS_CHILD | WS_VISIBLE | SS_CENTER,
                                       140, 110, 200, 24, win, nullptr, inst, nullptr);
    const HWND button = CreateWindowExW(0, L"BUTTON", L"Quit", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON, 190, 160, 100, 30,
                                        win, reinterpret_cast<HMENU>(static_cast<INT_PTR>(kQuitId)), inst, nullptr);
    if (!win || !label || !button) {
        std::cerr << "CreateWindow failed\n";
        return 1;
    }
    const auto font = reinterpret_cast<WPARAM>(GetStockObject(DEFAULT_GUI_FONT));
    SendMessageW(label, WM_SETFONT, font, FALSE);
    SendMessageW(button, WM_SETFONT, font, FALSE);

    ShowWindow(win, SW_SHOWNORMAL);
    UpdateWindow(win);                              // WM_PAINT of the frame, synchronously
    pump_messages();                                // WM_PAINT of the label and the button

    std::cout << "window=" << window_text(win) << "\nlabel=" << window_text(label) << "\nbutton=" << window_text(button)
              << std::endl;
    hold_for_screenshot();

    DestroyWindow(win);
    MSG m;
    while (GetMessageW(&m, nullptr, 0, 0) > 0)      // until WM_QUIT from WM_DESTROY
        DispatchMessageW(&m);
    UnregisterClassW(L"BenchWindow", inst);
}

#elif defined(__APPLE__)
// ================================================================== AppKit via the objc runtime
#include <objc/message.h>
#include <objc/runtime.h>

namespace {

struct Rect { double x, y, width, height; };        // = NSRect (CGFloat is double on 64-bit)
using NSUInteger = unsigned long;
using NSInteger = long;

// [obj selector:args...] with objc_msgSend cast to R(id, SEL, Args...), as arm64 requires.
template <typename R = id, typename... Args>
R send(id obj, const char* selector, Args... args)
{
    return reinterpret_cast<R (*)(id, SEL, Args...)>(objc_msgSend)(obj, sel_registerName(selector), args...);
}

id cls(const char* name) { return reinterpret_cast<id>(objc_getClass(name)); }
id nsstring(const char* utf8) { return send(cls("NSString"), "stringWithUTF8String:", utf8); }
std::string text(id nsstr) { return send<const char*>(nsstr, "UTF8String"); }

void pump_events(id app)
{
    const id past = send(cls("NSDate"), "distantPast");
    const id mode = nsstring("kCFRunLoopDefaultMode");     // = NSDefaultRunLoopMode
    while (const id ev = send(app, "nextEventMatchingMask:untilDate:inMode:dequeue:", ~0ULL, past, mode, BOOL(YES)))
        send<void>(app, "sendEvent:", ev);
}

// For screenshots only: keep handling events (the window keeps repainting) until the deadline.
void hold_for_screenshot(id app)
{
    const long ms = hold_ms();
    if (ms <= 0) return;
    const id until = send(cls("NSDate"), "dateWithTimeIntervalSinceNow:", ms / 1000.0);
    const id mode = nsstring("kCFRunLoopDefaultMode");
    while (send<double>(until, "timeIntervalSinceNow") > 0)
        if (const id ev = send(app, "nextEventMatchingMask:untilDate:inMode:dequeue:", ~0ULL, until, mode, BOOL(YES)))
            send<void>(app, "sendEvent:", ev);
}

}  // namespace

int main()
{
    const id pool = send(send(cls("NSAutoreleasePool"), "alloc"), "init");
    const id app = send(cls("NSApplication"), "sharedApplication");
    send<BOOL>(app, "setActivationPolicy:", NSInteger{0});  // NSApplicationActivationPolicyRegular
    send<void>(app, "finishLaunching");

    // NSWindowStyleMaskTitled | Closable | Miniaturizable, NSBackingStoreBuffered
    const id win = send(send(cls("NSWindow"), "alloc"), "initWithContentRect:styleMask:backing:defer:",
                        Rect{0, 0, 480, 320}, NSUInteger{1 | 2 | 4}, NSUInteger{2}, BOOL(NO));
    send<void>(win, "setTitle:", nsstring("Bench"));

    const id label = send(cls("NSTextField"), "labelWithString:", nsstring("Hello, World!"));
    send<void>(label, "setFrame:", Rect{140, 190, 200, 24});
    const id button = send(cls("NSButton"), "buttonWithTitle:target:action:", nsstring("Quit"), app,
                           sel_registerName("terminate:"));
    send<void>(button, "setFrame:", Rect{190, 130, 100, 32});
    const id content = send(win, "contentView");
    send<void>(content, "addSubview:", label);
    send<void>(content, "addSubview:", button);

    send<void>(win, "center");
    send<void>(win, "makeKeyAndOrderFront:", id{nil});
    send<void>(app, "activateIgnoringOtherApps:", BOOL(YES));
    send<void>(win, "display");                      // draws the whole view tree now
    send<void>(win, "displayIfNeeded");
    pump_events(app);

    std::cout << "window=" << text(send(win, "title")) << "\nlabel=" << text(send(label, "stringValue"))
              << "\nbutton=" << text(send(button, "title")) << std::endl;
    hold_for_screenshot(app);

    send<void>(win, "close");                        // released when closed (the default)
    send<void>(pool, "drain");
}

#else
// ================================================================== Xlib
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <sys/select.h>

namespace {

// The WM_NAME text of a window ("" if none).
std::string window_name(Display* dpy, Window w)
{
    char* name = nullptr;
    if (!XFetchName(dpy, w, &name) || !name) return {};
    std::string s(name);
    XFree(name);
    return s;
}

// Draws a child window's own text, centred.
void draw(Display* dpy, Window w, GC gc, XFontStruct* font, int width, int height)
{
    const std::string s = window_name(dpy, w);
    const int len = static_cast<int>(s.size());
    const int tw = XTextWidth(font, s.c_str(), len);
    XDrawString(dpy, w, gc, (width - tw) / 2, (height + font->ascent - font->descent) / 2, s.c_str(), len);
}

// For screenshots only: keep handling X events (redrawing on Expose) until the deadline; select()
// on the X connection waits between events.
void hold_for_screenshot(Display* dpy, Window label, Window button, GC gc, XFontStruct* font)
{
    const long ms = hold_ms();
    if (ms <= 0) return;
    using clock = std::chrono::steady_clock;
    const auto end = clock::now() + std::chrono::milliseconds(ms);
    for (;;) {
        while (XPending(dpy)) {
            XEvent ev;
            XNextEvent(dpy, &ev);
            if (ev.type == Expose && ev.xexpose.count == 0 && ev.xexpose.window == label) draw(dpy, label, gc, font, 200, 24);
            else if (ev.type == Expose && ev.xexpose.count == 0 && ev.xexpose.window == button) draw(dpy, button, gc, font, 100, 30);
        }
        XFlush(dpy);
        const auto left = std::chrono::duration_cast<std::chrono::microseconds>(end - clock::now()).count();
        if (left <= 0) return;
        timeval tv{static_cast<time_t>(left / 1000000), static_cast<suseconds_t>(left % 1000000)};
        fd_set fds;
        FD_ZERO(&fds);
        FD_SET(ConnectionNumber(dpy), &fds);
        select(ConnectionNumber(dpy) + 1, &fds, nullptr, nullptr, &tv);
    }
}

}  // namespace

int main()
{
    Display* dpy = XOpenDisplay(nullptr);
    if (!dpy) {
        std::cerr << "cannot open the X display\n";
        return 1;
    }
    const int screen = DefaultScreen(dpy);
    const unsigned long black = BlackPixel(dpy, screen), white = WhitePixel(dpy, screen);

    const Window win = XCreateSimpleWindow(dpy, RootWindow(dpy, screen), 0, 0, 480, 320, 0, black, white);
    const Window label = XCreateSimpleWindow(dpy, win, 140, 110, 200, 24, 0, black, white);
    const Window button = XCreateSimpleWindow(dpy, win, 190, 160, 100, 30, 1, black, white);
    XStoreName(dpy, win, "Bench");
    XStoreName(dpy, label, "Hello, World!");
    XStoreName(dpy, button, "Quit");
    XSelectInput(dpy, win, ExposureMask);
    XSelectInput(dpy, label, ExposureMask);
    XSelectInput(dpy, button, ExposureMask | ButtonPressMask);
    Atom wm_delete = XInternAtom(dpy, "WM_DELETE_WINDOW", False);
    XSetWMProtocols(dpy, win, &wm_delete, 1);

    const GC gc = XCreateGC(dpy, win, 0, nullptr);
    XSetForeground(dpy, gc, black);
    XFontStruct* font = XQueryFont(dpy, XGContextFromGC(gc));
    if (!font) {
        std::cerr << "no default font\n";
        return 1;
    }

    XMapSubwindows(dpy, win);
    XMapWindow(dpy, win);

    bool win_seen = false, label_seen = false, button_seen = false;
    while (!(win_seen && label_seen && button_seen)) {
        XEvent ev;
        XNextEvent(dpy, &ev);
        if (ev.type != Expose || ev.xexpose.count != 0) continue;
        if (ev.xexpose.window == win) {
            win_seen = true;
        } else if (ev.xexpose.window == label) {
            draw(dpy, label, gc, font, 200, 24);
            label_seen = true;
        } else if (ev.xexpose.window == button) {
            draw(dpy, button, gc, font, 100, 30);
            button_seen = true;
        }
    }
    XSync(dpy, False);                              // the drawing requests have been processed

    std::cout << "window=" << window_name(dpy, win) << "\nlabel=" << window_name(dpy, label)
              << "\nbutton=" << window_name(dpy, button) << std::endl;
    hold_for_screenshot(dpy, label, button, gc, font);

    XFreeFontInfo(nullptr, font, 1);
    XFreeGC(dpy, gc);
    XDestroyWindow(dpy, win);
    XCloseDisplay(dpy);
}
#endif
