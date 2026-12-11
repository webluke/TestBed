// Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5); print stats.
//
// Approach: the whole PPM is read into a byte[] and its ASCII header parsed by hand. Gray values
// are (299R + 587G + 114B) / 1000 in integer math. The blur is separable: a horizontal 3-tap sum
// per row (clamped at the ends), then a vertical 3-tap sum of those rows (clamped at the top and
// bottom), divided by 9. That equals the direct 9-neighbour sum, with a third of the work.
//
// C# notes: images are flat arrays indexed y*w + x; rows are Span slices. The PGM header is
// written as ASCII bytes followed by the pixel buffer through one FileStream.
using System.Globalization;
using System.Text;

byte[] ppm = File.ReadAllBytes(args[0]);
int pos = 0;
string magic = NextToken(ppm, ref pos);
if (magic != "P6") throw new InvalidDataException("not a binary PPM (P6)");
int w = int.Parse(NextToken(ppm, ref pos), CultureInfo.InvariantCulture);
int h = int.Parse(NextToken(ppm, ref pos), CultureInfo.InvariantCulture);
_ = NextToken(ppm, ref pos);                       // maxval, always 255
pos++;                                             // exactly one whitespace byte before the pixels
ReadOnlySpan<byte> rgb = ppm.AsSpan(pos, w * h * 3);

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

// 4) write the PGM
using (FileStream file = File.Create(args[1]))
{
    file.Write(Encoding.ASCII.GetBytes($"P5\n{w} {h}\n255\n"));
    file.Write(output);
}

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

// Returns the next whitespace-separated ASCII token and leaves pos on the byte after it.
static string NextToken(byte[] data, ref int pos)
{
    while (IsSpace(data[pos])) pos++;
    int start = pos;
    while (!IsSpace(data[pos])) pos++;
    return Encoding.ASCII.GetString(data, start, pos - start);
}

static bool IsSpace(byte b) => b is (byte)' ' or (byte)'\t' or (byte)'\r' or (byte)'\n';
