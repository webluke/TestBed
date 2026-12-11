// Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
//
// The C++ standard library has no compression support (zlib is a separate library), so this file
// contains a complete inflate (RFC 1951) and the gzip framing (RFC 1952):
//   - The whole file is read into a std::vector and decompressed into another one.
//   - An Inflater class reads bits LSB-first through a 64-bit bit buffer.
//   - Huffman codes are canonical. Each Huffman table has a 2^9-entry lookup table indexed by the
//     next 9 input bits (bit-reversed codes), so codes of up to 9 bits decode in one step; the rare
//     longer codes fall back to the code-length-by-code-length walk of zlib's "puff" decoder.
//   - Stored, fixed-Huffman and dynamic-Huffman blocks are supported.
// The trailer CRC-32 uses the same hand-written table as the fileio task (built by a constexpr
// function at compile time); a CRC or size mismatch is an error (exit 1).
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <iterator>
#include <span>
#include <stdexcept>
#include <string>
#include <vector>

namespace {

constexpr int kMaxBits = 15;   // longest Huffman code in deflate
constexpr int kFastBits = 9;   // codes up to this length decode with one table lookup

struct Huffman {
    std::array<std::uint16_t, kMaxBits + 1> count{};   // number of codes of each length
    std::array<std::uint16_t, 320> symbol{};           // symbols in canonical code order
    std::array<std::uint16_t, 1 << kFastBits> fast{};  // next bits -> (length << 9) | symbol; 0 = slow path

    explicit Huffman(std::span<const std::uint8_t> lengths)
    {
        for (auto len : lengths) ++count[len];
        count[0] = 0;
        std::array<std::uint16_t, kMaxBits + 2> offs{};
        for (int len = 1; len <= kMaxBits; ++len) offs[len + 1] = std::uint16_t(offs[len] + count[len]);
        for (std::size_t i = 0; i < lengths.size(); ++i)
            if (lengths[i]) symbol[offs[lengths[i]]++] = std::uint16_t(i);

        unsigned code = 0;
        int index = 0;
        for (int len = 1; len <= kFastBits; ++len, code <<= 1) {
            for (int k = 0; k < count[len]; ++k, ++code, ++index) {
                unsigned rev = 0;                                   // codes are sent MSB first
                for (int b = 0; b < len; ++b) rev |= ((code >> b) & 1u) << (len - 1 - b);
                for (unsigned fill = rev; fill < (1u << kFastBits); fill += 1u << len)
                    fast[fill] = std::uint16_t((len << 9) | symbol[index]);
            }
        }
    }
};

constexpr std::array<std::uint16_t, 29> kLenBase{3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
                                                 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258};
constexpr std::array<std::uint8_t, 29> kLenExtra{0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
                                                 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0};
constexpr std::array<std::uint16_t, 30> kDistBase{1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
                                                  257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145,
                                                  8193, 12289, 16385, 24577};
constexpr std::array<std::uint8_t, 30> kDistExtra{0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
                                                  7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13};

class Inflater {
public:
    Inflater(std::span<const std::uint8_t> in, std::size_t pos) : in_(in), pos_(pos) {}

    // Decompresses the deflate stream; returns the input position just past it.
    std::size_t run(std::vector<std::uint8_t>& out)
    {
        out_ = &out;
        bool last;
        do {
            last = bits(1);
            switch (bits(2)) {
            case 0: stored(); break;
            case 1: codes(fixed_lit(), fixed_dist()); break;
            case 2: dynamic(); break;
            default: throw std::runtime_error("invalid block type");
            }
        } while (!last);
        return pos_ - static_cast<std::size_t>(bitcnt_ / 8);      // unread whole bytes go back
    }

private:
    std::span<const std::uint8_t> in_;
    std::size_t pos_;
    std::uint64_t bitbuf_ = 0;   // next bits, LSB first
    int bitcnt_ = 0;
    std::vector<std::uint8_t>* out_ = nullptr;

    void refill()
    {
        while (bitcnt_ <= 56 && pos_ < in_.size()) {
            bitbuf_ |= std::uint64_t(in_[pos_++]) << bitcnt_;
            bitcnt_ += 8;
        }
    }

    void consume(int n)
    {
        if (n > bitcnt_) throw std::runtime_error("unexpected end of compressed data");
        bitbuf_ >>= n;
        bitcnt_ -= n;
    }

