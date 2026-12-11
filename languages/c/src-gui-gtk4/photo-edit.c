/*
 * Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a window,
 * one pixel read back from the window's image object, the result saved as PPM.
 *
 * Image maths: the standard-library version unchanged (plain integer C over byte arrays, each step
 * over the whole image; the blur as two separable passes with exact sums, rounded once).
 *
 * Third-party variant: GTK 4 (LGPL-2.1+) shows the cropped image: its RGB bytes become a
 * GdkMemoryTexture (GDK_MEMORY_R8G8B8) shown 1:1 by a GtkPicture that may not shrink, in a
 * GtkWindow titled "Photo". Painted = first after-paint of the window's GdkFrameClock. The centre
 * pixel is read back from the texture the picture shows (gtk_picture_get_paintable +
 * GdkTextureDownloader in R8G8B8), not from the screen. If BENCH_HOLD_MS is set, the window then
 * stays up that long with the main loop running (screenshots only).
 */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <gtk/gtk.h>

static void die(const char *msg)
{
    fprintf(stderr, "photo-edit: %s\n", msg);
    exit(1);
}

/* ------------------------------------------------------------------ image maths */

typedef struct {
    int w, h;
    uint8_t *pix;                 /* RGB, row-major */
} Image;

static int skip_ws(const uint8_t *p, size_t n, size_t *i)
{
    while (*i < n && (p[*i] == ' ' || p[*i] == '\t' || p[*i] == '\n' || p[*i] == '\r'))
        (*i)++;
    return *i < n;
}

static long read_number(const uint8_t *p, size_t n, size_t *i)
{
    if (!skip_ws(p, n, i) || p[*i] < '0' || p[*i] > '9')
        die("bad PPM header");
    long v = 0;
    while (*i < n && p[*i] >= '0' && p[*i] <= '9')
        v = v * 10 + (p[(*i)++] - '0');
    return v;
}

/* Reads a binary P6 file: magic, width, height, maxval, one whitespace byte, RGB bytes. */
static Image read_ppm(const char *path)
{
    FILE *f = fopen(path, "rb");
    if (!f)
        die("cannot open the input");
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *data = malloc((size_t)size);
    if (!data || fread(data, 1, (size_t)size, f) != (size_t)size)
        die("cannot read the input");
    fclose(f);
    if (size < 2 || data[0] != 'P' || data[1] != '6')
        die("not a P6 file");
    size_t i = 2;
    Image img;
    img.w = (int)read_number(data, (size_t)size, &i);
    img.h = (int)read_number(data, (size_t)size, &i);
    if (read_number(data, (size_t)size, &i) != 255)
        die("maxval must be 255");
    i++;                                            /* the single whitespace byte */
    size_t bytes = (size_t)img.w * (size_t)img.h * 3;
    if ((size_t)size - i < bytes)
        die("truncated pixel data");
    img.pix = malloc(bytes);
    if (!img.pix)
        die("out of memory");
    memcpy(img.pix, data + i, bytes);
    free(data);
    return img;
}

static int clampi(int v, int lo, int hi) { return v < lo ? lo : v > hi ? hi : v; }

/* Brightness +20, then contrast x1.2 around 128, both clamped, on every channel value. */
static void adjust(Image *img)
{
    size_t n = (size_t)img->w * (size_t)img->h * 3;
    for (size_t i = 0; i < n; i++) {
        int v = img->pix[i] + 20;
        if (v > 255)
            v = 255;
        int t = 6 * v - 128;
        img->pix[i] = (uint8_t)(t <= 0 ? 0 : (t / 5 > 255 ? 255 : t / 5));
    }
}

/* 5x5 Gaussian blur (outer product of 1 4 6 4 1, sum 256), edges clamped, rounded once. */
static void blur(Image *img)
{
    static const int k[5] = { 1, 4, 6, 4, 1 };
    int w = img->w, h = img->h;
    int32_t *tmp = malloc((size_t)w * (size_t)h * 3 * sizeof(int32_t));
    if (!tmp)
        die("out of memory");
    for (int y = 0; y < h; y++) {                     /* horizontal pass into tmp */
        const uint8_t *row = img->pix + (size_t)y * w * 3;
        int32_t *out = tmp + (size_t)y * w * 3;
        for (int x = 0; x < w; x++) {
            for (int c = 0; c < 3; c++) {
                int32_t s = 0;
                for (int d = -2; d <= 2; d++)
                    s += k[d + 2] * row[clampi(x + d, 0, w - 1) * 3 + c];
                out[x * 3 + c] = s;
            }
        }
    }
    for (int y = 0; y < h; y++) {                     /* vertical pass, rounded at the end */
        const int32_t *rows[5];
        for (int d = -2; d <= 2; d++)
            rows[d + 2] = tmp + (size_t)clampi(y + d, 0, h - 1) * w * 3;
        uint8_t *out = img->pix + (size_t)y * w * 3;
        for (int i = 0; i < w * 3; i++) {
            int32_t s = rows[0][i] + 4 * rows[1][i] + 6 * rows[2][i] + 4 * rows[3][i] + rows[4][i];
            out[i] = (uint8_t)((s + 128) / 256);
        }
    }
    free(tmp);
}

static Image crop(const Image *img, int x, int y, int w, int h)
{
    Image out = { w, h, malloc((size_t)w * (size_t)h * 3) };
    if (!out.pix)
        die("out of memory");
    for (int r = 0; r < h; r++)
        memcpy(out.pix + (size_t)r * w * 3, img->pix + ((size_t)(y + r) * img->w + x) * 3, (size_t)w * 3);
    return out;
}

