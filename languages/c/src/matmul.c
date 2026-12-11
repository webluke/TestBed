/*
 * Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices of doubles.
 *
 * Approach: each matrix is one flat malloc'd array indexed [i*n + j] (C has no growable 2-D
 * array type, and a flat block is what C programmers use for cache-friendly matrices).
 * The loop order is i-k-j: the innermost loop walks one row of B and one row of C with stride 1,
 * which the compiler can vectorise at -O2/-O3 without any change to the arithmetic semantics.
 * The LCG product state * 48271 is below 2^47, so uint64_t arithmetic is exact.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#define LCG_MOD 2147483647u

static uint64_t lcg_state;

static uint64_t lcg_next(void)
{
    lcg_state = lcg_state * 48271u % LCG_MOD;
    return lcg_state;
}

static void fill(double *m, size_t count)
{
    for (size_t i = 0; i < count; i++)
        m[i] = (double)lcg_next() / 2147483647.0;
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: matmul n\n");
        return 1;
    }
    size_t n = (size_t)strtoull(argv[1], NULL, 10);
    size_t cells = n * n;

    double *a = malloc(cells * sizeof *a);
    double *b = malloc(cells * sizeof *b);
    double *c = calloc(cells, sizeof *c);          /* C starts at zero: we accumulate into it */
    if (!a || !b || !c) {
        fprintf(stderr, "out of memory\n");
        return 1;
    }

    lcg_state = 42;
    fill(a, cells);
    fill(b, cells);                                 /* same generator, continues after A */

    for (size_t i = 0; i < n; i++) {
        double *crow = c + i * n;
        for (size_t k = 0; k < n; k++) {
            double aik = a[i * n + k];
            const double *brow = b + k * n;
            for (size_t j = 0; j < n; j++)
                crow[j] += aik * brow[j];
        }
    }

    double trace = 0.0, sum = 0.0;
    for (size_t i = 0; i < n; i++) {
        trace += c[i * n + i];
        for (size_t j = 0; j < n; j++)
            sum += c[i * n + j];
    }

    printf("trace=%.6f\n", trace);
    printf("sum=%.6f\n", sum);
    free(a);
    free(b);
    free(c);
    return 0;
}
