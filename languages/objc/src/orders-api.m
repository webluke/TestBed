// Task: orders-api - JSON REST service for orders with a status workflow and an append-only
// journal that is replayed on start-up.
//
// Approach: Foundation has no HTTP server (NSURLSession is client-only) and its socket/stream
// classes differ between Apple and GNUstep, so the server uses POSIX sockets from C, as the http
// task does, with hand-written HTTP/1.1: one NSThread per connection (started with
// +detachNewThreadSelector:toTarget:withObject:, since GNUstep with the GCC runtime has no blocks)
// reads the request line, the headers (only Content-Length is used) and the body, routes on the
// exact path and writes one response with Content-Length and `Connection: close`.
//
// JSON is parsed by a small hand-written parser into Foundation objects (NSMutableDictionary,
// NSMutableArray, NSString, NSNumber), because the contract needs "integer" to mean "no fraction
// and no exponent" (2.0 and 2e0 are rejected): only such numbers become NSNumber, other numbers,
// true, false and null become marker objects. NSJSONSerialization cannot tell 2 from 2.0 (and its
// NSNumbers differ between Apple and GNUstep). Responses and journal lines are formatted by hand
// in the contract's field order.
//
// One NSLock guards the orders, the id counter and the journal: a change takes the lock, applies
// the change and appends its journal line with -[NSFileHandle writeData:] (unbuffered: it has
// reached the OS when the call returns) before the lock is released and the response is sent. So
// ids are dense and the journal order is the order of the changes. `GET /shutdown` answers and
// exits. Orders are C structs in a growing array (SKUs are validated to 8 ASCII bytes first).
//
// Memory management: objects come from autoreleasing constructors inside @autoreleasepool (one
// per connection), so the file builds both with ARC (macOS) and with manual reference counting
// (GNUstep); the few long-lived objects are kept with BENCH_RETAIN.

#import <Foundation/Foundation.h>
#include <arpa/inet.h>
#include <limits.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

#ifndef __has_feature
#define __has_feature(x) 0
#endif
#if __has_feature(objc_arc)
#define BENCH_RETAIN(obj) (obj)
#define BENCH_AUTORELEASE(obj) (obj)
#else
#define BENCH_RETAIN(obj) [(obj) retain]
#define BENCH_AUTORELEASE(obj) [(obj) autorelease]
#endif

// ---------------------------------------------------------------- sockets and HTTP

/// Creates a listening TCP socket bound to 127.0.0.1:port, or returns -1.
static int listenOn(int port)
{
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);              // 127.0.0.1
    if (bind(fd, (struct sockaddr *)&addr, sizeof addr) != 0 || listen(fd, SOMAXCONN) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}

/// Writes every byte, looping over partial sends; NO if the peer has gone away.
static BOOL sendAll(int fd, const void *bytes, size_t length)
{
    const char *p = bytes;
    while (length > 0) {
        ssize_t n = send(fd, p, length, 0);
        if (n <= 0) return NO;
        p += n;
        length -= (size_t)n;
    }
    return YES;
}

