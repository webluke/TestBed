/*
 * Task: biz-desktop - customer records desktop client: load customers from the records server,
 * show them in a list and an edit form, validate and save two edits, read the widgets back.
 *
 * GUI: ISO C has no GUI, so this is GUI tier 3, the operating system's own API, as in ui-window
 * and ui-list. Windows (Win32): a LISTBOX (bulk-filled with LB_INITSTORAGE + LB_ADDSTRING while
 * WM_SETREDRAW is off), a STATIC label for the id, four single-line EDIT controls (ES_AUTOHSCROLL,
 * so long names are not cut off), an auto check box, a multi-line EDIT for the notes and a Save
 * button. Values go into the widgets with SetWindowTextW / BM_SETCHECK and are read back with
 * GetWindowTextW / BM_GETCHECK (UTF-8 <-> UTF-16 with MultiByteToWideChar); the multi-line edit
 * uses "\r\n", converted on the way in and out. Updating a list item is delete + insert at its
 * index. macOS (AppKit through the Objective-C runtime's C API, as ui-list): an NSTableView with a
 * data source class built at run time, NSTextFields, an NSButton check box and an NSTextView for
 * the notes. The save step is what the Save button would run, called directly (as a test driver
 * would). Linux is not supported: Xlib has no list control (see lang.json).
 *
 * HTTP: C's standard library has no HTTP client, so customer A uses the platform SDK's HTTP client
 * API for GET /customers and the PUT: WinHTTP on Windows (WinHttpOpen with no proxy,
 * WinHttpSendRequest, WinHttpReadData), NSURLSession on macOS (a data task whose completion
 * handler is a C block - Apple clang compiles blocks in C - signalling a dispatch semaphore).
 * Customer B is loaded and saved with hand-written HTTP/1.1 requests over TCP sockets. JSON: a small hand-written RFC 8259 parser (index-linked node array)
 * and a serializer that writes the PUT body in the contract's field order with canonical escaping.
 * If BENCH_HOLD_MS is set, the window stays up that long after the output (screenshots only).
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  include <winsock2.h>
#  include <ws2tcpip.h>
#  include <windows.h>
#  include <winhttp.h>
#  include <wchar.h>
typedef SOCKET socket_t;
#  define CLOSE_SOCKET closesocket
#else
#  include <arpa/inet.h>
#  include <netinet/in.h>
#  include <sys/socket.h>
#  include <unistd.h>
typedef int socket_t;
#  define INVALID_SOCKET (-1)
#  define CLOSE_SOCKET close
#endif

static void die(const char *msg)
{
    fprintf(stderr, "biz-desktop: %s\n", msg);
    exit(1);
}

static void *xrealloc(void *p, size_t n)
{
    p = realloc(p, n ? n : 1);
    if (!p)
        die("out of memory");
    return p;
}

static char *read_file(const char *path, size_t *size_out)
{
    FILE *f = fopen(path, "rb");
    if (!f)
        die("cannot open the edits file");
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *buf = xrealloc(NULL, (size_t)size + 1);
    if (fread(buf, 1, (size_t)size, f) != (size_t)size)
        die("read error");
    fclose(f);
    buf[size] = '\0';
    *size_out = (size_t)size;
    return buf;
}

/* ------------------------------------------------------------------ JSON parser */

enum { J_NULL, J_FALSE, J_TRUE, J_NUM, J_STR, J_ARR, J_OBJ };

typedef struct {
    int type;
    const char *s;                /* J_STR: decoded bytes; J_NUM: raw text */
    size_t len;
    int is_int;                   /* J_NUM without fraction or exponent */
    const char *key;              /* member of an object: its decoded key */
    size_t key_len;
    int first, next;              /* children of arrays/objects, sibling link; -1 = none */
} JNode;

typedef struct {
    const char *p, *end;
    char *out;                    /* decoded strings go here (never longer than the input) */
    JNode *nodes;
    int n, cap;
    int depth;
} JParser;

static int j_new(JParser *j, int type)
{
    if (j->n == j->cap) {
        j->cap = j->cap ? j->cap * 2 : 64;
        j->nodes = xrealloc(j->nodes, (size_t)j->cap * sizeof(JNode));
    }
    JNode *x = &j->nodes[j->n];
    memset(x, 0, sizeof *x);
    x->type = type;
    x->first = x->next = -1;
    return j->n++;
}

static void j_ws(JParser *j)
{
    while (j->p < j->end && (*j->p == ' ' || *j->p == '\t' || *j->p == '\n' || *j->p == '\r'))
        j->p++;
}

static int hex4(const char *p, unsigned *v)
{
    *v = 0;
    for (int i = 0; i < 4; i++) {
        char c = p[i];
        int d = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
        if (d < 0)
            return 0;
        *v = *v * 16 + (unsigned)d;
    }
    return 1;
}

static char *put_utf8(char *o, unsigned cp)
{
    if (cp < 0x80) {
        *o++ = (char)cp;
    } else if (cp < 0x800) {
        *o++ = (char)(0xC0 | cp >> 6);
        *o++ = (char)(0x80 | (cp & 0x3F));
    } else if (cp < 0x10000) {
        *o++ = (char)(0xE0 | cp >> 12);
        *o++ = (char)(0x80 | (cp >> 6 & 0x3F));
        *o++ = (char)(0x80 | (cp & 0x3F));
    } else {
        *o++ = (char)(0xF0 | cp >> 18);
        *o++ = (char)(0x80 | (cp >> 12 & 0x3F));
        *o++ = (char)(0x80 | (cp >> 6 & 0x3F));
        *o++ = (char)(0x80 | (cp & 0x3F));
    }
    return o;
}

/* Parses a string at j->p (on the opening quote); sets *s and *len to the decoded bytes. */
static int j_string(JParser *j, const char **s, size_t *len)
{
    j->p++;
    char *o = j->out, *start = o;
    while (j->p < j->end) {
        unsigned char c = (unsigned char)*j->p++;
        if (c == '"') {
            *s = start;
            *len = (size_t)(o - start);
            j->out = o;
            return 1;
        }
        if (c < 0x20)
            return 0;
        if (c != '\\') {
            *o++ = (char)c;
            continue;
        }
        if (j->p >= j->end)
            return 0;
        char e = *j->p++;
        switch (e) {
        case '"': *o++ = '"'; break;
        case '\\': *o++ = '\\'; break;
        case '/': *o++ = '/'; break;
        case 'b': *o++ = '\b'; break;
        case 'f': *o++ = '\f'; break;
        case 'n': *o++ = '\n'; break;
        case 'r': *o++ = '\r'; break;
        case 't': *o++ = '\t'; break;
        case 'u': {
            unsigned cp, lo;
            if (j->end - j->p < 4 || !hex4(j->p, &cp))
                return 0;
            j->p += 4;
            if (cp >= 0xD800 && cp < 0xDC00 && j->end - j->p >= 6 && j->p[0] == '\\' && j->p[1] == 'u' &&
                hex4(j->p + 2, &lo) && lo >= 0xDC00 && lo < 0xE000) {
                cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                j->p += 6;
            }
            o = put_utf8(o, cp);
            break;
        }
        default: return 0;
        }
    }
    return 0;
}

static int j_value(JParser *j);

