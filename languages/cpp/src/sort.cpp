// Task: sort - generate N LCG integers into a std::vector, sort with std::sort, print statistics.
//
// std::sort (introsort) is a template, so the comparison is inlined - unlike C's qsort, which
// calls a comparator through a function pointer. Every LCG value is below 2^31, so the vector
// holds std::int32_t. reserve() is the idiomatic thing to do when the final size is known.
#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <vector>

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: sort N\n";
        return 1;
    }
    const std::size_t n = std::strtoull(argv[1], nullptr, 10);

    std::vector<std::int32_t> values;
    values.reserve(n);
    std::uint64_t state = 12345;
    for (std::size_t i = 0; i < n; ++i) {
        state = state * 48271 % 2147483647;
        values.push_back(static_cast<std::int32_t>(state));
    }

    std::sort(values.begin(), values.end());

    std::int64_t checksum = 0;
    for (std::size_t i = 0; i < n; ++i)
        checksum += static_cast<std::int64_t>(values[i] % 1000) * static_cast<std::int64_t>(i % 1000);

    std::cout << "min=" << values.front() << '\n'
              << "max=" << values.back() << '\n'
              << "median=" << values[n / 2] << '\n'
              << "checksum=" << checksum << '\n';
}
