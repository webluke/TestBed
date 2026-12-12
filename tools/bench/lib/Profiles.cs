// Profiles.cs - use-case profiles (config/profiles.json): "which language fits this kind of job?"
//
// Each profile names the tasks that matter for a job (with weights), how much each metric counts,
// the capability areas the job requires and an ecosystem weight. For every machine and every
// language the report computes two scores per profile:
//
//   std   first-party only: the language's rows without third-party packages (the standard library plus
//         packages published by the language's own organization, "first_party" in lang.json)
//   libs  with common libraries: all of the language's rows, third-party variants included
//
// Scoring (same machinery as the composite score, restricted to the profile; METHODOLOGY.md):
//   1. For each task, "best" is the lowest value of each metric among ALL results on the machine
//      (every language and variant), so both views share one scale.
//   2. Per language and task, pick the language's best row in the view: the row with the highest
//      task score = weighted geometric mean (profile metric weights) of 100 × best ÷ value over
//      speed, cpu, memory, artifact and code size. So a language is judged at its best toolchain
//      per task, and in the libs view a third-party variant wins a task only if it scores higher.
//   3. Metric score = weighted geometric mean (profile task weights) over the picked rows.
//      Start-up = the best hello row's 100 × best ÷ wall time, whatever the profile's tasks.
//   4. coverage     = 100 × Σ task weight × coverage ÷ Σ task weight, where coverage (per machine,
//                     Coverage below) is 0 when the task is not implemented for the machine's OS or
//                     the latest saved result here is unsupported/todo, else 1, or platforms ÷ 3 for
//                     a task that works on some OSes only (the best of the language's variants that
//                     have results on the machine; libs: third-party variants included, so a task
//                     only a third-party variant can do counts as covered)
//      capabilities = 100 × mean(level score) over the profile's required areas (capabilities.json
//                     level_scores: 0, 25, 60, 100 for levels 0-3)
//      options      = mean over the required areas that have options (desktop_gui -> gui,
//                     web_backend -> web) of the GUI/web options score (Options.cs; std view counts
//                     first-party and raw options only); an area with no option but raw ones costs
//                     options.json no_option_penalty points off the total (step 5)
//      dependencies = 100 ÷ (1 + distinct third-party packages of the picked rows); 100 in std
//      ecosystem    = the language's ecosystem score (config/ecosystem.json)
//   5. Total = weighted average of the available sub-scores (profile weights; coverage,
//      capabilities and dependencies default to profiles.json "defaults").
//   6. Totals are withheld (METHODOLOGY.md "Use-case profiles"):
//      not-measured  a task with weight in the profile has no ok result on this machine from any
//                    language: nobody gets a total (Missing = those tasks), so no ranking stands
//                    on the leftover tasks;
//      incomplete    the language claims a weighted task (coverage > 0 above) but has no ok row
//                    for it in this view: its total is withheld (Missing = those tasks) instead of
//                    dropping the task from its mean;
//      no-results    no passing task of the profile at all.
//      A task the language does not claim only lowers coverage.
using System.Text.Json.Nodes;

namespace Bench;

static class Profiles
{
    public static readonly string[] PerfMetrics = { "speed", "cpu", "memory", "artifact", "code_size" };

    public static JsonObject Load()
    {
        var file = Path.Combine(Paths.Config, "profiles.json");
        return File.Exists(file) ? Config.ReadJson(file).AsObject() : new JsonObject { ["profiles"] = new JsonArray() };
    }

    public static IEnumerable<JsonObject> List(JsonObject cfg) => (cfg["profiles"] as JsonArray ?? new JsonArray()).OfType<JsonObject>();

    public static string Id(JsonObject p) => p["id"]?.GetValue<string>() ?? "";
    public static string Name(JsonObject p) => p["name"]?.GetValue<string>() ?? Id(p);

    static double Num(JsonNode? n, double fallback = 0) => n is JsonValue v && v.TryGetValue<double>(out var d) ? d : fallback;

    /// <summary>One language's score in one profile and view.</summary>
    public sealed class Score
    {
        public string Lang = "";
        public double? Total;
        public Dictionary<string, double?> Parts = new();
        public Dictionary<string, string> Picks = new();   // task -> variant id that was used
        public List<string> ThirdParty = new();
        /// <summary>Short names of the libraries behind the picked third-party rows, for display.</summary>
        public List<string> Libs = new();
        /// <summary>ok (has a total) | not-measured | incomplete | no-results (see the header, step 6).</summary>
        public string Status = "ok";
        /// <summary>not-measured: the profile's tasks without an ok result on the machine;
        /// incomplete: this language's claimed tasks without an ok row of its own.</summary>
        public List<string> Missing = new();
        /// <summary>Required option areas (gui, web) with no passing option but raw ones in this view;
        /// each costs options.json no_option_penalty points off the total.</summary>
        public List<string> NoOption = new();
    }

