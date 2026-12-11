// Verify.cs - decides whether a program's output is correct.
//   exact   : identical after normalising line endings and trailing whitespace
//   numeric : like exact, but numbers may differ by a relative tolerance (floating-point tasks)
//   output_file (task.json): also checks a file the program wrote (identical copy / sha256)
//   output_dir  (task.json): also checks a folder the program wrote (fingerprint of every file)
using System.Globalization;
using System.Text.RegularExpressions;

namespace Bench;

static class Verify
{
    static readonly Regex Number = new(@"-?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?", RegexOptions.Compiled);

    public static string Normalize(string s)
    {
        var lines = s.Replace("\r\n", "\n").Replace('\r', '\n').Split('\n').Select(l => l.TrimEnd()).ToList();
        while (lines.Count > 0 && lines[^1].Length == 0) lines.RemoveAt(lines.Count - 1);
        return string.Join("\n", lines);
    }

    /// <summary>Removes empty lines before the first non-empty one (variant option
    /// <c>drop_leading_blank_lines</c>, for a runtime that writes them itself).</summary>
    public static string DropLeadingBlankLines(string s)
    {
        int i = 0;
        while (i < s.Length)
        {
            int end = s.IndexOf('\n', i);
            if (end < 0 || s.AsSpan(i, end - i).Trim().Length != 0) break;
            i = end + 1;
        }
        return s[i..];
    }

    /// <summary>Returns null if the output matches, otherwise a short description of the first difference.</summary>
    public static string? CompareOutput(TaskDef task, string expected, string actual)
    {
        var e = Normalize(expected).Split('\n');
        var a = Normalize(actual).Split('\n');
        if (e.Length != a.Length)
            return $"expected {e.Length} lines, got {a.Length}. First line: \"{Trunc(a.FirstOrDefault() ?? "")}\"";
        for (int i = 0; i < e.Length; i++)
        {
            if (e[i] == a[i]) continue;
            if (task.Compare == "numeric" && NumericEqual(e[i], a[i], task.Tolerance)) continue;
            return $"line {i + 1}: expected \"{Trunc(e[i])}\", got \"{Trunc(a[i])}\"";
        }
        return null;
    }

    static bool NumericEqual(string e, string a, double tol)
    {
        if (Number.Replace(e, "#") != Number.Replace(a, "#")) return false;
        var en = Number.Matches(e).Select(m => double.Parse(m.Value, CultureInfo.InvariantCulture)).ToArray();
        var an = Number.Matches(a).Select(m => double.Parse(m.Value, CultureInfo.InvariantCulture)).ToArray();
        if (en.Length != an.Length) return false;
        for (int i = 0; i < en.Length; i++)
        {
            double diff = Math.Abs(en[i] - an[i]);
            // Absolute slack of 1e-6 covers %.6f rounding of values close to zero.
            if (diff > tol * Math.Max(Math.Abs(en[i]), Math.Abs(an[i])) && diff > 1e-6) return false;
        }
        return true;
    }

