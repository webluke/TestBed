/*
 * Task: json - parse a JSON document, aggregate it, and write a filtered, sorted subset back as JSON.
 *
 * ISO C has no JSON support, so this file contains a complete RFC 8259 parser and a small
 * serializer:
 *   - A recursive-descent parser builds an in-memory tree of JValue nodes. All nodes and decoded
 *     strings live in one bump-pointer arena, so the whole tree is freed at once. Array elements
 *     and object members are first collected on a scratch stack and then copied into the arena
 *     in one piece when the closing bracket is reached, so every container is one flat array.
 *   - Strings without escapes point straight into the input buffer (no copy); strings with
 *     escapes are decoded to UTF-8, including \uXXXX surrogate pairs.
 *   - The number grammar is checked by hand; the value is then converted with strtod.
 * Distinct tags and per-city counts use a small open-addressing hash table (C has none).
 * note_codepoints counts UTF-8 lead bytes, i.e. every byte that is not 10xxxxxx.
 * Numbers in the output are written with the shortest of %.15g / %.17g that round-trips.
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ------------------------------------------------------------------ helpers */

static void die(const char *msg)
{
    fprintf(stderr, "json: %s\n", msg);
    exit(1);
}

static void *xmalloc(size_t size)
{
    void *p = malloc(size ? size : 1);
    if (!p)
        die("out of memory");
    return p;
}

static void *xrealloc(void *p, size_t size)
{
    p = realloc(p, size);
    if (!p)
        die("out of memory");
    return p;
}

/* Bump-pointer arena: memory is handed out from big blocks and freed all at once. */
typedef struct Block {
    struct Block *next;
    size_t used, cap;
    unsigned char data[];
} Block;

static Block *arena;

static void *arena_alloc(size_t size)
{
    size = (size + 7) & ~(size_t)7;
    if (!arena || arena->cap - arena->used < size) {
        size_t cap = size > (1u << 20) ? size : (1u << 20);
        Block *b = xmalloc(sizeof(Block) + cap);
        b->next = arena;
        b->used = 0;
        b->cap = cap;
        arena = b;
    }
    void *p = arena->data + arena->used;
    arena->used += size;
    return p;
}

static void arena_free(void)
{
    while (arena) {
        Block *next = arena->next;
        free(arena);
        arena = next;
    }
}

/* ------------------------------------------------------------------ the tree */

typedef enum { J_NULL, J_FALSE, J_TRUE, J_NUMBER, J_STRING, J_ARRAY, J_OBJECT } JType;

typedef struct { const char *ptr; size_t len; } Str;     /* UTF-8, not NUL-terminated */

typedef struct JValue JValue;
typedef struct JMember JMember;

struct JValue {
    JType type;
    union {
        double num;
        Str str;
        struct { JValue *items; size_t count; } arr;
        struct { JMember *members; size_t count; } obj;
    } u;
};

struct JMember {
    Str key;
    JValue value;
};

/* Looks up a key in an object (linear search: objects here are small). */
static const JValue *get(const JValue *obj, const char *key)
{
    if (!obj || obj->type != J_OBJECT)
        return NULL;
    size_t len = strlen(key);
    for (size_t i = 0; i < obj->u.obj.count; i++) {
        const JMember *m = &obj->u.obj.members[i];
        if (m->key.len == len && memcmp(m->key.ptr, key, len) == 0)
            return &m->value;
    }
    return NULL;
}

/* ------------------------------------------------------------------ the parser */

typedef struct {
    const char *p, *end;          /* the input buffer is NUL-terminated at end */
    JValue *vstack;               /* scratch stack for array elements */
    size_t vtop, vcap;
    JMember *mstack;              /* scratch stack for object members */
    size_t mtop, mcap;
    int depth;
} Parser;

static void skip_ws(Parser *ps)
{
    while (ps->p < ps->end && (*ps->p == ' ' || *ps->p == '\t' || *ps->p == '\n' || *ps->p == '\r'))
        ps->p++;
}

