// Task: gunzip - decompress a single-member gzip file, verify the CRC-32/size trailer and report
// the original name, the size, the number of LF bytes and the CRC.
//
// Approach: Foundation has no gzip or deflate API. Apple's Foundation only gained
// -[NSData decompressedDataUsingAlgorithm:error:] (raw deflate, no gzip header) in macOS 10.15, and
// GNUstep Base has nothing; the usual alternative is linking the system libz, which is an OS
// library rather than part of Objective-C or Foundation. So this file contains a hand-written
// inflate (RFC 1951) in plain C, the same on macOS and Linux:
//   * a bit reader that keeps up to 64 bits in a uint64_t and refills a byte at a time;
//   * canonical Huffman codes decoded through a single lookup table indexed by the next
//     `bits` input bits (entry = symbol << 4 | code length), rebuilt for every dynamic block;
//   * stored, fixed-Huffman and dynamic-Huffman blocks, with length/distance back-references
//     copied byte by byte (they may overlap the bytes being written).
// The gzip header (RFC 1952) is parsed by hand, including the optional FEXTRA, FNAME, FCOMMENT and
// FHCRC fields. The trailer is checked against a table-driven CRC-32 of the output (the same
// algorithm as the fileio task) and the output size mod 2^32.
//
// Objective-C notes: the input is an NSData, the output an NSMutableData whose length is set from
// the ISIZE trailer field up front (and doubled if the data turns out longer); the loops are C over
// -bytes / -mutableBytes, as idiomatic Objective-C does for raw buffers.

#import <Foundation/Foundation.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef __has_feature
#define __has_feature(x) 0
#endif

typedef struct {
    uint16_t table[1 << 15];          // index: next `bits` input bits (LSB first)
    int bits;
} Huffman;

typedef struct {
    const uint8_t *in;
    size_t inLength, pos;
    uint64_t bitBuffer;
    int bitCount;
    __unsafe_unretained NSMutableData *output;   // kept alive by main's `output` variable
    uint8_t *out;
    size_t outLength, outCapacity;
    const char *error;
} Inflater;

static const int lengthBase[29] = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
                                    35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 };
static const int lengthExtra[29] = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
                                     3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 };
static const int distanceBase[30] = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385,
                                      513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 };
static const int distanceExtra[30] = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7,
                                       8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 };
static const int codeLengthOrder[19] = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };

/// Builds the lookup table for a canonical Huffman code given each symbol's code length.
static BOOL buildHuffman(Huffman *h, const uint8_t *lengths, int count)
{
    int countPerLength[16] = { 0 }, nextCode[16] = { 0 }, maxLength = 0;
    for (int s = 0; s < count; s++) {
        countPerLength[lengths[s]]++;
        if (lengths[s] > maxLength) maxLength = lengths[s];
    }
    countPerLength[0] = 0;
    for (int len = 1, code = 0; len < 16; len++) {
        code = (code + countPerLength[len - 1]) << 1;
        nextCode[len] = code;
    }
    h->bits = maxLength > 0 ? maxLength : 1;
    int size = 1 << h->bits;
    memset(h->table, 0, sizeof(uint16_t) * size);
    for (int s = 0; s < count; s++) {
        int len = lengths[s];
        if (len == 0) continue;
        int code = nextCode[len]++;
        if (code >= (1 << len)) return NO;                      // over-subscribed
        int reversed = 0;                                        // deflate sends codes MSB first
        for (int b = 0; b < len; b++)
            if (code & (1 << b)) reversed |= 1 << (len - 1 - b);
        for (int i = reversed; i < size; i += 1 << len) h->table[i] = (uint16_t)(s << 4 | len);
    }
    return YES;
}

/// Ensures at least n (<= 56) bits are buffered; past the end of the input, zero bits are supplied.
static inline void need(Inflater *z, int n)
{
    while (z->bitCount < n) {
        if (z->pos < z->inLength) z->bitBuffer |= (uint64_t)z->in[z->pos] << z->bitCount;
        z->pos++;
        z->bitCount += 8;
    }
}

static inline int bits(Inflater *z, int n)
{
    need(z, n);
    int value = (int)(z->bitBuffer & ((1ull << n) - 1));
    z->bitBuffer >>= n;
    z->bitCount -= n;
    return value;
}

static inline int decode(Inflater *z, const Huffman *h)
{
    need(z, h->bits);
    int entry = h->table[z->bitBuffer & ((1ull << h->bits) - 1)];
    int len = entry & 15;
    if (len == 0) {
        z->error = "invalid Huffman code";
        return -1;
    }
    z->bitBuffer >>= len;
    z->bitCount -= len;
    return entry >> 4;
}

