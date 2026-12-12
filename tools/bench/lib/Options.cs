// Options.cs - how many real GUI toolkits and web frameworks a language offers, from
// config/options.json and the saved results of one machine.
//
// An option is a named toolkit or framework (Windows Forms, Qt, ASP.NET Core, Django...) with a
// kind (first | basic | third | raw) and the lang.json variants that implement it. On a machine,
// its credit is the share of the area's tasks that one of those variants passed there (an ok saved
// result; nothing is counted from lang.json alone), so an option counts only once it is built and
// tested. Per language and area:
//
//   count  = sum over options of credit x kind_weight (first 1, basic 0.5, third 0.6, raw 0.2)
//   score  = "points" at that count (0, 50, 75, 90, 100 at 0-4; linear in between)
//   real   = whether a non-raw option has credit > 0 (without one, the area has "no option"
//            and the totals lose no_option_penalty points)
//
// Two views, as in the job scores: std counts first, basic and raw options only; libs counts all.
// The page shows the same numbers (hosts[].options in results.json) and recomputes nothing but
// the combination over the areas the reader ticks. METHODOLOGY.md, "GUI and web options".
using System.Globalization;
using System.Text;
using System.Text.Json.Nodes;

namespace Bench;

static class Options
{
    static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
    static double Num(JsonNode? n, double fallback = 0) => n is JsonValue v && v.TryGetValue<double>(out var d) ? d : fallback;

    public static JsonObject Load()
    {
        var file = Path.Combine(Paths.Config, "options.json");
        return File.Exists(file) ? Config.ReadJson(file).AsObject() : new JsonObject();
    }

    /// <summary>Area ids in config order ("gui", "web").</summary>
    public static List<string> Areas(JsonObject cfg) => (cfg["areas"] as JsonObject ?? new JsonObject()).Select(kv => kv.Key).ToList();

    /// <summary>The option area that a capability area id (desktop_gui, web_backend) maps to, or null.</summary>
    public static string? AreaForCapability(JsonObject cfg, string capability) =>
        (cfg["areas"] as JsonObject ?? new JsonObject()).FirstOrDefault(kv => kv.Value?["capability"]?.GetValue<string>() == capability).Key;

    public static double KindWeight(JsonObject cfg, string kind) => Num(cfg["kind_weight"]?[kind]);

    public static bool InStdView(string kind) => kind is "first" or "basic" or "raw";

    /// <summary>Area score 0-100 of a weighted count, from "points" (linear between the listed counts).</summary>
    public static double Points(JsonObject cfg, double count)
    {
        var pts = (cfg["points"] as JsonObject ?? new JsonObject())
            .Select(kv => (x: double.Parse(kv.Key, Inv), y: Num(kv.Value))).OrderBy(p => p.x).ToList();
        if (pts.Count == 0) return 0;
        if (count <= pts[0].x) return pts[0].y;
        for (int i = 1; i < pts.Count; i++)
            if (count <= pts[i].x)
                return pts[i - 1].y + (count - pts[i - 1].x) / (pts[i].x - pts[i - 1].x) * (pts[i].y - pts[i - 1].y);
        return pts[^1].y;
    }

    public sealed class Item
    {
        public string Name = "", Kind = "";
        public List<string> Variants = new();
        public int TasksOk, TasksTotal;
        public double Credit => TasksTotal == 0 ? 0 : (double)TasksOk / TasksTotal;
        /// <summary>The option can exist on this machine's OS (its platforms filter, and at least one
        /// of its variants is defined for the OS).</summary>
        public bool OnThisOs;
    }

    public sealed class AreaResult
    {
        public List<Item> Items = new();
        public double Count(JsonObject cfg, bool libs) => Items.Where(i => libs || InStdView(i.Kind)).Sum(i => i.Credit * KindWeight(cfg, i.Kind));
        public bool HasReal(bool libs) => Items.Any(i => i.Kind != "raw" && (libs || InStdView(i.Kind)) && i.Credit > 0);
    }

    /// <summary>Per language (with an entry in options.json) and area, the options and their credit on <paramref name="h"/>.</summary>
    public static Dictionary<string, Dictionary<string, AreaResult>> Compute(JsonObject cfg, HostResults h, List<LangDef> langs)
    {
        var res = new Dictionary<string, Dictionary<string, AreaResult>>();
        var areas = cfg["areas"] as JsonObject ?? new JsonObject();
        foreach (var l in langs)
        {
            if (cfg["languages"]?[l.Id] is not JsonObject lc) continue;
            var byArea = new Dictionary<string, AreaResult>();
            foreach (var (area, adef) in areas)
            {
                var tasks = (adef?["tasks"] as JsonArray ?? new JsonArray()).Select(t => t!.GetValue<string>()).ToList();
                var ar = new AreaResult();
                foreach (var o in (lc[area] as JsonArray ?? new JsonArray()).OfType<JsonObject>())
                {
                    var it = new Item
                    {
                        Name = o["name"]?.GetValue<string>() ?? "?",
                        Kind = o["kind"]?.GetValue<string>() ?? "third",
                        Variants = (o["variants"] as JsonArray ?? new JsonArray()).Select(v => v!.GetValue<string>()).ToList(),
                        TasksTotal = tasks.Count,
                    };
                    var plats = (o["platforms"] as JsonArray)?.Select(p => p!.GetValue<string>()).ToList();
                    bool osOk = plats == null || plats.Contains(h.Host.Os);
                    it.OnThisOs = osOk && Profiles.VariantsOn(l, h).Any(v => it.Variants.Contains(v.Id));
                    if (osOk)
                        it.TasksOk = tasks.Count(t => it.Variants.Any(v => h.Results.TryGetValue($"{l.Id}/{v}/{t}", out var e) && e.Status == "ok"));
                    ar.Items.Add(it);
                }
                byArea[area] = ar;
            }
            res[l.Id] = byArea;
        }
        return res;
    }

