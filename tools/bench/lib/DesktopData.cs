// DesktopData.cs - deterministic inputs for the desktop-category tasks (json, csv, fswalk, gunzip,
// ui-list). Like DataGen.cs, every byte comes from the shared Park-Miller LCG, so the files are
// identical on every machine (gzip: the decompressed content is identical; see GzipChecksum).
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;

namespace Bench;

static class DesktopData
{
    static readonly UTF8Encoding Utf8 = new(false);

    // ---------------------------------------------------------------------------------------------
    // records-<size>.json : {"version":1,"generated":"...","records":[{...}, ...]}
    // Deliberately awkward but valid JSON: mixed whitespace, \uXXXX escapes (including surrogate
    // pairs) next to raw UTF-8, escaped slashes, exponent-form numbers, nulls and nesting.
    // ---------------------------------------------------------------------------------------------
    static readonly string[] First = ["Ana", "Björn", "Chloé", "Dmitri", "Eve", "François", "Gül", "Hiro", "Ingrid", "José",
        "Kai", "Łukasz", "Mia", "Nnamdi", "Olga", "Priya", "Quinn", "Ren", "Søren", "Tomás", "Uma", "Valentina", "Wei",
        "Xóchitl", "Yara", "Zoë", "李", "さくら", "Ahmed", "Ben"];
    static readonly string[] Last = ["Smith", "Müller", "García", "O'Neil", "Kowalski", "Nguyen", "Søndergaard", "Rossi",
        "Dubois", "Ivanov", "Kim", "Haddad", "Singh", "Okafor", "Tanaka", "Silva", "Novák", "Jansen", "Öztürk", "Brown"];
    static readonly string[] Cities = ["Berlin", "São Paulo", "Zürich", "Tokyo", "Kraków", "Reykjavík", "Montréal", "Delhi",
        "Lagos", "Austin", "Lyon", "Göteborg", "Seoul", "Cairo", "Lima", "Oslo", "Porto", "Kyiv", "Hà Nội", "Denver",
        "Málaga", "Nairobi", "Perth", "Quito", "Riga", "Tallinn", "Utrecht", "Vienna", "Wellington", "Xi'an"];
    static readonly string[] Tags = ["alpha", "beta", "gamma", "delta", "vip", "trial", "beta-tester", "admin", "editor",
        "viewer", "eu", "us", "apac", "mobile", "desktop", "web", "api", "legacy", "new", "churned", "partner", "reseller",
        "student", "enterprise", "smb", "nonprofit", "gov", "dev", "ops", "qa"];
    static readonly string[] NoteWords = ["the", "customer", "asked", "about", "billing", "and", "renewal", "naïve", "café",
        "résumé", "日本語", "😀", "\"quoted\"", "back\\slash", "tab\there", "line\nbreak", "path/to/file", "Ω", "€5", "ok"];

