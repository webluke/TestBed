// Task: biz-web - server-rendered customer records web app: a paged HTML table, an edit form,
// urlencoded form posts with validation, 303 after a save, 422 with the error list.
//
// Approach: Foundation has no HTTP server (NSURLSession is client-only) and its socket/stream
// classes differ between Apple and GNUstep, so the server uses POSIX sockets from C, as the http
// task does, with hand-written HTTP/1.1: one NSThread per connection (started with
// +detachNewThreadSelector:toTarget:withObject:, since GNUstep with the GCC runtime has no blocks)
// reads the request line, the headers (only Content-Length is used) and the body, routes on the
// exact path and writes one response with Content-Length and `Connection: close`.
//
// The customers file is parsed by the same small hand-written JSON parser as orders-api, into
// Foundation objects: GNUstep Base's NSJSONSerialization rejects valid JSON when a surrogate pair
// lands on its internal 64-character boundary (see the json task), and the customer data has
// emoji. Pages are built as UTF-8 bytes in an NSMutableData; every text from the data goes through
// `appendEscaped` (& < > " '). Form bodies and query strings are decoded as browsers encode them
// (pairs on '&', key and value on the first '=', '+' is a space, %XX a byte, then UTF-8; the last
// repeated key wins).
//
// Customers are NSDictionary records in an NSMutableArray (ids are 1..N in file order) behind
// one NSLock; a save replaces the whole record, so a page always shows either the old or the new
// version. Names are counted in Unicode code points (UTF-16 units minus low surrogates).
//
// Memory management: objects come from autoreleasing constructors inside @autoreleasepool (one
// per connection); a record taken out under the lock is retained + autoreleased so that a
// concurrent save cannot free it (MRC on GNUstep; ARC does this by itself).

#import <Foundation/Foundation.h>
#include <arpa/inet.h>
#include <limits.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdarg.h>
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

// ---------------------------------------------------------------- customers and validation

static NSLock *lock;
static NSMutableArray *customers;            // NSDictionary records; only touched under `lock`
static NSUInteger total;                     // the number of customers (fixed after loading)

/// The six editable values as a form holds them (credit limit as text) plus the id.
static NSDictionary *formValues(NSString *name, NSString *email, NSString *phone, NSString *credit, BOOL active, NSString *notes)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:name, @"name", email, @"email", phone, @"phone", credit, @"credit_limit",
            [NSNumber numberWithBool:active], @"active", notes, @"notes", nil];
}

/// Unicode code points: UTF-16 units minus the low surrogates of pairs.
static NSUInteger codePoints(NSString *s)
{
    NSUInteger n = [s length], count = n;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [s characterAtIndex:i];
        if (c >= 0xDC00 && c < 0xE000 && i > 0 && [s characterAtIndex:i - 1] >= 0xD800 && [s characterAtIndex:i - 1] < 0xDC00) count--;
    }
    return count;
}

/// The rules shared with biz-desktop; returns the failing fields in order.
static NSArray *validate(NSDictionary *v)
{
    NSMutableArray *errors = [NSMutableArray array];
    NSUInteger n = codePoints([v objectForKey:@"name"]);
    if (n < 1 || n > 100) [errors addObject:@"name"];
    // '@' and '.' are ASCII, so the email rule can be checked on the UTF-8 bytes.
    const char *email = [[v objectForKey:@"email"] UTF8String], *at = strchr(email, '@');
    BOOL ok = at != NULL && at > email && strchr(at + 1, '@') == NULL;
    if (ok) {
        const char *domain = at + 1;
        size_t len = strlen(domain);
        const char *dot = len >= 3 ? memchr(domain + 1, '.', len - 2) : NULL;
        ok = dot != NULL;
    }
    if (!ok) [errors addObject:@"email"];
    const char *c = [[v objectForKey:@"credit_limit"] UTF8String];
    size_t len = strlen(c);
    ok = len >= 1 && len <= 7;
    for (size_t i = 0; ok && i < len; i++) ok = c[i] >= '0' && c[i] <= '9';
    if (!ok || atol(c) > 1000000) [errors addObject:@"credit_limit"];
    return errors;
}

