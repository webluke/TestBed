/*
 * Task: csv - parse an RFC 4180 file and total revenue per category and per customer.
 *
 * ISO C has no CSV reader, so this file contains one: the whole file is read into memory and a
 * small state machine walks it field by field. Unquoted fields are just (pointer, length) spans
 * into the buffer. Quoted fields may contain commas, line breaks and doubled quotes; their
 * contents are un-escaped in place (the write position never overtakes the read position), so
 * they become spans into the buffer as well and nothing is copied. Records end with CRLF or LF.
 *
 * Money is exact integer cents (int64_t). Categories and customers are counted in a small
 * open-addressing hash table (FNV-1a, linear probing, doubling at 50 % load), because C has no
 * hash map. Categories are then sorted by name with qsort (byte order via memcmp).
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { char *ptr; size_t len; } Str;

static void die(const char *msg)
{
    fprintf(stderr, "csv: %s\n", msg);
    exit(1);
}

/* ------------------------------------------------------------------ hash table */

typedef struct {
    Str key;                      /* key.ptr == NULL: empty slot */
    uint32_t hash;
    int64_t rows, quantity, revenue;
} Slot;

typedef struct {
    Slot *slots;
    size_t cap, used;             /* cap is a power of two */
} Table;

static uint32_t fnv1a(Str s)
{
    uint32_t h = 2166136261u;
    for (size_t i = 0; i < s.len; i++) {
        h ^= (unsigned char)s.ptr[i];
        h *= 16777619u;
    }
    return h;
}

static void table_init(Table *t)
{
    t->cap = 64;
    t->used = 0;
    t->slots = calloc(t->cap, sizeof(Slot));
    if (!t->slots)
        die("out of memory");
}

/* Returns the slot for key, inserting an all-zero one if it is new. */
static Slot *table_get(Table *t, Str key)
{
    uint32_t h = fnv1a(key);
    size_t i = h & (t->cap - 1);
    while (t->slots[i].key.ptr) {
        Slot *s = &t->slots[i];
        if (s->hash == h && s->key.len == key.len && memcmp(s->key.ptr, key.ptr, key.len) == 0)
            return s;
        i = (i + 1) & (t->cap - 1);
    }
    if ((t->used + 1) * 2 > t->cap) {             /* grow first, then insert */
        size_t cap = t->cap * 2;
        Slot *fresh = calloc(cap, sizeof(Slot));
        if (!fresh)
            die("out of memory");
        for (size_t j = 0; j < t->cap; j++) {
            if (!t->slots[j].key.ptr)
                continue;
            size_t k = t->slots[j].hash & (cap - 1);
            while (fresh[k].key.ptr)
                k = (k + 1) & (cap - 1);
            fresh[k] = t->slots[j];
        }
        free(t->slots);
        t->slots = fresh;
        t->cap = cap;
        i = h & (cap - 1);
        while (t->slots[i].key.ptr)
            i = (i + 1) & (cap - 1);
    }
    t->used++;
    t->slots[i] = (Slot){ .key = key, .hash = h };
    return &t->slots[i];
}

static int str_cmp(Str a, Str b)
{
    size_t n = a.len < b.len ? a.len : b.len;
    int c = memcmp(a.ptr, b.ptr, n);
    return c ? c : (a.len > b.len) - (a.len < b.len);
}

static int by_name(const void *pa, const void *pb)
{
    return str_cmp(((const Slot *)pa)->key, ((const Slot *)pb)->key);
}

/* ------------------------------------------------------------------ CSV reader */

#define MAX_FIELDS 64

typedef struct {
    char *buf;
    size_t pos, size;
} Reader;

/*
 * Reads one record into fields[]. Returns the number of fields, or 0 at the end of the file.
 * Quoted fields are un-escaped in place inside the buffer.
 */
static int read_record(Reader *r, Str *fields)
{
    char *b = r->buf;
    size_t n = r->size, p = r->pos;
    if (p >= n)
        return 0;
    int count = 0;
    for (;;) {
        Str f;
        if (p < n && b[p] == '"') {                          /* quoted field */
            size_t w = ++p;
            f.ptr = b + w;
            for (;;) {
                if (p >= n)
                    die("unterminated quoted field");
                if (b[p] == '"') {
                    if (p + 1 < n && b[p + 1] == '"') {      /* "" = one quote */
                        b[w++] = '"';
                        p += 2;
                        continue;
                    }
                    p++;
                    break;
                }
                b[w++] = b[p++];
            }
            f.len = (size_t)(b + w - f.ptr);
        } else {                                              /* plain field */
            size_t start = p;
            while (p < n && b[p] != ',' && b[p] != '\r' && b[p] != '\n')
                p++;
            f.ptr = b + start;
            f.len = p - start;
        }
        if (count == MAX_FIELDS)
            die("too many fields");
        fields[count++] = f;

        if (p < n && b[p] == ',') {
            p++;
            continue;
        }
        if (p < n && b[p] == '\r')
            p++;
        if (p < n && b[p] == '\n')
            p++;
        else if (p < n)
            die("garbage after a quoted field");
        break;
    }
    r->pos = p;
    return count;
}