    unsigned bits(int n)
    {
        if (bitcnt_ < n) refill();
        const auto v = unsigned(bitbuf_ & ((1u << n) - 1));
        consume(n);
        return v;
    }

    int decode(const Huffman& h)
    {
        if (bitcnt_ < kMaxBits) refill();
        if (const unsigned entry = h.fast[bitbuf_ & ((1u << kFastBits) - 1)]) {
            consume(int(entry >> 9));
            return int(entry & 0x1FF);
        }
        // slow path: compare against each length's range of canonical codes
        int code = 0, first = 0, index = 0;
        for (int len = 1; len <= kMaxBits && len <= bitcnt_; ++len) {
            code |= int((bitbuf_ >> (len - 1)) & 1);
            const int count = h.count[len];
            if (code - first < count) {
                consume(len);
                return h.symbol[index + code - first];
            }
            index += count;
            first = (first + count) << 1;
            code <<= 1;
        }
        throw std::runtime_error("invalid Huffman code or truncated data");
    }

    void codes(const Huffman& lit, const Huffman& dist)
    {
        auto& out = *out_;
        for (;;) {
            int sym = decode(lit);
            if (sym < 256) {
                out.push_back(std::uint8_t(sym));
                continue;
            }
            if (sym == 256) return;
            sym -= 257;
            if (sym >= 29) throw std::runtime_error("bad length symbol");
            const std::size_t len = kLenBase[sym] + bits(kLenExtra[sym]);
            const int dsym = decode(dist);
            if (dsym >= 30) throw std::runtime_error("bad distance symbol");
            const std::size_t d = kDistBase[dsym] + bits(kDistExtra[dsym]);
            if (d > out.size()) throw std::runtime_error("distance too far back");
            const std::size_t from = out.size() - d;
            out.resize(out.size() + len);
            std::uint8_t* o = out.data() + from;
            for (std::size_t i = 0; i < len; ++i) o[d + i] = o[i];   // overlap repeats the pattern
        }
    }

    void stored()
    {
        consume(bitcnt_ & 7);                                       // to a byte boundary
        pos_ -= static_cast<std::size_t>(bitcnt_ / 8);              // give buffered bytes back
        bitbuf_ = 0;
        bitcnt_ = 0;
        if (in_.size() - pos_ < 4) throw std::runtime_error("truncated stored block");
        const unsigned len = in_[pos_] | (in_[pos_ + 1] << 8), nlen = in_[pos_ + 2] | (in_[pos_ + 3] << 8);
        if (len != (~nlen & 0xFFFFu)) throw std::runtime_error("stored block length check failed");
        pos_ += 4;
        if (in_.size() - pos_ < len) throw std::runtime_error("truncated stored block");
        out_->insert(out_->end(), in_.begin() + std::ptrdiff_t(pos_), in_.begin() + std::ptrdiff_t(pos_ + len));
        pos_ += len;
    }

    void dynamic()
    {
        static constexpr std::array<std::uint8_t, 19> order{16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15};
        const int nlen = int(bits(5)) + 257, ndist = int(bits(5)) + 1, ncode = int(bits(4)) + 4;
        if (nlen > 286 || ndist > 30) throw std::runtime_error("bad dynamic block counts");

        std::array<std::uint8_t, 19> code_lengths{};
        for (int i = 0; i < ncode; ++i) code_lengths[order[i]] = std::uint8_t(bits(3));
        const Huffman lencode(code_lengths);

        std::vector<std::uint8_t> lengths;
        lengths.reserve(std::size_t(nlen + ndist));
        while (lengths.size() < std::size_t(nlen + ndist)) {
            const int sym = decode(lencode);
            if (sym < 16) {
                lengths.push_back(std::uint8_t(sym));
                continue;
            }
            std::uint8_t value = 0;
            unsigned repeat;
            if (sym == 16) {
                if (lengths.empty()) throw std::runtime_error("repeat with no previous length");
                value = lengths.back();
                repeat = 3 + bits(2);
            } else if (sym == 17) {
                repeat = 3 + bits(3);
            } else {
                repeat = 11 + bits(7);
            }
            if (lengths.size() + repeat > std::size_t(nlen + ndist)) throw std::runtime_error("too many code lengths");
            lengths.insert(lengths.end(), repeat, value);
        }
        if (lengths[256] == 0) throw std::runtime_error("no end-of-block code");
        const std::span<const std::uint8_t> all(lengths);
        codes(Huffman(all.first(std::size_t(nlen))), Huffman(all.subspan(std::size_t(nlen))));
    }

