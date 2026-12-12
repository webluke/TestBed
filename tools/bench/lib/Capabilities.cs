// Capabilities.cs - the non-benchmark scores: what a language is practical for (config/capabilities.json)
// and how big and well documented its ecosystem is (config/ecosystem.json).
//
// The interactive page recomputes the same numbers in JavaScript (template.html, "Capabilities" and
// "Ecosystem" sections) so the reader can change which areas their project needs. Keep the formulas
// in both places in step; METHODOLOGY.md describes them.
using System.Globalization;
using System.Text;
using System.Text.Json.Nodes;

namespace Bench;

static class Capabilities
{
    static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

    static double Num(JsonNode? n, double fallback = 0) =>
        n is JsonValue v && v.TryGetValue<double>(out var d) ? d : fallback;

    /// <summary>Score 0..1 of one capability level: config "level_scores" (0, 25, 60, 100 by default,
    /// steeper than level/3 so a first-choice language stands out), or level/3 without that table.</summary>
    public static double LevelScore(JsonObject caps, double level)
    {
        var table = caps["level_scores"];
        int lo = (int)Math.Floor(level), hi = (int)Math.Ceiling(level);
        double At(int x) => table?[x.ToString(Inv)] is JsonValue v && v.TryGetValue<double>(out var d) ? d / 100 : x / 3.0;
        return lo == hi ? At(lo) : At(lo) + (level - lo) * (At(hi) - At(lo));
    }

    /// <summary>0-100: 75% from the areas the project needs (LevelScore), 25% from standard-library features.</summary>
    public static double? CapabilityScore(JsonObject caps, string langId)
    {
        var l = caps["languages"]?[langId];
        if (l == null) return null;
        var needed = caps["areas"]!.AsArray().Where(a => a!["needed"]?.GetValue<bool>() == true).Select(a => a!["id"]!.GetValue<string>()).ToList();
        var areas = needed.Count == 0 ? 0 : needed.Average(id => LevelScore(caps, Num(l["areas"]?[id])));
        var feats = caps["stdlib_features"]!.AsArray().Select(f => f!["id"]!.GetValue<string>()).ToList();
        var std = feats.Count == 0 ? 0 : feats.Average(id => Num(l["stdlib"]?[id]));
        return 100 * (0.75 * areas + 0.25 * std);
    }

    /// <summary>Hours of extra work for the needed areas the language is weak in, plus missing stdlib features.</summary>
    public static (double areaHours, double stdlibHours) GapHours(JsonObject caps, string langId)
    {
        var l = caps["languages"]?[langId];
        if (l == null) return (0, 0);
        var factor = caps["gap_factor"]!.AsObject();
        double areaHours = 0, stdHours = 0;
        foreach (var a in caps["areas"]!.AsArray())
        {
            if (a!["needed"]?.GetValue<bool>() != true) continue;
            var level = (int)Num(l["areas"]?[a!["id"]!.GetValue<string>()]);
            areaHours += Num(factor[level.ToString(Inv)], 1) * Num(a["gap_hours"]);
        }
        foreach (var f in caps["stdlib_features"]!.AsArray())
            stdHours += (1 - Num(l["stdlib"]?[f!["id"]!.GetValue<string>()])) * Num(f!["gap_hours"]);
        return (areaHours, stdHours);
    }

    static double LogScale(double x, double max) => max <= 0 || x <= 0 ? 0 : 100 * Math.Log(1 + x) / Math.Log(1 + max);

