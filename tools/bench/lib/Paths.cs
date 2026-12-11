// Paths.cs - project folder layout, platform detection and small shared helpers.
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace Bench;

/// <summary>Well-known folders of the project, found by walking up to the folder that
/// contains both <c>tasks/</c> and <c>languages/</c>.</summary>
static class Paths
{
    public static readonly string Root = FindRoot();
    public static string Tasks => Path.Combine(Root, "tasks");
    public static string Languages => Path.Combine(Root, "languages");
    public static string Data => Path.Combine(Root, "data");
    public static string Build => Path.Combine(Root, "build");
    public static string Tmp => Path.Combine(Root, "build", "tmp");
    public static string Results => Path.Combine(Root, "results", "runs");
    public static string Shots => Path.Combine(Root, "results", "shots");
    public static string Docs => Path.Combine(Root, "docs");
    public static string Config => Path.Combine(Root, "config");

    static string FindRoot()
    {
        var starts = new List<string>();
        if (AppContext.GetData("EntryPointFileDirectoryPath") is string ep) starts.Add(ep);
        starts.Add(Environment.CurrentDirectory);
        starts.Add(AppContext.BaseDirectory);
        foreach (var s in starts)
        {
            for (var d = s; d != null; d = Path.GetDirectoryName(d))
                if (Directory.Exists(Path.Combine(d, "tasks")) && Directory.Exists(Path.Combine(d, "languages")))
                    return d;
        }
        throw new InvalidOperationException("Cannot find the project root (a folder containing tasks/ and languages/). Run from inside the project.");
    }

    /// <summary>Path relative to the project root with forward slashes (for display and JSON).</summary>
    public static string Rel(string path) => Path.GetRelativePath(Root, path).Replace('\\', '/');
}

/// <summary>Operating system / CPU architecture in the vocabulary used by lang.json.</summary>
static class Plat
{
    public static readonly string Os =
        OperatingSystem.IsWindows() ? "windows" : OperatingSystem.IsMacOS() ? "darwin" : "linux";

    public static readonly string Arch = RuntimeInformation.OSArchitecture switch
    {
        Architecture.X64 => "x86_64",
        Architecture.Arm64 => "arm64",
        Architecture.X86 => "x86",
        var a => a.ToString().ToLowerInvariant(),
    };

    public static string Exe => OperatingSystem.IsWindows() ? ".exe" : "";
    public static string Obj => OperatingSystem.IsWindows() ? ".obj" : ".o";
    public static string PathSep => OperatingSystem.IsWindows() ? ";" : ":";
}

static class Util
{
    public static string Sha256File(string path)
    {
        using var fs = File.OpenRead(path);
        return Convert.ToHexStringLower(SHA256.HashData(fs));
    }

    /// <summary>Size of a file, or the total size of all files below a folder.</summary>
    public static long SizeOf(string path)
    {
        if (File.Exists(path)) return new FileInfo(path).Length;
        if (Directory.Exists(path))
            return new DirectoryInfo(path).EnumerateFiles("*", SearchOption.AllDirectories).Sum(f => f.Length);
        return 0;
    }

    public static string PascalCase(string id) =>
        string.Concat(id.Split('-', '_').Where(p => p.Length > 0).Select(p => char.ToUpperInvariant(p[0]) + p[1..]));

    public static string Slug(string s) =>
        Regex.Replace(s.ToLowerInvariant(), "[^a-z0-9]+", "-").Trim('-');

    public static string FormatMs(double ms) =>
        ms >= 10000 ? $"{ms / 1000:0.0} s" : ms >= 1000 ? $"{ms / 1000:0.00} s" : ms >= 10 ? $"{ms:0} ms" : $"{ms:0.0} ms";

    public static string FormatBytes(double b) =>
        b >= 1 << 30 ? $"{b / (1 << 30):0.0} GB" : b >= 1 << 20 ? $"{b / (1 << 20):0.0} MB" : b >= 1 << 10 ? $"{b / 1024:0} KB" : $"{b:0} B";

