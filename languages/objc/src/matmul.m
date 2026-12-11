// Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices; print trace and sum.
//
// Approach: each matrix is one flat buffer of doubles in row-major order (index = row * n + col),
// held in an NSMutableData. The loop order is i-k-j so the innermost loop walks rows of B and C
// sequentially (cache friendly); the arithmetic is the plain triple loop.
//
// Objective-C notes: Foundation has no numeric matrix type, so - as is idiomatic in Objective-C -
// the numeric kernel is C over buffers owned by Foundation objects. The LCG is a small C function
// with its state passed by pointer.

#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

/// Park-Miller "minimal standard" LCG shared by all languages (see tasks/README.md).
static int64_t lcgNext(int64_t *state)
{
    *state = (*state * 48271) % 2147483647;
    return *state;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: matmul n\n");
            return 1;
        }
        NSInteger n = (NSInteger)strtoll(argv[1], NULL, 10);
        NSUInteger bytes = (NSUInteger)(n * n) * sizeof(double);

        NSMutableData *aData = [NSMutableData dataWithLength:bytes];
        NSMutableData *bData = [NSMutableData dataWithLength:bytes];
        NSMutableData *cData = [NSMutableData dataWithLength:bytes];        // zero-filled
        double *a = [aData mutableBytes];
        double *b = [bData mutableBytes];
        double *c = [cData mutableBytes];

        // A first, then B, both from the same generator.
        int64_t state = 42;
        for (NSInteger i = 0; i < n * n; i++) a[i] = (double)lcgNext(&state) / 2147483647.0;
        for (NSInteger i = 0; i < n * n; i++) b[i] = (double)lcgNext(&state) / 2147483647.0;

        for (NSInteger i = 0; i < n; i++) {
            for (NSInteger k = 0; k < n; k++) {
                double aik = a[i * n + k];
                for (NSInteger j = 0; j < n; j++)
                    c[i * n + j] += aik * b[k * n + j];
            }
        }

        double trace = 0.0, sum = 0.0;
        for (NSInteger i = 0; i < n; i++) trace += c[i * n + i];
        for (NSInteger i = 0; i < n * n; i++) sum += c[i];

        printf("trace=%.6f\n", trace);
        printf("sum=%.6f\n", sum);
    }
    return 0;
}
