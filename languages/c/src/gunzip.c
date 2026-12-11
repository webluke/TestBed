/*
 * Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
 *
 * ISO C has no compression library (zlib is a separate, third-party library), so this file
 * contains a complete inflate (RFC 1951) and the gzip framing (RFC 1952):
 *   - The input file is read into memory and decompressed into one growing output buffer.
 *   - Bits are read LSB-first through a 64-bit bit buffer that is refilled a byte at a time.
 *   - Huffman codes are canonical. Each table has a 2^9-entry lookup table indexed by the next
 *     9 input bits (bit-reversed codes), which decodes every code of up to 9 bits in one step;
 *     the rare longer codes fall back to the classic code-length-by-code-length walk (as in
 *     zlib's "puff" reference decoder).
 *   - Stored, fixed-Huffman and dynamic-Huffman blocks are all supported.
 * The trailer CRC-32 is computed with the same hand-written table-driven CRC as the fileio task,
 * and the trailer size is compared mod 2^32. A mismatch is an error (exit 1).
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAXBITS 15                /* longest Huffman code in deflate */
#define FASTBITS 9                /* codes up to this length decode with one table lookup */

static void die(const char *msg)
{
    fprintf(stderr, "gunzip: %s\n", msg);
    exit(1);
}

/* ------------------------------------------------------------------ bit input and output */

typedef struct {
    const uint8_t *in;
    size_t in_pos, in_size;
    uint64_t bitbuf;              /* next bits, LSB first */
    int bitcnt;
    uint8_t *out;
    size_t out_len, out_cap;
} State;

/* Makes sure at least `need` bits are buffered (need <= 56). */
static inline void need_bits(State *s, int need)
{
    while (s->bitcnt < need) {
        if (s->in_pos >= s->in_size)
            die("unexpected end of compressed data");
        s->bitbuf |= (uint64_t)s->in[s->in_pos++] << s->bitcnt;
        s->bitcnt += 8;
    }
}

static inline unsigned get_bits(State *s, int n)
{
    need_bits(s, n);
    unsigned v = (unsigned)(s->bitbuf & ((1u << n) - 1));
    s->bitbuf >>= n;
    s->bitcnt -= n;
    return v;
}

static void reserve(State *s, size_t extra)
{
    if (s->out_len + extra <= s->out_cap)
        return;
    while (s->out_len + extra > s->out_cap)
        s->out_cap *= 2;
    s->out = realloc(s->out, s->out_cap);
    if (!s->out)
        die("out of memory");
}

/* ------------------------------------------------------------------ Huffman tables */

typedef struct {
    uint16_t count[MAXBITS + 1];  /* number of codes of each length */
    uint16_t symbol[320];         /* symbols ordered by code (canonical order) */
    uint16_t fast[1 << FASTBITS]; /* next FASTBITS bits -> (length << 9) | symbol, 0 = slow path */
} Huffman;

/* Builds the decoding tables from a list of code lengths (0 = symbol unused). */
static void build(Huffman *h, const uint8_t *lengths, int n)
{
    uint16_t offs[MAXBITS + 2];
    memset(h->count, 0, sizeof h->count);
    for (int i = 0; i < n; i++)
        h->count[lengths[i]]++;
    h->count[0] = 0;
    offs[1] = 0;
    for (int len = 1; len <= MAXBITS; len++)
        offs[len + 1] = (uint16_t)(offs[len] + h->count[len]);
    for (int i = 0; i < n; i++)
        if (lengths[i])
            h->symbol[offs[lengths[i]]++] = (uint16_t)i;

    /* fill the fast table: walk the canonical codes in order */
    memset(h->fast, 0, sizeof h->fast);
    unsigned code = 0;
    int index = 0;
    for (int len = 1; len <= FASTBITS; len++) {
        for (int k = 0; k < h->count[len]; k++, code++, index++) {
            unsigned rev = 0;                     /* deflate sends codes MSB first: reverse */
            for (int b = 0; b < len; b++)
                rev |= ((code >> b) & 1u) << (len - 1 - b);
            for (unsigned fill = rev; fill < (1u << FASTBITS); fill += 1u << len)
                h->fast[fill] = (uint16_t)((len << 9) | h->symbol[index]);
        }
        code <<= 1;
    }
}

