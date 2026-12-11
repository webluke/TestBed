// Task: ui-list - fill the platform's standard list control with every line of a file, select and
// scroll to the middle item, wait for the paint, read the control back, and exit.
//
// The C++ standard library has no GUI, so this is GUI tier 3 (see ui-window.cpp):
//   - Windows: a Win32 LISTBOX (user32). The file is converted to UTF-16 once and split into
//     std::wstrings. With redraw off (WM_SETREDRAW) and storage reserved (LB_INITSTORAGE), every
//     line is added with LB_ADDSTRING, the control's standard bulk path; LB_SETCURSEL selects the
//     middle item and scrolls it into view. Everything is read back from the control
//     (LB_GETCOUNT, LB_GETTEXT, LB_GETCURSEL).
//   - macOS: an AppKit NSTableView in an NSScrollView, through the Objective-C runtime's C API. A
//     data source is the standard way to feed a long NSTableView, so a tiny class is created at
//     run time (objc_allocateClassPair + class_addMethod) whose two methods answer from a
//     std::vector<std::string>. The texts are read back through the table: -numberOfRows,
//     -selectedRow and the cell it prepares for a row (-preparedCellAtColumn:row:).
//   - Linux: not supported. Xlib has no list control (or any widget); a list box would need Xt
//     with Athena/Motif, which are separate libraries, or a hand-written widget, which the task
//     forbids.
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// lines are printed, with the toolkit's event loop running (a Win32 thread timer, an NSDate
// deadline for nextEventMatchingMask:), then closes as usual.
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <iterator>
#include <string>
#include <string_view>
#include <vector>

namespace {

std::string read_file(const char* path)
{
    std::ifstream file(path, std::ios::binary);
    if (!file) {
        std::cerr << "cannot open " << path << '\n';
        std::exit(1);
    }
    return {std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>()};
}

// Splits text into lines like Python's splitlines() for \n and \r\n endings.
template <typename Char>
std::vector<std::basic_string<Char>> split_lines(std::basic_string_view<Char> text)
{
    std::vector<std::basic_string<Char>> lines;
    while (!text.empty()) {
        const auto nl = text.find(Char('\n'));
        auto line = text.substr(0, nl);
        if (!line.empty() && line.back() == Char('\r')) line.remove_suffix(1);
        lines.emplace_back(line);
        text.remove_prefix(nl == text.npos ? text.size() : nl + 1);
    }
    return lines;
}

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

LRESULT CALLBACK window_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_DESTROY) {
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

std::wstring widen(std::string_view utf8)
{
    const int n = MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
    std::wstring wide(static_cast<std::size_t>(n), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), wide.data(), n);
    return wide;
}

std::string narrow(std::wstring_view wide)
{
    const int n = WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0, nullptr, nullptr);
    std::string utf8(static_cast<std::size_t>(n), '\0');
    WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), utf8.data(), n, nullptr, nullptr);
    return utf8;
}

// The text of list item i, as UTF-8 ("" if there is no such item).
std::string item_text(HWND list, LRESULT i)
{
    const LRESULT len = SendMessageW(list, LB_GETTEXTLEN, static_cast<WPARAM>(i), 0);
    if (len == LB_ERR) return {};
    std::wstring wide(static_cast<std::size_t>(len) + 1, L'\0');
    wide.resize(static_cast<std::size_t>(SendMessageW(list, LB_GETTEXT, static_cast<WPARAM>(i), reinterpret_cast<LPARAM>(wide.data()))));
    return narrow(wide);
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

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: ui-list list.txt\n";
        return 1;
    }
    const std::wstring text = widen(read_file(argv[1]));
    const std::vector<std::wstring> lines = split_lines(std::wstring_view(text));

    const HINSTANCE inst = GetModuleHandleW(nullptr);
    WNDCLASSW wc{};
    wc.lpfnWndProc = window_proc;
    wc.hInstance = inst;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_BTNFACE + 1);
    wc.lpszClassName = L"BenchListWindow";
    RegisterClassW(&wc);
    RECT r{0, 0, 480, 640};
    AdjustWindowRect(&r, WS_OVERLAPPEDWINDOW, FALSE);
    const HWND win = CreateWindowExW(0, L"BenchListWindow", L"Bench List", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT,
                                     CW_USEDEFAULT, r.right - r.left, r.bottom - r.top, nullptr, nullptr, inst, nullptr);
    const HWND list = CreateWindowExW(WS_EX_CLIENTEDGE, L"LISTBOX", nullptr,
                                      WS_CHILD | WS_VISIBLE | WS_VSCROLL | LBS_NOINTEGRALHEIGHT | LBS_NOTIFY, 0, 0, 480,
                                      640, win, reinterpret_cast<HMENU>(static_cast<INT_PTR>(1)), inst, nullptr);
    if (!win || !list) {
        std::cerr << "CreateWindow failed\n";
        return 1;
    }
    SendMessageW(list, WM_SETFONT, reinterpret_cast<WPARAM>(GetStockObject(DEFAULT_GUI_FONT)), FALSE);

    SendMessageW(list, WM_SETREDRAW, FALSE, 0);
    SendMessageW(list, LB_INITSTORAGE, lines.size(), static_cast<LPARAM>(text.size() * sizeof(wchar_t)));
    for (const auto& line : lines) {
        const LRESULT res = SendMessageW(list, LB_ADDSTRING, 0, reinterpret_cast<LPARAM>(line.c_str()));
        if (res == LB_ERR || res == LB_ERRSPACE) {
            std::cerr << "LB_ADDSTRING failed\n";
            return 1;
        }
    }
    SendMessageW(list, WM_SETREDRAW, TRUE, 0);
    SendMessageW(list, LB_SETCURSEL, lines.size() / 2, 0);   // selects and scrolls into view

    ShowWindow(win, SW_SHOWNORMAL);
    UpdateWindow(win);
    UpdateWindow(list);                             // WM_PAINT of the list box, synchronously
    MSG m;
    while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE)) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }

    const LRESULT count = SendMessageW(list, LB_GETCOUNT, 0, 0);
    std::cout << "items=" << count << "\nfirst=" << item_text(list, 0) << "\nlast=" << item_text(list, count - 1)
              << "\nselected=" << item_text(list, SendMessageW(list, LB_GETCURSEL, 0, 0)) << std::endl;
    hold_for_screenshot();

    DestroyWindow(win);
    while (GetMessageW(&m, nullptr, 0, 0) > 0)
        DispatchMessageW(&m);
    UnregisterClassW(L"BenchListWindow", inst);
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
std::string text(id nsstr) { return nsstr ? send<const char*>(nsstr, "UTF8String") : ""; }