    /// <summary>Expands environment variables (%X%, $X, ${X}) and a leading ~.</summary>
    public static string ExpandEnv(string s)
    {
        s = Environment.ExpandEnvironmentVariables(s);
        s = Regex.Replace(s, @"\$\{?(\w+)\}?", m => Environment.GetEnvironmentVariable(m.Groups[1].Value) ?? m.Value);
        if (s.StartsWith('~')) s = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile) + s[1..];
        return s;
    }

    /// <summary>Very small glob: '*' and '?' are allowed in any path segment. Returns matches, newest version last.</summary>
    public static IEnumerable<string> Glob(string pattern)
    {
        pattern = pattern.Replace('\\', '/');
        if (!pattern.Contains('*') && !pattern.Contains('?'))
        {
            if (File.Exists(pattern)) yield return Path.GetFullPath(pattern);
            yield break;
        }
        var parts = pattern.Split('/');
        IEnumerable<string> current = new[] { parts[0].Length == 0 ? "/" : parts[0] + (parts[0].EndsWith(':') ? "/" : "") };
        for (int i = 1; i < parts.Length; i++)
        {
            var seg = parts[i];
            bool last = i == parts.Length - 1;
            var next = new List<string>();
            foreach (var dir in current)
            {
                if (!Directory.Exists(dir)) continue;
                if (seg.Contains('*') || seg.Contains('?'))
                {
                    try
                    {
                        var entries = last ? Directory.GetFiles(dir, seg) : Directory.GetDirectories(dir, seg);
                        next.AddRange(entries.OrderBy(e => e, NaturalComparer.Instance));
                    }
                    catch (IOException) { } catch (UnauthorizedAccessException) { }
                }
                else
                {
                    var p = Path.Combine(dir, seg);
                    if (last ? File.Exists(p) : Directory.Exists(p)) next.Add(p);
                }
            }
            current = next;
        }
        foreach (var c in current) yield return Path.GetFullPath(c);
    }
}

/// <summary>Orders "jdk-9" before "jdk-25" (numbers compared numerically).</summary>
sealed class NaturalComparer : IComparer<string>
{
    public static readonly NaturalComparer Instance = new();
    public int Compare(string? a, string? b)
    {
        var ra = Regex.Split(a ?? "", @"(\d+)");
        var rb = Regex.Split(b ?? "", @"(\d+)");
        for (int i = 0; i < Math.Min(ra.Length, rb.Length); i++)
        {
            int c = long.TryParse(ra[i], out var x) && long.TryParse(rb[i], out var y)
                ? x.CompareTo(y) : string.CompareOrdinal(ra[i], rb[i]);
            if (c != 0) return c;
        }
        return ra.Length.CompareTo(rb.Length);
    }
}

/// <summary>Coloured console output (falls back to plain text when redirected).</summary>
static class Log
{
    static readonly bool Color = !Console.IsOutputRedirected && Environment.GetEnvironmentVariable("NO_COLOR") == null;
    static string C(string code, string s) => Color ? $"\u001b[{code}m{s}\u001b[0m" : s;
    public static string Green(string s) => C("32", s);
    public static string Red(string s) => C("31", s);
    public static string Yellow(string s) => C("33", s);
    public static string Dim(string s) => C("2", s);
    public static string Bold(string s) => C("1", s);
    public static void Info(string s) => Console.WriteLine(s);

    /// <summary>In a terminal: shows what is running now (a line that the result then overwrites, and
    /// the terminal's title), so whoever is at the screen can tell which program owns a GUI window.</summary>
    public static void Running(string line, string title)
    {
        if (Console.IsOutputRedirected) return;
        Console.Write("\r" + line);
        try { Console.Title = "bench: " + title; } catch { /* no console title here */ }
    }

    public static void RunningDone()
    {
        if (Console.IsOutputRedirected) return;
        Console.Write("\r\u001b[2K");
        try { Console.Title = "bench"; } catch { }
    }
    public static void Warn(string s) => Console.Error.WriteLine(Yellow("warning: ") + s);
    public static void Error(string s) => Console.Error.WriteLine(Red("error: ") + s);
}