    /// <summary>Checks files the program was asked to write (task.json "output_file").</summary>
    public static string? CheckOutputFile(TaskDef task, string size, IReadOnlyList<string> args)
    {
        if (task.OutputFile == null) return null;
        int argIdx = task.OutputFile["arg"]?.GetValue<int>() ?? -1;
        if (argIdx < 0 || argIdx >= args.Count) return null;
        var outPath = args[argIdx];
        if (!File.Exists(outPath)) return $"output file was not written: {Paths.Rel(outPath)}";
        try
        {
            if (task.OutputFile["same_as_arg"] is { } same)
            {
                var src = args[same.GetValue<int>()];
                if (new FileInfo(src).Length != new FileInfo(outPath).Length || Util.Sha256File(src) != Util.Sha256File(outPath))
                    return "output file is not an identical copy of the input";
            }
            if (task.OutputFile["expected_json_from"] is { } jsonRef)
            {
                // Semantic comparison: key order, whitespace, string escaping and number spelling
                // are free; values must match (numbers within the task tolerance).
                var want = Path.Combine(task.Dir, jsonRef.GetValue<string>().Replace("{size}", size));
                if (File.Exists(want))
                {
                    System.Text.Json.Nodes.JsonNode? a;
                    try { a = System.Text.Json.Nodes.JsonNode.Parse(File.ReadAllBytes(outPath)); }
                    catch (Exception e) { return $"output file is not valid JSON: {Trunc(e.Message)}"; }
                    var diff = JsonDiff(System.Text.Json.Nodes.JsonNode.Parse(File.ReadAllBytes(want)), a, "$", task.Tolerance);
                    if (diff != null) return "output JSON differs at " + diff;
                }
            }
            if (task.OutputFile["expected_sha256_from"] is { } shaRef)
            {
                var shaFile = Path.Combine(task.Dir, shaRef.GetValue<string>().Replace("{size}", size));
                if (File.Exists(shaFile))
                {
                    var want = File.ReadAllText(shaFile).Trim();
                    var got = Util.Sha256File(outPath);
                    if (!want.Equals(got, StringComparison.OrdinalIgnoreCase)) return $"output file sha256 {got[..12]}... != expected {want[..12]}...";
                }
            }
            return null;
        }
        finally
        {
            try { File.Delete(outPath); } catch { }
        }
    }

    // ------------------------------------------------------------------------------------------
    // output_dir: {"arg": n, "expected_sha256_from": "expected/{size}.dir.sha256",
    //              "expected_listing_from": "expected/{size}.dir.txt"   (optional, for diagnostics)}
    // ------------------------------------------------------------------------------------------

    /// <summary>One line per file below <paramref name="dir"/>: <c>relative/path\t&lt;sha256 hex&gt;</c>,
    /// with '/' separators on every OS, sorted by the UTF-8 bytes of the line (= Unicode code point
    /// order, what Python's sorted() gives). Folders themselves (also empty ones) are not listed.</summary>
    public static List<string> DirListing(string dir)
    {
        var lines = Directory.EnumerateFiles(dir, "*", new EnumerationOptions { RecurseSubdirectories = true, AttributesToSkip = 0 })
            .Select(f => Path.GetRelativePath(dir, f).Replace(Path.DirectorySeparatorChar, '/') + "\t" + Util.Sha256File(f))
            .ToList();
        lines.Sort((a, b) => System.Text.Encoding.UTF8.GetBytes(a).AsSpan().SequenceCompareTo(System.Text.Encoding.UTF8.GetBytes(b)));
        return lines;
    }

