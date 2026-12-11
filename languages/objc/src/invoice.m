// Task: invoice - a month-end invoice run with exact integer money.
//
// Approach: the five input files are simple CSV (no quoting, no embedded commas), so each one is
// read whole into an NSData and split into lines and fields in C over its bytes. Customers,
// products and tax rates go into NSMutableDictionary objects keyed by NSString; the discount tiers
// are a small C array sorted by threshold, largest first. Every order line is priced in file
// order: unit prices are parsed straight into integer ten-thousandths ("1907.4015" -> 19074015,
// never through a double), the discount is rounded half-up to ten-thousandths and the line amount
// half-up to cents, all in long long. Accepted lines are C structs (the order id and SKU point
// into the orders file's bytes) appended to one NSMutableData per customer; the customer ids are
// sorted with -compare: (they are ASCII, so that is byte order) and the invoices are numbered in
// that order. The invoice text is built in one NSMutableData and written with -writeToFile:.
//
// Memory management: objects come from autoreleasing constructors inside @autoreleasepool, so the
// file builds both with ARC (macOS) and with manual reference counting (GNUstep).

#import <Foundation/Foundation.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef __has_feature
#define __has_feature(x) 0
#endif
#if __has_feature(objc_arc)
#define BENCH_AUTORELEASE(obj) (obj)
#else
#define BENCH_AUTORELEASE(obj) [(obj) autorelease]
#endif

/// One field of a CSV line: a pointer into the file's bytes and a length.
typedef struct { const char *p; int n; } Field;

/// Splits the line at `p` (up to '\n' or `end`) into at most `max` fields; returns the count and
/// moves `*next` past the line.
static int splitLine(const char *p, const char *end, Field *f, int max, const char **next)
{
    const char *nl = memchr(p, '\n', (size_t)(end - p));
    const char *stop = nl ? nl : end;
    *next = nl ? nl + 1 : end;
    if (stop > p && stop[-1] == '\r') stop--;
    int k = 0;
    const char *s = p;
    for (const char *q = p; ; q++) {
        if (q == stop || *q == ',') {
            if (k < max) f[k++] = (Field){ s, (int)(q - s) };
            if (q == stop) break;
            s = q + 1;
        }
    }
    return k;
}

static long long parseInt(Field f)
{
    long long n = 0;
    int negative = 0;
    for (int i = 0; i < f.n; i++) {
        if (f.p[i] == '-') negative = 1; else n = n * 10 + (f.p[i] - '0');
    }
    return negative ? -n : n;
}

/// "1907.4015" -> 19074015 (exactly four decimals, as the spec guarantees).
static long long parsePrice4(Field f)
{
    const char *dot = memchr(f.p, '.', (size_t)f.n);
    Field whole = { f.p, (int)(dot - f.p) }, frac = { dot + 1, f.n - (int)(dot - f.p) - 1 };
    return parseInt(whole) * 10000 + parseInt(frac);
}

static NSString *str(Field f)
{
    return BENCH_AUTORELEASE([[NSString alloc] initWithBytes:f.p length:(NSUInteger)f.n encoding:NSUTF8StringEncoding]);
}

static NSData *readFile(const char *path)
{
    NSData *data = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:path]];
    if (data == nil) {
        fprintf(stderr, "cannot read %s\n", path);
        exit(1);
    }
    return data;
}

/// One accepted order line.
typedef struct {
    Field orderId, sku;
    long long qty, price4, bp, amount;
    int reduced;
} Line;

typedef struct { long long minQty, bp; } Tier;

static int byThresholdDescending(const void *a, const void *b)
{
    long long x = ((const Tier *)a)->minQty, y = ((const Tier *)b)->minQty;
    return x < y ? 1 : x > y ? -1 : 0;
}

/// A growing output buffer with printf-style appends.
static NSMutableData *out;

static void emit(const char *format, ...) __attribute__((format(printf, 1, 2)));
static void emit(const char *format, ...)
{
    char line[1024];
    va_list ap;
    va_start(ap, format);
    int n = vsnprintf(line, sizeof line, format, ap);
    va_end(ap);
    [out appendBytes:line length:(NSUInteger)n];
}

