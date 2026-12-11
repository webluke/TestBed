/*
 * Task: orders-api - JSON REST service for orders with an append-only journal (replayed at start).
 *
 * C's standard library has neither networking nor JSON, so:
 *   - HTTP/1.1 is written by hand over the operating system's socket API (Winsock 2 on Windows,
 *     BSD sockets elsewhere), as in the http task: one thread, one blocking accept() loop, one
 *     request per connection (the driver sends "Connection: close"). The spec allows serving one
 *     request at a time; it makes ids dense and the journal order trivially equal to the order of
 *     changes, with no locks at all.
 *   - JSON is parsed by a small hand-written RFC 8259 parser into an index-linked node array
 *     (strings unescaped into a side buffer, numbers kept as their raw text so an integer can be
 *     told from 2.0 or 2e0). Responses are built with snprintf in the fixed field order.
 *
 * State: orders in an array indexed by id - 1; per customer a growable array of its order ids
 * (ascending, since ids only grow), found through an open-addressing table keyed by customer id.
 * Every change is appended as one line to the journal with fwrite + fflush (no fsync) before the
 * response is sent. At start the journal is replayed with the same parser; a last line without
 * '\n' is ignored.
 */
#include <inttypes.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#  define WIN32_LEAN_AND_MEAN
#  include <winsock2.h>
#  include <ws2tcpip.h>
typedef SOCKET socket_t;
#  define CLOSE_SOCKET closesocket
#  define SHUT_WR_FLAG SD_SEND
#else
#  include <arpa/inet.h>
#  include <netinet/in.h>
#  include <signal.h>
#  include <sys/socket.h>
#  include <sys/time.h>
#  include <unistd.h>
typedef int socket_t;
#  define INVALID_SOCKET (-1)
#  define CLOSE_SOCKET close
#  define SHUT_WR_FLAG SHUT_WR
#endif

static void die(const char *msg)
{
    fprintf(stderr, "orders-api: %s\n", msg);
    exit(1);
}