static int j_number(JParser *j)
{
    const char *s = j->p;
    int is_int = 1;
    if (j->p < j->end && *j->p == '-')
        j->p++;
    if (j->p < j->end && *j->p == '0') {
        j->p++;
    } else if (j->p < j->end && *j->p >= '1' && *j->p <= '9') {
        while (j->p < j->end && *j->p >= '0' && *j->p <= '9')
            j->p++;
    } else {
        return -1;
    }
    if (j->p < j->end && *j->p == '.') {
        is_int = 0;
        j->p++;
        if (j->p >= j->end || *j->p < '0' || *j->p > '9')
            return -1;
        while (j->p < j->end && *j->p >= '0' && *j->p <= '9')
            j->p++;
    }
    if (j->p < j->end && (*j->p == 'e' || *j->p == 'E')) {
        is_int = 0;
        j->p++;
        if (j->p < j->end && (*j->p == '+' || *j->p == '-'))
            j->p++;
        if (j->p >= j->end || *j->p < '0' || *j->p > '9')
            return -1;
        while (j->p < j->end && *j->p >= '0' && *j->p <= '9')
            j->p++;
    }
    int n = j_new(j, J_NUM);
    j->nodes[n].s = s;
    j->nodes[n].len = (size_t)(j->p - s);
    j->nodes[n].is_int = is_int;
    return n;
}

static int j_literal(JParser *j, const char *word, int type)
{
    size_t n = strlen(word);
    if ((size_t)(j->end - j->p) < n || memcmp(j->p, word, n) != 0)
        return -1;
    j->p += n;
    return j_new(j, type);
}

/* Parses one value; returns its node index or -1 on a syntax error. */
static int j_value(JParser *j)
{
    j_ws(j);
    if (j->p >= j->end || ++j->depth > 256)
        return -1;
    int result = -1;
    char c = *j->p;
    if (c == '{' || c == '[') {
        int obj = c == '{';
        result = j_new(j, obj ? J_OBJ : J_ARR);
        j->p++;
        j_ws(j);
        int last = -1;
        if (j->p < j->end && *j->p == (obj ? '}' : ']')) {
            j->p++;
        } else {
            for (;;) {
                const char *key = NULL;
                size_t key_len = 0;
                if (obj) {
                    j_ws(j);
                    if (j->p >= j->end || *j->p != '"' || !j_string(j, &key, &key_len))
                        return -1;
                    j_ws(j);
                    if (j->p >= j->end || *j->p++ != ':')
                        return -1;
                }
                int v = j_value(j);
                if (v < 0)
                    return -1;
                j->nodes[v].key = key;
                j->nodes[v].key_len = key_len;
                if (last < 0)
                    j->nodes[result].first = v;
                else
                    j->nodes[last].next = v;
                last = v;
                j_ws(j);
                if (j->p < j->end && *j->p == ',') {
                    j->p++;
                    continue;
                }
                if (j->p < j->end && *j->p == (obj ? '}' : ']')) {
                    j->p++;
                    break;
                }
                return -1;
            }
        }
    } else if (c == '"') {
        const char *s;
        size_t len;
        if (!j_string(j, &s, &len))
            return -1;
        result = j_new(j, J_STR);
        j->nodes[result].s = s;
        j->nodes[result].len = len;
    } else if (c == 't') {
        result = j_literal(j, "true", J_TRUE);
    } else if (c == 'f') {
        result = j_literal(j, "false", J_FALSE);
    } else if (c == 'n') {
        result = j_literal(j, "null", J_NULL);
    } else {
        result = j_number(j);
    }
    j->depth--;
    return result;
}

/* Parses a whole document. Returns the root node, or -1 if it is not valid JSON. */
static int j_parse(JParser *j, const char *text, size_t len)
{
    free(j->nodes);
    free(j->out);
    memset(j, 0, sizeof *j);
    j->p = text;
    j->end = text + len;
    j->out = xrealloc(NULL, len + 1);
    char *out_start = j->out;
    int root = j_value(j);
    j_ws(j);
    if (root >= 0 && j->p != j->end)
        root = -1;
    j->out = out_start;                       /* keep the buffer start for free() */
    return root;
}

static void j_free(JParser *j)
{
    free(j->nodes);
    free(j->out);
    memset(j, 0, sizeof *j);
}

/* The member `key` of object node obj (the last one if repeated), or -1. */
static int j_get(const JParser *j, int obj, const char *key)
{
    int found = -1;
    if (obj < 0 || j->nodes[obj].type != J_OBJ)
        return -1;
    size_t n = strlen(key);
    for (int c = j->nodes[obj].first; c >= 0; c = j->nodes[c].next)
        if (j->nodes[c].key_len == n && memcmp(j->nodes[c].key, key, n) == 0)
            found = c;
    return found;
}

/* An integer node's value; *ok = 0 if it is not an integer or does not fit in int64. */
static int64_t j_int(const JParser *j, int node, int *ok)
{
    *ok = 0;
    if (node < 0 || j->nodes[node].type != J_NUM || !j->nodes[node].is_int)
        return 0;
    const char *s = j->nodes[node].s;
    size_t len = j->nodes[node].len, i = 0;
    int neg = s[0] == '-';
    i = (size_t)neg;
    if (len - i > 18)
        return INT64_MAX;                     /* an integer, but far out of every allowed range */
    int64_t v = 0;
    for (; i < len; i++)
        v = v * 10 + (s[i] - '0');
    *ok = 1;
    return neg ? -v : v;
}

/* ------------------------------------------------------------------ strings and records */

typedef struct {
    char *data;                   /* NUL-terminated UTF-8 */
    size_t len;
} Text;

static Text text_copy(const char *s, size_t n)
{
    Text t = { xrealloc(NULL, n + 1), n };
    memcpy(t.data, s, n);
    t.data[n] = '\0';
    return t;
}

static Text text_dup(const char *s) { return text_copy(s, strlen(s)); }

/* The six editable values as the widgets hold them. */
typedef struct {
    Text name, email, phone, credit_limit, notes;
    int active;
} Values;

static void values_free(Values *v)
{
    free(v->name.data);
    free(v->email.data);
    free(v->phone.data);
    free(v->credit_limit.data);
    free(v->notes.data);
}

typedef struct {
    int64_t id;
    Values v;
} Customer;

static Text json_text(const JParser *j, int obj, const char *key)
{
    int n = j_get(j, obj, key);
    if (n < 0 || j->nodes[n].type != J_STR)
        die("record field missing or not a string");
    return text_copy(j->nodes[n].s, j->nodes[n].len);
}

/* Reads one customer record (an object node) into c. */
static void read_customer(const JParser *j, int obj, Customer *c)
{
    int ok1, ok2, active = j_get(j, obj, "active");
    c->id = j_int(j, j_get(j, obj, "id"), &ok1);
    int64_t limit = j_int(j, j_get(j, obj, "credit_limit"), &ok2);
    if (!ok1 || !ok2 || active < 0)
        die("bad customer record");
    char digits[24];
    c->v.credit_limit = text_copy(digits, (size_t)snprintf(digits, sizeof digits, "%" PRId64, limit));
    c->v.name = json_text(j, obj, "name");
    c->v.email = json_text(j, obj, "email");
    c->v.phone = json_text(j, obj, "phone");
    c->v.notes = json_text(j, obj, "notes");
    c->v.active = j->nodes[active].type == J_TRUE;
}

/* ------------------------------------------------------------------ validation (shared with biz-web) */

