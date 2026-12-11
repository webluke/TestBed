// Task: json - parse a JSON document, aggregate the records, and write a filtered subset back as JSON.
//
// Approach: Foundation's NSJSONSerialization parses the whole file into NSDictionary / NSArray /
// NSString / NSNumber / NSNull objects. The aggregates use an NSMutableSet (distinct tags) and an
// NSCountedSet (records per city). The selected records are sorted with a C comparison function,
// turned into small NSDictionary objects and written back with
// +[NSJSONSerialization dataWithJSONObject:options:error:].
//
// Objective-C notes: NSString counts UTF-16 code units, so the code points of a note are its
// length minus the number of low surrogates (each surrogate pair is one code point). City names
// are ordered by their UTF-8 bytes with strcmp (= code point order); NSString's compare: would
// order by UTF-16 units. A C comparison function (not a block) is used so the code also builds
// where blocks are unavailable (GNUstep with the GCC runtime). The file builds both with ARC
// (macOS) and with manual reference counting (GNUstep): every object comes from an autoreleasing
// convenience constructor.

#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

/// Number of Unicode code points in `s` (UTF-16 units minus the second half of surrogate pairs).
static NSUInteger codePointCount(NSString *s)
{
    NSUInteger length = [s length], count = length;
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c >= 0xDC00 && c <= 0xDFFF) count--;
    }
    return count;
}

/// Cities by count (descending), then by name in UTF-8 byte order.
static NSInteger compareCities(id a, id b, void *context)
{
    NSCountedSet *counts = (__bridge NSCountedSet *)context;
    NSUInteger countA = [counts countForObject:a], countB = [counts countForObject:b];
    if (countA != countB) return countA > countB ? NSOrderedAscending : NSOrderedDescending;
    int order = strcmp([a UTF8String], [b UTF8String]);
    return order < 0 ? NSOrderedAscending : order > 0 ? NSOrderedDescending : NSOrderedSame;
}

/// Records by score (descending), then by id (ascending).
static NSInteger compareRecords(id a, id b, void *context)
{
    (void)context;
    double scoreA = [[a objectForKey:@"score"] doubleValue], scoreB = [[b objectForKey:@"score"] doubleValue];
    if (scoreA != scoreB) return scoreA > scoreB ? NSOrderedAscending : NSOrderedDescending;
    long long idA = [[a objectForKey:@"id"] longLongValue], idB = [[b objectForKey:@"id"] longLongValue];
    return idA < idB ? NSOrderedAscending : idA > idB ? NSOrderedDescending : NSOrderedSame;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 3) {
            fprintf(stderr, "usage: json input-path output-path\n");
            return 1;
        }
        NSData *input = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
        if (input == nil) {
            fprintf(stderr, "cannot read %s\n", argv[1]);
            return 1;
        }
        NSError *error = nil;
        id document = [NSJSONSerialization JSONObjectWithData:input options:0 error:&error];
        if (document == nil) {
            fprintf(stderr, "invalid JSON: %s\n", [[error description] UTF8String]);
            return 1;
        }
        NSArray *records = [document objectForKey:@"records"];

        NSUInteger active = 0, noteCodePoints = 0;
        double scoreSum = 0;
        NSMutableSet *tags = [NSMutableSet set];
        NSCountedSet *cities = [NSCountedSet set];
        NSMutableArray *picked = [NSMutableArray array];
        for (NSDictionary *record in records) {
            BOOL isActive = [[record objectForKey:@"active"] boolValue];
            double score = [[record objectForKey:@"score"] doubleValue];
            if (isActive) active++;
            scoreSum += score;
            [tags addObjectsFromArray:[record objectForKey:@"tags"]];
            id notes = [record objectForKey:@"notes"];
            if (notes != [NSNull null]) noteCodePoints += codePointCount(notes);
            [cities addObject:[[record objectForKey:@"address"] objectForKey:@"city"]];
            if (isActive && score >= 90) [picked addObject:record];
        }

        // The output file: {"id", "name", "city", "score"} for the picked records, best first.
        NSMutableArray *output = [NSMutableArray arrayWithCapacity:[picked count]];
        for (NSDictionary *record in [picked sortedArrayUsingFunction:compareRecords context:NULL]) {
            [output addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                               [record objectForKey:@"id"], @"id",
                               [record objectForKey:@"name"], @"name",
                               [[record objectForKey:@"address"] objectForKey:@"city"], @"city",
                               [record objectForKey:@"score"], @"score", nil]];
        }
        NSData *json = [NSJSONSerialization dataWithJSONObject:output options:0 error:&error];
        if (json == nil || ![json writeToFile:[NSString stringWithUTF8String:argv[2]] atomically:NO]) {
            fprintf(stderr, "cannot write %s\n", argv[2]);
            return 1;
        }

        NSArray *ranked = [[cities allObjects] sortedArrayUsingFunction:compareCities
                                                                context:(__bridge void *)cities];
        printf("records=%lu\n", (unsigned long)[records count]);
        printf("active=%lu\n", (unsigned long)active);
        printf("score_sum=%.2f\n", scoreSum);
        printf("unique_tags=%lu\n", (unsigned long)[tags count]);
        printf("note_codepoints=%lu\n", (unsigned long)noteCodePoints);
        for (NSUInteger i = 0; i < [ranked count] && i < 5; i++) {
            NSString *city = [ranked objectAtIndex:i];
            printf("city=%s %lu\n", [city UTF8String], (unsigned long)[cities countForObject:city]);
        }
    }
    return 0;
}
