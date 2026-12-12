// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a window,
// one pixel read back from the window's image object, the result saved as PPM.
//
// Image maths: the standard-library version's integer code, unchanged (brightness and contrast in
// one pass, the blur as two separable [1 4 6 4 1] passes rounded once with (s + 128) / 256, edges
// clamped, then the crop).
//
// Display (third-party variant): wxWidgets 3.3.4 (wxWindows Library Licence), the same code on
// every OS. The cropped RGB bytes are copied into a wxImage, turned into a wxBitmap and drawn 1:1
// by a window's paint handler (wxPaintDC::DrawBitmap) in a frame titled "Photo", the window sized
// to the image. Painted = the first wxEVT_PAINT of that window, after it has drawn the bitmap.
// The centre pixel is read back from the window's own wxBitmap (ConvertToImage, GetRed/Green/Blue).
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// output is printed, with the event loop running.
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

#include <wx/evtloop.h>
#include <wx/stopwatch.h>
#include <wx/wx.h>

namespace {

const char* const* g_argv = nullptr;

// A window that draws its bitmap at (0, 0).
class ImageView : public wxWindow {
public:
    ImageView(wxWindow* parent, const wxBitmap& bitmap)
        : wxWindow(parent, wxID_ANY, wxDefaultPosition, bitmap.GetSize()), bitmap_(bitmap)
    {
        Bind(wxEVT_PAINT, [this](wxPaintEvent&) {
            wxPaintDC dc(this);
            dc.DrawBitmap(bitmap_, 0, 0);
            painted = true;
        });
    }

    const wxBitmap& bitmap() const { return bitmap_; }
    bool painted = false;

private:
    wxBitmap bitmap_;
};

int run()
{
    const char* const* argv = g_argv;
    try {
        Image img = read_ppm(argv[1]);
        const int x = std::atoi(argv[3]), y = std::atoi(argv[4]), w = std::atoi(argv[5]), h = std::atoi(argv[6]);
        if (x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > img.w || y + h > img.h)
            throw std::runtime_error("crop rectangle outside the image");
        adjust(img);
        blur(img);
        const Image out = crop(img, x, y, w, h);

        wxGUIEventLoop loop;
        wxEventLoopActivator activate(&loop);
        wxImage image(w, h, false);
        std::memcpy(image.GetData(), out.pix.data(), out.pix.size());
        auto* frame = new wxFrame(nullptr, wxID_ANY, "Photo");
        auto* view = new ImageView(frame, wxBitmap(image));
        frame->SetClientSize(view->GetSize());
        frame->Show();
        while (!view->painted) loop.Dispatch();

        const std::string title = frame->GetTitle().utf8_string();
        const wxImage shown = view->bitmap().ConvertToImage();
        const std::array<int, 3> rgb = {shown.GetRed(w / 2, h / 2), shown.GetGreen(w / 2, h / 2), shown.GetBlue(w / 2, h / 2)};
        write_ppm(argv[2], out);
        std::array<std::int64_t, 3> sums{};
        for (std::size_t i = 0; i < out.pix.size(); ++i) sums[i % 3] += out.pix[i];
        std::cout << "window=" << title << "\nwidth=" << w << "\nheight=" << h << "\nsum_r=" << sums[0]
                  << "\nsum_g=" << sums[1] << "\nsum_b=" << sums[2] << "\ncenter=" << w / 2 << ',' << h / 2 << ':'
                  << rgb[0] << ',' << rgb[1] << ',' << rgb[2] << std::endl;
        if (const long ms = hold_ms(); ms > 0) {                 // screenshots only
            const wxStopWatch clock;
            while (clock.Time() < ms) loop.DispatchTimeout(50);
        }
        frame->Destroy();
    } catch (const std::exception& e) {
        std::cerr << "photo-edit: " << e.what() << '\n';
        return 1;
    }
    return 0;
}

// wxApp's own main loop runs (on macOS it also finishes launching the Cocoa application); the task
// runs once from it, driving its own nested wxGUIEventLoop, and its result ends the main loop.
class App : public wxApp {
public:
    bool OnInit() override                    // the task's arguments are not wx options
    {
        CallAfter([this] { GetMainLoop()->Exit(run()); });
        return true;
    }
};

}  // namespace

wxIMPLEMENT_APP_NO_MAIN(App);

int main(int argc, char** argv)
{
    if (argc < 7) {
        std::cerr << "usage: photo-edit input.ppm output.ppm x y w h\n";
        return 2;
    }
    g_argv = argv;
    int wx_argc = 1;
    return wxEntry(wx_argc, argv);
}
