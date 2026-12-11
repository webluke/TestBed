// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a window,
// one pixel read back from the window's image object, the result saved as PPM.
//
// Third-party variant: OpenCV 5.1.0 (Apache-2.0; core, imgproc and imgcodecs, built from source
// with its parallel back-ends off, so it runs on one thread). The steps OpenCV does with
// byte-exact results: cv::imread (PxM codec, BGR order), brightness and contrast as one cv::LUT
// table, the Gaussian's [1 4 6 4 1] x [1 4 6 4 1] sums with cv::sepFilter2D into CV_32F with
// BORDER_REPLICATE (clamped coordinates; the sums are integers up to 65280, exact in float), the
// crop as a ROI, and cv::imwrite ("P6\n<w> <h>\n255\n"). The final rounding (s + 128) >> 8 is
// done by hand, and cv::cvtColor(COLOR_BGR2RGB), a pure channel swap, feeds the window.
//
// Display: the C++ standard library has no GUI, so this is GUI tier 3, the operating system's own
// API, as in ui-window.cpp. A PhotoWindow class per OS shows the image, reads back its title and one
// pixel, and closes in its destructor:
//   - Windows: Win32. The cropped image is copied into a 32-bit top-down DIB section that the window
//     procedure BitBlts in WM_PAINT; the centre pixel is read back from the DIB section's bits.
//   - macOS: AppKit through the Objective-C runtime's C API (the send<R>(obj, "selector:", ...)
//     helper of ui-window.cpp): an NSBitmapImageRep (RGB, 8 bits per sample) in an NSImage shown by
//     an NSImageView; the pixel is read back with -[NSBitmapImageRep getPixel:atX:y:].
//   - Linux/X11: Xlib. An XImage in the default visual's 32-bit pixel format, drawn with XPutImage
//     on Expose; the pixel is read back with XGetPixel and split with the visual's colour masks.
// Each waits until the window has been painted before reading back.
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// output is printed, with the toolkit's event loop running, then closes as usual.
#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <string>
#include <vector>

#include <opencv2/core.hpp>
#include <opencv2/imgcodecs.hpp>
#include <opencv2/imgproc.hpp>

namespace {

// ------------------------------------------------------------------ the image the window shows

struct Image {
    int w = 0, h = 0;
    std::vector<std::uint8_t> pix;                  // RGB, row-major
};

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
#define UNICODE
#include <windows.h>

namespace {

class PhotoWindow {
public:
    // Shows img in a window titled "Photo" and waits for its first paint.
    explicit PhotoWindow(const Image& img) : w_(img.w), h_(img.h)
    {
        const HINSTANCE inst = GetModuleHandleW(nullptr);
        WNDCLASSW wc{};
        wc.lpfnWndProc = proc;
        wc.hInstance = inst;
        wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
        wc.lpszClassName = L"BenchPhoto";
        if (!RegisterClassW(&wc)) throw std::runtime_error("RegisterClass failed");

        BITMAPINFO bi{};                            // 32-bit top-down DIB section, BGRX
        bi.bmiHeader.biSize = sizeof bi.bmiHeader;
        bi.bmiHeader.biWidth = img.w;
        bi.bmiHeader.biHeight = -img.h;             // negative: top-down rows
        bi.bmiHeader.biPlanes = 1;
        bi.bmiHeader.biBitCount = 32;
        bi.bmiHeader.biCompression = BI_RGB;
        void* bits = nullptr;
        dib_ = CreateDIBSection(nullptr, &bi, DIB_RGB_COLORS, &bits, nullptr, 0);
        if (!dib_ || !bits) throw std::runtime_error("CreateDIBSection failed");
        bits_ = static_cast<std::uint8_t*>(bits);
        for (std::size_t i = 0; i < std::size_t(img.w) * std::size_t(img.h); ++i) {
            bits_[4 * i + 0] = img.pix[3 * i + 2];
            bits_[4 * i + 1] = img.pix[3 * i + 1];
            bits_[4 * i + 2] = img.pix[3 * i + 0];
            bits_[4 * i + 3] = 0;
        }
        dc_ = CreateCompatibleDC(nullptr);
        old_ = SelectObject(dc_, dib_);

        RECT r{0, 0, img.w, img.h};                 // inner size -> outer size
        const DWORD style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX;
        AdjustWindowRect(&r, style, FALSE);
        hwnd_ = CreateWindowExW(0, L"BenchPhoto", L"Photo", style, CW_USEDEFAULT, CW_USEDEFAULT, r.right - r.left,
                                r.bottom - r.top, nullptr, nullptr, inst, this);
        if (!hwnd_) throw std::runtime_error("CreateWindow failed");
        ShowWindow(hwnd_, SW_SHOWNORMAL);
        UpdateWindow(hwnd_);                        // WM_PAINT, synchronously
        pump();
        if (!painted_) throw std::runtime_error("the window was not painted");
    }

