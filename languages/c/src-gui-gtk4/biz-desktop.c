/*
 * Task: biz-desktop - customer records desktop client: load customers from the records server,
 * show them in a list and an edit form, validate and save two edits, read the widgets back.
 *
 * Third-party variant: GTK 4 (LGPL-2.1+), the same code on Windows, macOS and Linux. A GtkWindow
 * with a GtkListView over a GtkStringList ("<id> <name>" items; an item is updated with
 * gtk_string_list_splice), a GtkSingleSelection, and a GtkGrid form: a GtkLabel for the id,
 * GtkEntry fields for name, email, phone and credit limit, a GtkCheckButton, a GtkTextView for the
 * notes (GtkTextBuffer keeps "\n", no conversion) and a Save button. The save step is what the
 * button would run, called directly. Painted = first after-paint of the window's GdkFrameClock.
 *
 * HTTP: neither C nor GTK/GLib has an HTTP client (libsoup is a separate library and not this
 * variant's pick), so, as the spec says for such a language, all four requests are hand-written
 * HTTP/1.1 over a TCP connection, here from GIO (GSocketClient with proxies off), the stdlib
 * row's request and response code otherwise unchanged. JSON: the stdlib row's hand-written
 * parser and canonical serializer. If BENCH_HOLD_MS is set, the window stays up that long after
 * the output (screenshots only).
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <gtk/gtk.h>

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

/* ------------------------------------------------------------------ raw HTTP/1.1 over a GIO TCP socket */

/* Sends one request with "Connection: close" on a new GIO connection (GSocketClient, proxies off)
 * to 127.0.0.1:port and reads the response: status line, headers up to the empty line, then
 * Content-Length bytes (or everything until the server closes). Returns the status; the body goes
 * to *body. GTK and GLib have no HTTP client (libsoup is a separate library), so both customers
 * use this. */
