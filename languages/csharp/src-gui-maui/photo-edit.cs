// Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
// maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
// First-party package variant gui-maui: .NET MAUI (Microsoft), code-only.
//
// Approach: the pixel maths is the stdlib row's (one 256-entry tone curve for brightness +20 and
// contrast x1.2, a separable [1 4 6 4 1] blur with clamped edges rounded once at the end, a crop of
// row slices). GUI: MAUI's Image control (Aspect.Center, no scaling) in a window "Photo" sized to
// the image. MAUI's own image sources (file, stream, URI) are decoded by the platform into objects
// without pixel access, so the image the control shows is a platform bitmap set on its platform view
// through the handler, and the centre pixel is read back from that same bitmap:
//   Windows       a WinUI WriteableBitmap (BGRA) on the Microsoft.UI.Xaml.Controls.Image, read back
//                 from its PixelBuffer;
//   Mac Catalyst  a CGImage (RGBX) in a UIImage on the UIImageView, read back from the CGImage's
//                 data provider.
// Both show one bitmap pixel per device-independent pixel, nearest-neighbour. First paint as in
// ui-window.
//
// C# notes: images are flat arrays indexed (y*w + x)*3 + channel; rows are Span slices. Platform.cs
// has the code-only entry point (see ui-window.cs).
using System.Globalization;
using System.Text;
using Microsoft.Maui;
using Microsoft.Maui.Controls;

sealed class BenchApp : Application
{
    protected override Window CreateWindow(IActivationState? activationState)
    {
        string[] args = Program.Args;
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
        var view = new Image { Aspect = Aspect.Center, WidthRequest = cw, HeightRequest = ch };
        view.HandlerChanged += (_, _) => { if (view.Handler != null) PhotoBitmap.Show(view, cropped, cw, ch); };
        var page = new ContentPage { Content = view };
        var window = new Window(page) { Title = "Photo", Width = cw, Height = ch };
        Program.AfterFirstFrame(page, () =>
        {
            // 7. Read the centre pixel back from the bitmap the Image shows.
            var (cr, cg, cb) = PhotoBitmap.ReadPixel(view, cw / 2, ch / 2);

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
            Program.Finish($"window={window.Title}\nwidth={cw}\nheight={ch}\nsum_r={r}\nsum_g={g}\nsum_b={b}\n" +
                           $"center={cw / 2},{ch / 2}:{cr},{cg},{cb}\n");
        });
        return window;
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

#if WINDOWS
static class PhotoBitmap
{
    // RGB bytes -> an opaque BGRA WriteableBitmap, set as the source of the Image's WinUI view.
    public static void Show(Image view, byte[] rgb, int w, int h)
    {
        var bitmap = new Microsoft.UI.Xaml.Media.Imaging.WriteableBitmap(w, h);
        var bgra = new byte[w * h * 4];
        for (int p = 0, s = 0; p < bgra.Length; p += 4, s += 3)
        {
            bgra[p] = rgb[s + 2];
            bgra[p + 1] = rgb[s + 1];
            bgra[p + 2] = rgb[s];
            bgra[p + 3] = 255;
        }
        using (var pixels = System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions.AsStream(bitmap.PixelBuffer))
            pixels.Write(bgra);
        bitmap.Invalidate();
        var platform = (Microsoft.UI.Xaml.Controls.Image)view.Handler!.PlatformView!;
        platform.Stretch = Microsoft.UI.Xaml.Media.Stretch.None;
        platform.Source = bitmap;
    }

    public static (int R, int G, int B) ReadPixel(Image view, int x, int y)
    {
        var platform = (Microsoft.UI.Xaml.Controls.Image)view.Handler!.PlatformView!;
        var bitmap = (Microsoft.UI.Xaml.Media.Imaging.WriteableBitmap)platform.Source;
        var px = new byte[4];
        using (var pixels = System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions.AsStream(bitmap.PixelBuffer))
        {
            pixels.Position = ((long)y * bitmap.PixelWidth + x) * 4;
            pixels.ReadExactly(px);
        }
        return (px[2], px[1], px[0]);
    }
}
#elif MACCATALYST
static class PhotoBitmap
{
    // RGB bytes -> an RGBX CGImage in a UIImage (scale 1), set on the Image's UIImageView.
    public static void Show(Image view, byte[] rgb, int w, int h)
    {
        var rgbx = new byte[w * h * 4];
        for (int p = 0, s = 0; p < rgbx.Length; p += 4, s += 3)
        {
            rgbx[p] = rgb[s];
            rgbx[p + 1] = rgb[s + 1];
            rgbx[p + 2] = rgb[s + 2];
            rgbx[p + 3] = 255;
        }
        using var colors = CoreGraphics.CGColorSpace.CreateSrgb();
        using var provider = new CoreGraphics.CGDataProvider(rgbx);
        using var cg = new CoreGraphics.CGImage(w, h, 8, 32, w * 4, colors, CoreGraphics.CGBitmapFlags.NoneSkipLast,
                                                provider, null, false, CoreGraphics.CGColorRenderingIntent.Default);
        var platform = (UIKit.UIImageView)view.Handler!.PlatformView!;
        platform.ContentMode = UIKit.UIViewContentMode.Center;
        platform.Layer.MagnificationFilter = CoreAnimation.CALayer.FilterNearest;
        platform.Image = UIKit.UIImage.FromImage(cg, 1, UIKit.UIImageOrientation.Up);
    }

    public static (int R, int G, int B) ReadPixel(Image view, int x, int y)
    {
        var platform = (UIKit.UIImageView)view.Handler!.PlatformView!;
        var cg = platform.Image!.CGImage!;
        using var data = cg.DataProvider.CopyData()!;
        var px = new byte[4];
        System.Runtime.InteropServices.Marshal.Copy(data.Bytes + (nint)(y * (long)cg.BytesPerRow + x * 4), px, 0, 4);
        return (px[0], px[1], px[2]);
    }
}
#endif
