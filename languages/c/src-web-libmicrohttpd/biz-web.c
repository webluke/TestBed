/*
 * Task: biz-web - server-rendered customer records web app: a paged HTML table, an edit form,
 * urlencoded posts with validation, 303 after a save, 422 with the error list.
 *
 * Third-party variant: GNU libmicrohttpd 1.0.11 (LGPL-2.1+, linked dynamically) does the HTTP:
 * request parsing, query-string decoding (MHD_get_connection_values, the last repeated key wins),
 * the urlencoded form decoder (MHD_PostProcessor: '+' -> space, %XX -> byte, values kept as UTF-8
 * bytes unchanged), response headers and connections. Like the standard-library C version it is
 * one thread serving one request at a time: the daemon runs in external polling mode and main()
 * drives it with MHD_run_wait, so saves need no lock; /shutdown stops the loop once its answer has
 * been sent (request-completed callback).
 *
 * The rest is the standard-library version: the customers file is parsed by the same small
 * hand-written JSON parser (the web group changes only the HTTP layer), pages are built in a
 * growable buffer, every text from the data is HTML-escaped (& < > " '), validation counts code
 * points as the UTF-8 bytes that are not continuation bytes.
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
#else
#  include <arpa/inet.h>
#  include <netinet/in.h>
#  include <sys/socket.h>
#endif
#include <microhttpd.h>

static void die(const char *msg)
{
    fprintf(stderr, "biz-web: %s\n", msg);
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

/* ------------------------------------------------------------------ text buffers */

typedef struct {
    char *data;
    size_t len, cap;
} Buf;

static void buf_add(Buf *b, const char *p, size_t n)
{
    if (b->len + n + 1 > b->cap) {
        while (b->len + n + 1 > b->cap)
            b->cap = b->cap ? b->cap * 2 : 4096;
        b->data = xrealloc(b->data, b->cap);
    }
    memcpy(b->data + b->len, p, n);
    b->len += n;
    b->data[b->len] = '\0';
}

static void buf_str(Buf *b, const char *s) { buf_add(b, s, strlen(s)); }

static void buf_int(Buf *b, int64_t v)
{
    char tmp[24];
    buf_add(b, tmp, (size_t)snprintf(tmp, sizeof tmp, "%" PRId64, v));
}

/* HTML-escapes s[0..n): & < > " ' (the same five as Python's html.escape). */
static void buf_escaped(Buf *b, const char *s, size_t n)
{
    size_t start = 0;
    for (size_t i = 0; i < n; i++) {
        const char *rep = NULL;
        switch (s[i]) {
        case '&': rep = "&amp;"; break;
        case '<': rep = "&lt;"; break;
        case '>': rep = "&gt;"; break;
        case '"': rep = "&quot;"; break;
        case '\'': rep = "&#x27;"; break;
        }
        if (rep) {
            buf_add(b, s + start, i - start);
            buf_str(b, rep);
            start = i + 1;
        }
    }
    buf_add(b, s + start, n - start);
}

/* ------------------------------------------------------------------ customers */

typedef struct {
    char *data;
    size_t len;
} Text;

static Text text_copy(const char *s, size_t n)
{
    Text t = { xrealloc(NULL, n + 1), n };
    memcpy(t.data, s, n);
    t.data[n] = '\0';
    return t;
}

/* The six editable values as a form holds them (credit_limit as text, active as a flag). */
typedef struct {
    Text name, email, phone, credit_limit, notes;
    int active;
} Values;

typedef struct {
    int64_t id;
    Values v;                     /* credit_limit holds the decimal text of the integer */
} Customer;

static Customer *customers;       /* sorted by id */
static size_t n_customers;

static void values_free(Values *v)
{
    free(v->name.data);
    free(v->email.data);
    free(v->phone.data);
    free(v->credit_limit.data);
    free(v->notes.data);
}

static int by_id(const void *a, const void *b)
{
    int64_t x = ((const Customer *)a)->id, y = ((const Customer *)b)->id;
    return (x > y) - (x < y);
}

static Customer *find_customer(int64_t id)
{
    Customer key = { .id = id };
    return bsearch(&key, customers, n_customers, sizeof(Customer), by_id);
}

