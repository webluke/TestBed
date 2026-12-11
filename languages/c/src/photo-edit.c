/*
 * Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a window,
 * one pixel read back from the window's image object, the result saved as PPM.
 *
 * Image maths: plain integer C over byte arrays, each step over the whole image: brightness and
 * contrast in one pass (contrast is applied to the brightened value, as the spec orders), then the
 * blur as two separable passes - a horizontal [1 4 6 4 1] sum into an int32 buffer (at most 4080),
 * then the vertical sum (at most 65280) rounded once with (s + 128) / 256 - with edge coordinates
 * clamped; then the crop rectangle is copied out.
 *
 * Display: ISO C has no GUI, so this is GUI tier 3, the operating system's own API, as in ui-window:
 *   - Windows: Win32. The cropped image is copied into a 32-bit top-down DIB section
 *     (CreateDIBSection) that the window procedure BitBlts to the window in WM_PAINT; the centre
 *     pixel is read back from the DIB section's bits.
 *   - macOS: AppKit through the Objective-C runtime's C API: an NSBitmapImageRep (RGB, 8 bits per
 *     sample) inside an NSImage shown by an NSImageView; the pixel is read back with
 *     -[NSBitmapImageRep getPixel:atX:y:]. Linked with -framework AppKit -lobjc.
 *   - Linux/X11: Xlib. The image is an XImage in the default visual's 32-bit pixel format, drawn
 *     with XPutImage on Expose; the pixel is read back with XGetPixel from that XImage and split
 *     with the visual's colour masks. Linked with -lX11.
 * Each waits until the window has been painted before reading back. If BENCH_HOLD_MS is set, the
 * window then stays up that long with its event loop running (for screenshots only).
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void die(const char *msg)
{
    fprintf(stderr, "photo-edit: %s\n", msg);
    exit(1);
}

/* ------------------------------------------------------------------ image maths */

typedef struct {
    int w, h;
    uint8_t *pix;                 /* RGB, row-major */
} Image;

static int skip_ws(const uint8_t *p, size_t n, size_t *i)
{
    while (*i < n && (p[*i] == ' ' || p[*i] == '\t' || p[*i] == '\n' || p[*i] == '\r'))
        (*i)++;
    return *i < n;
}

static long read_number(const uint8_t *p, size_t n, size_t *i)
{
    if (!skip_ws(p, n, i) || p[*i] < '0' || p[*i] > '9')
        die("bad PPM header");
    long v = 0;
    while (*i < n && p[*i] >= '0' && p[*i] <= '9')
        v = v * 10 + (p[(*i)++] - '0');
    return v;
}

/* Reads a binary P6 file: magic, width, height, maxval, one whitespace byte, RGB bytes. */
static Image read_ppm(const char *path)
{
    FILE *f = fopen(path, "rb");
    if (!f)
        die("cannot open the input");
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *data = malloc((size_t)size);
    if (!data || fread(data, 1, (size_t)size, f) != (size_t)size)
        die("cannot read the input");
    fclose(f);
    if (size < 2 || data[0] != 'P' || data[1] != '6')
        die("not a P6 file");
    size_t i = 2;
    Image img;
    img.w = (int)read_number(data, (size_t)size, &i);
    img.h = (int)read_number(data, (size_t)size, &i);
    if (read_number(data, (size_t)size, &i) != 255)
        die("maxval must be 255");
    i++;                                            /* the single whitespace byte */
    size_t bytes = (size_t)img.w * (size_t)img.h * 3;
    if ((size_t)size - i < bytes)
        die("truncated pixel data");
    img.pix = malloc(bytes);
    if (!img.pix)
        die("out of memory");
    memcpy(img.pix, data + i, bytes);
    free(data);
    return img;
}

static int clampi(int v, int lo, int hi) { return v < lo ? lo : v > hi ? hi : v; }

/* Brightness +20, then contrast x1.2 around 128, both clamped, on every channel value. */
static void adjust(Image *img)
{
    size_t n = (size_t)img->w * (size_t)img->h * 3;
    for (size_t i = 0; i < n; i++) {
        int v = img->pix[i] + 20;
        if (v > 255)
            v = 255;
        int t = 6 * v - 128;
        img->pix[i] = (uint8_t)(t <= 0 ? 0 : (t / 5 > 255 ? 255 : t / 5));
    }
}

