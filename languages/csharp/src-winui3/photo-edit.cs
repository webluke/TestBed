// Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
// maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
//
// Approach: the pixel maths is the stdlib (WinForms) row's: one 256-entry tone curve for
// brightness +20 and contrast x1.2, a separable [1 4 6 4 1] blur with clamped edges rounded once
// at the end, a crop of row slices. GUI: WinUI 3 (Windows App SDK; see ui-window.cs), code-only:
// the cropped image goes into a WriteableBitmap (opaque BGRA, written through its PixelBuffer)
// shown by an Image control (Stretch=None: one bitmap pixel per effective pixel) as the content of
// a Window titled "Photo". The client area is sized to the image in physical pixels once the
// content is loaded and the display scale (XamlRoot.RasterizationScale) is known. First paint as
// in ui-window (Loaded, then the second CompositionTarget.Rendering frame); the centre pixel is
// then read back from that WriteableBitmap's PixelBuffer.
//
// C# notes: images are flat arrays indexed (y*w + x)*3 + channel; rows are Span slices. The
// PixelBuffer is a WinRT IBuffer, opened as a Stream with WindowsRuntimeBufferExtensions.AsStream.
// See ui-window.cs for the unpackaged Windows App SDK set-up and the code-only App.
using System.Globalization;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Text;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Markup;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.UI.Xaml.XamlTypeInfo;
using Windows.Graphics;

static class Program
{
    public static string OutputPath = "";
    public static byte[] Cropped = [];
    public static int Width, Height;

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

        // 6-9 run in the WinUI app.
        OutputPath = args[1];
        Cropped = cropped;
        Width = cw;
        Height = ch;
        WinRT.ComWrappersSupport.InitializeComWrappers();
        Application.Start(p =>
        {
            SynchronizationContext.SetSynchronizationContext(
                new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread()));
            new App();
        });
    }

    // Next whitespace-separated ASCII token of the PPM header.
    static string NextToken(byte[] data, ref int pos)
    {
        while (data[pos] is (byte)' ' or (byte)'\n' or (byte)'\r' or (byte)'\t') pos++;
        int start = pos;
        while (data[pos] is not ((byte)' ' or (byte)'\n' or (byte)'\r' or (byte)'\t')) pos++;
        return Encoding.ASCII.GetString(data, start, pos - start);
    }
}

sealed class App : Application, IXamlMetadataProvider
{
    readonly XamlControlsXamlMetaDataProvider provider = new();
    public IXamlType GetXamlType(Type type) => provider.GetXamlType(type);
    public IXamlType GetXamlType(string fullName) => provider.GetXamlType(fullName);
    public XmlnsDefinition[] GetXmlnsDefinitions() => provider.GetXmlnsDefinitions();

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        Resources.MergedDictionaries.Add(new XamlControlsResources());
        byte[] cropped = Program.Cropped;
        int cw = Program.Width, ch = Program.Height;

        // 6. Show it in a window, 1:1.
        var bitmap = ToBitmap(cropped, cw, ch);
        var view = new Image { Source = bitmap, Stretch = Stretch.None, Width = cw, Height = ch,
                               HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top };
        var root = new Grid();
        root.Children.Add(view);
        var window = new Window { Title = "Photo", Content = root };
        window.AppWindow.ResizeClient(new SizeInt32(cw, ch));

        int frames = 0;
        void OnRendering(object? sender, object e)
        {
            if (++frames < 2) return;                   // 2nd frame: the first one has been drawn
            CompositionTarget.Rendering -= OnRendering;

            // 7. Read the centre pixel back from the WriteableBitmap the Image shows (BGRA).
            var px = new byte[4];
            using (var pixels = ((WriteableBitmap)view.Source).PixelBuffer.AsStream())
            {
                pixels.Position = ((long)(ch / 2) * cw + cw / 2) * 4;
                pixels.ReadExactly(px);
            }

            // 8. Write the PPM.
            using (var file = File.Create(Program.OutputPath))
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
            Console.Out.Write($"window={window.AppWindow.Title}\nwidth={cw}\nheight={ch}\nsum_r={r}\nsum_g={g}\nsum_b={b}\n" +
                              $"center={cw / 2},{ch / 2}:{px[2]},{px[1]},{px[0]}\n");
            Console.Out.Flush();
            // Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with the dispatcher running.
            if (int.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), out var hold))
            {
                var timer = window.DispatcherQueue.CreateTimer();
                timer.Interval = TimeSpan.FromMilliseconds(hold);
                timer.IsRepeating = false;
                timer.Tick += (_, _) => { window.Close(); Exit(); };
                timer.Start();
                return;
            }
            window.Close();
            Exit();
        }
        root.Loaded += (_, _) =>
        {
            // The client area in physical pixels = the image in effective pixels x the display scale.
            double scale = root.XamlRoot.RasterizationScale;
            if (scale != 1.0)
                window.AppWindow.ResizeClient(new SizeInt32((int)Math.Ceiling(cw * scale), (int)Math.Ceiling(ch * scale)));
            CompositionTarget.Rendering += OnRendering;
        };

        window.Activate();
    }

    // RGB bytes -> an opaque BGRA WriteableBitmap.
    static WriteableBitmap ToBitmap(byte[] rgb, int w, int h)
    {
        var bitmap = new WriteableBitmap(w, h);
        var bgra = new byte[w * h * 4];
        for (int p = 0, s = 0; p < bgra.Length; p += 4, s += 3)
        {
            bgra[p] = rgb[s + 2];
            bgra[p + 1] = rgb[s + 1];
            bgra[p + 2] = rgb[s];
            bgra[p + 3] = 255;
        }
        using (var pixels = bitmap.PixelBuffer.AsStream())
            pixels.Write(bgra);
        bitmap.Invalidate();
        return bitmap;
    }
}
