// Task: primes - Sieve of Eratosthenes up to N; print the count, sum and largest prime.
//
// Approach: one byte per number in an NSMutableData buffer (zero-filled by Foundation, so
// 0 = "still prime" and 1 = "composite"). For every i with i*i <= N that is still prime, the
// multiples i*i, i*i+i, ... are marked. A final pass collects count, sum and the last prime.
//
// Objective-C notes: Foundation owns the memory (NSMutableData); the hot loops are plain C over
// its -mutableBytes pointer, the usual way to do numeric work in Objective-C. NSInteger is 64-bit
// on the 64-bit platforms this runs on, so the sum (~1.2e13 for the default size) fits.

#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: primes N\n");
            return 1;
        }
        NSInteger n = (NSInteger)strtoll(argv[1], NULL, 10);

        NSMutableData *flags = [NSMutableData dataWithLength:(NSUInteger)(n + 1)];
        uint8_t *composite = [flags mutableBytes];
        composite[0] = 1;
        if (n >= 1) composite[1] = 1;

        for (NSInteger i = 2; i * i <= n; i++) {
            if (!composite[i]) {
                for (NSInteger multiple = i * i; multiple <= n; multiple += i)
                    composite[multiple] = 1;
            }
        }

        NSInteger count = 0, sum = 0, last = 0;
        for (NSInteger i = 2; i <= n; i++) {
            if (!composite[i]) {
                count++;
                sum += i;
                last = i;
            }
        }

        printf("count=%ld\n", (long)count);
        printf("sum=%ld\n", (long)sum);
        printf("last=%ld\n", (long)last);
    }
    return 0;
}