/* Appends the failing fields, comma-separated, to errors (empty if valid); returns their count. */
static int validate(const Values *v, char *errors, size_t size)
{
    int n = 0;
    errors[0] = '\0';
    size_t cps = 0;                                   /* code points = non-continuation bytes */
    for (size_t i = 0; i < v->name.len; i++)
        cps += ((unsigned char)v->name.data[i] & 0xC0) != 0x80;
    if (cps < 1 || cps > 100) {
        snprintf(errors + strlen(errors), size - strlen(errors), "%sname", n++ ? "," : "");
    }
    const char *e = v->email.data;
    size_t len = v->email.len, ats = 0, at = 0;
    for (size_t i = 0; i < len; i++)
        if (e[i] == '@') {
            ats++;
            at = i;
        }
    int dot = 0;                                      /* a '.' after the '@', not first or last */
    for (size_t i = at + 2; ats == 1 && i + 1 < len; i++)
        dot |= e[i] == '.';
    if (ats != 1 || at < 1 || !dot)
        snprintf(errors + strlen(errors), size - strlen(errors), "%semail", n++ ? "," : "");
    const Text *c = &v->credit_limit;
    int ok = c->len >= 1 && c->len <= 7;
    long value = 0;
    for (size_t i = 0; ok && i < c->len; i++) {
        ok = c->data[i] >= '0' && c->data[i] <= '9';
        value = value * 10 + (c->data[i] - '0');
    }
    if (!ok || value > 1000000)
        snprintf(errors + strlen(errors), size - strlen(errors), "%scredit_limit", n++ ? "," : "");
    return n;
}

/* ------------------------------------------------------------------ canonical JSON for the PUT body */

typedef struct {
    char *data;
    size_t len, cap;
} Buf;

static void buf_add(Buf *b, const char *p, size_t n)
{
    if (b->len + n + 1 > b->cap) {
        while (b->len + n + 1 > b->cap)
            b->cap = b->cap ? b->cap * 2 : 1024;
        b->data = xrealloc(b->data, b->cap);
    }
    memcpy(b->data + b->len, p, n);
    b->len += n;
    b->data[b->len] = '\0';
}

static void buf_str(Buf *b, const char *s) { buf_add(b, s, strlen(s)); }

/* A JSON string: escapes " \ and control characters, everything else raw UTF-8. */
static void buf_json_string(Buf *b, const Text *t)
{
    buf_add(b, "\"", 1);
    for (size_t i = 0; i < t->len; i++) {
        unsigned char c = (unsigned char)t->data[i];
        char esc[8];
        switch (c) {
        case '"': buf_add(b, "\\\"", 2); break;
        case '\\': buf_add(b, "\\\\", 2); break;
        case '\n': buf_add(b, "\\n", 2); break;
        case '\r': buf_add(b, "\\r", 2); break;
        case '\t': buf_add(b, "\\t", 2); break;
        case '\b': buf_add(b, "\\b", 2); break;
        case '\f': buf_add(b, "\\f", 2); break;
        default:
            if (c < 0x20) {
                snprintf(esc, sizeof esc, "\\u%04x", c);
                buf_add(b, esc, 6);
            } else {
                buf_add(b, (const char *)&t->data[i], 1);
            }
        }
    }
    buf_add(b, "\"", 1);
}

/* {"id":..,"name":..,"email":..,"phone":..,"credit_limit":<int>,"active":..,"notes":..} */
static Buf put_body(int64_t id, const Values *v)
{
    Buf b = { 0 };
    char num[32];
    snprintf(num, sizeof num, "{\"id\":%" PRId64 ",\"name\":", id);
    buf_str(&b, num);
    buf_json_string(&b, &v->name);
    buf_str(&b, ",\"email\":");
    buf_json_string(&b, &v->email);
    buf_str(&b, ",\"phone\":");
    buf_json_string(&b, &v->phone);
    snprintf(num, sizeof num, ",\"credit_limit\":%ld", strtol(v->credit_limit.data, NULL, 10));
    buf_str(&b, num);
    buf_str(&b, v->active ? ",\"active\":true,\"notes\":" : ",\"active\":false,\"notes\":");
    buf_json_string(&b, &v->notes);
    buf_str(&b, "}");
    return b;
}

/* Prints key=value with \ newline and tab escaped as two characters each. */
static void print_escaped(const char *key, const char *value)
{
    printf("%s=", key);
    for (const char *p = value; *p; p++) {
        if (*p == '\\')
            fputs("\\\\", stdout);
        else if (*p == '\n')
            fputs("\\n", stdout);
        else if (*p == '\t')
            fputs("\\t", stdout);
        else
            putchar(*p);
    }
    putchar('\n');
}

/* ------------------------------------------------------------------ raw HTTP/1.1 over a TCP socket */

/* Sends one request with "Connection: close" on a new connection to 127.0.0.1:port and reads the
 * response: status line, headers up to the empty line, then Content-Length bytes (or everything
 * until the server closes). Returns the status; the body goes to *body. */
static int raw_request(int port, const char *method, const char *path, const Buf *payload, Buf *body)
{
    socket_t s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons((unsigned short)port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (s == INVALID_SOCKET || connect(s, (struct sockaddr *)&addr, sizeof addr) != 0)
        die("cannot connect to the records server");
    Buf req = { 0 };
    char line[256];
    snprintf(line, sizeof line, "%s %s HTTP/1.1\r\nHost: 127.0.0.1:%d\r\n", method, path, port);
    buf_str(&req, line);
    if (payload) {
        snprintf(line, sizeof line, "Content-Type: application/json\r\nContent-Length: %zu\r\n", payload->len);
        buf_str(&req, line);
    }
    buf_str(&req, "Connection: close\r\n\r\n");
    if (payload)
        buf_add(&req, payload->data, payload->len);
    for (size_t sent = 0; sent < req.len;) {
        int n = send(s, req.data + sent, (int)(req.len - sent), 0);
        if (n <= 0)
            die("send failed");
        sent += (size_t)n;
    }
    free(req.data);

    Buf in = { 0 };
    char tmp[16384];
    size_t body_start = 0;                            /* offset, not a pointer: buf_add reallocs */
    long content_length = -1;
    for (;;) {
        int n = recv(s, tmp, sizeof tmp, 0);
        if (n > 0)
            buf_add(&in, tmp, (size_t)n);
        char *head_end;
        if (!body_start && in.data && (head_end = strstr(in.data, "\r\n\r\n")) != NULL) {
            body_start = (size_t)(head_end + 4 - in.data);
            for (char *h = strstr(in.data, "\r\n") + 2; h < head_end; h = strstr(h, "\r\n") + 2) {
                char name[32];
                size_t k = 0;
                while (h[k] != ':' && h[k] != '\r' && k < sizeof name - 1) {
                    name[k] = (char)(h[k] >= 'A' && h[k] <= 'Z' ? h[k] | 0x20 : h[k]);
                    k++;
                }
                name[k] = '\0';
                if (h[k] == ':' && strcmp(name, "content-length") == 0)
                    content_length = strtol(h + k + 1, NULL, 10);
            }
        }
        if (n <= 0)
            break;                                    /* the server closed the connection */
        if (body_start && content_length >= 0 && in.len - body_start >= (size_t)content_length)
            break;
    }
    CLOSE_SOCKET(s);
    if (!body_start)
        die("bad HTTP response");
    int status = 0;
    if (sscanf(in.data, "HTTP/%*d.%*d %d", &status) != 1)
        die("bad HTTP status line");
    size_t len = content_length >= 0 ? (size_t)content_length : in.len - body_start;
    body->len = 0;
    buf_add(body, in.data + body_start, len);
    free(in.data);
    return status;
}

#if defined(_WIN32)
/* ================================================================== Win32 + WinHTTP */

/* ---- the HTTP client API (customer A): WinHTTP ---- */

static HINTERNET http_session, http_connect;

/* One request through WinHTTP; returns the status code and fills *body. */
static int api_request(const wchar_t *method, const wchar_t *path, const Buf *payload, Buf *body)
{
    HINTERNET req = WinHttpOpenRequest(http_connect, method, path, NULL, WINHTTP_NO_REFERER,
                                       WINHTTP_DEFAULT_ACCEPT_TYPES, 0);
    if (!req)
        die("WinHttpOpenRequest failed");
    BOOL ok = payload
        ? WinHttpSendRequest(req, L"Content-Type: application/json\r\n", (DWORD)-1L, payload->data,
                             (DWORD)payload->len, (DWORD)payload->len, 0)
        : WinHttpSendRequest(req, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0);
    if (!ok || !WinHttpReceiveResponse(req, NULL))
        die("WinHTTP request failed");
    DWORD status = 0, size = sizeof status;
    WinHttpQueryHeaders(req, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX,
                        &status, &size, WINHTTP_NO_HEADER_INDEX);
    body->len = 0;
    char tmp[65536];
    DWORD got;
    while (WinHttpReadData(req, tmp, sizeof tmp, &got) && got > 0)
        buf_add(body, tmp, got);
    WinHttpCloseHandle(req);
    return (int)status;
}

/* ---- widgets ---- */

static wchar_t *wide(const char *utf8)
{
    int n = MultiByteToWideChar(CP_UTF8, 0, utf8, -1, NULL, 0);
    wchar_t *w = xrealloc(NULL, (size_t)n * sizeof(wchar_t));
    MultiByteToWideChar(CP_UTF8, 0, utf8, -1, w, n);
    return w;
}

static Text from_wide(const wchar_t *w)
{
    int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL);
    Text t = { xrealloc(NULL, (size_t)n), (size_t)n - 1 };
    WideCharToMultiByte(CP_UTF8, 0, w, -1, t.data, n, NULL, NULL);
    return t;
}

