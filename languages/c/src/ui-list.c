/*
 * Task: ui-list - fill the platform's standard list control with every line of a file, select and
 * scroll to the middle item, wait for the paint, read the control back, and exit.
 *
 * ISO C has no GUI, so this is GUI tier 3, the operating system's windowing API (see ui-window.c):
 *   - Windows: a Win32 LISTBOX (user32). Redraw is switched off with WM_SETREDRAW, storage is
 *     reserved with LB_INITSTORAGE, then every line is added with LB_ADDSTRING (the standard bulk
 *     path). LB_SETCURSEL selects the middle item and scrolls it into view. Everything is read
 *     back from the control: LB_GETCOUNT, LB_GETTEXT, LB_GETCURSEL. The file is converted to
 *     UTF-16 once with MultiByteToWideChar and split in place.
 *   - macOS: an AppKit NSTableView in an NSScrollView, driven through the Objective-C runtime's C
 *     API. A data source is the standard way to feed a long NSTableView, so a small class is built
 *     at run time (objc_allocateClassPair + class_addMethod) that answers numberOfRowsInTableView:
 *     and tableView:objectValueForTableColumn:row: from the C array of lines. The texts are read
 *     back through the table: -numberOfRows, -selectedRow and -preparedCellAtColumn:row:.
 *   - Linux: not supported. Xlib has no list control (or any widget); a list box would need Xt
 *     with Athena/Motif, which are separate libraries, or a hand-written widget, which the task
 *     forbids.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Reads a whole file into a malloc'd, NUL-terminated buffer. */
static char *read_file(const char *path, size_t *size_out)
{
    FILE *f = fopen(path, "rb");
    if (!f) {
        perror(path);
        exit(1);
    }
    size_t cap = 1 << 20, size = 0;
    char *buf = malloc(cap);
    for (;;) {
        if (!buf) {
            fprintf(stderr, "out of memory\n");
            exit(1);
        }
        size += fread(buf + size, 1, cap - size - 1, f);
        if (size < cap - 1)
            break;
        cap *= 2;
        buf = realloc(buf, cap);
    }
    fclose(f);
    buf[size] = '\0';
    *size_out = size;
    return buf;
}