    /// <summary>Tasks with an ok result on the machine (any language, any variant).</summary>
    public static HashSet<string> MeasuredTasks(HostResults h) =>
        h.Results.Values.Where(e => e.Status == "ok").Select(e => e.Task).ToHashSet();

    /// <summary>The profile's weighted tasks (defined ones only), in profiles.json order.</summary>
    public static List<(string task, double w)> TaskWeights(JsonObject profile, List<TaskDef> tasks)
    {
        var taskIds = tasks.Select(t => t.Id).ToHashSet();
        return (profile["tasks"] as JsonObject ?? new JsonObject())
            .Select(kv => (task: kv.Key, w: Num(kv.Value))).Where(x => x.w > 0 && taskIds.Contains(x.task)).ToList();
    }

    /// <summary>The profile's weighted tasks that have no ok result on this machine. Non-empty =
    /// the profile is "not measured" here and no language gets a total.</summary>
    public static List<string> Unmeasured(JsonObject profile, HostResults h, List<TaskDef> tasks)
    {
        var measured = MeasuredTasks(h);
        return TaskWeights(profile, tasks).Select(x => x.task).Where(t => !measured.Contains(t)).ToList();
    }

    /// <summary>The language's variants that exist on the machine's OS and architecture.</summary>
    public static List<VariantDef> VariantsOn(LangDef l, HostResults h) => l.Variants
        .Where(v => (v.Platforms.Count == 0 || v.Platforms.Contains(h.Host.Os)) && (v.Arch.Count == 0 || h.Host.Arch.Length == 0 || v.Arch.Contains(h.Host.Arch)))
        .ToList();

    /// <summary>How much of <paramref name="task"/> one variant covers on this machine, 0..1:
    /// 0 when the variant does not run the task, lang.json does not implement it for the machine's
    /// OS, or the latest saved result here is unsupported/todo (lang.json may be newer than the
    /// result, but the result wins until a newer ok replaces it); otherwise 1, or platforms ÷ 3
    /// for a task implemented on some OSes only. <paramref name="v"/> null = language level.</summary>
    public static double Coverage(LangDef l, VariantDef? v, string task, HostResults h)
    {
        if (v != null && !v.RunsTask(task)) return 0;
        var st = l.TaskStatus(task, h.Host.Os, v);
        if (st.Status != "implemented") return 0;
        var latest = v != null
            ? h.Results.GetValueOrDefault($"{l.Id}/{v.Id}/{task}")
            : h.Results.Values.Where(e => e.Lang == l.Id && e.Task == task).MaxBy(e => e.At);
        if (latest?.Status is "unsupported" or "todo") return 0;
        return st.Platforms.Count > 0 ? Math.Min(1, st.Platforms.Count / 3.0) : 1;
    }