    ~PhotoWindow()
    {
        DestroyWindow(hwnd_);
        pump();
        SelectObject(dc_, old_);
        DeleteObject(dib_);
        DeleteDC(dc_);
        UnregisterClassW(L"BenchPhoto", GetModuleHandleW(nullptr));
    }

    PhotoWindow(const PhotoWindow&) = delete;
    PhotoWindow& operator=(const PhotoWindow&) = delete;

    std::string title() const
    {
        wchar_t wide[256];
        char utf8[1024];
        GetWindowTextW(hwnd_, wide, 256);
        WideCharToMultiByte(CP_UTF8, 0, wide, -1, utf8, sizeof utf8, nullptr, nullptr);
        return utf8;
    }

    // The pixel at (x, y) as the window shows it: read from the DIB section's bits.
    std::array<int, 3> pixel(int x, int y) const
    {
        GdiFlush();                                 // GDI is done with the bits
        const std::uint8_t* p = bits_ + (std::size_t(y) * std::size_t(w_) + std::size_t(x)) * 4;
        return {p[2], p[1], p[0]};
    }

    // For screenshots only: the message loop runs until a thread timer fires (other components may
    // own thread timers too, so its id is matched).
    void hold(long ms) const
    {
        const UINT_PTR timer = SetTimer(nullptr, 0, static_cast<UINT>(ms), nullptr);
        MSG m;
        while (GetMessageW(&m, nullptr, 0, 0) > 0 && !(m.message == WM_TIMER && m.hwnd == nullptr && m.wParam == timer)) {
            TranslateMessage(&m);
            DispatchMessageW(&m);
        }
        KillTimer(nullptr, timer);
    }

private:
    int w_, h_;
    HBITMAP dib_ = nullptr;
    std::uint8_t* bits_ = nullptr;
    HDC dc_ = nullptr;                              // memory DC with the DIB section selected
    HGDIOBJ old_ = nullptr;
    HWND hwnd_ = nullptr;
    bool painted_ = false;

    static void pump()
    {
        MSG m;
        while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE)) {
            TranslateMessage(&m);
            DispatchMessageW(&m);
        }
    }

    static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
    {
        if (msg == WM_NCCREATE)                     // remember the PhotoWindow object
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(reinterpret_cast<CREATESTRUCTW*>(lp)->lpCreateParams));
        auto* self = reinterpret_cast<PhotoWindow*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        if (msg == WM_PAINT && self) {
            PAINTSTRUCT ps;
            const HDC hdc = BeginPaint(hwnd, &ps);
            BitBlt(hdc, 0, 0, self->w_, self->h_, self->dc_, 0, 0, SRCCOPY);
            EndPaint(hwnd, &ps);
            self->painted_ = true;
            return 0;
        }
        return DefWindowProcW(hwnd, msg, wp, lp);
    }
};

}  // namespace

#elif defined(__APPLE__)
// ================================================================== AppKit via the objc runtime
#include <objc/message.h>
#include <objc/runtime.h>