static Text json_text(const JParser *j, int obj, const char *key)
{
    int n = j_get(j, obj, key);
    if (n < 0 || j->nodes[n].type != J_STR)
        die("customer field missing");
    return text_copy(j->nodes[n].s, j->nodes[n].len);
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
    int list = j_get(&j, j_parse(&j, text, (size_t)size), "customers");
    if (list < 0 || j.nodes[list].type != J_ARR)
        die("bad customers file");
    for (int c = j.nodes[list].first; c >= 0; c = j.nodes[c].next)
        n_customers++;
    customers = xrealloc(NULL, n_customers * sizeof(Customer));
    size_t k = 0;
    for (int c = j.nodes[list].first; c >= 0; c = j.nodes[c].next, k++) {
        int ok1, ok2;
        Customer *x = &customers[k];
        x->id = j_int(&j, j_get(&j, c, "id"), &ok1);
        int64_t limit = j_int(&j, j_get(&j, c, "credit_limit"), &ok2);
        int active = j_get(&j, c, "active");
        if (!ok1 || !ok2 || active < 0)
            die("bad customer record");
        char digits[24];
        x->v.credit_limit = text_copy(digits, (size_t)snprintf(digits, sizeof digits, "%" PRId64, limit));
        x->v.name = json_text(&j, c, "name");
        x->v.email = json_text(&j, c, "email");
        x->v.phone = json_text(&j, c, "phone");
        x->v.notes = json_text(&j, c, "notes");
        x->v.active = j.nodes[active].type == J_TRUE;
    }
    qsort(customers, n_customers, sizeof(Customer), by_id);
    j_free(&j);
    free(text);
}

/* ------------------------------------------------------------------ validation (shared with biz-desktop) */

enum { ERR_NAME = 1, ERR_EMAIL = 2, ERR_CREDIT = 4 };

/* Code points of valid UTF-8 = bytes that are not continuation bytes (10xxxxxx). */
static size_t code_points(const Text *t)
{
    size_t n = 0;
    for (size_t i = 0; i < t->len; i++)
        n += ((unsigned char)t->data[i] & 0xC0) != 0x80;
    return n;
}

static int validate(const Values *v)
{
    int errors = 0;
    size_t cps = code_points(&v->name);
    if (cps < 1 || cps > 100)
        errors |= ERR_NAME;
    /* email: exactly one '@', something before it, a '.' after it that is not the domain's first
       or last character ('.' is ASCII, so checking bytes gives the same answer as code points) */
    const char *e = v->email.data;
    size_t len = v->email.len, ats = 0, at = 0;
    for (size_t i = 0; i < len; i++)
        if (e[i] == '@') {
            ats++;
            at = i;
        }
    int dot = 0;
    for (size_t i = at + 2; ats == 1 && i + 1 < len; i++)
        dot |= e[i] == '.';
    if (ats != 1 || at < 1 || !dot)
        errors |= ERR_EMAIL;
    /* credit limit: 1-7 ASCII digits, at most 1000000 */
    const Text *c = &v->credit_limit;
    int digits_ok = c->len >= 1 && c->len <= 7;
    long value = 0;
    for (size_t i = 0; digits_ok && i < c->len; i++) {
        digits_ok = c->data[i] >= '0' && c->data[i] <= '9';
        value = value * 10 + (c->data[i] - '0');
    }
    if (!digits_ok || value > 1000000)
        errors |= ERR_CREDIT;
    return errors;
}

/* ------------------------------------------------------------------ pages */

#define PAGE_SIZE 50

