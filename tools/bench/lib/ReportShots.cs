// ReportShots.cs - the GUI screenshots in the report (`bench shots` writes them, Shots.cs).
//
// Every results/shots/<label>/shots.json is read; the PNGs of the entries with status "ok" are
// copied to docs/shots/<label>/ (the folder is rebuilt each time, so removed shots disappear).
// The page gets them as data.shots (also in docs/data/results.json): one object per attempt with
// the shots.json fields plus
//   machine  the folder name under results/shots/ (the machine label as a slug)
//   image    the PNG's path relative to docs/index.html ("shots/<machine>/<file>"), or null
//   gui_tier 1 standard-library toolkit, 2 platform toolkit, 3 raw OS API, or null (GuiTier below;
//            notes that cover several OSes are read for the shot's OS)
//   toolkit_short  the toolkit's name for a caption, from the ui-window note of the same language,
//            variant and OS if there is one (it names the toolkit most plainly); the full note
//            stays in "toolkit"
// RESULTS.md gets a plain table with links.
using System.Text;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Bench;

static partial class Report
{
    sealed record ReportShot(string Machine, ShotEntry Entry, string? Image);

    static List<ReportShot> LoadShots()
    {
        var outDir = Path.Combine(Paths.Docs, "shots");
        try { if (Directory.Exists(outDir)) Directory.Delete(outDir, true); } catch (IOException e) { Log.Warn($"cannot clear docs/shots: {e.Message}"); }
        var list = new List<ReportShot>();
        if (!Directory.Exists(Paths.Shots)) return list;
        foreach (var dir in Directory.GetDirectories(Paths.Shots).OrderBy(d => d, StringComparer.Ordinal))
        {
            var machine = Path.GetFileName(dir);
            List<ShotEntry> entries;
            try { entries = ShotEntry.Load(Path.Combine(dir, "shots.json")); }
            catch (Exception e) { Log.Warn($"skipping {Paths.Rel(Path.Combine(dir, "shots.json"))}: {e.Message}"); continue; }
            foreach (var e in entries)
            {
                string? image = null;
                var src = Path.Combine(dir, e.File);
                if (e.Status == "ok" && e.File.Length > 0 && File.Exists(src))
                {
                    var dest = Path.Combine(outDir, machine, e.File);
                    Directory.CreateDirectory(Path.GetDirectoryName(dest)!);
                    File.Copy(src, dest, overwrite: true);
                    image = $"shots/{machine}/{e.File}";
                }
                list.Add(new ReportShot(machine, e, image));
            }
        }
        return list;
    }

    static JsonArray ShotsJson(List<ReportShot> shots, JsonObject reportCfg) => new(shots.Select(s =>
    {
        var e = s.Entry;
        var o = e.ToJson();
        o["machine"] = s.Machine;
        o["image"] = s.Image;
        // The ui-window note of the same language, variant and OS names the toolkit most plainly.
        var note = shots.FirstOrDefault(x => x.Entry.Task == "ui-window" && x.Entry.Lang == e.Lang && x.Entry.Variant == e.Variant
                                             && x.Entry.Os == e.Os && x.Entry.Toolkit.Length > 0)?.Entry.Toolkit ?? e.Toolkit;
        o["gui_tier"] = GuiTier(e.Toolkit.Length > 0 ? e.Toolkit : note, e.Os, e.VariantLabel, reportCfg);
        o["toolkit_short"] = ToolkitShort(note, e.Os);
        return (JsonNode)o;
    }).ToArray());

    static readonly Dictionary<string, string[]> OsWords = new()
    {
        ["windows"] = new[] { "Windows" }, ["darwin"] = new[] { "macOS", "Mac" }, ["linux"] = new[] { "Linux", "X11" },
    };
    // Toolkit names that identify an OS inside a list such as "Win32 DIB section / AppKit ... / Xlib XImage".
    static readonly Dictionary<string, string[]> OsToolkitWords = new()
    {
        ["windows"] = new[] { "Windows", "Win32", "WinSDK" }, ["darwin"] = new[] { "macOS", "AppKit", "Cocoa" }, ["linux"] = new[] { "Linux", "X11", "Xlib" },
    };

