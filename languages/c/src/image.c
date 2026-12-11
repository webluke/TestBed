/*
 * Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
 *
 * Approach: read the whole file into memory, parse the four ASCII header fields by hand, then
 * work on flat arrays indexed y*w + x:
 *   1. gray[i]  = (299 R + 587 G + 114 B) / 1000          (integer division)
 *   2. hsum[i]  = gray[x-1] + gray[x] + gray[x+1]          (x clamped to 0..w-1)
 *   3. out[i]   = (hsum[y-1] + hsum[y] + hsum[y+1]) / 9    (y clamped to 0..h-1)
 * The separable form gives exactly the same sums as adding the 9 neighbours directly.
 * Files are opened in binary mode ("rb"/"wb") so Windows does no newline translation.
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static int is_space(unsigned char c)
{
    return c == ' ' || c == '\t' || c == '\r' || c == '\n';
}

static void *xmalloc(size_t size)
{
    void *p = malloc(size);
    if (!p) {
        fprintf(stderr, "out of memory\n");
        exit(1);
    }
    return p;
}

static unsigned char *read_file(const char *path, size_t *size_out)
{
    FILE *f = fopen(path, "rb");
    if (!f) {
        perror(path);
        exit(1);
    }
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    unsigned char *data = xmalloc((size_t)size);
    *size_out = fread(data, 1, (size_t)size, f);
    fclose(f);
    return data;
}

int main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr, "usage: image input.ppm output.pgm\n");
        return 1;
    }
    size_t size;
    unsigned char *data = read_file(argv[1], &size);

    /* Header: "P6" <ws> width <ws> height <ws> maxval <one ws byte> pixel data */
    size_t pos = 0;
    long fields[4] = { 0 };
    for (int f = 0; f < 4; f++) {
        while (pos < size && is_space(data[pos]))
            pos++;
        if (f == 0) {
            if (pos + 1 >= size || data[pos] != 'P' || data[pos + 1] != '6') {
                fprintf(stderr, "not a binary PPM\n");
                return 1;
            }
            pos += 2;
            continue;
        }
        while (pos < size && data[pos] >= '0' && data[pos] <= '9')
            fields[f] = fields[f] * 10 + (data[pos++] - '0');
    }
    pos++;                                          /* the single whitespace byte after maxval */
    size_t w = (size_t)fields[1], h = (size_t)fields[2], pixels = w * h;
    if (pos + pixels * 3 > size) {
        fprintf(stderr, "truncated PPM\n");
        return 1;
    }
    const unsigned char *rgb = data + pos;

    int *gray = xmalloc(pixels * sizeof *gray);
    for (size_t i = 0; i < pixels; i++)
        gray[i] = (299 * rgb[3 * i] + 587 * rgb[3 * i + 1] + 114 * rgb[3 * i + 2]) / 1000;

    /* horizontal 3-tap sums with clamped edges */
    int *hsum = xmalloc(pixels * sizeof *hsum);
    for (size_t y = 0; y < h; y++) {
        const int *row = gray + y * w;
        int *dst = hsum + y * w;
        for (size_t x = 0; x < w; x++) {
            size_t left = x > 0 ? x - 1 : 0;
            size_t right = x + 1 < w ? x + 1 : w - 1;
            dst[x] = row[left] + row[x] + row[right];
        }
    }

    /* vertical 3-tap sums with clamped edges, then divide by 9 */
    unsigned char *out = xmalloc(pixels);
    for (size_t y = 0; y < h; y++) {
        const int *up = hsum + (y > 0 ? y - 1 : 0) * w;
        const int *mid = hsum + y * w;
        const int *down = hsum + (y + 1 < h ? y + 1 : h - 1) * w;
        unsigned char *dst = out + y * w;
        for (size_t x = 0; x < w; x++)
            dst[x] = (unsigned char)((up[x] + mid[x] + down[x]) / 9);
    }

    FILE *f = fopen(argv[2], "wb");
    if (!f) {
        perror(argv[2]);
        return 1;
    }
    fprintf(f, "P5\n%zu %zu\n255\n", w, h);
    fwrite(out, 1, pixels, f);
    if (fclose(f) != 0) {
        perror(argv[2]);
        return 1;
    }

    int64_t sum = 0, weighted = 0;
    for (size_t i = 0; i < pixels; i++) {
        sum += out[i];
        weighted += (int64_t)out[i] * (int64_t)(i % 251 + 1);
    }

    printf("width=%zu\n", w);
    printf("height=%zu\n", h);
    printf("sum=%" PRId64 "\n", sum);
    printf("weighted=%" PRId64 "\n", weighted);

    free(out);
    free(hsum);
    free(gray);
    free(data);
    return 0;
}