namespace {

struct Rect { double x, y, width, height; };        // = NSRect (CGFloat is double on 64-bit)
struct Size { double width, height; };              // = NSSize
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

class PhotoWindow {
public:
    explicit PhotoWindow(const Image& img)
    {
        pool_ = send(send(cls("NSAutoreleasePool"), "alloc"), "init");
        app_ = send(cls("NSApplication"), "sharedApplication");
        send<BOOL>(app_, "setActivationPolicy:", NSInteger{0});   // NSApplicationActivationPolicyRegular
        send<void>(app_, "finishLaunching");

        // The bitmap: RGB, 8 bits per sample, no alpha, meshed; AppKit allocates the pixel buffer.
        rep_ = send(send(cls("NSBitmapImageRep"), "alloc"),
                    "initWithBitmapDataPlanes:pixelsWide:pixelsHigh:bitsPerSample:samplesPerPixel:hasAlpha:isPlanar:"
                    "colorSpaceName:bytesPerRow:bitsPerPixel:",
                    static_cast<unsigned char**>(nullptr), NSInteger{img.w}, NSInteger{img.h}, NSInteger{8}, NSInteger{3},
                    BOOL(NO), BOOL(NO), nsstring("NSDeviceRGBColorSpace"), NSInteger{img.w * 3}, NSInteger{24});
        if (!rep_) throw std::runtime_error("NSBitmapImageRep failed");
        auto* data = send<unsigned char*>(rep_, "bitmapData");
        const auto bpr = std::size_t(send<NSInteger>(rep_, "bytesPerRow"));
        for (int y = 0; y < img.h; ++y)
            std::memcpy(data + std::size_t(y) * bpr, &img.pix[std::size_t(y) * std::size_t(img.w) * 3], std::size_t(img.w) * 3);
        const id image = send(send(cls("NSImage"), "alloc"), "initWithSize:", Size{double(img.w), double(img.h)});
        send<void>(image, "addRepresentation:", rep_);

        const Rect frame{0, 0, double(img.w), double(img.h)};
        win_ = send(send(cls("NSWindow"), "alloc"), "initWithContentRect:styleMask:backing:defer:", frame,
                    NSUInteger{1 | 2 | 4}, NSUInteger{2}, BOOL(NO));
        send<void>(win_, "setTitle:", nsstring("Photo"));
        const id view = send(send(cls("NSImageView"), "alloc"), "initWithFrame:", frame);
        send<void>(view, "setImageScaling:", NSUInteger{2});      // NSImageScaleNone: 1:1
        send<void>(view, "setImage:", image);
        send<void>(win_, "setContentView:", view);

        send<void>(win_, "center");
        send<void>(win_, "makeKeyAndOrderFront:", id{nil});
        send<void>(app_, "activateIgnoringOtherApps:", BOOL(YES));
        send<void>(win_, "display");                // draws the view tree now
        send<void>(win_, "displayIfNeeded");
        run_events(send(cls("NSDate"), "distantPast"));
    }

    ~PhotoWindow()
    {
        send<void>(win_, "close");
        send<void>(pool_, "drain");
    }

    PhotoWindow(const PhotoWindow&) = delete;
    PhotoWindow& operator=(const PhotoWindow&) = delete;

    std::string title() const { return send<const char*>(send(win_, "title"), "UTF8String"); }

    std::array<int, 3> pixel(int x, int y) const
    {
        NSUInteger px[4] = {};
        send<void>(rep_, "getPixel:atX:y:", px, NSInteger{x}, NSInteger{y});
        return {int(px[0]), int(px[1]), int(px[2])};
    }

    // For screenshots only: keep handling events until the deadline.
    void hold(long ms) const { run_events(send(cls("NSDate"), "dateWithTimeIntervalSinceNow:", ms / 1000.0)); }

private:
    id pool_ = nil, app_ = nil, rep_ = nil, win_ = nil;

    // Handles events until `until` (an NSDate) has passed; with distantPast, only the queued ones.
    void run_events(id until) const
    {
        const id mode = nsstring("kCFRunLoopDefaultMode");     // = NSDefaultRunLoopMode
        for (;;) {
            if (const id ev = send(app_, "nextEventMatchingMask:untilDate:inMode:dequeue:", ~0ULL, until, mode, BOOL(YES)))
                send<void>(app_, "sendEvent:", ev);
            else if (send<double>(until, "timeIntervalSinceNow") <= 0)
                break;
        }
    }
};

}  // namespace

#else
// ================================================================== Xlib
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <sys/select.h>