static int hex4(const char *s)
{
    int v = 0;
    for (int i = 0; i < 4; i++) {
        char c = s[i];
        v <<= 4;
        if (c >= '0' && c <= '9') v |= c - '0';
        else if (c >= 'a' && c <= 'f') v |= c - 'a' + 10;
        else if (c >= 'A' && c <= 'F') v |= c - 'A' + 10;
        else die("bad \\u escape");
    }
    return v;
}

static char *put_utf8(char *o, uint32_t cp)
{
    if (cp < 0x80) {
        *o++ = (char)cp;
    } else if (cp < 0x800) {
        *o++ = (char)(0xC0 | (cp >> 6));
        *o++ = (char)(0x80 | (cp & 0x3F));
    } else if (cp < 0x10000) {
        *o++ = (char)(0xE0 | (cp >> 12));
        *o++ = (char)(0x80 | ((cp >> 6) & 0x3F));
        *o++ = (char)(0x80 | (cp & 0x3F));
    } else {
        *o++ = (char)(0xF0 | (cp >> 18));
        *o++ = (char)(0x80 | ((cp >> 12) & 0x3F));
        *o++ = (char)(0x80 | ((cp >> 6) & 0x3F));
        *o++ = (char)(0x80 | (cp & 0x3F));
    }
    return o;
}

/* Parses a string starting at the opening quote. */
static Str parse_string(Parser *ps)
{
    const char *start = ++ps->p;
    int escaped = 0;
    for (;;) {                                   /* find the closing quote */
        if (ps->p >= ps->end)
            die("unterminated string");
        unsigned char c = (unsigned char)*ps->p;
        if (c == '"')
            break;
        if (c < 0x20)
            die("control character in string");
        if (c == '\\') {
            escaped = 1;
            ps->p++;
            if (ps->p >= ps->end)
                die("unterminated string");
        }
        ps->p++;
    }
    const char *stop = ps->p++;
    if (!escaped)                                /* common case: no copy at all */
        return (Str){ start, (size_t)(stop - start) };

    /* decoded UTF-8 is never longer than the escaped source */
    char *out = arena_alloc((size_t)(stop - start)), *o = out;
    for (const char *s = start; s < stop;) {
        if (*s != '\\') {
            *o++ = *s++;
            continue;
        }
        s++;
        switch (*s++) {
        case '"': *o++ = '"'; break;
        case '\\': *o++ = '\\'; break;
        case '/': *o++ = '/'; break;
        case 'b': *o++ = '\b'; break;
        case 'f': *o++ = '\f'; break;
        case 'n': *o++ = '\n'; break;
        case 'r': *o++ = '\r'; break;
        case 't': *o++ = '\t'; break;
        case 'u': {
            if (stop - s < 4)
                die("bad \\u escape");
            uint32_t cp = (uint32_t)hex4(s);
            s += 4;
            if (cp >= 0xD800 && cp <= 0xDBFF && stop - s >= 6 && s[0] == '\\' && s[1] == 'u') {
                uint32_t lo = (uint32_t)hex4(s + 2);
                if (lo >= 0xDC00 && lo <= 0xDFFF) {          /* surrogate pair = one code point */
                    cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                    s += 6;
                }
            }
            o = put_utf8(o, cp);                  /* a lone surrogate is kept as-is (WTF-8) */
            break;
        }
        default:
            die("bad escape");
        }
    }
    return (Str){ out, (size_t)(o - out) };
}

static int is_digit(char c) { return c >= '0' && c <= '9'; }