static void set_text(HWND h, const char *utf8)
{
    wchar_t *w = wide(utf8);
    SetWindowTextW(h, w);
    free(w);
}

static Text get_text(HWND h)
{
    int n = GetWindowTextLengthW(h);
    wchar_t *w = xrealloc(NULL, ((size_t)n + 1) * sizeof(wchar_t));
    GetWindowTextW(h, w, n + 1);
    Text t = from_wide(w);
    free(w);
    return t;
}

static int painted;

static LRESULT CALLBACK window_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_PAINT)
        painted = 1;                                  /* DefWindowProc paints the background */
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static void pump_messages(void)
{
    MSG m;
    while (PeekMessageW(&m, NULL, 0, 0, PM_REMOVE)) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
}

typedef struct {
    HWND win, list, id_label, name, email, phone, credit, active, notes, save;
} Form;

static HWND child(HWND parent, const wchar_t *cls, const wchar_t *text, DWORD style, int x, int y, int w, int h)
{
    HWND c = CreateWindowExW(0, cls, text, style | WS_CHILD | WS_VISIBLE, x, y, w, h, parent, NULL,
                             GetModuleHandleW(NULL), NULL);
    if (!c)
        die("CreateWindow failed");
    SendMessageW(c, WM_SETFONT, (WPARAM)GetStockObject(DEFAULT_GUI_FONT), FALSE);
    return c;
}

/* The "Customers" window (800x600 inner size): list on the left, the form on the right. */
static void create_form(Form *f)
{
    HINSTANCE inst = GetModuleHandleW(NULL);
    WNDCLASSW wc = { 0 };
    wc.lpfnWndProc = window_proc;
    wc.hInstance = inst;
    wc.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    wc.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1);
    wc.lpszClassName = L"BenchCustomers";
    if (!RegisterClassW(&wc))
        die("RegisterClass failed");
    RECT r = { 0, 0, 800, 600 };
    AdjustWindowRect(&r, WS_OVERLAPPEDWINDOW, FALSE);
    f->win = CreateWindowExW(0, L"BenchCustomers", L"Customers", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
                             r.right - r.left, r.bottom - r.top, NULL, NULL, inst, NULL);
    if (!f->win)
        die("CreateWindow failed");
    f->list = child(f->win, L"LISTBOX", L"", WS_BORDER | WS_VSCROLL | LBS_NOTIFY, 10, 10, 300, 580);
    static const wchar_t *labels[] = { L"Id", L"Name", L"Email", L"Phone", L"Credit limit", L"Notes" };
    for (int i = 0; i < 6; i++)
        child(f->win, L"STATIC", labels[i], 0, 330, 14 + i * 36, 100, 20);
    DWORD edit = WS_BORDER | WS_TABSTOP | ES_AUTOHSCROLL;
    f->id_label = child(f->win, L"STATIC", L"", 0, 440, 14, 200, 20);
    f->name = child(f->win, L"EDIT", L"", edit, 440, 46, 340, 24);
    f->email = child(f->win, L"EDIT", L"", edit, 440, 82, 340, 24);
    f->phone = child(f->win, L"EDIT", L"", edit, 440, 118, 340, 24);
    f->credit = child(f->win, L"EDIT", L"", edit, 440, 154, 340, 24);
    f->notes = child(f->win, L"EDIT", L"", WS_BORDER | WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN,
                     440, 190, 340, 200);
    f->active = child(f->win, L"BUTTON", L"Active", WS_TABSTOP | BS_AUTOCHECKBOX, 440, 400, 200, 24);
    f->save = child(f->win, L"BUTTON", L"Save", WS_TABSTOP | BS_PUSHBUTTON, 440, 440, 100, 32);
}

/* Adds one item per customer, the bulk-load way (no redraw until the end). */
static void fill_list(Form *f, const Customer *cs, size_t n)
{
    SendMessageW(f->list, WM_SETREDRAW, FALSE, 0);
    SendMessageW(f->list, LB_INITSTORAGE, n, n * 64);
    for (size_t i = 0; i < n; i++) {
        size_t len = cs[i].v.name.len + 24;
        char *item = xrealloc(NULL, len);
        snprintf(item, len, "%" PRId64 " %s", cs[i].id, cs[i].v.name.data);
        wchar_t *w = wide(item);
        SendMessageW(f->list, LB_ADDSTRING, 0, (LPARAM)w);
        free(w);
        free(item);
    }
    SendMessageW(f->list, WM_SETREDRAW, TRUE, 0);
}

static Text item_text(Form *f, int64_t index)
{
    LRESULT n = SendMessageW(f->list, LB_GETTEXTLEN, (WPARAM)index, 0);
    wchar_t *w = xrealloc(NULL, ((size_t)n + 1) * sizeof(wchar_t));
    SendMessageW(f->list, LB_GETTEXT, (WPARAM)index, (LPARAM)w);
    Text t = from_wide(w);
    free(w);
    return t;
}

