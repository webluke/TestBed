// Task: biz-desktop - customer records desktop client: load the records over HTTP, show them in a
// list, edit one in a form, validate, save it back (customer A through the HTTP client API,
// customer B through a hand-written HTTP/1.1 exchange on a TCP socket).
//
// HTTP: Foundation's NSURLConnection +sendSynchronousRequest:returningResponse:error: for the list
// load and customer A. It is deprecated on macOS in favour of NSURLSession, but NSURLSession needs
// blocks, which GNUstep with the GCC runtime does not have, and NSURLConnection is the HTTP client
// API both Foundations share. Customer B goes over POSIX sockets from C (as in http) with
// `Connection: close` requests, read until the server closes.
//
// JSON: the same small hand-written parser as orders-api, into Foundation objects: GNUstep Base's
// NSJSONSerialization rejects valid JSON when a surrogate pair lands on its internal 64-character
// boundary (see the json task), and the customer data has emoji. The PUT body is written by hand
// in the required field order.
//
// GUI: AppKit (tier 2; Apple AppKit on macOS, GNUstep GUI on Linux): an NSTableView with a data
// source in an NSScrollView for the list, NSTextFields, an NSButton check box, an NSTextView for
// the notes and a Save NSButton, in a window titled "Customers". As in ui-list, the table is
// view-based on macOS and cell-based on GNUstep (which has no view-based tables), and a row's text
// is read back from the row's view (macOS) or the way the table fetches it, from its data source
// for its column (GNUstep). A changed row is reloaded.
//
// Memory management: the file builds with ARC (macOS) and manual reference counting (GNUstep):
// alloc/init objects are released through BENCH_RELEASE / BENCH_AUTORELEASE, no-ops under ARC.

#import <AppKit/AppKit.h>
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
#define BENCH_RELEASE(obj) ((void)0)
#define BENCH_AUTORELEASE(obj) (obj)
#else
#define BENCH_RETAIN(obj) [(obj) retain]
#define BENCH_RELEASE(obj) [(obj) release]
#define BENCH_AUTORELEASE(obj) [(obj) autorelease]
#endif

#ifdef GNUSTEP
#define CHECK_ON NSOnState
#define CHECK_OFF NSOffState
#define CHECKBOX_TYPE NSSwitchButton
#else
#define CHECK_ON NSControlStateValueOn
#define CHECK_OFF NSControlStateValueOff
#define CHECKBOX_TYPE NSButtonTypeSwitch
#endif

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

// ---------------------------------------------------------------- values and validation

static void fail(NSString *message)
{
    fprintf(stderr, "biz-desktop: %s\n", [message UTF8String]);
    exit(1);
}