/* 5x5 Gaussian blur (outer product of 1 4 6 4 1, sum 256), edges clamped, rounded once. */
static void blur(Image *img)
{
    static const int k[5] = { 1, 4, 6, 4, 1 };
    int w = img->w, h = img->h;
    int32_t *tmp = malloc((size_t)w * (size_t)h * 3 * sizeof(int32_t));
    if (!tmp)
        die("out of memory");
    for (int y = 0; y < h; y++) {                     /* horizontal pass into tmp */
        const uint8_t *row = img->pix + (size_t)y * w * 3;
        int32_t *out = tmp + (size_t)y * w * 3;
        for (int x = 0; x < w; x++) {
            for (int c = 0; c < 3; c++) {
                int32_t s = 0;
                for (int d = -2; d <= 2; d++)
                    s += k[d + 2] * row[clampi(x + d, 0, w - 1) * 3 + c];
                out[x * 3 + c] = s;
            }
        }
    }
    for (int y = 0; y < h; y++) {                     /* vertical pass, rounded at the end */
        const int32_t *rows[5];
        for (int d = -2; d <= 2; d++)
            rows[d + 2] = tmp + (size_t)clampi(y + d, 0, h - 1) * w * 3;
        uint8_t *out = img->pix + (size_t)y * w * 3;
        for (int i = 0; i < w * 3; i++) {
            int32_t s = rows[0][i] + 4 * rows[1][i] + 6 * rows[2][i] + 4 * rows[3][i] + rows[4][i];
            out[i] = (uint8_t)((s + 128) / 256);
        }
    }
    free(tmp);
}

static Image crop(const Image *img, int x, int y, int w, int h)
{
    Image out = { w, h, malloc((size_t)w * (size_t)h * 3) };
    if (!out.pix)
        die("out of memory");
    for (int r = 0; r < h; r++)
        memcpy(out.pix + (size_t)r * w * 3, img->pix + ((size_t)(y + r) * img->w + x) * 3, (size_t)w * 3);
    return out;
}

static void write_ppm(const char *path, const Image *img)
{
    FILE *f = fopen(path, "wb");
    size_t n = (size_t)img->w * (size_t)img->h * 3;
    if (!f || fprintf(f, "P6\n%d %d\n255\n", img->w, img->h) < 0 || fwrite(img->pix, 1, n, f) != n || fclose(f) != 0)
        die("cannot write the output");
}

/* The milliseconds to keep the window up for screenshots (BENCH_HOLD_MS), 0 if unset. */
static long hold_ms(void)
{
    const char *s = getenv("BENCH_HOLD_MS");
    return s && *s ? strtol(s, NULL, 10) : 0;
}

/* Shows img in a window titled "Photo", waits for the first paint, reads the title and the
 * pixel at (w/2, h/2) back from the toolkit's image object. Defined per OS below. */
static void show(const Image *img, char *title, size_t title_size, int rgb[3]);

/* Holds the window for BENCH_HOLD_MS (screenshots only), then closes it. Defined per OS below. */
static void hold_and_close(void);

/* ------------------------------------------------------------------ main */

int main(int argc, char **argv)
{
    if (argc < 7) {
        fprintf(stderr, "usage: photo-edit input.ppm output.ppm x y w h\n");
        return 2;
    }
    Image img = read_ppm(argv[1]);
    int x = atoi(argv[3]), y = atoi(argv[4]), w = atoi(argv[5]), h = atoi(argv[6]);
    if (x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > img.w || y + h > img.h)
        die("crop rectangle outside the image");
    adjust(&img);
    blur(&img);
    Image out = crop(&img, x, y, w, h);

    char title[256];
    int rgb[3];
    show(&out, title, sizeof title, rgb);

    write_ppm(argv[2], &out);
    int64_t sums[3] = { 0, 0, 0 };
    for (size_t i = 0; i < (size_t)w * (size_t)h * 3; i++)
        sums[i % 3] += out.pix[i];
    printf("window=%s\nwidth=%d\nheight=%d\nsum_r=%" PRId64 "\nsum_g=%" PRId64 "\nsum_b=%" PRId64
           "\ncenter=%d,%d:%d,%d,%d\n", title, w, h, sums[0], sums[1], sums[2], w / 2, h / 2, rgb[0], rgb[1], rgb[2]);
    fflush(stdout);
    hold_and_close();
    free(img.pix);
    free(out.pix);
    return 0;
}

#if defined(_WIN32)
/* ================================================================== Win32 */
#  define WIN32_LEAN_AND_MEAN
#  include <windows.h>

static HDC dib_dc;                /* memory DC with the DIB section selected */
static int dib_w, dib_h, painted;
static HWND win;
static HBITMAP dib;
static HGDIOBJ old_bitmap;