#if defined(_WIN32)
/* ================================================================== Win32 */
#  define WIN32_LEAN_AND_MEAN
#  include <windows.h>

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
    if (msg == WM_DESTROY) {
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

/* Prints key=<text of list item i>, converted from UTF-16 to UTF-8. */
static void print_item(const char *key, HWND list, LRESULT i)
{
    LRESULT len = SendMessageW(list, LB_GETTEXTLEN, (WPARAM)i, 0);
    if (len == LB_ERR) {
        printf("%s=\n", key);
        return;
    }
    wchar_t *wide = malloc(((size_t)len + 1) * sizeof(wchar_t));
    char *utf8 = malloc((size_t)len * 3 + 1);
    if (!wide || !utf8) {
        fprintf(stderr, "out of memory\n");
        exit(1);
    }
    SendMessageW(list, LB_GETTEXT, (WPARAM)i, (LPARAM)wide);
    WideCharToMultiByte(CP_UTF8, 0, wide, -1, utf8, (int)len * 3 + 1, NULL, NULL);
    printf("%s=%s\n", key, utf8);
    free(wide);
    free(utf8);
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: ui-list list.txt\n");
        return 1;
    }
    size_t size;
    char *text = read_file(argv[1], &size);
    int wlen = MultiByteToWideChar(CP_UTF8, 0, text, (int)size + 1, NULL, 0);
    wchar_t *wide = malloc((size_t)wlen * sizeof(wchar_t));
    if (!wide) {
        fprintf(stderr, "out of memory\n");
        return 1;
    }
    MultiByteToWideChar(CP_UTF8, 0, text, (int)size + 1, wide, wlen);
    free(text);

    /* split into lines in place: '\n' (and a '\r' before it) become terminators */
    size_t nlines = 0, cap = 1024;
    wchar_t **lines = malloc(cap * sizeof *lines);
    for (wchar_t *p = wide; lines && *p;) {
        wchar_t *start = p;
        while (*p && *p != L'\n')
            p++;
        wchar_t *end = p;
        if (*p)
            *p++ = 0;
        if (end > start && end[-1] == L'\r')
            end[-1] = 0;
        if (nlines == cap)
            lines = realloc(lines, (cap *= 2) * sizeof *lines);
        if (lines)
            lines[nlines++] = start;
    }
    if (!lines) {
        fprintf(stderr, "out of memory\n");
        return 1;
    }

    HINSTANCE inst = GetModuleHandleW(NULL);
    WNDCLASSW wc = { 0 };
    wc.lpfnWndProc = window_proc;
    wc.hInstance = inst;
    wc.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    wc.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1);
    wc.lpszClassName = L"BenchListWindow";
    RegisterClassW(&wc);
    RECT r = { 0, 0, 480, 640 };
    AdjustWindowRect(&r, WS_OVERLAPPEDWINDOW, FALSE);
    HWND win = CreateWindowExW(0, L"BenchListWindow", L"Bench List", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT,
                               CW_USEDEFAULT, r.right - r.left, r.bottom - r.top, NULL, NULL, inst, NULL);
    HWND list = CreateWindowExW(WS_EX_CLIENTEDGE, L"LISTBOX", NULL,
                                WS_CHILD | WS_VISIBLE | WS_VSCROLL | LBS_NOINTEGRALHEIGHT | LBS_NOTIFY,
                                0, 0, 480, 640, win, (HMENU)(INT_PTR)1, inst, NULL);
    if (!win || !list) {
        fprintf(stderr, "CreateWindow failed\n");
        return 1;
    }
    SendMessageW(list, WM_SETFONT, (WPARAM)GetStockObject(DEFAULT_GUI_FONT), FALSE);

    SendMessageW(list, WM_SETREDRAW, FALSE, 0);
    SendMessageW(list, LB_INITSTORAGE, (WPARAM)nlines, (LPARAM)((size_t)wlen * sizeof(wchar_t)));
    for (size_t i = 0; i < nlines; i++) {
        LRESULT res = SendMessageW(list, LB_ADDSTRING, 0, (LPARAM)lines[i]);
        if (res == LB_ERR || res == LB_ERRSPACE) {
            fprintf(stderr, "LB_ADDSTRING failed at item %zu\n", i);
            return 1;
        }
    }
    SendMessageW(list, WM_SETREDRAW, TRUE, 0);
    SendMessageW(list, LB_SETCURSEL, (WPARAM)(nlines / 2), 0);   /* selects and scrolls into view */

    ShowWindow(win, SW_SHOWNORMAL);
    UpdateWindow(win);
    UpdateWindow(list);                          /* WM_PAINT of the list box, synchronously */
    MSG m;
    while (PeekMessageW(&m, NULL, 0, 0, PM_REMOVE)) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }

    LRESULT count = SendMessageW(list, LB_GETCOUNT, 0, 0);
    printf("items=%ld\n", (long)count);
    print_item("first", list, 0);
    print_item("last", list, count - 1);
    print_item("selected", list, SendMessageW(list, LB_GETCURSEL, 0, 0));
    fflush(stdout);

    hold_for_screenshot();
    DestroyWindow(win);
    while (GetMessageW(&m, NULL, 0, 0) > 0)
        DispatchMessageW(&m);
    UnregisterClassW(L"BenchListWindow", inst);
    free(lines);
    free(wide);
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
static const char *utf8(id nsstr) { return nsstr ? SEND(const char *)(nsstr, sel("UTF8String")) : ""; }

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

static char **lines;
static long nlines;

/* The data source methods, added to a class created at run time. */
static long rows_in_table(id self, SEL cmd, id table)
{
    (void)self, (void)cmd, (void)table;
    return nlines;
}

static id value_for_row(id self, SEL cmd, id table, id column, long row)
{
    (void)self, (void)cmd, (void)table, (void)column;
    return row >= 0 && row < nlines ? nsstring(lines[row]) : nil;
}