static void write_ppm(const char *path, const Image *img)
{
    FILE *f = fopen(path, "wb");
    size_t n = (size_t)img->w * (size_t)img->h * 3;
    if (!f || fprintf(f, "P6\n%d %d\n255\n", img->w, img->h) < 0 || fwrite(img->pix, 1, n, f) != n || fclose(f) != 0)
        die("cannot write the output");
}

/* The milliseconds to keep the window up for screenshots (BENCH_HOLD_MS), 0 if unset. */
static long hold_ms(void)
{
    const char *s = getenv("BENCH_HOLD_MS");
    return s && *s ? strtol(s, NULL, 10) : 0;
}

/* Shows img in a window titled "Photo", waits for the first paint, reads the title and the
 * pixel at (w/2, h/2) back from the toolkit's image object. Defined per OS below. */
static void show(const Image *img, char *title, size_t title_size, int rgb[3]);

/* Holds the window for BENCH_HOLD_MS (screenshots only), then closes it. Defined per OS below. */
static void hold_and_close(void);

/* ------------------------------------------------------------------ main */

int main(int argc, char **argv)
{
    if (argc < 7) {
        fprintf(stderr, "usage: photo-edit input.ppm output.ppm x y w h\n");
        return 2;
    }
    Image img = read_ppm(argv[1]);
    int x = atoi(argv[3]), y = atoi(argv[4]), w = atoi(argv[5]), h = atoi(argv[6]);
    if (x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > img.w || y + h > img.h)
        die("crop rectangle outside the image");
    adjust(&img);
    blur(&img);
    Image out = crop(&img, x, y, w, h);

    char title[256];
    int rgb[3];
    show(&out, title, sizeof title, rgb);

    write_ppm(argv[2], &out);
    int64_t sums[3] = { 0, 0, 0 };
    for (size_t i = 0; i < (size_t)w * (size_t)h * 3; i++)
        sums[i % 3] += out.pix[i];
    printf("window=%s\nwidth=%d\nheight=%d\nsum_r=%" PRId64 "\nsum_g=%" PRId64 "\nsum_b=%" PRId64
           "\ncenter=%d,%d:%d,%d,%d\n", title, w, h, sums[0], sums[1], sums[2], w / 2, h / 2, rgb[0], rgb[1], rgb[2]);
    fflush(stdout);
    hold_and_close();
    free(img.pix);
    free(out.pix);
    return 0;
}

/* ------------------------------------------------------------------ GTK 4 */

static GtkWidget *window;
static gboolean painted, hold_over;

static void on_after_paint(GdkFrameClock *clock, gpointer data)
{
    (void)clock; (void)data;
    painted = TRUE;
}

static void on_realize(GtkWidget *win, gpointer data)
{
    (void)data;
    g_signal_connect(gtk_widget_get_frame_clock(win), "after-paint", G_CALLBACK(on_after_paint), NULL);
}

static void show(const Image *img, char *title, size_t title_size, int rgb[3])
{
    gtk_init();
    GBytes *bytes = g_bytes_new(img->pix, (size_t)img->w * (size_t)img->h * 3);
    GdkTexture *texture = gdk_memory_texture_new(img->w, img->h, GDK_MEMORY_R8G8B8, bytes, (size_t)img->w * 3);
    g_bytes_unref(bytes);
    GtkWidget *picture = gtk_picture_new_for_paintable(GDK_PAINTABLE(texture));
    g_object_unref(texture);
    gtk_picture_set_can_shrink(GTK_PICTURE(picture), FALSE);

    window = gtk_window_new();
    gtk_window_set_title(GTK_WINDOW(window), "Photo");
    gtk_window_set_child(GTK_WINDOW(window), picture);
    g_signal_connect(window, "realize", G_CALLBACK(on_realize), NULL);
    gtk_window_present(GTK_WINDOW(window));
    while (!painted)
        g_main_context_iteration(NULL, TRUE);

    snprintf(title, title_size, "%s", gtk_window_get_title(GTK_WINDOW(window)));
    GdkTexture *shown = GDK_TEXTURE(gtk_picture_get_paintable(GTK_PICTURE(picture)));
    GdkTextureDownloader *dl = gdk_texture_downloader_new(shown);
    gdk_texture_downloader_set_format(dl, GDK_MEMORY_R8G8B8);
    gsize stride;
    GBytes *pixels = gdk_texture_downloader_download_bytes(dl, &stride);
    const guint8 *p = g_bytes_get_data(pixels, NULL);
    const guint8 *px = p + (size_t)(gdk_texture_get_height(shown) / 2) * stride + (size_t)(gdk_texture_get_width(shown) / 2) * 3;
    rgb[0] = px[0];
    rgb[1] = px[1];
    rgb[2] = px[2];
    g_bytes_unref(pixels);
    gdk_texture_downloader_free(dl);
}

static gboolean end_hold(gpointer data)
{
    (void)data;
    hold_over = TRUE;
    return G_SOURCE_REMOVE;
}

static void hold_and_close(void)
{
    long ms = hold_ms();                     /* screenshots only */
    if (ms > 0) {
        g_timeout_add((guint)ms, end_hold, NULL);
        while (!hold_over)
            g_main_context_iteration(NULL, TRUE);
    }
    gtk_window_destroy(GTK_WINDOW(window));
    while (g_main_context_pending(NULL))
        g_main_context_iteration(NULL, FALSE);
}