    /// <summary>Splits at the separators <paramref name="isSep"/> accepts, outside parentheses.</summary>
    static List<string> SplitTop(string body, Func<string, int, int> isSep)
    {
        var parts = new List<string>();
        int depth = 0, start = 0;
        for (int i = 0; i < body.Length; i++)
        {
            char c = body[i];
            if (c == '(') depth++;
            else if (c == ')') depth = Math.Max(0, depth - 1);
            else if (depth == 0 && isSep(body, i) is int len and > 0) { parts.Add(body[start..i].Trim()); start = i + len; i += len - 1; }
        }
        parts.Add(body[start..].Trim());
        parts.RemoveAll(c => c.Length == 0);
        return parts;
    }

    /// <summary>Toolkit notes often cover several OSes ("AppKit on macOS (tier 2); Win32 ... on
    /// Windows (tier 3); ..." or "Win32 DIB section / AppKit ... / Xlib XImage"): the part about
    /// <paramref name="os"/>, else the first clause. Clauses are split at ';' and '. ' outside
    /// parentheses (after a leading "GUI tier N ...:" label), then OS lists at ',' and ' / '.</summary>
    static string OsClause(string toolkit, string os)
    {
        var body = Regex.Replace(toolkit, @"^\s*(GUI )?tier \d[^:]*:\s*", "", RegexOptions.IgnoreCase);
        var clauses = SplitTop(body, (b, i) => b[i] == ';' || (b[i] == '.' && i + 1 < b.Length && b[i + 1] == ' ') ? 1 : 0);
        if (clauses.Count == 0) return "";
        var clause = clauses[0];
        if (clauses.Count > 1 && OsWords.TryGetValue(os, out var words))
            clause = clauses.FirstOrDefault(c => words.Any(w => Regex.IsMatch(c, $@"^{Regex.Escape(w)}\b[^:]{{0,12}}:")))
                     ?? clauses.FirstOrDefault(c => words.Any(w => c.Contains(w, StringComparison.Ordinal))) ?? clause;
        var parts = SplitTop(clause, (b, i) => b[i] == ',' ? 1 : string.CompareOrdinal(b, i, " / ", 0, 3) == 0 ? 3 : 0);
        bool Mentions(string part, string o) => OsToolkitWords[o].Any(w => Regex.IsMatch(part, $@"\b{Regex.Escape(w)}\b"));
        if (parts.Count > 1 && OsToolkitWords.ContainsKey(os) && parts.Count(p => OsToolkitWords.Keys.Any(o => Mentions(p, o))) >= 2)
            return parts.FirstOrDefault(p => Mentions(p, os)) ?? clause;
        return clause;
    }

    /// <summary>GUI tier for one OS: a "tier N" in the note's clause about that OS, else in a
    /// single-clause note, else config/report.json gui_tiers.keywords (also matched against the
    /// variant label, e.g. "AWT"), else the note's first "tier N".</summary>
    static int? GuiTier(string toolkit, string os, string variantLabel, JsonObject reportCfg)
    {
        if (toolkit.Length == 0 && variantLabel.Length == 0) return null;
        static int? TierIn(string s) { var m = Regex.Match(s, @"\btier ([123])\b", RegexOptions.IgnoreCase); return m.Success ? int.Parse(m.Groups[1].Value) : null; }
        var clause = OsClause(toolkit, os);
        var whole = Regex.Match(toolkit, @"^\s*(GUI )?tier ([123])\b", RegexOptions.IgnoreCase);
        bool multi = clause.Length < Regex.Replace(toolkit, @"^\s*(GUI )?tier \d[^:]*:\s*", "", RegexOptions.IgnoreCase).Trim().TrimEnd('.').Length - 2;
        var t = TierIn(clause) ?? (whole.Success ? int.Parse(whole.Groups[2].Value) : (int?)null) ?? (multi ? null : TierIn(toolkit));
        if (t != null) return t;
        var text = clause + " " + variantLabel;
        if (reportCfg["gui_tiers"]?["keywords"] is JsonObject kw)
            foreach (var (tier, words) in kw)
                if (int.TryParse(tier, out var n) && words is JsonArray a
                    && a.Any(w => w is JsonValue v && v.TryGetValue<string>(out var word) && text.Contains(word, StringComparison.OrdinalIgnoreCase)))
                    return n;
        return TierIn(toolkit);
    }