/* A list box has no "set item text": delete the item and insert the new text at its index. */
static void set_item_text(Form *f, int64_t id, const char *name)
{
    size_t len = strlen(name) + 24;
    char *item = xrealloc(NULL, len);
    snprintf(item, len, "%" PRId64 " %s", id, name);
    wchar_t *w = wide(item);
    SendMessageW(f->list, LB_DELETESTRING, (WPARAM)(id - 1), 0);
    SendMessageW(f->list, LB_INSERTSTRING, (WPARAM)(id - 1), (LPARAM)w);
    SendMessageW(f->list, LB_SETCURSEL, (WPARAM)(id - 1), 0);
    free(w);
    free(item);
}

/* The multi-line edit control uses "\r\n" line breaks: convert on the way in. */
static void set_notes(Form *f, const char *s)
{
    Buf b = { 0 };
    buf_add(&b, "", 0);
    for (const char *p = s; *p; p++)
        buf_add(&b, *p == '\n' ? "\r\n" : p, *p == '\n' ? 2 : 1);
    set_text(f->notes, b.data);
    free(b.data);
}

/* Sets one editable value (a JSON node from the edits file) into its widget. */
static void set_field(Form *f, const JParser *j, int node)
{
    const JNode *x = &j->nodes[node];
    const char *k = x->key;
    size_t kn = x->key_len;
    if (kn == 6 && memcmp(k, "active", 6) == 0) {
        SendMessageW(f->active, BM_SETCHECK, x->type == J_TRUE ? BST_CHECKED : BST_UNCHECKED, 0);
        return;
    }
    if (x->type != J_STR)
        die("edit value is not a string");
    Text t = text_copy(x->s, x->len);
    if (kn == 4 && memcmp(k, "name", 4) == 0)
        set_text(f->name, t.data);
    else if (kn == 5 && memcmp(k, "email", 5) == 0)
        set_text(f->email, t.data);
    else if (kn == 5 && memcmp(k, "phone", 5) == 0)
        set_text(f->phone, t.data);
    else if (kn == 12 && memcmp(k, "credit_limit", 12) == 0)
        set_text(f->credit, t.data);
    else if (kn == 5 && memcmp(k, "notes", 5) == 0)
        set_notes(f, t.data);
    else
        die("unknown edit field");
    free(t.data);
}

static void set_fields(Form *f, const JParser *j, int obj)
{
    if (obj < 0 || j->nodes[obj].type != J_OBJ)
        die("bad edits file");
    for (int c = j->nodes[obj].first; c >= 0; c = j->nodes[c].next)
        set_field(f, j, c);
}

/* Selects item id-1 and fills the form from a record. */
static void fill_form(Form *f, const Customer *c)
{
    char id[24];
    snprintf(id, sizeof id, "%" PRId64, c->id);
    SendMessageW(f->list, LB_SETCURSEL, (WPARAM)(c->id - 1), 0);
    set_text(f->id_label, id);
    set_text(f->name, c->v.name.data);
    set_text(f->email, c->v.email.data);
    set_text(f->phone, c->v.phone.data);
    set_text(f->credit, c->v.credit_limit.data);
    SendMessageW(f->active, BM_SETCHECK, c->v.active ? BST_CHECKED : BST_UNCHECKED, 0);
    set_notes(f, c->v.notes.data);
}

/* Reads the six values back from the widgets ("\r\n" in the notes becomes "\n" again). */
static Values read_form(Form *f)
{
    Values v;
    v.name = get_text(f->name);
    v.email = get_text(f->email);
    v.phone = get_text(f->phone);
    v.credit_limit = get_text(f->credit);
    v.notes = get_text(f->notes);
    size_t w = 0;
    for (size_t i = 0; i < v.notes.len; i++)
        if (!(v.notes.data[i] == '\r' && i + 1 < v.notes.len && v.notes.data[i + 1] == '\n'))
            v.notes.data[w++] = v.notes.data[i];
    v.notes.data[w] = '\0';
    v.notes.len = w;
    v.active = SendMessageW(f->active, BM_GETCHECK, 0, 0) == BST_CHECKED;
    return v;
}

/* For screenshots only: keep the window up for BENCH_HOLD_MS with the message loop running. */
static void hold_for_screenshot(void)
{
    const char *s = getenv("BENCH_HOLD_MS");
    long ms = s && *s ? strtol(s, NULL, 10) : 0;
    if (ms <= 0)
        return;
    UINT_PTR timer = SetTimer(NULL, 0, (UINT)ms, NULL);   /* thread timer: match its id */
    MSG m;
    while (GetMessageW(&m, NULL, 0, 0) > 0 && !(m.message == WM_TIMER && m.hwnd == NULL && m.wParam == timer)) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
}

