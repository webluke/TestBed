/*
 * Task: sensor-decode - decode a binary stream of sensor packets with CRC checks and resync.
 *
 * The file is read with fread in 65,536-byte chunks into a window buffer of one chunk plus 12
 * bytes. The scan rule of the spec runs over the window; whenever fewer than 13 bytes (the largest
 * packet) are left before the end of the window and the file is not finished, the unread tail is
 * moved to the front (memmove) and the next chunk is appended behind it. Packets that straddle a
 * chunk boundary are therefore decoded like any other, and memory stays at one chunk. The
 * "truncated" checks can only fire once the file has ended, when the window end is the stream end.
 *
 * CRC-16/CCITT-FALSE is the usual 256-entry table, built at start-up. Payload fields are
 * little-endian and assembled with shifts, so the program does not depend on the host's byte
 * order. Statistics are int64_t sums, minima and maxima; means are rounded half away from zero in
 * integers, and fixed-point values are printed by integer formatting.
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHUNK 65536
#define SYNC 0xA5
#define MAX_PACKET (3 + 8 + 2)

static const int payload_len[5] = { 0, 2, 6, 8, 2 };   /* by type 1..4 */
static uint16_t crc_table[256];

static void crc_init(void)
{
    for (int i = 0; i < 256; i++) {
        uint16_t crc = (uint16_t)(i << 8);
        for (int k = 0; k < 8; k++)
            crc = (crc & 0x8000) ? (uint16_t)((crc << 1) ^ 0x1021) : (uint16_t)(crc << 1);
        crc_table[i] = crc;
    }
}

/* CRC-16/CCITT-FALSE: polynomial 0x1021, initial value 0xFFFF, no reflection, no final XOR. */
static uint16_t crc16(const uint8_t *p, size_t n)
{
    uint16_t crc = 0xFFFF;
    for (size_t i = 0; i < n; i++)
        crc = (uint16_t)((crc << 8) ^ crc_table[(uint8_t)((crc >> 8) ^ p[i])]);
    return crc;
}

typedef struct { int64_t min, max, sum; } Field;

