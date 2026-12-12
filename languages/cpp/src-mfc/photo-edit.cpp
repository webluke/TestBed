// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a window,
// one pixel read back from the window's image object, the result saved as PPM.
//
// Image maths: the Win32 row's (photo-edit.cpp): integer arithmetic over a std::vector<std::uint8_t>,
// each step over the whole image - brightness and contrast in one pass, then the blur as two
// separable passes (a horizontal [1 4 6 4 1] sum into std::int32_t, then the vertical sum rounded
// once with (s + 128) / 256) with edge coordinates clamped - then the crop rectangle is copied.
//
// Display: MFC (Microsoft Foundation Classes; GUI tier 2, see ui-window.cpp for the code-only
// CWinApp/CFrameWnd set-up, the static MFC link and the console-subsystem entry point). The
// cropped image is copied into a CImage (the ATL/MFC image class: a 24-bit top-down DIB section,
// filled through GetBits/GetPitch) that the frame draws 1:1 with CImage::BitBlt in OnPaint; the
// frame's inner size is the image. The scenario runs in CWinApp::InitInstance: show, UpdateWindow
// (a synchronous WM_PAINT, which sets a flag), then the centre pixel is read back from the CImage
// with GetPixel. Windows only.
//
// C++ notes: MFC needs Windows' min/max macros, so the maths writes (std::min)(...) to keep the
// macro from expanding.
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// output is printed, with Run()'s message loop running, then closes as usual.
#define UNICODE                                     // MFC's Unicode build (uafxcw.lib)
#define _UNICODE
#define _WIN32_WINNT 0x0A00                         // Windows 10 API level (MFC wizard: targetver.h)
#define VC_EXTRALEAN                                // leave out rarely used Windows headers
#include <afxwin.h>                                 // MFC core and standard components
#include <atlimage.h>                               // CImage

#include <algorithm>
#include <array>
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
        const int v = (std::min)(p + 20, 255);
        const int t = 6 * v - 128;                  // (v - 128) * 1.2 + 128 = (6v - 128) / 5
        p = static_cast<std::uint8_t>(t <= 0 ? 0 : (std::min)(t / 5, 255));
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


// ------------------------------------------------------------------ the MFC window

constexpr UINT_PTR kHoldTimer = 1;                  // BENCH_HOLD_MS, screenshots only

class PhotoFrame : public CFrameWnd {
public:
    CImage image;                                   // what the window shows
    bool painted = false;

protected:
    BOOL PreCreateWindow(CREATESTRUCT& cs) override
    {
        if (!CFrameWnd::PreCreateWindow(cs)) return FALSE;
        cs.dwExStyle &= ~WS_EX_CLIENTEDGE;          // CFrameWnd adds it for views; there is no view
        return TRUE;
    }

    afx_msg void OnPaint()
    {
        CPaintDC dc(this);
        image.BitBlt(dc.GetSafeHdc(), 0, 0);        // 1:1 at the top left of the client area
        painted = true;
    }

    afx_msg BOOL OnEraseBkgnd(CDC*) { return TRUE; }   // the image covers the whole client area

    // BENCH_HOLD_MS (screenshots only): the hold timer has fired; close as usual.
    afx_msg void OnTimer(UINT_PTR id)
    {
        if (id != kHoldTimer) return CFrameWnd::OnTimer(id);
        KillTimer(id);
        DestroyWindow();
    }

    DECLARE_MESSAGE_MAP()
};

BEGIN_MESSAGE_MAP(PhotoFrame, CFrameWnd)
    ON_WM_PAINT()
    ON_WM_ERASEBKGND()
    ON_WM_TIMER()
END_MESSAGE_MAP()

class BenchApp : public CWinApp {
public:
    BOOL InitInstance() override
    {
        CWinApp::InitInstance();
        try {
            run();
        } catch (const std::exception& e) {
            std::cerr << "photo-edit: " << e.what() << '\n';
            status_ = 1;
            if (m_pMainWnd) m_pMainWnd->DestroyWindow();
            return FALSE;                           // MFC exits through ExitInstance
        }
        return TRUE;
    }