static NSString *message(NSString *field)
{
    if ([field isEqualToString:@"name"]) return @"Name must be 1 to 100 characters.";
    if ([field isEqualToString:@"email"]) return @"Email must look like name@example.com.";
    return @"Credit limit must be a whole number from 0 to 1000000.";
}

// ---------------------------------------------------------------- HTML

static void put(NSMutableData *out, const char *s) { [out appendBytes:s length:strlen(s)]; }

static void putf(NSMutableData *out, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void putf(NSMutableData *out, const char *format, ...)
{
    char buf[512];
    va_list ap;
    va_start(ap, format);
    int n = vsnprintf(buf, sizeof buf, format, ap);
    va_end(ap);
    [out appendBytes:buf length:(NSUInteger)n];
}

/// HTML-escapes text for element content and attribute values.
static void putEscaped(NSMutableData *out, NSString *s)
{
    const char *p = [s UTF8String], *run = p;
    for (; *p; p++) {
        const char *e = NULL;
        switch (*p) {
        case '&': e = "&amp;"; break;
        case '<': e = "&lt;"; break;
        case '>': e = "&gt;"; break;
        case '"': e = "&quot;"; break;
        case '\'': e = "&#x27;"; break;
        default: continue;
        }
        [out appendBytes:run length:(NSUInteger)(p - run)];
        put(out, e);
        run = p + 1;
    }
    [out appendBytes:run length:(NSUInteger)(p - run)];
}

enum { ROWS_PER_PAGE = 50 };

static NSData *listPage(NSArray *slice, NSUInteger page, NSUInteger pages)
{
    NSMutableData *s = [NSMutableData dataWithCapacity:16384];
    put(s, "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customers</title></head><body>\n<h1>Customers</h1>\n");
    putf(s, "<table data-page=\"%lu\" data-pages=\"%lu\" data-total=\"%lu\">\n", (unsigned long)page, (unsigned long)pages, (unsigned long)total);
    put(s, "<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n");
    for (NSUInteger i = 0; i < [slice count]; i++) {
        NSDictionary *c = [slice objectAtIndex:i];
        long long id_ = [[c objectForKey:@"id"] longLongValue];
        putf(s, "<tr data-id=\"%lld\"><td data-field=\"name\">", id_);
        putEscaped(s, [c objectForKey:@"name"]);
        put(s, "</td><td data-field=\"email\">");
        putEscaped(s, [c objectForKey:@"email"]);
        putf(s, "</td><td data-field=\"credit_limit\">%s</td><td data-field=\"active\">%s</td>",
             [[c objectForKey:@"credit_limit"] UTF8String], [[c objectForKey:@"active"] boolValue] ? "yes" : "no");
        putf(s, "<td><a href=\"/customers/%lld/edit\">Edit</a></td></tr>\n", id_);
    }
    put(s, "</table>\n<p>");
    if (page > 1) putf(s, "<a href=\"/?page=%lu\">Previous</a> ", (unsigned long)page - 1);
    if (page < pages) putf(s, "<a href=\"/?page=%lu\">Next</a>", (unsigned long)page + 1);
    put(s, "</p>\n</body></html>\n");
    return s;
}

static NSData *editPage(long long id_, NSDictionary *v, BOOL saved, NSArray *errors)
{
    NSMutableData *s = [NSMutableData dataWithCapacity:4096];
    putf(s, "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Edit customer %lld</title></head><body>\n<h1>Customer %lld</h1>\n", id_, id_);
    if (saved) put(s, "<p data-saved=\"1\">Saved</p>\n");
    if ([errors count] > 0) {
        putf(s, "<ul data-errors=\"%lu\">\n", (unsigned long)[errors count]);
        for (NSUInteger i = 0; i < [errors count]; i++) {
            NSString *f = [errors objectAtIndex:i];
            putf(s, "<li data-error=\"%s\">%s</li>\n", [f UTF8String], [message(f) UTF8String]);
        }
        put(s, "</ul>\n");
    }
    putf(s, "<form method=\"post\" action=\"/customers/%lld\">\n", id_);
    static const char *fields[4][2] = { { "Name", "name" }, { "Email", "email" }, { "Phone", "phone" }, { "Credit limit", "credit_limit" } };
    for (int k = 0; k < 4; k++) {
        putf(s, "<label>%s <input type=\"text\" name=\"%s\" value=\"", fields[k][0], fields[k][1]);
        putEscaped(s, [v objectForKey:[NSString stringWithUTF8String:fields[k][1]]]);
        put(s, "\"></label><br>\n");
    }
    putf(s, "<label><input type=\"checkbox\" name=\"active\" value=\"1\"%s> Active</label><br>\n",
         [[v objectForKey:@"active"] boolValue] ? " checked" : "");
    put(s, "<label>Notes <textarea name=\"notes\">");
    putEscaped(s, [v objectForKey:@"notes"]);
    put(s, "</textarea></label><br>\n<button type=\"submit\">Save</button>\n</form>\n<p><a href=\"/\">Back to the list</a></p>\n</body></html>\n");
    return s;
}

// ---------------------------------------------------------------- forms and routing

/// Percent-decoding as browsers encode forms: '+' is a space, %XX a byte, then UTF-8.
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

/// Decodes `k=v&k=v...` into a dictionary; a repeated key keeps its last value.
static NSDictionary *parsePairs(NSString *text)
{
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    NSArray *pairs = [text componentsSeparatedByString:@"&"];
    for (NSUInteger i = 0; i < [pairs count]; i++) {
        NSString *pair = [pairs objectAtIndex:i];
        if ([pair length] == 0) continue;
        NSRange eq = [pair rangeOfString:@"="];
        if (eq.location == NSNotFound) [out setObject:@"" forKey:urlDecode(pair)];
        else [out setObject:urlDecode([pair substringFromIndex:eq.location + 1]) forKey:urlDecode([pair substringToIndex:eq.location])];
    }
    return out;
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

/// The index of an existing customer named by a path segment, or -1.
static long long findCustomer(NSString *seg)
{
    long long id_ = parseDecimal(seg);
    return id_ >= 1 && id_ <= (long long)total ? id_ - 1 : -1;
}

static void notFound(int fd) { respond(fd, @"404 Not Found", @"text/plain", @"Not Found", @""); }

static void html(int fd, NSString *status, NSData *page) { respond(fd, status, @"text/html; charset=utf-8", page, @""); }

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
        } else if ([method isEqualToString:@"GET"] && [path isEqualToString:@"/"]) {
            NSUInteger pages = (total + ROWS_PER_PAGE - 1) / ROWS_PER_PAGE;
            NSString *pageText = [parsePairs(query) objectForKey:@"page"];
            long long page = pageText == nil ? 1 : parseDecimal(pageText);
            if (page < 1 || page > (long long)pages) {
                notFound(fd);
            } else {
                NSUInteger first = (NSUInteger)(page - 1) * ROWS_PER_PAGE, count = total - first < ROWS_PER_PAGE ? total - first : ROWS_PER_PAGE;
                [lock lock];
                NSArray *slice = [customers subarrayWithRange:NSMakeRange(first, count)];   // retains the records
                [lock unlock];
                html(fd, @"200 OK", listPage(slice, (NSUInteger)page, pages));
            }
        } else if ([method isEqualToString:@"GET"] && n == 4 && [[segs objectAtIndex:1] isEqualToString:@"customers"] &&
                   [[segs objectAtIndex:3] isEqualToString:@"edit"]) {
            long long k = findCustomer([segs objectAtIndex:2]);
            if (k < 0) {
                notFound(fd);
            } else {
                [lock lock];
                NSDictionary *c = BENCH_AUTORELEASE(BENCH_RETAIN([customers objectAtIndex:(NSUInteger)k]));
                [lock unlock];
                html(fd, @"200 OK", editPage(k + 1, c, [[parsePairs(query) objectForKey:@"saved"] isEqualToString:@"1"], nil));
            }
        } else if ([method isEqualToString:@"POST"] && n == 3 && [[segs objectAtIndex:1] isEqualToString:@"customers"]) {
            long long k = findCustomer([segs objectAtIndex:2]);
            if (k < 0) {
                notFound(fd);
            } else {
                NSString *text = BENCH_AUTORELEASE([[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding]);
                NSDictionary *form = parsePairs(text != nil ? text : @"");
                NSString *fields[5];
                NSString *keys[5] = { @"name", @"email", @"phone", @"credit_limit", @"notes" };
                for (int j = 0; j < 5; j++) {
                    fields[j] = [form objectForKey:keys[j]];
                    if (fields[j] == nil) fields[j] = @"";
                }
                NSDictionary *v = formValues(fields[0], fields[1], fields[2], fields[3], [form objectForKey:@"active"] != nil, fields[4]);
                NSArray *errors = validate(v);
                if ([errors count] > 0) {
                    html(fd, @"422 Unprocessable Entity", editPage(k + 1, v, NO, errors));
                } else {
                    NSMutableDictionary *record = [NSMutableDictionary dictionaryWithDictionary:v];
                    [record setObject:[NSNumber numberWithLongLong:k + 1] forKey:@"id"];
                    [record setObject:[NSString stringWithFormat:@"%ld", atol(fields[3].UTF8String)] forKey:@"credit_limit"];   // "007" -> "7"
                    [lock lock];
                    [customers replaceObjectAtIndex:(NSUInteger)k withObject:record];
                    [lock unlock];
                    respond(fd, @"303 See Other", nil, @"", [NSString stringWithFormat:@"Location: /customers/%lld/edit?saved=1\r\n", k + 1]);
                }
            }
        } else {
            notFound(fd);                 // unknown path or method (its body was read)
        }
        closeConnection(fd);
    }
}

