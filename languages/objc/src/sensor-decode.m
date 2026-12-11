// Task: sensor-decode - decode a binary stream of sensor packets with CRC checks and resync.
//
// Approach: Foundation's NSFileHandle reads the file in 65,536-byte chunks (each read inside its
// own @autoreleasepool, so the NSData is freed right away) into a C window buffer. The spec's scan
// rule runs over the window in plain C; whenever fewer than 13 bytes (the largest packet) are left
// in it and the file is not finished, the unread tail is moved to the front and the next chunk
// appended, so a packet that straddles a chunk boundary is decoded normally and memory stays at
// one chunk plus 12 bytes. "Bytes left" (truncated) is only decided once the file has ended.
// CRC-16/CCITT-FALSE is hand-written with a 256-entry table built at start-up (Foundation has no
// CRC API). Statistics are 64-bit sums, minimums and maximums; means are rounded half away from
// zero in integers. Output is built with printf-style formatting into stdout.

#import <Foundation/Foundation.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { CHUNK = 65536, SYNC = 0xA5, MAX_PACKET = 3 + 8 + 2 };
static const int payloadLen[5] = { 0, 2, 6, 8, 2 };       // by type 1..4
static uint16_t crcTable[256];

/// Minimum, maximum and sum of one payload field.
typedef struct { long long min, max, sum; } Field;

static void addValue(Field *f, long long v)
{
    if (v < f->min) f->min = v;
    if (v > f->max) f->max = v;
    f->sum += v;
}

/// sum / count rounded half away from zero.
static long long mean(const Field *f, long long count)
{
    long long a = f->sum < 0 ? -f->sum : f->sum;
    long long q = (2 * a + count) / (2 * count);
    return f->sum < 0 ? -q : q;
}

/// v / 10^d with d decimals, by integer formatting: -5 (d = 2) -> "-0.05".
static const char *fixed(char *buf, long long v, int d)
{
    long long scale = 1;
    for (int i = 0; i < d; i++) scale *= 10;
    long long a = v < 0 ? -v : v;
    snprintf(buf, 48, "%s%lld.%0*lld", v < 0 ? "-" : "", a / scale, d, a % scale);
    return buf;
}