/// The six editable values as the widgets hold them (credit limit as text, active as NSNumber).
static NSMutableDictionary *valuesFromRecord(id c)
{
    long long credit;
    NSString *keys[4] = { @"name", @"email", @"phone", @"notes" };
    NSMutableDictionary *v = [NSMutableDictionary dictionary];
    for (int k = 0; k < 4; k++) {
        NSString *s = jsonStr(member(c, keys[k]));
        if (s == nil) return nil;
        [v setObject:s forKey:keys[k]];
    }
    id active = member(c, @"active");
    if (!jsonInt(member(c, @"credit_limit"), &credit) || (active != jsonTrue && active != jsonFalse)) return nil;
    [v setObject:[NSString stringWithFormat:@"%lld", credit] forKey:@"credit_limit"];
    [v setObject:[NSNumber numberWithBool:active == jsonTrue] forKey:@"active"];
    return v;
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

/// The rules shared with biz-web; returns the failing fields in order.
static NSArray *validate(NSDictionary *v)
{
    NSMutableArray *errors = [NSMutableArray array];
    NSUInteger n = codePoints([v objectForKey:@"name"]);
    if (n < 1 || n > 100) [errors addObject:@"name"];
    // '@' and '.' are ASCII, so the email rule can be checked on the UTF-8 bytes.
    const char *email = [[v objectForKey:@"email"] UTF8String], *at = strchr(email, '@');
    BOOL ok = at != NULL && at > email && strchr(at + 1, '@') == NULL;
    if (ok) {
        size_t len = strlen(at + 1);
        ok = len >= 3 && memchr(at + 2, '.', len - 2) != NULL;
    }
    if (!ok) [errors addObject:@"email"];
    const char *c = [[v objectForKey:@"credit_limit"] UTF8String];
    size_t len = strlen(c);
    ok = len >= 1 && len <= 7;
    for (size_t i = 0; ok && i < len; i++) ok = c[i] >= '0' && c[i] <= '9';
    if (!ok || atol(c) > 1000000) [errors addObject:@"credit_limit"];
    return errors;
}

/// Appends `s` as a JSON string literal: escapes `"`, `\` and control characters, the rest raw UTF-8.
static void appendJSONString(NSMutableData *out, NSString *s)
{
    const unsigned char *p = (const unsigned char *)[s UTF8String];
    [out appendBytes:"\"" length:1];
    for (; *p; p++) {
        char esc[8];
        const char *e = NULL;
        switch (*p) {
        case '"': e = "\\\""; break;
        case '\\': e = "\\\\"; break;
        case '\n': e = "\\n"; break;
        case '\r': e = "\\r"; break;
        case '\t': e = "\\t"; break;
        default:
            if (*p < 0x20) {
                snprintf(esc, sizeof esc, "\\u%04x", *p);
                e = esc;
            }
        }
        if (e != NULL) [out appendBytes:e length:strlen(e)]; else [out appendBytes:p length:1];
    }
    [out appendBytes:"\"" length:1];
}

/// The PUT body: the seven fields in the required order.
static NSData *putBody(long long cid, NSDictionary *v)
{
    NSMutableData *out = [NSMutableData data];
    NSString *head = [NSString stringWithFormat:@"{\"id\":%lld,\"name\":", cid];
    [out appendData:[head dataUsingEncoding:NSUTF8StringEncoding]];
    appendJSONString(out, [v objectForKey:@"name"]);
    [out appendBytes:",\"email\":" length:9];
    appendJSONString(out, [v objectForKey:@"email"]);
    [out appendBytes:",\"phone\":" length:9];
    appendJSONString(out, [v objectForKey:@"phone"]);
    NSString *mid = [NSString stringWithFormat:@",\"credit_limit\":%ld,\"active\":%s,\"notes\":",
                     atol([[v objectForKey:@"credit_limit"] UTF8String]), [[v objectForKey:@"active"] boolValue] ? "true" : "false"];
    [out appendData:[mid dataUsingEncoding:NSUTF8StringEncoding]];
    appendJSONString(out, [v objectForKey:@"notes"]);
    [out appendBytes:"}" length:1];
    return out;
}

/// Output escaping: `\`, newline and tab as two characters each.
static NSString *esc(NSString *s)
{
    NSMutableString *m = [NSMutableString stringWithString:s];
    [m replaceOccurrencesOfString:@"\\" withString:@"\\\\" options:0 range:NSMakeRange(0, [m length])];
    [m replaceOccurrencesOfString:@"\n" withString:@"\\n" options:0 range:NSMakeRange(0, [m length])];
    [m replaceOccurrencesOfString:@"\t" withString:@"\\t" options:0 range:NSMakeRange(0, [m length])];
    return m;
}

// ---------------------------------------------------------------- HTTP

/// One request through NSURLConnection: the status, and the body in `*body`.
static NSInteger fetch(NSURLRequest *request, NSData **body)
{
    NSURLResponse *response = nil;
    NSError *error = nil;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    *body = [NSURLConnection sendSynchronousRequest:request returningResponse:&response error:&error];
#pragma clang diagnostic pop
    if (*body == nil || ![response isKindOfClass:[NSHTTPURLResponse class]]) {
        fail([NSString stringWithFormat:@"%@ %@: %@", [request HTTPMethod], [request URL], error]);
    }
    return [(NSHTTPURLResponse *)response statusCode];
}

/// One hand-written HTTP/1.1 exchange on a new TCP connection (`Connection: close`).
static NSInteger rawExchange(int port, const char *method, NSString *path, NSData *body, NSData **responseBody)
{
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (fd < 0 || connect(fd, (struct sockaddr *)&addr, sizeof addr) != 0) fail(@"cannot connect to the records server");

    NSMutableString *head = [NSMutableString stringWithFormat:@"%s %@ HTTP/1.1\r\nHost: 127.0.0.1:%d\r\n", method, path, port];
    if (body != nil) [head appendFormat:@"Content-Type: application/json\r\nContent-Length: %lu\r\n", (unsigned long)[body length]];
    [head appendString:@"Connection: close\r\n\r\n"];
    NSMutableData *request = [NSMutableData dataWithData:[head dataUsingEncoding:NSUTF8StringEncoding]];
    if (body != nil) [request appendData:body];
    const char *p = [request bytes];
    size_t left = [request length];
    while (left > 0) {
        ssize_t n = send(fd, p, left, 0);
        if (n <= 0) fail(@"send failed");
        p += n;
        left -= (size_t)n;
    }

    NSMutableData *data = [NSMutableData data];
    char chunk[16384];
    ssize_t n;
    while ((n = recv(fd, chunk, sizeof chunk, 0)) > 0) [data appendBytes:chunk length:(NSUInteger)n];
    close(fd);

    const char *bytes = [data bytes];
    size_t length = [data length];
    const char *headEnd = NULL;
    for (size_t i = 0; i + 4 <= length; i++) {
        if (memcmp(bytes + i, "\r\n\r\n", 4) == 0) { headEnd = bytes + i; break; }
    }
    if (headEnd == NULL || length < 12 || memcmp(bytes, "HTTP/1.", 7) != 0) fail(@"bad response");
    NSInteger status = atoi(strchr(bytes, ' ') + 1);
    size_t bodyLength = length - (size_t)(headEnd - bytes) - 4;
    for (const char *h = strstr(bytes, "\r\n") + 2; h < headEnd;) {
        const char *e = strstr(h, "\r\n");
        if ((size_t)(e - h) > 15 && strncasecmp(h, "content-length:", 15) == 0) {
            size_t declared = strtoul(h + 15, NULL, 10);
            if (declared < bodyLength) bodyLength = declared;
        }
        h = e + 2;
    }
    *responseBody = [NSData dataWithBytes:headEnd + 4 length:bodyLength];
    return status;
}

// ---------------------------------------------------------------- window

/// Serves the list items to the table on demand.
@interface CustomerList : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
@public
    NSMutableArray *items;
}
@end

