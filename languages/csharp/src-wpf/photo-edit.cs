// Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
// maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
//
// Approach: the pixel maths is the stdlib (WinForms) row's: one 256-entry tone curve for
// brightness +20 and contrast x1.2, a separable [1 4 6 4 1] blur with clamped edges rounded once
// at the end, a crop of row slices. GUI: WPF (GUI tier 2), code-only: the cropped image goes into a
// WriteableBitmap (Bgr24, 96 dpi, so one bitmap pixel per device-independent pixel) filled with
// WritePixels, shown by an Image control (Stretch=None) as the content of a Window titled "Photo"
// that sizes itself to the image (SizeToContent). After ContentRendered and a dispatcher drain
// (first paint, as in ui-window) the centre pixel is read back from that WriteableBitmap with
// CopyPixels.
//
// C# notes: images are flat arrays indexed (y*w + x)*3 + channel; rows are Span slices. See
// ui-window.cs for the WPF project settings and [STAThread].
using System.Globalization;
using System.IO;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        var inv = CultureInfo.InvariantCulture;
        int cx = int.Parse(args[2], inv), cy = int.Parse(args[3], inv), cw = int.Parse(args[4], inv), ch = int.Parse(args[5], inv);

        // 1. Parse the P6 PPM.
        byte[] ppm = File.ReadAllBytes(args[0]);
        int pos = 0;
        if (NextToken(ppm, ref pos) != "P6") throw new InvalidDataException("not a binary PPM (P6)");
        int w = int.Parse(NextToken(ppm, ref pos), inv);
        int h = int.Parse(NextToken(ppm, ref pos), inv);
        _ = NextToken(ppm, ref pos);                          // maxval, always 255
        pos++;                                                // exactly one whitespace byte
        byte[] image = ppm.AsSpan(pos, w * h * 3).ToArray();

        // 2 + 3. Brightness +20, then contrast x1.2 around 128, as one tone curve.
        var curve = new byte[256];
        for (int v = 0; v < 256; v++)
        {
            int b = Math.Min(255, v + 20);
            int t = 6 * b - 128;
            curve[v] = (byte)(t <= 0 ? 0 : Math.Min(255, t / 5));
        }
        for (int i = 0; i < image.Length; i++) image[i] = curve[image[i]];

        // 4. Gaussian blur 5x5 (separable), edges clamped.
        int[] k = [1, 4, 6, 4, 1];
        int stride = w * 3;
        var hsum = new int[image.Length];
        for (int y = 0; y < h; y++)
        {
            ReadOnlySpan<byte> src = image.AsSpan(y * stride, stride);
            Span<int> dst = hsum.AsSpan(y * stride, stride);
            for (int x = 0; x < w; x++)
                for (int c = 0; c < 3; c++)
                {
                    int s = 0;
                    for (int d = -2; d <= 2; d++) s += k[d + 2] * src[Math.Clamp(x + d, 0, w - 1) * 3 + c];
                    dst[x * 3 + c] = s;
                }
        }
        var blurred = new byte[image.Length];
        for (int y = 0; y < h; y++)
        {
            Span<byte> dst = blurred.AsSpan(y * stride, stride);
            for (int i = 0; i < stride; i++)
            {
                int s = 0;
                for (int d = -2; d <= 2; d++) s += k[d + 2] * hsum[Math.Clamp(y + d, 0, h - 1) * stride + i];
                dst[i] = (byte)((s + 128) / 256);
            }
        }

        // 5. Crop.
        var cropped = new byte[cw * ch * 3];
        for (int y = 0; y < ch; y++)
            blurred.AsSpan((cy + y) * stride + cx * 3, cw * 3).CopyTo(cropped.AsSpan(y * cw * 3));

        // 6. Show it in a window, 1:1.
        var app = new Application();
        var bitmap = ToBitmap(cropped, cw, ch);
        var window = new Window
        {
            Title = "Photo",
            Content = new Image { Source = bitmap, Stretch = Stretch.None, Width = cw, Height = ch },
            SizeToContent = SizeToContent.WidthAndHeight,
            ResizeMode = ResizeMode.NoResize,
            WindowStartupLocation = WindowStartupLocation.CenterScreen,
        };
        window.ContentRendered += (_, _) =>
        {
            window.Dispatcher.Invoke(() => { }, DispatcherPriority.Background);   // drain queued render/layout work

            // 7. Read the centre pixel back from the WriteableBitmap the Image shows (Bgr24).
            var px = new byte[3];
            bitmap.CopyPixels(new Int32Rect(cw / 2, ch / 2, 1, 1), px, 3, 0);

            // 8. Write the PPM.
            using (var file = File.Create(args[1]))
            {
                file.Write(Encoding.ASCII.GetBytes($"P6\n{cw} {ch}\n255\n"));
                file.Write(cropped);
            }

            // 9. Per-channel sums.
            long r = 0, g = 0, b = 0;
            for (int i = 0; i < cropped.Length; i += 3)
            {
                r += cropped[i];
                g += cropped[i + 1];
                b += cropped[i + 2];
            }
            Console.Out.Write($"window={window.Title}\nwidth={cw}\nheight={ch}\nsum_r={r}\nsum_g={g}\nsum_b={b}\n" +
                              $"center={cw / 2},{ch / 2}:{px[2]},{px[1]},{px[0]}\n");
            Console.Out.Flush();
            CloseAfterHold(window);
        };
        app.Run(window);
    }

    // RGB bytes -> a 96-dpi Bgr24 WriteableBitmap (rows padded to 4 bytes).
    static WriteableBitmap ToBitmap(byte[] rgb, int w, int h)
    {
        var bitmap = new WriteableBitmap(w, h, 96, 96, PixelFormats.Bgr24, null);
        int stride = (w * 3 + 3) & ~3;
        var bgr = new byte[stride * h];
        for (int y = 0; y < h; y++)
            for (int x = 0; x < w; x++)
            {
                int s = (y * w + x) * 3, d = y * stride + x * 3;
                bgr[d] = rgb[s + 2];
                bgr[d + 1] = rgb[s + 1];
                bgr[d + 2] = rgb[s];
            }
        bitmap.WritePixels(new Int32Rect(0, 0, w, h), bgr, stride, 0);
        return bitmap;
    }

    // Next whitespace-separated ASCII token of the PPM header.
    static string NextToken(byte[] data, ref int pos)
    {
        while (data[pos] is (byte)' ' or (byte)'\n' or (byte)'\r' or (byte)'\t') pos++;
        int start = pos;
        while (data[pos] is not ((byte)' ' or (byte)'\n' or (byte)'\r' or (byte)'\t')) pos++;
        return Encoding.ASCII.GetString(data, start, pos - start);
    }

    // Screenshots only (bench shots): with BENCH_HOLD_MS set, the window stays up that long with the
    // dispatcher running (a DispatcherTimer), then closes as usual.
    static void CloseAfterHold(Window window)
    {
        if (!int.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), out var ms)) { window.Close(); return; }
        _ = new DispatcherTimer(TimeSpan.FromMilliseconds(Math.Max(1, ms)), DispatcherPriority.Normal,
            (t, _) => { ((DispatcherTimer)t!).Stop(); window.Close(); }, window.Dispatcher);   // starts itself
    }
}