    /// <summary>The toolkit's name for a caption: "GUI tier 2: Windows Forms (net10.0-windows, ...)" -> "Windows Forms".</summary>
    static string ToolkitShort(string toolkit, string os)
    {
        var s = OsClause(toolkit, os);
        s = Regex.Replace(s, @"^(Windows|macOS|Mac|Linux|X11)\b[^:]{0,12}:\s*", "");
        while (Regex.IsMatch(s, @"\([^()]*\)")) s = Regex.Replace(s, @"\s*\([^()]*\)", "");
        var cut = s.IndexOfAny(new[] { ',', ':' });
        if (cut > 0) s = s[..cut];
        s = Regex.Replace(s, @"\s+(on (Windows|macOS|Linux)|instead of)\b.*$", "");
        s = Regex.Replace(s, @"^(shown with |a |an )+", "", RegexOptions.IgnoreCase).Trim().TrimEnd('.', '-', ' ');
        return Short(s, 48);
    }

    static string ShotsMarkdown(List<ReportShot> shots, List<TaskDef> tasks, List<LangDef> langs)
    {
        if (shots.Count == 0) return "";
        var taskOrder = tasks.Select((t, i) => (t.Id, i)).ToDictionary(x => x.Id, x => x.i);
        var langOrder = langs.Select((l, i) => (l.Id, i)).ToDictionary(x => x.Id, x => x.i);
        var sb = new StringBuilder();
        sb.AppendLine();
        sb.AppendLine("## GUI screenshots");
        sb.AppendLine();
        sb.AppendLine("Each GUI task's window, captured by `bench shots` (small inputs, the window held open with `BENCH_HOLD_MS`).");
        foreach (var g in shots.GroupBy(s => s.Machine))
        {
            sb.AppendLine();
            sb.AppendLine($"### {g.Key}");
            sb.AppendLine();
            sb.AppendLine("| Language | Variant | Task | Screenshot | Size | Captured | Toolkit |");
            sb.AppendLine("|---|---|---|---|---|---|---|");
            foreach (var s in g.OrderBy(s => langOrder.GetValueOrDefault(s.Entry.Lang, 999)).ThenBy(s => s.Entry.Variant)
                               .ThenBy(s => taskOrder.GetValueOrDefault(s.Entry.Task, 999)))
            {
                var e = s.Entry;
                var shot = s.Image != null ? $"[{e.File}]({s.Image})" : $"{e.Status}" + (e.Message.Length > 0 ? $": {Esc(Short(e.Message, 120))}" : "");
                var size = s.Image != null ? $"{e.Width}×{e.Height}" : "—";
                var date = e.Date == default ? "—" : e.Date.ToString("yyyy-MM-dd");
                sb.AppendLine($"| {Esc(e.LangName.Length > 0 ? e.LangName : e.Lang)} | {Esc(e.VariantLabel.Length > 0 ? e.VariantLabel : e.Variant)} | {e.Task} | {shot} | {size} | {date} | {Esc(Short(e.Toolkit, 120))} |");
            }
        }
        return sb.ToString();
    }

    static string Short(string s, int n) => s.Length <= n ? s : s[..(n - 1)] + "…";
}