    /// <summary>The folder's fingerprint: SHA-256 (lower-case hex) of the UTF-8 text made of the
    /// <see cref="DirListing"/> lines, each ending in "\n". An empty folder gives SHA-256 of "".</summary>
    public static string DirFingerprint(IEnumerable<string> listing) =>
        Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(string.Concat(listing.Select(l => l + "\n")))));

    public static string DirFingerprint(string dir) => DirFingerprint(DirListing(dir));

    static string? OutputDirPath(TaskDef task, IReadOnlyList<string> args)
    {
        int argIdx = task.OutputDir?["arg"]?.GetValue<int>() ?? -1;
        return argIdx >= 0 && argIdx < args.Count ? args[argIdx] : null;
    }

    static string? TaskFile(TaskDef task, string key, string size) =>
        task.OutputDir?[key] is { } rel ? Path.Combine(task.Dir, rel.GetValue<string>().Replace("{size}", size)) : null;

    /// <summary>Checks the folder a program was asked to write (task.json "output_dir"), then deletes
    /// it so the next run starts without it. Returns null if it matches.</summary>
    public static string? CheckOutputDir(TaskDef task, string size, IReadOnlyList<string> args)
    {
        var dir = OutputDirPath(task, args);
        if (dir == null) return null;
        if (!Directory.Exists(dir)) return $"output folder was not written: {Paths.Rel(dir)}";
        try
        {
            var shaFile = TaskFile(task, "expected_sha256_from", size);
            if (shaFile == null || !File.Exists(shaFile)) return null;
            var listing = DirListing(dir);
            var want = File.ReadAllText(shaFile).Trim();
            var got = DirFingerprint(listing);
            if (want.Equals(got, StringComparison.OrdinalIgnoreCase)) return null;
            var msg = $"output folder fingerprint {got[..12]}... != expected {want[..12]}... ({listing.Count} files)";
            // With an expected listing, name the first file that differs.
            var listFile = TaskFile(task, "expected_listing_from", size);
            if (listFile != null && File.Exists(listFile))
            {
                var exp = Normalize(File.ReadAllText(listFile)).Split('\n').Where(l => l.Length > 0).ToList();
                var first = exp.Except(listing).Select(l => "missing or different: " + l.Split('\t')[0])
                    .Concat(listing.Except(exp).Select(l => "unexpected or different: " + l.Split('\t')[0])).FirstOrDefault();
                if (first != null) msg += "; " + Trunc(first);
            }
            return msg;
        }
        finally
        {
            try { Directory.Delete(dir, true); } catch { }
        }
    }

    /// <summary>`expect`: records the fingerprint (and listing, if the task names a file for it) of the
    /// folder the reference implementation wrote, then deletes the folder.</summary>
    public static void RecordOutputDir(TaskDef task, string size, IReadOnlyList<string> args)
    {
        var dir = OutputDirPath(task, args);
        if (dir == null || !Directory.Exists(dir)) return;
        var listing = DirListing(dir);
        if (TaskFile(task, "expected_sha256_from", size) is { } shaFile)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(shaFile)!);
            File.WriteAllText(shaFile, DirFingerprint(listing) + "\n");
        }
        if (TaskFile(task, "expected_listing_from", size) is { } listFile)
            File.WriteAllText(listFile, string.Concat(listing.Select(l => l + "\n")));
        try { Directory.Delete(dir, true); } catch { }
    }

    /// <summary>First difference between two JSON values, or null if they are equal.</summary>
    public static string? JsonDiff(System.Text.Json.Nodes.JsonNode? e, System.Text.Json.Nodes.JsonNode? a, string path, double tol)
    {
        switch (e)
        {
            case null: return a == null ? null : $"{path}: expected null";
            case System.Text.Json.Nodes.JsonObject eo:
                if (a is not System.Text.Json.Nodes.JsonObject ao) return $"{path}: expected an object";
                foreach (var (k, v) in eo)
                {
                    if (!ao.ContainsKey(k)) return $"{path}: missing key \"{k}\"";
                    if (JsonDiff(v, ao[k], $"{path}.{k}", tol) is { } d) return d;
                }
                var extra = ao.Select(kv => kv.Key).FirstOrDefault(k => !eo.ContainsKey(k));
                return extra == null ? null : $"{path}: unexpected key \"{extra}\"";
            case System.Text.Json.Nodes.JsonArray ea:
                if (a is not System.Text.Json.Nodes.JsonArray aa) return $"{path}: expected an array";
                if (ea.Count != aa.Count) return $"{path}: expected {ea.Count} elements, got {aa.Count}";
                for (int i = 0; i < ea.Count; i++)
                    if (JsonDiff(ea[i], aa[i], $"{path}[{i}]", tol) is { } d) return d;
                return null;
            default:
                var ev = e.AsValue();
                if (a is not System.Text.Json.Nodes.JsonValue av) return $"{path}: expected a value";
                var ek = ev.GetValueKind(); var ak = av.GetValueKind();
                if (ek == System.Text.Json.JsonValueKind.Number && ak == System.Text.Json.JsonValueKind.Number)
                {
                    double x = ev.GetValue<double>(), y = av.GetValue<double>();
                    return Math.Abs(x - y) <= Math.Max(1e-9, tol * Math.Max(Math.Abs(x), Math.Abs(y))) ? null : $"{path}: expected {x}, got {y}";
                }
                if (ek != ak) return $"{path}: expected {ek}, got {ak}";
                return ek == System.Text.Json.JsonValueKind.String && ev.GetValue<string>() != av.GetValue<string>()
                    ? $"{path}: expected \"{Trunc(ev.GetValue<string>())}\", got \"{Trunc(av.GetValue<string>())}\"" : null;
        }
    }

    static string Trunc(string s) => s.Length > 80 ? s[..80] + "..." : s;
}