@implementation CustomerList

#if !__has_feature(objc_arc)
- (void)dealloc
{
    [items release];
    [super dealloc];
}
#endif

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
    (void)tableView;
    return (NSInteger)[items count];
}

#ifdef GNUSTEP
- (id)tableView:(NSTableView *)tableView objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    (void)tableView;
    (void)column;
    return [items objectAtIndex:(NSUInteger)row];
}
#else
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    (void)column;
    NSTextField *field = [tableView makeViewWithIdentifier:@"item" owner:self];
    if (field == nil) {
        field = BENCH_AUTORELEASE([[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 280, 17)]);
        [field setEditable:NO];
        [field setBezeled:NO];
        [field setDrawsBackground:NO];
        [field setIdentifier:@"item"];        // lets the table reuse the field for other rows
    }
    [field setStringValue:[items objectAtIndex:(NSUInteger)row]];
    return field;
}
#endif

@end

static NSWindow *window;
static NSTableView *table;
static CustomerList *source;
static NSTextField *idLabel, *nameField, *emailField, *phoneField, *creditField;
static NSButton *activeBox;
static NSTextView *notesView;

/// A frame given from the top-left of the 800x600 content area, as the layout is written.
static NSRect frameAt(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { return NSMakeRect(x, 600 - y - h, w, h); }

static NSTextField *label(NSString *text, NSRect frame)
{
    NSTextField *l = BENCH_AUTORELEASE([[NSTextField alloc] initWithFrame:frame]);
    [l setStringValue:text];
    [l setEditable:NO];
    [l setSelectable:NO];
    [l setBezeled:NO];
    [l setDrawsBackground:NO];
    [[window contentView] addSubview:l];
    return l;
}

static NSTextField *textField(NSRect frame)
{
    NSTextField *f = BENCH_AUTORELEASE([[NSTextField alloc] initWithFrame:frame]);
    [f setEditable:YES];
    [[window contentView] addSubview:f];
    return f;
}

/// Creates the "Customers" window with the list and the form.
static void makeWindow(NSArray *items)
{
    window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 800, 600)
                                         styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
                                           backing:NSBackingStoreBuffered
                                             defer:NO];
    [window setReleasedWhenClosed:NO];
    [window setTitle:@"Customers"];

    source = [[CustomerList alloc] init];
    source->items = BENCH_RETAIN([NSMutableArray arrayWithArray:items]);
    table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 300, 580)];
    NSTableColumn *column = BENCH_AUTORELEASE([[NSTableColumn alloc] initWithIdentifier:@"item"]);
    [column setWidth:280];
    [table addTableColumn:column];
    [table setHeaderView:nil];
    [table setDataSource:source];
    [table setDelegate:source];
    NSScrollView *listScroll = BENCH_AUTORELEASE([[NSScrollView alloc] initWithFrame:frameAt(10, 10, 300, 580)]);
    [listScroll setHasVerticalScroller:YES];
    [listScroll setDocumentView:table];
    [[window contentView] addSubview:listScroll];

    NSString *labels[6] = { @"Id", @"Name", @"Email", @"Phone", @"Credit limit", @"Notes" };
    for (int i = 0; i < 6; i++) label(labels[i], frameAt(330, 14 + i * 36, 100, 20));
    idLabel = BENCH_RETAIN(label(@"", frameAt(440, 14, 200, 20)));
    nameField = BENCH_RETAIN(textField(frameAt(440, 46, 340, 24)));
    emailField = BENCH_RETAIN(textField(frameAt(440, 82, 340, 24)));
    phoneField = BENCH_RETAIN(textField(frameAt(440, 118, 340, 24)));
    creditField = BENCH_RETAIN(textField(frameAt(440, 154, 340, 24)));

    NSScrollView *notesScroll = BENCH_AUTORELEASE([[NSScrollView alloc] initWithFrame:frameAt(440, 190, 340, 200)]);
    [notesScroll setHasVerticalScroller:YES];
    [notesScroll setBorderType:NSBezelBorder];
    notesView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 320, 200)];
    [notesScroll setDocumentView:notesView];
    [[window contentView] addSubview:notesScroll];

    activeBox = [[NSButton alloc] initWithFrame:frameAt(440, 400, 200, 24)];
    [activeBox setButtonType:CHECKBOX_TYPE];
    [activeBox setTitle:@"Active"];
    [[window contentView] addSubview:activeBox];
    NSButton *save = BENCH_AUTORELEASE([[NSButton alloc] initWithFrame:frameAt(440, 440, 100, 32)]);
    [save setTitle:@"Save"];
    [[window contentView] addSubview:save];
    [table reloadData];
}

