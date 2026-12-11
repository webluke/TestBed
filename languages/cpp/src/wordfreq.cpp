// Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
//
// Approach: read the whole file into one std::string (sized up front with seekg/tellg),
// lower-case it in place, and count words in a std::unordered_map<std::string_view, int64_t>.
// The string_view keys point into the file buffer, so no per-word string is allocated (the
// buffer outlives the map). The distinct words
// are then copied into a vector and sorted with std::sort by count descending, then word
// ascending (string_view's operator< is a byte-wise comparison).
#include <algorithm>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <string>
#include <string_view>
#include <unordered_map>
#include <utility>
#include <vector>

static bool is_letter(char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
static char to_lower(char c) { return (c >= 'A' && c <= 'Z') ? static_cast<char>(c | 0x20) : c; }

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: wordfreq path\n";
        return 1;
    }
    std::ifstream file(argv[1], std::ios::binary);
    if (!file) {
        std::cerr << "cannot open " << argv[1] << '\n';
        return 1;
    }
    file.seekg(0, std::ios::end);
    std::string text(static_cast<std::size_t>(file.tellg()), '\0');
    file.seekg(0, std::ios::beg);
    file.read(text.data(), static_cast<std::streamsize>(text.size()));
    std::transform(text.begin(), text.end(), text.begin(), to_lower);

    std::unordered_map<std::string_view, std::int64_t> counts;
    std::int64_t total = 0;
    const std::size_t size = text.size();
    for (std::size_t i = 0; i < size;) {
        while (i < size && !is_letter(text[i])) ++i;
        const std::size_t start = i;
        while (i < size && is_letter(text[i])) ++i;
        if (i > start) {
            ++counts[std::string_view(text).substr(start, i - start)];
            ++total;
        }
    }

    std::vector<std::pair<std::string_view, std::int64_t>> sorted(counts.begin(), counts.end());
    std::sort(sorted.begin(), sorted.end(), [](const auto& a, const auto& b) {
        return a.second != b.second ? a.second > b.second : a.first < b.first;
    });

    std::cout << "total=" << total << '\n' << "unique=" << counts.size() << '\n';
    for (std::size_t k = 0; k < sorted.size() && k < 10; ++k)
        std::cout << sorted[k].first << ' ' << sorted[k].second << '\n';
}
