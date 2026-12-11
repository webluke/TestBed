/*
 * Task: sort - generate N LCG integers, sort them with the C standard library's qsort(), and
 * print min / max / median / checksum.
 *
 * C has no growable list type, so (as the spec allows) the values go into a plain malloc'd array
 * of N int32_t (every LCG value is below 2^31). qsort() calls the comparator through a function
 * pointer for every comparison, which is part of what this task measures for C.
 * The comparator uses (a > b) - (a < b) rather than a - b, which could overflow.
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static int compare_int32(const void *pa, const void *pb)
{
    int32_t a = *(const int32_t *)pa;
    int32_t b = *(const int32_t *)pb;
    return (a > b) - (a < b);
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: sort N\n");
        return 1;
    }
    size_t n = (size_t)strtoull(argv[1], NULL, 10);

    int32_t *values = malloc(n * sizeof *values);
    if (!values) {
        fprintf(stderr, "out of memory\n");
        return 1;
    }

    uint64_t state = 12345;
    for (size_t i = 0; i < n; i++) {
        state = state * 48271u % 2147483647u;
        values[i] = (int32_t)state;
    }

    qsort(values, n, sizeof *values, compare_int32);

    int64_t checksum = 0;
    for (size_t i = 0; i < n; i++)
        checksum += (int64_t)(values[i] % 1000) * (int64_t)(i % 1000);

    printf("min=%" PRId32 "\n", values[0]);
    printf("max=%" PRId32 "\n", values[n - 1]);
    printf("median=%" PRId32 "\n", values[n / 2]);
    printf("checksum=%" PRId64 "\n", checksum);
    free(values);
    return 0;
}
