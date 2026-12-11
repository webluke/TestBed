// Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5); print stats.
//
// Third-party variant image-magicknet: Magick.NET 15 (ImageMagick 7, Q8) decodes the PPM and
// encodes the PGM. new MagickImage(path) reads the P6 file; GetPixels().ToByteArray("RGB") gives
// its interleaved RGB bytes. The output bytes go back in as a raw 8-bit gray image
// (MagickReadSettings, Format Gray) and Write(..., MagickFormat.Pgm) writes "P5\n<w> <h>\n255\n" and
// the pixels (ImageMagick adds a "#" comment line only when the image has a comment property).
// Grayscale and blur stay hand-written: ImageMagick's Grayscale and Convolve compute in floating
// point and round differently from the spec's integer formulas.
//
// Approach: gray values are (299R + 587G + 114B) / 1000 in integer math. The blur is separable: a horizontal 3-tap sum
// per row (clamped at the ends), then a vertical 3-tap sum of those rows (clamped at the top and
// bottom), divided by 9. That equals the direct 9-neighbour sum, with a third of the work.
//
// C# notes: images are flat arrays indexed y*w + x; rows are Span slices. Magick.NET 14+ uses
// uint for image sizes.
using ImageMagick;

using var input = new MagickImage(args[0]);
if (input.Format != MagickFormat.Ppm) throw new InvalidDataException("not a binary PPM (P6)");
int w = (int)input.Width, h = (int)input.Height;
ReadOnlySpan<byte> rgb;
using (var pixels = input.GetPixels())
    rgb = pixels.ToByteArray(PixelMapping.RGB)!;

// 1) grayscale
var gray = new int[w * h];
for (int i = 0; i < gray.Length; i++)
    gray[i] = (299 * rgb[3 * i] + 587 * rgb[3 * i + 1] + 114 * rgb[3 * i + 2]) / 1000;

// 2) horizontal 3-tap sums, clamped at the left and right edges
var hsum = new int[w * h];
for (int y = 0; y < h; y++)
{
    ReadOnlySpan<int> g = gray.AsSpan(y * w, w);
    Span<int> row = hsum.AsSpan(y * w, w);
    for (int x = 0; x < w; x++)
        row[x] = g[Math.Max(x - 1, 0)] + g[x] + g[Math.Min(x + 1, w - 1)];
}

// 3) vertical 3-tap sums, clamped at the top and bottom, then / 9
var output = new byte[w * h];
for (int y = 0; y < h; y++)
{
    ReadOnlySpan<int> up = hsum.AsSpan(Math.Max(y - 1, 0) * w, w);
    ReadOnlySpan<int> mid = hsum.AsSpan(y * w, w);
    ReadOnlySpan<int> down = hsum.AsSpan(Math.Min(y + 1, h - 1) * w, w);
    Span<byte> outRow = output.AsSpan(y * w, w);
    for (int x = 0; x < w; x++)
        outRow[x] = (byte)((up[x] + mid[x] + down[x]) / 9);
}

// 4) write the PGM with Magick.NET: the output bytes as a raw 8-bit gray image
using (var pgm = new MagickImage(output, new MagickReadSettings { Width = (uint)w, Height = (uint)h, Format = MagickFormat.Gray, Depth = 8 }))
    pgm.Write(args[1], MagickFormat.Pgm);

// 5) statistics
long sum = 0, weighted = 0;
for (int i = 0; i < output.Length; i++)
{
    sum += output[i];
    weighted += output[i] * (long)(i % 251 + 1);
}

Console.WriteLine($"width={w}");
Console.WriteLine($"height={h}");
Console.WriteLine($"sum={sum}");
Console.WriteLine($"weighted={weighted}");
