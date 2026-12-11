// Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
//
// Approach: std::ifstream / std::ofstream in binary mode with one 64 KiB std::vector buffer;
// read() + gcount() returns the size of the final, shorter chunk. The CRC-32 is written by hand
// as the spec requires (no zlib). Its 256-entry table is built by a constexpr function, so in
// C++20 the compiler evaluates it at compile time - same algorithm, zero run-time cost.
#include <array>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <vector>

static constexpr std::array<std::uint32_t, 256> make_crc_table()
{
    std::array<std::uint32_t, 256> table{};
    for (std::uint32_t n = 0; n < 256; ++n) {
        std::uint32_t c = n;
        for (int k = 0; k < 8; ++k) c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
        table[n] = c;
    }
    return table;
}

static constexpr auto crc_table = make_crc_table();

int main(int argc, char** argv)
{
    if (argc < 3) {
        std::cerr << "usage: fileio input output\n";
        return 1;
    }
    std::ifstream in(argv[1], std::ios::binary);
    std::ofstream out(argv[2], std::ios::binary | std::ios::trunc);
    if (!in || !out) {
        std::cerr << "cannot open input or output file\n";
        return 1;
    }

    constexpr std::size_t chunk = 65536;
    std::vector<char> buffer(chunk);
    std::uint32_t crc = 0xFFFFFFFFu;
    std::uint64_t total = 0;
    while (in.read(buffer.data(), chunk) || in.gcount() > 0) {
        const auto got = static_cast<std::size_t>(in.gcount());
        for (std::size_t i = 0; i < got; ++i)
            crc = crc_table[(crc ^ static_cast<std::uint8_t>(buffer[i])) & 0xFF] ^ (crc >> 8);
        out.write(buffer.data(), static_cast<std::streamsize>(got));
        total += got;
    }
    crc ^= 0xFFFFFFFFu;
    out.close();
    if (!out) {
        std::cerr << "write failed\n";
        return 1;
    }

    std::printf("bytes=%llu\ncrc32=%08x\n", static_cast<unsigned long long>(total), static_cast<unsigned>(crc));
}
