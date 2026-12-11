// Task: backup-sync - hash a source and a destination tree, print a sorted sync plan and copy new
// and changed files into an output folder.
//
// Trees are listed with std::filesystem::recursive_directory_iterator (as in fswalk); a file's
// relative path is lexically_relative(root).generic_u8string(), i.e. UTF-8 with "/" separators on
// every OS (on Windows the library uses the wide-character API, so non-ASCII names round-trip).
// Files are opened and folders created through std::filesystem::path, never through a narrow
// string, for the same reason.
//
// The C++ standard library has no SHA-256, so it is written here by hand (FIPS 180-4: 64 rounds
// over 64-byte big-endian blocks, padded with 0x80, zeros and the 64-bit bit length). Every file is
// read whole (the largest is under 1 MB) and hashed once; a COPY file is written from the same
// buffer. Each tree's paths are sorted as std::string, whose operator< compares bytes as unsigned
// char (char_traits<char>::lt): the ordinal UTF-8 order the spec asks for. One merge pass over the
// two sorted lists produces the plan. The source and destination trees are only read.
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace fs = std::filesystem;

namespace {

constexpr std::array<std::uint32_t, 64> K = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
};

constexpr std::uint32_t rotr(std::uint32_t x, int n) { return x >> n | x << (32 - n); }

// Compresses one 64-byte block into the state h.
void compress(std::array<std::uint32_t, 8>& h, const unsigned char* p)
{
    std::uint32_t w[64];
    for (int i = 0; i < 16; ++i)
        w[i] = std::uint32_t(p[4 * i]) << 24 | std::uint32_t(p[4 * i + 1]) << 16 | std::uint32_t(p[4 * i + 2]) << 8 | p[4 * i + 3];
    for (int i = 16; i < 64; ++i) {
        const std::uint32_t s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
        const std::uint32_t s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    std::uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
    for (int i = 0; i < 64; ++i) {
        const std::uint32_t t1 = hh + (rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) + ((e & f) ^ (~e & g)) + K[std::size_t(i)] + w[i];
        const std::uint32_t t2 = (rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
        hh = g;
        g = f;
        f = e;
        e = d + t1;
        d = c;
        c = b;
        b = a;
        a = t1 + t2;
    }
    h[0] += a; h[1] += b; h[2] += c; h[3] += d;
    h[4] += e; h[5] += f; h[6] += g; h[7] += hh;
}

// SHA-256 of a whole buffer, as 64 lower-case hex digits.
std::string sha256(std::string_view data)
{
    std::array<std::uint32_t, 8> h = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                                      0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
    const auto* p = reinterpret_cast<const unsigned char*>(data.data());
    std::size_t n = data.size();
    for (; n >= 64; p += 64, n -= 64) compress(h, p);
    unsigned char tail[128] = {};                    // the rest, 0x80, zeros, bit length
    std::copy(p, p + n, tail);
    tail[n] = 0x80;
    const std::size_t len = n + 9 <= 64 ? 64 : 128;
    const std::uint64_t bits = std::uint64_t(data.size()) * 8;
    for (int i = 0; i < 8; ++i) tail[len - 1 - std::size_t(i)] = static_cast<unsigned char>(bits >> (8 * i));
    compress(h, tail);
    if (len == 128) compress(h, tail + 64);
    static constexpr char digits[] = "0123456789abcdef";
    std::string hex(64, '0');
    for (std::size_t i = 0; i < 32; ++i) {
        const unsigned byte = h[i / 4] >> (24 - 8 * (i % 4)) & 0xff;
        hex[2 * i] = digits[byte >> 4];
        hex[2 * i + 1] = digits[byte & 15];
    }
    return hex;
}

std::string utf8(const std::u8string& s) { return {reinterpret_cast<const char*>(s.data()), s.size()}; }
fs::path from_utf8(const std::string& s) { return fs::path(std::u8string(s.begin(), s.end())); }

// Every regular file under root, as sorted "/"-separated UTF-8 paths relative to root.
std::vector<std::string> list_tree(const fs::path& root)
{
    std::vector<std::string> paths;
    for (const auto& entry : fs::recursive_directory_iterator(root))
        if (entry.is_regular_file()) paths.push_back(utf8(entry.path().lexically_relative(root).generic_u8string()));
    std::sort(paths.begin(), paths.end());
    return paths;
}

std::string read_file(const fs::path& path)
{
    std::ifstream in(path, std::ios::binary);
    if (!in) throw std::runtime_error("cannot open " + utf8(path.u8string()));
    return {std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()};
}

} // namespace

int main(int argc, char** argv)
{
    if (argc < 4) {
        std::cerr << "usage: backup-sync source-dir destination-dir output-dir\n";
        return 2;
    }
    try {
        const fs::path src = argv[1], dst = argv[2], out = argv[3];
        const std::vector<std::string> a = list_tree(src), b = list_tree(dst);
        fs::create_directories(out);

        std::string plan;
        std::size_t copies = 0, deletes = 0, same = 0;
        std::uint64_t copied_bytes = 0;
        auto line = [&](std::string_view kind, const std::string& path, const std::string& hash) {
            plan.append(kind).append("\t").append(path).append("\t").append(hash).append("\n");
        };
        // A COPY line, and the file's content written to output-dir/<path>.
        auto copy = [&](const std::string& path, const std::string& data, const std::string& hash) {
            const fs::path target = out / from_utf8(path);
            fs::create_directories(target.parent_path());
            std::ofstream file(target, std::ios::binary);
            if (!file.write(data.data(), std::streamsize(data.size()))) throw std::runtime_error("cannot write " + path);
            line("COPY", path, hash);
            ++copies;
            copied_bytes += data.size();
        };
        for (std::size_t i = 0, j = 0; i < a.size() || j < b.size();) {
            if (j == b.size() || (i < a.size() && a[i] < b[j])) {          // only in the source
                const std::string data = read_file(src / from_utf8(a[i]));
                copy(a[i++], data, sha256(data));
            } else if (i == a.size() || b[j] < a[i]) {                      // only in the destination
                line("DELETE", b[j], sha256(read_file(dst / from_utf8(b[j]))));
                ++j;
                ++deletes;
            } else {                                                        // in both
                const std::string data = read_file(src / from_utf8(a[i]));
                const std::string hash = sha256(data);
                if (hash == sha256(read_file(dst / from_utf8(b[j])))) {
                    line("SAME", a[i], hash);
                    ++same;
                } else {
                    copy(a[i], data, hash);
                }
                ++i;
                ++j;
            }
        }
        const std::string head = "src_files=" + std::to_string(a.size()) + "\ndst_files=" + std::to_string(b.size()) +
                                 "\ncopy=" + std::to_string(copies) + "\ndelete=" + std::to_string(deletes) +
                                 "\nsame=" + std::to_string(same) + "\ncopied_bytes=" + std::to_string(copied_bytes) + "\n";
        std::fwrite(head.data(), 1, head.size(), stdout);
        std::fwrite(plan.data(), 1, plan.size(), stdout);
    } catch (const std::exception& e) {
        std::cerr << "backup-sync: " << e.what() << '\n';
        return 1;
    }
    return 0;
}