/// Reads one request: the method, the path and the query (split at the first '?') and the body
/// (Content-Length bytes). NO if the connection ends first.
static BOOL readRequest(int fd, NSString **method, NSString **path, NSString **query, NSData **body)
{
    size_t cap = 8192, used = 0;
    char *buf = malloc(cap);
    char *headEnd = NULL;
    while (headEnd == NULL) {
        if (used == cap) buf = realloc(buf, cap *= 2);
        ssize_t n = recv(fd, buf + used, cap - used, 0);
        if (n <= 0) { free(buf); return NO; }
        size_t from = used > 3 ? used - 3 : 0;
        used += (size_t)n;
        for (size_t i = from; i + 4 <= used; i++) {
            if (memcmp(buf + i, "\r\n\r\n", 4) == 0) { headEnd = buf + i; break; }
        }
    }
    // Request line: METHOD SP target SP version
    char *lineEnd = strstr(buf, "\r\n");
    char *sp1 = memchr(buf, ' ', (size_t)(lineEnd - buf));
    char *sp2 = sp1 ? memchr(sp1 + 1, ' ', (size_t)(lineEnd - sp1 - 1)) : NULL;
    if (sp1 == NULL) { free(buf); return NO; }
    if (sp2 == NULL) sp2 = lineEnd;
    char *mark = memchr(sp1 + 1, '?', (size_t)(sp2 - sp1 - 1));
    *method = BENCH_AUTORELEASE([[NSString alloc] initWithBytes:buf length:(NSUInteger)(sp1 - buf) encoding:NSUTF8StringEncoding]);
    char *pathEnd = mark ? mark : sp2;
    *path = BENCH_AUTORELEASE([[NSString alloc] initWithBytes:sp1 + 1 length:(NSUInteger)(pathEnd - sp1 - 1) encoding:NSUTF8StringEncoding]);
    *query = mark ? BENCH_AUTORELEASE([[NSString alloc] initWithBytes:mark + 1 length:(NSUInteger)(sp2 - mark - 1) encoding:NSUTF8StringEncoding]) : @"";
    if (*method == nil || *path == nil || *query == nil) { free(buf); return NO; }

    size_t length = 0;
    for (char *h = lineEnd + 2; h < headEnd;) {
        char *e = strstr(h, "\r\n");
        if (e == NULL || e > headEnd) e = headEnd;
        if ((size_t)(e - h) > 15 && strncasecmp(h, "content-length:", 15) == 0) length = strtoul(h + 15, NULL, 10);
        h = e + 2;
    }
    size_t bodyStart = (size_t)(headEnd - buf) + 4;
    while (used < bodyStart + length) {
        if (used == cap) buf = realloc(buf, cap *= 2);
        ssize_t n = recv(fd, buf + used, cap - used, 0);
        if (n <= 0) { free(buf); return NO; }
        used += (size_t)n;
    }
    *body = [NSData dataWithBytes:buf + bodyStart length:length];
    free(buf);
    return YES;
}

/// Writes one response with Content-Length and `Connection: close`; `body` is an NSString or NSData,
/// `type` may be nil (no Content-Type), `headers` are extra header lines.
static void respond(int fd, NSString *status, NSString *type, id body, NSString *headers)
{
    NSData *bodyData = [body isKindOfClass:[NSData class]] ? body : [body dataUsingEncoding:NSUTF8StringEncoding];
    NSString *typeLine = type == nil ? @"" : [NSString stringWithFormat:@"Content-Type: %@\r\n", type];
    NSMutableData *out = [NSMutableData dataWithData:[[NSString stringWithFormat:
        @"HTTP/1.1 %@\r\n%@%@Content-Length: %lu\r\nConnection: close\r\n\r\n",
        status, typeLine, headers, (unsigned long)[bodyData length]] dataUsingEncoding:NSUTF8StringEncoding]];
    [out appendData:bodyData];
    sendAll(fd, [out bytes], [out length]);
}

/// Closes a connection after the response (the client reads until the close).
static void closeConnection(int fd)
{
    shutdown(fd, SHUT_WR);
    close(fd);
}

// ---------------------------------------------------------------- JSON

// A parsed value is an NSMutableDictionary, NSMutableArray, NSString, an NSNumber (only for an
// integer: no fraction, no exponent; saturated to the long long range) or one of these markers.
static id jsonTrue, jsonFalse, jsonNull, jsonOtherNumber;

typedef struct { const unsigned char *s; size_t n, i; } JSONParser;

static void ws(JSONParser *p)
{
    while (p->i < p->n && (p->s[p->i] == ' ' || p->s[p->i] == '\t' || p->s[p->i] == '\n' || p->s[p->i] == '\r')) p->i++;
}