static int decode(State *s, const Huffman *h)
{
    if (s->bitcnt < MAXBITS) {                   /* top up, tolerating the end of input */
        while (s->bitcnt <= 56 && s->in_pos < s->in_size) {
            s->bitbuf |= (uint64_t)s->in[s->in_pos++] << s->bitcnt;
            s->bitcnt += 8;
        }
    }
    unsigned entry = h->fast[s->bitbuf & ((1u << FASTBITS) - 1)];
    if (entry) {
        int len = (int)(entry >> 9);
        if (len > s->bitcnt)
            die("unexpected end of compressed data");
        s->bitbuf >>= len;
        s->bitcnt -= len;
        return (int)(entry & 0x1FF);
    }
    /* slow path: compare the code against each length's range of canonical codes */
    int code = 0, first = 0, index = 0;
    for (int len = 1; len <= MAXBITS; len++) {
        if (len > s->bitcnt)
            die("unexpected end of compressed data");
        code |= (int)((s->bitbuf >> (len - 1)) & 1);
        int count = h->count[len];
        if (code - first < count) {
            s->bitbuf >>= len;
            s->bitcnt -= len;
            return h->symbol[index + code - first];
        }
        index += count;
        first = (first + count) << 1;
        code <<= 1;
    }
    die("invalid Huffman code");
    return -1;
}

/* ------------------------------------------------------------------ inflate */

static const uint16_t len_base[29] = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
                                       35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 };
static const uint8_t len_extra[29] = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
                                       3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 };
static const uint16_t dist_base[30] = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
                                        257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145,
                                        8193, 12289, 16385, 24577 };
static const uint8_t dist_extra[30] = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
                                        7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 };

/* Decodes literal/length + distance symbols until the end-of-block symbol. */
static void inflate_codes(State *s, const Huffman *lit, const Huffman *dist)
{
    for (;;) {
        int sym = decode(s, lit);
        if (sym < 256) {
            reserve(s, 1);
            s->out[s->out_len++] = (uint8_t)sym;
        } else if (sym == 256) {
            return;
        } else {
            sym -= 257;
            if (sym >= 29)
                die("bad length symbol");
            size_t len = len_base[sym] + get_bits(s, len_extra[sym]);
            int dsym = decode(s, dist);
            if (dsym >= 30)
                die("bad distance symbol");
            size_t d = dist_base[dsym] + get_bits(s, dist_extra[dsym]);
            if (d > s->out_len)
                die("distance too far back");
            reserve(s, len);
            uint8_t *o = s->out + s->out_len;
            const uint8_t *from = o - d;
            if (d >= len) {
                memcpy(o, from, len);
            } else {
                for (size_t i = 0; i < len; i++)  /* overlapping copy repeats the pattern */
                    o[i] = from[i];
            }
            s->out_len += len;
        }
    }
}

static void inflate_stored(State *s)
{
    /* drop to a byte boundary, then hand the whole bytes in the bit buffer back to the input */
    s->bitbuf >>= s->bitcnt & 7;
    s->bitcnt -= s->bitcnt & 7;
    s->in_pos -= (size_t)(s->bitcnt / 8);
    s->bitbuf = 0;
    s->bitcnt = 0;
    if (s->in_size - s->in_pos < 4)
        die("truncated stored block");
    const uint8_t *p = s->in + s->in_pos;
    unsigned len = p[0] | (p[1] << 8), nlen = p[2] | (p[3] << 8);
    if (len != (~nlen & 0xFFFFu))
        die("stored block length check failed");
    s->in_pos += 4;
    if (s->in_size - s->in_pos < len)
        die("truncated stored block");
    reserve(s, len);
    memcpy(s->out + s->out_len, s->in + s->in_pos, len);
    s->out_len += len;
    s->in_pos += len;
}

static void inflate_dynamic(State *s)
{
    static const uint8_t order[19] = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };
    uint8_t lengths[320];
    int nlen = (int)get_bits(s, 5) + 257, ndist = (int)get_bits(s, 5) + 1, ncode = (int)get_bits(s, 4) + 4;
    if (nlen > 286 || ndist > 30)
        die("bad dynamic block counts");

    memset(lengths, 0, 19);
    for (int i = 0; i < ncode; i++)
        lengths[order[i]] = (uint8_t)get_bits(s, 3);
    Huffman lencode, lit, dist;
    build(&lencode, lengths, 19);

    for (int i = 0; i < nlen + ndist;) {
        int sym = decode(s, &lencode);
        if (sym < 16) {
            lengths[i++] = (uint8_t)sym;
            continue;
        }
        int repeat, value = 0;
        if (sym == 16) {
            if (i == 0)
                die("repeat with no previous length");
            value = lengths[i - 1];
            repeat = 3 + (int)get_bits(s, 2);
        } else if (sym == 17) {
            repeat = 3 + (int)get_bits(s, 3);
        } else {
            repeat = 11 + (int)get_bits(s, 7);
        }
        if (i + repeat > nlen + ndist)
            die("too many code lengths");
        while (repeat--)
            lengths[i++] = (uint8_t)value;
    }
    if (lengths[256] == 0)
        die("no end-of-block code");
    build(&lit, lengths, nlen);
    build(&dist, lengths + nlen, ndist);
    inflate_codes(s, &lit, &dist);
}