static void list_page(Buf *b, size_t page, size_t pages)
{
    buf_str(b, "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customers</title></head><body>\n"
               "<h1>Customers</h1>\n<table data-page=\"");
    buf_int(b, (int64_t)page);
    buf_str(b, "\" data-pages=\"");
    buf_int(b, (int64_t)pages);
    buf_str(b, "\" data-total=\"");
    buf_int(b, (int64_t)n_customers);
    buf_str(b, "\">\n<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n");
    for (size_t i = (page - 1) * PAGE_SIZE; i < page * PAGE_SIZE && i < n_customers; i++) {
        const Customer *c = &customers[i];
        buf_str(b, "<tr data-id=\"");
        buf_int(b, c->id);
        buf_str(b, "\"><td data-field=\"name\">");
        buf_escaped(b, c->v.name.data, c->v.name.len);
        buf_str(b, "</td><td data-field=\"email\">");
        buf_escaped(b, c->v.email.data, c->v.email.len);
        buf_str(b, "</td><td data-field=\"credit_limit\">");
        buf_str(b, c->v.credit_limit.data);
        buf_str(b, "</td><td data-field=\"active\">");
        buf_str(b, c->v.active ? "yes" : "no");
        buf_str(b, "</td><td><a href=\"/customers/");
        buf_int(b, c->id);
        buf_str(b, "/edit\">Edit</a></td></tr>\n");
    }
    buf_str(b, "</table>\n<p>");
    if (page > 1) {
        buf_str(b, "<a href=\"/?page=");
        buf_int(b, (int64_t)page - 1);
        buf_str(b, "\">Previous</a> ");
    }
    if (page < pages) {
        buf_str(b, "<a href=\"/?page=");
        buf_int(b, (int64_t)page + 1);
        buf_str(b, "\">Next</a>");
    }
    buf_str(b, "</p>\n</body></html>\n");
}

static void input(Buf *b, const char *label, const char *name, const Text *value)
{
    buf_str(b, "<label>");
    buf_str(b, label);
    buf_str(b, " <input type=\"text\" name=\"");
    buf_str(b, name);
    buf_str(b, "\" value=\"");
    buf_escaped(b, value->data, value->len);
    buf_str(b, "\"></label><br>\n");
}

static void edit_page(Buf *b, int64_t id, const Values *v, int saved, int errors)
{
    buf_str(b, "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Edit customer ");
    buf_int(b, id);
    buf_str(b, "</title></head><body>\n<h1>Customer ");
    buf_int(b, id);
    buf_str(b, "</h1>\n");
    if (saved)
        buf_str(b, "<p data-saved=\"1\">Saved</p>\n");
    if (errors) {
        buf_str(b, "<ul data-errors=\"");
        buf_int(b, (errors & 1) + (errors >> 1 & 1) + (errors >> 2 & 1));
        buf_str(b, "\">\n");
        if (errors & ERR_NAME)
            buf_str(b, "<li data-error=\"name\">Name must be 1 to 100 characters.</li>\n");
        if (errors & ERR_EMAIL)
            buf_str(b, "<li data-error=\"email\">Email must look like name@example.com.</li>\n");
        if (errors & ERR_CREDIT)
            buf_str(b, "<li data-error=\"credit_limit\">Credit limit must be a whole number from 0 to 1000000.</li>\n");
        buf_str(b, "</ul>\n");
    }
    buf_str(b, "<form method=\"post\" action=\"/customers/");
    buf_int(b, id);
    buf_str(b, "\">\n");
    input(b, "Name", "name", &v->name);
    input(b, "Email", "email", &v->email);
    input(b, "Phone", "phone", &v->phone);
    input(b, "Credit limit", "credit_limit", &v->credit_limit);
    buf_str(b, v->active ? "<label><input type=\"checkbox\" name=\"active\" value=\"1\" checked> Active</label><br>\n"
                         : "<label><input type=\"checkbox\" name=\"active\" value=\"1\"> Active</label><br>\n");
    buf_str(b, "<label>Notes <textarea name=\"notes\">");
    buf_escaped(b, v->notes.data, v->notes.len);
    buf_str(b, "</textarea></label><br>\n<button type=\"submit\">Save</button>\n</form>\n"
               "<p><a href=\"/\">Back to the list</a></p>\n</body></html>\n");
}

/* A decimal number made of ASCII digits only (leading zeros allowed); -1 otherwise. */
static int64_t parse_digits(const char *s, size_t n)
{
    if (n == 0 || n > 18)
        return -1;
    int64_t v = 0;
    for (size_t i = 0; i < n; i++) {
        if (s[i] < '0' || s[i] > '9')
            return -1;
        v = v * 10 + (s[i] - '0');
    }
    return v;
}

/* ------------------------------------------------------------------ libmicrohttpd */

