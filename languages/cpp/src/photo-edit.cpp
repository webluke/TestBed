// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a window,
// one pixel read back from the window's image object, the result saved as PPM.
//
// Image maths: integer arithmetic over a std::vector<std::uint8_t>, each step over the whole image:
// brightness and contrast in one pass (contrast is applied to the brightened value, as the spec
// orders), then the blur as two separable passes - a horizontal [1 4 6 4 1] sum into a
// std::vector<std::int32_t> (at most 4080), then the vertical sum (at most 65280) rounded once with
// (s + 128) / 256 - with edge coordinates clamped (std::clamp); then the crop rectangle is copied.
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

namespace {

// ------------------------------------------------------------------ image maths

struct Image {
    int w = 0, h = 0;
    std::vector<std::uint8_t> pix;                  // RGB, row-major
};

// Reads a binary P6 file: magic, width, height, maxval, one whitespace byte, RGB bytes.
Image read_ppm(const char* path)
{
    std::ifstream in(path, std::ios::binary);
    if (!in) throw std::runtime_error("cannot open the input");
    const std::string data{std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()};
    if (data.compare(0, 2, "P6") != 0) throw std::runtime_error("not a P6 file");
    std::size_t i = 2;
    auto number = [&] {
        while (i < data.size() && (data[i] == ' ' || data[i] == '\t' || data[i] == '\n' || data[i] == '\r')) ++i;
        if (i == data.size() || data[i] < '0' || data[i] > '9') throw std::runtime_error("bad PPM header");
        int v = 0;
        while (i < data.size() && data[i] >= '0' && data[i] <= '9') v = v * 10 + (data[i++] - '0');
        return v;
    };
    Image img;
    img.w = number();
    img.h = number();
    if (number() != 255) throw std::runtime_error("maxval must be 255");
    ++i;                                            // the single whitespace byte
    const std::size_t bytes = std::size_t(img.w) * std::size_t(img.h) * 3;
    if (data.size() < i + bytes) throw std::runtime_error("truncated pixel data");
    img.pix.assign(data.begin() + std::ptrdiff_t(i), data.begin() + std::ptrdiff_t(i + bytes));
    return img;
}

// Brightness +20, then contrast x1.2 around 128, both clamped, on every channel value.
void adjust(Image& img)
{
    for (std::uint8_t& p : img.pix) {
        const int v = std::min(p + 20, 255);
        const int t = 6 * v - 128;                  // (v - 128) * 1.2 + 128 = (6v - 128) / 5
        p = static_cast<std::uint8_t>(t <= 0 ? 0 : std::min(t / 5, 255));
    }
}

// 5x5 Gaussian blur (outer product of 1 4 6 4 1, sum 256), edges clamped, rounded once.
void blur(Image& img)
{
    constexpr std::array<int, 5> k = {1, 4, 6, 4, 1};
    const int w = img.w, h = img.h;
    std::vector<std::int32_t> tmp(img.pix.size());
    for (int y = 0; y < h; ++y) {                   // horizontal pass into tmp
        const std::uint8_t* row = &img.pix[std::size_t(y) * std::size_t(w) * 3];
        std::int32_t* out = &tmp[std::size_t(y) * std::size_t(w) * 3];
        for (int x = 0; x < w; ++x)
            for (int c = 0; c < 3; ++c) {
                std::int32_t s = 0;
                for (int d = -2; d <= 2; ++d) s += k[std::size_t(d + 2)] * row[std::clamp(x + d, 0, w - 1) * 3 + c];
                out[x * 3 + c] = s;
            }
    }
    for (int y = 0; y < h; ++y) {                   // vertical pass, rounded at the end
        std::array<const std::int32_t*, 5> rows;
        for (int d = -2; d <= 2; ++d) rows[std::size_t(d + 2)] = &tmp[std::size_t(std::clamp(y + d, 0, h - 1)) * std::size_t(w) * 3];
        std::uint8_t* out = &img.pix[std::size_t(y) * std::size_t(w) * 3];
        for (int i = 0; i < w * 3; ++i) {
            const std::int32_t s = rows[0][i] + 4 * rows[1][i] + 6 * rows[2][i] + 4 * rows[3][i] + rows[4][i];
            out[i] = static_cast<std::uint8_t>((s + 128) / 256);
        }
    }
}

Image crop(const Image& img, int x, int y, int w, int h)
{
    Image out{w, h, std::vector<std::uint8_t>(std::size_t(w) * std::size_t(h) * 3)};
    for (int r = 0; r < h; ++r) {
        const auto from = img.pix.begin() + std::ptrdiff_t((std::size_t(y + r) * std::size_t(img.w) + std::size_t(x)) * 3);
        std::copy(from, from + w * 3, out.pix.begin() + std::ptrdiff_t(std::size_t(r) * std::size_t(w) * 3));
    }
    return out;
}

void write_ppm(const char* path, const Image& img)
{
    std::ofstream out(path, std::ios::binary);
    out << "P6\n" << img.w << ' ' << img.h << "\n255\n";
    out.write(reinterpret_cast<const char*>(img.pix.data()), std::streamsize(img.pix.size()));
    if (!out.flush()) throw std::runtime_error("cannot write the output");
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
        Image img = read_ppm(argv[1]);
        const int x = std::atoi(argv[3]), y = std::atoi(argv[4]), w = std::atoi(argv[5]), h = std::atoi(argv[6]);
        if (x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > img.w || y + h > img.h)
            throw std::runtime_error("crop rectangle outside the image");
        adjust(img);
        blur(img);
        const Image out = crop(img, x, y, w, h);

        PhotoWindow window(out);
        const std::string title = window.title();
        const std::array<int, 3> rgb = window.pixel(w / 2, h / 2);
        write_ppm(argv[2], out);
        std::array<std::int64_t, 3> sums{};
        for (std::size_t i = 0; i < out.pix.size(); ++i) sums[i % 3] += out.pix[i];
        std::cout << "window=" << title << "\nwidth=" << w << "\nheight=" << h << "\nsum_r=" << sums[0]
                  << "\nsum_g=" << sums[1] << "\nsum_b=" << sums[2] << "\ncenter=" << w / 2 << ',' << h / 2 << ':'
                  << rgb[0] << ',' << rgb[1] << ',' << rgb[2] << std::endl;
        if (const long ms = hold_ms(); ms > 0) window.hold(ms);   // screenshots only
    } catch (const std::exception& e) {
        std::cerr << "photo-edit: " << e.what() << '\n';
        return 1;
    }
    return 0;
}