    /// <summary>Scores every language with results on <paramref name="h"/>, best first (languages
    /// without a total last). <paramref name="libs"/> = the "with common libraries" view.</summary>
    public static List<Score> Rank(JsonObject cfg, JsonObject profile, bool libs, HostResults h, List<TaskDef> tasks,
        List<LangDef> langs, JsonObject caps, JsonObject eco, JsonObject? optionsCfg = null)
    {
        var tw = TaskWeights(profile, tasks);
        var unmeasured = Unmeasured(profile, h, tasks);
        var mw = PerfMetrics.Append("startup").ToDictionary(m => m, m => Num(profile["metrics"]?[m]));
        var defaults = cfg["defaults"] as JsonObject;
        double W(string key) => Num(profile[key], Num(defaults?[key]));
        var langById = langs.ToDictionary(l => l.Id);
        var optCfg = optionsCfg ?? Options.Load();
        var optComputed = Options.Compute(optCfg, h, langs);

        // Metric value of one result (lower is better), null when not available.
        double? Value(ResultEntry e, string metric)
        {
            double? M(string k) => e.Summary.TryGetValue(k, out var s) && s.Median > 0 ? s.Median : null;
            switch (metric)
            {
                case "speed": return M("wall_ms");
                case "cpu": return M("cpu_ms");
                case "memory": return M("peak_rss_kb");
                case "artifact": return e.ArtifactBytes > 0 ? e.ArtifactBytes : null;
                case "code_size":
                    if (!langById.TryGetValue(e.Lang, out var l)) return null;
                    var v = l.Variants.FirstOrDefault(x => x.Id == e.Variant);
                    var c = (v != null ? CodeStats.ForVariant(l, v, e.Task) : null) ?? CodeStats.For(l, e.Task);
                    return c?.CodeLines > 0 ? c.CodeLines : null;
                default: return null;
            }
        }

        var ok = h.Results.Values.Where(e => e.Status == "ok").ToList();
        var best = new Dictionary<(string, string), double>();
        foreach (var g in ok.GroupBy(e => e.Task))
            foreach (var m in PerfMetrics)
            {
                var vals = g.Select(e => Value(e, m)).Where(v => v.HasValue).Select(v => v!.Value).ToList();
                if (vals.Count > 0) best[(g.Key, m)] = vals.Min();
            }
        double? Ratio(ResultEntry e, string m) => Value(e, m) is double v && best.TryGetValue((e.Task, m), out var b) ? b / v : null;

        static double? WGeo(IEnumerable<(double? r, double w)> xs)
        {
            var list = xs.Where(x => x.r is > 0 && x.w > 0).ToList();
            var sw = list.Sum(x => x.w);
            return sw > 0 ? Math.Exp(list.Sum(x => x.w * Math.Log(x.r!.Value)) / sw) : null;
        }

        var scores = new List<Score>();
        foreach (var l in langs)
        {
            bool ThirdPartyRow(string variant) => l.ThirdParty.Count > 0 || l.Variants.Any(v => v.Id == variant && v.ThirdParty.Count > 0);
            var mine = ok.Where(e => e.Lang == l.Id && (libs || !ThirdPartyRow(e.Variant))).ToList();
            bool hasResults = h.Results.Values.Any(e => e.Lang == l.Id && e.Status is not ("missing-toolchain" or "no-display" or "unsupported" or "todo"));
            if (!hasResults) continue;
            var s = new Score { Lang = l.Id };

            // Step 2: the best row per profile task.
            var picked = new Dictionary<string, ResultEntry>();
            foreach (var (task, _) in tw)
            {
                var pick = mine.Where(e => e.Task == task)
                    .Select(e => (e, score: WGeo(PerfMetrics.Select(m => (Ratio(e, m), mw[m]))) ?? 0))
                    .OrderByDescending(x => x.score).ThenBy(x => ThirdPartyRow(x.e.Variant)).ThenBy(x => x.e.Variant, StringComparer.Ordinal)
                    .Select(x => x.e).FirstOrDefault();
                if (pick != null) { picked[task] = pick; s.Picks[task] = pick.Variant; }
            }

            // Step 3: metric scores.
            foreach (var m in PerfMetrics)
                s.Parts[m] = WGeo(tw.Where(x => picked.ContainsKey(x.task)).Select(x => (Ratio(picked[x.task], m), x.w))) * 100;
            var hello = mine.Where(e => e.Task == "hello").Select(e => Ratio(e, "speed")).Where(r => r.HasValue).DefaultIfEmpty(null).Max();
            s.Parts["startup"] = hello * 100;

            // Step 4: language-level sub-scores.
            // Variants of this view that ran on this machine (std: no third-party variants). A variant
            // with no result here (a non-default toolchain never run on it) does not lend coverage;
            // with none at all, the language-level status and its latest result here decide.
            var viewVariants = VariantsOn(l, h).Where(v => (libs || v.ThirdParty.Count == 0)
                && h.Results.Values.Any(e => e.Lang == l.Id && e.Variant == v.Id)).ToList();
            double Coverage(string task) => viewVariants.Count == 0 ? Profiles.Coverage(l, null, task, h) : viewVariants.Max(v => Profiles.Coverage(l, v, task, h));
            var twSum = tw.Sum(x => x.w);
            s.Parts["coverage"] = twSum > 0 ? 100 * tw.Sum(x => x.w * Coverage(x.task)) / twSum : null;
            var req = (profile["requires"] as JsonArray ?? new JsonArray()).Select(a => a!.GetValue<string>()).ToList();
            var lc = caps["languages"]?[l.Id];
            s.Parts["capabilities"] = req.Count > 0 && lc != null ? 100 * req.Average(a => Capabilities.LevelScore(caps, Num(lc["areas"]?[a]))) : null;
            // GUI and web options (options.json) for the required areas that have one (desktop_gui, web_backend).
            var optAreas = req.Select(a => Options.AreaForCapability(optCfg, a)).OfType<string>().ToList();
            var (optScore, optPenalty, optMissing) = Options.Score(optCfg, optComputed, l.Id, optAreas, libs);
            s.Parts["options"] = optScore;
            s.NoOption = optMissing;
            s.ThirdParty = l.ThirdParty.Concat(picked.Values.SelectMany(e => l.Variants.Where(v => v.Id == e.Variant).SelectMany(v => v.ThirdParty)))
                .Distinct().Order(StringComparer.Ordinal).ToList();
            s.Parts["dependencies"] = 100.0 / (1 + s.ThirdParty.Count);
            // The libraries a reader would name ("axum + tokio"), from the picked variants' labels;
            // ThirdParty above is the full list, transitive packages included, and is what is scored.
            s.Libs = picked.Values.Select(e => l.Variants.FirstOrDefault(v => v.Id == e.Variant))
                .Where(v => v != null && v.ThirdParty.Count > 0).Select(v => ShortLibs(v!.Label))
                .Concat(l.ThirdParty.Count > 0 ? [string.Join(" + ", l.ThirdParty.Select(ShortLibs))] : [])
                .Where(x => x.Length > 0).Distinct().ToList();
            s.Parts["ecosystem"] = Capabilities.EcosystemScores(eco, l.Id)?["total"];

            // Step 6: a total only when every weighted task is measured here and the language
            // has an ok row for every one of them it claims.
            var incomplete = tw.Where(x => !picked.ContainsKey(x.task) && Coverage(x.task) > 0).Select(x => x.task).ToList();
            if (unmeasured.Count > 0) { s.Status = "not-measured"; s.Missing = unmeasured; }
            else if (incomplete.Count > 0) { s.Status = "incomplete"; s.Missing = incomplete; }
            else if (picked.Count == 0) s.Status = "no-results";
            else
            {
                // Step 5: weighted average of what is available.
                double acc = 0, wsum = 0;
                foreach (var (k, v) in s.Parts)
                {
                    double w = k switch { "coverage" or "capabilities" or "options" or "dependencies" or "ecosystem" => W(k), _ => mw[k] };
                    if (w > 0 && v.HasValue) { acc += w * v.Value; wsum += w; }
                }
                s.Total = wsum > 0 ? Math.Max(0, acc / wsum - optPenalty) : null;
                if (s.Total == null) s.Status = "no-results";
            }
            scores.Add(s);
        }
        return scores.OrderByDescending(x => x.Total ?? -1).ThenBy(x => langById[x.Lang].Order).ToList();
    }