static void selectRow(long long index)
{
    [table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)index] byExtendingSelection:NO];
    [table scrollRowToVisible:(NSInteger)index];
}

static void setField(NSString *key, id value)
{
    if ([key isEqualToString:@"active"]) [activeBox setState:[value boolValue] ? CHECK_ON : CHECK_OFF];
    else if ([key isEqualToString:@"name"]) [nameField setStringValue:value];
    else if ([key isEqualToString:@"email"]) [emailField setStringValue:value];
    else if ([key isEqualToString:@"phone"]) [phoneField setStringValue:value];
    else if ([key isEqualToString:@"credit_limit"]) [creditField setStringValue:value];
    else if ([key isEqualToString:@"notes"]) [notesView setString:value];
    else fail([NSString stringWithFormat:@"unknown field %@", key]);
}

/// The six values, read back from the widgets.
static NSDictionary *readForm(void)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:[nameField stringValue], @"name", [emailField stringValue], @"email",
            [phoneField stringValue], @"phone", [creditField stringValue], @"credit_limit",
            [NSNumber numberWithBool:[activeBox state] == CHECK_ON], @"active", [NSString stringWithString:[notesView string]], @"notes", nil];
}

/// Selects item id-1 and fills the form from a record's values.
static void fill(long long cid, NSDictionary *v)
{
    selectRow(cid - 1);
    [idLabel setStringValue:[NSString stringWithFormat:@"%lld", cid]];
    NSString *keys[6] = { @"name", @"email", @"phone", @"credit_limit", @"active", @"notes" };
    for (int k = 0; k < 6; k++) setField(keys[k], [v objectForKey:keys[k]]);
}

