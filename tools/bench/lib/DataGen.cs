// DataGen.cs - creates the deterministic input files in data/ (git-ignored).
//
//   text-<size>.txt   pseudo-English ASCII text with a skewed (Zipf-like) word distribution,
//                     mixed case, punctuation, digits and apostrophes (wordfreq task)
//   blob-<size>.bin   pseudo-random bytes: SHA-256 in counter mode (fileio task)
//   image-<size>.ppm  binary P6 image with gradients, rings and noise (image task)
//
// The bytes are identical on every OS and CPU. tasks/data-checksums.json records their SHA-256
// so a generator change, or a platform difference, is caught instead of silently invalidating
// the expected outputs.
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;

namespace Bench;

static class DataGen
{
    /// <param name="Checksum">How to fingerprint the output (default: SHA-256 of the file). Directories
    /// and compressed files use a fingerprint of their content, which is stable across zlib builds.</param>
    public sealed record Spec(string File, Action<string> Generate, Func<string, string>? Checksum = null);

    static readonly Spec[] CoreFiles =
    {
        new("text-small.txt", p => Text(p, 256 * 1024)),
        new("text-default.txt", p => Text(p, 32 * 1024 * 1024)),
        new("blob-small.bin", p => Blob(p, 64 * 1024)),
        new("blob-default.bin", p => Blob(p, 32 * 1024 * 1024)),
        new("image-small.ppm", p => Image(p, 64, 48)),
        new("image-default.ppm", p => Image(p, 1600, 1200)),
        new("records-small.json", p => DesktopData.Json(p, 300)),
        new("records-default.json", p => DesktopData.Json(p, 100_000)),
        new("sales-small.csv", p => DesktopData.Csv(p, 400)),
        new("sales-default.csv", p => DesktopData.Csv(p, 400_000)),
        new("tree-small", p => DesktopData.Tree(p, 20, 150), DesktopData.TreeChecksum),
        new("tree-default", p => DesktopData.Tree(p, 800, 10_000), DesktopData.TreeChecksum),
        new("archive-small.gz", p => DesktopData.Gzip(p, "small"), DesktopData.GzipChecksum),
        new("archive-default.gz", p => DesktopData.Gzip(p, "default"), DesktopData.GzipChecksum),
        new("list-small.txt", p => DesktopData.List(p, 1000)),
        new("list-default.txt", p => DesktopData.List(p, 100_000)),
    };

    /// <summary>All generated inputs: the core/desktop files above plus the app tasks' data
    /// (AppDataBatch.cs and AppDataInteractive.cs). Declared after CoreFiles on purpose: static
    /// fields are initialised in declaration order.</summary>
    public static readonly Spec[] Files = CoreFiles.Concat(AppDataBatch.Files).Concat(AppDataInteractive.Files).ToArray();

    static string ChecksumFile => Path.Combine(Paths.Tasks, "data-checksums.json");

    /// <summary>Generates missing files. With <paramref name="force"/>, regenerates all.
    /// Returns false if a checksum does not match the committed one.</summary>
    public static bool EnsureAll(bool force = false, bool writeChecksums = false)
    {
        Directory.CreateDirectory(Paths.Data);
        var known = File.Exists(ChecksumFile) ? Config.ReadJson(ChecksumFile).AsObject() : new JsonObject();
        var manifestPath = Path.Combine(Paths.Data, "manifest.json");
        var manifest = File.Exists(manifestPath) ? Config.ReadJson(manifestPath).AsObject() : new JsonObject();
        bool ok = true;
        foreach (var spec in Files)
        {
            var path = Path.Combine(Paths.Data, spec.File);
            // A file whose recorded hash differs from the committed one was made by an older
            // generator (e.g. a synced repo copy after a size change): regenerate it, then compare.
            bool stale = !writeChecksums && known[spec.File] is { } committed && manifest[spec.File] is { } had
                         && committed.GetValue<string>() != had.GetValue<string>();
            if (force || stale || !(File.Exists(path) || Directory.Exists(path)) || manifest[spec.File] == null)
            {
                Console.Write($"  generating data/{spec.File} ... ");
                if (Directory.Exists(path)) Directory.Delete(path, true);
                spec.Generate(path);
                manifest[spec.File] = (spec.Checksum ?? Util.Sha256File)(path);
                Console.WriteLine($"{Util.FormatBytes(Util.SizeOf(path))}");
            }
            var sha = manifest[spec.File]!.GetValue<string>();
            if (writeChecksums) known[spec.File] = sha;
            else if (known[spec.File] is { } want && want.GetValue<string>() != sha)
            {
                Log.Error($"data/{spec.File} has sha256 {sha[..16]}..., expected {want.GetValue<string>()[..16]}... (generator changed?)");
                ok = false;
            }
        }
        File.WriteAllText(manifestPath, manifest.ToJsonString(new() { WriteIndented = true }));
        if (writeChecksums) File.WriteAllText(ChecksumFile, known.ToJsonString(new() { WriteIndented = true }) + "\n");
        return ok;
    }