/* ------------------------------------------------------------------ parsing numbers */

static int64_t parse_int(Str s)
{
    int64_t v = 0;
    if (s.len == 0)
        die("empty number");
    for (size_t i = 0; i < s.len; i++) {
        if (s.ptr[i] < '0' || s.ptr[i] > '9')
            die("bad integer");
        v = v * 10 + (s.ptr[i] - '0');
    }
    return v;
}

/* "123.45" -> 12345 cents, without going through floating point. */
static int64_t parse_cents(Str s)
{
    char *dot = memchr(s.ptr, '.', s.len);
    if (!dot || s.ptr + s.len - dot != 3)
        die("bad price");
    Str whole = { s.ptr, (size_t)(dot - s.ptr) }, frac = { dot + 1, 2 };
    return parse_int(whole) * 100 + parse_int(frac);
}

static char *read_file(const char *path, size_t *size_out)
{
    FILE *f = fopen(path, "rb");
    if (!f) {
        perror(path);
        exit(1);
    }
    size_t cap = 1 << 20, size = 0;
    char *buf = malloc(cap);
    for (;;) {
        if (!buf)
            die("out of memory");
        size += fread(buf + size, 1, cap - size, f);
        if (size < cap)
            break;
        cap *= 2;
        buf = realloc(buf, cap);
    }
    fclose(f);
    *size_out = size;
    return buf;
}

static int column(const Str *header, int count, const char *name)
{
    for (int i = 0; i < count; i++)
        if (header[i].len == strlen(name) && memcmp(header[i].ptr, name, header[i].len) == 0)
            return i;
    fprintf(stderr, "csv: no column %s\n", name);
    exit(1);
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: csv input.csv\n");
        return 1;
    }
    Reader r = { 0 };
    r.buf = read_file(argv[1], &r.size);

    Str header[MAX_FIELDS], rec[MAX_FIELDS];
    int ncols = read_record(&r, header);
    if (ncols == 0)
        die("empty file");
    int ci = column(header, ncols, "category"), qi = column(header, ncols, "quantity");
    int pi = column(header, ncols, "unit_price"), ui = column(header, ncols, "customer");
    int mi = column(header, ncols, "comment");

    Table by_cat, by_customer;
    table_init(&by_cat);
    table_init(&by_customer);
    int64_t rows = 0, multiline = 0;
    int count;
    while ((count = read_record(&r, rec)) > 0) {
        if (count != ncols)
            die("record has the wrong number of fields");
        rows++;
        Str comment = rec[mi];
        if (memchr(comment.ptr, '\n', comment.len) || memchr(comment.ptr, '\r', comment.len))
            multiline++;
        int64_t qty = parse_int(rec[qi]);
        int64_t revenue = qty * parse_cents(rec[pi]);
        Slot *cat = table_get(&by_cat, rec[ci]);
        cat->rows++;
        cat->quantity += qty;
        cat->revenue += revenue;
        table_get(&by_customer, rec[ui])->revenue += revenue;
    }

    printf("rows=%" PRId64 "\n", rows);
    printf("multiline=%" PRId64 "\n", multiline);

    size_t ncat = 0;
    for (size_t s = 0; s < by_cat.cap; s++)
        if (by_cat.slots[s].key.ptr)
            by_cat.slots[ncat++] = by_cat.slots[s];
    qsort(by_cat.slots, ncat, sizeof(Slot), by_name);
    for (size_t k = 0; k < ncat; k++) {
        const Slot *c = &by_cat.slots[k];
        printf("%.*s|%" PRId64 "|%" PRId64 "|%" PRId64 ".%02d\n", (int)c->key.len, c->key.ptr, c->rows,
               c->quantity, c->revenue / 100, (int)(c->revenue % 100));
    }

    const Slot *best = NULL;
    for (size_t s = 0; s < by_customer.cap; s++) {
        const Slot *c = &by_customer.slots[s];
        if (c->key.ptr && (!best || c->revenue > best->revenue ||
                           (c->revenue == best->revenue && str_cmp(c->key, best->key) < 0)))
            best = c;
    }
    if (best)
        printf("top_customer=%.*s|%" PRId64 ".%02d\n", (int)best->key.len, best->key.ptr, best->revenue / 100,
               (int)(best->revenue % 100));

    free(by_cat.slots);
    free(by_customer.slots);
    free(r.buf);
    return 0;
}