/* Checks the RFC 8259 number grammar, then converts with strtod. */
static double parse_number(Parser *ps)
{
    const char *s = ps->p;
    if (*s == '-')
        s++;
    if (*s == '0')
        s++;
    else if (*s >= '1' && *s <= '9')
        while (is_digit(*s)) s++;
    else
        die("bad number");
    if (*s == '.') {
        s++;
        if (!is_digit(*s))
            die("bad number");
        while (is_digit(*s)) s++;
    }
    if (*s == 'e' || *s == 'E') {
        s++;
        if (*s == '+' || *s == '-')
            s++;
        if (!is_digit(*s))
            die("bad number");
        while (is_digit(*s)) s++;
    }
    double v = strtod(ps->p, NULL);
    ps->p = s;
    return v;
}

static void parse_value(Parser *ps, JValue *out);

static void parse_array(Parser *ps, JValue *out)
{
    size_t base = ps->vtop;
    ps->p++;
    skip_ws(ps);
    if (ps->p < ps->end && *ps->p == ']') {
        ps->p++;
    } else {
        for (;;) {
            JValue v;
            parse_value(ps, &v);
            if (ps->vtop == ps->vcap) {
                ps->vcap = ps->vcap ? ps->vcap * 2 : 256;
                ps->vstack = xrealloc(ps->vstack, ps->vcap * sizeof(JValue));
            }
            ps->vstack[ps->vtop++] = v;
            skip_ws(ps);
            if (ps->p < ps->end && *ps->p == ',') { ps->p++; continue; }
            if (ps->p < ps->end && *ps->p == ']') { ps->p++; break; }
            die("expected , or ] in array");
        }
    }
    size_t n = ps->vtop - base;
    out->type = J_ARRAY;
    out->u.arr.count = n;
    out->u.arr.items = arena_alloc(n * sizeof(JValue));
    memcpy(out->u.arr.items, ps->vstack + base, n * sizeof(JValue));
    ps->vtop = base;
}

static void parse_object(Parser *ps, JValue *out)
{
    size_t base = ps->mtop;
    ps->p++;
    skip_ws(ps);
    if (ps->p < ps->end && *ps->p == '}') {
        ps->p++;
    } else {
        for (;;) {
            JMember m;
            skip_ws(ps);
            if (ps->p >= ps->end || *ps->p != '"')
                die("expected a string key");
            m.key = parse_string(ps);
            skip_ws(ps);
            if (ps->p >= ps->end || *ps->p != ':')
                die("expected :");
            ps->p++;
            parse_value(ps, &m.value);
            if (ps->mtop == ps->mcap) {
                ps->mcap = ps->mcap ? ps->mcap * 2 : 256;
                ps->mstack = xrealloc(ps->mstack, ps->mcap * sizeof(JMember));
            }
            ps->mstack[ps->mtop++] = m;
            skip_ws(ps);
            if (ps->p < ps->end && *ps->p == ',') { ps->p++; continue; }
            if (ps->p < ps->end && *ps->p == '}') { ps->p++; break; }
            die("expected , or } in object");
        }
    }
    size_t n = ps->mtop - base;
    out->type = J_OBJECT;
    out->u.obj.count = n;
    out->u.obj.members = arena_alloc(n * sizeof(JMember));
    memcpy(out->u.obj.members, ps->mstack + base, n * sizeof(JMember));
    ps->mtop = base;
}

static int literal(Parser *ps, const char *word)
{
    size_t len = strlen(word);
    if ((size_t)(ps->end - ps->p) >= len && memcmp(ps->p, word, len) == 0) {
        ps->p += len;
        return 1;
    }
    return 0;
}

static void parse_value(Parser *ps, JValue *out)
{
    if (++ps->depth > 1000)
        die("nesting too deep");
    skip_ws(ps);
    if (ps->p >= ps->end)
        die("unexpected end of input");
    switch (*ps->p) {
    case '{': parse_object(ps, out); break;
    case '[': parse_array(ps, out); break;
    case '"': out->type = J_STRING; out->u.str = parse_string(ps); break;
    case 't': if (!literal(ps, "true")) die("bad literal"); out->type = J_TRUE; break;
    case 'f': if (!literal(ps, "false")) die("bad literal"); out->type = J_FALSE; break;
    case 'n': if (!literal(ps, "null")) die("bad literal"); out->type = J_NULL; break;
    default: out->type = J_NUMBER; out->u.num = parse_number(ps); break;
    }
    ps->depth--;
}

