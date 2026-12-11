/*
 * Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
 *
 * C's standard library has no hash map, so this file contains a small hand-written one:
 *   - open addressing with linear probing over a power-of-two table of slots,
 *   - FNV-1a hashing of the word bytes,
 *   - the table doubles (and rehashes) when it becomes half full.
 * Keys are not copied: the whole file is read into one buffer, lower-cased in place, and each
 * slot stores a pointer + length into that buffer.
 *
 * Afterwards the occupied slots are compacted into an array and sorted with qsort() by count
 * descending, then word ascending (byte-wise memcmp, a shorter prefix sorts first).
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    const char *word;   /* NULL = empty slot */
    uint32_t len;
    uint32_t hash;
    int64_t count;
} Entry;

typedef struct {
    Entry *slots;
    size_t capacity;    /* always a power of two */
    size_t used;
} WordTable;

static void *xcalloc(size_t count, size_t size)
{
    void *p = calloc(count, size);
    if (!p) {
        fprintf(stderr, "out of memory\n");
        exit(1);
    }
    return p;
}

static uint32_t fnv1a(const char *s, size_t len)
{
    uint32_t h = 2166136261u;
    for (size_t i = 0; i < len; i++) {
        h ^= (unsigned char)s[i];
        h *= 16777619u;
    }
    return h;
}

/* Doubles the table and re-inserts every entry at its new home slot. */
static void table_grow(WordTable *t)
{
    size_t new_cap = t->capacity * 2;
    Entry *fresh = xcalloc(new_cap, sizeof *fresh);
    for (size_t i = 0; i < t->capacity; i++) {
        Entry *e = &t->slots[i];
        if (!e->word)
            continue;
        size_t j = e->hash & (new_cap - 1);
        while (fresh[j].word)
            j = (j + 1) & (new_cap - 1);
        fresh[j] = *e;
    }
    free(t->slots);
    t->slots = fresh;
    t->capacity = new_cap;
}

static void table_add(WordTable *t, const char *word, size_t len)
{
    uint32_t h = fnv1a(word, len);
    size_t mask = t->capacity - 1;
    size_t i = h & mask;
    for (;;) {
        Entry *e = &t->slots[i];
        if (!e->word) {                                      /* new word */
            e->word = word;
            e->len = (uint32_t)len;
            e->hash = h;
            e->count = 1;
            if (++t->used * 2 > t->capacity)
                table_grow(t);
            return;
        }
        if (e->hash == h && e->len == len && memcmp(e->word, word, len) == 0) {
            e->count++;
            return;
        }
        i = (i + 1) & mask;
    }
}

/* qsort comparator: count descending, then word ascending (byte-wise). */
static int compare_entries(const void *pa, const void *pb)
{
    const Entry *a = pa, *b = pb;
    if (a->count != b->count)
        return a->count < b->count ? 1 : -1;
    size_t common = a->len < b->len ? a->len : b->len;
    int c = memcmp(a->word, b->word, common);
    if (c != 0)
        return c;
    return (a->len > b->len) - (a->len < b->len);
}

/* Reads a whole file into a malloc'd buffer (binary mode, so no newline translation). */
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
        if (!buf) {
            fprintf(stderr, "out of memory\n");
            exit(1);
        }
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

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: wordfreq path\n");
        return 1;
    }
    size_t size;
    char *text = read_file(argv[1], &size);

    WordTable table = { xcalloc(1024, sizeof(Entry)), 1024, 0 };
    int64_t total = 0;

    size_t i = 0;
    while (i < size) {
        /* skip separators */
        while (i < size && !((text[i] | 0x20) >= 'a' && (text[i] | 0x20) <= 'z'))
            i++;
        size_t start = i;
        /* lower-case the word in place: setting bit 0x20 maps 'A'..'Z' to 'a'..'z' */
        while (i < size && (text[i] | 0x20) >= 'a' && (text[i] | 0x20) <= 'z') {
            text[i] |= 0x20;
            i++;
        }
        if (i > start) {
            table_add(&table, text + start, i - start);
            total++;
        }
    }

    /* compact the occupied slots to the front of the slot array, then sort them */
    size_t unique = 0;
    for (size_t s = 0; s < table.capacity; s++)
        if (table.slots[s].word)
            table.slots[unique++] = table.slots[s];
    qsort(table.slots, unique, sizeof(Entry), compare_entries);

    printf("total=%" PRId64 "\n", total);
    printf("unique=%zu\n", unique);
    for (size_t k = 0; k < unique && k < 10; k++)
        printf("%.*s %" PRId64 "\n", (int)table.slots[k].len, table.slots[k].word, table.slots[k].count);

    free(table.slots);
    free(text);
    return 0;
}