int main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr, "usage: biz-desktop port edits.json\n");
        return 2;
    }
    int port = atoi(argv[1]);
    size_t edits_size;
    char *edits_text = read_file(argv[2], &edits_size);
    JParser ej = { 0 };
    int edits = j_parse(&ej, edits_text, edits_size);
    int ea = j_get(&ej, edits, "a"), eb = j_get(&ej, edits, "b"), ok1, ok2;
    int64_t a = j_int(&ej, j_get(&ej, ea, "id"), &ok1), b = j_int(&ej, j_get(&ej, eb, "id"), &ok2);
    if (!ok1 || !ok2)
        die("bad edits file");
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0)
        die("WSAStartup failed");

    /* 1. Load with the HTTP client API (WinHTTP, no proxy). */
    http_session = WinHttpOpen(L"biz-desktop", WINHTTP_ACCESS_TYPE_NO_PROXY, WINHTTP_NO_PROXY_NAME,
                               WINHTTP_NO_PROXY_BYPASS, 0);
    http_connect = http_session ? WinHttpConnect(http_session, L"127.0.0.1", (INTERNET_PORT)port, 0) : NULL;
    if (!http_connect)
        die("WinHttpConnect failed");
    Buf body = { 0 };
    if (api_request(L"GET", L"/customers", NULL, &body) != 200)
        die("GET /customers failed");
    JParser cj = { 0 };
    int list = j_get(&cj, j_parse(&cj, body.data, body.len), "customers");
    if (list < 0 || cj.nodes[list].type != J_ARR)
        die("bad customers document");
    size_t n = 0;
    for (int c = cj.nodes[list].first; c >= 0; c = cj.nodes[c].next)
        n++;
    Customer *customers = xrealloc(NULL, n * sizeof(Customer));
    n = 0;
    for (int c = cj.nodes[list].first; c >= 0; c = cj.nodes[c].next)
        read_customer(&cj, c, &customers[n++]);
    j_free(&cj);
    if (a < 1 || (size_t)a > n || b < 1 || (size_t)b > n)
        die("edit ids out of range");

    /* 2. The window. */
    Form f;
    create_form(&f);
    fill_list(&f, customers, n);
    ShowWindow(f.win, SW_SHOWNORMAL);
    UpdateWindow(f.win);
    RedrawWindow(f.win, NULL, NULL, RDW_INVALIDATE | RDW_UPDATENOW | RDW_ALLCHILDREN);
    pump_messages();
    if (!painted)
        die("the window was not painted");

    /* 3. Customer A over the HTTP client API. */
    char a_errors[64], errs[64];
    fill_form(&f, &customers[a - 1]);
    set_fields(&f, &ej, j_get(&ej, ea, "invalid"));
    Values v = read_form(&f);
    if (validate(&v, a_errors, sizeof a_errors) == 0)
        die("customer A: the invalid edit passed validation");
    values_free(&v);
    set_fields(&f, &ej, j_get(&ej, ea, "valid"));
    v = read_form(&f);
    if (validate(&v, errs, sizeof errs) != 0)
        die("customer A: the valid edit was rejected");
    Buf put = put_body(a, &v);
    wchar_t path[64];
    swprintf(path, 64, L"/customers/%lld", (long long)a);
    int a_status = api_request(L"PUT", path, &put, &body);
    free(put.data);
    set_item_text(&f, a, v.name.data);
    values_free(&v);

    /* 4. Customer B over hand-written HTTP/1.1 on raw sockets. */
    char cpath[64];
    snprintf(cpath, sizeof cpath, "/customers/%" PRId64, b);
    SendMessageW(f.list, LB_SETCURSEL, (WPARAM)(b - 1), 0);
    if (raw_request(port, "GET", cpath, NULL, &body) != 200)
        die("GET customer B failed");
    JParser bj = { 0 };
    Customer cb;
    read_customer(&bj, j_parse(&bj, body.data, body.len), &cb);
    j_free(&bj);
    fill_form(&f, &cb);
    set_fields(&f, &ej, j_get(&ej, eb, "valid"));
    v = read_form(&f);
    if (validate(&v, errs, sizeof errs) != 0)
        die("customer B: the valid edit was rejected");
    put = put_body(b, &v);
    int b_status = raw_request(port, "PUT", cpath, &put, &body);
    free(put.data);
    set_item_text(&f, b, v.name.data);
    values_free(&v);
    pump_messages();

    /* 5. Read everything back from the widgets. */
    v = read_form(&f);
    Text title = get_text(f.win), id_text = get_text(f.id_label);
    Text item_a = item_text(&f, a - 1), item_b = item_text(&f, b - 1);
    print_escaped("window", title.data);
    printf("customers=%ld\n", (long)SendMessageW(f.list, LB_GETCOUNT, 0, 0));
    printf("a.id=%" PRId64 "\na.errors=%s\na.status=%d\n", a, a_errors, a_status);
    printf("b.id=%" PRId64 "\nb.status=%d\n", b, b_status);
    print_escaped("list.a", item_a.data);
    print_escaped("list.b", item_b.data);
    print_escaped("form.id", id_text.data);
    print_escaped("form.name", v.name.data);
    print_escaped("form.email", v.email.data);
    print_escaped("form.phone", v.phone.data);
    print_escaped("form.credit_limit", v.credit_limit.data);
    printf("form.active=%s\n", v.active ? "true" : "false");
    print_escaped("form.notes", v.notes.data);
    fflush(stdout);

    /* 6. Close. */
    hold_for_screenshot();
    DestroyWindow(f.win);
    pump_messages();
    WinHttpCloseHandle(http_connect);
    WinHttpCloseHandle(http_session);
    WSACleanup();
    return 0;
}
#elif defined(__APPLE__)
/* ================================================================== AppKit + NSURLSession via the objc runtime */
#  include <dispatch/dispatch.h>
#  include <objc/message.h>
#  include <objc/runtime.h>

typedef struct { double x, y, width, height; } Rect;   /* = NSRect (CGFloat is double on 64-bit) */

/* objc_msgSend must be cast to each method's exact signature (required on arm64). */
#define SEND(ret, ...) ((ret (*)(id, SEL, ##__VA_ARGS__))objc_msgSend)

static id cls(const char *name) { return (id)objc_getClass(name); }
static SEL sel(const char *name) { return sel_registerName(name); }
static id msg(id obj, const char *name) { return SEND(id)(obj, sel(name)); }
static id msg_id(id obj, const char *name, id arg) { return SEND(id, id)(obj, sel(name), arg); }
static id nsstring(const char *utf8) { return SEND(id, const char *)(cls("NSString"), sel("stringWithUTF8String:"), utf8); }
static Text text_of(id nsstr)
{
    return text_dup(nsstr ? SEND(const char *)(nsstr, sel("UTF8String")) : "");
}

/* ---- the HTTP client API (customer A): NSURLSession ---- */

static id session;
static Buf api_body;                      /* written by the completion handler */
static long api_status;
static dispatch_semaphore_t api_done;

/* One request through NSURLSession; blocks until its completion handler has run. */
static int api_request(const char *method, const char *url, const Buf *payload, Buf *body)
{
    id req = msg_id(cls("NSMutableURLRequest"), "requestWithURL:", msg_id(cls("NSURL"), "URLWithString:", nsstring(url)));
    msg_id(req, "setHTTPMethod:", nsstring(method));
    if (payload) {
        SEND(void, id, id)(req, sel("setValue:forHTTPHeaderField:"), nsstring("application/json"), nsstring("Content-Type"));
        msg_id(req, "setHTTPBody:", SEND(id, const void *, unsigned long)(cls("NSData"), sel("dataWithBytes:length:"),
                                                                       payload->data, payload->len));
    }
    api_status = -1;
    api_body.len = 0;
    void (^handler)(id, id, id) = ^(id data, id response, id error) {
        if (!error) {
            api_status = SEND(long)(response, sel("statusCode"));
            buf_add(&api_body, SEND(const char *)(data, sel("bytes")), SEND(unsigned long)(data, sel("length")));
        }
        dispatch_semaphore_signal(api_done);
    };
    id task = SEND(id, id, id)(session, sel("dataTaskWithRequest:completionHandler:"), req, (id)handler);
    msg(task, "resume");
    dispatch_semaphore_wait(api_done, DISPATCH_TIME_FOREVER);
    if (api_status < 0)
        die("NSURLSession request failed");
    body->len = 0;
    buf_add(body, api_body.data ? api_body.data : "", api_body.len);
    return (int)api_status;
}

/* ---- widgets ---- */

static char **items;                      /* list item texts, shown by the table's data source */
static long n_items;

static long rows_in_table(id self, SEL cmd, id table)
{
    (void)self, (void)cmd, (void)table;
    return n_items;
}

static id value_for_row(id self, SEL cmd, id table, id column, long row)
{
    (void)self, (void)cmd, (void)table, (void)column;
    return row >= 0 && row < n_items ? nsstring(items[row]) : nil;
}

typedef struct {
    id app, win, table, id_label, name, email, phone, credit, active, notes;
} Form;

static id text_field(id content, Rect r, int editable)
{
    id f = SEND(id, Rect)(msg(cls("NSTextField"), "alloc"), sel("initWithFrame:"), r);
    if (!editable) {
        SEND(void, signed char)(f, sel("setEditable:"), 0);
        SEND(void, signed char)(f, sel("setBezeled:"), 0);
        SEND(void, signed char)(f, sel("setDrawsBackground:"), 0);
    }
    msg_id(content, "addSubview:", f);
    return f;
}

/* The "Customers" window (800x600 content): table on the left, the form on the right. AppKit
   coordinates start at the bottom left, so y = 600 - top - height. */