    /// <summary>Ecosystem sub-scores (0-100 each) and the weighted total, from config/ecosystem.json.</summary>
    public static Dictionary<string, double>? EcosystemScores(JsonObject eco, string langId)
    {
        var all = eco["languages"]!.AsObject();
        if (all[langId] is not JsonObject l) return null;
        double Max(string k) => all.Select(kv => Num(kv.Value?[k])).DefaultIfEmpty(0).Max();
        var s = new Dictionary<string, double>
        {
            ["popularity"] = (LogScale(Num(l["so_used_pct"]), Max("so_used_pct")) + LogScale(Num(l["tiobe_pct"]), Max("tiobe_pct"))) / 2,
            ["knowledge"] = (LogScale(Num(l["so_questions"]), Max("so_questions")) + LogScale(Num(l["github_repos"]), Max("github_repos"))) / 2,
            ["docs"] = 100 * (Num(l["docs"]) + Num(l["learning"]) + Num(l["tooling"])) / 15,
            ["sentiment"] = Max("so_admired_pct") > 0 ? 100 * Num(l["so_admired_pct"]) / Max("so_admired_pct") : 0,
        };
        var w = eco["weights"]!.AsObject();
        double acc = 0, sum = 0;
        foreach (var (k, v) in s) { var wk = Num(w[k]); acc += wk * v; sum += wk; }
        s["total"] = sum > 0 ? acc / sum : 0;
        return s;
    }

    /// <summary>Estimated developers who used the language in the last year: survey share x world developer population.</summary>
    public static double? EstimatedDevelopers(JsonObject eco, string langId)
    {
        var pct = eco["languages"]?[langId]?["so_used_pct"];
        return pct == null ? null : Num(pct) / 100 * Num(eco["world_developers_millions"]) * 1e6;
    }