/* Per-request state, kept in MHD's request closure from the first call to the completed callback. */
typedef struct {
    struct MHD_PostProcessor *pp; /* only for POST /customers/<id> of a known customer */
    Values form;                  /* the decoded form fields */
    Customer *customer;
    int shutdown;
} Req;

static volatile int done;

/* The last value of GET argument `key` (MHD has already split and decoded the query string). */
typedef struct {
    const char *key, *value;
    int found;
} ArgLookup;

static enum MHD_Result arg_iter(void *cls, enum MHD_ValueKind kind, const char *key, const char *value)
{
    (void)kind;
    ArgLookup *l = cls;
    if (strcmp(key, l->key) == 0) {          /* the last one wins */
        l->value = value ? value : "";
        l->found = 1;
    }
    return MHD_YES;
}

static ArgLookup query_arg(struct MHD_Connection *c, const char *key)
{
    ArgLookup l = { key, NULL, 0 };
    MHD_get_connection_values(c, MHD_GET_ARGUMENT_KIND, arg_iter, &l);
    return l;
}

/* MHD's urlencoded form decoder calls this with each value, possibly in several pieces (off > 0). */
static enum MHD_Result form_iter(void *cls, enum MHD_ValueKind kind, const char *key, const char *filename,
                                 const char *content_type, const char *transfer_encoding, const char *data,
                                 uint64_t off, size_t size)
{
    (void)kind; (void)filename; (void)content_type; (void)transfer_encoding;
    Values *v = cls;
    Text *slot = strcmp(key, "name") == 0 ? &v->name
               : strcmp(key, "email") == 0 ? &v->email
               : strcmp(key, "phone") == 0 ? &v->phone
               : strcmp(key, "credit_limit") == 0 ? &v->credit_limit
               : strcmp(key, "notes") == 0 ? &v->notes : NULL;
    if (slot) {
        if (off == 0)                        /* a new value (a repeated key: the last one wins) */
            slot->len = 0;
        slot->data = xrealloc(slot->data, slot->len + size + 1);
        memcpy(slot->data + slot->len, data, size);
        slot->len += size;
        slot->data[slot->len] = '\0';
    } else if (strcmp(key, "active") == 0) {
        v->active = 1;
    }
    return MHD_YES;
}

static enum MHD_Result send_page(struct MHD_Connection *c, unsigned status, const char *type, Buf *body,
                                 const char *location)
{
    struct MHD_Response *r = MHD_create_response_from_buffer_copy(body->len, body->data ? body->data : "");
    free(body->data);
    if (!r)
        return MHD_NO;
    if (type)
        MHD_add_response_header(r, MHD_HTTP_HEADER_CONTENT_TYPE, type);
    if (location)
        MHD_add_response_header(r, MHD_HTTP_HEADER_LOCATION, location);
    enum MHD_Result ret = MHD_queue_response(c, status, r);
    MHD_destroy_response(r);
    return ret;
}

static enum MHD_Result not_found(struct MHD_Connection *c)
{
    Buf b = { 0 };
    buf_str(&b, "Not Found");
    return send_page(c, MHD_HTTP_NOT_FOUND, "text/plain", &b, NULL);
}

/* /customers/<id>[/edit]: the customer, or NULL; *edit says whether the path ends in /edit. */
static Customer *customer_path(const char *url, int *edit, int *bare)
{
    *edit = *bare = 0;
    size_t len = strlen(url);
    if (len <= 11 || memcmp(url, "/customers/", 11) != 0)
        return NULL;
    const char *id_text = url + 11, *slash = strchr(id_text, '/');
    size_t id_len = slash ? (size_t)(slash - id_text) : strlen(id_text);
    *edit = slash && strcmp(slash, "/edit") == 0;
    *bare = !slash;
    return find_customer(parse_digits(id_text, id_len));
}

