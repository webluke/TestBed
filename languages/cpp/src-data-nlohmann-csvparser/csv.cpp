// Task: csv - parse an RFC 4180 file and total revenue per category and per customer.
//
// Third-party variant: vincentlaucsb/csv-parser 5.9.1 (MIT, header-only) reads the file:
// csv::CSVReader with an explicit RFC 4180 format (delimiter ',', quote '"', header row 0; no
// delimiter guessing), so quoted fields with commas, line breaks and doubled quotes come back
// un-escaped, and CRLF record ends are handled by the library. It is built with
// CSV_ENABLE_THREADS=0: the library's default reads ahead on a second thread, and no batch task
// in this benchmark runs on more than one thread.
//
// Fields are csv::string_views into the reader's current chunk, so the map keys are copied into
// std::string. Money is exact integer cents (std::int64_t); categories go into a std::map (sorted
// in byte order), customers into a std::unordered_map, as in the standard-library version.
#include <cstdint>
#include <cstdio>
#include <iostream>
#include <map>
#include <stdexcept>
#include <string>
#include <string_view>
#include <unordered_map>

#include "csv.hpp"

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
    try {
        csv::CSVFormat format;
        format.delimiter(',').quote('"').header_row(0);
        csv::CSVReader reader(argv[1], format);
        auto column = [&](const char* name) {
            int i = reader.index_of(name);
            if (i < 0) throw std::runtime_error(std::string("missing column ") + name);
            return static_cast<std::size_t>(i);
        };
        const std::size_t ci = column("category"), qi = column("quantity"), pi = column("unit_price");
        const std::size_t ui = column("customer"), mi = column("comment");
        const std::size_t ncols = reader.get_col_names().size();

        std::int64_t rows = 0, multiline = 0;
        std::map<std::string, Totals, std::less<>> by_category;
        std::unordered_map<std::string, std::int64_t> by_customer;
        for (csv::CSVRow& rec : reader) {
            if (rec.size() != ncols) throw std::runtime_error("record has the wrong number of fields");
            ++rows;
            const std::string_view comment = rec[mi].get_sv();
            if (comment.find_first_of("\r\n") != std::string_view::npos) ++multiline;
            const std::int64_t qty = parse_int(rec[qi].get_sv());
            const std::int64_t revenue = qty * parse_cents(rec[pi].get_sv());
            const std::string_view category = rec[ci].get_sv();
            auto it = by_category.find(category);
            if (it == by_category.end()) it = by_category.emplace(std::string(category), Totals{}).first;
            Totals& t = it->second;
            ++t.rows;
            t.quantity += qty;
            t.revenue += revenue;
            by_customer[std::string(rec[ui].get_sv())] += revenue;
        }

        std::cout << "rows=" << rows << '\n' << "multiline=" << multiline << '\n';
        for (const auto& [name, t] : by_category)
            std::cout << name << '|' << t.rows << '|' << t.quantity << '|' << money(t.revenue) << '\n';
        const std::pair<const std::string, std::int64_t>* best = nullptr;
        for (const auto& entry : by_customer)
            if (!best || entry.second > best->second || (entry.second == best->second && entry.first < best->first))
                best = &entry;
        if (best) std::cout << "top_customer=" << best->first << '|' << money(best->second) << '\n';
    } catch (const std::exception& e) {
        std::cerr << "csv: " << e.what() << '\n';
        return 1;
    }
}
