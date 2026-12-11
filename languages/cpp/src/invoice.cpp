// Task: invoice - a month-end invoice run with exact integer money.
//
// The five inputs are unquoted comma-separated files, so each is read whole into a std::string
// and split on '\n' and ',' into std::string_view fields (no copies). Customers and products go
// into std::unordered_map<std::string_view, ...> that point into those buffers; tax rates are a
// map keyed by region + class, the discount tiers a vector sorted by min_qty descending. Every
// order line is priced in std::int64_t ten-thousandths: gross4 = qty * price4, the discount rounded
// half-up to 1/10000, the amount rounded half-up to cents. Prices are parsed as two integers around
// the dot with std::from_chars, never through a floating-point type.
//
// Grouping: accepted lines are appended to their customer's std::vector (file order is kept);
// the invoices are then written for the customers in ascending id order (std::sort of the ids
// that have lines). Output text is built in one std::string with std::to_chars and written with
// a single write.
#include <algorithm>
#include <charconv>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace {

std::string read_file(const char* path)
{
    std::ifstream in(path, std::ios::binary);
    if (!in) throw std::runtime_error(std::string("cannot open ") + path);
    return {std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()};
}

// Calls fn(fields) for every data row of a comma-separated text (the header line is skipped).
template <typename Fn> void for_each_row(std::string_view text, Fn fn)
{
    std::vector<std::string_view> fields;
    std::size_t pos = text.find('\n');
    pos = pos == std::string_view::npos ? text.size() : pos + 1;
    while (pos < text.size()) {
        std::size_t end = text.find('\n', pos);
        if (end == std::string_view::npos) end = text.size();
        std::string_view line = text.substr(pos, end - pos);
        fields.clear();
        for (std::size_t start = 0;;) {
            std::size_t comma = line.find(',', start);
            fields.push_back(line.substr(start, comma == std::string_view::npos ? std::string_view::npos : comma - start));
            if (comma == std::string_view::npos) break;
            start = comma + 1;
        }
        fn(fields);
        pos = end + 1;
    }
}

// A decimal integer field; -1 if it is not all digits.
std::int64_t to_int(std::string_view s)
{
    std::int64_t v = 0;
    auto [p, ec] = std::from_chars(s.data(), s.data() + s.size(), v);
    if (s.empty() || ec != std::errc() || p != s.data() + s.size() || s[0] == '-') return -1;
    return v;
}

// "1907.4015" -> 19074015 ten-thousandths, without floating point.
std::int64_t parse_price4(std::string_view s)
{
    std::size_t dot = s.find('.');
    if (dot == std::string_view::npos || s.size() - dot != 5) throw std::runtime_error("bad unit price");
    std::int64_t whole = to_int(s.substr(0, dot)), frac = to_int(s.substr(dot + 1));
    if (whole < 0 || frac < 0) throw std::runtime_error("bad unit price");
    return whole * 10000 + frac;
}

struct Customer {
    std::string_view name, region;
};

struct Product {
    std::int64_t price4;
    char cls;                       // 'S' or 'R'
};

struct Line {
    std::string_view order_id, sku;
    std::int64_t qty, price4, bp, amount;   // amount in cents
    char cls;
};

void put_int(std::string& out, std::int64_t v)
{
    char buf[24];
    auto [end, ec] = std::to_chars(buf, buf + sizeof buf, v);
    out.append(buf, end);
}

// v / scale "." v % scale with `digits` fraction digits (scale = 10^digits); v >= 0.
void put_fixed(std::string& out, std::int64_t v, std::int64_t scale, int digits)
{
    put_int(out, v / scale);
    out += '.';
    std::int64_t frac = v % scale;
    std::size_t at = out.size();
    out.append(std::size_t(digits), '0');
    for (int i = digits - 1; i >= 0; --i, frac /= 10) out[at + std::size_t(i)] = char('0' + frac % 10);
}

void put_cents(std::string& out, std::int64_t c) { put_fixed(out, c, 100, 2); }

std::string cents(std::int64_t c)
{
    std::string s;
    put_cents(s, c);
    return s;
}

} // namespace