/// Drops the bits up to the next byte boundary and gives the whole buffered bytes back to the input.
static void alignToByte(Inflater *z)
{
    z->bitCount -= z->bitCount % 8;
    z->pos -= z->bitCount / 8;
    z->bitBuffer = 0;
    z->bitCount = 0;
}

static inline void ensureRoom(Inflater *z, size_t extra)
{
    if (z->outLength + extra <= z->outCapacity) return;
    while (z->outLength + extra > z->outCapacity) z->outCapacity = z->outCapacity * 2 + 65536;
    [z->output setLength:z->outCapacity];
    z->out = [z->output mutableBytes];
}

static BOOL storedBlock(Inflater *z)
{
    alignToByte(z);
    if (z->pos + 4 > z->inLength) return (z->error = "truncated stored block"), NO;
    const uint8_t *p = z->in + z->pos;
    unsigned length = p[0] | p[1] << 8, complement = p[2] | p[3] << 8;
    if (length != (~complement & 0xFFFF)) return (z->error = "stored block length mismatch"), NO;
    z->pos += 4;
    if (z->pos + length > z->inLength) return (z->error = "truncated stored block"), NO;
    ensureRoom(z, length);
    memcpy(z->out + z->outLength, z->in + z->pos, length);
    z->outLength += length;
    z->pos += length;
    return YES;
}

static BOOL huffmanBlock(Inflater *z, const Huffman *literals, const Huffman *distances)
{
    for (;;) {
        int symbol = decode(z, literals);
        if (symbol < 0) return NO;
        if (symbol < 256) {
            ensureRoom(z, 1);
            z->out[z->outLength++] = (uint8_t)symbol;
        } else if (symbol == 256) {
            return YES;
        } else {
            int index = symbol - 257;
            if (index >= 29) return (z->error = "invalid length symbol"), NO;
            int length = lengthBase[index] + bits(z, lengthExtra[index]);
            int distanceSymbol = decode(z, distances);
            if (distanceSymbol < 0) return NO;
            if (distanceSymbol >= 30) return (z->error = "invalid distance symbol"), NO;
            size_t distance = (size_t)(distanceBase[distanceSymbol] + bits(z, distanceExtra[distanceSymbol]));
            if (distance > z->outLength) return (z->error = "distance too far back"), NO;
            ensureRoom(z, (size_t)length);
            uint8_t *to = z->out + z->outLength;
            const uint8_t *from = to - distance;
            for (int k = 0; k < length; k++) to[k] = from[k];      // may overlap the bytes being written
            z->outLength += (size_t)length;
        }
    }
}

static Huffman literalCode, distanceCode, codeLengthCode;

static BOOL dynamicBlock(Inflater *z)
{
    int literalCount = bits(z, 5) + 257, distanceCount = bits(z, 5) + 1, codeLengthCount = bits(z, 4) + 4;
    uint8_t codeLengthLengths[19] = { 0 };
    for (int i = 0; i < codeLengthCount; i++) codeLengthLengths[codeLengthOrder[i]] = (uint8_t)bits(z, 3);
    if (!buildHuffman(&codeLengthCode, codeLengthLengths, 19)) return (z->error = "bad code length code"), NO;

    uint8_t lengths[288 + 32];
    int total = literalCount + distanceCount, n = 0;
    while (n < total) {
        int symbol = decode(z, &codeLengthCode);
        if (symbol < 0) return NO;
        int repeat = 0;
        uint8_t value = 0;
        if (symbol < 16) {
            lengths[n++] = (uint8_t)symbol;
            continue;
        } else if (symbol == 16) {
            if (n == 0) return (z->error = "repeat with no previous length"), NO;
            value = lengths[n - 1];
            repeat = 3 + bits(z, 2);
        } else if (symbol == 17) {
            repeat = 3 + bits(z, 3);
        } else {
            repeat = 11 + bits(z, 7);
        }
        if (n + repeat > total) return (z->error = "too many code lengths"), NO;
        while (repeat-- > 0) lengths[n++] = value;
    }
    if (!buildHuffman(&literalCode, lengths, literalCount) ||
        !buildHuffman(&distanceCode, lengths + literalCount, distanceCount))
        return (z->error = "bad Huffman code"), NO;
    return huffmanBlock(z, &literalCode, &distanceCode);
}

