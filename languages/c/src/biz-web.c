/*
 * Task: biz-web - server-rendered customer records web app: a paged HTML table, an edit form,
 * urlencoded posts with validation, 303 after a save, 422 with the error list.
 *
 * C has no web framework, no networking and no JSON in its standard library, so (as the spec
 * says for a language with only sockets) HTTP/1.1 is written by hand over the operating system's
 * socket API: Winsock 2 on Windows, BSD sockets elsewhere. Like the http task it is one thread
 * with one blocking accept() loop serving one request per connection; the spec allows one request
 * at a time, and it means saves need no lock. The customers file is parsed by a small hand-written
 * RFC 8259 parser into an index-linked node array (strings unescaped into a side buffer).
 *
 * Pages are built by appending to a growable buffer; every text from the data goes through an
 * HTML escaper for & < > " ' (the five characters Python's html.escape handles). Form bodies and
 * query strings are split on '&' and the first '=', '+' becomes a space and %XX a byte; the bytes
 * are kept as UTF-8 unchanged. A repeated key's last value wins. Validation counts code points as
 * the UTF-8 bytes that are not continuation bytes. Customers are an array sorted by id (bsearch);
 * a valid save replaces the record's six values.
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

/* ------------------------------------------------------------------ query strings and forms */

static int hex_digit(char c)
{
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}

/* Decodes application/x-www-form-urlencoded text: '+' -> space, %XX -> byte. */
static Text url_decode(const char *s, size_t n)
{
    Text t = { xrealloc(NULL, n + 1), 0 };
    for (size_t i = 0; i < n; i++) {
        if (s[i] == '+') {
            t.data[t.len++] = ' ';
        } else if (s[i] == '%' && i + 2 < n && hex_digit(s[i + 1]) >= 0 && hex_digit(s[i + 2]) >= 0) {
            t.data[t.len++] = (char)(hex_digit(s[i + 1]) * 16 + hex_digit(s[i + 2]));
            i += 2;
        } else {
            t.data[t.len++] = s[i];
        }
    }
    t.data[t.len] = '\0';
    return t;
}

/* Calls fn(key, value) for every pair of a query string or form body, in order. */
typedef void (*PairFn)(void *ctx, const Text *key, const Text *value);

static void each_pair(const char *s, size_t n, PairFn fn, void *ctx)
{
    const char *end = s + n;
    while (s < end) {
        const char *amp = memchr(s, '&', (size_t)(end - s));
        const char *stop = amp ? amp : end;
        if (stop > s) {
            const char *eq = memchr(s, '=', (size_t)(stop - s));
            Text key = url_decode(s, (size_t)((eq ? eq : stop) - s));
            Text value = eq ? url_decode(eq + 1, (size_t)(stop - eq - 1)) : text_copy("", 0);
            fn(ctx, &key, &value);
            free(key.data);
            free(value.data);
        }
        s = stop + 1;
    }
}

typedef struct {
    const char *want;
    Text value;
    int found;
} Lookup;

static void lookup_pair(void *ctx, const Text *key, const Text *value)
{
    Lookup *l = ctx;
    if (strcmp(key->data, l->want) == 0) {                 /* the last one wins */
        free(l->value.data);
        l->value = text_copy(value->data, value->len);
        l->found = 1;
    }
}

