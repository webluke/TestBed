// Task: fswalk - walk a directory tree and report counts, sizes, depth and bytes per extension.
//
// Uses std::filesystem::recursive_directory_iterator (C++17). It does not follow directory
// symlinks by default, and depth() + 1 is the spec's depth. Names come from
// path::filename().u8string(), which is UTF-8 on every OS (on Windows the library uses the
// wide-character API, so non-ASCII names work). A folder is empty if std::filesystem::is_empty
// says so. The extension rule is the spec's (std::filesystem's extension() differs for names
// that end with '.'); ASCII letters are lower-cased. The relative path of the largest file is
// only built when a new largest file is found.
#include <algorithm>
#include <cstdint>
#include <filesystem>
#include <iostream>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace fs = std::filesystem;

static std::string to_string(const std::u8string& s) { return {reinterpret_cast<const char*>(s.data()), s.size()}; }

static std::string extension(std::string_view name)
{
    const auto dot = name.rfind('.');
    if (dot == std::string_view::npos || dot == 0 || dot == name.size() - 1) return "(none)";
    std::string ext(name.substr(dot + 1));
    for (char& c : ext)
        if (c >= 'A' && c <= 'Z') c = static_cast<char>(c | 0x20);
    return ext;
}

struct ExtTotals {
    std::int64_t files = 0, bytes = 0;
};

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: fswalk root\n";
        return 1;
    }
    const fs::path root(argv[1]);
    std::int64_t dirs = 0, files = 0, total = 0, empty = 0, non_ascii = 0;
    int max_depth = 0;
    std::string largest;
    std::int64_t largest_size = -1;
    std::unordered_map<std::string, ExtTotals> by_ext;

    try {
        for (auto it = fs::recursive_directory_iterator(root); it != fs::recursive_directory_iterator(); ++it) {
            const fs::directory_entry& entry = *it;
            const std::string name = to_string(entry.path().filename().u8string());
            max_depth = std::max(max_depth, it.depth() + 1);
            if (std::any_of(name.begin(), name.end(), [](char c) { return static_cast<unsigned char>(c) >= 0x80; }))
                ++non_ascii;
            if (entry.is_directory() && !entry.is_symlink()) {
                ++dirs;
                if (fs::is_empty(entry.path())) ++empty;
            } else {
                const auto size = static_cast<std::int64_t>(entry.file_size());
                ++files;
                total += size;
                ExtTotals& e = by_ext[extension(name)];
                ++e.files;
                e.bytes += size;
                if (size > largest_size) {
                    largest_size = size;
                    largest = to_string(entry.path().lexically_relative(root).generic_u8string());
                }
            }
        }
    } catch (const fs::filesystem_error& e) {
        std::cerr << "fswalk: " << e.what() << '\n';
        return 1;
    }

    std::vector<std::pair<std::string, ExtTotals>> exts(by_ext.begin(), by_ext.end());
    std::sort(exts.begin(), exts.end(), [](const auto& a, const auto& b) {
        return a.second.bytes != b.second.bytes ? a.second.bytes > b.second.bytes : a.first < b.first;
    });

    std::cout << "dirs=" << dirs << "\nfiles=" << files << "\nbytes=" << total << "\nempty_dirs=" << empty
              << "\nnon_ascii=" << non_ascii << "\nmax_depth=" << max_depth << "\nlargest=" << largest << ' '
              << largest_size << '\n';
    for (std::size_t i = 0; i < exts.size() && i < 10; ++i)
        std::cout << "ext=" << exts[i].first << ' ' << exts[i].second.files << ' ' << exts[i].second.bytes << '\n';
}