    int ExitInstance() override
    {
        const int code = CWinApp::ExitInstance();
        return status_ != 0 ? status_ : code;
    }

private:
    int status_ = 0;

    void run()
    {
        if (__argc < 7) throw std::runtime_error("usage: photo-edit input.ppm output.ppm x y w h");
        const std::string in_path{CW2A(__wargv[1]).m_psz}, out_path{CW2A(__wargv[2]).m_psz};
        Image img = read_ppm(in_path.c_str());
        const int x = _wtoi(__wargv[3]), y = _wtoi(__wargv[4]), w = _wtoi(__wargv[5]), h = _wtoi(__wargv[6]);
        if (x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > img.w || y + h > img.h)
            throw std::runtime_error("crop rectangle outside the image");
        adjust(img);
        blur(img);
        const Image out = crop(img, x, y, w, h);

        // Show it in a window, 1:1.
        const CString wnd_class = AfxRegisterWndClass(0, ::LoadCursor(nullptr, IDC_ARROW), nullptr);
        CRect rect(0, 0, w, h);                     // inner size -> outer size
        const DWORD style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX;
        ::AdjustWindowRectEx(&rect, style, FALSE, 0);
        rect.MoveToXY(0, 0);
        auto* frame = new PhotoFrame;               // deletes itself in PostNcDestroy
        if (!frame->image.Create(w, -h, 24))        // negative height: top-down rows
            throw std::runtime_error("CImage::Create failed");
        auto* bits = static_cast<std::uint8_t*>(frame->image.GetBits());
        const int pitch = frame->image.GetPitch();
        for (int r = 0; r < h; ++r)
            for (int c = 0; c < w; ++c) {           // RGB -> the DIB's BGR
                const std::uint8_t* s = &out.pix[(std::size_t(r) * std::size_t(w) + std::size_t(c)) * 3];
                std::uint8_t* d = bits + std::ptrdiff_t(r) * pitch + c * 3;
                d[0] = s[2];
                d[1] = s[1];
                d[2] = s[0];
            }
        if (!frame->Create(wnd_class, L"Photo", style, rect)) throw std::runtime_error("CFrameWnd::Create failed");
        m_pMainWnd = frame;
        frame->CenterWindow();
        frame->ShowWindow(SW_SHOWNORMAL);
        frame->UpdateWindow();                      // WM_PAINT, synchronously
        if (!frame->painted) throw std::runtime_error("the window was not painted");

        // Read back the title and the centre pixel from the CImage the window shows.
        CString title;
        frame->GetWindowText(title);
        const COLORREF center = frame->image.GetPixel(w / 2, h / 2);

        write_ppm(out_path.c_str(), out);
        std::array<std::int64_t, 3> sums{};
        for (std::size_t i = 0; i < out.pix.size(); ++i) sums[i % 3] += out.pix[i];
        std::cout << "window=" << CW2A(title, CP_UTF8).m_psz << "\nwidth=" << w << "\nheight=" << h << "\nsum_r=" << sums[0]
                  << "\nsum_g=" << sums[1] << "\nsum_b=" << sums[2] << "\ncenter=" << w / 2 << ',' << h / 2 << ':'
                  << int(GetRValue(center)) << ',' << int(GetGValue(center)) << ',' << int(GetBValue(center)) << std::endl;

        // Close: DestroyWindow posts WM_QUIT, so Run() returns at once; with BENCH_HOLD_MS
        // (screenshots only) the frame's timer closes it after that long instead.
        if (const long ms = hold_ms(); ms > 0) {
            frame->SetTimer(kHoldTimer, static_cast<UINT>(ms), nullptr);
            return;
        }
        frame->DestroyWindow();
    }
};

BenchApp the_app;                                   // MFC's one global application object

}  // namespace