    public static void AppendMarkdown(StringBuilder sb, List<LangDef> langs, JsonObject costs, JsonObject caps, JsonObject eco)
    {
        var areas = caps["areas"]!.AsArray().Select(a => a!.AsObject()).ToList();
        var feats = caps["stdlib_features"]!.AsArray().Select(f => f!.AsObject()).ToList();
        var needed = areas.Where(a => a["needed"]?.GetValue<bool>() == true).Select(a => a["label"]!.GetValue<string>());
        string Lvl(double v) => v switch { >= 3 => "●●●", >= 2 => "●●○", >= 1 => "●○○", _ => "○○○" };
        string Part(double v) => v >= 1 ? "✓" : v > 0 ? "½" : "—";

        sb.AppendLine("## Capabilities: what each language is practical for");
        sb.AppendLine();
        sb.AppendLine("Editorial levels from [config/capabilities.json](../config/capabilities.json): ●●● first-class (standard library or vendor SDK), " +
                      "●●○ solid third-party ecosystem, ●○○ possible but awkward, ○○○ not practical. " +
                      $"The capability score and gap cost assume a project that needs: **{string.Join(", ", needed)}** (change `needed` in the file, or use the page).");
        sb.AppendLine();
        sb.AppendLine("| Language | " + string.Join(" | ", areas.Select(a => a["label"]!.GetValue<string>())) + " | Score | Gap cost |");
        sb.AppendLine("|---|" + string.Concat(areas.Select(_ => ":---:|")) + "---:|---:|");
        var rows = langs.Where(l => caps["languages"]?[l.Id] != null)
            .Select(l => (l, score: CapabilityScore(caps, l.Id) ?? 0, gap: GapHours(caps, l.Id)))
            .OrderByDescending(x => x.score);
        foreach (var (l, score, gap) in rows)
        {
            var c = caps["languages"]![l.Id]!;
            var rate = Num(costs["developer"]?["hourly_rate"]?[l.Id], Num(costs["developer"]?["hourly_rate_default"], 70));
            sb.AppendLine($"| {l.Name} | " + string.Join(" | ", areas.Select(a => Lvl(Num(c["areas"]?[a["id"]!.GetValue<string>()])))) +
                          $" | {score:0} | {Costs.Money((gap.areaHours + gap.stdlibHours) * rate)} |");
        }
        sb.AppendLine();
        sb.AppendLine("Gap cost = Σ over needed areas (gap factor for the level × hours) + Σ over standard-library features (missing share × hours), " +
                      "at the language's hourly rate from `config/costs.json`. It is a rough price for working around a weakness: integrating and vetting third-party code, " +
                      "or bringing in a second language and team for that part of the product.");
        sb.AppendLine();
        sb.AppendLine("### Standard-library features");
        sb.AppendLine();
        sb.AppendLine("| Language | " + string.Join(" | ", feats.Select(f => f["label"]!.GetValue<string>())) + " |");
        sb.AppendLine("|---|" + string.Concat(feats.Select(_ => ":---:|")));
        foreach (var l in langs.Where(l => caps["languages"]?[l.Id] != null))
        {
            var c = caps["languages"]![l.Id]!;
            sb.AppendLine($"| {l.Name} | " + string.Join(" | ", feats.Select(f =>
            {
                var id = f["id"]!.GetValue<string>();
                return Part(Num(c["stdlib"]?[id])) + (c["stdlib_packages"]?[id] is JsonNode pk ? $" <sup title=\"{pk.GetValue<string>().Replace("\"", "'")}\">pkg</sup>" : "");
            })) + " |");
        }
        sb.AppendLine();
        sb.AppendLine("✓ first-party on every OS, ½ partial or some OSes/runtimes only, — needs third-party code. **pkg** = provided by a first-party package: " +
                      "one published by the organization that develops the language (Microsoft, JetBrains, the Rust project, Apple, the Deno team), installed separately:");
        sb.AppendLine();
        foreach (var l in langs.Where(l => caps["languages"]?[l.Id]?["stdlib_packages"] is JsonObject))
            sb.AppendLine($"- {l.Name}: " + string.Join("; ", caps["languages"]![l.Id]!["stdlib_packages"]!.AsObject()
                .Select(kv => $"{feats.FirstOrDefault(f => f["id"]!.GetValue<string>() == kv.Key)?["label"]?.GetValue<string>() ?? kv.Key}: {kv.Value!.GetValue<string>()}")));
        sb.AppendLine();

        sb.AppendLine("## Ecosystem: developers, documentation and training material");
        sb.AppendLine();
        sb.AppendLine($"From [config/ecosystem.json](../config/ecosystem.json) (as of {eco["as_of"]}). Estimated developers = Stack Overflow survey share × " +
                      $"{Num(eco["world_developers_millions"]):0.#} M developers worldwide (SlashData): a rough order of magnitude, since survey respondents lean towards web development. " +
                      "Questions and repositories also stand in for how much training data an AI model has seen for the language.");
        sb.AppendLine();
        sb.AppendLine("| Language | Used (SO 2026) | Est. developers | Admired | TIOBE | SO questions | GitHub repos (≥10★) | Docs / learning / tooling | Ecosystem score |");
        sb.AppendLine("|---|---:|---:|---:|---:|---:|---:|:---:|---:|");
        foreach (var (l, s) in langs.Select(l => (l, s: EcosystemScores(eco, l.Id))).Where(x => x.s != null).OrderByDescending(x => x.s!["total"]))
        {
            var e = eco["languages"]![l.Id]!;
            var dev = EstimatedDevelopers(eco, l.Id);
            sb.AppendLine($"| {l.Name} | {Num(e["so_used_pct"]):0.0}% | {(dev.HasValue ? (dev.Value / 1e6).ToString("0.0", Inv) + " M" : "—")} | {Num(e["so_admired_pct"]):0}% | " +
                          $"#{Num(e["tiobe_rank"]):0} ({Num(e["tiobe_pct"]):0.00}%) | {Num(e["so_questions"]):N0} | {Num(e["github_repos"]):N0} | " +
                          $"{Num(e["docs"]):0}/{Num(e["learning"]):0}/{Num(e["tooling"]):0} | {s!["total"]:0} |");
        }
        sb.AppendLine();
        sb.AppendLine("Score = weighted mean of popularity (log-scaled survey share and TIOBE rating), knowledge base (log-scaled Stack Overflow questions and GitHub repositories), " +
                      "documentation (editorial 1–5 ratings for official docs, learning material and tooling) and sentiment (\"admired\" share). Sources: " +
                      string.Join(", ", eco["sources"]!.AsArray().Select(x => $"[{x!["name"]}]({x["url"]})")) + ".");
        sb.AppendLine();
    }
}