static BOOL eat(JSONParser *p, unsigned char c)
{
    if (p->i < p->n && p->s[p->i] == c) { p->i++; return YES; }
    return NO;
}

static int hexValue(unsigned char c)
{
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static long hex4(JSONParser *p)
{
    if (p->n - p->i < 4) return -1;
    long v = 0;
    for (int k = 0; k < 4; k++) {
        int d = hexValue(p->s[p->i + (size_t)k]);
        if (d < 0) return -1;
        v = v * 16 + d;
    }
    p->i += 4;
    return v;
}

static NSString *jsonParseString(JSONParser *p)
{
    if (!eat(p, '"')) return nil;
    NSMutableData *out = [NSMutableData data];
    while (p->i < p->n) {
        size_t run = p->i;                                   // copy plain bytes in runs
        while (p->i < p->n && p->s[p->i] != '"' && p->s[p->i] != '\\' && p->s[p->i] >= 0x20) p->i++;
        [out appendBytes:p->s + run length:p->i - run];
        if (p->i >= p->n) return nil;
        unsigned char c = p->s[p->i++];
        if (c == '"') return BENCH_AUTORELEASE([[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding]);
        if (c < 0x20) return nil;                            // a raw control character
        if (p->i >= p->n) return nil;
        unsigned char e = p->s[p->i++];
        unsigned char one;
        switch (e) {
        case '"': case '\\': case '/': one = e; break;
        case 'b': one = 8; break;
        case 'f': one = 12; break;
        case 'n': one = 10; break;
        case 'r': one = 13; break;
        case 't': one = 9; break;
        case 'u': {
            long cp = hex4(p);
            if (cp < 0) return nil;
            if (cp >= 0xD800 && cp < 0xDC00 && p->n - p->i >= 2 && p->s[p->i] == '\\' && p->s[p->i + 1] == 'u') {
                p->i += 2;
                long lo = hex4(p);
                if (lo < 0xDC00 || lo >= 0xE000) return nil;
                cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
            }
            if (cp >= 0xD800 && cp < 0xE000) return nil;     // a lone surrogate
            unsigned char u[4];
            size_t len;
            if (cp < 0x80) { u[0] = (unsigned char)cp; len = 1; }
            else if (cp < 0x800) { u[0] = (unsigned char)(0xC0 | cp >> 6); u[1] = (unsigned char)(0x80 | (cp & 63)); len = 2; }
            else if (cp < 0x10000) { u[0] = (unsigned char)(0xE0 | cp >> 12); u[1] = (unsigned char)(0x80 | (cp >> 6 & 63)); u[2] = (unsigned char)(0x80 | (cp & 63)); len = 3; }
            else { u[0] = (unsigned char)(0xF0 | cp >> 18); u[1] = (unsigned char)(0x80 | (cp >> 12 & 63)); u[2] = (unsigned char)(0x80 | (cp >> 6 & 63)); u[3] = (unsigned char)(0x80 | (cp & 63)); len = 4; }
            [out appendBytes:u length:len];
            continue;
        }
        default: return nil;
        }
        [out appendBytes:&one length:1];
    }
    return nil;
}

static size_t digits(JSONParser *p)
{
    size_t start = p->i;
    while (p->i < p->n && p->s[p->i] >= '0' && p->s[p->i] <= '9') p->i++;
    return p->i - start;
}

/// -?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?
static id jsonParseNumber(JSONParser *p)
{
    size_t start = p->i;
    eat(p, '-');
    size_t intStart = p->i, n = digits(p);
    if (n == 0 || (n > 1 && p->s[intStart] == '0')) return nil;
    BOOL integer = YES;
    if (eat(p, '.')) {
        integer = NO;
        if (digits(p) == 0) return nil;
    }
    if (eat(p, 'e') || eat(p, 'E')) {
        integer = NO;
        if (!eat(p, '+')) eat(p, '-');
        if (digits(p) == 0) return nil;
    }
    if (!integer) return jsonOtherNumber;
    char text[32];
    size_t len = p->i - start;
    if (len > 30) return [NSNumber numberWithLongLong:p->s[start] == '-' ? LLONG_MIN : LLONG_MAX];
    memcpy(text, p->s + start, len);
    text[len] = '\0';
    return [NSNumber numberWithLongLong:strtoll(text, NULL, 10)];     // saturates on overflow
}

static id jsonValue(JSONParser *p)
{
    if (p->i >= p->n) return nil;
    unsigned char c = p->s[p->i];
    if (c == '{') {
        p->i++;
        NSMutableDictionary *members = [NSMutableDictionary dictionary];
        ws(p);
        if (eat(p, '}')) return members;
        for (;;) {
            ws(p);
            NSString *key = jsonParseString(p);
            if (key == nil) return nil;
            ws(p);
            if (!eat(p, ':')) return nil;
            ws(p);
            id v = jsonValue(p);
            if (v == nil) return nil;
            [members setObject:v forKey:key];                // a repeated key: the last one wins
            ws(p);
            if (eat(p, '}')) return members;
            if (!eat(p, ',')) return nil;
        }
    }
    if (c == '[') {
        p->i++;
        NSMutableArray *items = [NSMutableArray array];
        ws(p);
        if (eat(p, ']')) return items;
        for (;;) {
            ws(p);
            id v = jsonValue(p);
            if (v == nil) return nil;
            [items addObject:v];
            ws(p);
            if (eat(p, ']')) return items;
            if (!eat(p, ',')) return nil;
        }
    }
    if (c == '"') return jsonParseString(p);
    struct { const char *word; id value; } words[3] = { { "true", jsonTrue }, { "false", jsonFalse }, { "null", jsonNull } };
    for (int k = 0; k < 3; k++) {
        size_t len = strlen(words[k].word);
        if (c == (unsigned char)words[k].word[0]) {
            if (p->n - p->i < len || memcmp(p->s + p->i, words[k].word, len) != 0) return nil;
            p->i += len;
            return words[k].value;
        }
    }
    return jsonParseNumber(p);
}

/// Parses a whole document; nil if it is not valid JSON.
static id jsonParse(const void *bytes, size_t length)
{
    JSONParser p = { bytes, length, 0 };
    ws(&p);
    id v = jsonValue(&p);
    ws(&p);
    return v != nil && p.i == p.n ? v : nil;
}

static void jsonInit(void)
{
    jsonTrue = [[NSObject alloc] init];
    jsonFalse = [[NSObject alloc] init];
    jsonNull = [[NSObject alloc] init];
    jsonOtherNumber = [[NSObject alloc] init];
}

/// The member `key` of `v` if `v` is an object.
static id member(id v, NSString *key)
{
    return [v isKindOfClass:[NSDictionary class]] ? [v objectForKey:key] : nil;
}

/// YES and the value if `v` is an integer.
static BOOL jsonInt(id v, long long *out)
{
    if (![v isKindOfClass:[NSNumber class]]) return NO;
    *out = [v longLongValue];
    return YES;
}

static NSString *jsonStr(id v)
{
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

// ---------------------------------------------------------------- orders

enum Status { NEW, PAID, SHIPPED, CANCELLED };
static const char *statusNames[] = { "new", "paid", "shipped", "cancelled" };

static int parseStatus(NSString *s)
{
    for (int k = 0; k < 4; k++) {
        if (s != nil && strcmp([s UTF8String], statusNames[k]) == 0) return k;
    }
    return -1;
}

static BOOL canBecome(int from, int to)
{
    return (from == NEW && to == PAID) || (from == PAID && to == SHIPPED) || (from == NEW && to == CANCELLED);
}

typedef struct { char sku[9]; long long qty; } OrderLine;

typedef struct {
    long long customerId;
    int status, nlines;
    OrderLine *lines;
} Order;

// Everything the lock guards: orders by id (index id - 1), per-customer ids and the journal.
static NSLock *lock;
static Order *orders;
static long long orderCount, orderCap;
static NSMutableDictionary *byCustomer;      // customer id -> NSMutableData of long long indices
static NSFileHandle *journal;
static NSSet *customerIds;                   // NSNumber

static void addOrder(Order order)
{
    if (orderCount == orderCap) orders = realloc(orders, (size_t)(orderCap = orderCap * 2 + 1024) * sizeof *orders);
    NSNumber *key = [NSNumber numberWithLongLong:order.customerId];
    NSMutableData *ids = [byCustomer objectForKey:key];
    if (ids == nil) {
        ids = [NSMutableData data];
        [byCustomer setObject:ids forKey:key];
    }
    [ids appendBytes:&orderCount length:sizeof orderCount];
    orders[orderCount++] = order;
}

/// The index of order `id`, or -1.
static long long orderIndex(long long oid)
{
    return oid >= 1 && oid <= orderCount ? oid - 1 : -1;
}

static void appendOrderJSON(NSMutableString *s, long long k)
{
    Order *o = &orders[k];
    long long total = 0;
    [s appendFormat:@"{\"id\":%lld,\"customer_id\":%lld,\"status\":\"%s\",\"lines\":[", k + 1, o->customerId, statusNames[o->status]];
    for (int j = 0; j < o->nlines; j++) {
        [s appendFormat:@"%s{\"sku\":\"%s\",\"qty\":%lld}", j ? "," : "", o->lines[j].sku, o->lines[j].qty];   // SKUs need no escaping
        total += o->lines[j].qty;
    }
    [s appendFormat:@"],\"total_qty\":%lld}", total];
}

static NSString *orderJSON(long long k)
{
    NSMutableString *s = [NSMutableString string];
    appendOrderJSON(s, k);
    return s;
}

static void appendJournal(NSString *line)
{
    [journal writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
}

static BOOL isSku(NSString *s)
{
    const char *b = [s UTF8String];
    if (strlen(b) != 8 || b[3] != '-') return NO;
    for (int k = 0; k < 8; k++) {
        if (k < 3 ? !(b[k] >= 'A' && b[k] <= 'Z') : k > 3 && !(b[k] >= '0' && b[k] <= '9')) return NO;
    }
    return YES;
}

/// A decimal integer (ASCII digits only), saturated; -1 for anything else.
static long long parseDecimal(NSString *s)
{
    const char *b = [s UTF8String];
    if (*b == '\0') return -1;
    long long n = 0;
    for (; *b; b++) {
        if (*b < '0' || *b > '9') return -1;
        n = n > LLONG_MAX / 10 ? LLONG_MAX : n * 10 + (*b - '0');
    }
    return n < 0 ? LLONG_MAX : n;
}

/// Percent-decoding of a query component ('+' is a space); "" if the result is not UTF-8.
static NSString *urlDecode(NSString *s)
{
    const char *b = [s UTF8String];
    size_t n = strlen(b), k = 0;
    char *out = malloc(n + 1);
    for (size_t i = 0; i < n; i++) {
        if (b[i] == '+') out[k++] = ' ';
        else if (b[i] == '%' && i + 2 < n && hexValue((unsigned char)b[i + 1]) >= 0 && hexValue((unsigned char)b[i + 2]) >= 0) {
            out[k++] = (char)(hexValue((unsigned char)b[i + 1]) * 16 + hexValue((unsigned char)b[i + 2]));
            i += 2;
        } else out[k++] = b[i];
    }
    NSString *r = BENCH_AUTORELEASE([[NSString alloc] initWithBytes:out length:k encoding:NSUTF8StringEncoding]);
    free(out);
    return r != nil ? r : @"";
}

/// The value of `key` in a query string (the last one if repeated), or nil.
static NSString *queryValue(NSString *query, NSString *key)
{
    NSString *found = nil;
    NSArray *pairs = [query componentsSeparatedByString:@"&"];
    for (NSUInteger i = 0; i < [pairs count]; i++) {
        NSString *pair = [pairs objectAtIndex:i];
        if ([pair length] == 0) continue;
        NSRange eq = [pair rangeOfString:@"="];
        NSString *k = eq.location == NSNotFound ? pair : [pair substringToIndex:eq.location];
        if ([urlDecode(k) isEqualToString:key]) found = eq.location == NSNotFound ? @"" : urlDecode([pair substringFromIndex:eq.location + 1]);
    }
    return found;
}

/// Sends a JSON response (with a Location header if `location` is not nil).
static void reply(int fd, const char *status, NSString *body, NSString *location)
{
    respond(fd, [NSString stringWithUTF8String:status], @"application/json", body,
            location ? [NSString stringWithFormat:@"Location: %@\r\n", location] : @"");
}

static void replyError(int fd, const char *status, const char *code)
{
    reply(fd, status, [NSString stringWithFormat:@"{\"error\":\"%s\"}", code], nil);
}

/// POST /orders: validation in the contract's order, then the change under the lock.
static void create(int fd, NSData *body)
{
    id req = jsonParse([body bytes], [body length]);
    long long customerId, qty;
    id items = member(req, @"lines");
    if (![req isKindOfClass:[NSDictionary class]] || !jsonInt(member(req, @"customer_id"), &customerId) || ![items isKindOfClass:[NSArray class]])
        return replyError(fd, "400 Bad Request", "bad_request");
    NSUInteger n = [items count];
    for (NSUInteger j = 0; j < n; j++) {
        id item = [items objectAtIndex:j];
        if (![item isKindOfClass:[NSDictionary class]] || jsonStr(member(item, @"sku")) == nil || !jsonInt(member(item, @"qty"), &qty))
            return replyError(fd, "400 Bad Request", "bad_request");
    }
    if (![customerIds containsObject:[NSNumber numberWithLongLong:customerId]]) return replyError(fd, "422 Unprocessable Entity", "unknown_customer");
    if (n < 1 || n > 50) return replyError(fd, "422 Unprocessable Entity", "invalid_lines");
    for (NSUInteger j = 0; j < n; j++) {
        id item = [items objectAtIndex:j];
        jsonInt(member(item, @"qty"), &qty);
        if (!isSku(member(item, @"sku"))) return replyError(fd, "422 Unprocessable Entity", "invalid_sku");
        if (qty < 1 || qty > 999) return replyError(fd, "422 Unprocessable Entity", "invalid_qty");
    }
    OrderLine *lines = malloc(n * sizeof *lines);
    for (NSUInteger j = 0; j < n; j++) {
        id item = [items objectAtIndex:j];
        memcpy(lines[j].sku, [member(item, @"sku") UTF8String], 9);
        jsonInt(member(item, @"qty"), &lines[j].qty);
    }
    [lock lock];
    Order order = { customerId, NEW, (int)n, lines };
    addOrder(order);
    NSString *text = orderJSON(orderCount - 1);
    appendJournal([NSString stringWithFormat:@"{\"op\":\"create\",\"order\":%@}", text]);
    long long oid = orderCount;
    [lock unlock];
    reply(fd, "201 Created", text, [NSString stringWithFormat:@"/orders/%lld", oid]);
}

/// PATCH /orders/<id>
static void patch(int fd, long long oid, NSData *body)
{
    [lock lock];
    long long k = orderIndex(oid);
    int to = -1;
    const char *status = "200 OK", *code = NULL;
    NSString *text = nil;
    if (k < 0) {
        status = "404 Not Found", code = "not_found";
    } else if ((to = parseStatus(jsonStr(member(jsonParse([body bytes], [body length]), @"status")))) < 0) {
        status = "400 Bad Request", code = "bad_request";
    } else if (!canBecome(orders[k].status, to)) {
        status = "409 Conflict", code = "invalid_transition";
    } else {
        orders[k].status = to;
        appendJournal([NSString stringWithFormat:@"{\"op\":\"status\",\"id\":%lld,\"status\":\"%s\"}", k + 1, statusNames[to]]);
        text = orderJSON(k);
    }
    [lock unlock];
    if (code != NULL) replyError(fd, status, code); else reply(fd, status, text, nil);
}

/// GET /orders/<id>
static void get(int fd, long long oid)
{
    [lock lock];
    long long k = orderIndex(oid);
    NSString *text = k < 0 ? nil : orderJSON(k);
    [lock unlock];
    if (text == nil) replyError(fd, "404 Not Found", "not_found"); else reply(fd, "200 OK", text, nil);
}

/// GET /customers/<id>/orders?limit=N
static void list(int fd, long long cid, NSString *query)
{
    if (cid < 0 || ![customerIds containsObject:[NSNumber numberWithLongLong:cid]]) return replyError(fd, "404 Not Found", "not_found");
    NSString *limitText = queryValue(query, @"limit");
    long long limit = limitText == nil ? 10 : parseDecimal(limitText);
    if (limit < 1 || limit > 100) return replyError(fd, "400 Bad Request", "bad_request");
    NSMutableString *s = [NSMutableString stringWithFormat:@"{\"customer_id\":%lld,\"orders\":[", cid];
    [lock lock];
    NSData *ids = [byCustomer objectForKey:[NSNumber numberWithLongLong:cid]];
    const long long *index = [ids bytes];
    long long count = (long long)([ids length] / sizeof(long long));
    for (long long j = 0; j < count && j < limit; j++) {
        if (j) [s appendString:@","];
        appendOrderJSON(s, index[count - 1 - j]);                // highest id first
    }
    [lock unlock];
    [s appendString:@"]}"];
    reply(fd, "200 OK", s, nil);
}

@interface Connection : NSObject
+ (void)serve:(NSNumber *)socket;
@end

@implementation Connection

+ (void)serve:(NSNumber *)socket
{
    @autoreleasepool {
        int fd = [socket intValue];
        NSString *method, *path, *query;
        NSData *body;
        if (!readRequest(fd, &method, &path, &query, &body)) {
            closeConnection(fd);
            return;
        }
        NSArray *segs = [path componentsSeparatedByString:@"/"];
        NSUInteger n = [segs count];
        if ([method isEqualToString:@"GET"] && [path isEqualToString:@"/shutdown"]) {
            respond(fd, @"200 OK", @"text/plain", @"bye", @"");
            closeConnection(fd);
            exit(0);
        } else if ([method isEqualToString:@"POST"] && [path isEqualToString:@"/orders"]) {
            create(fd, body);
        } else if ([method isEqualToString:@"GET"] && n == 3 && [[segs objectAtIndex:1] isEqualToString:@"orders"]) {
            get(fd, parseDecimal([segs objectAtIndex:2]));
        } else if ([method isEqualToString:@"PATCH"] && n == 3 && [[segs objectAtIndex:1] isEqualToString:@"orders"]) {
            patch(fd, parseDecimal([segs objectAtIndex:2]), body);
        } else if ([method isEqualToString:@"GET"] && n == 4 && [[segs objectAtIndex:1] isEqualToString:@"customers"] &&
                   [[segs objectAtIndex:3] isEqualToString:@"orders"]) {
            list(fd, parseDecimal([segs objectAtIndex:2]), query);
        } else {
            replyError(fd, "404 Not Found", "not_found");        // unknown path or method (its body was read)
        }
        closeConnection(fd);
    }
}

@end

static void fail(const char *message)
{
    fprintf(stderr, "orders-api: %s\n", message);
    exit(1);
}

/// Reads an order back from its JSON (journal replay).
static BOOL orderFromJSON(id v, Order *order, long long *oid)
{
    id items = member(v, @"lines");
    long long qty;
    if (!jsonInt(member(v, @"id"), oid) || !jsonInt(member(v, @"customer_id"), &order->customerId) ||
        (order->status = parseStatus(jsonStr(member(v, @"status")))) < 0 || ![items isKindOfClass:[NSArray class]]) return NO;
    order->nlines = (int)[items count];
    order->lines = malloc((size_t)order->nlines * sizeof *order->lines + 1);
    for (int j = 0; j < order->nlines; j++) {
        id item = [items objectAtIndex:(NSUInteger)j];
        NSString *sku = jsonStr(member(item, @"sku"));
        if (sku == nil || !isSku(sku) || !jsonInt(member(item, @"qty"), &qty)) return NO;
        memcpy(order->lines[j].sku, [sku UTF8String], 9);
        order->lines[j].qty = qty;
    }
    return YES;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 4) fail("usage: orders-api port customers-path journal-path");
        signal(SIGPIPE, SIG_IGN);     // a client hanging up early must not kill the server
        jsonInit();
        lock = [[NSLock alloc] init];
        byCustomer = BENCH_RETAIN([NSMutableDictionary dictionary]);

        NSData *customersData = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[2]]];
        id customerList = member(jsonParse([customersData bytes], [customersData length]), @"customers");
        if (![customerList isKindOfClass:[NSArray class]]) fail("cannot read the customers file");
        NSMutableSet *ids = [NSMutableSet set];
        for (NSUInteger i = 0; i < [customerList count]; i++) {
            long long oid;
            if (jsonInt(member([customerList objectAtIndex:i], @"id"), &oid)) [ids addObject:[NSNumber numberWithLongLong:oid]];
        }
        customerIds = BENCH_RETAIN(ids);

        // Replay the journal: every complete line, in order (a last line without "\n" is ignored).
        NSString *journalPath = [NSString stringWithUTF8String:argv[3]];
        NSData *data = [NSData dataWithContentsOfFile:journalPath];
        if (data != nil) {
            const char *p = [data bytes], *end = p + [data length];
            const char *nl;
            while ((nl = memchr(p, '\n', (size_t)(end - p))) != NULL) {
                @autoreleasepool {
                    id entry = jsonParse(p, (size_t)(nl - p));
                    NSString *op = jsonStr(member(entry, @"op"));
                    long long oid;
                    if ([op isEqualToString:@"create"]) {
                        Order order;
                        if (!orderFromJSON(member(entry, @"order"), &order, &oid) || oid != orderCount + 1) fail("bad journal line");
                        addOrder(order);
                    } else if ([op isEqualToString:@"status"]) {
                        int to = parseStatus(jsonStr(member(entry, @"status")));
                        if (!jsonInt(member(entry, @"id"), &oid) || orderIndex(oid) < 0 || to < 0) fail("bad journal line");
                        orders[oid - 1].status = to;
                    } else {
                        fail("bad journal line");
                    }
                }
                p = nl + 1;
            }
        } else {
            [[NSFileManager defaultManager] createFileAtPath:journalPath contents:nil attributes:nil];
        }
        journal = BENCH_RETAIN([NSFileHandle fileHandleForWritingAtPath:journalPath]);
        if (journal == nil) fail("cannot open the journal");
        [journal seekToEndOfFile];

        int server = listenOn(atoi(argv[1]));
        if (server < 0) fail("cannot listen");
        for (;;) {
            int client = accept(server, NULL, NULL);
            if (client < 0) continue;
            @autoreleasepool {
                [NSThread detachNewThreadSelector:@selector(serve:) toTarget:[Connection class] withObject:[NSNumber numberWithInt:client]];
            }
        }
    }
    return 0;
}