static enum MHD_Result handler(void *cls, struct MHD_Connection *c, const char *url, const char *method,
                               const char *version, const char *upload_data, size_t *upload_data_size, void **req_cls)
{
    (void)cls; (void)version;
    Req *rq = *req_cls;
    int get = strcmp(method, "GET") == 0, post = strcmp(method, "POST") == 0;
    if (!rq) {                               /* first call: the headers have arrived */
        rq = calloc(1, sizeof *rq);
        if (!rq)
            return MHD_NO;
        *req_cls = rq;
        int edit, bare;
        Customer *cu = post ? customer_path(url, &edit, &bare) : NULL;
        if (cu && bare) {
            rq->customer = cu;
            rq->form = (Values){ text_copy("", 0), text_copy("", 0), text_copy("", 0), text_copy("", 0), text_copy("", 0), 0 };
            rq->pp = MHD_create_post_processor(c, 16 * 1024, form_iter, &rq->form);
        }
        return MHD_YES;
    }
    if (*upload_data_size) {                 /* body data: decode the form, or read and discard */
        if (rq->pp && MHD_post_process(rq->pp, upload_data, *upload_data_size) != MHD_YES)
            return MHD_NO;
        *upload_data_size = 0;
        return MHD_YES;
    }

    /* The whole request has been read: route it. */
    Buf b = { 0 };
    if (get && strcmp(url, "/") == 0) {
        ArgLookup l = query_arg(c, "page");
        size_t pages = (n_customers + PAGE_SIZE - 1) / PAGE_SIZE;
        int64_t page = l.found ? parse_digits(l.value, strlen(l.value)) : 1;
        if (page < 1 || (size_t)page > pages)
            return not_found(c);
        list_page(&b, (size_t)page, pages);
        return send_page(c, MHD_HTTP_OK, "text/html; charset=utf-8", &b, NULL);
    }
    if (get && strcmp(url, "/shutdown") == 0) {
        rq->shutdown = 1;
        buf_str(&b, "bye");
        return send_page(c, MHD_HTTP_OK, "text/plain", &b, NULL);
    }
    int edit, bare;
    Customer *cu = (get || post) ? customer_path(url, &edit, &bare) : NULL;
    if (cu && get && edit) {
        ArgLookup l = query_arg(c, "saved");
        edit_page(&b, cu->id, &cu->v, l.found && strcmp(l.value, "1") == 0, 0);
        return send_page(c, MHD_HTTP_OK, "text/html; charset=utf-8", &b, NULL);
    }
    if (cu && post && bare && rq->pp) {
        Values *v = &rq->form;
        int errors = validate(v);
        if (errors) {
            edit_page(&b, cu->id, v, 0, errors);
            return send_page(c, MHD_HTTP_UNPROCESSABLE_ENTITY, "text/html; charset=utf-8", &b, NULL);
        }
        char digits[24];                     /* "007" is stored and shown as 7 */
        snprintf(digits, sizeof digits, "%ld", strtol(v->credit_limit.data, NULL, 10));
        free(v->credit_limit.data);
        v->credit_limit = text_copy(digits, strlen(digits));
        values_free(&cu->v);
        cu->v = *v;
        memset(v, 0, sizeof *v);             /* now owned by the customer */
        char location[64];
        snprintf(location, sizeof location, "/customers/%" PRId64 "/edit?saved=1", cu->id);
        return send_page(c, MHD_HTTP_SEE_OTHER, NULL, &b, location);
    }
    return not_found(c);
}

static void completed(void *cls, struct MHD_Connection *c, void **req_cls, enum MHD_RequestTerminationCode toe)
{
    (void)cls; (void)c; (void)toe;
    Req *rq = *req_cls;
    if (!rq)
        return;
    if (rq->pp)
        MHD_destroy_post_processor(rq->pp);
    if (rq->customer)
        values_free(&rq->form);
    if (rq->shutdown)
        done = 1;
    free(rq);
    *req_cls = NULL;
}

int main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr, "usage: biz-web port customers.json\n");
        return 2;
    }
    load_customers(argv[2]);
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons((unsigned short)atoi(argv[1]));
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    struct MHD_Daemon *d = MHD_start_daemon(MHD_USE_AUTO, (uint16_t)atoi(argv[1]), NULL, NULL, handler, NULL,
                                            MHD_OPTION_SOCK_ADDR, (struct sockaddr *)&addr,
                                            MHD_OPTION_NOTIFY_COMPLETED, completed, NULL,
                                            MHD_OPTION_END);
    if (!d)
        die("cannot listen");
    while (!done)
        MHD_run_wait(d, -1);
    MHD_stop_daemon(d);
    return 0;
}
