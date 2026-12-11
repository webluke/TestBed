// Task: sort - generate N LCG integers into an NSMutableArray, sort with Foundation, print stats.
//
// Approach: each value is boxed in an NSNumber and appended to an NSMutableArray (Foundation's
// growable list). The array is sorted in place with -sortUsingSelector:@selector(compare:), the
// standard Foundation sort, then read back for min, max, median and the checksum.
//
// Objective-C notes: Foundation collections hold objects only, so the integers are boxed. That
// boxing cost is a real property of idiomatic Objective-C collection code (on Apple platforms
// small NSNumbers are tagged pointers and need no allocation). -sortUsingSelector: is used
// instead of the block-based -sortUsingComparator: so the code also builds with GNUstep setups
// that lack blocks support.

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
            fprintf(stderr, "usage: sort N\n");
            return 1;
        }
        NSUInteger n = (NSUInteger)strtoull(argv[1], NULL, 10);

        NSMutableArray *values = [NSMutableArray array];
        int64_t state = 12345;
        @autoreleasepool {                       // drains the temporary NSNumber references
            for (NSUInteger i = 0; i < n; i++)
                [values addObject:[NSNumber numberWithLongLong:lcgNext(&state)]];
        }
        [values sortUsingSelector:@selector(compare:)];

        long long checksum = 0;
        for (NSUInteger i = 0; i < n; i++) {
            long long v = [[values objectAtIndex:i] longLongValue];
            checksum += (v % 1000) * (long long)(i % 1000);
        }

        printf("min=%lld\n", [[values objectAtIndex:0] longLongValue]);
        printf("max=%lld\n", [[values objectAtIndex:n - 1] longLongValue]);
        printf("median=%lld\n", [[values objectAtIndex:n / 2] longLongValue]);
        printf("checksum=%lld\n", checksum);
    }
    return 0;
}