    /// <summary>The same Park-Miller LCG the tasks use.</summary>
    internal sealed class Lcg(long seed)
    {
        long _s = seed;
        public long Next() => _s = _s * 48271 % 2147483647;
        public double NextDouble() => Next() / 2147483647.0;
        public int Below(int n) => (int)(Next() % n);
    }

    internal static void Text(string path, int targetBytes)
    {
        var rng = new Lcg(7);
        // A vocabulary of 8000 made-up words, 1-12 letters.
        var vocab = new string[8000];
        var sb = new StringBuilder();
        for (int i = 0; i < vocab.Length; i++)
        {
            sb.Clear();
            int len = 1 + rng.Below(4) + rng.Below(4) + rng.Below(5);
            for (int k = 0; k < len; k++) sb.Append((char)('a' + rng.Below(26)));
            vocab[i] = sb.ToString();
        }
        using var w = new StreamWriter(path, false, new UTF8Encoding(false), 1 << 20) { NewLine = "\n" };
        long written = 0;
        int lineWords = 0;
        while (written < targetBytes)
        {
            double u = rng.NextDouble();
            var word = vocab[(int)(vocab.Length * u * u * u)];   // cubic skew -> a few very common words
            int r = rng.Below(100);
            if (r < 2) word = word.ToUpperInvariant();
            else if (r < 10) word = char.ToUpperInvariant(word[0]) + word[1..];
            int sep = rng.Below(100);
            string tail = sep switch
            {
                < 5 => ", ",
                < 9 => ". ",
                < 10 => "'s ",
                < 11 => "; ",
                < 12 => $" {rng.Below(10000)} ",
                < 13 => " - ",
                _ => " ",
            };
            w.Write(word);
            w.Write(tail);
            written += word.Length + tail.Length;
            if (++lineWords >= 10 + rng.Below(8)) { w.Write('\n'); written++; lineWords = 0; }
        }
        w.Write('\n');
    }

    internal static void Blob(string path, int bytes)
    {
        using var f = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 20);
        Span<byte> counter = stackalloc byte[16];
        Span<byte> hash = stackalloc byte[32];
        "blob"u8.CopyTo(counter);
        for (long i = 0; i * 32 < bytes; i++)
        {
            BitConverter.TryWriteBytes(counter[8..], i);
            SHA256.HashData(counter, hash);
            f.Write(hash[..(int)Math.Min(32, bytes - i * 32)]);
        }
    }

    static void Image(string path, int w, int h)
    {
        var rng = new Lcg(99);
        var header = Encoding.ASCII.GetBytes($"P6\n{w} {h}\n255\n");
        var px = new byte[w * h * 3];
        double cx = w * 0.4, cy = h * 0.55;
        for (int y = 0; y < h; y++)
            for (int x = 0; x < w; x++)
            {
                int i = (y * w + x) * 3;
                double d = Math.Sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy));
                int ring = ((int)(d / 12) & 1) * 60;
                int noise = rng.Below(48);
                px[i] = (byte)Math.Min(255, x * 200 / Math.Max(1, w - 1) + ring / 2 + noise / 2);
                px[i + 1] = (byte)Math.Min(255, y * 220 / Math.Max(1, h - 1) + noise / 3);
                px[i + 2] = (byte)Math.Min(255, (x ^ y) % 160 + ring + noise / 4);
            }
        using var f = File.Create(path);
        f.Write(header);
        f.Write(px);
    }
}
