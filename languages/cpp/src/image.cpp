// Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
//
// Approach: read the file into a std::vector<std::uint8_t>, parse the four ASCII header fields
// by hand, then work on flat vectors indexed y*w + x:
//   1. gray[i] = (299 R + 587 G + 114 B) / 1000            (integer division)
//   2. hsum[i] = gray[x-1] + gray[x] + gray[x+1]            (x clamped to 0..w-1)
//   3. out[i]  = (hsum[y-1] + hsum[y] + hsum[y+1]) / 9      (y clamped to 0..h-1)
// The separable form gives exactly the same sums as adding the 9 neighbours directly.
#include <algorithm>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

struct Image {
    std::size_t width = 0, height = 0;
    std::vector<std::uint8_t> rgb;
};

static Image read_ppm(const char* path)
{
    std::ifstream file(path, std::ios::binary);
    if (!file) throw std::runtime_error(std::string("cannot open ") + path);
    file.seekg(0, std::ios::end);
    std::vector<std::uint8_t> data(static_cast<std::size_t>(file.tellg()));
    file.seekg(0, std::ios::beg);
    file.read(reinterpret_cast<char*>(data.data()), static_cast<std::streamsize>(data.size()));

    // Header: "P6" <ws> width <ws> height <ws> maxval <one ws byte> pixel data
    auto is_space = [](std::uint8_t c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n'; };
    std::size_t pos = 0;
    auto next_field = [&] {
        while (pos < data.size() && is_space(data[pos])) ++pos;
        const std::size_t start = pos;
        while (pos < data.size() && !is_space(data[pos])) ++pos;
        return std::string(data.begin() + start, data.begin() + pos);
    };
    if (next_field() != "P6") throw std::runtime_error("not a binary PPM");
    Image img;
    img.width = std::stoul(next_field());
    img.height = std::stoul(next_field());
    next_field();                                   // maxval, always 255
    ++pos;                                          // the single whitespace byte after maxval
    const std::size_t bytes = img.width * img.height * 3;
    if (pos + bytes > data.size()) throw std::runtime_error("truncated PPM");
    img.rgb.assign(data.begin() + pos, data.begin() + pos + bytes);
    return img;
}

int main(int argc, char** argv)
{
    if (argc < 3) {
        std::cerr << "usage: image input.ppm output.pgm\n";
        return 1;
    }
    const Image img = read_ppm(argv[1]);
    const std::size_t w = img.width, h = img.height, pixels = w * h;

    std::vector<int> gray(pixels);
    for (std::size_t i = 0; i < pixels; ++i)
        gray[i] = (299 * img.rgb[3 * i] + 587 * img.rgb[3 * i + 1] + 114 * img.rgb[3 * i + 2]) / 1000;

    std::vector<int> hsum(pixels);
    for (std::size_t y = 0; y < h; ++y) {
        const int* row = &gray[y * w];
        for (std::size_t x = 0; x < w; ++x) {
            const std::size_t left = x > 0 ? x - 1 : 0;
            const std::size_t right = std::min(x + 1, w - 1);
            hsum[y * w + x] = row[left] + row[x] + row[right];
        }
    }

    std::vector<std::uint8_t> out(pixels);
    for (std::size_t y = 0; y < h; ++y) {
        const int* up = &hsum[(y > 0 ? y - 1 : 0) * w];
        const int* mid = &hsum[y * w];
        const int* down = &hsum[std::min(y + 1, h - 1) * w];
        for (std::size_t x = 0; x < w; ++x)
            out[y * w + x] = static_cast<std::uint8_t>((up[x] + mid[x] + down[x]) / 9);
    }

    {
        std::ofstream file(argv[2], std::ios::binary | std::ios::trunc);
        file << "P5\n" << w << ' ' << h << "\n255\n";
        file.write(reinterpret_cast<const char*>(out.data()), static_cast<std::streamsize>(pixels));
        if (!file) {
            std::cerr << "cannot write " << argv[2] << '\n';
            return 1;
        }
    }   // ofstream closes (and flushes) here - RAII

    std::int64_t sum = 0, weighted = 0;
    for (std::size_t i = 0; i < pixels; ++i) {
        sum += out[i];
        weighted += static_cast<std::int64_t>(out[i]) * static_cast<std::int64_t>(i % 251 + 1);
    }

    std::cout << "width=" << w << '\n' << "height=" << h << '\n'
              << "sum=" << sum << '\n' << "weighted=" << weighted << '\n';
}
