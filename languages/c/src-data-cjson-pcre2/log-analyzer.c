/*
 * Task: log-analyzer - web access log analysis (combined log format + response time).
 *
 * Third-party variant: PCRE2 10.49 (BSD) matches every line against the spec's regular expression,
 * compiled once and JIT-compiled (pcre2_jit_compile; pcre2_jit_match on the hot path, the
 * interpreter if the JIT is not available). The month is then checked against the real month names.
 * Everything else is the standard-library version: the file is streamed with fread in 1 MiB
 * blocks, client IPs, URLs and hours are interned in a small open-addressing table (ISO C has no
 * hash map), each URL keeps its response times for the nearest-rank p95 (qsort).
 */
#define PCRE2_CODE_UNIT_WIDTH 8
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "pcre2.h"

static void die(const char *msg)
{
    fprintf(stderr, "log-analyzer: %s\n", msg);
    exit(1);
}

static void *xrealloc(void *p, size_t n)
{
    p = realloc(p, n ? n : 1);
    if (!p)
        die("out of memory");
    return p;
}

/* ------------------------------------------------------------------ interning hash table */

typedef struct {
    char **keys;                  /* NUL-terminated copies; NULL = empty slot */
    size_t *lens;
    int32_t *ids;
    size_t cap, used;             /* cap is a power of two */
} Intern;

static uint32_t fnv1a(const char *s, size_t n)
{
    uint32_t h = 2166136261u;
    for (size_t i = 0; i < n; i++) {
        h ^= (unsigned char)s[i];
        h *= 16777619u;
    }
    return h;
}

static void intern_init(Intern *t)
{
    t->cap = 1024;
    t->used = 0;
    t->keys = calloc(t->cap, sizeof(char *));
    t->lens = calloc(t->cap, sizeof(size_t));
    t->ids = calloc(t->cap, sizeof(int32_t));
    if (!t->keys || !t->lens || !t->ids)
        die("out of memory");
}

static size_t intern_slot(char **keys, const size_t *lens, size_t mask, const char *s, size_t n)
{
    size_t i = fnv1a(s, n) & mask;
    while (keys[i] && !(lens[i] == n && memcmp(keys[i], s, n) == 0))
        i = (i + 1) & mask;
    return i;
}

/* Returns the id of key s[0..n) (0, 1, 2, ... in order of first appearance); *is_new says if it was added. */
static int32_t intern(Intern *t, const char *s, size_t n, int *is_new)
{
    size_t i = intern_slot(t->keys, t->lens, t->cap - 1, s, n);
    *is_new = t->keys[i] == NULL;
    if (!*is_new)
        return t->ids[i];
    if ((t->used + 1) * 2 > t->cap) {             /* grow, then find the slot again */
        size_t cap = t->cap * 2;
        char **keys = calloc(cap, sizeof(char *));
        size_t *lens = calloc(cap, sizeof(size_t));
        int32_t *ids = calloc(cap, sizeof(int32_t));
        if (!keys || !lens || !ids)
            die("out of memory");
        for (size_t j = 0; j < t->cap; j++) {
            if (!t->keys[j])
                continue;
            size_t k = intern_slot(keys, lens, cap - 1, t->keys[j], t->lens[j]);
            keys[k] = t->keys[j];
            lens[k] = t->lens[j];
            ids[k] = t->ids[j];
        }
        free(t->keys);
        free(t->lens);
        free(t->ids);
        t->keys = keys;
        t->lens = lens;
        t->ids = ids;
        t->cap = cap;
        i = intern_slot(t->keys, t->lens, t->cap - 1, s, n);
    }
    char *copy = xrealloc(NULL, n + 1);
    memcpy(copy, s, n);
    copy[n] = '\0';
    t->keys[i] = copy;
    t->lens[i] = n;
    t->ids[i] = (int32_t)t->used++;
    return t->ids[i];
}

/* ------------------------------------------------------------------ the regular expression */

typedef struct {
    const char *ip, *target;      /* spans into the line */
    size_t ip_len, target_len;
    char hour[14];                /* "YYYY-MM-DDTHH" */
    int status_class;             /* 1..5 */
    int64_t bytes, us;
} Entry;

static const char PATTERN[] =
    "^(\\d{1,3}(?:\\.\\d{1,3}){3}) - (\\S+) \\[(\\d{2})/([A-Z][a-z]{2})/(\\d{4}):(\\d{2}):(\\d{2}):(\\d{2}) "
    "([+-]\\d{4})\\] \"([A-Z]+) (\\S+) (HTTP/\\d\\.\\d)\" ([1-5]\\d\\d) (\\d+|-) \"([^\"]*)\" \"([^\"]*)\" (\\d+)$";