static void create_form(Form *f)
{
    f->app = msg(cls("NSApplication"), "sharedApplication");
    SEND(signed char, long)(f->app, sel("setActivationPolicy:"), 0);
    msg(f->app, "finishLaunching");
    f->win = SEND(id, Rect, unsigned long, unsigned long, signed char)(
        msg(cls("NSWindow"), "alloc"), sel("initWithContentRect:styleMask:backing:defer:"),
        (Rect){ 0, 0, 800, 600 }, 1 | 2 | 4, 2, 0);
    msg_id(f->win, "setTitle:", nsstring("Customers"));
    id content = msg(f->win, "contentView");

    Class source_class = objc_allocateClassPair((Class)objc_getClass("NSObject"), "BenchCustomerSource", 0);
    class_addMethod(source_class, sel("numberOfRowsInTableView:"), (IMP)rows_in_table, "q@:@");
    class_addMethod(source_class, sel("tableView:objectValueForTableColumn:row:"), (IMP)value_for_row, "@@:@@q");
    Protocol *proto = objc_getProtocol("NSTableViewDataSource");
    if (proto)
        class_addProtocol(source_class, proto);
    objc_registerClassPair(source_class);
    id source = msg(msg((id)source_class, "alloc"), "init");

    Rect list_frame = { 10, 10, 300, 580 };
    f->table = SEND(id, Rect)(msg(cls("NSTableView"), "alloc"), sel("initWithFrame:"), list_frame);
    id column = msg_id(msg(cls("NSTableColumn"), "alloc"), "initWithIdentifier:", nsstring("item"));
    SEND(void, double)(column, sel("setWidth:"), 280);
    msg_id(f->table, "addTableColumn:", column);
    msg_id(f->table, "setHeaderView:", nil);
    msg_id(f->table, "setDataSource:", source);
    id scroll = SEND(id, Rect)(msg(cls("NSScrollView"), "alloc"), sel("initWithFrame:"), list_frame);
    SEND(void, signed char)(scroll, sel("setHasVerticalScroller:"), 1);
    msg_id(scroll, "setDocumentView:", f->table);
    msg_id(content, "addSubview:", scroll);

    static const char *labels[] = { "Id", "Name", "Email", "Phone", "Credit limit", "Notes" };
    for (int i = 0; i < 6; i++)
        msg_id(text_field(content, (Rect){ 330, 600 - 14 - i * 36 - 22, 100, 22 }, 0), "setStringValue:", nsstring(labels[i]));
    f->id_label = text_field(content, (Rect){ 440, 600 - 14 - 22, 200, 22 }, 0);
    f->name = text_field(content, (Rect){ 440, 600 - 46 - 24, 340, 24 }, 1);
    f->email = text_field(content, (Rect){ 440, 600 - 82 - 24, 340, 24 }, 1);
    f->phone = text_field(content, (Rect){ 440, 600 - 118 - 24, 340, 24 }, 1);
    f->credit = text_field(content, (Rect){ 440, 600 - 154 - 24, 340, 24 }, 1);

    Rect notes_frame = { 440, 600 - 190 - 200, 340, 200 };
    id notes_scroll = SEND(id, Rect)(msg(cls("NSScrollView"), "alloc"), sel("initWithFrame:"), notes_frame);
    f->notes = SEND(id, Rect)(msg(cls("NSTextView"), "alloc"), sel("initWithFrame:"), (Rect){ 0, 0, 340, 200 });
    SEND(void, signed char)(notes_scroll, sel("setHasVerticalScroller:"), 1);
    msg_id(notes_scroll, "setDocumentView:", f->notes);
    msg_id(content, "addSubview:", notes_scroll);

    f->active = SEND(id, id, id, SEL)(cls("NSButton"), sel("checkboxWithTitle:target:action:"), nsstring("Active"), nil, NULL);
    SEND(void, Rect)(f->active, sel("setFrame:"), (Rect){ 440, 600 - 400 - 24, 200, 24 });
    msg_id(content, "addSubview:", f->active);
    id save = SEND(id, id, id, SEL)(cls("NSButton"), sel("buttonWithTitle:target:action:"), nsstring("Save"), nil, NULL);
    SEND(void, Rect)(save, sel("setFrame:"), (Rect){ 440, 600 - 440 - 32, 100, 32 });
    msg_id(content, "addSubview:", save);
}

static void select_row(Form *f, long row)
{
    id index = SEND(id, unsigned long)(cls("NSIndexSet"), sel("indexSetWithIndex:"), (unsigned long)row);
    SEND(void, id, signed char)(f->table, sel("selectRowIndexes:byExtendingSelection:"), index, 0);
    SEND(void, long)(f->table, sel("scrollRowToVisible:"), row);
}

/* Text of a row as the table shows it: the cell it prepares for drawing that row. */
static Text item_text(Form *f, long row)
{
    id cell = SEND(id, long, long)(f->table, sel("preparedCellAtColumn:row:"), 0, row);
    return text_of(msg(cell, "stringValue"));
}

static void set_item_text(Form *f, int64_t id, const char *name)
{
    size_t len = strlen(name) + 24;
    free(items[id - 1]);
    items[id - 1] = xrealloc(NULL, len);
    snprintf(items[id - 1], len, "%" PRId64 " %s", id, name);
    msg(f->table, "reloadData");
    select_row(f, (long)(id - 1));
}

static void set_string(id field, const char *utf8) { msg_id(field, "setStringValue:", nsstring(utf8)); }
static void set_active(Form *f, int on) { SEND(void, long)(f->active, sel("setState:"), on ? 1 : 0); }

static void set_field(Form *f, const JParser *j, int node)
{
    const JNode *x = &j->nodes[node];
    const char *k = x->key;
    size_t kn = x->key_len;
    if (kn == 6 && memcmp(k, "active", 6) == 0) {
        set_active(f, x->type == J_TRUE);
        return;
    }
    if (x->type != J_STR)
        die("edit value is not a string");
    Text t = text_copy(x->s, x->len);
    if (kn == 4 && memcmp(k, "name", 4) == 0)
        set_string(f->name, t.data);
    else if (kn == 5 && memcmp(k, "email", 5) == 0)
        set_string(f->email, t.data);
    else if (kn == 5 && memcmp(k, "phone", 5) == 0)
        set_string(f->phone, t.data);
    else if (kn == 12 && memcmp(k, "credit_limit", 12) == 0)
        set_string(f->credit, t.data);
    else if (kn == 5 && memcmp(k, "notes", 5) == 0)
        msg_id(f->notes, "setString:", nsstring(t.data));
    else
        die("unknown edit field");
    free(t.data);
}

static void set_fields(Form *f, const JParser *j, int obj)
{
    if (obj < 0 || j->nodes[obj].type != J_OBJ)
        die("bad edits file");
    for (int c = j->nodes[obj].first; c >= 0; c = j->nodes[c].next)
        set_field(f, j, c);
}

static void fill_form(Form *f, const Customer *c)
{
    char id[24];
    snprintf(id, sizeof id, "%" PRId64, c->id);
    select_row(f, (long)(c->id - 1));
    set_string(f->id_label, id);
    set_string(f->name, c->v.name.data);
    set_string(f->email, c->v.email.data);
    set_string(f->phone, c->v.phone.data);
    set_string(f->credit, c->v.credit_limit.data);
    set_active(f, c->v.active);
    msg_id(f->notes, "setString:", nsstring(c->v.notes.data));
}

/* Reads the six values back from the widgets (NSTextView keeps "\n" line breaks as they are). */
static Values read_form(Form *f)
{
    Values v;
    v.name = text_of(msg(f->name, "stringValue"));
    v.email = text_of(msg(f->email, "stringValue"));
    v.phone = text_of(msg(f->phone, "stringValue"));
    v.credit_limit = text_of(msg(f->credit, "stringValue"));
    v.notes = text_of(msg(f->notes, "string"));
    v.active = SEND(long)(f->active, sel("state")) == 1;
    return v;
}