static void form_pair(void *ctx, const Text *key, const Text *value)
{
    Values *v = ctx;
    Text *slot = strcmp(key->data, "name") == 0 ? &v->name
               : strcmp(key->data, "email") == 0 ? &v->email
               : strcmp(key->data, "phone") == 0 ? &v->phone
               : strcmp(key->data, "credit_limit") == 0 ? &v->credit_limit
               : strcmp(key->data, "notes") == 0 ? &v->notes : NULL;
    if (slot) {
        free(slot->data);
        *slot = text_copy(value->data, value->len);
    } else if (strcmp(key->data, "active") == 0) {
        v->active = 1;
    }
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

/* ------------------------------------------------------------------ routing */

typedef struct {
    int status;
    const char *content_type;     /* NULL: no body (303) */
    Buf body;
    char location[64];
} Response;

static void not_found(Response *r)
{
    r->status = 404;
    r->content_type = "text/plain";
    buf_str(&r->body, "Not Found");
}

/* Routes one request. Returns 1 for /shutdown. */
static int route(const char *method, char *target, const char *body, size_t body_len, Response *r)
{
    char *query = strchr(target, '?');
    if (query)
        *query++ = '\0';
    size_t qlen = query ? strlen(query) : 0, tlen = strlen(target);
    int get = strcmp(method, "GET") == 0, post = strcmp(method, "POST") == 0;
    if (get && strcmp(target, "/") == 0) {
        Lookup l = { "page", { NULL, 0 }, 0 };
        if (query)
            each_pair(query, qlen, lookup_pair, &l);
        size_t pages = (n_customers + PAGE_SIZE - 1) / PAGE_SIZE;
        int64_t page = l.found ? parse_digits(l.value.data, l.value.len) : 1;
        free(l.value.data);
        if (page < 1 || (size_t)page > pages) {
            not_found(r);
            return 0;
        }
        r->status = 200;
        r->content_type = "text/html; charset=utf-8";
        list_page(&r->body, (size_t)page, pages);
        return 0;
    }
    if (get && strcmp(target, "/shutdown") == 0) {
        r->status = 200;
        r->content_type = "text/plain";
        buf_str(&r->body, "bye");
        return 1;
    }
    /* /customers/<id>/edit (GET) and /customers/<id> (POST) */
    if ((get || post) && tlen > 11 && memcmp(target, "/customers/", 11) == 0) {
        const char *id_text = target + 11, *slash = strchr(id_text, '/');
        size_t id_len = slash ? (size_t)(slash - id_text) : strlen(id_text);
        int edit_path = slash && strcmp(slash, "/edit") == 0;
        Customer *c = find_customer(parse_digits(id_text, id_len));
        if (c && get && edit_path) {
            Lookup l = { "saved", { NULL, 0 }, 0 };
            if (query)
                each_pair(query, qlen, lookup_pair, &l);
            int saved = l.found && strcmp(l.value.data, "1") == 0;
            free(l.value.data);
            r->status = 200;
            r->content_type = "text/html; charset=utf-8";
            edit_page(&r->body, c->id, &c->v, saved, 0);
            return 0;
        }
        if (c && post && !slash) {
            Values v = { text_copy("", 0), text_copy("", 0), text_copy("", 0), text_copy("", 0), text_copy("", 0), 0 };
            each_pair(body, body_len, form_pair, &v);
            int errors = validate(&v);
            if (errors) {
                r->status = 422;
                r->content_type = "text/html; charset=utf-8";
                edit_page(&r->body, c->id, &v, 0, errors);
                values_free(&v);
                return 0;
            }
            char digits[24];                                /* "007" is stored and shown as 7 */
            snprintf(digits, sizeof digits, "%ld", strtol(v.credit_limit.data, NULL, 10));
            free(v.credit_limit.data);
            v.credit_limit = text_copy(digits, strlen(digits));
            values_free(&c->v);
            c->v = v;
            r->status = 303;
            snprintf(r->location, sizeof r->location, "/customers/%" PRId64 "/edit?saved=1", c->id);
            return 0;
        }
    }
    not_found(r);
    return 0;
}

static const char *reason(int status)
{
    switch (status) {
    case 200: return "OK";
    case 303: return "See Other";
    case 404: return "Not Found";
    case 422: return "Unprocessable Entity";
    default: return "Error";
    }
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
    char head[256];
    int n = snprintf(head, sizeof head, "HTTP/1.1 %d %s\r\n", r.status, reason(r.status));
    buf_add(&out, head, (size_t)n);
    if (r.content_type) {
        n = snprintf(head, sizeof head, "Content-Type: %s\r\n", r.content_type);
        buf_add(&out, head, (size_t)n);
    }
    if (r.location[0]) {
        n = snprintf(head, sizeof head, "Location: %s\r\n", r.location);
        buf_add(&out, head, (size_t)n);
    }
    n = snprintf(head, sizeof head, "Content-Length: %zu\r\nConnection: close\r\n\r\n", r.body.len);
    buf_add(&out, head, (size_t)n);
    buf_add(&out, r.body.data ? r.body.data : "", r.body.len);
    send_all(s, out.data, out.len);                  /* one send: headers and body together */
    free(out.data);
    free(r.body.data);
    return stop;
}

int main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr, "usage: biz-web port customers.json\n");
        return 2;
    }
    load_customers(argv[2]);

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
#ifdef _WIN32
    WSACleanup();
#endif
    return 0;
}