    public static void Json(string path, int count)
    {
        var rng = new DataGen.Lcg(2024);
        using var w = new StreamWriter(path, false, Utf8, 1 << 20) { NewLine = "\n" };
        w.Write("{\"version\": 1, \"generated\": \"2026-12-10\",\n \"records\": [\n");
        for (int i = 1; i <= count; i++)
        {
            bool pretty = rng.Below(4) == 0;
            string sp = pretty ? " " : "", nl = pretty ? "\n    " : "";
            var name = First[rng.Below(First.Length)] + " " + Last[rng.Below(Last.Length)];
            int scoreCents = rng.Below(10001);
            w.Write($"  {{{nl}\"id\":{sp}{i},{sp}{nl}\"name\":{sp}");
            Str(w, name, rng);
            w.Write($",{sp}{nl}\"email\":{sp}");
            Str(w, $"user{i}@example.com", rng);
            w.Write($",{sp}{nl}\"active\":{sp}{(rng.Below(10) < 7 ? "true" : "false")}");
            w.Write($",{sp}{nl}\"score\":{sp}{Score(scoreCents, rng)}");
            w.Write($",{sp}{nl}\"tags\":{sp}[");
            int nt = rng.Below(4);
            for (int t = 0; t < nt; t++) { if (t > 0) w.Write($",{sp}"); Str(w, Tags[rng.Below(Tags.Length)], rng); }
            w.Write("]");
            w.Write($",{sp}{nl}\"address\":{sp}{{\"city\":{sp}");
            Str(w, Cities[rng.Below(Cities.Length)], rng);
            w.Write($",{sp}\"zip\":{sp}");
            Str(w, (10000 + rng.Below(90000)).ToString(), rng);
            double lat = (rng.Below(180_000_001) - 90_000_000) / 1e6, lon = (rng.Below(360_000_001) - 180_000_000) / 1e6;
            w.Write($",{sp}\"geo\":{sp}[{lat.ToString("0.0#####", System.Globalization.CultureInfo.InvariantCulture)},{sp}{lon.ToString("0.0#####", System.Globalization.CultureInfo.InvariantCulture)}]}}");
            w.Write($",{sp}{nl}\"notes\":{sp}");
            if (rng.Below(10) < 4) w.Write("null");
            else
            {
                var sb = new StringBuilder();
                int nw = 1 + rng.Below(12);
                for (int k = 0; k < nw; k++) { if (k > 0) sb.Append(' '); sb.Append(NoteWords[rng.Below(NoteWords.Length)]); }
                Str(w, sb.ToString(), rng);
            }
            w.Write($",{sp}{nl}\"joined\":{sp}\"20{10 + rng.Below(16)}-{1 + rng.Below(12):00}-{1 + rng.Below(28):00}\"");
            w.Write(i < count ? (pretty ? "\n  },\n" : "},\n") : (pretty ? "\n  }\n" : "}\n"));
        }
        w.Write("]}\n");
    }

    /// <summary>A score of N cents written as a JSON number, in a few equivalent spellings.</summary>
    static string Score(int cents, DataGen.Lcg rng)
    {
        int whole = cents / 100, frac = cents % 100;
        string plain = frac == 0 ? whole.ToString() : frac % 10 == 0 ? $"{whole}.{frac / 10}" : $"{whole}.{frac:00}";
        return rng.Below(20) switch
        {
            0 => cents == 0 ? "0" : $"{cents}e-2",           // 7325e-2
            1 => frac == 0 ? $"{whole}.00" : plain,           // trailing zeros
            _ => plain,
        };
    }

    /// <summary>Writes a JSON string, escaping non-ASCII characters about half the time.</summary>
    static void Str(TextWriter w, string s, DataGen.Lcg rng)
    {
        bool escapeNonAscii = rng.Below(2) == 0;
        w.Write('"');
        foreach (var c in s)
        {
            switch (c)
            {
                case '"': w.Write("\\\""); break;
                case '\\': w.Write("\\\\"); break;
                case '\n': w.Write("\\n"); break;
                case '\t': w.Write("\\t"); break;
                case '/': w.Write(rng.Below(2) == 0 ? "\\/" : "/"); break;
                default:
                    if (c < 0x20 || (c > 0x7e && escapeNonAscii)) w.Write($"\\u{(int)c:x4}");   // surrogates stay as pairs
                    else w.Write(c);
                    break;
            }
        }
        w.Write('"');
    }

    // ---------------------------------------------------------------------------------------------
    // sales-<size>.csv : RFC 4180 with CRLF record ends, quoted fields containing commas, doubled
    // quotes and LF line breaks, empty fields, and some needlessly quoted fields.
    // ---------------------------------------------------------------------------------------------
    static readonly string[] Regions = ["North", "South", "East", "West", "Central", "Online"];
    static readonly string[] Categories = ["Books", "Electronics", "Garden", "Home & Kitchen", "Toys, Games", "Sports",
        "Music", "Office", "Pets", "Health", "Clothing", "Automotive"];
    static readonly string[] Adjectives = ["Small", "Large", "Blue", "Classic", "Pro", "Eco", "Smart", "Vintage", "Mini", "Ultra"];
    static readonly string[] Nouns = ["Widget", "Lamp", "Chair", "Kettle", "Drone", "Notebook", "Speaker", "Backpack", "Monitor", "Puzzle"];
    static readonly string[] Comments = ["", "", "", "", "", "", "gift wrap", "deliver after 5pm", "fragile", "repeat customer",
        "call before delivery, gate code 1234", "said \"thanks!\"", "two-line note\nsecond line", "a,b,c"];

    public static void Csv(string path, int rows)
    {
        var rng = new DataGen.Lcg(31337);
        using var w = new StreamWriter(path, false, Utf8, 1 << 20) { NewLine = "\r\n" };
        w.Write("id,date,region,category,product,quantity,unit_price,customer,comment\r\n");
        for (int i = 1; i <= rows; i++)
        {
            string product = $"{Adjectives[rng.Below(Adjectives.Length)]} {Nouns[rng.Below(Nouns.Length)]}";
            int pk = rng.Below(20);
            if (pk == 0) product = $"{10 + rng.Below(30)}\" {product}";   // 24" Pro Monitor
            else if (pk == 1) product += ", set of 2";
            string customer = rng.Below(3) == 0 ? $"{Last[rng.Below(Last.Length)]}, {First[rng.Below(First.Length)]}"
                                                 : $"{First[rng.Below(First.Length)]} {Last[rng.Below(Last.Length)]}";
            int cents = 50 + rng.Below(99950);
            string[] f =
            [
                i.ToString(),
                $"2025-{1 + rng.Below(12):00}-{1 + rng.Below(28):00}",
                Regions[rng.Below(Regions.Length)],
                Categories[rng.Below(Categories.Length)],
                product,
                (1 + rng.Below(50)).ToString(),
                $"{cents / 100}.{cents % 100:00}",
                customer,
                Comments[rng.Below(Comments.Length)],
            ];
            for (int k = 0; k < f.Length; k++)
            {
                if (k > 0) w.Write(',');
                bool must = f[k].IndexOfAny([',', '"', '\n', '\r']) >= 0;
                if (must || (f[k].Length > 0 && rng.Below(20) == 0)) w.Write('"' + f[k].Replace("\"", "\"\"") + '"');
                else w.Write(f[k]);
            }
            w.Write("\r\n");
        }
    }

    // ---------------------------------------------------------------------------------------------
    // tree-<size>/ : a directory tree with nested folders, empty folders, files without extension,
    // dot-files, multi-dot names and non-ASCII names. One file is clearly the largest.
    // ---------------------------------------------------------------------------------------------
    static readonly string[] Exts = [".txt", ".txt", ".log", ".json", ".md", ".png", ".jpg", ".jpg", ".cs", ".py", ".dat", ".tar.gz", ".JPG", "", ""];
    static readonly string[] Words = ["report", "photo", "notes", "data", "backup", "draft", "invoice", "readme", "config", "track",
        "Fotos", "café", "Überblick", "資料", "ñandú", "résumé", "Ølstue"];

    public static void Tree(string root, int dirCount, int fileCount)
    {
        var rng = new DataGen.Lcg(4242);
        Directory.CreateDirectory(root);
        var dirs = new List<(string Rel, int Depth)> { ("", 0) };
        for (int i = 1; i < dirCount; i++)
        {
            (string Rel, int Depth) parent;
            do parent = dirs[rng.Below(dirs.Count)]; while (parent.Depth >= 7);
            var name = $"{Words[rng.Below(Words.Length)]}_{i}";
            var rel = parent.Rel.Length == 0 ? name : parent.Rel + "/" + name;
            Directory.CreateDirectory(Path.Combine(root, rel));
            dirs.Add((rel, parent.Depth + 1));
        }
        // About 4% of the folders stay empty.
        var empty = new HashSet<int>();
        for (int i = 0; i < dirCount / 25; i++) empty.Add(1 + rng.Below(dirCount - 1));
        var content = new byte[24_000];
        for (int i = 0; i < content.Length; i++) content[i] = (byte)rng.Below(256);
        var used = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        for (int i = 0; i < fileCount; i++)
        {
            int d;
            do d = rng.Below(dirs.Count); while (empty.Contains(d));
            string name = rng.Below(30) == 0 ? $".hidden{i}" : $"{Words[rng.Below(Words.Length)]}{i}{Exts[rng.Below(Exts.Length)]}";
            double u = rng.NextDouble();
            int size = rng.Below(50) == 0 ? 0 : (int)(u * u * u * u * 20_000);
            var rel = dirs[d].Rel.Length == 0 ? name : dirs[d].Rel + "/" + name;
            if (!used.Add(rel)) continue;
            File.WriteAllBytes(Path.Combine(root, rel), content.AsSpan(0, size).ToArray());
        }
        // The unique largest file, at an ASCII-only path.
        var deep = dirs.Where(x => x.Depth >= 3 && x.Rel.All(c => c < 128) && !empty.Contains(dirs.IndexOf(x))).Select(x => x.Rel).FirstOrDefault() ?? "";
        var bigDir = Path.Combine(root, deep, "archive");
        Directory.CreateDirectory(bigDir);
        var big = new byte[100_000];
        for (int i = 0; i < big.Length; i++) big[i] = content[i % content.Length];
        File.WriteAllBytes(Path.Combine(bigDir, "big_dataset.bin"), big);
    }

    /// <summary>SHA-256 over the sorted "relative/path\tsize" lines (content is fixed by the generator).</summary>
    public static string TreeChecksum(string root)
    {
        var lines = Directory.EnumerateFileSystemEntries(root, "*", SearchOption.AllDirectories)
            .Select(p => (Rel: Path.GetRelativePath(root, p).Replace('\\', '/'), Size: File.Exists(p) ? new FileInfo(p).Length : -1))
            .OrderBy(x => x.Rel, StringComparer.Ordinal)
            .Select(x => $"{x.Rel}\t{x.Size}\n");
        return Convert.ToHexStringLower(SHA256.HashData(Utf8.GetBytes(string.Concat(lines))));
    }

    // ---------------------------------------------------------------------------------------------
    // archive-<size>.gz : gzip member with an FNAME header field. Content = the text corpus followed
    // by incompressible bytes, so the stream has both Huffman-coded and stored blocks.
    // ---------------------------------------------------------------------------------------------
    static byte[] GzipContent(string size)
    {
        var text = Path.Combine(Paths.Data, $"text-{size}.txt");
        if (!File.Exists(text)) DataGen.Text(text, size == "small" ? 256 * 1024 : 32 * 1024 * 1024);
        var tmp = Path.GetTempFileName();
        try
        {
            DataGen.Blob(tmp, size == "small" ? 16 * 1024 : 2 * 1024 * 1024);
            return [.. File.ReadAllBytes(text), .. File.ReadAllBytes(tmp)];
        }
        finally { File.Delete(tmp); }
    }

    public static void Gzip(string path, string size)
    {
        var content = GzipContent(size);
        using var f = File.Create(path);
        var name = Encoding.ASCII.GetBytes($"archive-{size}.dat");
        f.Write([0x1f, 0x8b, 8, 0x08, 0, 0, 0, 0, 0, 255]);   // magic, deflate, FNAME, mtime 0, xfl 0, OS unknown
        f.Write(name); f.WriteByte(0);
        using (var d = new DeflateStream(f, CompressionLevel.SmallestSize, leaveOpen: true)) d.Write(content);
        Span<byte> trailer = stackalloc byte[8];
        BitConverter.TryWriteBytes(trailer, Crc32(content));
        BitConverter.TryWriteBytes(trailer[4..], (uint)content.Length);
        f.Write(trailer);
    }

    /// <summary>SHA-256 of the decompressed content (compressed bytes vary between zlib builds).</summary>
    public static string GzipChecksum(string path)
    {
        using var g = new GZipStream(File.OpenRead(path), CompressionMode.Decompress);
        using var sha = SHA256.Create();
        using var cs = new CryptoStream(Stream.Null, sha, CryptoStreamMode.Write);
        g.CopyTo(cs);
        cs.FlushFinalBlock();
        return Convert.ToHexStringLower(sha.Hash!);
    }

    static uint Crc32(ReadOnlySpan<byte> data)
    {
        var table = new uint[256];
        for (uint n = 0; n < 256; n++)
        {
            uint c = n;
            for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
            table[n] = c;
        }
        uint crc = 0xFFFFFFFF;
        foreach (var b in data) crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8);
        return crc ^ 0xFFFFFFFF;
    }

    // ---------------------------------------------------------------------------------------------
    // list-<size>.txt : one item per line for the ui-list task ("Item 000001 bravo-kilo 4711").
    // ---------------------------------------------------------------------------------------------
    static readonly string[] Nato = ["alfa", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india", "juliett",
        "kilo", "lima", "mike", "november", "oscar", "papa", "quebec", "romeo", "sierra", "tango"];

    public static void List(string path, int count)
    {
        var rng = new DataGen.Lcg(555);
        using var w = new StreamWriter(path, false, Utf8, 1 << 20) { NewLine = "\n" };
        for (int i = 1; i <= count; i++)
            w.Write($"Item {i:000000} {Nato[rng.Below(Nato.Length)]}-{Nato[rng.Below(Nato.Length)]} {rng.Below(10000)}\n");
    }
}
