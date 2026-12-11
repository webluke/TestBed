// Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
//
// Third-party variant: OpenCV 5.1.0 (Apache-2.0; core, imgproc and imgcodecs, built from source
// with its parallel back-ends off, so it runs on one thread like every batch task). The steps
// OpenCV does with byte-exact results:
//   - decode: cv::imread (its built-in PxM codec; the pixels come back in BGR order);
//   - the 3x3 neighbour sums: cv::boxFilter with normalize = false into CV_32S and
//     BORDER_REPLICATE, i.e. clamped coordinates (OpenCV's default border, REFLECT_101, would not
//     match the spec);
//   - encode: cv::imwrite to the .pgm path, which writes exactly "P5\n<w> <h>\n255\n".
// Kept by hand, on OpenCV's Mats: the grayscale (cv::cvtColor rounds a fixed-point sum instead of
// the spec's floor of 299R + 587G + 114B) and the "/ 9" (integer division), and the two sums.
#include <cstdint>
#include <iostream>

#include <opencv2/core.hpp>
#include <opencv2/imgcodecs.hpp>
#include <opencv2/imgproc.hpp>

int main(int argc, char** argv)
{
    if (argc < 3) {
        std::cerr << "usage: image input.ppm output.pgm\n";
        return 2;
    }
    try {
        const cv::Mat bgr = cv::imread(argv[1], cv::IMREAD_COLOR);
        if (bgr.empty() || bgr.type() != CV_8UC3) throw std::runtime_error("cannot read the input");
        const int w = bgr.cols, h = bgr.rows;

        cv::Mat gray(h, w, CV_8U);
        for (int y = 0; y < h; ++y) {
            const cv::Vec3b* in = bgr.ptr<cv::Vec3b>(y);
            std::uint8_t* g = gray.ptr<std::uint8_t>(y);
            for (int x = 0; x < w; ++x)
                g[x] = static_cast<std::uint8_t>((299 * in[x][2] + 587 * in[x][1] + 114 * in[x][0]) / 1000);
        }

        cv::Mat sums;
        cv::boxFilter(gray, sums, CV_32S, cv::Size(3, 3), cv::Point(-1, -1), false, cv::BORDER_REPLICATE);

        cv::Mat out(h, w, CV_8U);
        std::int64_t sum = 0, weighted = 0, i = 0;
        for (int y = 0; y < h; ++y) {
            const std::int32_t* s = sums.ptr<std::int32_t>(y);
            std::uint8_t* o = out.ptr<std::uint8_t>(y);
            for (int x = 0; x < w; ++x, ++i) {
                o[x] = static_cast<std::uint8_t>(s[x] / 9);
                sum += o[x];
                weighted += o[x] * (i % 251 + 1);
            }
        }
        if (!cv::imwrite(argv[2], out)) throw std::runtime_error("cannot write the output");

        std::cout << "width=" << w << "\nheight=" << h << "\nsum=" << sum << "\nweighted=" << weighted << '\n';
    } catch (const std::exception& e) {
        std::cerr << "image: " << e.what() << '\n';
        return 1;
    }
    return 0;
}
