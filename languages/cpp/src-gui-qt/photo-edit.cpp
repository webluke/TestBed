// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a window,
// one pixel read back from the window's image object, the result saved as PPM.
//
// Image maths: the standard-library version's integer code, unchanged (brightness and contrast in
// one pass, the blur as two separable [1 4 6 4 1] passes rounded once with (s + 128) / 256, edges
// clamped, then the crop).
//
// Display (third-party variant): Qt 6.12.1 Widgets (LGPL-3.0), the same code on Windows, macOS and
// Linux. The cropped image is wrapped in a QImage (Format_RGB888, the RGB bytes as they are),
// converted to a QPixmap and shown by a QLabel in a window titled "Photo". Painted = the first
// QEvent::Paint of the label, seen by an event filter. The centre pixel is read back from the
// label's own pixmap (QLabel::pixmap().toImage().pixelColor).
//
// BENCH_HOLD_MS (screenshots only): when set, the window stays up that many milliseconds after the
// output is printed, with Qt's event loop running.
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

#include <QApplication>
#include <QColor>
#include <QEvent>
#include <QImage>
#include <QLabel>
#include <QPixmap>
#include <QTimer>
#include <QVBoxLayout>
#include <QWidget>

class PaintWatch : public QObject {
public:
    bool painted = false;

protected:
    bool eventFilter(QObject* watched, QEvent* event) override
    {
        if (event->type() == QEvent::Paint) painted = true;
        return QObject::eventFilter(watched, event);
    }
};

class PhotoWindow {
public:
    // Shows img in a window titled "Photo" and waits for its first paint.
    explicit PhotoWindow(const Image& img)
    {
        win_.setWindowTitle("Photo");
        auto* layout = new QVBoxLayout(&win_);
        layout->setContentsMargins(0, 0, 0, 0);
        label_ = new QLabel;
        const QImage qimg(img.pix.data(), img.w, img.h, img.w * 3, QImage::Format_RGB888);
        label_->setPixmap(QPixmap::fromImage(qimg));     // the pixmap owns a copy of the pixels
        layout->addWidget(label_);
        label_->installEventFilter(&watch_);
        win_.show();
        while (!watch_.painted) QApplication::processEvents(QEventLoop::WaitForMoreEvents);
    }
    ~PhotoWindow() { win_.close(); }

    std::string title() const { return win_.windowTitle().toStdString(); }

    std::array<int, 3> pixel(int x, int y) const
    {
        const QColor c = label_->pixmap().toImage().pixelColor(x, y);
        return {c.red(), c.green(), c.blue()};
    }

    void hold(long ms) const
    {
        QTimer::singleShot(int(ms), qApp, &QCoreApplication::quit);
        QApplication::exec();
    }

private:
    QWidget win_;
    QLabel* label_ = nullptr;
    PaintWatch watch_;
};

int main(int argc, char** argv)
{
    if (argc < 7) {
        std::cerr << "usage: photo-edit input.ppm output.ppm x y w h\n";
        return 2;
    }
    int qt_argc = 1;                                   // the task's arguments are not Qt options
    QApplication app(qt_argc, argv);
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