int main(int argc, char** argv)
{
    if (argc < 7) {
        std::cerr << "usage: invoice customers.csv products.csv orders.csv tax.csv discounts.csv output\n";
        return 2;
    }
    try {
        const std::string customers_text = read_file(argv[1]), products_text = read_file(argv[2]),
                          orders_text = read_file(argv[3]), tax_text = read_file(argv[4]),
                          discounts_text = read_file(argv[5]);

        std::unordered_map<std::string_view, Customer> customers;
        for_each_row(customers_text, [&](const auto& f) { customers[f.at(0)] = {f.at(1), f.at(2)}; });
        std::unordered_map<std::string_view, Product> products;
        products.reserve(std::count(products_text.begin(), products_text.end(), '\n'));
        for_each_row(products_text, [&](const auto& f) { products[f.at(0)] = {parse_price4(f.at(2)), f.at(3).at(0)}; });
        std::unordered_map<std::string, std::int64_t> rates;   // region + class, e.g. "DES"
        for_each_row(tax_text, [&](const auto& f) { rates[std::string(f.at(0)) + std::string(f.at(1))] = to_int(f.at(2)); });
        std::vector<std::pair<std::int64_t, std::int64_t>> tiers;   // (min_qty, bp), largest first
        for_each_row(discounts_text, [&](const auto& f) { tiers.emplace_back(to_int(f.at(0)), to_int(f.at(1))); });
        std::sort(tiers.begin(), tiers.end(), std::greater<>());

        std::unordered_map<std::string_view, std::vector<Line>> lines;
        std::int64_t rejected = 0, accepted = 0;
        for_each_row(orders_text, [&](const auto& f) {
            auto product = products.find(f.at(3));
            std::int64_t qty = to_int(f.at(4));
            if (!customers.count(f.at(2)) || product == products.end() || qty < 1 || qty > 999) {
                ++rejected;
                return;
            }
            std::int64_t bp = 0;
            for (auto [min_qty, tier_bp] : tiers)
                if (qty >= min_qty) { bp = tier_bp; break; }
            const std::int64_t gross4 = qty * product->second.price4;
            const std::int64_t discount4 = (gross4 * bp + 5000) / 10000;      // half-up to 1/10000
            const std::int64_t amount = (gross4 - discount4 + 50) / 100;        // half-up to cents
            lines[f.at(2)].push_back({f.at(0), f.at(3), qty, product->second.price4, bp, amount, product->second.cls});
            ++accepted;
        });

        std::vector<std::string_view> ids;
        ids.reserve(lines.size());
        for (const auto& [id, list] : lines) ids.push_back(id);
        std::sort(ids.begin(), ids.end());                 // string_view compares bytes

        std::string out;
        out.reserve(orders_text.size() + orders_text.size() / 2);
        std::int64_t invoices = 0, g_sub = 0, g_tax = 0, largest_total = -1;
        std::string_view largest;
        for (std::string_view id : ids) {
            const Customer& c = customers.at(id);
            ++invoices;
            out += "INVOICE|";
            put_int(out, invoices);
            ((out += '|') += id) += '|';
            (out += c.name) += '|';
            (out += c.region) += '\n';
            std::int64_t taxable_s = 0, taxable_r = 0;
            for (const Line& l : lines.at(id)) {
                out += "LINE|";
                ((out += l.order_id) += '|') += l.sku;
                out += '|';
                put_int(out, l.qty);
                out += '|';
                put_fixed(out, l.price4, 10000, 4);
                out += '|';
                put_int(out, l.bp);
                out += '|';
                put_cents(out, l.amount);
                out += '\n';
                (l.cls == 'S' ? taxable_s : taxable_r) += l.amount;
            }
            const std::string region(c.region);
            const std::int64_t rate_s = rates.at(region + "S"), rate_r = rates.at(region + "R");
            const std::int64_t tax_s = (taxable_s * rate_s + 5000) / 10000, tax_r = (taxable_r * rate_r + 5000) / 10000;
            const std::int64_t subtotal = taxable_s + taxable_r, total = subtotal + tax_s + tax_r;
            out += "SUBTOTAL|";
            put_cents(out, subtotal);
            out += "\nTAX|S|";
            put_int(out, rate_s);
            out += '|';
            put_cents(out, taxable_s);
            out += '|';
            put_cents(out, tax_s);
            out += "\nTAX|R|";
            put_int(out, rate_r);
            out += '|';
            put_cents(out, taxable_r);
            out += '|';
            put_cents(out, tax_r);
            out += "\nTOTAL|";
            put_cents(out, total);
            out += "\nEND\n";
            g_sub += subtotal;
            g_tax += tax_s + tax_r;
            if (total > largest_total) {                   // ascending ids: the first one wins ties
                largest_total = total;
                largest = id;
            }
        }
        out += "GRAND|";
        put_int(out, invoices);
        out += '|';
        put_int(out, accepted);
        out += '|';
        put_cents(out, g_sub);
        out += '|';
        put_cents(out, g_tax);
        out += '|';
        put_cents(out, g_sub + g_tax);
        out += '\n';

        std::ofstream file(argv[6], std::ios::binary);
        file.write(out.data(), std::streamsize(out.size()));
        if (!file.flush()) throw std::runtime_error("cannot write the output file");

        std::string summary = "customers=" + std::to_string(customers.size()) + "\ninvoices=" + std::to_string(invoices) +
                              "\nlines=" + std::to_string(accepted) + "\nrejected=" + std::to_string(rejected) +
                              "\nsubtotal=" + cents(g_sub) + "\ntax=" + cents(g_tax) + "\ntotal=" + cents(g_sub + g_tax) +
                              "\nlargest=" + std::string(largest) + "|" + (largest_total < 0 ? "" : cents(largest_total)) + "\n";
        std::fwrite(summary.data(), 1, summary.size(), stdout);
    } catch (const std::exception& e) {
        std::cerr << "invoice: " << e.what() << '\n';
        return 1;
    }
    return 0;
}
