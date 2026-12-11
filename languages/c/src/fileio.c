/*
 * Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
 *
 * Approach: stdio fread/fwrite with one static 64 KiB buffer. Files are opened in binary mode
 * ("rb"/"wb"), which matters on Windows where text mode would translate line endings.
 * The CRC-32 (reflected polynomial 0xEDB88320) and its 256-entry table are written by hand as
 * the spec requires; no zlib or other library CRC is used.
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>

#define CHUNK 65536

static uint32_t crc_table[256];
static unsigned char buffer[CHUNK];

static void make_table(void)
{
    for (uint32_t n = 0; n < 256; n++) {
        uint32_t c = n;
        for (int k = 0; k < 8; k++)
            c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
        crc_table[n] = c;
    }
}

int main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr, "usage: fileio input output\n");
        return 1;
    }
    FILE *in = fopen(argv[1], "rb");
    if (!in) {
        perror(argv[1]);
        return 1;
    }
    FILE *out = fopen(argv[2], "wb");
    if (!out) {
        perror(argv[2]);
        return 1;
    }

    make_table();
    uint32_t crc = 0xFFFFFFFFu;
    uint64_t total = 0;
    size_t got;
    while ((got = fread(buffer, 1, CHUNK, in)) > 0) {
        for (size_t i = 0; i < got; i++)
            crc = crc_table[(crc ^ buffer[i]) & 0xFF] ^ (crc >> 8);
        if (fwrite(buffer, 1, got, out) != got) {
            perror(argv[2]);
            return 1;
        }
        total += got;
    }
    crc ^= 0xFFFFFFFFu;
    fclose(in);
    if (fclose(out) != 0) {
        perror(argv[2]);
        return 1;
    }

    printf("bytes=%" PRIu64 "\n", total);
    printf("crc32=%08" PRIx32 "\n", crc);
    return 0;
}