/// Cents as "<cents div 100>.<2 digits>" (into a caller's buffer).
static const char *cents(char *buf, long long c)
{
    snprintf(buf, 32, "%lld.%02lld", c / 100, c % 100);
    return buf;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 7) {
            fprintf(stderr, "usage: invoice customers.csv products.csv orders.csv tax.csv discounts.csv output-path\n");
            return 2;
        }
        Field f[8];
        const char *p, *end, *next;

        // Customers: id -> [name, region].
        NSMutableDictionary *customers = [NSMutableDictionary dictionary];
        NSData *data = readFile(argv[1]);
        p = [data bytes]; end = p + [data length];
        splitLine(p, end, f, 8, &p);                               // header
        while (p < end) {
            if (splitLine(p, end, f, 8, &next) >= 3) [customers setObject:[NSArray arrayWithObjects:str(f[1]), str(f[2]), nil] forKey:str(f[0])];
            p = next;
        }

        // Products: sku -> index into price / reduced arrays.
        NSMutableDictionary *products = [NSMutableDictionary dictionary];
        data = readFile(argv[2]);
        p = [data bytes]; end = p + [data length];
        size_t nProducts = 0, capProducts = 1024;
        long long *prices = malloc(capProducts * sizeof *prices);
        int *reducedClass = malloc(capProducts * sizeof *reducedClass);
        splitLine(p, end, f, 8, &p);
        while (p < end) {
            if (splitLine(p, end, f, 8, &next) >= 4) {
                if (nProducts == capProducts) {
                    capProducts *= 2;
                    prices = realloc(prices, capProducts * sizeof *prices);
                    reducedClass = realloc(reducedClass, capProducts * sizeof *reducedClass);
                }
                prices[nProducts] = parsePrice4(f[2]);
                reducedClass[nProducts] = f[3].n == 1 && f[3].p[0] == 'R';
                [products setObject:[NSNumber numberWithUnsignedLong:nProducts++] forKey:str(f[0])];
            }
            p = next;
        }

        // Tax rates: "<region>|<class>" -> basis points.
        NSMutableDictionary *rates = [NSMutableDictionary dictionary];
        data = readFile(argv[4]);
        p = [data bytes]; end = p + [data length];
        splitLine(p, end, f, 8, &p);
        while (p < end) {
            if (splitLine(p, end, f, 8, &next) >= 3)
                [rates setObject:[NSNumber numberWithLongLong:parseInt(f[2])] forKey:[NSString stringWithFormat:@"%@|%@", str(f[0]), str(f[1])]];
            p = next;
        }

        // Discount tiers, largest threshold first.
        data = readFile(argv[5]);
        p = [data bytes]; end = p + [data length];
        Tier tiers[64];
        int nTiers = 0;
        splitLine(p, end, f, 8, &p);
        while (p < end) {
            if (splitLine(p, end, f, 8, &next) >= 2 && nTiers < 64) tiers[nTiers++] = (Tier){ parseInt(f[0]), parseInt(f[1]) };
            p = next;
        }
        qsort(tiers, (size_t)nTiers, sizeof *tiers, byThresholdDescending);

        // Price every order line in file order; group the accepted ones per customer.
        NSMutableDictionary *invoices = [NSMutableDictionary dictionary];   // id -> NSMutableData of Line
        long long rejected = 0;
        NSData *orders = readFile(argv[3]);
        p = [orders bytes]; end = p + [orders length];
        splitLine(p, end, f, 8, &p);
        while (p < end) {
            @autoreleasepool {
                int k = splitLine(p, end, f, 8, &next);
                p = next;
                if (k < 5) continue;
                NSString *cid = str(f[2]);
                NSNumber *product = [products objectForKey:str(f[3])];
                long long qty = parseInt(f[4]);
                if ([customers objectForKey:cid] == nil || product == nil || qty < 1 || qty > 999) {
                    rejected++;
                    continue;
                }
                unsigned long i = [product unsignedLongValue];
                long long bp = 0;
                for (int t = 0; t < nTiers; t++) {
                    if (qty >= tiers[t].minQty) { bp = tiers[t].bp; break; }
                }
                long long gross4 = qty * prices[i];
                long long discount4 = (gross4 * bp + 5000) / 10000;     // half-up to ten-thousandths
                Line line = { f[0], f[3], qty, prices[i], bp, (gross4 - discount4 + 50) / 100, reducedClass[i] };  // half-up to cents
                NSMutableData *group = [invoices objectForKey:cid];
                if (group == nil) {
                    group = [NSMutableData data];
                    [invoices setObject:group forKey:cid];
                }
                [group appendBytes:&line length:sizeof line];
            }
        }

        out = [NSMutableData dataWithCapacity:[orders length] * 2];
        char a[32], b[32], c[32];
        long long nLines = 0, gSub = 0, gTax = 0, largestTotal = -1;
        NSString *largestId = @"";
        NSArray *ids = [[invoices allKeys] sortedArrayUsingSelector:@selector(compare:)];   // ASCII ids: byte order
        for (NSUInteger number = 0; number < [ids count]; number++) {
            NSString *cid = [ids objectAtIndex:number];
            NSArray *customer = [customers objectForKey:cid];
            NSString *region = [customer objectAtIndex:1];
            NSData *group = [invoices objectForKey:cid];
            const Line *lines = [group bytes];
            size_t n = [group length] / sizeof(Line);
            emit("INVOICE|%lu|%s|%s|%s\n", (unsigned long)number + 1, [cid UTF8String], [[customer objectAtIndex:0] UTF8String], [region UTF8String]);
            long long taxable[2] = { 0, 0 };                          // standard, reduced
            for (size_t k = 0; k < n; k++) {
                const Line *l = &lines[k];
                emit("LINE|%.*s|%.*s|%lld|%lld.%04lld|%lld|%s\n", l->orderId.n, l->orderId.p, l->sku.n, l->sku.p, l->qty,
                     l->price4 / 10000, l->price4 % 10000, l->bp, cents(a, l->amount));
                taxable[l->reduced] += l->amount;
            }
            nLines += (long long)n;
            long long subtotal = taxable[0] + taxable[1], tax = 0;
            emit("SUBTOTAL|%s\n", cents(a, subtotal));
            static const char *classes[2] = { "S", "R" };
            for (int cls = 0; cls < 2; cls++) {
                long long rate = [[rates objectForKey:[NSString stringWithFormat:@"%@|%s", region, classes[cls]]] longLongValue];
                long long t = (taxable[cls] * rate + 5000) / 10000;     // half-up to cents, per class
                tax += t;
                emit("TAX|%s|%lld|%s|%s\n", classes[cls], rate, cents(a, taxable[cls]), cents(b, t));
            }
            long long total = subtotal + tax;
            emit("TOTAL|%s\nEND\n", cents(a, total));
            gSub += subtotal;
            gTax += tax;
            if (total > largestTotal) { largestTotal = total; largestId = cid; }   // ascending ids: the lowest wins ties
        }
        emit("GRAND|%lu|%lld|%s|%s|%s\n", (unsigned long)[ids count], nLines, cents(a, gSub), cents(b, gTax), cents(c, gSub + gTax));
        if (![out writeToFile:[NSString stringWithUTF8String:argv[6]] atomically:NO]) {
            fprintf(stderr, "cannot write %s\n", argv[6]);
            return 1;
        }

        printf("customers=%lu\ninvoices=%lu\nlines=%lld\nrejected=%lld\n", (unsigned long)[customers count],
               (unsigned long)[ids count], nLines, rejected);
        printf("subtotal=%s\ntax=%s\ntotal=%s\n", cents(a, gSub), cents(b, gTax), cents(c, gSub + gTax));
        printf("largest=%s|%s\n", [largestId UTF8String], cents(a, largestTotal));
        free(prices);
        free(reducedClass);
    }
    return 0;
}