    /// <summary>The options sub-score of one language over <paramref name="areas"/> (mean of the area
    /// scores) and the penalty points for the areas without a real option. Null score = no areas.</summary>
    public static (double? score, double penalty, List<string> missing) Score(JsonObject cfg,
        Dictionary<string, Dictionary<string, AreaResult>> computed, string lang, IEnumerable<string> areas, bool libs)
    {
        var list = areas.ToList();
        if (list.Count == 0 || !computed.TryGetValue(lang, out var byArea)) return (null, 0, new());
        var scores = new List<double>();
        var missing = new List<string>();
        foreach (var a in list)
        {
            var ar = byArea.GetValueOrDefault(a) ?? new AreaResult();
            scores.Add(Points(cfg, ar.Count(cfg, libs)));
            if (!ar.HasReal(libs)) missing.Add(a);
        }
        return (scores.Average(), missing.Count * Num(cfg["no_option_penalty"]), missing);
    }

    /// <summary>hosts[].options in results.json: { lang: { area: { std, libs, std_score, libs_score,
    /// std_real, libs_real, items: [ {name, kind, ok, total, on_os} ] } } }.</summary>
    public static JsonObject ToJson(JsonObject cfg, HostResults h, List<LangDef> langs)
    {
        var computed = Compute(cfg, h, langs);
        static JsonNode R(double x) => Math.Round(x, 3);
        return new JsonObject(computed.Select(kv => new KeyValuePair<string, JsonNode?>(kv.Key, new JsonObject(kv.Value.Select(a =>
            new KeyValuePair<string, JsonNode?>(a.Key, new JsonObject
            {
                ["std"] = R(a.Value.Count(cfg, false)),
                ["libs"] = R(a.Value.Count(cfg, true)),
                ["std_score"] = R(Points(cfg, a.Value.Count(cfg, false))),
                ["libs_score"] = R(Points(cfg, a.Value.Count(cfg, true))),
                ["std_real"] = a.Value.HasReal(false),
                ["libs_real"] = a.Value.HasReal(true),
                ["items"] = new JsonArray(a.Value.Items.Select(i => (JsonNode)new JsonObject
                {
                    ["name"] = i.Name, ["kind"] = i.Kind, ["ok"] = i.TasksOk, ["total"] = i.TasksTotal, ["on_os"] = i.OnThisOs,
                }).ToArray()),
            }))))));
    }

    /// <summary>RESULTS.md: the options of every language on every machine.</summary>
    public static void AppendMarkdown(StringBuilder sb, JsonObject cfg, List<HostResults> hosts, List<LangDef> langs)
    {
        if (cfg["languages"] is not JsonObject) return;
        var areas = cfg["areas"] as JsonObject ?? new JsonObject();
        var kindLabel = new Dictionary<string, string> { ["first"] = "first-party", ["basic"] = "first-party, basic", ["third"] = "third-party", ["raw"] = "raw OS API / sockets" };
        sb.AppendLine("## GUI and web options");
        sb.AppendLine();
        sb.AppendLine("How many real ways a language gives you to build a desktop GUI or a web server, counted from passing results only (config/options.json). " +
                      $"Weights: first-party {KindWeight(cfg, "first"):0.##}, first-party basic HTTP server {KindWeight(cfg, "basic"):0.##}, third-party {KindWeight(cfg, "third"):0.##}, " +
                      $"raw OS API or hand-written HTTP {KindWeight(cfg, "raw"):0.##}; each times the share of the area's tasks the option passed on that machine. " +
                      "Score = " + string.Join(", ", (cfg["points"] as JsonObject ?? new JsonObject()).Select(kv => $"{kv.Key} → {Num(kv.Value):0}")) +
                      $" (linear in between). A needed area with no option but raw ones costs {Num(cfg["no_option_penalty"]):0} points off the total. " +
                      "The std count uses first-party and raw options only, the libs count all of them.");
        sb.AppendLine();
        foreach (var h in hosts)
        {
            var comp = Compute(cfg, h, langs);
            sb.AppendLine($"### Options on `{h.Label}`");
            sb.AppendLine();
            sb.AppendLine("| Language | " + string.Join(" | ", areas.Select(a => $"{a.Value?["label"]} (std / libs → score)")) + " | " +
                          string.Join(" | ", areas.Select(a => $"{a.Value?["label"]} options")) + " |");
            sb.AppendLine("|---|" + string.Concat(areas.Select(_ => "---:|")) + string.Concat(areas.Select(_ => "---|")));
            foreach (var l in langs.Where(l => comp.ContainsKey(l.Id)))
            {
                var byArea = comp[l.Id];
                string Counts(string a) { var ar = byArea.GetValueOrDefault(a) ?? new AreaResult(); var c = ar.Count(cfg, true);
                    return $"{ar.Count(cfg, false):0.##} / {c:0.##} → {Points(cfg, c):0}" + (ar.HasReal(true) ? "" : " **none**"); }
                string Items(string a) => string.Join("; ", (byArea.GetValueOrDefault(a)?.Items ?? new()).Where(i => i.OnThisOs || i.TasksOk > 0)
                    .Select(i => $"{i.Name} ({kindLabel.GetValueOrDefault(i.Kind, i.Kind)}, {i.TasksOk}/{i.TasksTotal})"));
                sb.AppendLine($"| {l.Name} | " + string.Join(" | ", areas.Select(a => Counts(a.Key))) + " | " + string.Join(" | ", areas.Select(a => Items(a.Key))) + " |");
            }
            sb.AppendLine();
        }
    }
}