@end

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 3) {
            fprintf(stderr, "usage: biz-web port customers-path\n");
            return 1;
        }
        signal(SIGPIPE, SIG_IGN);         // a client hanging up early must not kill the server
        jsonInit();
        lock = [[NSLock alloc] init];
        NSData *data = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[2]]];
        id list = member(jsonParse([data bytes], [data length]), @"customers");
        if (![list isKindOfClass:[NSArray class]]) {
            fprintf(stderr, "cannot read the customers file %s\n", argv[2]);
            return 1;
        }
        customers = BENCH_RETAIN([NSMutableArray arrayWithCapacity:[list count]]);
        for (NSUInteger i = 0; i < [list count]; i++) {
            id c = [list objectAtIndex:i];
            long long id_, credit;
            NSString *name = jsonStr(member(c, @"name")), *email = jsonStr(member(c, @"email"));
            NSString *phone = jsonStr(member(c, @"phone")), *notes = jsonStr(member(c, @"notes"));
            id active = member(c, @"active");
            if (!jsonInt(member(c, @"id"), &id_) || id_ != (long long)i + 1 || !jsonInt(member(c, @"credit_limit"), &credit) ||
                name == nil || email == nil || phone == nil || notes == nil || (active != jsonTrue && active != jsonFalse)) {
                fprintf(stderr, "bad customer record %lu\n", (unsigned long)i + 1);
                return 1;
            }
            NSMutableDictionary *record = [NSMutableDictionary dictionaryWithDictionary:
                formValues(name, email, phone, [NSString stringWithFormat:@"%lld", credit], active == jsonTrue, notes)];
            [record setObject:[NSNumber numberWithLongLong:id_] forKey:@"id"];
            [customers addObject:record];
        }
        total = [customers count];

        int server = listenOn(atoi(argv[1]));
        if (server < 0) {
            perror("listen");
            return 1;
        }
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
