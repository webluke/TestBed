// Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
// maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
//
// Approach: the PPM is read into a byte[] (interleaved RGB) and its ASCII header parsed by hand.
// Brightness +20 and contrast x1.2 are both per-value functions, so they are applied together to
// every channel value through one 256-entry tone curve (brightness first, then contrast, as the
// spec orders them). The blur is separable over the whole image, each channel separately with
// edges clamped: a horizontal [1 4 6 4 1] pass into an int[] (sums up to 4080), then a vertical
// pass (sums up to 65280), rounded once at the end with (sum + 128) / 256. The crop is a copy of
// the rows' slices.
// GUI: Windows Forms (GUI tier 2): the cropped image goes into a System.Drawing.Bitmap
// (Format24bppRgb, filled through LockBits; GDI+ stores rows as BGR with a 4-byte-aligned stride)
// shown 1:1 by a PictureBox in a Form titled "Photo". After the Shown event, Refresh() +
// Application.DoEvents() (first paint, as in ui-window); the centre pixel is read back from that
// Bitmap with GetPixel.
//
// C# notes: images are flat arrays indexed (y*w + x)*3 + channel; rows are Span slices. WinForms
// exists on Windows only and needs an STA thread ([STAThread] Main); the program stays a
// console-subsystem exe so stdout reaches the harness.
using System.Drawing;
using System.Drawing.Imaging;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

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
        using var bitmap = ToBitmap(cropped, cw, ch);
        Application.EnableVisualStyles();
        using var form = new Form { Text = "Photo", ClientSize = new Size(cw, ch), StartPosition = FormStartPosition.CenterScreen };
        form.Controls.Add(new PictureBox { Image = bitmap, Dock = DockStyle.Fill, SizeMode = PictureBoxSizeMode.Normal });
        form.Shown += (_, _) =>
        {
            form.Refresh();                                   // synchronous paint of the form and its children
            Application.DoEvents();

            // 7. Read the centre pixel back from the Bitmap the PictureBox shows.
            Color center = bitmap.GetPixel(cw / 2, ch / 2);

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
            Console.Out.Write($"window={form.Text}\nwidth={cw}\nheight={ch}\nsum_r={r}\nsum_g={g}\nsum_b={b}\n" +
                              $"center={cw / 2},{ch / 2}:{center.R},{center.G},{center.B}\n");
            Console.Out.Flush();
            CloseAfterHold(form);
        };
        Application.Run(form);
    }

    // RGB bytes -> a 24-bit GDI+ bitmap (BGR rows, stride padded to 4 bytes).
    static Bitmap ToBitmap(byte[] rgb, int w, int h)
    {
        var bitmap = new Bitmap(w, h, PixelFormat.Format24bppRgb);
        var data = bitmap.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb);
        var row = new byte[data.Stride];
        for (int y = 0; y < h; y++)
        {
            for (int x = 0; x < w; x++)
            {
                int s = (y * w + x) * 3;
                row[x * 3] = rgb[s + 2];
                row[x * 3 + 1] = rgb[s + 1];
                row[x * 3 + 2] = rgb[s];
            }
            Marshal.Copy(row, 0, data.Scan0 + y * data.Stride, data.Stride);
        }
        bitmap.UnlockBits(data);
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

    // Screenshots only (bench shots): with BENCH_HOLD_MS set, the form stays up that long with the
    // message loop running (a WinForms Timer), then closes as usual.
    static void CloseAfterHold(Form form)
    {
        if (!int.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), out var ms)) { form.Close(); return; }
        var timer = new System.Windows.Forms.Timer { Interval = Math.Max(1, ms) };
        timer.Tick += (_, _) => { timer.Dispose(); form.Close(); };
        timer.Start();
    }
}