    /// <summary>"serde_json 1.0.157 + csv 1.4.0 (last release over a year ago), cargo --release" ->
    /// "serde_json + csv": the part before the first top-level comma, without brackets or versions.</summary>
    public static string ShortLibs(string label)
    {
        var sb = new System.Text.StringBuilder();
        int depth = 0;
        foreach (var c in label)
        {
            if (c == '(') depth++;
            else if (c == ')') depth = Math.Max(0, depth - 1);
            else if (depth == 0) { if (c == ',') break; sb.Append(c); }
        }
        var s = System.Text.RegularExpressions.Regex.Replace(sb.ToString(), @"(?<=\S)[ @]v?\d+(\.\d+)+[\w.+-]*", "");
        return System.Text.RegularExpressions.Regex.Replace(s, @"\s+", " ").Trim();
    }

    /// <summary>Profile scores of one machine for results.json:
    /// { "&lt;profile&gt;": { "unmeasured": [tasks], "std": [ {lang, total, status, missing, parts, picks, third_party} ... ], "libs": [...] } }.</summary>
    public static JsonObject ToJson(JsonObject cfg, HostResults h, List<TaskDef> tasks, List<LangDef> langs, JsonObject caps, JsonObject eco)
    {
        static JsonNode? R(double? x) => x.HasValue ? Math.Round(x.Value, 2) : null;
        JsonArray View(JsonObject p, bool libs) => new(Rank(cfg, p, libs, h, tasks, langs, caps, eco).Select(s => (JsonNode)new JsonObject
        {
            ["lang"] = s.Lang,
            ["total"] = R(s.Total),
            ["parts"] = new JsonObject(s.Parts.Select(kv => new KeyValuePair<string, JsonNode?>(kv.Key, R(kv.Value)))),
            ["picks"] = new JsonObject(s.Picks.Select(kv => new KeyValuePair<string, JsonNode?>(kv.Key, kv.Value))),
            ["third_party"] = new JsonArray(s.ThirdParty.Select(x => (JsonNode)x).ToArray()),
            ["libs"] = new JsonArray(s.Libs.Select(x => (JsonNode)x).ToArray()),
            ["status"] = s.Status,
            ["missing"] = new JsonArray(s.Missing.Select(x => (JsonNode)x).ToArray()),
            ["no_option"] = new JsonArray(s.NoOption.Select(x => (JsonNode)x).ToArray()),
        }).ToArray());
        return new JsonObject(List(cfg).Select(p => new KeyValuePair<string, JsonNode?>(Id(p), new JsonObject
        {
            // Tasks with weight here that have no ok result on this machine: non-empty = "not measured".
            ["unmeasured"] = new JsonArray(Unmeasured(p, h, tasks).Select(x => (JsonNode)x).ToArray()),
            ["std"] = View(p, false),
            ["libs"] = View(p, true),
        })));
    }
}