/// Inflates blocks until the final one; afterwards z->pos points at the first byte after the deflate data.
static BOOL inflate(Inflater *z)
{
    static Huffman fixedLiterals, fixedDistances;
    uint8_t lengths[288];
    for (int i = 0; i < 288; i++) lengths[i] = i < 144 ? 8 : i < 256 ? 9 : i < 280 ? 7 : 8;
    buildHuffman(&fixedLiterals, lengths, 288);
    memset(lengths, 5, 30);
    buildHuffman(&fixedDistances, lengths, 30);

    BOOL final = NO;
    while (!final) {
        final = bits(z, 1) == 1;
        BOOL ok;
        switch (bits(z, 2)) {
        case 0: ok = storedBlock(z); break;
        case 1: ok = huffmanBlock(z, &fixedLiterals, &fixedDistances); break;
        case 2: ok = dynamicBlock(z); break;
        default: z->error = "invalid block type"; ok = NO;
        }
        if (!ok) return NO;
        if (z->pos > z->inLength + 8) return (z->error = "unexpected end of data"), NO;
    }
    alignToByte(z);
    return YES;
}

static uint32_t crc32Of(const uint8_t *bytes, size_t length)
{
    uint32_t table[256];
    for (uint32_t n = 0; n < 256; n++) {
        uint32_t c = n;
        for (int k = 0; k < 8; k++) c = (c & 1) ? 0xEDB88320u ^ (c >> 1) : c >> 1;
        table[n] = c;
    }
    uint32_t crc = 0xFFFFFFFFu;
    for (size_t i = 0; i < length; i++) crc = table[(crc ^ bytes[i]) & 0xFF] ^ (crc >> 8);
    return crc ^ 0xFFFFFFFFu;
}

static uint32_t littleEndian32(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: gunzip input-path\n");
            return 1;
        }
        NSData *file = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
        const uint8_t *data = [file bytes];
        size_t length = [file length];
        if (file == nil || length < 18 || data[0] != 0x1F || data[1] != 0x8B || data[2] != 8) {
            fprintf(stderr, "not a gzip/deflate file\n");
            return 1;
        }

        // Header (RFC 1952): magic, method, flags, mtime(4), xfl, os, then the optional fields.
        uint8_t flags = data[3];
        size_t pos = 10;
        if (flags & 0x04) pos += 2 + (data[pos] | data[pos + 1] << 8);                   // FEXTRA
        NSString *name = @"";
        if (flags & 0x08) {                                                               // FNAME (ISO 8859-1)
            const uint8_t *end = memchr(data + pos, 0, length - pos);
            if (end == NULL) return fprintf(stderr, "unterminated file name\n"), 1;
            name = [[NSString alloc] initWithBytes:data + pos length:(NSUInteger)(end - (data + pos))
                                          encoding:NSISOLatin1StringEncoding];
#if !__has_feature(objc_arc)
            [name autorelease];
#endif
            pos = (size_t)(end - data) + 1;
        }
        if (flags & 0x10) {                                                               // FCOMMENT
            const uint8_t *end = memchr(data + pos, 0, length - pos);
            if (end == NULL) return fprintf(stderr, "unterminated comment\n"), 1;
            pos = (size_t)(end - data) + 1;
        }
        if (flags & 0x02) pos += 2;                                                       // FHCRC

        Inflater z = { 0 };
        z.in = data;
        z.inLength = length;
        z.pos = pos;
        z.outCapacity = littleEndian32(data + length - 4);
        NSMutableData *output = [NSMutableData dataWithLength:z.outCapacity];
        z.output = output;
        z.out = [output mutableBytes];
        if (!inflate(&z)) {
            fprintf(stderr, "gunzip: %s\n", z.error);
            return 1;
        }
        if (z.pos + 8 > length) return fprintf(stderr, "missing gzip trailer\n"), 1;
        [output setLength:z.outLength];

        const uint8_t *out = [output bytes];
        uint32_t wantCrc = littleEndian32(data + z.pos), wantSize = littleEndian32(data + z.pos + 4);
        if (crc32Of(out, z.outLength) != wantCrc || (uint32_t)z.outLength != wantSize) {
            fprintf(stderr, "gzip trailer mismatch\n");
            return 1;
        }
        size_t lines = 0;
        for (size_t i = 0; i < z.outLength; i++)
            if (out[i] == '\n') lines++;

        printf("name=%s\n", [name UTF8String]);
        printf("bytes=%zu\n", z.outLength);
        printf("lines=%zu\n", lines);
        printf("crc32=%08x\n", wantCrc);
    }
    return 0;
}