/// Sets the fields an edit lists (strings, `active` a boolean) into their widgets.
static void applyEdit(id edit)
{
    if (![edit isKindOfClass:[NSDictionary class]]) fail(@"an edit is not an object");
    NSArray *keys = [edit allKeys];
    for (NSUInteger i = 0; i < [keys count]; i++) {
        NSString *key = [keys objectAtIndex:i];
        id value = [edit objectForKey:key];
        if ([key isEqualToString:@"active"]) {
            if (value != jsonTrue && value != jsonFalse) fail(@"active is not a boolean");
            setField(key, [NSNumber numberWithBool:value == jsonTrue]);
        } else {
            if (jsonStr(value) == nil) fail([NSString stringWithFormat:@"%@ is not a string", key]);
            setField(key, value);
        }
    }
}

static void setItem(long long index, NSString *text)
{
    [source->items replaceObjectAtIndex:(NSUInteger)index withObject:text];
#ifdef GNUSTEP
    [table reloadData];
#else
    [table reloadDataForRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)index] columnIndexes:[NSIndexSet indexSetWithIndex:0]];
#endif
}

/// The text the table shows in `row`.
static NSString *rowText(long long row)
{
#ifdef GNUSTEP
    NSTableColumn *column = [[table tableColumns] objectAtIndex:0];
    return [[table dataSource] tableView:table objectValueForTableColumn:column row:(NSInteger)row];
#else
    return [(NSTextField *)[table viewAtColumn:0 row:(NSInteger)row makeIfNecessary:YES] stringValue];
#endif
}

/// BENCH_HOLD_MS exists only for screenshots: how long to keep the window up after printing, or -1.
static long holdMs(void)
{
    const char *s = getenv("BENCH_HOLD_MS");
    char *end;
    long ms = s != NULL && *s ? strtol(s, &end, 10) : -1;
    return s != NULL && *s && *end == '\0' && ms >= 0 ? ms : -1;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 3) {
            fprintf(stderr, "usage: biz-desktop port edits-path\n");
            return 2;
        }
        signal(SIGPIPE, SIG_IGN);
        jsonInit();
        int port = atoi(argv[1]);
        NSData *editsData = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[2]]];
        id edits = jsonParse([editsData bytes], [editsData length]);
        id editA = member(edits, @"a"), editB = member(edits, @"b");
        long long a, b;
        if (!jsonInt(member(editA, @"id"), &a) || !jsonInt(member(editB, @"id"), &b)) fail(@"cannot read the edits file");
        NSString *base = [NSString stringWithFormat:@"http://127.0.0.1:%d", port];

        // 1. Load the customers (HTTP client API).
        NSData *body;
        NSInteger status = fetch([NSURLRequest requestWithURL:[NSURL URLWithString:[base stringByAppendingString:@"/customers"]]], &body);
        id customers = member(jsonParse([body bytes], [body length]), @"customers");
        if (status != 200 || ![customers isKindOfClass:[NSArray class]]) fail(@"GET /customers: not the customers JSON");
        NSMutableArray *items = [NSMutableArray arrayWithCapacity:[customers count]];
        for (NSUInteger i = 0; i < [customers count]; i++) {
            id c = [customers objectAtIndex:i];
            long long cid;
            if (!jsonInt(member(c, @"id"), &cid) || jsonStr(member(c, @"name")) == nil) fail(@"bad customer record");
            [items addObject:[NSString stringWithFormat:@"%lld %@", cid, member(c, @"name")]];
        }

        // 2. The window.
        [NSApplication sharedApplication];
