// Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
//
// Approach: the file is read into an NSData and the header fields are parsed by hand. Grayscale
// values go into a flat int buffer indexed y*w+x. The blur is separable: a horizontal 3-tap sum
// per row (with clamped edges), then a vertical 3-tap sum of those, then integer division by 9.
// That is exactly the same as summing the 9 clamped neighbours directly, with a third of the work.
// The PGM is assembled in an NSMutableData and written with -writeToFile:atomically:.
//
// Objective-C notes: Foundation does the file I/O and owns the buffers (NSData/NSMutableData);
// the pixel loops are plain C over their bytes, the idiomatic way to do image work in
// Objective-C without AppKit/Core Image (which are not portable and are not "the language").

#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int isSpace(uint8_t b) { return b == ' ' || b == '\t' || b == '\n' || b == '\r'; }

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 3) {
            fprintf(stderr, "usage: image input.ppm output.pgm\n");
            return 1;
        }
        NSData *file = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
        if (file == nil) {
            fprintf(stderr, "cannot read %s\n", argv[1]);
            return 1;
        }
        const uint8_t *data = [file bytes];
        NSUInteger size = [file length];

        // Header: "P6" <ws> width <ws> height <ws> maxval <single ws byte> RGB bytes.
        char fields[4][16];
        NSUInteger pos = 0;
        for (int f = 0; f < 4; f++) {
            while (pos < size && isSpace(data[pos])) pos++;
            int len = 0;
            while (pos < size && !isSpace(data[pos])) {
                if (len < 15) fields[f][len++] = (char)data[pos];
                pos++;
            }
            fields[f][len] = '\0';
        }
        pos++;                                   // the single whitespace byte after maxval
        long w = strtol(fields[1], NULL, 10), h = strtol(fields[2], NULL, 10);
        if (strcmp(fields[0], "P6") != 0 || w <= 0 || h <= 0 || pos + (NSUInteger)(w * h * 3) > size) {
            fprintf(stderr, "not a binary PPM: %s\n", argv[1]);
            return 1;
        }
        const uint8_t *rgb = data + pos;
        long pixels = w * h;

        NSMutableData *grayData = [NSMutableData dataWithLength:(NSUInteger)pixels * sizeof(int)];
        NSMutableData *hsumData = [NSMutableData dataWithLength:(NSUInteger)pixels * sizeof(int)];
        NSMutableData *outData = [NSMutableData dataWithLength:(NSUInteger)pixels];
        int *gray = [grayData mutableBytes];
        int *hsum = [hsumData mutableBytes];
        uint8_t *out = [outData mutableBytes];

        // Grayscale with integer math: g = (299R + 587G + 114B) / 1000.
        for (long p = 0; p < pixels; p++)
            gray[p] = (299 * rgb[3 * p] + 587 * rgb[3 * p + 1] + 114 * rgb[3 * p + 2]) / 1000;

        // Horizontal pass: left + centre + right, x clamped to 0..w-1.
        for (long y = 0; y < h; y++) {
            const int *row = gray + y * w;
            for (long x = 0; x < w; x++) {
                long left = x > 0 ? x - 1 : 0;
                long right = x < w - 1 ? x + 1 : w - 1;
                hsum[y * w + x] = row[left] + row[x] + row[right];
            }
        }

        // Vertical pass: rows above, at and below (y clamped), divided by 9.
        for (long y = 0; y < h; y++) {
            const int *up = hsum + (y > 0 ? y - 1 : 0) * w;
            const int *mid = hsum + y * w;
            const int *down = hsum + (y < h - 1 ? y + 1 : h - 1) * w;
            for (long x = 0; x < w; x++)
                out[y * w + x] = (uint8_t)((up[x] + mid[x] + down[x]) / 9);
        }

        NSString *header = [NSString stringWithFormat:@"P5\n%ld %ld\n255\n", w, h];
        NSMutableData *pgm = [NSMutableData dataWithData:[header dataUsingEncoding:NSASCIIStringEncoding]];
        [pgm appendData:outData];
        if (![pgm writeToFile:[NSString stringWithUTF8String:argv[2]] atomically:NO]) {
            fprintf(stderr, "cannot write %s\n", argv[2]);
            return 1;
        }

        long long sum = 0, weighted = 0;
        for (long i = 0; i < pixels; i++) {
            sum += out[i];
            weighted += (long long)out[i] * (i % 251 + 1);
        }

        printf("width=%ld\n", w);
        printf("height=%ld\n", h);
        printf("sum=%lld\n", sum);
        printf("weighted=%lld\n", weighted);
    }
    return 0;
}
