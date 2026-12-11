// Task: primes - Sieve of Eratosthenes up to N.
//
// Approach: a std::vector<std::uint8_t> of N+1 flags, crossing out multiples from i*i, then one
// pass to count, sum and find the largest prime. std::vector<bool> is deliberately avoided: it is
// a bit-packed proxy container whose per-element access is slower and less idiomatic to reason
// about. The sum needs 64 bits (about 1.2e13 for N = 20,000,000).
#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <vector>

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::cerr << "usage: primes N\n";
        return 1;
    }
    const std::size_t n = std::strtoull(argv[1], nullptr, 10);

    std::vector<std::uint8_t> is_prime(n + 1, 1);
    is_prime[0] = 0;
    if (n >= 1) is_prime[1] = 0;

    for (std::size_t i = 2; i * i <= n; ++i) {
        if (!is_prime[i]) continue;
        for (std::size_t j = i * i; j <= n; j += i) is_prime[j] = 0;
    }

    std::int64_t count = 0, sum = 0, last = 0;
    for (std::size_t i = 2; i <= n; ++i) {
        if (is_prime[i]) {
            ++count;
            sum += static_cast<std::int64_t>(i);
            last = static_cast<std::int64_t>(i);
        }
    }

    std::cout << "count=" << count << '\n' << "sum=" << sum << '\n' << "last=" << last << '\n';
}