#ifndef GNUSTEP
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];   // a regular app, even from a shell
#endif
        makeWindow(items);
        [window makeKeyAndOrderFront:nil];
        [window display];                                         // draws the whole view hierarchy now
        [window displayIfNeeded];

        // 3. Customer A (HTTP client API).
        if (a < 1 || a > (long long)[customers count]) fail(@"customer A was not loaded");
        NSDictionary *recordA = valuesFromRecord([customers objectAtIndex:(NSUInteger)(a - 1)]);
        if (recordA == nil) fail(@"customer A: bad record");
        fill(a, recordA);
        applyEdit(member(editA, @"invalid"));
        NSArray *aErrors = validate(readForm());
        if ([aErrors count] == 0) fail(@"customer A: the invalid edit passed validation");
        applyEdit(member(editA, @"valid"));
        NSDictionary *va = readForm();
        if ([validate(va) count] != 0) fail(@"customer A: the valid edit was rejected");
        NSMutableURLRequest *put = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"%@/customers/%lld", base, a]]];
        [put setHTTPMethod:@"PUT"];
        [put setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        [put setHTTPBody:putBody(a, va)];
        NSInteger aStatus = fetch(put, &body);
        setItem(a - 1, [NSString stringWithFormat:@"%lld %@", a, [va objectForKey:@"name"]]);

        // 4. Customer B (raw socket).
        selectRow(b - 1);
        status = rawExchange(port, "GET", [NSString stringWithFormat:@"/customers/%lld", b], nil, &body);
        NSDictionary *recordB = valuesFromRecord(jsonParse([body bytes], [body length]));
        if (status != 200 || recordB == nil) fail(@"GET /customers/<B>: not a record");
        fill(b, recordB);
        applyEdit(member(editB, @"valid"));
        NSDictionary *vb = readForm();
        if ([validate(vb) count] != 0) fail(@"customer B: the valid edit was rejected");
        NSInteger bStatus = rawExchange(port, "PUT", [NSString stringWithFormat:@"/customers/%lld", b], putBody(b, vb), &body);
        setItem(b - 1, [NSString stringWithFormat:@"%lld %@", b, [vb objectForKey:@"name"]]);
        [window displayIfNeeded];

        // 5. Read everything back from the widgets.
        NSDictionary *form = readForm();
        NSMutableString *out = [NSMutableString string];
        [out appendFormat:@"window=%@\ncustomers=%ld\n", esc([window title]), (long)[table numberOfRows]];
        [out appendFormat:@"a.id=%lld\na.errors=%@\na.status=%ld\n", a, [aErrors componentsJoinedByString:@","], (long)aStatus];
        [out appendFormat:@"b.id=%lld\nb.status=%ld\n", b, (long)bStatus];
        [out appendFormat:@"list.a=%@\nlist.b=%@\nform.id=%@\n", esc(rowText(a - 1)), esc(rowText(b - 1)), esc([idLabel stringValue])];
        [out appendFormat:@"form.name=%@\nform.email=%@\nform.phone=%@\n", esc([form objectForKey:@"name"]),
                          esc([form objectForKey:@"email"]), esc([form objectForKey:@"phone"])];
        [out appendFormat:@"form.credit_limit=%@\nform.active=%s\nform.notes=%@\n", esc([form objectForKey:@"credit_limit"]),
                          [[form objectForKey:@"active"] boolValue] ? "true" : "false", esc([form objectForKey:@"notes"])];
        NSData *text = [out dataUsingEncoding:NSUTF8StringEncoding];
        fwrite([text bytes], 1, [text length], stdout);
        fflush(stdout);

        long hold = holdMs();
        if (hold >= 0) {                                          // screenshots only: keep the event loop running
            NSDate *until = [NSDate dateWithTimeIntervalSinceNow:hold / 1000.0];
            NSEvent *event;
            while ((event = [NSApp nextEventMatchingMask:NSUIntegerMax untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES]) != nil) {
                [NSApp sendEvent:event];
            }
        }
        [window close];
        [table setDataSource:nil];
        [table setDelegate:nil];
    }
    return 0;
}