namespace {

int mask_shift(unsigned long mask)
{
    int s = 0;
    for (; mask && !(mask & 1); mask >>= 1) ++s;
    return s;
}

class PhotoWindow {
public:
    explicit PhotoWindow(const Image& img)
    {
        dpy_ = XOpenDisplay(nullptr);
        if (!dpy_) throw std::runtime_error("cannot open the X display");
        const int screen = DefaultScreen(dpy_);
        visual_ = DefaultVisual(dpy_, screen);
        if (DefaultDepth(dpy_, screen) < 24 || visual_->c_class != TrueColor) throw std::runtime_error("needs a 24-bit TrueColor visual");
        rs_ = mask_shift(visual_->red_mask);
        gs_ = mask_shift(visual_->green_mask);
        bs_ = mask_shift(visual_->blue_mask);

        // The XImage: 32 bits per pixel in the visual's channel layout; XDestroyImage frees data.
        auto* data = static_cast<char*>(std::malloc(std::size_t(img.w) * std::size_t(img.h) * 4));
        if (!data) throw std::bad_alloc();
        xi_ = XCreateImage(dpy_, visual_, unsigned(DefaultDepth(dpy_, screen)), ZPixmap, 0, data, unsigned(img.w),
                           unsigned(img.h), 32, 0);
        if (!xi_) throw std::runtime_error("XCreateImage failed");
        for (int y = 0; y < img.h; ++y)
            for (int x = 0; x < img.w; ++x) {
                const std::uint8_t* p = &img.pix[(std::size_t(y) * std::size_t(img.w) + std::size_t(x)) * 3];
                XPutPixel(xi_, x, y, (unsigned long)p[0] << rs_ | (unsigned long)p[1] << gs_ | (unsigned long)p[2] << bs_);
            }

        win_ = XCreateSimpleWindow(dpy_, RootWindow(dpy_, screen), 0, 0, unsigned(img.w), unsigned(img.h), 0,
                                   BlackPixel(dpy_, screen), WhitePixel(dpy_, screen));
        XStoreName(dpy_, win_, "Photo");
        XSelectInput(dpy_, win_, ExposureMask);
        gc_ = XCreateGC(dpy_, win_, 0, nullptr);
        XMapWindow(dpy_, win_);
        for (bool exposed = false; !exposed;) {     // until the first complete Expose
            XEvent ev;
            XNextEvent(dpy_, &ev);
            if (ev.type == Expose && ev.xexpose.count == 0) {
                paint();
                exposed = true;
            }
        }
        XSync(dpy_, False);                         // the drawing has been processed
    }

    ~PhotoWindow()
    {
        XFreeGC(dpy_, gc_);
        XDestroyWindow(dpy_, win_);
        XDestroyImage(xi_);
        XCloseDisplay(dpy_);
    }

    PhotoWindow(const PhotoWindow&) = delete;
    PhotoWindow& operator=(const PhotoWindow&) = delete;

    std::string title() const
    {
        char* name = nullptr;
        XFetchName(dpy_, win_, &name);
        std::string s = name ? name : "";
        if (name) XFree(name);
        return s;
    }

    std::array<int, 3> pixel(int x, int y) const
    {
        const unsigned long px = XGetPixel(xi_, x, y);
        return {int((px & visual_->red_mask) >> rs_), int((px & visual_->green_mask) >> gs_), int((px & visual_->blue_mask) >> bs_)};
    }

    // For screenshots only: keep repainting on Expose until the deadline; select() on the X
    // connection waits between events.
    void hold(long ms) const
    {
        using clock = std::chrono::steady_clock;
        const auto end = clock::now() + std::chrono::milliseconds(ms);
        for (;;) {
            while (XPending(dpy_)) {
                XEvent ev;
                XNextEvent(dpy_, &ev);
                if (ev.type == Expose && ev.xexpose.count == 0) paint();
            }
            XFlush(dpy_);
            const auto left = std::chrono::duration_cast<std::chrono::microseconds>(end - clock::now()).count();
            if (left <= 0) return;
            timeval tv{static_cast<time_t>(left / 1000000), static_cast<suseconds_t>(left % 1000000)};
            fd_set fds;
            FD_ZERO(&fds);
            FD_SET(ConnectionNumber(dpy_), &fds);
            select(ConnectionNumber(dpy_) + 1, &fds, nullptr, nullptr, &tv);
        }
    }

private:
    Display* dpy_ = nullptr;
    Visual* visual_ = nullptr;
    XImage* xi_ = nullptr;
    ::Window win_ = 0;
    GC gc_ = nullptr;
    int rs_ = 0, gs_ = 0, bs_ = 0;