/* ------------------------------------------------------------------ string hash table */

typedef struct {
    Str key;          /* key.ptr == NULL: empty slot */
    uint32_t hash;
    int64_t count;
} Slot;

typedef struct {
    Slot *slots;
    size_t cap, used;  /* cap is a power of two */
} StrTable;

static uint32_t fnv1a(Str s)
{
    uint32_t h = 2166136261u;
    for (size_t i = 0; i < s.len; i++) {
        h ^= (unsigned char)s.ptr[i];
        h *= 16777619u;
    }
    return h;
}

static void table_init(StrTable *t)
{
    t->cap = 64;
    t->used = 0;
    t->slots = calloc(t->cap, sizeof(Slot));
    if (!t->slots)
        die("out of memory");
}

/* Adds 1 to the count of key (inserting it with count 1 if new). */
static void table_add(StrTable *t, Str key)
{
    uint32_t h = fnv1a(key);
    size_t i = h & (t->cap - 1);
    while (t->slots[i].key.ptr) {
        Slot *s = &t->slots[i];
        if (s->hash == h && s->key.len == key.len && memcmp(s->key.ptr, key.ptr, key.len) == 0) {
            s->count++;
            return;
        }
        i = (i + 1) & (t->cap - 1);
    }
    t->slots[i] = (Slot){ key, h, 1 };
    if (++t->used * 2 > t->cap) {                 /* grow at 50 % load */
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
    }
}

static int str_cmp(Str a, Str b)
{
    size_t n = a.len < b.len ? a.len : b.len;
    int c = memcmp(a.ptr, b.ptr, n);
    return c ? c : (a.len > b.len) - (a.len < b.len);
}

/* qsort comparator: count descending, then name ascending (byte order = code point order). */
static int by_count_then_name(const void *pa, const void *pb)
{
    const Slot *a = pa, *b = pb;
    if (a->count != b->count)
        return a->count < b->count ? 1 : -1;
    return str_cmp(a->key, b->key);
}

/* ------------------------------------------------------------------ output */

typedef struct {
    double id, score;
    Str name, city;
} Pick;

static int by_score_then_id(const void *pa, const void *pb)
{
    const Pick *a = pa, *b = pb;
    if (a->score != b->score)
        return a->score < b->score ? 1 : -1;
    return (a->id > b->id) - (a->id < b->id);
}

static void write_string(FILE *f, Str s)
{
    fputc('"', f);
    for (size_t i = 0; i < s.len; i++) {
        unsigned char c = (unsigned char)s.ptr[i];
        if (c == '"' || c == '\\')
            fprintf(f, "\\%c", c);
        else if (c < 0x20)
            fprintf(f, "\\u%04x", c);
        else
            fputc(c, f);                         /* raw UTF-8 is valid JSON */
    }
    fputc('"', f);
}

static void write_number(FILE *f, double v)
{
    char buf[32];
    snprintf(buf, sizeof buf, "%.15g", v);
    if (strtod(buf, NULL) != v)
        snprintf(buf, sizeof buf, "%.17g", v);
    fputs(buf, f);
}

/* Reads a whole file into a malloc'd, NUL-terminated buffer. */
static char *read_file(const char *path, size_t *size_out)
{
    FILE *f = fopen(path, "rb");
    if (!f) {
        perror(path);
        exit(1);
    }
    size_t cap = 1 << 20, size = 0;
    char *buf = xmalloc(cap);
    for (;;) {
        size += fread(buf + size, 1, cap - size - 1, f);
        if (size < cap - 1)
            break;
        cap *= 2;
        buf = xrealloc(buf, cap);
    }
    fclose(f);
    buf[size] = '\0';
    *size_out = size;
    return buf;
}

