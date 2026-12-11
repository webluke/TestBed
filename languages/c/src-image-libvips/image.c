/*
 * Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
 *
 * Third-party variant: libvips 8.19.0 (LGPL-2.1+, linked dynamically; Ubuntu 24.04's 8.15.1 on
 * Linux). The steps libvips does with byte-exact results:
 *   - decode: vips_ppmload;
 *   - the 3x3 neighbour sums: the grayscale image cast to int (vips_cast) and convolved with a
 *     3x3 mask of ones, scale 1 (vips_conv, precision INTEGER). For int images vips_conv takes its
 *     exact integer C path, and its border is a copy of the edge pixels, i.e. clamped coordinates;
 *   - encode: vips_ppmsave with keep = NONE, which writes exactly "P5\n<w> <h>\n255\n" (without
 *     it libvips adds a "#vips2ppm" comment line).
 * Kept by hand, on the library's buffers: the grayscale (vips_colourspace and vips_recomb are
 * floating point, not the spec's floor of 299R + 587G + 114B), the "/ 9" (integer division) and the
 * two sums. libvips runs single-threaded here (vips_concurrency_set(1)), like every batch task.
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#include <vips/vips.h>

static void fail(const char *what)
{
    fprintf(stderr, "image: %s: %s\n", what, vips_error_buffer());
    exit(1);
}

int main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr, "usage: image input.ppm output.pgm\n");
        return 2;
    }
    if (VIPS_INIT(argv[0]))
        fail("vips_init");
    vips_concurrency_set(1);

    VipsImage *rgb;
    if (vips_ppmload(argv[1], &rgb, NULL))
        fail("ppmload");
    const int w = vips_image_get_width(rgb), h = vips_image_get_height(rgb);
    size_t size;
    uint8_t *px = vips_image_write_to_memory(rgb, &size);
    if (!px || size != (size_t)w * h * 3 || vips_image_get_bands(rgb) != 3)
        fail("decoded image");
    const size_t pixels = (size_t)w * h;

    /* 1. grayscale, integer floor division (by hand) */
    uint8_t *gray = malloc(pixels);
    for (size_t i = 0; i < pixels; i++)
        gray[i] = (uint8_t)((299 * px[3 * i] + 587 * px[3 * i + 1] + 114 * px[3 * i + 2]) / 1000);

    /* 2. 3x3 sums with vips_conv on an int image, edges copied */
    VipsImage *g = vips_image_new_from_memory(gray, pixels, w, h, 1, VIPS_FORMAT_UCHAR), *gi, *sums;
    VipsImage *mask = vips_image_new_matrixv(3, 3, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0);
    if (!g || !mask || vips_cast(g, &gi, VIPS_FORMAT_INT, NULL) ||
        vips_conv(gi, &sums, mask, "precision", VIPS_PRECISION_INTEGER, NULL))
        fail("conv");
    int32_t *s = vips_image_write_to_memory(sums, &size);
    if (!s || size != pixels * sizeof(int32_t))
        fail("sums");

    /* 3. the "/ 9" by hand, then encode with ppmsave */
    uint8_t *out = malloc(pixels);
    int64_t sum = 0, weighted = 0;
    for (size_t i = 0; i < pixels; i++) {
        out[i] = (uint8_t)(s[i] / 9);
        sum += out[i];
        weighted += (int64_t)out[i] * (int64_t)(i % 251 + 1);
    }
    VipsImage *o = vips_image_new_from_memory(out, pixels, w, h, 1, VIPS_FORMAT_UCHAR);
    if (!o || vips_ppmsave(o, argv[2], "keep", VIPS_FOREIGN_KEEP_NONE, NULL))
        fail("ppmsave");

    printf("width=%d\nheight=%d\nsum=%" PRId64 "\nweighted=%" PRId64 "\n", w, h, sum, weighted);

    g_object_unref(o);
    g_object_unref(sums);
    g_object_unref(gi);
    g_object_unref(mask);
    g_object_unref(g);
    g_object_unref(rgb);
    g_free(s);
    g_free(px);
    free(out);
    free(gray);
    vips_shutdown();
    return 0;
}
