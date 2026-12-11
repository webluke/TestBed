// Task: log-analyzer - web access log analysis (combined log format + response time).
//
// The log is streamed line by line with std::getline over an std::ifstream, and every line is
// matched against the spec's expression with the standard library's regular expression engine,
// std::regex (ECMAScript grammar, compiled once with the optimize flag) and std::regex_match, which
// must match the whole line, so no anchors are needed. Lines that don't match, or whose month name
// is not a real month, are malformed.
//
// C++ notes: std::regex is a backtracking engine and known to be slow in every major standard
// library (libstdc++, libc++, MSVC STL); it is used here anyway because the spec asks for the
// standard engine where one exists, and its cost is part of what this task measures. The
// sub-matches give the fields; the containers are std::unordered_set (client IPs),
// std::map (hours, sorted by key for the output) and std::unordered_map from URL to a
// std::vector of response times, sorted for the nearest-rank p95.
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <map>
#include <regex>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace {

const std::regex kLine(
    R"re((\d{1,3}(?:\.\d{1,3}){3}) - (\S+) \[(\d{2})/([A-Z][a-z]{2})/(\d{4}):(\d{2}):(\d{2}):(\d{2}) ([+-]\d{4})\] )re"
    R"re("([A-Z]+) (\S+) (HTTP/\d\.\d)" ([1-5]\d\d) (\d+|-) "([^"]*)" "([^"]*)" (\d+))re",
    std::regex::ECMAScript | std::regex::optimize);

constexpr std::string_view kMonths = "JanFebMarAprMayJunJulAugSepOctNovDec";

// count / total as a percentage with two decimals, rounded half-up in integers.
std::string pct(std::int64_t count, std::int64_t total)
{
    std::int64_t h = total ? (count * 20000 + total) / (2 * total) : 0;
    std::string frac = std::to_string(h % 100);
    return std::to_string(h / 100) + "." + (frac.size() < 2 ? "0" : "") + frac;
}

} // namespace

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: log-analyzer access.log\n";
        return 2;
    }
    std::ifstream in(argv[1], std::ios::binary);
    if (!in) {
        std::cerr << "log-analyzer: cannot open " << argv[1] << '\n';
        return 1;
    }

    std::int64_t lines = 0, malformed = 0, total_bytes = 0;
    std::array<std::int64_t, 6> status{};
    std::unordered_set<std::string> ips;
    std::map<std::string, std::int64_t> hours;
    std::unordered_map<std::string, std::vector<std::int64_t>> times;
    std::string line;
    std::smatch m;
    while (std::getline(in, line)) {
        ++lines;
        std::size_t month = std::string_view::npos;
        if (std::regex_match(line, m, kLine)) {
            const std::string mon = m.str(4);
            std::size_t at = kMonths.find(mon);
            if (at % 3 == 0) month = at / 3 + 1;   // npos % 3 != 0
        }
        if (month == std::string_view::npos) {
            ++malformed;
            continue;
        }
        ips.insert(m.str(1));
        ++status[std::size_t(m.str(13)[0] - '0')];
        if (m.str(14) != "-") total_bytes += std::stoll(m.str(14));
        std::string key = m.str(5) + "-" + (month < 10 ? "0" : "") + std::to_string(month) + "-" + m.str(3) + "T" + m.str(6);
        ++hours[key];
        const std::string target = m.str(11);
        times[target.substr(0, target.find('?'))].push_back(std::stoll(m.str(17)));
    }

    const std::int64_t requests = lines - malformed;
    std::string out = "lines=" + std::to_string(lines) + "\nrequests=" + std::to_string(requests) +
                      "\nmalformed=" + std::to_string(malformed) + "\nunique_ips=" + std::to_string(ips.size()) +
                      "\nbytes=" + std::to_string(total_bytes) + "\n";
    for (int c = 1; c <= 5; ++c)
        out += "status " + std::to_string(c) + "xx " + std::to_string(status[std::size_t(c)]) + " " +
               pct(status[std::size_t(c)], requests) + "\n";
    for (const auto& [key, count] : hours) out += "hour " + key + " " + std::to_string(count) + "\n";

    struct Url {
        std::string_view url;
        std::size_t count;
        std::int64_t p95;
    };
    std::vector<Url> urls;
    for (auto& [url, ts] : times) urls.push_back({url, ts.size(), 0});
    std::sort(urls.begin(), urls.end(), [](const Url& a, const Url& b) {
        return a.count != b.count ? a.count > b.count : a.url < b.url;
    });
    for (std::size_t i = 0; i < urls.size() && i < 10; ++i)
        out += "top_count " + std::to_string(i + 1) + " " + std::to_string(urls[i].count) + " " + std::string(urls[i].url) + "\n";

    std::vector<Url> p95;
    for (auto& [url, ts] : times) {
        if (ts.size() < 20) continue;
        std::sort(ts.begin(), ts.end());
        p95.push_back({url, ts.size(), ts[(95 * ts.size() + 99) / 100 - 1]});   // nearest rank: ceil(0.95 n)
    }
    std::sort(p95.begin(), p95.end(), [](const Url& a, const Url& b) {
        return a.p95 != b.p95 ? a.p95 > b.p95 : a.url < b.url;
    });
    for (std::size_t i = 0; i < p95.size() && i < 10; ++i)
        out += "top_p95 " + std::to_string(i + 1) + " " + std::to_string(p95[i].p95) + " " + std::to_string(p95[i].count) +
               " " + std::string(p95[i].url) + "\n";
    std::fwrite(out.data(), 1, out.size(), stdout);
    return 0;
}