static int16_t i16(const uint8_t *p) { return (int16_t)(uint16_t)(p[0] | p[1] << 8); }
static int32_t i32(const uint8_t *p) { return (int32_t)((uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24); }

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        NSFileHandle *file = argc >= 2 ? [NSFileHandle fileHandleForReadingAtPath:[NSString stringWithUTF8String:argv[1]]] : nil;
        if (file == nil) {
            fprintf(stderr, "usage: sensor-decode input-path\n");
            return 1;
        }
        for (int i = 0; i < 256; i++) {
            uint16_t crc = (uint16_t)(i << 8);
            for (int b = 0; b < 8; b++) crc = (crc & 0x8000) ? (uint16_t)((crc << 1) ^ 0x1021) : (uint16_t)(crc << 1);
            crcTable[i] = crc;
        }

        Field fields[5][3];
        for (int t = 0; t < 5; t++)
            for (int k = 0; k < 3; k++) fields[t][k] = (Field){ LLONG_MAX, LLONG_MIN, 0 };
        long long counts[5] = { 0 }, packets = 0, totalBytes = 0;
        long long badHeader = 0, badCRC = 0, truncated = 0, gaps = 0, skipped = 0;
        int inGap = 0;

        uint8_t *buf = malloc(CHUNK + MAX_PACKET);
        size_t count = 0, pos = 0;
        int eof = 0;
#define SKIP_ONE() do { if (!inGap) { gaps++; inGap = 1; } skipped++; pos++; } while (0)

        for (;;) {
            // Refill when a whole packet might not fit in what is left of the window.
            if (!eof && count - pos < MAX_PACKET) {
                memmove(buf, buf + pos, count - pos);
                count -= pos;
                pos = 0;
                size_t got = 0;
                while (got < CHUNK) {                    // a short read is not the end of the file
                    @autoreleasepool {
                        NSData *chunk = [file readDataOfLength:CHUNK - got];
                        if ([chunk length] == 0) { eof = 1; } else {
                            memcpy(buf + count + got, [chunk bytes], [chunk length]);
                            got += [chunk length];
                        }
                    }
                    if (eof) break;
                }
                count += got;
                totalBytes += (long long)got;
            }
            // Scan until the window needs a refill (or, at the end of the file, until it is empty).
            size_t limit = eof ? count : count - MAX_PACKET + 1;
            if (pos >= count) break;
            while (pos < limit) {
                if (buf[pos] != SYNC) { SKIP_ONE(); continue; }
                size_t left = count - pos;               // = bytes left in the stream once eof is set
                if (left < 3) { truncated++; SKIP_ONE(); continue; }
                int type = buf[pos + 1], len = buf[pos + 2];
                if (type < 1 || type > 4 || len != payloadLen[type]) { badHeader++; SKIP_ONE(); continue; }
                if (left < (size_t)(3 + len + 2)) { truncated++; SKIP_ONE(); continue; }
                uint16_t crc = 0xFFFF;
                for (size_t i = pos + 1; i < pos + 3 + (size_t)len; i++) crc = (uint16_t)((crc << 8) ^ crcTable[(crc >> 8) ^ buf[i]]);
                if (crc != (uint16_t)(buf[pos + 3 + len] << 8 | buf[pos + 4 + len])) { badCRC++; SKIP_ONE(); continue; }

                const uint8_t *p = buf + pos + 3;
                counts[type]++;
                packets++;
                switch (type) {
                case 1: addValue(&fields[1][0], i16(p)); break;
                case 2: addValue(&fields[2][0], i16(p)); addValue(&fields[2][1], i16(p + 2)); addValue(&fields[2][2], i16(p + 4)); break;
                case 3: addValue(&fields[3][0], i32(p)); addValue(&fields[3][1], i32(p + 4)); break;
                default: addValue(&fields[4][0], (uint16_t)(p[0] | p[1] << 8)); break;
                }
                inGap = 0;
                pos += 3 + (size_t)len + 2;
            }
            if (eof && pos >= count) break;
        }
        free(buf);

        static const char *names[5] = { "", "temperature", "accel", "gps", "battery" };
        char a[48], b[48], c[48];
        printf("bytes=%lld\npackets=%lld\n", totalBytes, packets);
        for (int t = 1; t <= 4; t++) {
            long long n = counts[t];
            Field *f = fields[t];
            printf("%s count=%lld", names[t], n);
            if (n > 0) {
                switch (t) {
                case 1:
                    printf(" min=%s max=%s mean=%s", fixed(a, f[0].min, 2), fixed(b, f[0].max, 2), fixed(c, mean(&f[0], n), 2));
                    break;
                case 2:
                    printf(" x=%lld/%lld/%lld y=%lld/%lld/%lld z=%lld/%lld/%lld", f[0].min, f[0].max, mean(&f[0], n),
                           f[1].min, f[1].max, mean(&f[1], n), f[2].min, f[2].max, mean(&f[2], n));
                    break;
                case 3:
                    printf(" lat=%s/%s/%s", fixed(a, f[0].min, 7), fixed(b, f[0].max, 7), fixed(c, mean(&f[0], n), 7));
                    printf(" lon=%s/%s/%s", fixed(a, f[1].min, 7), fixed(b, f[1].max, 7), fixed(c, mean(&f[1], n), 7));
                    break;
                default:
                    printf(" min=%lld max=%lld mean=%lld", f[0].min, f[0].max, mean(&f[0], n));
                    break;
                }
            }
            printf("\n");
        }
        printf("bad_header=%lld\nbad_crc=%lld\ntruncated=%lld\ngaps=%lld\nskipped_bytes=%lld\n", badHeader, badCRC, truncated, gaps, skipped);
    }
    return 0;
}