static pcre2_code *re;
static pcre2_match_data *md;
static int use_jit;

static void compile_regex(void)
{
    int err;
    PCRE2_SIZE off;
    re = pcre2_compile((PCRE2_SPTR)PATTERN, PCRE2_ZERO_TERMINATED, 0, &err, &off, NULL);
    if (!re)
        die("bad regular expression");
    use_jit = pcre2_jit_compile(re, PCRE2_JIT_COMPLETE) == 0;
    md = pcre2_match_data_create_from_pattern(re, NULL);
    if (!md)
        die("out of memory");
}

static int64_t to_int(const char *s, const char *e)
{
    int64_t v = 0;
    for (; s < e; s++)
        v = v * 10 + (*s - '0');
    return v;
}

static const char MONTHS[] = "JanFebMarAprMayJunJulAugSepOctNovDec";

/* Matches one line (without its '\n'); returns 1 if it is well-formed. */
static int parse_line(const char *p, const char *end, Entry *e)
{
    size_t len = (size_t)(end - p);
    int rc = use_jit ? pcre2_jit_match(re, (PCRE2_SPTR)p, len, 0, 0, md, NULL)
                     : pcre2_match(re, (PCRE2_SPTR)p, len, 0, 0, md, NULL);
    if (rc < 0)
        return 0;
    const PCRE2_SIZE *ov = pcre2_get_ovector_pointer(md);
#define G(i) (p + ov[2 * (i)])
#define GLEN(i) (ov[2 * (i) + 1] - ov[2 * (i)])
    /* the month must be a real month name */
    int month = 0;
    for (int i = 0; i < 12; i++)
        if (memcmp(MONTHS + 3 * i, G(4), 3) == 0)
            month = i + 1;
    if (!month)
        return 0;
    e->ip = G(1);
    e->ip_len = GLEN(1);
    e->target = G(11);
    e->target_len = GLEN(11);
    e->status_class = *G(13) - '0';
    e->bytes = *G(14) == '-' ? 0 : to_int(G(14), G(14) + GLEN(14));
    e->us = to_int(G(17), G(17) + GLEN(17));
    memcpy(e->hour, G(5), 4);
    e->hour[4] = '-';
    e->hour[5] = (char)('0' + month / 10);
    e->hour[6] = (char)('0' + month % 10);
    e->hour[7] = '-';
    memcpy(e->hour + 8, G(3), 2);
    e->hour[10] = 'T';
    memcpy(e->hour + 11, G(6), 2);
    e->hour[13] = '\0';
#undef G
#undef GLEN
    return 1;
}

/* ------------------------------------------------------------------ per-URL data and sorting */

typedef struct {
    int64_t *times;
    size_t n, cap;
    int64_t p95;
    const char *url;
} Url;

static int cmp_i64(const void *a, const void *b)
{
    int64_t x = *(const int64_t *)a, y = *(const int64_t *)b;
    return (x > y) - (x < y);
}

static int cmp_str(const void *a, const void *b)
{
    return strcmp(*(char *const *)a, *(char *const *)b);
}

static int by_count(const void *a, const void *b)
{
    const Url *x = *(Url *const *)a, *y = *(Url *const *)b;
    if (x->n != y->n)
        return x->n < y->n ? 1 : -1;
    return strcmp(x->url, y->url);
}

static int by_p95(const void *a, const void *b)
{
    const Url *x = *(Url *const *)a, *y = *(Url *const *)b;
    if (x->p95 != y->p95)
        return x->p95 < y->p95 ? 1 : -1;
    return strcmp(x->url, y->url);
}

