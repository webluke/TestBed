/*
 * Task: invoice - a month-end invoice run with exact integer money.
 *
 * The five input files are small, unquoted comma-separated files, so each is read into memory
 * whole and split on ',' and '\n' in place (fields become (pointer, length) spans; nothing is
 * copied). ISO C has no hash map, so customers and products are looked up in a small
 * open-addressing table (FNV-1a, linear probing, power-of-two size). The four small tables are
 * loaded first; then the orders file is walked line by line. Every accepted line is priced in
 * ten-thousandths (int64_t): gross4 = qty * price4, its discount rounded half-up to 1/10000, the
 * amount rounded half-up to cents. Prices are parsed as two integers around the dot, never through
 * a float.
 *
 * Grouping: customers are sorted by id once (qsort, byte order) and numbered by rank; each
 * accepted line remembers its customer's rank. A counting sort by rank (stable, so file order is
 * kept inside each invoice) then gives the lines of invoice 1, 2, 3, ... in one array. The
 * invoices are formatted by hand into one output buffer (no printf per field) and written with a
 * single fwrite.
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { const char *ptr; size_t len; } Str;

static void die(const char *msg)
{
    fprintf(stderr, "invoice: %s\n", msg);
    exit(1);
}

static void *xmalloc(size_t n)
{
    void *p = malloc(n ? n : 1);
    if (!p)
        die("out of memory");
    return p;
}

static char *read_file(const char *path, size_t *size_out)
{
    FILE *f = fopen(path, "rb");
    if (!f)
        die("cannot open an input file");
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *buf = xmalloc((size_t)size + 1);
    if (fread(buf, 1, (size_t)size, f) != (size_t)size)
        die("read error");
    fclose(f);
    buf[size] = '\0';
    *size_out = (size_t)size;
    return buf;
}

/* ------------------------------------------------------------------ rows of a simple CSV file */

#define MAX_FIELDS 8

typedef struct {
    const char *p, *end;
} Rows;

/* Opens a file's rows, skipping the header line. */
static Rows rows_open(const char *buf, size_t size)
{
    Rows r = { buf, buf + size };
    const char *nl = memchr(r.p, '\n', (size_t)(r.end - r.p));
    r.p = nl ? nl + 1 : r.end;
    return r;
}

/* Splits the next line on ',' into f[]; returns the field count, 0 at the end of the file. */
static int rows_next(Rows *r, Str *f)
{
    if (r->p >= r->end)
        return 0;
    const char *nl = memchr(r->p, '\n', (size_t)(r->end - r->p));
    const char *line_end = nl ? nl : r->end;
    int n = 0;
    const char *start = r->p;
    for (const char *q = r->p;; q++) {
        if (q == line_end || *q == ',') {
            if (n == MAX_FIELDS)
                die("too many fields");
            f[n++] = (Str){ start, (size_t)(q - start) };
            if (q == line_end)
                break;
            start = q + 1;
        }
    }
    r->p = nl ? nl + 1 : r->end;
    return n;
}

/* A decimal integer field; -1 if it is empty or not all digits. */
static int64_t parse_int(Str s)
{
    if (s.len == 0 || s.len > 18)
        return -1;
    int64_t v = 0;
    for (size_t i = 0; i < s.len; i++) {
        if (s.ptr[i] < '0' || s.ptr[i] > '9')
            return -1;
        v = v * 10 + (s.ptr[i] - '0');
    }
    return v;
}

/* "1907.4015" -> 19074015 ten-thousandths, without floating point. */
static int64_t parse_price4(Str s)
{
    const char *dot = memchr(s.ptr, '.', s.len);
    if (!dot || s.ptr + s.len - dot != 5)
        die("bad unit price");
    int64_t whole = parse_int((Str){ s.ptr, (size_t)(dot - s.ptr) });
    int64_t frac = parse_int((Str){ dot + 1, 4 });
    if (whole < 0 || frac < 0)
        die("bad unit price");
    return whole * 10000 + frac;
}

/* ------------------------------------------------------------------ hash table: Str -> index */

