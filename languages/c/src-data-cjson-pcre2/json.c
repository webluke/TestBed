/*
 * Task: json - parse a JSON document, aggregate it, and write a filtered, sorted subset back as JSON.
 *
 * Third-party variant: cJSON 1.7.19 (MIT) parses the document into its linked tree
 * (cJSON_ParseWithLength) and prints the output array (cJSON_PrintUnformatted). cJSON decodes
 * escapes, including \uXXXX surrogate pairs, to UTF-8 and stores numbers as double.
 * C still has no hash table, so distinct tags and per-city counts use the same small
 * open-addressing table as the standard-library version. note_codepoints counts UTF-8 lead bytes.
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "cJSON.h"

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

/* ------------------------------------------------------------------ string hash table */

typedef struct {
    const char *key;  /* NULL: empty slot (keys point into the cJSON tree) */
    size_t len;
    uint32_t hash;
    int64_t count;
} Slot;

typedef struct {
    Slot *slots;
    size_t cap, used;  /* cap is a power of two */
} StrTable;

static uint32_t fnv1a(const char *s, size_t len)
{
    uint32_t h = 2166136261u;
    for (size_t i = 0; i < len; i++) {
        h ^= (unsigned char)s[i];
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
static void table_add(StrTable *t, const char *key)
{
    size_t len = strlen(key);
    uint32_t h = fnv1a(key, len);
    size_t i = h & (t->cap - 1);
    while (t->slots[i].key) {
        Slot *s = &t->slots[i];
        if (s->hash == h && s->len == len && memcmp(s->key, key, len) == 0) {
            s->count++;
            return;
        }
        i = (i + 1) & (t->cap - 1);
    }
    t->slots[i] = (Slot){ key, len, h, 1 };
    if (++t->used * 2 > t->cap) {                 /* grow at 50 % load */
        size_t cap = t->cap * 2;
        Slot *fresh = calloc(cap, sizeof(Slot));
        if (!fresh)
            die("out of memory");
        for (size_t j = 0; j < t->cap; j++) {
            if (!t->slots[j].key)
                continue;
            size_t k = t->slots[j].hash & (cap - 1);
            while (fresh[k].key)
                k = (k + 1) & (cap - 1);
            fresh[k] = t->slots[j];
        }
        free(t->slots);
        t->slots = fresh;
        t->cap = cap;
    }
}

/* qsort comparator: count descending, then name ascending (byte order = code point order). */
static int by_count_then_name(const void *pa, const void *pb)
{
    const Slot *a = pa, *b = pb;
    if (a->count != b->count)
        return a->count < b->count ? 1 : -1;
    size_t n = a->len < b->len ? a->len : b->len;
    int c = memcmp(a->key, b->key, n);
    return c ? c : (a->len > b->len) - (a->len < b->len);
}

/* ------------------------------------------------------------------ output */

typedef struct {
    double id, score;
    const char *name, *city;
} Pick;

static int by_score_then_id(const void *pa, const void *pb)
{
    const Pick *a = pa, *b = pb;
    if (a->score != b->score)
        return a->score < b->score ? 1 : -1;
    return (a->id > b->id) - (a->id < b->id);
}

/* Reads a whole file into a malloc'd buffer. */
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
        size += fread(buf + size, 1, cap - size, f);
        if (size < cap)
            break;
        cap *= 2;
        buf = realloc(buf, cap);
        if (!buf)
            die("out of memory");
    }
    fclose(f);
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
    cJSON *doc = cJSON_ParseWithLength(text, size);
    if (!doc)
        die("invalid JSON");
    free(text);

    const cJSON *records = cJSON_GetObjectItemCaseSensitive(doc, "records");
    if (!cJSON_IsArray(records))
        die("no records array");
    size_t n = (size_t)cJSON_GetArraySize(records);

    int64_t active = 0, note_cp = 0;
    double score_sum = 0;
    StrTable tags, cities;
    table_init(&tags);
    table_init(&cities);
    Pick *picks = xmalloc(n * sizeof(Pick));
    size_t npicks = 0;

    const cJSON *r;
    cJSON_ArrayForEach(r, records) {
        const cJSON *score = cJSON_GetObjectItemCaseSensitive(r, "score");
        const cJSON *tagv = cJSON_GetObjectItemCaseSensitive(r, "tags");
        const cJSON *notes = cJSON_GetObjectItemCaseSensitive(r, "notes");
        const cJSON *city = cJSON_GetObjectItemCaseSensitive(cJSON_GetObjectItemCaseSensitive(r, "address"), "city");
        if (!cJSON_IsNumber(score) || !cJSON_IsArray(tagv) || !cJSON_IsString(city))
            die("unexpected record layout");
        int is_active = cJSON_IsTrue(cJSON_GetObjectItemCaseSensitive(r, "active"));

        active += is_active;
        score_sum += score->valuedouble;
        const cJSON *t;
        cJSON_ArrayForEach(t, tagv)
            if (cJSON_IsString(t))
                table_add(&tags, t->valuestring);
        if (cJSON_IsString(notes))
            for (const unsigned char *k = (const unsigned char *)notes->valuestring; *k; k++)
                note_cp += (*k & 0xC0) != 0x80;
        table_add(&cities, city->valuestring);

        if (is_active && score->valuedouble >= 90) {
            const cJSON *id = cJSON_GetObjectItemCaseSensitive(r, "id");
            const cJSON *name = cJSON_GetObjectItemCaseSensitive(r, "name");
            if (!cJSON_IsNumber(id) || !cJSON_IsString(name))
                die("unexpected record layout");
            picks[npicks++] = (Pick){ id->valuedouble, score->valuedouble, name->valuestring, city->valuestring };
        }
    }

    /* the output file: build a cJSON array and print it */
    qsort(picks, npicks, sizeof(Pick), by_score_then_id);
    cJSON *outv = cJSON_CreateArray();
    for (size_t i = 0; i < npicks; i++) {
        cJSON *o = cJSON_CreateObject();
        cJSON_AddNumberToObject(o, "id", picks[i].id);
        cJSON_AddStringToObject(o, "name", picks[i].name);
        cJSON_AddStringToObject(o, "city", picks[i].city);
        cJSON_AddNumberToObject(o, "score", picks[i].score);
        cJSON_AddItemToArray(outv, o);
    }
    char *json = cJSON_PrintUnformatted(outv);
    if (!json)
        die("out of memory");
    FILE *out = fopen(argv[2], "wb");
    if (!out) {
        perror(argv[2]);
        return 1;
    }
    fputs(json, out);
    fputc('\n', out);
    if (fclose(out) != 0) {
        perror(argv[2]);
        return 1;
    }
    cJSON_free(json);
    cJSON_Delete(outv);

    /* top 5 cities: compact the occupied slots, then sort */
    size_t ncities = 0;
    for (size_t s = 0; s < cities.cap; s++)
        if (cities.slots[s].key)
            cities.slots[ncities++] = cities.slots[s];
    qsort(cities.slots, ncities, sizeof(Slot), by_count_then_name);

    printf("records=%zu\n", n);
    printf("active=%" PRId64 "\n", active);
    printf("score_sum=%.2f\n", score_sum);
    printf("unique_tags=%zu\n", tags.used);
    printf("note_codepoints=%" PRId64 "\n", note_cp);
    for (size_t k = 0; k < ncities && k < 5; k++)
        printf("city=%.*s %" PRId64 "\n", (int)cities.slots[k].len, cities.slots[k].key, cities.slots[k].count);

    free(picks);
    free(tags.slots);
    free(cities.slots);
    cJSON_Delete(doc);
    return 0;
}
