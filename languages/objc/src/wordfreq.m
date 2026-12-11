// Task: wordfreq - count lower-cased ASCII words in a text file and print the 10 most frequent.
//
// Approach: read the whole file into an NSData, lower-case a mutable copy of the bytes in place,
// then scan for maximal runs of a-z. Each run becomes an NSString that is added to an
// NSCountedSet, Foundation's counting hash set. The distinct words are sorted by (count
// descending, word ascending) with -sortedArrayUsingFunction:context: and the first 10 printed.
//
// Objective-C notes: the byte scanning is C over the NSData buffer, the idiomatic way to handle
// raw ASCII. Words are compared with NSLiteralSearch, which compares character by character and
// equals byte order for ASCII. A C comparison function (not a block) is used so the code also
// builds where blocks are unavailable (some GNUstep setups). The file builds both with ARC
// (macOS) and with manual reference counting (GNUstep with the GCC runtime): the only object
// created with alloc/init in the hot loop is released through BENCH_RELEASE, a no-op under ARC.

#import <Foundation/Foundation.h>
#include <stdio.h>

#ifndef __has_feature
#define __has_feature(x) 0
#endif
#if __has_feature(objc_arc)
#define BENCH_RELEASE(obj) ((void)0)
#else
#define BENCH_RELEASE(obj) [(obj) release]
#endif

/// Orders words by count (descending), then by the word itself (ascending).
static NSInteger compareByCountThenWord(id a, id b, void *context)
{
    NSCountedSet *counts = (__bridge NSCountedSet *)context;
    NSUInteger countA = [counts countForObject:a];
    NSUInteger countB = [counts countForObject:b];
    if (countA != countB) return countA > countB ? NSOrderedAscending : NSOrderedDescending;
    return [(NSString *)a compare:(NSString *)b options:NSLiteralSearch];
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: wordfreq path\n");
            return 1;
        }
        NSData *file = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
        if (file == nil) {
            fprintf(stderr, "cannot read %s\n", argv[1]);
            return 1;
        }

        // ASCII lower-casing in place: 'A'..'Z' -> 'a'..'z'; every other byte is left alone.
        NSMutableData *lowered = [NSMutableData dataWithData:file];
        uint8_t *text = [lowered mutableBytes];
        NSUInteger length = [lowered length];
        for (NSUInteger i = 0; i < length; i++)
            if (text[i] >= 'A' && text[i] <= 'Z') text[i] += 'a' - 'A';

        NSCountedSet *counts = [NSCountedSet set];
        NSUInteger total = 0;
        NSUInteger i = 0;
        while (i < length) {
            if (text[i] < 'a' || text[i] > 'z') {
                i++;
                continue;
            }
            NSUInteger start = i;
            while (i < length && text[i] >= 'a' && text[i] <= 'z') i++;
            NSString *word = [[NSString alloc] initWithBytes:text + start
                                                      length:i - start
                                                    encoding:NSASCIIStringEncoding];
            [counts addObject:word];
            BENCH_RELEASE(word);
            total++;
        }

        NSArray *sorted = [[counts allObjects] sortedArrayUsingFunction:compareByCountThenWord
                                                                context:(__bridge void *)counts];

        printf("total=%lu\n", (unsigned long)total);
        printf("unique=%lu\n", (unsigned long)[counts count]);
        NSUInteger top = [sorted count] < 10 ? [sorted count] : 10;
        for (NSUInteger k = 0; k < top; k++) {
            NSString *word = [sorted objectAtIndex:k];
            printf("%s %lu\n", [word UTF8String], (unsigned long)[counts countForObject:word]);
        }
    }
    return 0;
}