/* count / total as a percentage with two decimals, rounded half-up in integers. */
static void print_status(int c, int64_t count, int64_t total)
{
    int64_t h = total ? (count * 20000 + total) / (2 * total) : 0;
    printf("status %dxx %" PRId64 " %" PRId64 ".%02d\n", c, count, h / 100, (int)(h % 100));
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: log-analyzer access.log\n");
        return 2;
    }
    FILE *in = fopen(argv[1], "rb");
    if (!in)
        die("cannot open the log");

    compile_regex();
    Intern ips, urls, hours;
    intern_init(&ips);
    intern_init(&urls);
    intern_init(&hours);
    Url *url_data = NULL;
    size_t url_cap = 0;
    int64_t *hour_counts = NULL;
    size_t hour_cap = 0;
    int64_t lines = 0, malformed = 0, total_bytes = 0, status[6] = { 0 };

    size_t cap = 1 << 20, len = 0;
    char *buf = xrealloc(NULL, cap);
    int eof = 0;
    while (!eof || len > 0) {
        if (!eof) {
            if (len == cap) {                        /* one line longer than the buffer */
                cap *= 2;
                buf = xrealloc(buf, cap);
            }
            size_t n = fread(buf + len, 1, cap - len, in);
            if (n == 0) {
                if (ferror(in))
                    die("read error");
                eof = 1;
            }
            len += n;
        }
        /* Process every complete line in the buffer (at the end, also a last one without '\n'). */
        char *p = buf, *end = buf + len;
        for (;;) {
            char *nl = memchr(p, '\n', (size_t)(end - p));
            if (!nl) {
                if (!eof || p == end)
                    break;
                nl = end;                            /* last line without '\n' */
            }
            lines++;
            Entry e;
            if (!parse_line(p, nl, &e)) {
                malformed++;
            } else {
                int is_new;
                intern(&ips, e.ip, e.ip_len, &is_new);
                status[e.status_class]++;
                total_bytes += e.bytes;
                int32_t h = intern(&hours, e.hour, 13, &is_new);
                if (is_new) {
                    if ((size_t)h >= hour_cap) {
                        hour_cap = hour_cap ? hour_cap * 2 : 256;
                        hour_counts = xrealloc(hour_counts, hour_cap * sizeof(int64_t));
                    }
                    hour_counts[h] = 0;
                }
                hour_counts[h]++;
                const char *q = memchr(e.target, '?', e.target_len);
                size_t url_len = q ? (size_t)(q - e.target) : e.target_len;
                int32_t u = intern(&urls, e.target, url_len, &is_new);
                if (is_new) {
                    if ((size_t)u >= url_cap) {
                        url_cap = url_cap ? url_cap * 2 : 256;
                        url_data = xrealloc(url_data, url_cap * sizeof(Url));
                    }
                    url_data[u] = (Url){ NULL, 0, 0, 0, NULL };
                }
                Url *d = &url_data[u];
                if (d->n == d->cap) {
                    d->cap = d->cap ? d->cap * 2 : 16;
                    d->times = xrealloc(d->times, d->cap * sizeof(int64_t));
                }
                d->times[d->n++] = e.us;
            }
            p = nl < end ? nl + 1 : end;
        }
        len = (size_t)(end - p);
        memmove(buf, p, len);
        if (eof)
            break;
    }
    fclose(in);

    int64_t requests = lines - malformed;
    printf("lines=%" PRId64 "\nrequests=%" PRId64 "\nmalformed=%" PRId64 "\n", lines, requests, malformed);
    printf("unique_ips=%zu\nbytes=%" PRId64 "\n", ips.used, total_bytes);
    for (int c = 1; c <= 5; c++)
        print_status(c, status[c], requests);

    /* Hours: the keys in ascending order (fixed width, so strcmp order is time order). */
    char **hour_keys = xrealloc(NULL, hours.used * sizeof(char *));
    size_t k = 0;
    for (size_t i = 0; i < hours.cap; i++)
        if (hours.keys[i])
            hour_keys[k++] = hours.keys[i];
    qsort(hour_keys, hours.used, sizeof(char *), cmp_str);
    for (size_t i = 0; i < hours.used; i++) {
        int is_new;
        int32_t h = intern(&hours, hour_keys[i], 13, &is_new);
        printf("hour %s %" PRId64 "\n", hour_keys[i], hour_counts[h]);
    }

    /* URLs: attach names, compute p95 for those with at least 20 requests. */
    for (size_t i = 0; i < urls.cap; i++)
        if (urls.keys[i])
            url_data[urls.ids[i]].url = urls.keys[i];
    Url **order = xrealloc(NULL, urls.used * sizeof(Url *));
    for (size_t i = 0; i < urls.used; i++)
        order[i] = &url_data[i];
    qsort(order, urls.used, sizeof(Url *), by_count);
    for (size_t i = 0; i < urls.used && i < 10; i++)
        printf("top_count %zu %zu %s\n", i + 1, order[i]->n, order[i]->url);

    size_t n95 = 0;
    for (size_t i = 0; i < urls.used; i++) {
        Url *d = &url_data[i];
        if (d->n < 20)
            continue;
        qsort(d->times, d->n, sizeof(int64_t), cmp_i64);
        d->p95 = d->times[(95 * d->n + 99) / 100 - 1];   /* nearest rank: ceil(0.95 n) */
        order[n95++] = d;
    }
    qsort(order, n95, sizeof(Url *), by_p95);
    for (size_t i = 0; i < n95 && i < 10; i++)
        printf("top_p95 %zu %" PRId64 " %zu %s\n", i + 1, order[i]->p95, order[i]->n, order[i]->url);
    return 0;
}