static void inflate_fixed(State *s)
{
    static Huffman lit, dist;
    static int ready = 0;
    if (!ready) {
        uint8_t lengths[320];
        int i = 0;
        for (; i < 144; i++) lengths[i] = 8;
        for (; i < 256; i++) lengths[i] = 9;
        for (; i < 280; i++) lengths[i] = 7;
        for (; i < 288; i++) lengths[i] = 8;
        build(&lit, lengths, 288);
        for (i = 0; i < 30; i++) lengths[i] = 5;
        build(&dist, lengths, 30);
        ready = 1;
    }
    inflate_codes(s, &lit, &dist);
}

static void inflate(State *s)
{
    int last;
    do {
        last = (int)get_bits(s, 1);
        switch (get_bits(s, 2)) {
        case 0: inflate_stored(s); break;
        case 1: inflate_fixed(s); break;
        case 2: inflate_dynamic(s); break;
        default: die("invalid block type");
        }
    } while (!last);
    /* return unused whole bytes so in_pos points just past the deflate stream */
    s->in_pos -= (size_t)(s->bitcnt / 8);
    s->bitbuf = 0;
    s->bitcnt = 0;
}

/* ------------------------------------------------------------------ CRC-32 (as in fileio) */

static uint32_t crc_table[256];

static void make_crc_table(void)
{
    for (uint32_t n = 0; n < 256; n++) {
        uint32_t c = n;
        for (int k = 0; k < 8; k++)
            c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
        crc_table[n] = c;
    }
}

static uint8_t *read_file(const char *path, size_t *size_out)
{
    FILE *f = fopen(path, "rb");
    if (!f) {
        perror(path);
        exit(1);
    }
    size_t cap = 1 << 20, size = 0;
    uint8_t *buf = malloc(cap);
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

static uint32_t le32(const uint8_t *p)
{
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

enum { FTEXT = 1, FHCRC = 2, FEXTRA = 4, FNAME = 8, FCOMMENT = 16 };

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: gunzip file.gz\n");
        return 1;
    }
    size_t size;
    uint8_t *data = read_file(argv[1], &size);
    if (size < 18 || data[0] != 0x1f || data[1] != 0x8b || data[2] != 8)
        die("not a gzip/deflate file");

    /* gzip header */
    int flags = data[3];
    size_t pos = 10;
    if (flags & FEXTRA) {
        if (pos + 2 > size)
            die("truncated header");
        pos += 2 + (size_t)(data[pos] | (data[pos + 1] << 8));
    }
    const char *name = "";
    if (flags & FNAME) {
        const uint8_t *end = memchr(data + pos, 0, size - pos);
        if (!end)
            die("truncated header");
        name = (const char *)data + pos;
        pos = (size_t)(end - data) + 1;
    }
    if (flags & FCOMMENT) {
        const uint8_t *end = memchr(data + pos, 0, size - pos);
        if (!end)
            die("truncated header");
        pos = (size_t)(end - data) + 1;
    }
    if (flags & FHCRC)
        pos += 2;
    if (pos > size)
        die("truncated header");

    State s = { .in = data, .in_pos = pos, .in_size = size };
    s.out_cap = size * 2 + 1024;
    s.out = malloc(s.out_cap);
    if (!s.out)
        die("out of memory");
    inflate(&s);

    if (s.in_size - s.in_pos < 8)
        die("missing gzip trailer");
    uint32_t want_crc = le32(data + s.in_pos), want_size = le32(data + s.in_pos + 4);

    make_crc_table();
    uint32_t crc = 0xFFFFFFFFu;
    uint64_t lines = 0;
    for (size_t i = 0; i < s.out_len; i++) {
        uint8_t b = s.out[i];
        crc = crc_table[(crc ^ b) & 0xFF] ^ (crc >> 8);
        lines += b == '\n';
    }
    crc ^= 0xFFFFFFFFu;
    if (crc != want_crc || (uint32_t)s.out_len != want_size)
        die("gzip trailer mismatch");

    /* the header name is ISO 8859-1; print it as UTF-8 */
    fputs("name=", stdout);
    for (const unsigned char *c = (const unsigned char *)name; *c; c++) {
        if (*c < 0x80) {
            putchar(*c);
        } else {
            putchar(0xC0 | (*c >> 6));
            putchar(0x80 | (*c & 0x3F));
        }
    }
    printf("\nbytes=%zu\n", s.out_len);
    printf("lines=%" PRIu64 "\n", lines);
    printf("crc32=%08" PRIx32 "\n", want_crc);

    free(s.out);
    free(data);
    return 0;
}
