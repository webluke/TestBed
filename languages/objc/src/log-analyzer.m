// Task: log-analyzer - web access log statistics (combined log format + response time).
//
// Approach: every line is matched against the spec's expression with Foundation's
// NSRegularExpression (ICU-based on both Apple and GNUstep), compiled once; the pattern is
// anchored with ^...$ and the match must also cover the whole line (the lines are cut without
// their '\n', so `$` cannot stop before one). Lines that don't match, or whose month is not one of
// the twelve names, are malformed. The file is ASCII, so the capture ranges (UTF-16 offsets) are
// also byte offsets into the line, and the fields are read in C from the bytes.
//
// The file is streamed: NSFileHandle reads 1 MiB chunks (each in its own @autoreleasepool) into a
// C buffer and the lines are cut out of it. Aggregates: distinct client IPs in an NSMutableSet,
// requests per hour in an NSCountedSet keyed by the "YYYY-MM-DDTHH" text, and per URL an
// NSMutableData of 64-bit response times, sorted with qsort at the end for the nearest-rank p95.
// Percentages are rounded half-up in integer arithmetic. Names are sorted by their bytes (strcmp
// on the UTF-8 text; the data is ASCII).

#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef __has_feature
#define __has_feature(x) 0
#endif
#if __has_feature(objc_arc)
#define BENCH_RELEASE(obj) ((void)0)
#else
#define BENCH_RELEASE(obj) [(obj) release]
#endif

enum { MIN_P95_REQUESTS = 20 };

static NSRegularExpression *lineRegex;
static long long lines, malformed, totalBytes, statusClass[6];
static NSMutableSet *ips;
static NSCountedSet *hours;
static NSMutableDictionary *times;         // URL -> NSMutableData of long long

static const char *monthNames[12] = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };

/// count/total in percent, two decimals, rounded half-up in integers.
static const char *pct(char *buf, long long count, long long total)
{
    long long h = total == 0 ? 0 : (count * 20000 + total) / (2 * total);
    snprintf(buf, 32, "%lld.%02lld", h / 100, h % 100);
    return buf;
}

static void analyze(const char *p, size_t n)
{
    lines++;
    NSString *line = [[NSString alloc] initWithBytes:p length:n encoding:NSASCIIStringEncoding];
    NSTextCheckingResult *m = line == nil ? nil : [lineRegex firstMatchInString:line options:0 range:NSMakeRange(0, n)];
    BENCH_RELEASE(line);
    if (m == nil || [m range].location != 0 || [m range].length != n) {
        malformed++;
        return;
    }
    NSRange r[18];
    for (NSUInteger i = 1; i <= 17; i++) r[i] = [m rangeAtIndex:i];
    int month = -1;
    for (int i = 0; i < 12; i++) {
        if (memcmp(p + r[4].location, monthNames[i], 3) == 0) { month = i + 1; break; }
    }
    if (month < 0) {
        malformed++;
        return;
    }
    NSString *ip = [[NSString alloc] initWithBytes:p + r[1].location length:r[1].length encoding:NSASCIIStringEncoding];
    [ips addObject:ip];
    BENCH_RELEASE(ip);
    statusClass[p[r[13].location] - '0']++;
    if (p[r[14].location] != '-') totalBytes += strtoll(p + r[14].location, NULL, 10);
    char hour[16];
    snprintf(hour, sizeof hour, "%.4s-%02d-%.2sT%.2s", p + r[5].location, month, p + r[3].location, p + r[6].location);
    NSString *hourKey = [[NSString alloc] initWithUTF8String:hour];
    [hours addObject:hourKey];
    BENCH_RELEASE(hourKey);

    const char *target = p + r[11].location;
    const char *q = memchr(target, '?', r[11].length);
    NSString *url = [[NSString alloc] initWithBytes:target length:(NSUInteger)(q ? q - target : (long)r[11].length) encoding:NSASCIIStringEncoding];
    NSMutableData *list = [times objectForKey:url];
    if (list == nil) {
        list = [NSMutableData data];
        [times setObject:list forKey:url];
    }
    BENCH_RELEASE(url);
    long long micros = strtoll(p + r[17].location, NULL, 10);
    [list appendBytes:&micros length:sizeof micros];
}

static int ascending(const void *a, const void *b)
{
    long long x = *(const long long *)a, y = *(const long long *)b;
    return x < y ? -1 : x > y;
}

typedef struct { long long value, count; const char *url; } Ranked;