int main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr, "usage: json input.json output.json\n");
        return 1;
    }
    size_t size;
    char *text = read_file(argv[1], &size);

    Parser ps = { .p = text, .end = text + size };
    JValue doc;
    parse_value(&ps, &doc);
    skip_ws(&ps);
    if (ps.p != ps.end)
        die("trailing characters after the document");
    free(ps.vstack);
    free(ps.mstack);

    const JValue *records = get(&doc, "records");
    if (!records || records->type != J_ARRAY)
        die("no records array");
    size_t n = records->u.arr.count;

    int64_t active = 0, note_cp = 0;
    double score_sum = 0;
    StrTable tags, cities;
    table_init(&tags);
    table_init(&cities);
    Pick *picks = xmalloc(n * sizeof(Pick));
    size_t npicks = 0;

    for (size_t i = 0; i < n; i++) {
        const JValue *r = &records->u.arr.items[i];
        const JValue *score = get(r, "score"), *tagv = get(r, "tags"), *notes = get(r, "notes");
        const JValue *city = get(get(r, "address"), "city");
        if (!score || score->type != J_NUMBER || !tagv || tagv->type != J_ARRAY || !city || city->type != J_STRING)
            die("unexpected record layout");
        int is_active = get(r, "active") && get(r, "active")->type == J_TRUE;

        active += is_active;
        score_sum += score->u.num;
        for (size_t t = 0; t < tagv->u.arr.count; t++)
            if (tagv->u.arr.items[t].type == J_STRING)
                table_add(&tags, tagv->u.arr.items[t].u.str);
        if (notes && notes->type == J_STRING)
            for (size_t k = 0; k < notes->u.str.len; k++)
                note_cp += ((unsigned char)notes->u.str.ptr[k] & 0xC0) != 0x80;
        table_add(&cities, city->u.str);

        if (is_active && score->u.num >= 90) {
            const JValue *id = get(r, "id"), *name = get(r, "name");
            if (!id || id->type != J_NUMBER || !name || name->type != J_STRING)
                die("unexpected record layout");
            picks[npicks++] = (Pick){ id->u.num, score->u.num, name->u.str, city->u.str };
        }
    }

    /* the output file */
    qsort(picks, npicks, sizeof(Pick), by_score_then_id);
    FILE *out = fopen(argv[2], "wb");
    if (!out) {
        perror(argv[2]);
        return 1;
    }
    fputc('[', out);
    for (size_t i = 0; i < npicks; i++) {
        fputs(i ? ",\n{\"id\":" : "\n{\"id\":", out);
        write_number(out, picks[i].id);
        fputs(",\"name\":", out);
        write_string(out, picks[i].name);
        fputs(",\"city\":", out);
        write_string(out, picks[i].city);
        fputs(",\"score\":", out);
        write_number(out, picks[i].score);
        fputc('}', out);
    }
    fputs("\n]\n", out);
    if (fclose(out) != 0) {
        perror(argv[2]);
        return 1;
    }

    /* top 5 cities: compact the occupied slots, then sort */
    size_t ncities = 0;
    for (size_t s = 0; s < cities.cap; s++)
        if (cities.slots[s].key.ptr)
            cities.slots[ncities++] = cities.slots[s];
    qsort(cities.slots, ncities, sizeof(Slot), by_count_then_name);

    printf("records=%zu\n", n);
    printf("active=%" PRId64 "\n", active);
    printf("score_sum=%.2f\n", score_sum);
    printf("unique_tags=%zu\n", tags.used);
    printf("note_codepoints=%" PRId64 "\n", note_cp);
    for (size_t k = 0; k < ncities && k < 5; k++)
        printf("city=%.*s %" PRId64 "\n", (int)cities.slots[k].key.len, cities.slots[k].key.ptr,
               cities.slots[k].count);

    free(picks);
    free(tags.slots);
    free(cities.slots);
    arena_free();
    free(text);
    return 0;
}