static int raw_request(int port, const char *method, const char *path, const Buf *payload, Buf *body)
{
    GError *err = NULL;
    GSocketClient *client = g_socket_client_new();
    g_socket_client_set_enable_proxy(client, FALSE);
    GSocketConnection *conn = g_socket_client_connect_to_host(client, "127.0.0.1", (guint16)port, NULL, &err);
    if (!conn)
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
    if (!g_output_stream_write_all(g_io_stream_get_output_stream(G_IO_STREAM(conn)), req.data, req.len, NULL, NULL, &err))
        die("send failed");
    free(req.data);

    GInputStream *input = g_io_stream_get_input_stream(G_IO_STREAM(conn));
    Buf in = { 0 };
    char tmp[16384];
    size_t head = 0;                                  /* offset of the body; 0 = headers incomplete */
    long content_length = -1;
    for (;;) {
        gssize n = g_input_stream_read(input, tmp, sizeof tmp, NULL, &err);
        if (n > 0)
            buf_add(&in, tmp, (size_t)n);
        char *head_end;
        if (!head && in.data && (head_end = strstr(in.data, "\r\n\r\n")) != NULL) {
            head = (size_t)(head_end - in.data) + 4;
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
        if (head && content_length >= 0 && in.len - head >= (size_t)content_length)
            break;
    }
    g_io_stream_close(G_IO_STREAM(conn), NULL, NULL);
    g_object_unref(conn);
    g_object_unref(client);
    if (!head)
        die("bad HTTP response");
    int status = 0;
    if (sscanf(in.data, "HTTP/%*d.%*d %d", &status) != 1)
        die("bad HTTP status line");
    size_t len = content_length >= 0 ? (size_t)content_length : in.len - head;
    body->len = 0;
    buf_add(body, in.data + head, len);
    free(in.data);
    return status;
}

/* ------------------------------------------------------------------ the GTK 4 window */

typedef struct {
    GtkWidget *win, *list, *id_label, *name, *email, *phone, *credit, *active, *notes;
    GtkStringList *items;
    GtkSingleSelection *selection;
} Form;

static gboolean painted, hold_over;

static void on_after_paint(GdkFrameClock *clock, gpointer data)
{
    (void)clock; (void)data;
    painted = TRUE;
}

static void on_realize(GtkWidget *win, gpointer data)
{
    (void)data;
    g_signal_connect(gtk_widget_get_frame_clock(win), "after-paint", G_CALLBACK(on_after_paint), NULL);
}

static void pump(void)
{
    while (g_main_context_pending(NULL))
        g_main_context_iteration(NULL, FALSE);
}

static void setup_row(GtkSignalListItemFactory *f, GtkListItem *item, gpointer data)
{
    (void)f; (void)data;
    GtkWidget *label = gtk_label_new(NULL);
    gtk_label_set_xalign(GTK_LABEL(label), 0);
    gtk_list_item_set_child(item, label);
}

static void bind_row(GtkSignalListItemFactory *f, GtkListItem *item, gpointer data)
{
    (void)f; (void)data;
    gtk_label_set_text(GTK_LABEL(gtk_list_item_get_child(item)),
                       gtk_string_object_get_string(gtk_list_item_get_item(item)));
}

static GtkWidget *add_row(GtkGrid *grid, int row, const char *caption, GtkWidget *w)
{
    GtkWidget *l = gtk_label_new(caption);
    gtk_label_set_xalign(GTK_LABEL(l), 0);
    gtk_grid_attach(grid, l, 0, row, 1, 1);
    gtk_widget_set_hexpand(w, TRUE);
    gtk_grid_attach(grid, w, 1, row, 1, 1);
    return w;
}

static void create_form(Form *f, const char *const *items)
{
    f->items = gtk_string_list_new(items);
    f->selection = gtk_single_selection_new(G_LIST_MODEL(f->items));
    GtkListItemFactory *factory = gtk_signal_list_item_factory_new();
    g_signal_connect(factory, "setup", G_CALLBACK(setup_row), NULL);
    g_signal_connect(factory, "bind", G_CALLBACK(bind_row), NULL);
    f->list = gtk_list_view_new(GTK_SELECTION_MODEL(f->selection), factory);
    GtkWidget *list_scroll = gtk_scrolled_window_new();
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(list_scroll), f->list);
    gtk_widget_set_size_request(list_scroll, 320, -1);

    GtkWidget *grid = gtk_grid_new();
    gtk_grid_set_row_spacing(GTK_GRID(grid), 6);
    gtk_grid_set_column_spacing(GTK_GRID(grid), 8);
    gtk_widget_set_margin_start(grid, 8);
    gtk_widget_set_margin_end(grid, 8);
    gtk_widget_set_margin_top(grid, 8);
    gtk_widget_set_margin_bottom(grid, 8);
    f->id_label = gtk_label_new("");
    gtk_label_set_xalign(GTK_LABEL(f->id_label), 0);
    add_row(GTK_GRID(grid), 0, "Id", f->id_label);
    f->name = add_row(GTK_GRID(grid), 1, "Name", gtk_entry_new());
    f->email = add_row(GTK_GRID(grid), 2, "Email", gtk_entry_new());
    f->phone = add_row(GTK_GRID(grid), 3, "Phone", gtk_entry_new());
    f->credit = add_row(GTK_GRID(grid), 4, "Credit limit", gtk_entry_new());
    f->active = add_row(GTK_GRID(grid), 5, "", gtk_check_button_new_with_label("Active"));
    f->notes = gtk_text_view_new();
    GtkWidget *notes_scroll = gtk_scrolled_window_new();
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(notes_scroll), f->notes);
    gtk_widget_set_vexpand(notes_scroll, TRUE);
    add_row(GTK_GRID(grid), 6, "Notes", notes_scroll);
    GtkWidget *save = gtk_button_new_with_label("Save");
    gtk_widget_set_halign(save, GTK_ALIGN_END);
    gtk_grid_attach(GTK_GRID(grid), save, 1, 7, 1, 1);

    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
    gtk_box_append(GTK_BOX(box), list_scroll);
    gtk_widget_set_hexpand(grid, TRUE);
    gtk_box_append(GTK_BOX(box), grid);
    f->win = gtk_window_new();
    gtk_window_set_title(GTK_WINDOW(f->win), "Customers");
    gtk_window_set_default_size(GTK_WINDOW(f->win), 800, 600);
    gtk_window_set_child(GTK_WINDOW(f->win), box);
    g_signal_connect(f->win, "realize", G_CALLBACK(on_realize), NULL);
}

static Text item_text(Form *f, int64_t index)
{
    GtkStringObject *s = g_list_model_get_item(G_LIST_MODEL(f->items), (guint)index);
    Text t = text_dup(gtk_string_object_get_string(s));
    g_object_unref(s);
    return t;
}

/* Replaces item id-1 of the list's model with "<id> <name>" and keeps it selected. */
static void set_item_text(Form *f, int64_t id, const char *name)
{
    char *item = g_strdup_printf("%" PRId64 " %s", id, name);
    const char *const repl[] = { item, NULL };
    gtk_string_list_splice(f->items, (guint)(id - 1), 1, repl);
    gtk_single_selection_set_selected(f->selection, (guint)(id - 1));
    g_free(item);
}

static void set_entry(GtkWidget *w, const char *s) { gtk_editable_set_text(GTK_EDITABLE(w), s); }

static void set_notes(Form *f, const char *s)
{
    gtk_text_buffer_set_text(gtk_text_view_get_buffer(GTK_TEXT_VIEW(f->notes)), s, -1);
}