/// value descending, then URL ascending (bytes).
static int byValueThenURL(const void *a, const void *b)
{
    const Ranked *x = a, *y = b;
    if (x->value != y->value) return x->value > y->value ? -1 : 1;
    return strcmp(x->url, y->url);
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        NSFileHandle *file = argc >= 2 ? [NSFileHandle fileHandleForReadingAtPath:[NSString stringWithUTF8String:argv[1]]] : nil;
        if (file == nil) {
            fprintf(stderr, "usage: log-analyzer log-path\n");
            return 1;
        }
        NSString *pattern = @"^(\\d{1,3}(?:\\.\\d{1,3}){3}) - (\\S+) \\[(\\d{2})/([A-Z][a-z]{2})/(\\d{4}):(\\d{2}):(\\d{2}):(\\d{2}) ([+-]\\d{4})\\] "
                            @"\"([A-Z]+) (\\S+) (HTTP/\\d\\.\\d)\" ([1-5]\\d\\d) (\\d+|-) \"([^\"]*)\" \"([^\"]*)\" (\\d+)$";
        NSError *error = nil;
        lineRegex = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:&error];
        if (lineRegex == nil) {
            fprintf(stderr, "bad pattern: %s\n", [[error description] UTF8String]);
            return 1;
        }
        ips = [NSMutableSet set];
        hours = [NSCountedSet set];
        times = [NSMutableDictionary dictionary];

        size_t cap = 2 << 20, used = 0;
        char *pending = malloc(cap);
        for (;;) {
            size_t got = 0;
            @autoreleasepool {
                NSData *chunk = [file readDataOfLength:1 << 20];
                got = [chunk length];
                if (used + got > cap) {
                    cap = (used + got) * 2;
                    pending = realloc(pending, cap);
                }
                memcpy(pending + used, [chunk bytes], got);
                used += got;
                size_t start = 0;
                char *nl;
                while ((nl = memchr(pending + start, '\n', used - start)) != NULL) {
                    analyze(pending + start, (size_t)(nl - (pending + start)));
                    start = (size_t)(nl - pending) + 1;
                }
                memmove(pending, pending + start, used - start);
                used -= start;
            }
            if (got == 0) break;
        }
        if (used > 0) {
            @autoreleasepool { analyze(pending, used); }
        }
        free(pending);

        long long requests = lines - malformed;
        char buf[32];
        printf("lines=%lld\nrequests=%lld\nmalformed=%lld\nunique_ips=%lu\nbytes=%lld\n", lines, requests, malformed,
               (unsigned long)[ips count], totalBytes);
        for (int c = 1; c <= 5; c++) printf("status %dxx %lld %s\n", c, statusClass[c], pct(buf, statusClass[c], requests));
        NSArray *hourKeys = [[hours allObjects] sortedArrayUsingSelector:@selector(compare:)];   // ASCII: byte order
        for (NSUInteger i = 0; i < [hourKeys count]; i++) {
            NSString *key = [hourKeys objectAtIndex:i];
            printf("hour %s %lu\n", [key UTF8String], (unsigned long)[hours countForObject:key]);
        }

        NSArray *urls = [times allKeys];
        NSUInteger n = [urls count], nP95 = 0;
        Ranked *byCount = malloc((n + 1) * sizeof *byCount), *p95 = malloc((n + 1) * sizeof *p95);
        for (NSUInteger i = 0; i < n; i++) {
            NSString *url = [urls objectAtIndex:i];
            NSMutableData *list = [times objectForKey:url];
            long long count = (long long)([list length] / sizeof(long long));
            byCount[i] = (Ranked){ count, count, [url UTF8String] };
            if (count >= MIN_P95_REQUESTS) {
                long long *v = [list mutableBytes];
                qsort(v, (size_t)count, sizeof *v, ascending);
                // Nearest-rank p95: the value at 1-based rank ceil(0.95 n).
                p95[nP95++] = (Ranked){ v[(95 * count + 99) / 100 - 1], count, [url UTF8String] };
            }
        }
        qsort(byCount, n, sizeof *byCount, byValueThenURL);
        qsort(p95, nP95, sizeof *p95, byValueThenURL);
        for (NSUInteger i = 0; i < n && i < 10; i++) printf("top_count %lu %lld %s\n", (unsigned long)i + 1, byCount[i].count, byCount[i].url);
        for (NSUInteger i = 0; i < nP95 && i < 10; i++) printf("top_p95 %lu %lld %lld %s\n", (unsigned long)i + 1, p95[i].value, p95[i].count, p95[i].url);
        free(byCount);
        free(p95);
    }
    return 0;
}