/* Text of a row as the table shows it: the cell it prepares for drawing that row. */
static const char *row_text(id table, long row)
{
    id cell = SEND(id, long, long)(table, sel("preparedCellAtColumn:row:"), 0, row);
    return utf8(msg(cell, "stringValue"));
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: ui-list list.txt\n");
        return 1;
    }
    size_t size;
    char *text = read_file(argv[1], &size);
    size_t cap = 1024;
    lines = malloc(cap * sizeof *lines);
    for (char *p = text; lines && *p;) {           /* split into lines in place */
        char *start = p;
        while (*p && *p != '\n')
            p++;
        char *end = p;
        if (*p)
            *p++ = 0;
        if (end > start && end[-1] == '\r')
            end[-1] = 0;
        if ((size_t)nlines == cap)
            lines = realloc(lines, (cap *= 2) * sizeof *lines);
        if (lines)
            lines[nlines++] = start;
    }
    if (!lines) {
        fprintf(stderr, "out of memory\n");
        return 1;
    }

    id pool = msg(msg(cls("NSAutoreleasePool"), "alloc"), "init");
    id app = msg(cls("NSApplication"), "sharedApplication");
    SEND(signed char, long)(app, sel("setActivationPolicy:"), 0);
    msg(app, "finishLaunching");

    Class source_class = objc_allocateClassPair((Class)objc_getClass("NSObject"), "BenchListSource", 0);
    class_addMethod(source_class, sel("numberOfRowsInTableView:"), (IMP)rows_in_table, "q@:@");
    class_addMethod(source_class, sel("tableView:objectValueForTableColumn:row:"), (IMP)value_for_row, "@@:@@q");
    Protocol *proto = objc_getProtocol("NSTableViewDataSource");
    if (proto)
        class_addProtocol(source_class, proto);
    objc_registerClassPair(source_class);
    id source = msg(msg((id)source_class, "alloc"), "init");

    Rect frame = { 0, 0, 480, 640 };
    id win = SEND(id, Rect, unsigned long, unsigned long, signed char)(
        msg(cls("NSWindow"), "alloc"), sel("initWithContentRect:styleMask:backing:defer:"), frame, 1 | 2 | 4, 2, 0);
    msg_id(win, "setTitle:", nsstring("Bench List"));

    id table = SEND(id, Rect)(msg(cls("NSTableView"), "alloc"), sel("initWithFrame:"), frame);
    id column = msg_id(msg(cls("NSTableColumn"), "alloc"), "initWithIdentifier:", nsstring("line"));
    SEND(void, double)(column, sel("setWidth:"), 460);
    msg_id(table, "addTableColumn:", column);
    msg_id(table, "setHeaderView:", nil);
    msg_id(table, "setDataSource:", source);

    id scroll = SEND(id, Rect)(msg(cls("NSScrollView"), "alloc"), sel("initWithFrame:"), frame);
    SEND(void, signed char)(scroll, sel("setHasVerticalScroller:"), 1);
    msg_id(scroll, "setDocumentView:", table);
    msg_id(win, "setContentView:", scroll);

    msg(table, "reloadData");
    long mid = nlines / 2;
    id index = SEND(id, unsigned long)(cls("NSIndexSet"), sel("indexSetWithIndex:"), (unsigned long)mid);
    SEND(void, id, signed char)(table, sel("selectRowIndexes:byExtendingSelection:"), index, 0);
    SEND(void, long)(table, sel("scrollRowToVisible:"), mid);

    msg(win, "center");
    msg_id(win, "makeKeyAndOrderFront:", nil);
    SEND(void, signed char)(app, sel("activateIgnoringOtherApps:"), 1);
    msg(win, "display");
    msg(win, "displayIfNeeded");
    id past = msg(cls("NSDate"), "distantPast");
    id mode = nsstring("kCFRunLoopDefaultMode");
    for (;;) {                                     /* handle the queued events */
        id ev = SEND(id, unsigned long long, id, id, signed char)(
            app, sel("nextEventMatchingMask:untilDate:inMode:dequeue:"), ~0ULL, past, mode, 1);
        if (!ev)
            break;
        msg_id(app, "sendEvent:", ev);
    }

    long count = SEND(long)(table, sel("numberOfRows"));
    long selected = SEND(long)(table, sel("selectedRow"));
    printf("items=%ld\n", count);
    printf("first=%s\n", row_text(table, 0));
    printf("last=%s\n", row_text(table, count - 1));
    printf("selected=%s\n", row_text(table, selected));
    fflush(stdout);

    hold_for_screenshot(app);
    msg(win, "close");
    msg(pool, "drain");
    free(lines);
    free(text);
    return 0;
}

#else
/* ================================================================== no list control in Xlib */
int main(void)
{
    fprintf(stderr, "ui-list: Xlib has no list control; not supported on this platform\n");
    return 1;
}
#endif