/* Handles queued events; with BENCH_HOLD_MS (screenshots only) keeps doing so until it has passed. */
static void run_events(Form *f, double seconds)
{
    id mode = nsstring("kCFRunLoopDefaultMode");
    id until = seconds > 0 ? SEND(id, double)(cls("NSDate"), sel("dateWithTimeIntervalSinceNow:"), seconds)
                           : msg(cls("NSDate"), "distantPast");
    for (;;) {
        id ev = SEND(id, unsigned long long, id, id, signed char)(
            f->app, sel("nextEventMatchingMask:untilDate:inMode:dequeue:"), ~0ULL, until, mode, 1);
        if (ev)
            msg_id(f->app, "sendEvent:", ev);
        else if (seconds <= 0 || SEND(double)(until, sel("timeIntervalSinceNow")) <= 0)
            break;
    }
}

int main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr, "usage: biz-desktop port edits.json\n");
        return 2;
    }
    int port = atoi(argv[1]);
    size_t edits_size;
    char *edits_text = read_file(argv[2], &edits_size);
    JParser ej = { 0 };
    int edits = j_parse(&ej, edits_text, edits_size);
    int ea = j_get(&ej, edits, "a"), eb = j_get(&ej, edits, "b"), ok1, ok2;
    int64_t a = j_int(&ej, j_get(&ej, ea, "id"), &ok1), b = j_int(&ej, j_get(&ej, eb, "id"), &ok2);
    if (!ok1 || !ok2)
        die("bad edits file");
    id pool = msg(msg(cls("NSAutoreleasePool"), "alloc"), "init");

    /* 1. Load with the HTTP client API (an ephemeral NSURLSession without proxies). */
    id config = msg(cls("NSURLSessionConfiguration"), "ephemeralSessionConfiguration");
    msg_id(config, "setConnectionProxyDictionary:", msg(cls("NSDictionary"), "dictionary"));
    session = msg_id(cls("NSURLSession"), "sessionWithConfiguration:", config);
    api_done = dispatch_semaphore_create(0);
    char url[128];
    snprintf(url, sizeof url, "http://127.0.0.1:%d/customers", port);
    Buf body = { 0 };
    if (api_request("GET", url, NULL, &body) != 200)
        die("GET /customers failed");
    JParser cj = { 0 };
    int list = j_get(&cj, j_parse(&cj, body.data, body.len), "customers");
    if (list < 0 || cj.nodes[list].type != J_ARR)
        die("bad customers document");
    size_t n = 0;
    for (int c = cj.nodes[list].first; c >= 0; c = cj.nodes[c].next)
        n++;
    Customer *customers = xrealloc(NULL, n * sizeof(Customer));
    n = 0;
    for (int c = cj.nodes[list].first; c >= 0; c = cj.nodes[c].next)
        read_customer(&cj, c, &customers[n++]);
    j_free(&cj);
    if (a < 1 || (size_t)a > n || b < 1 || (size_t)b > n)
        die("edit ids out of range");

    /* 2. The window. */
    items = xrealloc(NULL, n * sizeof(char *));
    for (size_t i = 0; i < n; i++) {
        size_t len = customers[i].v.name.len + 24;
        items[i] = xrealloc(NULL, len);
        snprintf(items[i], len, "%" PRId64 " %s", customers[i].id, customers[i].v.name.data);
    }
    n_items = (long)n;
    Form f;
    create_form(&f);
    msg(f.table, "reloadData");
    msg(f.win, "center");
    msg_id(f.win, "makeKeyAndOrderFront:", nil);
    SEND(void, signed char)(f.app, sel("activateIgnoringOtherApps:"), 1);
    msg(f.win, "display");                          /* draws the whole view tree now */
    run_events(&f, 0);

    /* 3. Customer A over the HTTP client API. */
    char a_errors[64], errs[64];
    fill_form(&f, &customers[a - 1]);
    set_fields(&f, &ej, j_get(&ej, ea, "invalid"));
    Values v = read_form(&f);
    if (validate(&v, a_errors, sizeof a_errors) == 0)
        die("customer A: the invalid edit passed validation");
    values_free(&v);
    set_fields(&f, &ej, j_get(&ej, ea, "valid"));
    v = read_form(&f);
    if (validate(&v, errs, sizeof errs) != 0)
        die("customer A: the valid edit was rejected");
    Buf put = put_body(a, &v);
    snprintf(url, sizeof url, "http://127.0.0.1:%d/customers/%" PRId64, port, a);
    int a_status = api_request("PUT", url, &put, &body);
    free(put.data);
    set_item_text(&f, a, v.name.data);
    values_free(&v);

    /* 4. Customer B over hand-written HTTP/1.1 on raw sockets. */
    char cpath[64];
    snprintf(cpath, sizeof cpath, "/customers/%" PRId64, b);
    select_row(&f, (long)(b - 1));
    if (raw_request(port, "GET", cpath, NULL, &body) != 200)
        die("GET customer B failed");
    JParser bj = { 0 };
    Customer cb;
    read_customer(&bj, j_parse(&bj, body.data, body.len), &cb);
    j_free(&bj);
    fill_form(&f, &cb);
    set_fields(&f, &ej, j_get(&ej, eb, "valid"));
    v = read_form(&f);
    if (validate(&v, errs, sizeof errs) != 0)
        die("customer B: the valid edit was rejected");
    put = put_body(b, &v);
    int b_status = raw_request(port, "PUT", cpath, &put, &body);
    free(put.data);
    set_item_text(&f, b, v.name.data);
    values_free(&v);
    msg(f.win, "display");
    run_events(&f, 0);

    /* 5. Read everything back from the widgets. */
    v = read_form(&f);
    Text title = text_of(msg(f.win, "title")), id_text = text_of(msg(f.id_label, "stringValue"));
    Text item_a = item_text(&f, (long)(a - 1)), item_b = item_text(&f, (long)(b - 1));
    print_escaped("window", title.data);
    printf("customers=%ld\n", SEND(long)(f.table, sel("numberOfRows")));
    printf("a.id=%" PRId64 "\na.errors=%s\na.status=%d\n", a, a_errors, a_status);
    printf("b.id=%" PRId64 "\nb.status=%d\n", b, b_status);
    print_escaped("list.a", item_a.data);
    print_escaped("list.b", item_b.data);
    print_escaped("form.id", id_text.data);
    print_escaped("form.name", v.name.data);
    print_escaped("form.email", v.email.data);
    print_escaped("form.phone", v.phone.data);
    print_escaped("form.credit_limit", v.credit_limit.data);
    printf("form.active=%s\n", v.active ? "true" : "false");
    print_escaped("form.notes", v.notes.data);
    fflush(stdout);

    /* 6. Close (after holding the window for screenshots if BENCH_HOLD_MS is set). */
    const char *hold = getenv("BENCH_HOLD_MS");
    if (hold && *hold && strtol(hold, NULL, 10) > 0)
        run_events(&f, strtol(hold, NULL, 10) / 1000.0);
    msg(f.win, "close");
    msg(session, "invalidateAndCancel");
    msg(pool, "drain");
    return 0;
}

#else
/* ================================================================== no list control in Xlib */
int main(void)
{
    fprintf(stderr, "biz-desktop: Xlib has no list control; not supported on this platform\n");
    return 1;
}
#endif