/* Sets one editable value (a JSON node from the edits file) into its widget. */
static void set_field(Form *f, const JParser *j, int node)
{
    const JNode *x = &j->nodes[node];
    const char *k = x->key;
    size_t kn = x->key_len;
    if (kn == 6 && memcmp(k, "active", 6) == 0) {
        gtk_check_button_set_active(GTK_CHECK_BUTTON(f->active), x->type == J_TRUE);
        return;
    }
    if (x->type != J_STR)
        die("edit value is not a string");
    Text t = text_copy(x->s, x->len);
    if (kn == 4 && memcmp(k, "name", 4) == 0)
        set_entry(f->name, t.data);
    else if (kn == 5 && memcmp(k, "email", 5) == 0)
        set_entry(f->email, t.data);
    else if (kn == 5 && memcmp(k, "phone", 5) == 0)
        set_entry(f->phone, t.data);
    else if (kn == 12 && memcmp(k, "credit_limit", 12) == 0)
        set_entry(f->credit, t.data);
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
    gtk_list_view_scroll_to(GTK_LIST_VIEW(f->list), (guint)(c->id - 1), GTK_LIST_SCROLL_SELECT, NULL);
    gtk_label_set_text(GTK_LABEL(f->id_label), id);
    set_entry(f->name, c->v.name.data);
    set_entry(f->email, c->v.email.data);
    set_entry(f->phone, c->v.phone.data);
    set_entry(f->credit, c->v.credit_limit.data);
    gtk_check_button_set_active(GTK_CHECK_BUTTON(f->active), c->v.active);
    set_notes(f, c->v.notes.data);
}

/* Reads the six values back from the widgets. */
static Values read_form(Form *f)
{
    Values v;
    v.name = text_dup(gtk_editable_get_text(GTK_EDITABLE(f->name)));
    v.email = text_dup(gtk_editable_get_text(GTK_EDITABLE(f->email)));
    v.phone = text_dup(gtk_editable_get_text(GTK_EDITABLE(f->phone)));
    v.credit_limit = text_dup(gtk_editable_get_text(GTK_EDITABLE(f->credit)));
    GtkTextBuffer *tb = gtk_text_view_get_buffer(GTK_TEXT_VIEW(f->notes));
    GtkTextIter start, end;
    gtk_text_buffer_get_bounds(tb, &start, &end);
    char *notes = gtk_text_buffer_get_text(tb, &start, &end, FALSE);
    v.notes = text_dup(notes);
    g_free(notes);
    v.active = gtk_check_button_get_active(GTK_CHECK_BUTTON(f->active));
    return v;
}

static gboolean end_hold(gpointer data)
{
    (void)data;
    hold_over = TRUE;
    return G_SOURCE_REMOVE;
}

/* For screenshots only: keep the window up for BENCH_HOLD_MS with the main loop running. */
static void hold_for_screenshot(void)
{
    const char *s = getenv("BENCH_HOLD_MS");
    long ms = s && *s ? strtol(s, NULL, 10) : 0;
    if (ms <= 0)
        return;
    g_timeout_add((guint)ms, end_hold, NULL);
    while (!hold_over)
        g_main_context_iteration(NULL, TRUE);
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
    gtk_init();

    /* 1. Load (hand-written HTTP/1.1 over GIO; GTK has no HTTP client). */
    Buf body = { 0 };
    if (raw_request(port, "GET", "/customers", NULL, &body) != 200)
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
    char **items = xrealloc(NULL, (n + 1) * sizeof(char *));
    for (size_t i = 0; i < n; i++)
        items[i] = g_strdup_printf("%" PRId64 " %s", customers[i].id, customers[i].v.name.data);
    items[n] = NULL;
    Form f;
    create_form(&f, (const char *const *)items);
    gtk_window_present(GTK_WINDOW(f.win));
    while (!painted)
        g_main_context_iteration(NULL, TRUE);

    /* 3. Customer A. */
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
    char cpath[64];
    snprintf(cpath, sizeof cpath, "/customers/%" PRId64, a);
    int a_status = raw_request(port, "PUT", cpath, &put, &body);
    free(put.data);
    set_item_text(&f, a, v.name.data);
    values_free(&v);

    /* 4. Customer B. */
    snprintf(cpath, sizeof cpath, "/customers/%" PRId64, b);
    gtk_list_view_scroll_to(GTK_LIST_VIEW(f.list), (guint)(b - 1), GTK_LIST_SCROLL_SELECT, NULL);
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
    pump();

    /* 5. Read everything back from the widgets. */
    v = read_form(&f);
    Text item_a = item_text(&f, a - 1), item_b = item_text(&f, b - 1);
    print_escaped("window", gtk_window_get_title(GTK_WINDOW(f.win)));
    printf("customers=%u\n", g_list_model_get_n_items(G_LIST_MODEL(gtk_list_view_get_model(GTK_LIST_VIEW(f.list)))));
    printf("a.id=%" PRId64 "\na.errors=%s\na.status=%d\n", a, a_errors, a_status);
    printf("b.id=%" PRId64 "\nb.status=%d\n", b, b_status);
    print_escaped("list.a", item_a.data);
    print_escaped("list.b", item_b.data);
    print_escaped("form.id", gtk_label_get_text(GTK_LABEL(f.id_label)));
    print_escaped("form.name", v.name.data);
    print_escaped("form.email", v.email.data);
    print_escaped("form.phone", v.phone.data);
    print_escaped("form.credit_limit", v.credit_limit.data);
    printf("form.active=%s\n", v.active ? "true" : "false");
    print_escaped("form.notes", v.notes.data);
    fflush(stdout);

    /* 6. Close. */
    hold_for_screenshot();
    gtk_window_destroy(GTK_WINDOW(f.win));
    pump();
    return 0;
}
