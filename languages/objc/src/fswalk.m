// Task: fswalk - walk a directory tree recursively and report counts, sizes, empty folders,
// non-ASCII names, the deepest level and bytes per file extension.
//
// Approach: Foundation's NSDirectoryEnumerator (-[NSFileManager enumeratorAtPath:]) walks the tree
// without following symbolic links and yields each entry's path relative to the root, with "/"
// separators. -fileAttributes gives the current entry's type and size from the enumerator's own
// lstat, so no extra lookup is needed. Depth is the number of path components. A folder is empty
// when no entry has it as its parent, which is tracked with an NSMutableSet of parent paths.
// Per-extension totals are a small NSObject subclass in an NSMutableDictionary.
//
// Objective-C notes: "non-ASCII" is checked on the UTF-8 bytes of the name (-UTF8String). The
// extension is found by hand (the last '.', not the first character, not the last character)
// because -pathExtension's handling of names like ".hidden12" differs between Apple and GNUstep;
// it is lower-cased with -lowercaseString. The code builds with ARC (macOS) and manual reference
// counting (GNUstep); the one alloc/init is released through BENCH_RELEASE.

#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

#ifndef __has_feature
#define __has_feature(x) 0
#endif
#if __has_feature(objc_arc)
#define BENCH_RELEASE(obj) ((void)0)
#else
#define BENCH_RELEASE(obj) [(obj) release]
#endif

@interface ExtensionTotals : NSObject {
@public
    long long files, bytes;
}
@end

@implementation ExtensionTotals
@end

static NSString *extensionOf(NSString *name)
{
    NSRange dot = [name rangeOfString:@"." options:NSBackwardsSearch];
    if (dot.location == NSNotFound || dot.location == 0 || dot.location == [name length] - 1) return @"(none)";
    return [[name substringFromIndex:dot.location + 1] lowercaseString];
}

static BOOL isNonAscii(NSString *name)
{
    for (const unsigned char *p = (const unsigned char *)[name UTF8String]; *p; p++)
        if (*p >= 0x80) return YES;
    return NO;
}

/// Extensions by total bytes (descending), then by name (UTF-8 byte order).
static NSInteger compareExtensions(id a, id b, void *context)
{
    NSDictionary *totals = (__bridge NSDictionary *)context;
    long long bytesA = ((ExtensionTotals *)[totals objectForKey:a])->bytes;
    long long bytesB = ((ExtensionTotals *)[totals objectForKey:b])->bytes;
    if (bytesA != bytesB) return bytesA > bytesB ? NSOrderedAscending : NSOrderedDescending;
    int order = strcmp([a UTF8String], [b UTF8String]);
    return order < 0 ? NSOrderedAscending : order > 0 ? NSOrderedDescending : NSOrderedSame;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: fswalk root-path\n");
            return 1;
        }
        NSDirectoryEnumerator *walker =
            [[NSFileManager defaultManager] enumeratorAtPath:[NSString stringWithUTF8String:argv[1]]];
        if (walker == nil) {
            fprintf(stderr, "cannot open %s\n", argv[1]);
            return 1;
        }

        long long dirs = 0, files = 0, totalBytes = 0, nonAscii = 0, largestSize = -1;
        NSUInteger maxDepth = 0;
        NSString *largest = @"";
        NSMutableArray *folders = [NSMutableArray array];
        NSMutableSet *parents = [NSMutableSet set];
        NSMutableDictionary *byExtension = [NSMutableDictionary dictionary];

        NSString *relative;
        while ((relative = [walker nextObject]) != nil) {
            NSArray *components = [relative pathComponents];
            NSString *name = [components lastObject];
            [parents addObject:[relative stringByDeletingLastPathComponent]];
            if ([components count] > maxDepth) maxDepth = [components count];
            if (isNonAscii(name)) nonAscii++;

            NSDictionary *attributes = [walker fileAttributes];
            if ([[attributes fileType] isEqualToString:NSFileTypeDirectory]) {
                dirs++;
                [folders addObject:relative];
            } else {
                long long size = (long long)[attributes fileSize];
                files++;
                totalBytes += size;
                NSString *extension = extensionOf(name);
                ExtensionTotals *totals = [byExtension objectForKey:extension];
                if (totals == nil) {
                    totals = [[ExtensionTotals alloc] init];
                    [byExtension setObject:totals forKey:extension];
                    BENCH_RELEASE(totals);
                }
                totals->files++;
                totals->bytes += size;
                if (size > largestSize) {
                    largestSize = size;
                    largest = relative;
                }
            }
        }
        long long emptyDirs = 0;
        for (NSString *folder in folders)
            if (![parents containsObject:folder]) emptyDirs++;

        printf("dirs=%lld\nfiles=%lld\nbytes=%lld\nempty_dirs=%lld\nnon_ascii=%lld\nmax_depth=%lu\n",
               dirs, files, totalBytes, emptyDirs, nonAscii, (unsigned long)maxDepth);
        printf("largest=%s %lld\n", [largest UTF8String], largestSize);
        NSArray *ranked = [[byExtension allKeys] sortedArrayUsingFunction:compareExtensions
                                                                  context:(__bridge void *)byExtension];
        for (NSUInteger i = 0; i < [ranked count] && i < 10; i++) {
            NSString *extension = [ranked objectAtIndex:i];
            ExtensionTotals *totals = [byExtension objectForKey:extension];
            printf("ext=%s %lld %lld\n", [extension UTF8String], totals->files, totals->bytes);
        }
    }
    return 0;
}