    static const Huffman& fixed_lit()
    {
        static const Huffman h = [] {
            std::array<std::uint8_t, 288> l{};
            std::fill(l.begin(), l.begin() + 144, 8);
            std::fill(l.begin() + 144, l.begin() + 256, 9);
            std::fill(l.begin() + 256, l.begin() + 280, 7);
            std::fill(l.begin() + 280, l.end(), 8);
            return Huffman(l);
        }();
        return h;
    }

    static const Huffman& fixed_dist()
    {
        static const Huffman h = [] {
            std::array<std::uint8_t, 30> l{};
            l.fill(5);
            return Huffman(l);
        }();
        return h;
    }
};

constexpr std::array<std::uint32_t, 256> make_crc_table()
{
    std::array<std::uint32_t, 256> table{};
    for (std::uint32_t n = 0; n < 256; ++n) {
        std::uint32_t c = n;
        for (int k = 0; k < 8; ++k) c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
        table[n] = c;
    }
    return table;
}

constexpr auto kCrcTable = make_crc_table();

std::uint32_t le32(const std::uint8_t* p)
{
    return std::uint32_t(p[0]) | (std::uint32_t(p[1]) << 8) | (std::uint32_t(p[2]) << 16) | (std::uint32_t(p[3]) << 24);
}

enum : std::uint8_t { FTEXT = 1, FHCRC = 2, FEXTRA = 4, FNAME = 8, FCOMMENT = 16 };

}  // namespace

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: gunzip file.gz\n";
        return 1;
    }
    std::ifstream file(argv[1], std::ios::binary);
    if (!file) {
        std::cerr << "cannot open " << argv[1] << '\n';
        return 1;
    }
    const std::vector<std::uint8_t> data{std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>()};

    try {
        if (data.size() < 18 || data[0] != 0x1f || data[1] != 0x8b || data[2] != 8)
            throw std::runtime_error("not a gzip/deflate file");

        // gzip header
        const std::uint8_t flags = data[3];
        std::size_t pos = 10;
        auto skip_cstring = [&] {
            const auto end = std::find(data.begin() + std::ptrdiff_t(pos), data.end(), 0);
            if (end == data.end()) throw std::runtime_error("truncated header");
            const std::size_t start = pos;
            pos = std::size_t(end - data.begin()) + 1;
            return std::string(data.begin() + std::ptrdiff_t(start), end);
        };
        if (flags & FEXTRA) pos += 2 + std::size_t(data[pos] | (data[pos + 1] << 8));
        std::string name;
        if (flags & FNAME) name = skip_cstring();
        if (flags & FCOMMENT) skip_cstring();
        if (flags & FHCRC) pos += 2;
        if (pos > data.size()) throw std::runtime_error("truncated header");

        std::vector<std::uint8_t> out;
        out.reserve(data.size() * 2);
        pos = Inflater(data, pos).run(out);
        if (data.size() - pos < 8) throw std::runtime_error("missing gzip trailer");
        const std::uint32_t want_crc = le32(&data[pos]), want_size = le32(&data[pos + 4]);

        std::uint32_t crc = 0xFFFFFFFFu;
        for (const std::uint8_t b : out) crc = kCrcTable[(crc ^ b) & 0xFF] ^ (crc >> 8);
        crc ^= 0xFFFFFFFFu;
        if (crc != want_crc || std::uint32_t(out.size()) != want_size) throw std::runtime_error("gzip trailer mismatch");
        const auto lines = std::count(out.begin(), out.end(), std::uint8_t('\n'));

        std::string name_utf8;                          // the header name is ISO 8859-1
        for (const unsigned char c : name) {
            if (c < 0x80) {
                name_utf8 += char(c);
            } else {
                name_utf8 += char(0xC0 | (c >> 6));
                name_utf8 += char(0x80 | (c & 0x3F));
            }
        }
        char crc_hex[9];
        std::snprintf(crc_hex, sizeof crc_hex, "%08x", static_cast<unsigned>(want_crc));
        std::cout << "name=" << name_utf8 << "\nbytes=" << out.size() << "\nlines=" << lines << "\ncrc32=" << crc_hex << '\n';
    } catch (const std::exception& e) {
        std::cerr << "gunzip: " << e.what() << '\n';
        return 1;
    }
}
