/*
 * Task: primes - Sieve of Eratosthenes up to N.
 *
 * Approach: one byte per number (malloc'd, set with memset), the classic sieve starting each
 * crossing-out run at i*i, then one pass to count, sum and find the largest prime.
 * The sum needs 64 bits (about 1.2e13 for N = 20,000,000), so it is an int64_t printed with
 * PRId64, which works on glibc, macOS and the Windows UCRT/MSVC runtimes alike.
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: primes N\n");
        return 1;
    }
    size_t n = (size_t)strtoull(argv[1], NULL, 10);

    unsigned char *is_prime = malloc(n + 1);
    if (!is_prime) {
        fprintf(stderr, "out of memory\n");
        return 1;
    }
    memset(is_prime, 1, n + 1);
    is_prime[0] = 0;
    if (n >= 1)
        is_prime[1] = 0;

    for (size_t i = 2; i * i <= n; i++) {
        if (is_prime[i]) {
            for (size_t j = i * i; j <= n; j += i)
                is_prime[j] = 0;
        }
    }

    int64_t count = 0, sum = 0, last = 0;
    for (size_t i = 2; i <= n; i++) {
        if (is_prime[i]) {
            count++;
            sum += (int64_t)i;
            last = (int64_t)i;
        }
    }
    free(is_prime);

    printf("count=%" PRId64 "\n", count);
    printf("sum=%" PRId64 "\n", sum);
    printf("last=%" PRId64 "\n", last);
    return 0;
}
