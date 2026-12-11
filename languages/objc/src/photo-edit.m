// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, the result shown
// in a window with the toolkit's image facility, one pixel read back from that image, saved as PPM.
//
// Pixel maths, plain C over NSData/NSMutableData bytes (as idiomatic Objective-C does for pixel
// loops): brightness +20 and contrast x1.2 are one 256-entry lookup table applied to every channel
// value of the whole image; the blur is separable with exact intermediate sums: a horizontal pass
// per row into uint16_t sums (at most 4080, edge pixels clamped) and a vertical pass over five rows
// of sums (row indices clamped), rounding only at the end: (sum + 128) >> 8. Both passes cover the
// whole image; the crop is taken afterwards.
//
// GUI: AppKit (tier 2; Apple AppKit on macOS, GNUstep GUI on Linux). The cropped pixels are copied
// into an NSBitmapImageRep (24-bit RGB) added to an NSImage shown 1:1 by an NSImageView in a window
// titled "Photo"; -display draws it. The centre pixel is read back from that bitmap rep with
// -getPixel:atX:y:, the title from the window. Output is printed while the window is still up.
//
// Memory management: the file builds with ARC (macOS) and manual reference counting (GNUstep):
// alloc/init objects are released through BENCH_RELEASE, which does nothing under ARC.

#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef __has_feature
#define __has_feature(x) 0
#endif
#if __has_feature(objc_arc)
#define BENCH_RELEASE(obj) ((void)0)
#else
#define BENCH_RELEASE(obj) [(obj) release]
#endif

/// Parses a binary P6 PPM with maxval 255: width, height and the offset of the RGB bytes.
static BOOL readPPM(const unsigned char *data, size_t length, int *w, int *h, size_t *offset)
{
    long fields[3];
    size_t pos = 2;
    if (length < 3 || data[0] != 'P' || data[1] != '6') return NO;
    for (int k = 0; k < 3; k++) {
        while (pos < length && (data[pos] == ' ' || (data[pos] >= 9 && data[pos] <= 13))) pos++;
        long v = 0;
        size_t start = pos;
        while (pos < length && data[pos] >= '0' && data[pos] <= '9') v = v * 10 + (data[pos++] - '0');
        if (pos == start) return NO;
        fields[k] = v;
    }
    pos++;                                       // exactly one whitespace byte
    *w = (int)fields[0];
    *h = (int)fields[1];
    *offset = pos;
    return fields[2] == 255 && length >= pos + (size_t)fields[0] * (size_t)fields[1] * 3;
}

/// 5x5 Gaussian blur ([1 4 6 4 1] outer product), clamped edges, exact sums.
static void blur(int w, int h, const unsigned char *px, unsigned char *out)
{
    size_t stride = (size_t)w * 3;
    uint16_t *hsum = malloc((size_t)h * stride * sizeof *hsum);
    for (int y = 0; y < h; y++) {
        const unsigned char *row = px + (size_t)y * stride;
        uint16_t *dst = hsum + (size_t)y * stride;
        for (int x = 0; x < w; x++) {
            int x0 = (x >= 2 ? x - 2 : 0) * 3, x1 = (x >= 1 ? x - 1 : 0) * 3, x2 = x * 3;
            int x3 = (x + 1 < w ? x + 1 : w - 1) * 3, x4 = (x + 2 < w ? x + 2 : w - 1) * 3;
            for (int c = 0; c < 3; c++) {
                dst[x2 + c] = (uint16_t)(row[x0 + c] + 4 * (row[x1 + c] + row[x3 + c]) + 6 * row[x2 + c] + row[x4 + c]);
            }
        }
    }
    for (int y = 0; y < h; y++) {
        const uint16_t *r0 = hsum + (size_t)(y >= 2 ? y - 2 : 0) * stride, *r1 = hsum + (size_t)(y >= 1 ? y - 1 : 0) * stride;
        const uint16_t *r2 = hsum + (size_t)y * stride;
        const uint16_t *r3 = hsum + (size_t)(y + 1 < h ? y + 1 : h - 1) * stride, *r4 = hsum + (size_t)(y + 2 < h ? y + 2 : h - 1) * stride;
        unsigned char *dst = out + (size_t)y * stride;
        for (size_t i = 0; i < stride; i++) {
            uint32_t s = (uint32_t)r0[i] + 4 * ((uint32_t)r1[i] + r3[i]) + 6 * (uint32_t)r2[i] + r4[i];
            dst[i] = (unsigned char)((s + 128) >> 8);
        }
    }
    free(hsum);
}

