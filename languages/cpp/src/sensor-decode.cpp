// Task: sensor-decode - decode a binary stream of sensor packets with CRC checks and resync.
//
// The file is read with std::ifstream::read in 65,536-byte chunks into a window buffer (a
// std::vector<std::uint8_t> of one chunk plus 12 bytes). The scan rule of the spec runs over the
// window; whenever fewer than 13 bytes (the largest packet) are left and the file is not finished,
// the unread tail is moved to the front (std::copy) and the next chunk is read behind it, so packets
// that straddle a chunk boundary decode like any other and memory stays at one chunk. "Truncated"
// can only happen once the file has ended, when the window end is the stream end.
//
// CRC-16/CCITT-FALSE uses a 256-entry table computed at compile time (constexpr). Payload fields
// are little-endian and assembled with shifts. Each field keeps its minimum, maximum and exact
// int64 sum; means are rounded half away from zero in integers, fixed-point values are printed
// with integer formatting only.
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>

namespace {

constexpr std::size_t kChunk = 65536;
constexpr std::size_t kMaxPacket = 3 + 8 + 2;
constexpr std::uint8_t kSync = 0xA5;
constexpr std::array<int, 5> kPayloadLen = {0, 2, 6, 8, 2};   // by type 1..4

constexpr std::array<std::uint16_t, 256> make_crc_table()
{
    std::array<std::uint16_t, 256> t{};
    for (unsigned i = 0; i < 256; ++i) {
        std::uint16_t crc = std::uint16_t(i << 8);
        for (int k = 0; k < 8; ++k) crc = (crc & 0x8000) ? std::uint16_t((crc << 1) ^ 0x1021) : std::uint16_t(crc << 1);
        t[i] = crc;
    }
    return t;
}

constexpr auto kCrcTable = make_crc_table();

// CRC-16/CCITT-FALSE: polynomial 0x1021, initial value 0xFFFF, no reflection, no final XOR.
std::uint16_t crc16(const std::uint8_t* p, std::size_t n)
{
    std::uint16_t crc = 0xFFFF;
    for (std::size_t i = 0; i < n; ++i) crc = std::uint16_t((crc << 8) ^ kCrcTable[std::uint8_t((crc >> 8) ^ p[i])]);
    return crc;
}

std::int64_t le_i16(const std::uint8_t* p) { return std::int16_t(std::uint16_t(p[0] | p[1] << 8)); }
std::int64_t le_u16(const std::uint8_t* p) { return std::uint16_t(p[0] | p[1] << 8); }
std::int64_t le_i32(const std::uint8_t* p)
{
    return std::int32_t(std::uint32_t(p[0]) | std::uint32_t(p[1]) << 8 | std::uint32_t(p[2]) << 16 | std::uint32_t(p[3]) << 24);
}

struct Field {
    std::int64_t min = 0, max = 0, sum = 0;

    void add(std::int64_t v, bool first)
    {
        min = first ? v : std::min(min, v);
        max = first ? v : std::max(max, v);
        sum += v;
    }

