// Task: csv - parse an RFC 4180 file and total revenue per category and per customer.
//
// The C++ standard library has no CSV reader, so this file contains a small one. The whole file
// is read into one std::string and a CsvReader walks it record by record, returning each field as
// a std::string_view into that buffer. Quoted fields may contain commas, line breaks and doubled
// quotes; they are un-escaped in place (the write position never overtakes the read position),
// so every field stays a zero-copy view. Records end with CRLF or LF.
//
// Money is exact integer cents (std::int64_t). Categories go into a std::map, which keeps them
// sorted in byte order (char_traits<char> compares as unsigned char); customers go into a
// std::unordered_map. Both are keyed by string_views into the file buffer, which outlives them.
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <iterator>
#include <map>
#include <stdexcept>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

class CsvReader {
public:
    explicit CsvReader(std::string& buffer) : buf_(buffer) {}

    // Reads the next record into fields; false at the end of the input.
    bool next(std::vector<std::string_view>& fields)
    {
        fields.clear();
        const std::size_t n = buf_.size();
        if (pos_ >= n) return false;
        for (;;) {
            if (pos_ < n && buf_[pos_] == '"') {               // quoted field
                std::size_t w = ++pos_;
                const std::size_t start = w;
                for (;;) {
                    if (pos_ >= n) throw std::runtime_error("unterminated quoted field");
                    if (buf_[pos_] == '"') {
                        if (pos_ + 1 < n && buf_[pos_ + 1] == '"') {   // "" = one quote
                            buf_[w++] = '"';
                            pos_ += 2;
                            continue;
                        }
                        ++pos_;
                        break;
                    }
                    buf_[w++] = buf_[pos_++];
                }
                fields.emplace_back(buf_.data() + start, w - start);
            } else {                                            // plain field
                const std::size_t start = pos_;
                while (pos_ < n && buf_[pos_] != ',' && buf_[pos_] != '\r' && buf_[pos_] != '\n') ++pos_;
                fields.emplace_back(buf_.data() + start, pos_ - start);
            }
            if (pos_ < n && buf_[pos_] == ',') {
                ++pos_;
                continue;
            }
            if (pos_ < n && buf_[pos_] == '\r') ++pos_;
            if (pos_ < n && buf_[pos_] == '\n') ++pos_;
            else if (pos_ < n) throw std::runtime_error("garbage after a quoted field");
            return true;
        }
    }

private:
    std::string& buf_;
    std::size_t pos_ = 0;
};

static std::int64_t parse_int(std::string_view s)
{
    if (s.empty()) throw std::runtime_error("empty number");
    std::int64_t v = 0;
    for (char c : s) {
        if (c < '0' || c > '9') throw std::runtime_error("bad integer");
        v = v * 10 + (c - '0');
    }
    return v;
}

// "123.45" -> 12345 cents, without going through floating point.
static std::int64_t parse_cents(std::string_view s)
{
    const auto dot = s.find('.');
    if (dot == std::string_view::npos || s.size() - dot != 3) throw std::runtime_error("bad price");
    return parse_int(s.substr(0, dot)) * 100 + parse_int(s.substr(dot + 1));
}

static std::string money(std::int64_t cents)
{
    char buf[32];
    std::snprintf(buf, sizeof buf, "%lld.%02d", static_cast<long long>(cents / 100), static_cast<int>(cents % 100));
    return buf;
}

struct Totals {
    std::int64_t rows = 0, quantity = 0, revenue = 0;
};

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: csv input.csv\n";
        return 1;
    }
    std::ifstream file(argv[1], std::ios::binary);
    if (!file) {
        std::cerr << "cannot open " << argv[1] << '\n';
        return 1;
    }
    std::string text{std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>()};

    try {
        CsvReader reader(text);
        std::vector<std::string_view> header, rec;
        if (!reader.next(header)) throw std::runtime_error("empty file");
        auto column = [&](std::string_view name) {
            for (std::size_t i = 0; i < header.size(); ++i)
                if (header[i] == name) return i;
            throw std::runtime_error("missing column " + std::string(name));
        };
        const std::size_t ci = column("category"), qi = column("quantity"), pi = column("unit_price");
        const std::size_t ui = column("customer"), mi = column("comment");

        std::int64_t rows = 0, multiline = 0;
        std::map<std::string_view, Totals> by_category;
        std::unordered_map<std::string_view, std::int64_t> by_customer;
        while (reader.next(rec)) {
            if (rec.size() != header.size()) throw std::runtime_error("record has the wrong number of fields");
            ++rows;
            if (rec[mi].find_first_of("\r\n") != std::string_view::npos) ++multiline;
            const std::int64_t qty = parse_int(rec[qi]);
            const std::int64_t revenue = qty * parse_cents(rec[pi]);
            Totals& t = by_category[rec[ci]];
            ++t.rows;
            t.quantity += qty;
            t.revenue += revenue;
            by_customer[rec[ui]] += revenue;
        }

        std::cout << "rows=" << rows << '\n' << "multiline=" << multiline << '\n';
        for (const auto& [name, t] : by_category)
            std::cout << name << '|' << t.rows << '|' << t.quantity << '|' << money(t.revenue) << '\n';
        const std::pair<const std::string_view, std::int64_t>* best = nullptr;
        for (const auto& entry : by_customer)
            if (!best || entry.second > best->second || (entry.second == best->second && entry.first < best->first))
                best = &entry;
        if (best) std::cout << "top_customer=" << best->first << '|' << money(best->second) << '\n';
    } catch (const std::exception& e) {
        std::cerr << "csv: " << e.what() << '\n';
        return 1;
    }
}
