/*
 * Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a window,
 * one pixel read back from the window's image object, the result saved as PPM.
 *
 * Third-party variant: libvips 8.19.0 (LGPL-2.1+, linked dynamically; Ubuntu 24.04's 8.15.1 on
 * Linux) does every image step, each one byte-exact with the spec:
 *   - decode: vips_ppmload;
 *   - brightness +20 then contrast x1.2 as one 256-entry lookup table (vips_maplut), the table
 *     computed with the spec's integer formula;
 *   - the 5x5 Gaussian: vips_conv with the [1 4 6 4 1] outer-product mask, scale 256, precision
 *     INTEGER. Its scalar path computes (sum + 128) / 256 with edge-copy padding, the spec formula
 *     with clamped coordinates. Its vector (SIMD) path may differ by up to 2 (libvips docs), so it
 *     is switched off with vips_vector_set_enabled(FALSE);
 *   - the crop: vips_extract_area;
 *   - encode: vips_ppmsave with keep = NONE, which writes exactly "P6\n<w> <h>\n255\n".
 * libvips runs single-threaded here (vips_concurrency_set(1)). The display is the standard-library
 * version's code (Win32 DIB section / AppKit NSBitmapImageRep / Xlib XImage), fed from
 * vips_image_write_to_memory of the cropped image; the sums are computed from that buffer.
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <vips/vips.h>
#include <vips/vector.h>                 /* vips_vector_set_enabled: not included by vips.h */

typedef struct {
    int w, h;
    uint8_t *pix;                                   /* RGB, row-major */
} Image;

static void die(const char *msg)
{
    fprintf(stderr, "photo-edit: %s\n", msg);
    exit(1);
}

static void fail(const char *what)
{
    fprintf(stderr, "photo-edit: %s: %s\n", what, vips_error_buffer());
    exit(1);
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
    if (VIPS_INIT(argv[0]))
        fail("vips_init");
    vips_concurrency_set(1);
    vips_vector_set_enabled(FALSE);                 /* the exact scalar path of vips_conv */

    VipsImage *in, *toned, *blurred, *cropped;
    if (vips_ppmload(argv[1], &in, NULL))
        fail("ppmload");
    const int iw = vips_image_get_width(in), ih = vips_image_get_height(in);
    int x = atoi(argv[3]), y = atoi(argv[4]), w = atoi(argv[5]), h = atoi(argv[6]);
    if (x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > iw || y + h > ih)
        die("crop rectangle outside the image");

    /* brightness +20, then contrast x1.2 around 128, both clamped: (v - 128) * 1.2 + 128 = (6v - 128) / 5 */
    uint8_t table[256];
    for (int v = 0; v < 256; v++) {
        int b = v + 20 > 255 ? 255 : v + 20;
        int t = 6 * b - 128;
        table[v] = (uint8_t)(t <= 0 ? 0 : t / 5 > 255 ? 255 : t / 5);
    }
    VipsImage *lut = vips_image_new_from_memory_copy(table, sizeof table, 256, 1, 1, VIPS_FORMAT_UCHAR);
    VipsImage *mask = vips_image_new_matrixv(5, 5,
        1.0, 4.0, 6.0, 4.0, 1.0,   4.0, 16.0, 24.0, 16.0, 4.0,   6.0, 24.0, 36.0, 24.0, 6.0,
        4.0, 16.0, 24.0, 16.0, 4.0,   1.0, 4.0, 6.0, 4.0, 1.0);
    if (!lut || !mask)
        fail("lut or mask");
    vips_image_set_double(mask, "scale", 256.0);
    if (vips_maplut(in, &toned, lut, NULL) ||
        vips_conv(toned, &blurred, mask, "precision", VIPS_PRECISION_INTEGER, NULL) ||
        vips_extract_area(blurred, &cropped, x, y, w, h, NULL))
        fail("maplut, conv or extract_area");
    if (vips_ppmsave(cropped, argv[2], "keep", VIPS_FOREIGN_KEEP_NONE, NULL))
        fail("ppmsave");

    size_t size;
    Image out = { w, h, vips_image_write_to_memory(cropped, &size) };
    if (!out.pix || size != (size_t)w * h * 3)
        fail("write_to_memory");

    char title[256];
    int rgb[3];
    show(&out, title, sizeof title, rgb);

    int64_t sums[3] = { 0, 0, 0 };
    for (size_t i = 0; i < (size_t)w * (size_t)h * 3; i++)
        sums[i % 3] += out.pix[i];
    printf("window=%s\nwidth=%d\nheight=%d\nsum_r=%" PRId64 "\nsum_g=%" PRId64 "\nsum_b=%" PRId64
           "\ncenter=%d,%d:%d,%d,%d\n", title, w, h, sums[0], sums[1], sums[2], w / 2, h / 2, rgb[0], rgb[1], rgb[2]);
    fflush(stdout);
    hold_and_close();
    g_free(out.pix);
    g_object_unref(cropped);
    g_object_unref(blurred);
    g_object_unref(toned);
    g_object_unref(mask);
    g_object_unref(lut);
    g_object_unref(in);
    vips_shutdown();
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