static LRESULT CALLBACK window_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_PAINT) {
        PAINTSTRUCT ps;
        HDC hdc = BeginPaint(hwnd, &ps);
        BitBlt(hdc, 0, 0, dib_w, dib_h, dib_dc, 0, 0, SRCCOPY);
        EndPaint(hwnd, &ps);
        painted = 1;
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static void pump_messages(void)
{
    MSG m;
    while (PeekMessageW(&m, NULL, 0, 0, PM_REMOVE)) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
}

/* For screenshots only: keep the window up for BENCH_HOLD_MS with the message loop running. */
static void hold_for_screenshot(void)
{
    long ms = hold_ms();
    if (ms <= 0)
        return;
    /* A thread timer: WM_TIMER with hwnd NULL and its id in wParam (other components may run
       thread timers of their own on this thread, so the id has to match). */
    UINT_PTR timer = SetTimer(NULL, 0, (UINT)ms, NULL);
    MSG m;
    while (GetMessageW(&m, NULL, 0, 0) > 0 && !(m.message == WM_TIMER && m.hwnd == NULL && m.wParam == timer)) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
}

static void show(const Image *img, char *title, size_t title_size, int rgb[3])
{
    HINSTANCE inst = GetModuleHandleW(NULL);
    WNDCLASSW wc = { 0 };
    wc.lpfnWndProc = window_proc;
    wc.hInstance = inst;
    wc.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    wc.lpszClassName = L"BenchPhoto";
    if (!RegisterClassW(&wc))
        die("RegisterClass failed");

    /* 32-bit top-down DIB section holding the cropped image as BGRX. */
    BITMAPINFO bi = { 0 };
    bi.bmiHeader.biSize = sizeof bi.bmiHeader;
    bi.bmiHeader.biWidth = img->w;
    bi.bmiHeader.biHeight = -img->h;                /* negative: top-down rows */
    bi.bmiHeader.biPlanes = 1;
    bi.bmiHeader.biBitCount = 32;
    bi.bmiHeader.biCompression = BI_RGB;
    uint8_t *bits = NULL;
    dib = CreateDIBSection(NULL, &bi, DIB_RGB_COLORS, (void **)&bits, NULL, 0);
    if (!dib || !bits)
        die("CreateDIBSection failed");
    for (size_t i = 0; i < (size_t)img->w * (size_t)img->h; i++) {
        bits[4 * i + 0] = img->pix[3 * i + 2];
        bits[4 * i + 1] = img->pix[3 * i + 1];
        bits[4 * i + 2] = img->pix[3 * i + 0];
        bits[4 * i + 3] = 0;
    }
    dib_dc = CreateCompatibleDC(NULL);
    old_bitmap = SelectObject(dib_dc, dib);
    dib_w = img->w;
    dib_h = img->h;

    RECT r = { 0, 0, img->w, img->h };              /* inner size -> outer size */
    DWORD style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX;
    AdjustWindowRect(&r, style, FALSE);
    win = CreateWindowExW(0, L"BenchPhoto", L"Photo", style, CW_USEDEFAULT, CW_USEDEFAULT,
                               r.right - r.left, r.bottom - r.top, NULL, NULL, inst, NULL);
    if (!win)
        die("CreateWindow failed");
    ShowWindow(win, SW_SHOWNORMAL);
    UpdateWindow(win);                              /* WM_PAINT, synchronously */
    pump_messages();
    if (!painted)
        die("the window was not painted");

    wchar_t wide[256];
    GetWindowTextW(win, wide, 256);
    WideCharToMultiByte(CP_UTF8, 0, wide, -1, title, (int)title_size, NULL, NULL);
    GdiFlush();                                     /* GDI is done with the bits */
    const uint8_t *px = bits + ((size_t)(img->h / 2) * img->w + img->w / 2) * 4;
    rgb[0] = px[2];
    rgb[1] = px[1];
    rgb[2] = px[0];
}

static void hold_and_close(void)
{
    hold_for_screenshot();
    DestroyWindow(win);
    pump_messages();
    SelectObject(dib_dc, old_bitmap);
    DeleteObject(dib);
    DeleteDC(dib_dc);
    UnregisterClassW(L"BenchPhoto", GetModuleHandleW(NULL));
}

#elif defined(__APPLE__)
/* ================================================================== AppKit via the objc runtime */
#  include <objc/message.h>
#  include <objc/runtime.h>

typedef struct { double x, y, width, height; } Rect;   /* = NSRect (CGFloat is double on 64-bit) */
typedef struct { double width, height; } Size;          /* = NSSize */

/* objc_msgSend must be cast to each method's exact signature (required on arm64). */
#define SEND(ret, ...) ((ret (*)(id, SEL, ##__VA_ARGS__))objc_msgSend)

static id cls(const char *name) { return (id)objc_getClass(name); }
static SEL sel(const char *name) { return sel_registerName(name); }
static id msg(id obj, const char *name) { return SEND(id)(obj, sel(name)); }
static id msg_id(id obj, const char *name, id arg) { return SEND(id, id)(obj, sel(name), arg); }
static id nsstring(const char *utf8) { return SEND(id, const char *)(cls("NSString"), sel("stringWithUTF8String:"), utf8); }
static const char *utf8(id nsstr) { return nsstr ? SEND(const char *)(nsstr, sel("UTF8String")) : ""; }

/* Handles queued events; waits for new ones until `until` (an NSDate) when it is given. */
static void run_events(id app, id until)
{
    id mode = nsstring("kCFRunLoopDefaultMode");             /* = NSDefaultRunLoopMode */
    id past = msg(cls("NSDate"), "distantPast");
    for (;;) {
        id ev = SEND(id, unsigned long long, id, id, signed char)(
            app, sel("nextEventMatchingMask:untilDate:inMode:dequeue:"), ~0ULL, until ? until : past, mode, 1);
        if (ev)
            msg_id(app, "sendEvent:", ev);
        else if (!until || SEND(double)(until, sel("timeIntervalSinceNow")) <= 0)
            break;
    }
}

static id pool, app, win;

static void show(const Image *img, char *title, size_t title_size, int rgb[3])
{
    pool = msg(msg(cls("NSAutoreleasePool"), "alloc"), "init");
    app = msg(cls("NSApplication"), "sharedApplication");
    SEND(signed char, long)(app, sel("setActivationPolicy:"), 0);   /* NSApplicationActivationPolicyRegular */
    msg(app, "finishLaunching");

    /* The bitmap: RGB, 8 bits per sample, no alpha, meshed; AppKit allocates the pixel buffer. */
    id rep = SEND(id, unsigned char **, long, long, long, long, signed char, signed char, id, long, long)(
        msg(cls("NSBitmapImageRep"), "alloc"),
        sel("initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:"
            "colorSpaceName:bytesPerRow:bitsPerPixel:"),
        NULL, img->w, img->h, 8, 3, 0, 0, nsstring("NSDeviceRGBColorSpace"), (long)img->w * 3, 24);
    if (!rep)
        die("NSBitmapImageRep failed");
    unsigned char *data = SEND(unsigned char *)(rep, sel("bitmapData"));
    long bpr = SEND(long)(rep, sel("bytesPerRow"));
    for (int y = 0; y < img->h; y++)
        memcpy(data + (size_t)y * (size_t)bpr, img->pix + (size_t)y * img->w * 3, (size_t)img->w * 3);
    id image = SEND(id, Size)(msg(cls("NSImage"), "alloc"), sel("initWithSize:"), (Size){ img->w, img->h });
    msg_id(image, "addRepresentation:", rep);

    Rect frame = { 0, 0, img->w, img->h };
    win = SEND(id, Rect, unsigned long, unsigned long, signed char)(
        msg(cls("NSWindow"), "alloc"), sel("initWithContentRect:styleMask:backing:defer:"), frame, 1 | 2 | 4, 2, 0);
    msg_id(win, "setTitle:", nsstring("Photo"));
    id view = SEND(id, Rect)(msg(cls("NSImageView"), "alloc"), sel("initWithFrame:"), frame);
    SEND(void, unsigned long)(view, sel("setImageScaling:"), 2);   /* NSImageScaleNone: 1:1 */
    msg_id(view, "setImage:", image);
    msg_id(win, "setContentView:", view);

    msg(win, "center");
    msg_id(win, "makeKeyAndOrderFront:", nil);
    SEND(void, signed char)(app, sel("activateIgnoringOtherApps:"), 1);
    msg(win, "display");                            /* draws the view tree now */
    msg(win, "displayIfNeeded");
    run_events(app, nil);

    snprintf(title, title_size, "%s", utf8(msg(win, "title")));
    unsigned long px[4] = { 0, 0, 0, 0 };
    SEND(void, unsigned long *, long, long)(rep, sel("getPixel:atX:y:"), px, img->w / 2, img->h / 2);
    rgb[0] = (int)px[0];
    rgb[1] = (int)px[1];
    rgb[2] = (int)px[2];
}

static void hold_and_close(void)
{
    long ms = hold_ms();
    if (ms > 0)                                     /* for screenshots only */
        run_events(app, SEND(id, double)(cls("NSDate"), sel("dateWithTimeIntervalSinceNow:"), ms / 1000.0));
    msg(win, "close");
    msg(pool, "drain");
}

#else
/* ================================================================== Xlib */
#  include <X11/Xlib.h>
#  include <X11/Xutil.h>
#  include <sys/select.h>
#  include <sys/time.h>

static int mask_shift(unsigned long mask)
{
    int s = 0;
    while (mask && !(mask & 1)) {
        mask >>= 1;
        s++;
    }
    return s;
}

static Display *dpy;
static Window win;
static GC gc;
static XImage *xi;

static void show(const Image *img, char *title, size_t title_size, int rgb[3])
{
    dpy = XOpenDisplay(NULL);
    if (!dpy)
        die("cannot open the X display");
    int screen = DefaultScreen(dpy);
    Visual *visual = DefaultVisual(dpy, screen);
    if (DefaultDepth(dpy, screen) < 24 || visual->class != TrueColor)
        die("needs a 24-bit TrueColor visual");
    int rs = mask_shift(visual->red_mask), gs = mask_shift(visual->green_mask), bs = mask_shift(visual->blue_mask);

    /* The XImage: 32 bits per pixel in the visual's channel layout; XDestroyImage frees data. */
    char *data = malloc((size_t)img->w * (size_t)img->h * 4);
    if (!data)
        die("out of memory");
    xi = XCreateImage(dpy, visual, (unsigned)DefaultDepth(dpy, screen), ZPixmap, 0, data,
                              (unsigned)img->w, (unsigned)img->h, 32, 0);
    if (!xi)
        die("XCreateImage failed");
    for (int y = 0; y < img->h; y++)
        for (int x = 0; x < img->w; x++) {
            const uint8_t *p = img->pix + ((size_t)y * img->w + x) * 3;
            XPutPixel(xi, x, y, (unsigned long)p[0] << rs | (unsigned long)p[1] << gs | (unsigned long)p[2] << bs);
        }

    win = XCreateSimpleWindow(dpy, RootWindow(dpy, screen), 0, 0, (unsigned)img->w, (unsigned)img->h, 0,
                                     BlackPixel(dpy, screen), WhitePixel(dpy, screen));
    XStoreName(dpy, win, "Photo");
    XSelectInput(dpy, win, ExposureMask);
    gc = XCreateGC(dpy, win, 0, NULL);
    XMapWindow(dpy, win);

    for (int exposed = 0; !exposed;) {              /* until the first complete Expose */
        XEvent ev;
        XNextEvent(dpy, &ev);
        if (ev.type == Expose && ev.xexpose.count == 0) {
            XPutImage(dpy, win, gc, xi, 0, 0, 0, 0, (unsigned)img->w, (unsigned)img->h);
            exposed = 1;
        }
    }
    XSync(dpy, False);                              /* the drawing has been processed */

    char *name = NULL;
    XFetchName(dpy, win, &name);
    snprintf(title, title_size, "%s", name ? name : "");
    if (name)
        XFree(name);
    unsigned long px = XGetPixel(xi, img->w / 2, img->h / 2);
    rgb[0] = (int)((px & visual->red_mask) >> rs);
    rgb[1] = (int)((px & visual->green_mask) >> gs);
    rgb[2] = (int)((px & visual->blue_mask) >> bs);
}

static void hold_and_close(void)
{
    long ms = hold_ms();
    if (ms > 0) {                                   /* for screenshots only: keep repainting */
        struct timeval end, now;
        gettimeofday(&end, NULL);
        end.tv_sec += ms / 1000;
        end.tv_usec += (ms % 1000) * 1000;
        for (;;) {
            while (XPending(dpy)) {
                XEvent ev;
                XNextEvent(dpy, &ev);
                if (ev.type == Expose && ev.xexpose.count == 0)
                    XPutImage(dpy, win, gc, xi, 0, 0, 0, 0, (unsigned)xi->width, (unsigned)xi->height);
            }
            gettimeofday(&now, NULL);
            long left = (end.tv_sec - now.tv_sec) * 1000000L + (end.tv_usec - now.tv_usec);
            if (left <= 0)
                break;
            struct timeval tv = { left / 1000000L, left % 1000000L };
            fd_set fds;
            FD_ZERO(&fds);
            FD_SET(ConnectionNumber(dpy), &fds);
            select(ConnectionNumber(dpy) + 1, &fds, NULL, NULL, &tv);
        }
    }
    XFreeGC(dpy, gc);
    XDestroyWindow(dpy, win);
    XDestroyImage(xi);
    XCloseDisplay(dpy);
}
#endif
