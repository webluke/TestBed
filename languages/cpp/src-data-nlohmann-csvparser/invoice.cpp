// Task: invoice - a month-end invoice run with exact integer money.
//
// Third-party variant: vincentlaucsb/csv-parser 5.9.1 (MIT, header-only) reads all five files
// (csv::CSVReader, explicit ',' / '"' / header row 0, built with CSV_ENABLE_THREADS=0 so it stays
// on one thread like every batch task). Its fields are string_views into the reader's current
// chunk, so keys and the text the invoices print later (customer names and regions, order ids,
// SKUs) are copied into std::string; numbers are parsed straight from the views.
//
// The money arithmetic is the standard-library version unchanged: every order line priced in
// std::int64_t ten-thousandths (gross4 = qty * price4, the discount rounded half-up to 1/10000,
// the amount half-up to cents), prices parsed as two integers around the dot with std::from_chars.
// Accepted lines are appended to their customer's std::vector (file order is kept); the invoices
// are written for the customers in ascending id order. Output is built in one std::string.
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

#include "csv.hpp"

namespace {

// Calls fn(fields) for every data row of a CSV file (the header row is skipped by the reader).
template <typename Fn> void for_each_row(const char* path, Fn fn)
{
    csv::CSVFormat format;
    format.delimiter(',').quote('"').header_row(0);
    csv::CSVReader reader(path, format);
    std::vector<std::string_view> fields;
    for (csv::CSVRow& row : reader) {
        fields.clear();
        for (std::size_t i = 0; i < row.size(); ++i) fields.push_back(row[i].get_sv());
        fn(fields);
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

// Lets the maps be looked up with a string_view field without building a std::string.
struct StrHash {
    using is_transparent = void;
    std::size_t operator()(std::string_view s) const noexcept { return std::hash<std::string_view>{}(s); }
};

struct Customer {
    std::string name, region;
};

struct Product {
    std::int64_t price4;
    char cls;                       // 'S' or 'R'
};

struct Line {
    std::string order_id, sku;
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
        std::unordered_map<std::string, Customer, StrHash, std::equal_to<>> customers;
        for_each_row(argv[1], [&](const auto& f) { customers[std::string(f.at(0))] = {std::string(f.at(1)), std::string(f.at(2))}; });
        std::unordered_map<std::string, Product, StrHash, std::equal_to<>> products;
        for_each_row(argv[2], [&](const auto& f) { products[std::string(f.at(0))] = {parse_price4(f.at(2)), f.at(3).at(0)}; });
        std::unordered_map<std::string, std::int64_t> rates;   // region + class, e.g. "DES"
        for_each_row(argv[4], [&](const auto& f) { rates[std::string(f.at(0)) + std::string(f.at(1))] = to_int(f.at(2)); });
        std::vector<std::pair<std::int64_t, std::int64_t>> tiers;   // (min_qty, bp), largest first
        for_each_row(argv[5], [&](const auto& f) { tiers.emplace_back(to_int(f.at(0)), to_int(f.at(1))); });
        std::sort(tiers.begin(), tiers.end(), std::greater<>());

        std::unordered_map<std::string, std::vector<Line>, StrHash, std::equal_to<>> lines;
        std::int64_t rejected = 0, accepted = 0;
        for_each_row(argv[3], [&](const auto& f) {
            auto product = products.find(f.at(3));
            std::int64_t qty = to_int(f.at(4));
            if (customers.find(f.at(2)) == customers.end() || product == products.end() || qty < 1 || qty > 999) {
                ++rejected;
                return;
            }
            std::int64_t bp = 0;
            for (auto [min_qty, tier_bp] : tiers)
                if (qty >= min_qty) { bp = tier_bp; break; }
            const std::int64_t gross4 = qty * product->second.price4;
            const std::int64_t discount4 = (gross4 * bp + 5000) / 10000;      // half-up to 1/10000
            const std::int64_t amount = (gross4 - discount4 + 50) / 100;        // half-up to cents
            auto list = lines.find(f.at(2));
            if (list == lines.end()) list = lines.emplace(std::string(f.at(2)), std::vector<Line>{}).first;
            list->second.push_back({std::string(f.at(0)), std::string(f.at(3)), qty, product->second.price4, bp, amount, product->second.cls});
            ++accepted;
        });

        std::vector<std::string_view> ids;
        ids.reserve(lines.size());
        for (const auto& [id, list] : lines) ids.push_back(id);
        std::sort(ids.begin(), ids.end());                 // string_view compares bytes

        std::string out;
        std::int64_t invoices = 0, g_sub = 0, g_tax = 0, largest_total = -1;
        std::string_view largest;
        for (std::string_view id : ids) {
            const Customer& c = customers.find(id)->second;
            ++invoices;
            out += "INVOICE|";
            put_int(out, invoices);
            ((out += '|') += id) += '|';
            (out += c.name) += '|';
            (out += c.region) += '\n';
            std::int64_t taxable_s = 0, taxable_r = 0;
            for (const Line& l : lines.find(id)->second) {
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