/// BENCH_HOLD_MS exists only for screenshots: how long to keep the window up after printing, or -1.
static long holdMs(void)
{
    const char *s = getenv("BENCH_HOLD_MS");
    char *end;
    long ms = s != NULL && *s ? strtol(s, &end, 10) : -1;
    return s != NULL && *s && *end == '\0' && ms >= 0 ? ms : -1;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc < 7) {
            fprintf(stderr, "usage: photo-edit input.ppm output.ppm x y w h\n");
            return 1;
        }
        int cx = atoi(argv[3]), cy = atoi(argv[4]), cw = atoi(argv[5]), ch = atoi(argv[6]);
        NSData *input = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
        int w, h;
        size_t offset;
        if (input == nil || !readPPM([input bytes], [input length], &w, &h, &offset)) {
            fprintf(stderr, "photo-edit: %s is not a P6 PPM with maxval 255\n", argv[1]);
            return 1;
        }

        // Steps 2 and 3: one lookup table over every channel value.
        unsigned char lut[256];
        for (int v = 0; v < 256; v++) {
            int t = 6 * (v + 20 < 255 ? v + 20 : 255) - 128;
            lut[v] = (unsigned char)(t <= 0 ? 0 : (t / 5 < 255 ? t / 5 : 255));
        }
        size_t n = (size_t)w * (size_t)h * 3;
        NSMutableData *adjusted = [NSMutableData dataWithLength:n], *blurred = [NSMutableData dataWithLength:n];
        const unsigned char *src = (const unsigned char *)[input bytes] + offset;
        unsigned char *adj = [adjusted mutableBytes];
        for (size_t i = 0; i < n; i++) adj[i] = lut[src[i]];
        blur(w, h, adj, [blurred mutableBytes]);                 // step 4, whole image

        // Step 5: the crop, straight into the bitmap the window will show.
        [NSApplication sharedApplication];
#ifndef GNUSTEP
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];   // a regular app, even from a shell
#endif
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:cw pixelsHigh:ch
                                                                     bitsPerSample:8 samplesPerPixel:3 hasAlpha:NO isPlanar:NO
                                                                    colorSpaceName:NSDeviceRGBColorSpace
                                                                       bytesPerRow:cw * 3 bitsPerPixel:24];
        unsigned char *pixels = [rep bitmapData];
        const unsigned char *b = [blurred bytes];
        for (int y = 0; y < ch; y++) memcpy(pixels + (size_t)y * (size_t)cw * 3, b + ((size_t)(cy + y) * (size_t)w + (size_t)cx) * 3, (size_t)cw * 3);

        NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(cw, ch)];
        [image addRepresentation:rep];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, cw, ch)
                                                       styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        [window setReleasedWhenClosed:NO];
        [window setTitle:@"Photo"];
        NSImageView *view = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, cw, ch)];
        [view setImageScaling:NSImageScaleNone];
        [view setImage:image];
        [window setContentView:view];
        [window makeKeyAndOrderFront:nil];
        [window display];                                         // draws the image now
        [window displayIfNeeded];

        // Read back from the bitmap rep the image view shows.
        NSBitmapImageRep *shown = (NSBitmapImageRep *)[[[view image] representations] objectAtIndex:0];
        NSUInteger centre[4] = { 0, 0, 0, 0 };
        [shown getPixel:centre atX:cw / 2 y:ch / 2];

        // Step 8: output.ppm; step 9: the sums.
        NSMutableData *ppm = [NSMutableData dataWithData:[[NSString stringWithFormat:@"P6\n%d %d\n255\n", cw, ch] dataUsingEncoding:NSASCIIStringEncoding]];
        [ppm appendBytes:pixels length:(size_t)cw * (size_t)ch * 3];
        if (![ppm writeToFile:[NSString stringWithUTF8String:argv[2]] atomically:NO]) {
            fprintf(stderr, "photo-edit: cannot write %s\n", argv[2]);
            return 1;
        }
        unsigned long long sums[3] = { 0, 0, 0 };
        for (size_t i = 0; i < (size_t)cw * (size_t)ch * 3; i += 3) {
            sums[0] += pixels[i];
            sums[1] += pixels[i + 1];
            sums[2] += pixels[i + 2];
        }
        printf("window=%s\nwidth=%d\nheight=%d\nsum_r=%llu\nsum_g=%llu\nsum_b=%llu\ncenter=%d,%d:%lu,%lu,%lu\n",
               [[window title] UTF8String], cw, ch, sums[0], sums[1], sums[2], cw / 2, ch / 2,
               (unsigned long)centre[0], (unsigned long)centre[1], (unsigned long)centre[2]);
        fflush(stdout);

        long hold = holdMs();
        if (hold >= 0) {                                          // screenshots only: keep the event loop running
            NSDate *until = [NSDate dateWithTimeIntervalSinceNow:hold / 1000.0];
            NSEvent *event;
            while ((event = [NSApp nextEventMatchingMask:NSUIntegerMax untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES]) != nil) {
                [NSApp sendEvent:event];
            }
        }
        [window close];
        BENCH_RELEASE(view);
        BENCH_RELEASE(window);
        BENCH_RELEASE(image);
        BENCH_RELEASE(rep);
    }
    return 0;
}