typedef struct {
    Str *keys;                    /* keys[i].ptr == NULL: empty slot */
    int32_t *values;
    size_t mask;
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

/* A table for up to n keys (load factor at most 1/2, so it never has to grow). */
static void table_init(Table *t, size_t n)
{
    size_t cap = 16;
    while (cap < 2 * n)
        cap *= 2;
    t->keys = calloc(cap, sizeof(Str));
    t->values = calloc(cap, sizeof(int32_t));
    if (!t->keys || !t->values)
        die("out of memory");
    t->mask = cap - 1;
}

static size_t table_slot(const Table *t, Str key)
{
    size_t i = fnv1a(key) & t->mask;
    while (t->keys[i].ptr && !(t->keys[i].len == key.len && memcmp(t->keys[i].ptr, key.ptr, key.len) == 0))
        i = (i + 1) & t->mask;
    return i;
}

static void table_put(Table *t, Str key, int32_t value)
{
    size_t i = table_slot(t, key);
    t->keys[i] = key;
    t->values[i] = value;
}

/* The value stored for key, or -1. */
static int32_t table_get(const Table *t, Str key)
{
    size_t i = table_slot(t, key);
    return t->keys[i].ptr ? t->values[i] : -1;
}

static size_t count_lines(const char *buf, size_t size)
{
    size_t n = 0;
    for (const char *p = buf; (p = memchr(p, '\n', (size_t)(buf + size - p))) != NULL; p++)
        n++;
    return n + 1;
}

/* ------------------------------------------------------------------ data */

typedef struct {
    Str id, name, region;
    int32_t rank;                 /* position in ascending id order */
    int64_t rate_s, rate_r;       /* tax rates of the region, basis points */
} Customer;

typedef struct {
    Str sku;
    int64_t price4;
    char cls;                     /* 'S' or 'R' */
} Product;

typedef struct {
    Str order_id;
    int32_t product, rank;
    int64_t qty, bp, amount;      /* amount in cents */
} Line;

typedef struct { int64_t min_qty, bp; } Tier;

static int by_id(const void *a, const void *b)
{
    const Customer *x = *(Customer *const *)a, *y = *(Customer *const *)b;
    size_t n = x->id.len < y->id.len ? x->id.len : y->id.len;
    int c = memcmp(x->id.ptr, y->id.ptr, n);
    return c ? c : (x->id.len > y->id.len) - (x->id.len < y->id.len);
}

static int by_min_qty_desc(const void *a, const void *b)
{
    const Tier *x = a, *y = b;
    return (x->min_qty < y->min_qty) - (x->min_qty > y->min_qty);
}

/* ------------------------------------------------------------------ output formatting */

typedef struct {
    char *buf;
    size_t len, cap;
} Out;

static void out_reserve(Out *o, size_t n)
{
    if (o->len + n <= o->cap)
        return;
    while (o->len + n > o->cap)
        o->cap = o->cap ? o->cap * 2 : 1 << 16;
    o->buf = realloc(o->buf, o->cap);
    if (!o->buf)
        die("out of memory");
}

static void out_str(Out *o, Str s)
{
    out_reserve(o, s.len);
    memcpy(o->buf + o->len, s.ptr, s.len);
    o->len += s.len;
}

static void out_lit(Out *o, const char *s) { out_str(o, (Str){ s, strlen(s) }); }

static void out_char(Out *o, char c)
{
    out_reserve(o, 1);
    o->buf[o->len++] = c;
}

static void out_int(Out *o, int64_t v)
{
    char tmp[24];
    int n = 0;
    do {
        tmp[n++] = (char)('0' + v % 10);
        v /= 10;
    } while (v > 0);
    out_reserve(o, (size_t)n);
    while (n > 0)
        o->buf[o->len++] = tmp[--n];
}

/* v / scale "." v % scale with `digits` fraction digits (scale = 10^digits); v >= 0. */
static void out_fixed(Out *o, int64_t v, int64_t scale, int digits)
{
    out_int(o, v / scale);
    out_char(o, '.');
    int64_t frac = v % scale;
    out_reserve(o, (size_t)digits);
    for (int i = digits - 1; i >= 0; i--) {
        o->buf[o->len + (size_t)i] = (char)('0' + frac % 10);
        frac /= 10;
    }
    o->len += (size_t)digits;
}

static void out_cents(Out *o, int64_t c) { out_fixed(o, c, 100, 2); }

static void print_cents(const char *key, int64_t c)
{
    printf("%s=%" PRId64 ".%02d\n", key, c / 100, (int)(c % 100));
}

/* ------------------------------------------------------------------ main */

int main(int argc, char **argv)
{
    if (argc < 7) {
        fprintf(stderr, "usage: invoice customers.csv products.csv orders.csv tax.csv discounts.csv output\n");
        return 2;
    }
    size_t sizes[5];
    char *files[5];
    for (int i = 0; i < 5; i++)
        files[i] = read_file(argv[1 + i], &sizes[i]);
    Str f[MAX_FIELDS];

    /* Tax rates: region + class -> basis points (16 rows, a linear list is enough). */
    typedef struct { char region[2], cls; int64_t bp; } Rate;
    Rate rates[64];
    int n_rates = 0;
    Rows r = rows_open(files[3], sizes[3]);
    while (rows_next(&r, f) == 3) {
        if (n_rates == 64 || f[0].len != 2 || f[1].len != 1)
            die("bad tax row");
        rates[n_rates++] = (Rate){ { f[0].ptr[0], f[0].ptr[1] }, f[1].ptr[0], parse_int(f[2]) };
    }

    /* Discount tiers, sorted by min_qty descending: the first tier with min_qty <= qty applies. */
    Tier tiers[64];
    int n_tiers = 0;
    r = rows_open(files[4], sizes[4]);
    while (rows_next(&r, f) == 2) {
        if (n_tiers == 64)
            die("too many tiers");
        tiers[n_tiers++] = (Tier){ parse_int(f[0]), parse_int(f[1]) };
    }
    qsort(tiers, (size_t)n_tiers, sizeof(Tier), by_min_qty_desc);

    /* Customers, with their region's two rates looked up once. */
    size_t cap = count_lines(files[0], sizes[0]);
    Customer *customers = xmalloc(cap * sizeof(Customer));
    Table cust_index;
    table_init(&cust_index, cap);
    int32_t n_customers = 0;
    r = rows_open(files[0], sizes[0]);
    while (rows_next(&r, f) == 3) {
        Customer *c = &customers[n_customers];
        c->id = f[0];
        c->name = f[1];
        c->region = f[2];
        c->rate_s = c->rate_r = -1;
        for (int i = 0; i < n_rates; i++) {
            if (f[2].len == 2 && memcmp(rates[i].region, f[2].ptr, 2) == 0) {
                if (rates[i].cls == 'S')
                    c->rate_s = rates[i].bp;
                else
                    c->rate_r = rates[i].bp;
            }
        }
        if (c->rate_s < 0 || c->rate_r < 0)
            die("region without tax rates");
        table_put(&cust_index, c->id, n_customers);
        n_customers++;
    }
    Customer **sorted = xmalloc((size_t)n_customers * sizeof(Customer *) + 1);
    for (int32_t i = 0; i < n_customers; i++)
        sorted[i] = &customers[i];
    qsort(sorted, (size_t)n_customers, sizeof(Customer *), by_id);
    for (int32_t i = 0; i < n_customers; i++)
        sorted[i]->rank = i;

    /* Products. */
    cap = count_lines(files[1], sizes[1]);
    Product *products = xmalloc(cap * sizeof(Product));
    Table prod_index;
    table_init(&prod_index, cap);
    int32_t n_products = 0;
    r = rows_open(files[1], sizes[1]);
    while (rows_next(&r, f) == 4) {
        Product *p = &products[n_products];
        p->sku = f[0];
        p->price4 = parse_price4(f[2]);
        p->cls = f[3].len == 1 ? f[3].ptr[0] : '?';
        if (p->cls != 'S' && p->cls != 'R')
            die("bad tax class");
        table_put(&prod_index, p->sku, n_products);
        n_products++;
    }

    /* Order lines: price the accepted ones. */
    cap = count_lines(files[2], sizes[2]);
    Line *lines = xmalloc(cap * sizeof(Line));
    size_t n_lines = 0, rejected = 0;
    r = rows_open(files[2], sizes[2]);
    while (rows_next(&r, f) == 5) {
        int32_t ci = table_get(&cust_index, f[2]);
        int32_t pi = table_get(&prod_index, f[3]);
        int64_t qty = parse_int(f[4]);
        if (ci < 0 || pi < 0 || qty < 1 || qty > 999) {
            rejected++;
            continue;
        }
        int64_t bp = 0;
        for (int i = 0; i < n_tiers; i++) {
            if (qty >= tiers[i].min_qty) {
                bp = tiers[i].bp;
                break;
            }
        }
        int64_t gross4 = qty * products[pi].price4;
        int64_t discount4 = (gross4 * bp + 5000) / 10000;
        int64_t amount = (gross4 - discount4 + 50) / 100;
        lines[n_lines++] = (Line){ f[0], pi, customers[ci].rank, qty, bp, amount };
    }

    /* Counting sort by customer rank (stable: file order within each customer). */
    size_t *start = calloc((size_t)n_customers + 1, sizeof(size_t));
    if (!start)
        die("out of memory");
    for (size_t i = 0; i < n_lines; i++)
        start[lines[i].rank + 1]++;
    for (int32_t i = 0; i < n_customers; i++)
        start[i + 1] += start[i];
    Line *grouped = xmalloc(n_lines * sizeof(Line));
    size_t *fill = xmalloc(((size_t)n_customers + 1) * sizeof(size_t));
    memcpy(fill, start, ((size_t)n_customers + 1) * sizeof(size_t));
    for (size_t i = 0; i < n_lines; i++)
        grouped[fill[lines[i].rank]++] = lines[i];

    /* Invoices. */
    Out o = { 0 };
    int64_t n_invoices = 0, g_sub = 0, g_tax = 0, largest_total = -1;
    const Customer *largest = NULL;
    for (int32_t k = 0; k < n_customers; k++) {
        size_t from = start[k], to = start[k + 1];
        if (from == to)
            continue;
        const Customer *c = sorted[k];
        n_invoices++;
        out_lit(&o, "INVOICE|");
        out_int(&o, n_invoices);
        out_char(&o, '|');
        out_str(&o, c->id);
        out_char(&o, '|');
        out_str(&o, c->name);
        out_char(&o, '|');
        out_str(&o, c->region);
        out_char(&o, '\n');
        int64_t taxable_s = 0, taxable_r = 0;
        for (size_t i = from; i < to; i++) {
            const Line *l = &grouped[i];
            const Product *p = &products[l->product];
            out_lit(&o, "LINE|");
            out_str(&o, l->order_id);
            out_char(&o, '|');
            out_str(&o, p->sku);
            out_char(&o, '|');
            out_int(&o, l->qty);
            out_char(&o, '|');
            out_fixed(&o, p->price4, 10000, 4);
            out_char(&o, '|');
            out_int(&o, l->bp);
            out_char(&o, '|');
            out_cents(&o, l->amount);
            out_char(&o, '\n');
            if (p->cls == 'S')
                taxable_s += l->amount;
            else
                taxable_r += l->amount;
        }
        int64_t subtotal = taxable_s + taxable_r;
        int64_t tax_s = (taxable_s * c->rate_s + 5000) / 10000;
        int64_t tax_r = (taxable_r * c->rate_r + 5000) / 10000;
        int64_t total = subtotal + tax_s + tax_r;
        out_lit(&o, "SUBTOTAL|");
        out_cents(&o, subtotal);
        out_lit(&o, "\nTAX|S|");
        out_int(&o, c->rate_s);
        out_char(&o, '|');
        out_cents(&o, taxable_s);
        out_char(&o, '|');
        out_cents(&o, tax_s);
        out_lit(&o, "\nTAX|R|");
        out_int(&o, c->rate_r);
        out_char(&o, '|');
        out_cents(&o, taxable_r);
        out_char(&o, '|');
        out_cents(&o, tax_r);
        out_lit(&o, "\nTOTAL|");
        out_cents(&o, total);
        out_lit(&o, "\nEND\n");
        g_sub += subtotal;
        g_tax += tax_s + tax_r;
        if (total > largest_total) {            /* ascending ids: the first one wins ties */
            largest_total = total;
            largest = c;
        }
    }
    out_lit(&o, "GRAND|");
    out_int(&o, n_invoices);
    out_char(&o, '|');
    out_int(&o, (int64_t)n_lines);
    out_char(&o, '|');
    out_cents(&o, g_sub);
    out_char(&o, '|');
    out_cents(&o, g_tax);
    out_char(&o, '|');
    out_cents(&o, g_sub + g_tax);
    out_char(&o, '\n');

    FILE *out = fopen(argv[6], "wb");
    if (!out || fwrite(o.buf, 1, o.len, out) != o.len || fclose(out) != 0)
        die("cannot write the output file");

    printf("customers=%" PRId32 "\n", n_customers);
    printf("invoices=%" PRId64 "\n", n_invoices);
    printf("lines=%zu\n", n_lines);
    printf("rejected=%zu\n", rejected);
    print_cents("subtotal", g_sub);
    print_cents("tax", g_tax);
    print_cents("total", g_sub + g_tax);
    if (largest)
        printf("largest=%.*s|%" PRId64 ".%02d\n", (int)largest->id.len, largest->id.ptr,
               largest_total / 100, (int)(largest_total % 100));
    else
        printf("largest=|\n");
    return 0;
}