static void *xrealloc(void *p, size_t n)
{
    p = realloc(p, n ? n : 1);
    if (!p)
        die("out of memory");
    return p;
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

/* ------------------------------------------------------------------ the order store */

enum { NEW, PAID, SHIPPED, CANCELLED };
static const char *const STATUS[] = { "new", "paid", "shipped", "cancelled" };

typedef struct {
    char sku[9];
    int64_t qty;
} OrderLine;

typedef struct {
    int64_t id, customer_id;
    int status;
    OrderLine *lines;
    int n_lines;
    int64_t total_qty;
} Order;

typedef struct {
    int64_t id;
    int64_t *orders;              /* its order ids, ascending */
    size_t n, cap;
} Customer;

static Order *orders;             /* orders[id - 1] */
static int64_t n_orders, cap_orders;
static Customer *customers;
static int32_t *cust_slots;       /* open addressing: index into customers or -1 */
static size_t cust_mask;
static FILE *journal;

static size_t cust_slot(int64_t id)
{
    size_t i = (size_t)((uint64_t)id * 0x9E3779B97F4A7C15ull >> 24) & cust_mask;
    while (cust_slots[i] >= 0 && customers[cust_slots[i]].id != id)
        i = (i + 1) & cust_mask;
    return i;
}

static Customer *find_customer(int64_t id)
{
    int32_t c = cust_slots[cust_slot(id)];
    return c >= 0 ? &customers[c] : NULL;
}

static void load_customers(const char *path)
{
    FILE *f = fopen(path, "rb");
    if (!f)
        die("cannot open the customers file");
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *text = xrealloc(NULL, (size_t)size);
    if (fread(text, 1, (size_t)size, f) != (size_t)size)
        die("read error");
    fclose(f);
    JParser j = { 0 };
    int root = j_parse(&j, text, (size_t)size);
    int list = j_get(&j, root, "customers");
    if (list < 0 || j.nodes[list].type != J_ARR)
        die("bad customers file");
    size_t n = 0;
    for (int c = j.nodes[list].first; c >= 0; c = j.nodes[c].next)
        n++;
    size_t slots = 16;
    while (slots < 2 * n)
        slots *= 2;
    cust_mask = slots - 1;
    cust_slots = xrealloc(NULL, slots * sizeof(int32_t));
    memset(cust_slots, 0xff, slots * sizeof(int32_t));
    customers = xrealloc(NULL, n * sizeof(Customer));
    int32_t k = 0;
    for (int c = j.nodes[list].first; c >= 0; c = j.nodes[c].next) {
        int ok;
        int64_t id = j_int(&j, j_get(&j, c, "id"), &ok);
        if (!ok)
            die("customer without an integer id");
        customers[k] = (Customer){ id, NULL, 0, 0 };
        cust_slots[cust_slot(id)] = k++;
    }
    j_free(&j);
    free(text);
}

/* Applies a create; the order's lines array is owned by the store from now on. */
static void apply_create(const Order *o)
{
    if (o->id > cap_orders) {
        while (o->id > cap_orders)
            cap_orders = cap_orders ? cap_orders * 2 : 1024;
        orders = xrealloc(orders, (size_t)cap_orders * sizeof(Order));
    }
    orders[o->id - 1] = *o;
    if (o->id > n_orders)
        n_orders = o->id;
    Customer *c = find_customer(o->customer_id);
    if (c->n == c->cap) {
        c->cap = c->cap ? c->cap * 2 : 8;
        c->orders = xrealloc(c->orders, c->cap * sizeof(int64_t));
    }
    c->orders[c->n++] = o->id;
}

static Order *find_order(int64_t id) { return id >= 1 && id <= n_orders ? &orders[id - 1] : NULL; }

static int status_of(const char *s, size_t len)
{
    for (int i = 0; i < 4; i++)
        if (strlen(STATUS[i]) == len && memcmp(STATUS[i], s, len) == 0)
            return i;
    return -1;
}

/* ------------------------------------------------------------------ output buffers */

typedef struct {
    char *data;
    size_t len, cap;
} Buf;

/* Appends printf-formatted text, growing the buffer as needed. */
static void buf_printf(Buf *b, const char *fmt, ...)
{
    for (;;) {
        va_list ap;
        va_start(ap, fmt);
        int n = vsnprintf(b->data ? b->data + b->len : NULL, b->data ? b->cap - b->len : 0, fmt, ap);
        va_end(ap);
        if (n < 0)
            die("format error");
        if (b->data && b->len + (size_t)n < b->cap) {
            b->len += (size_t)n;
            return;
        }
        b->cap = (b->cap + (size_t)n + 1) * 2;
        b->data = xrealloc(b->data, b->cap);
    }
}

/* {"id":7,"customer_id":17,"status":"new","lines":[{"sku":"ABC-1234","qty":2}],"total_qty":2} */
static void order_json(Buf *b, const Order *o)
{
    buf_printf(b, "{\"id\":%" PRId64 ",\"customer_id\":%" PRId64 ",\"status\":\"%s\",\"lines\":[", o->id,
               o->customer_id, STATUS[o->status]);
    for (int i = 0; i < o->n_lines; i++)
        buf_printf(b, "%s{\"sku\":\"%s\",\"qty\":%" PRId64 "}", i ? "," : "", o->lines[i].sku, o->lines[i].qty);
    buf_printf(b, "],\"total_qty\":%" PRId64 "}", o->total_qty);
}

static void journal_write(const Buf *line)
{
    if (fwrite(line->data, 1, line->len, journal) != line->len || fputc('\n', journal) == EOF || fflush(journal) != 0)
        die("cannot write the journal");
}

/* Replays the journal file if it exists (complete lines only). */
static void replay(const char *path)
{
    FILE *f = fopen(path, "rb");
    if (!f)
        return;
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *text = xrealloc(NULL, (size_t)size + 1);
    if (fread(text, 1, (size_t)size, f) != (size_t)size)
        die("cannot read the journal");
    fclose(f);
    JParser j = { 0 };
    for (char *p = text, *nl; (nl = memchr(p, '\n', (size_t)(text + size - p))) != NULL; p = nl + 1) {
        int root = j_parse(&j, p, (size_t)(nl - p));
        int op = j_get(&j, root, "op"), ok;
        if (op < 0 || j.nodes[op].type != J_STR)
            die("bad journal line");
        if (j.nodes[op].len == 6 && memcmp(j.nodes[op].s, "create", 6) == 0) {
            int on = j_get(&j, root, "order"), ln = j_get(&j, on, "lines");
            Order o = { 0 };
            o.id = j_int(&j, j_get(&j, on, "id"), &ok);
            o.customer_id = j_int(&j, j_get(&j, on, "customer_id"), &ok);
            int st = j_get(&j, on, "status");
            o.status = st >= 0 ? status_of(j.nodes[st].s, j.nodes[st].len) : -1;
            if (o.id < 1 || o.status < 0 || ln < 0 || !find_customer(o.customer_id))
                die("bad journal create");
            for (int l = j.nodes[ln].first; l >= 0; l = j.nodes[l].next)
                o.n_lines++;
            o.lines = xrealloc(NULL, (size_t)o.n_lines * sizeof(OrderLine));
            int i = 0;
            for (int l = j.nodes[ln].first; l >= 0; l = j.nodes[l].next, i++) {
                int sku = j_get(&j, l, "sku");
                if (sku < 0 || j.nodes[sku].len != 8)
                    die("bad journal line");
                memcpy(o.lines[i].sku, j.nodes[sku].s, 8);
                o.lines[i].sku[8] = '\0';
                o.lines[i].qty = j_int(&j, j_get(&j, l, "qty"), &ok);
                o.total_qty += o.lines[i].qty;
            }
            apply_create(&o);
        } else {
            Order *o = find_order(j_int(&j, j_get(&j, root, "id"), &ok));
            int st = j_get(&j, root, "status");
            if (!o || st < 0)
                die("bad journal status");
            o->status = status_of(j.nodes[st].s, j.nodes[st].len);
        }
    }
    j_free(&j);
    free(text);
}

/* ------------------------------------------------------------------ HTTP */

typedef struct {
    int status;
    const char *content_type;
    Buf body;
    char location[64];
} Response;

static const char *reason(int status)
{
    switch (status) {
    case 200: return "OK";
    case 201: return "Created";
    case 400: return "Bad Request";
    case 404: return "Not Found";
    case 409: return "Conflict";
    case 422: return "Unprocessable Entity";
    default: return "Error";
    }
}

static void error_response(Response *r, int status, const char *code)
{
    r->status = status;
    r->content_type = "application/json";
    r->body.len = 0;
    buf_printf(&r->body, "{\"error\":\"%s\"}", code);
}

/* A path id: decimal digits only (leading zeros allowed); -1 if it is anything else. */
static int64_t path_id(const char *s, size_t len)
{
    if (len == 0 || len > 18)
        return -1;
    int64_t v = 0;
    for (size_t i = 0; i < len; i++) {
        if (s[i] < '0' || s[i] > '9')
            return -1;
        v = v * 10 + (s[i] - '0');
    }
    return v;
}

static int is_sku(const char *s, size_t len)
{
    if (len != 8 || s[3] != '-')
        return 0;
    for (int i = 0; i < 8; i++) {
        if (i < 3 && !(s[i] >= 'A' && s[i] <= 'Z'))
            return 0;
        if (i > 3 && !(s[i] >= '0' && s[i] <= '9'))
            return 0;
    }
    return 1;
}

static void post_order(const char *body, size_t len, Response *r)
{
    JParser j = { 0 };
    int root = j_parse(&j, body, len), ok;
    int cid_node = j_get(&j, root, "customer_id"), lines = j_get(&j, root, "lines");
    int64_t cid = j_int(&j, cid_node, &ok);
    int bad = !ok || lines < 0 || j.nodes[lines].type != J_ARR;
    int n_lines = 0;
    for (int l = bad ? -1 : j.nodes[lines].first; l >= 0; l = j.nodes[l].next) {
        int sku = j_get(&j, l, "sku"), qty_ok;
        j_int(&j, j_get(&j, l, "qty"), &qty_ok);
        if (j.nodes[l].type != J_OBJ || sku < 0 || j.nodes[sku].type != J_STR || !qty_ok)
            bad = 1;
        n_lines++;
    }
    if (bad) {
        error_response(r, 400, "bad_request");
    } else if (!find_customer(cid)) {
        error_response(r, 422, "unknown_customer");
    } else if (n_lines < 1 || n_lines > 50) {
        error_response(r, 422, "invalid_lines");
    } else {
        Order o = { 0 };
        o.lines = xrealloc(NULL, (size_t)n_lines * sizeof(OrderLine));
        const char *err = NULL;
        for (int l = j.nodes[lines].first; l >= 0 && !err; l = j.nodes[l].next) {
            const JNode *sku = &j.nodes[j_get(&j, l, "sku")];
            int64_t qty = j_int(&j, j_get(&j, l, "qty"), &ok);
            if (!is_sku(sku->s, sku->len))
                err = "invalid_sku";
            else if (qty < 1 || qty > 999)
                err = "invalid_qty";
            else {
                memcpy(o.lines[o.n_lines].sku, sku->s, 8);
                o.lines[o.n_lines].sku[8] = '\0';
                o.lines[o.n_lines++].qty = qty;
                o.total_qty += qty;
            }
        }
        if (err) {
            free(o.lines);
            error_response(r, 422, err);
        } else {
            o.id = n_orders + 1;
            o.customer_id = cid;
            o.status = NEW;
            apply_create(&o);
            Buf line = { 0 };
            buf_printf(&line, "{\"op\":\"create\",\"order\":");
            order_json(&line, &o);
            buf_printf(&line, "}");
            journal_write(&line);
            free(line.data);
            r->status = 201;
            r->content_type = "application/json";
            order_json(&r->body, &o);
            snprintf(r->location, sizeof r->location, "/orders/%" PRId64, o.id);
        }
    }
    j_free(&j);
}

static void patch_order(Order *o, const char *body, size_t len, Response *r)
{
    JParser j = { 0 };
    int root = j_parse(&j, body, len);
    int st = j_get(&j, root, "status");
    int to = st >= 0 && j.nodes[st].type == J_STR ? status_of(j.nodes[st].s, j.nodes[st].len) : -1;
    j_free(&j);
    if (to < 0) {
        error_response(r, 400, "bad_request");
        return;
    }
    int allowed = (o->status == NEW && (to == PAID || to == CANCELLED)) || (o->status == PAID && to == SHIPPED);
    if (!allowed) {
        error_response(r, 409, "invalid_transition");
        return;
    }
    o->status = to;
    Buf line = { 0 };
    buf_printf(&line, "{\"op\":\"status\",\"id\":%" PRId64 ",\"status\":\"%s\"}", o->id, STATUS[to]);
    journal_write(&line);
    free(line.data);
    r->status = 200;
    r->content_type = "application/json";
    order_json(&r->body, o);
}

/* The value of query key `key` (the last one if repeated); NULL if absent. */
static const char *query_value(const char *query, const char *key, size_t *len)
{
    const char *found = NULL;
    size_t klen = strlen(key);
    for (const char *p = query; p && *p;) {
        const char *amp = strchr(p, '&'), *end = amp ? amp : p + strlen(p);
        const char *eq = memchr(p, '=', (size_t)(end - p));
        const char *kend = eq ? eq : end;
        if ((size_t)(kend - p) == klen && memcmp(p, key, klen) == 0) {
            found = eq ? eq + 1 : end;
            *len = (size_t)(end - found);
        }
        p = amp ? amp + 1 : NULL;
    }
    return found;
}

static void list_orders(Customer *c, const char *query, Response *r)
{
    size_t len = 2;
    const char *limit_text = query ? query_value(query, "limit", &len) : NULL;
    int64_t limit = limit_text ? path_id(limit_text, len) : 10;
    if (limit < 1 || limit > 100) {
        error_response(r, 400, "bad_request");
        return;
    }
    r->status = 200;
    r->content_type = "application/json";
    buf_printf(&r->body, "{\"customer_id\":%" PRId64 ",\"orders\":[", c->id);
    for (size_t i = 0; i < c->n && (int64_t)i < limit; i++) {
        if (i)
            buf_printf(&r->body, ",");
        order_json(&r->body, &orders[c->orders[c->n - 1 - i] - 1]);   /* highest id first */
    }
    buf_printf(&r->body, "]}");
}

/* Routes one request. Returns 1 for /shutdown. */
static int route(const char *method, char *target, const char *body, size_t body_len, Response *r)
{
    char *query = strchr(target, '?');
    if (query)
        *query++ = '\0';
    int get = strcmp(method, "GET") == 0, post = strcmp(method, "POST") == 0, patch = strcmp(method, "PATCH") == 0;
    size_t tlen = strlen(target);
    if (get && strcmp(target, "/shutdown") == 0) {
        r->status = 200;
        r->content_type = "text/plain";
        buf_printf(&r->body, "bye");
        return 1;
    }
    if (post && strcmp(target, "/orders") == 0) {
        post_order(body, body_len, r);
        return 0;
    }
    if ((get || patch) && tlen > 8 && memcmp(target, "/orders/", 8) == 0) {
        Order *o = find_order(path_id(target + 8, tlen - 8));
        if (!o)
            error_response(r, 404, "not_found");
        else if (get) {
            r->status = 200;
            r->content_type = "application/json";
            order_json(&r->body, o);
        } else {
            patch_order(o, body, body_len, r);
        }
        return 0;
    }
    if (get && tlen > 11 && memcmp(target, "/customers/", 11) == 0 && tlen > 18 &&
        strcmp(target + tlen - 7, "/orders") == 0) {
        Customer *c = find_customer(path_id(target + 11, tlen - 18));
        if (!c || path_id(target + 11, tlen - 18) < 0)
            error_response(r, 404, "not_found");
        else
            list_orders(c, query, r);
        return 0;
    }
    error_response(r, 404, "not_found");
    return 0;
}

static void send_all(socket_t s, const char *buf, size_t len)
{
    while (len > 0) {
        int n = send(s, buf, (int)len, 0);
        if (n <= 0)
            return;
        buf += n;
        len -= (size_t)n;
    }
}

static int header_is(const char *line, const char *name)
{
    size_t n = strlen(name);
    for (size_t i = 0; i < n; i++) {
        char c = line[i];
        if (c >= 'A' && c <= 'Z')
            c = (char)(c | 0x20);
        if (c != name[i])
            return 0;
    }
    return line[n] == ':';
}

/* Reads one request from the connection, answers it. Returns 1 when the server should stop. */
static int handle(socket_t s)
{
    static char *req;
    static size_t cap;
    size_t len = 0, head_end = 0;
    if (!req) {
        cap = 65536;
        req = xrealloc(NULL, cap);
    }
    for (;;) {                                        /* headers: up to the empty line */
        if (len + 1 >= cap) {
            cap *= 2;
            req = xrealloc(req, cap);
        }
        int n = recv(s, req + len, (int)(cap - len - 1), 0);
        if (n <= 0)
            return 0;                                 /* closed (readiness probe), error or timeout */
        len += (size_t)n;
        req[len] = '\0';
        char *e = strstr(req, "\r\n\r\n");
        if (e) {
            head_end = (size_t)(e - req) + 4;
            break;
        }
    }
    size_t content_length = 0;
    for (char *line = strstr(req, "\r\n") + 2; line < req + head_end - 2; line = strstr(line, "\r\n") + 2)
        if (header_is(line, "content-length"))
            content_length = (size_t)strtoul(line + 15, NULL, 10);
    while (len < head_end + content_length) {        /* body */
        if (head_end + content_length + 1 > cap) {
            cap = head_end + content_length + 1;
            req = xrealloc(req, cap);
        }
        int n = recv(s, req + len, (int)(head_end + content_length - len), 0);
        if (n <= 0)
            return 0;
        len += (size_t)n;
    }

    /* Request line: METHOD SP target SP version */
    char *sp1 = strchr(req, ' '), *sp2 = sp1 ? strchr(sp1 + 1, ' ') : NULL;
    if (!sp1 || !sp2)
        return 0;
    *sp1 = '\0';
    *sp2 = '\0';
    Response r = { 0 };
    int stop = route(req, sp1 + 1, req + head_end, content_length, &r);

    Buf out = { 0 };
    buf_printf(&out, "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %zu\r\n", r.status, reason(r.status),
               r.content_type, r.body.len);
    if (r.location[0])
        buf_printf(&out, "Location: %s\r\n", r.location);
    buf_printf(&out, "Connection: close\r\n\r\n");
    if (r.body.len) {
        out.data = xrealloc(out.data, out.len + r.body.len);
        memcpy(out.data + out.len, r.body.data, r.body.len);
        out.len += r.body.len;
    }
    send_all(s, out.data, out.len);                  /* one send: headers and body together */
    free(out.data);
    free(r.body.data);
    return stop;
}

int main(int argc, char **argv)
{
    if (argc < 4) {
        fprintf(stderr, "usage: orders-api port customers.json journal.jsonl\n");
        return 2;
    }
    load_customers(argv[2]);
    replay(argv[3]);
    journal = fopen(argv[3], "ab");
    if (!journal)
        die("cannot open the journal");

#ifdef _WIN32
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0)
        die("WSAStartup failed");
#else
    signal(SIGPIPE, SIG_IGN);
#endif
    socket_t server = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (server == INVALID_SOCKET)
        die("socket failed");
#ifndef _WIN32
    int yes = 1;
    setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
#endif
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons((unsigned short)atoi(argv[1]));
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(server, (struct sockaddr *)&addr, sizeof addr) != 0 || listen(server, SOMAXCONN) != 0)
        die("cannot listen");

    int done = 0;
    while (!done) {
        socket_t client = accept(server, NULL, NULL);
        if (client == INVALID_SOCKET)
            continue;
        /* A silent client must not block the single-threaded loop forever: 5 s receive timeout. */
#ifdef _WIN32
        DWORD timeout_ms = 5000;
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, (const char *)&timeout_ms, sizeof timeout_ms);
#else
        struct timeval tv = { 5, 0 };
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
#endif
        done = handle(client);
        shutdown(client, SHUT_WR_FLAG);               /* send FIN after the response */
        CLOSE_SOCKET(client);
    }
    CLOSE_SOCKET(server);
    fclose(journal);
#ifdef _WIN32
    WSACleanup();
#endif
    return 0;
}
