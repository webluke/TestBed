// Task: csv - parse an RFC 4180 CSV file and aggregate rows, quantity and revenue per category
// and revenue per customer.
//
// Approach: Foundation has no CSV reader (neither Apple's nor GNUstep's), so this file has a small
// RFC 4180 parser: a byte-level state machine in C over the NSData buffer. It handles quoted
// fields, doubled quotes ("" -> ") and CR/LF line breaks inside quotes; records end at an unquoted
// CRLF (a bare LF is accepted too). The unescaped bytes of the current record are collected in one
// reusable buffer, with an (offset, length) pair per field, and handed to the aggregation. Only
// the category and customer fields become NSStrings (dictionary keys); quantity and unit_price are
// parsed straight from the bytes, the price as integer cents ("642.68" -> 64268), never a double.
//
// Objective-C notes: the totals are a tiny NSObject subclass with public ivars stored in
// NSMutableDictionary objects. Category names and the customer tie-break are compared with strcmp
// on the UTF-8 bytes, as the spec asks. The code builds with ARC (macOS) and with manual
// reference counting (GNUstep): objects made with alloc/init are released through BENCH_RELEASE,
// which does nothing under ARC.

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

enum { MAX_FIELDS = 64 };

/// One record: the unescaped field bytes, back to back, and where each field starts.
typedef struct {
    uint8_t *bytes;
    size_t length, capacity;
    size_t start[MAX_FIELDS + 1];
    int count;
} Record;

static void appendByte(Record *r, uint8_t c)
{
    if (r->length == r->capacity) {
        r->capacity = r->capacity ? r->capacity * 2 : 4096;
        r->bytes = realloc(r->bytes, r->capacity);
    }
    r->bytes[r->length++] = c;
}

static void endField(Record *r)
{
    if (r->count < MAX_FIELDS) r->start[++r->count] = r->length;
}

static const uint8_t *fieldBytes(const Record *r, int i) { return r->bytes + r->start[i]; }
static size_t fieldLength(const Record *r, int i) { return r->start[i + 1] - r->start[i]; }

static BOOL fieldEquals(const Record *r, int i, const char *text)
{
    return fieldLength(r, i) == strlen(text) && memcmp(fieldBytes(r, i), text, strlen(text)) == 0;
}

/// Digits of a field as an integer, skipping a '.' (so "642.68" -> 64268).
static long long fieldNumber(const Record *r, int i)
{
    long long value = 0;
    for (size_t k = 0; k < fieldLength(r, i); k++) {
        uint8_t c = fieldBytes(r, i)[k];
        if (c >= '0' && c <= '9') value = value * 10 + (c - '0');
    }
    return value;
}

@interface Totals : NSObject {
@public
    long long rows, quantity, revenue;
}
@end

@implementation Totals
@end

/// The totals stored under `key` (made from the field's bytes), created on first use.
static Totals *totalsFor(NSMutableDictionary *map, const Record *r, int field)
{
    NSString *key = [[NSString alloc] initWithBytes:fieldBytes(r, field)
                                             length:fieldLength(r, field)
                                           encoding:NSUTF8StringEncoding];
    Totals *totals = [map objectForKey:key];
    if (totals == nil) {
        totals = [[Totals alloc] init];
        [map setObject:totals forKey:key];
        BENCH_RELEASE(totals);
    }
    BENCH_RELEASE(key);
    return totals;
}

static NSInteger compareUTF8(id a, id b, void *context)
{
    (void)context;
    int order = strcmp([a UTF8String], [b UTF8String]);
    return order < 0 ? NSOrderedAscending : order > 0 ? NSOrderedDescending : NSOrderedSame;
}

static void printMoney(long long cents) { printf("%lld.%02lld", cents / 100, cents % 100); }

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: csv input-path\n");
            return 1;
        }
        NSData *file = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
        if (file == nil) {
            fprintf(stderr, "cannot read %s\n", argv[1]);
            return 1;
        }
        const uint8_t *text = [file bytes];
        size_t length = [file length];

        NSMutableDictionary *byCategory = [NSMutableDictionary dictionary];
        NSMutableDictionary *byCustomer = [NSMutableDictionary dictionary];
        long long rows = 0, multiline = 0;
        int ci = -1, qi = -1, pi = -1, ui = -1, mi = -1;
        BOOL header = YES;

        Record record = { NULL, 0, 0, { 0 }, 0 };
        BOOL inQuotes = NO, started = NO;
        for (size_t i = 0; i <= length; i++) {
            BOOL atEnd = i == length;
            uint8_t c = atEnd ? '\n' : text[i];
            if (inQuotes && !atEnd) {
                if (c != '"') appendByte(&record, c);
                else if (i + 1 < length && text[i + 1] == '"') { appendByte(&record, '"'); i++; }
                else inQuotes = NO;
                continue;
            }
            if (c == '"') { inQuotes = YES; started = YES; continue; }
            if (c == ',') { endField(&record); started = YES; continue; }
            if (c != '\r' && c != '\n') { appendByte(&record, c); started = YES; continue; }
            if (c == '\r' && i + 1 < length && text[i + 1] == '\n') i++;
            if (!started && record.count == 0 && record.length == 0) continue;   // blank line / end of file

            // A complete record.
            endField(&record);
            if (header) {
                for (int f = 0; f < record.count; f++) {
                    if (fieldEquals(&record, f, "category")) ci = f;
                    else if (fieldEquals(&record, f, "quantity")) qi = f;
                    else if (fieldEquals(&record, f, "unit_price")) pi = f;
                    else if (fieldEquals(&record, f, "customer")) ui = f;
                    else if (fieldEquals(&record, f, "comment")) mi = f;
                }
                if (ci < 0 || qi < 0 || pi < 0 || ui < 0 || mi < 0) {
                    fprintf(stderr, "missing columns in the header\n");
                    return 1;
                }
                header = NO;
            } else {
                rows++;
                if (memchr(fieldBytes(&record, mi), '\n', fieldLength(&record, mi)) ||
                    memchr(fieldBytes(&record, mi), '\r', fieldLength(&record, mi))) multiline++;
                long long quantity = fieldNumber(&record, qi);
                long long revenue = quantity * fieldNumber(&record, pi);
                Totals *category = totalsFor(byCategory, &record, ci);
                category->rows++;
                category->quantity += quantity;
                category->revenue += revenue;
                totalsFor(byCustomer, &record, ui)->revenue += revenue;
            }
            record.length = 0;
            record.count = 0;
            started = NO;
        }
        free(record.bytes);

        printf("rows=%lld\nmultiline=%lld\n", rows, multiline);
        for (NSString *name in [[byCategory allKeys] sortedArrayUsingFunction:compareUTF8 context:NULL]) {
            Totals *t = [byCategory objectForKey:name];
            printf("%s|%lld|%lld|", [name UTF8String], t->rows, t->quantity);
            printMoney(t->revenue);
            printf("\n");
        }
        NSString *best = nil;
        long long bestRevenue = -1;
        for (NSString *name in byCustomer) {
            long long revenue = ((Totals *)[byCustomer objectForKey:name])->revenue;
            if (revenue > bestRevenue || (revenue == bestRevenue && strcmp([name UTF8String], [best UTF8String]) < 0)) {
                best = name;
                bestRevenue = revenue;
            }
        }
        printf("top_customer=%s|", [best UTF8String]);
        printMoney(bestRevenue);
        printf("\n");
    }
    return 0;
}