    void paint() const { XPutImage(dpy_, win_, gc_, xi_, 0, 0, 0, 0, unsigned(xi_->width), unsigned(xi_->height)); }
};

}  // namespace
#endif

int main(int argc, char** argv)
{
    if (argc < 7) {
        std::cerr << "usage: photo-edit input.ppm output.ppm x y w h\n";
        return 2;
    }
    try {
        const cv::Mat src = cv::imread(argv[1], cv::IMREAD_COLOR);      // BGR
        if (src.empty() || src.type() != CV_8UC3) throw std::runtime_error("cannot read the input");
        const int x = std::atoi(argv[3]), y = std::atoi(argv[4]), w = std::atoi(argv[5]), h = std::atoi(argv[6]);
        if (x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > src.cols || y + h > src.rows)
            throw std::runtime_error("crop rectangle outside the image");

        // Brightness +20, then contrast x1.2 around 128, both clamped: one 256-entry table.
        cv::Mat lut(1, 256, CV_8U);
        for (int v = 0; v < 256; ++v) {
            const int t = 6 * std::min(v + 20, 255) - 128;                // (v - 128) * 1.2 + 128 = (6v - 128) / 5
            lut.at<std::uint8_t>(v) = static_cast<std::uint8_t>(t <= 0 ? 0 : std::min(t / 5, 255));
        }
        cv::Mat toned;
        cv::LUT(src, lut, toned);

        // 5x5 Gaussian: the [1 4 6 4 1] sums in float (integers up to 65280 are exact), edges
        // replicated, then rounded once with (s + 128) >> 8 by hand.
        const float taps[5] = {1, 4, 6, 4, 1};
        const cv::Mat k(1, 5, CV_32F, const_cast<float*>(taps));
        cv::Mat sums;
        cv::sepFilter2D(toned, sums, CV_32F, k, k, cv::Point(-1, -1), 0, cv::BORDER_REPLICATE);
        cv::Mat blurred(sums.size(), CV_8UC3);
        for (int r = 0; r < sums.rows; ++r) {
            const float* in = sums.ptr<float>(r);
            std::uint8_t* out = blurred.ptr<std::uint8_t>(r);
            for (int i = 0; i < sums.cols * 3; ++i) out[i] = static_cast<std::uint8_t>((static_cast<int>(in[i]) + 128) >> 8);
        }

        const cv::Mat cropped = blurred(cv::Rect(x, y, w, h)).clone();   // ROI crop
        if (!cv::imwrite(argv[2], cropped)) throw std::runtime_error("cannot write the output");

        Image out;                                                      // RGB for the window
        out.w = w;
        out.h = h;
        cv::Mat rgb;
        cv::cvtColor(cropped, rgb, cv::COLOR_BGR2RGB);                  // a pure channel swap
        out.pix.assign(rgb.data, rgb.data + rgb.total() * 3);

        PhotoWindow window(out);
        const std::string title = window.title();
        const std::array<int, 3> px = window.pixel(w / 2, h / 2);
        std::array<std::int64_t, 3> totals{};
        for (std::size_t i = 0; i < out.pix.size(); ++i) totals[i % 3] += out.pix[i];
        std::cout << "window=" << title << "\nwidth=" << w << "\nheight=" << h << "\nsum_r=" << totals[0]
                  << "\nsum_g=" << totals[1] << "\nsum_b=" << totals[2] << "\ncenter=" << w / 2 << ',' << h / 2 << ':'
                  << px[0] << ',' << px[1] << ',' << px[2] << std::endl;
        if (const long ms = hold_ms(); ms > 0) window.hold(ms);         // screenshots only
    } catch (const std::exception& e) {
        std::cerr << "photo-edit: " << e.what() << '\n';
        return 1;
    }
    return 0;
}