static int64_t le_i16(const uint8_t *p) { return (int16_t)(uint16_t)(p[0] | p[1] << 8); }
static int64_t le_u16(const uint8_t *p) { return (uint16_t)(p[0] | p[1] << 8); }
static int64_t le_i32(const uint8_t *p)
{
    return (int32_t)((uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24);
}

static void field_add(Field *f, int64_t v, int first)
{
    if (first || v < f->min)
        f->min = v;
    if (first || v > f->max)
        f->max = v;
    f->sum += v;
}

/* sum / count rounded half away from zero. */
static int64_t mean(const Field *f, int64_t count)
{
    int64_t abs = f->sum < 0 ? -f->sum : f->sum;
    int64_t q = (2 * abs + count) / (2 * count);
    return f->sum < 0 ? -q : q;
}

/* Formats v / 10^d with d decimals by integer arithmetic ("-0.05", "-0.0012407"). */
static const char *fixed(char *buf, int64_t v, int d)
{
    int64_t scale = 1;
    for (int i = 0; i < d; i++)
        scale *= 10;
    int64_t a = v < 0 ? -v : v;
    sprintf(buf, "%s%" PRId64 ".%0*" PRId64, v < 0 ? "-" : "", a / scale, d, a % scale);
    return buf;
}

/* Prints min/max/mean of a field, with d decimals (0 = plain integers). */
static void print_triple(const Field *f, int64_t count, int d)
{
    char a[32], b[32], c[32];
    if (d == 0)
        printf("%" PRId64 "/%" PRId64 "/%" PRId64, f->min, f->max, mean(f, count));
    else
        printf("%s/%s/%s", fixed(a, f->min, d), fixed(b, f->max, d), fixed(c, mean(f, count), d));
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: sensor-decode input.bin\n");
        return 2;
    }
    FILE *in = fopen(argv[1], "rb");
    if (!in) {
        fprintf(stderr, "sensor-decode: cannot open %s\n", argv[1]);
        return 1;
    }
    crc_init();

    static uint8_t buf[CHUNK + MAX_PACKET];
    size_t len = 0, pos = 0;
    int eof = 0, in_gap = 0;
    int64_t bytes = 0, packets = 0, bad_header = 0, bad_crc = 0, truncated = 0, gaps = 0, skipped = 0;
    int64_t counts[5] = { 0 };
    Field fields[5][3];
    memset(fields, 0, sizeof fields);

    for (;;) {
        /* Refill when a whole packet might not fit in what is left of the window. */
        if (!eof && len - pos < MAX_PACKET) {
            memmove(buf, buf + pos, len - pos);
            len -= pos;
            pos = 0;
            size_t n = fread(buf + len, 1, CHUNK, in);
            if (n < CHUNK) {
                if (ferror(in)) {
                    fprintf(stderr, "sensor-decode: read error\n");
                    return 1;
                }
                eof = 1;
            }
            len += n;
            bytes += (int64_t)n;
        }
        if (pos >= len)
            break;                                  /* end of file and everything scanned */

        int fail = 0;                               /* 1 = skip this byte */
        if (buf[pos] != SYNC) {
            fail = 1;
        } else {
            size_t left = len - pos;                /* = bytes left in the stream once eof is set */
            int type = left >= 3 ? buf[pos + 1] : 0;
            int l = (type >= 1 && type <= 4) ? payload_len[type] : -1;
            if (left < 3) {
                truncated++;
                fail = 1;
            } else if (l < 0 || buf[pos + 2] != l) {
                bad_header++;
                fail = 1;
            } else if (left < (size_t)(3 + l + 2)) {
                truncated++;
                fail = 1;
            } else if (crc16(buf + pos + 1, (size_t)(2 + l)) !=
                       (uint16_t)(buf[pos + 3 + l] << 8 | buf[pos + 4 + l])) {
                bad_crc++;
                fail = 1;
            } else {
                const uint8_t *p = buf + pos + 3;
                Field *f = fields[type];
                int first = counts[type]++ == 0;
                switch (type) {
                case 1: field_add(&f[0], le_i16(p), first); break;
                case 2:
                    field_add(&f[0], le_i16(p), first);
                    field_add(&f[1], le_i16(p + 2), first);
                    field_add(&f[2], le_i16(p + 4), first);
                    break;
                case 3:
                    field_add(&f[0], le_i32(p), first);
                    field_add(&f[1], le_i32(p + 4), first);
                    break;
                case 4: field_add(&f[0], le_u16(p), first); break;
                }
                packets++;
                in_gap = 0;
                pos += (size_t)(3 + l + 2);
            }
        }
        if (fail) {
            if (!in_gap) {
                gaps++;
                in_gap = 1;
            }
            skipped++;
            pos++;
        }
    }
    fclose(in);

    char a[32], b[32], c[32];
    printf("bytes=%" PRId64 "\npackets=%" PRId64 "\n", bytes, packets);
    if (counts[1])
        printf("temperature count=%" PRId64 " min=%s max=%s mean=%s\n", counts[1],
               fixed(a, fields[1][0].min, 2), fixed(b, fields[1][0].max, 2), fixed(c, mean(&fields[1][0], counts[1]), 2));
    else
        printf("temperature count=0\n");
    if (counts[2]) {
        printf("accel count=%" PRId64 " x=", counts[2]);
        print_triple(&fields[2][0], counts[2], 0);
        printf(" y=");
        print_triple(&fields[2][1], counts[2], 0);
        printf(" z=");
        print_triple(&fields[2][2], counts[2], 0);
        printf("\n");
    } else {
        printf("accel count=0\n");
    }
    if (counts[3]) {
        printf("gps count=%" PRId64 " lat=", counts[3]);
        print_triple(&fields[3][0], counts[3], 7);
        printf(" lon=");
        print_triple(&fields[3][1], counts[3], 7);
        printf("\n");
    } else {
        printf("gps count=0\n");
    }
    if (counts[4])
        printf("battery count=%" PRId64 " min=%" PRId64 " max=%" PRId64 " mean=%" PRId64 "\n", counts[4],
               fields[4][0].min, fields[4][0].max, mean(&fields[4][0], counts[4]));
    else
        printf("battery count=0\n");
    printf("bad_header=%" PRId64 "\nbad_crc=%" PRId64 "\ntruncated=%" PRId64 "\ngaps=%" PRId64 "\nskipped_bytes=%" PRId64 "\n",
           bad_header, bad_crc, truncated, gaps, skipped);
    return 0;
}