std::vector<std::string> g_lines;                    // what the data source serves

NSInteger rows_in_table(id, SEL, id) { return static_cast<NSInteger>(g_lines.size()); }

id value_for_row(id, SEL, id, id, NSInteger row)
{
    return row >= 0 && static_cast<std::size_t>(row) < g_lines.size() ? nsstring(g_lines[static_cast<std::size_t>(row)].c_str()) : nil;
}

// Text of a row as the table shows it: the cell it prepares for drawing that row.
std::string row_text(id table, NSInteger row)
{
    return text(send(send(table, "preparedCellAtColumn:row:", NSInteger{0}, row), "stringValue"));
}

}  // namespace

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: ui-list list.txt\n";
        return 1;
    }
    const std::string file_text = read_file(argv[1]);
    g_lines = split_lines(std::string_view(file_text));

    const id pool = send(send(cls("NSAutoreleasePool"), "alloc"), "init");
    const id app = send(cls("NSApplication"), "sharedApplication");
    send<BOOL>(app, "setActivationPolicy:", NSInteger{0});
    send<void>(app, "finishLaunching");

    Class source_class = objc_allocateClassPair(objc_getClass("NSObject"), "BenchListSource", 0);
    class_addMethod(source_class, sel_registerName("numberOfRowsInTableView:"), reinterpret_cast<IMP>(rows_in_table), "q@:@");
    class_addMethod(source_class, sel_registerName("tableView:objectValueForTableColumn:row:"),
                    reinterpret_cast<IMP>(value_for_row), "@@:@@q");
    if (Protocol* proto = objc_getProtocol("NSTableViewDataSource")) class_addProtocol(source_class, proto);
    objc_registerClassPair(source_class);
    const id source = send(send(reinterpret_cast<id>(source_class), "alloc"), "init");

    const Rect frame{0, 0, 480, 640};
    const id win = send(send(cls("NSWindow"), "alloc"), "initWithContentRect:styleMask:backing:defer:", frame,
                        NSUInteger{1 | 2 | 4}, NSUInteger{2}, BOOL(NO));
    send<void>(win, "setTitle:", nsstring("Bench List"));

    const id table = send(send(cls("NSTableView"), "alloc"), "initWithFrame:", frame);
    const id column = send(send(cls("NSTableColumn"), "alloc"), "initWithIdentifier:", nsstring("line"));
    send<void>(column, "setWidth:", 460.0);
    send<void>(table, "addTableColumn:", column);
    send<void>(table, "setHeaderView:", id{nil});
    send<void>(table, "setDataSource:", source);

    const id scroll = send(send(cls("NSScrollView"), "alloc"), "initWithFrame:", frame);
    send<void>(scroll, "setHasVerticalScroller:", BOOL(YES));
    send<void>(scroll, "setDocumentView:", table);
    send<void>(win, "setContentView:", scroll);

    send<void>(table, "reloadData");
    const auto mid = static_cast<NSInteger>(g_lines.size() / 2);
    send<void>(table, "selectRowIndexes:byExtendingSelection:",
               send(cls("NSIndexSet"), "indexSetWithIndex:", static_cast<NSUInteger>(mid)), BOOL(NO));
    send<void>(table, "scrollRowToVisible:", mid);

    send<void>(win, "center");
    send<void>(win, "makeKeyAndOrderFront:", id{nil});
    send<void>(app, "activateIgnoringOtherApps:", BOOL(YES));
    send<void>(win, "display");
    send<void>(win, "displayIfNeeded");
    const id past = send(cls("NSDate"), "distantPast");
    const id mode = nsstring("kCFRunLoopDefaultMode");
    while (const id ev = send(app, "nextEventMatchingMask:untilDate:inMode:dequeue:", ~0ULL, past, mode, BOOL(YES)))
        send<void>(app, "sendEvent:", ev);

    const auto count = send<NSInteger>(table, "numberOfRows");
    std::cout << "items=" << count << "\nfirst=" << row_text(table, 0) << "\nlast=" << row_text(table, count - 1)
              << "\nselected=" << row_text(table, send<NSInteger>(table, "selectedRow")) << std::endl;
    if (const long ms = hold_ms(); ms > 0) {        // screenshots only: keep handling events until the deadline
        const id until = send(cls("NSDate"), "dateWithTimeIntervalSinceNow:", ms / 1000.0);
        while (send<double>(until, "timeIntervalSinceNow") > 0)
            if (const id ev = send(app, "nextEventMatchingMask:untilDate:inMode:dequeue:", ~0ULL, until, mode, BOOL(YES)))
                send<void>(app, "sendEvent:", ev);
    }

    send<void>(win, "close");
    send<void>(pool, "drain");
}

#else
// ================================================================== no list control in Xlib
int main()
{
    std::cerr << "ui-list: Xlib has no list control; not supported on this platform\n";
    return 1;
}
#endif