    // sum / count rounded half away from zero
    std::int64_t mean(std::int64_t count) const
    {
        std::int64_t q = (2 * (sum < 0 ? -sum : sum) + count) / (2 * count);
        return sum < 0 ? -q : q;
    }
};

// v / 10^d with d decimals by integer formatting ("-0.05", "-0.0012407"); d = 0: plain integer.
std::string fixed(std::int64_t v, int d)
{
    if (d == 0) return std::to_string(v);
    std::int64_t scale = 1;
    for (int i = 0; i < d; ++i) scale *= 10;
    std::int64_t a = v < 0 ? -v : v;
    std::string frac = std::to_string(a % scale);
    return (v < 0 ? "-" : "") + std::to_string(a / scale) + "." + std::string(std::size_t(d) - frac.size(), '0') + frac;
}

std::string triple(const Field& f, std::int64_t count, int d)
{
    return fixed(f.min, d) + "/" + fixed(f.max, d) + "/" + fixed(f.mean(count), d);
}

} // namespace

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: sensor-decode input.bin\n";
        return 2;
    }
    std::ifstream in(argv[1], std::ios::binary);
    if (!in) {
        std::cerr << "sensor-decode: cannot open " << argv[1] << '\n';
        return 1;
    }

    std::vector<std::uint8_t> buf(kChunk + kMaxPacket);
    std::size_t len = 0, pos = 0;
    bool eof = false, in_gap = false;
    std::int64_t bytes = 0, packets = 0, bad_header = 0, bad_crc = 0, truncated = 0, gaps = 0, skipped = 0;
    std::array<std::int64_t, 5> counts{};
    std::array<std::array<Field, 3>, 5> fields{};

    for (;;) {
        if (!eof && len - pos < kMaxPacket) {        // refill: a whole packet might not fit
            std::copy(buf.begin() + std::ptrdiff_t(pos), buf.begin() + std::ptrdiff_t(len), buf.begin());
            len -= pos;
            pos = 0;
            in.read(reinterpret_cast<char*>(buf.data() + len), std::streamsize(kChunk));
            const std::size_t n = std::size_t(in.gcount());
            eof = n < kChunk;
            len += n;
            bytes += std::int64_t(n);
        }
        if (pos >= len) break;                        // end of file and everything scanned

        bool skip = true;
        if (buf[pos] == kSync) {
            const std::size_t left = len - pos;       // = bytes left in the stream once eof is set
            const int type = left >= 3 ? buf[pos + 1] : 0;
            const int l = type >= 1 && type <= 4 ? kPayloadLen[std::size_t(type)] : -1;
            if (left < 3) {
                ++truncated;
            } else if (l < 0 || buf[pos + 2] != l) {
                ++bad_header;
            } else if (left < std::size_t(3 + l + 2)) {
                ++truncated;
            } else if (crc16(&buf[pos + 1], std::size_t(2 + l)) != std::uint16_t(buf[pos + 3 + std::size_t(l)] << 8 | buf[pos + 4 + std::size_t(l)])) {
                ++bad_crc;
            } else {
                const std::uint8_t* p = &buf[pos + 3];
                auto& f = fields[std::size_t(type)];
                const bool first = counts[std::size_t(type)]++ == 0;
                switch (type) {
                case 1: f[0].add(le_i16(p), first); break;
                case 2: f[0].add(le_i16(p), first); f[1].add(le_i16(p + 2), first); f[2].add(le_i16(p + 4), first); break;
                case 3: f[0].add(le_i32(p), first); f[1].add(le_i32(p + 4), first); break;
                case 4: f[0].add(le_u16(p), first); break;
                }
                ++packets;
                in_gap = false;
                pos += std::size_t(3 + l + 2);
                skip = false;
            }
        }
        if (skip) {                                   // a skipped byte, maybe starting a gap
            if (!in_gap) {
                ++gaps;
                in_gap = true;
            }
            ++skipped;
            ++pos;
        }
    }

    std::string out = "bytes=" + std::to_string(bytes) + "\npackets=" + std::to_string(packets) + "\n";
    auto count = [&](int t) { return counts[std::size_t(t)]; };
    auto field = [&](int t, int i) -> const Field& { return fields[std::size_t(t)][std::size_t(i)]; };
    out += "temperature count=" + std::to_string(count(1));
    if (count(1))
        out += " min=" + fixed(field(1, 0).min, 2) + " max=" + fixed(field(1, 0).max, 2) + " mean=" + fixed(field(1, 0).mean(count(1)), 2);
    out += "\naccel count=" + std::to_string(count(2));
    if (count(2))
        out += " x=" + triple(field(2, 0), count(2), 0) + " y=" + triple(field(2, 1), count(2), 0) + " z=" + triple(field(2, 2), count(2), 0);
    out += "\ngps count=" + std::to_string(count(3));
    if (count(3)) out += " lat=" + triple(field(3, 0), count(3), 7) + " lon=" + triple(field(3, 1), count(3), 7);
    out += "\nbattery count=" + std::to_string(count(4));
    if (count(4))
        out += " min=" + fixed(field(4, 0).min, 0) + " max=" + fixed(field(4, 0).max, 0) + " mean=" + fixed(field(4, 0).mean(count(4)), 0);
    out += "\nbad_header=" + std::to_string(bad_header) + "\nbad_crc=" + std::to_string(bad_crc) +
           "\ntruncated=" + std::to_string(truncated) + "\ngaps=" + std::to_string(gaps) +
           "\nskipped_bytes=" + std::to_string(skipped) + "\n";
    std::fwrite(out.data(), 1, out.size(), stdout);
    return 0;
}
