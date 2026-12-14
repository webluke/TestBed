// Report.cs - turns results/runs/**/*.json into the static site in docs/:
//
//   docs/index.html          interactive page (GitHub Pages ready; no server, no CDN, data embedded)
//   docs/RESULTS.md          the same numbers as Markdown tables (readable on GitHub directly)
//   docs/data/results.json   merged data for anyone who wants to build their own charts
//   docs/shots/<label>/*.png  GUI screenshots from results/shots/ (`bench shots`, see ReportShots.cs)
//
// Merging: results are grouped by machine label. For each (language, variant, task) the most
// recent result wins, so you can re-run a single language and regenerate the report.
// The page itself is tools/bench/report/template.html; this file only injects the data.
using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Bench;

sealed class HostResults
{
    public string Label = "";
    public HostInfo Host = new();
    public RunSettings Settings = new();
    public DateTimeOffset Updated;
    public int RunCount;
    public Dictionary<string, ToolchainInfo> Toolchains = new();          // "lang/variant"
    public Dictionary<string, ResultEntry> Results = new();               // "lang/variant/task"
}

static partial class Report
{
    static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

    public static void Generate()
    {
        var tasks = Config.LoadTasks();
        var langs = Config.LoadLanguages();
        var hosts = LoadHosts();
        DropReassigned(hosts, langs);
        var costs = Costs.Load();
        var scoring = Config.ReadJson(Path.Combine(Paths.Config, "scoring.json"));
        var caps = Config.ReadJson(Path.Combine(Paths.Config, "capabilities.json")).AsObject();
        var eco = Config.ReadJson(Path.Combine(Paths.Config, "ecosystem.json")).AsObject();
        var profiles = Profiles.Load();
        var reportCfg = LoadReportConfig();
        var code = langs.ToDictionary(l => l.Id, l => tasks.ToDictionary(t => t.Id, t => CodeStats.For(l, t.Id)));

        var data = BuildData(tasks, langs, hosts, code, costs, scoring, caps, eco, profiles);
        // Presentation settings (runtime-kind colours, short labels, GUI tiers): config/report.json.
        data["report"] = reportCfg.DeepClone();
        // GUI screenshots (`bench shots`): PNGs copied to docs/shots/, listed in data.shots (ReportShots.cs).
        var shots = LoadShots();
        data["shots"] = ShotsJson(shots, reportCfg);
        var json = data.ToJsonString(new JsonSerializerOptions { WriteIndented = false });

        Directory.CreateDirectory(Path.Combine(Paths.Docs, "data"));
        File.WriteAllText(Path.Combine(Paths.Docs, "data", "results.json"), data.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));

        var template = File.ReadAllText(Path.Combine(Paths.Root, "tools", "bench", "report", "template.html"));
        // Embedded in <script type="application/json">: neutralise "</" so the data cannot end the tag.
        var html = template.Replace("/*__BENCH_DATA__*/{}", json.Replace("</", "<\\/"));
        File.WriteAllText(Path.Combine(Paths.Docs, "index.html"), html);
        File.WriteAllText(Path.Combine(Paths.Docs, "RESULTS.md"), Markdown(tasks, langs, hosts, code, costs, caps, eco, profiles, reportCfg) + ShotsMarkdown(shots, tasks, langs));
        if (!File.Exists(Path.Combine(Paths.Docs, ".nojekyll"))) File.WriteAllText(Path.Combine(Paths.Docs, ".nojekyll"), "");

        Log.Info($"Report: {hosts.Count} machine(s), {hosts.Sum(h => h.Results.Count)} results -> docs/index.html, docs/RESULTS.md, docs/data/results.json");
    }

    /// <summary>config/report.json: presentation only (runtime kinds, short labels, GUI tiers).</summary>
    static JsonObject LoadReportConfig()
    {
        var file = Path.Combine(Paths.Config, "report.json");
        try { return File.Exists(file) ? Config.ReadJson(file).AsObject() : new JsonObject(); }
        catch (Exception e) { Log.Warn($"skipping config/report.json: {e.Message}"); return new JsonObject(); }
    }

    // ------------------------------------------------------------------------------------------
    // Loading and merging
    // ------------------------------------------------------------------------------------------
    public static List<HostResults> LoadHosts()
    {
        var byLabel = new Dictionary<string, HostResults>();
        if (!Directory.Exists(Paths.Results)) return new();
        var files = Directory.GetFiles(Paths.Results, "*.json", SearchOption.AllDirectories).OrderBy(f => f, StringComparer.Ordinal);
        foreach (var f in files)
        {
            RunFile? run;
            try { run = BenchJson.ReadRun(f); }
            catch (Exception e) { Log.Warn($"skipping {Paths.Rel(f)}: {e.Message}"); continue; }
            if (run == null || run.Results.Count == 0) continue;
            if (!byLabel.TryGetValue(run.Label, out var h)) byLabel[run.Label] = h = new HostResults { Label = run.Label };
            h.RunCount++;
            if (run.Finished >= h.Updated) { h.Updated = run.Finished; h.Host = run.Host; h.Settings = run.Settings; }
            foreach (var tc in run.Toolchains)
                if (!tc.Missing.Any() || !h.Toolchains.ContainsKey($"{tc.Lang}/{tc.Variant}"))
                    h.Toolchains[$"{tc.Lang}/{tc.Variant}"] = tc;
            foreach (var r in run.Results)
            {
                // A missing toolchain on a later run should not hide an earlier real result.
                var key = $"{r.Lang}/{r.Variant}/{r.Task}";
                if (h.Results.TryGetValue(key, out var old) && r.Status is "missing-toolchain" or "no-display" && old.Status is not ("missing-toolchain" or "no-display")) continue;
                if (old == null || r.At >= old.At) h.Results[key] = r;
            }
        }
        return byLabel.Values.OrderByDescending(h => h.Updated).ToList();
    }

    /// <summary>Drops saved results for a task that lang.json no longer gives that variant (its "tasks"
    /// list), e.g. after a task moved to a new variant because its packages were reclassified. The
    /// results stay in results/runs; they just don't describe the current variant any more.</summary>
    static void DropReassigned(List<HostResults> hosts, List<LangDef> langs)
    {
        var byLang = langs.ToDictionary(l => l.Id);
        foreach (var h in hosts)
            foreach (var (key, r) in h.Results.ToList())
            {
                if (!byLang.TryGetValue(r.Lang, out var l)) continue;
                var defs = l.Variants.Where(v => v.Id == r.Variant).ToList();
                if (defs.Count > 0 && defs.All(v => v.Tasks.Count > 0 && !v.Tasks.Contains(r.Task))) h.Results.Remove(key);
            }
    }

    // ------------------------------------------------------------------------------------------
    // JSON for the page
    // ------------------------------------------------------------------------------------------
    static JsonObject BuildData(List<TaskDef> tasks, List<LangDef> langs, List<HostResults> hosts,
        Dictionary<string, Dictionary<string, CodeStat?>> code, JsonObject costs, JsonNode scoring, JsonObject caps, JsonObject eco, JsonObject profiles)
    {
        var o = new JsonObject
        {
            ["generated"] = DateTimeOffset.Now.ToString("o"),
            ["tasks"] = new JsonArray(tasks.Select(t => (JsonNode)new JsonObject
            {
                ["id"] = t.Id, ["title"] = t.Title, ["category"] = t.Category, ["group"] = t.Group, ["kind"] = t.Kind, ["summary"] = t.Summary, ["order"] = t.Order,
                ["about"] = new JsonObject { ["does"] = t.Does, ["measures"] = t.Measures, ["checked"] = t.Checked },
                ["profiles"] = new JsonArray(t.Profiles.Select(x => (JsonNode)x).ToArray()), ["driver"] = t.Driver,
            }).ToArray()),
            ["languages"] = new JsonArray(langs.Select(l => (JsonNode)new JsonObject
            {
                ["id"] = l.Id, ["name"] = l.Name, ["order"] = l.Order, ["family"] = l.Family, ["typing"] = l.Typing,
                ["execution"] = l.Execution, ["description"] = l.Description, ["website"] = l.Website,
                ["third_party"] = new JsonArray(l.ThirdParty.Select(x => (JsonNode)x).ToArray()),
                ["variants"] = new JsonArray(l.Variants.Select(v => (JsonNode)new JsonObject
                {
                    ["id"] = v.Id, ["label"] = v.Label, ["default"] = v.Default, ["notes"] = v.Notes,
                    ["platforms"] = new JsonArray(v.Platforms.Select(p => (JsonNode)p).ToArray()),
                    ["tasks"] = new JsonArray(v.Tasks.Select(x => (JsonNode)x).ToArray()),
                    ["third_party"] = new JsonArray(v.ThirdParty.Select(x => (JsonNode)x).ToArray()),
                    ["first_party"] = new JsonArray(v.FirstParty.Select(x => (JsonNode)x).ToArray()),
                    // Per-variant overrides of the language's task status (the page's coverage needs them).
                    ["task_status"] = new JsonObject(v.TaskStatus.Select(kv => new KeyValuePair<string, JsonNode?>(kv.Key, new JsonObject
                    {
                        ["status"] = kv.Value.Status, ["reason"] = kv.Value.Reason,
                        ["platforms"] = new JsonArray(kv.Value.Platforms.Select(p => (JsonNode)p).ToArray()),
                    }))),
                    // Code stats for variants with their own source files (GUI-toolkit variants).
                    ["code"] = new JsonObject(tasks.Select(t => (t.Id, c: CodeStats.ForVariant(l, v, t.Id))).Where(x => x.c != null)
                        .Select(x => new KeyValuePair<string, JsonNode?>(x.Id, new JsonObject
                        {
                            ["code_lines"] = x.c!.CodeLines, ["comment_lines"] = x.c.CommentLines, ["bytes"] = x.c.Bytes, ["tokens"] = x.c.Tokens,
                        }))),
                }).ToArray()),
                ["tasks"] = new JsonObject(tasks.Select(t =>
                {
                    // Raw status (not this machine's view): platform-limited tasks carry their platform list.
                    var st = l.Tasks.TryGetValue(t.Id, out var raw) ? raw : l.TaskStatus(t.Id);
                    if (st.Status == "implemented" && !File.Exists(l.SourcePath(t.Id))) st = new LangTask { Status = "todo", Reason = "source missing" };
                    return new KeyValuePair<string, JsonNode?>(t.Id, new JsonObject
                    {
                        ["status"] = st.Status, ["reason"] = st.Reason,
                        ["platforms"] = new JsonArray(st.Platforms.Select(p => (JsonNode)p).ToArray()),
                    });
                })),
            }).ToArray()),
            ["code"] = new JsonObject(code.Select(kv => new KeyValuePair<string, JsonNode?>(kv.Key, new JsonObject(
                kv.Value.Where(t => t.Value != null).Select(t => new KeyValuePair<string, JsonNode?>(t.Key, new JsonObject
                {
                    ["lines"] = t.Value!.Lines, ["code_lines"] = t.Value.CodeLines, ["comment_lines"] = t.Value.CommentLines,
                    ["bytes"] = t.Value.Bytes, ["tokens"] = t.Value.Tokens,
                    ["imports"] = new JsonArray(t.Value.Imports.Select(i => (JsonNode)i).ToArray()),
                })))))),
            ["costs"] = costs.DeepClone(),
            ["scoring"] = scoring.DeepClone(),
            ["capabilities"] = caps.DeepClone(),
            ["options_config"] = Options.Load(),
            ["ecosystem"] = eco.DeepClone(),
            // Use-case profiles (config/profiles.json); scores per machine are in hosts[].profile_scores.
            ["profiles"] = profiles.DeepClone(),
        };

        var hostArr = new JsonArray();
        foreach (var h in hosts)
        {
            var results = new JsonArray();
            foreach (var r in h.Results.Values.OrderBy(r => r.Lang).ThenBy(r => r.Variant).ThenBy(r => r.Task))
            {
                var m = new JsonObject();
                foreach (var (k, s) in r.Summary) m[k] = new JsonArray(s.Median, s.Min, s.Max, s.Stdev);
                results.Add(new JsonObject
                {
                    ["lang"] = r.Lang, ["variant"] = r.Variant, ["task"] = r.Task, ["status"] = r.Status, ["message"] = r.Message,
                    ["build_ms"] = r.BuildMs, ["artifact_bytes"] = r.ArtifactBytes, ["n"] = r.Samples.Count, ["at"] = r.At.ToString("o"),
                    ["m"] = m,
                });
            }
            hostArr.Add(new JsonObject
            {
                ["label"] = h.Label,
                ["updated"] = h.Updated.ToString("o"),
                ["runs"] = h.RunCount,
                ["host"] = JsonSerializer.SerializeToNode(h.Host, BenchJson.Default.HostInfo),
                ["settings"] = JsonSerializer.SerializeToNode(h.Settings, BenchJson.Default.RunSettings),
                ["toolchains"] = new JsonArray(h.Toolchains.Values.OrderBy(t => t.Lang).Select(t => (JsonNode)new JsonObject
                {
                    ["lang"] = t.Lang, ["variant"] = t.Variant, ["label"] = t.Label, ["version"] = t.Version,
                    ["missing"] = new JsonArray(t.Missing.Select(x => (JsonNode)x).ToArray()),
                }).ToArray()),
                ["results"] = results,
                ["profile_scores"] = Profiles.ToJson(profiles, h, tasks, langs, caps, eco),
                ["options"] = Options.ToJson(Options.Load(), h, langs),
            });
        }
        o["hosts"] = hostArr;
        return o;
    }

    // ------------------------------------------------------------------------------------------
    // Markdown
    // ------------------------------------------------------------------------------------------
    static string Markdown(List<TaskDef> tasks, List<LangDef> langs, List<HostResults> hosts,
        Dictionary<string, Dictionary<string, CodeStat?>> code, JsonObject costs, JsonObject caps, JsonObject eco, JsonObject profileCfg, JsonObject reportCfg)
    {
        var sb = new StringBuilder();
        var langById = langs.ToDictionary(l => l.Id);
        sb.AppendLine("# Benchmark results");
        sb.AppendLine();
        sb.AppendLine($"_Generated {DateTimeOffset.Now:yyyy-MM-dd HH:mm zzz} by `bench report`._");
        sb.AppendLine();
        sb.AppendLine("[Interactive scores](https://testbed.webluke.net/#overall) · [Methodology](METHODOLOGY.md) · [Source and raw results](https://github.com/webluke/TestBed)");
        sb.AppendLine();
        if (hosts.Count > 0)
        {
            sb.AppendLine("| Machine | Job rankings | Measurements |");
            sb.AppendLine("|---|---|---|");
            foreach (var h in hosts)
                sb.AppendLine($"| {Esc(h.Host.OsVersion)} ({h.Host.Arch}) | [Top languages](#{h.Label}) | [Timings and costs](#machine-{h.Label}) |");
            sb.AppendLine();
        }
        sb.AppendLine("[Profiles](#use-case-profiles) · [Tasks](#the-tasks-what-each-program-does-and-how-it-is-checked) · [Code size](#code-size-dependencies-and-cost-to-write) · [GUI and web options](#gui-and-web-options) · [Screenshots](#gui-screenshots)");
        sb.AppendLine();
        ProfileOverview(sb, profileCfg, reportCfg, hosts, tasks, langs, caps, eco);
        sb.AppendLine("---");
        sb.AppendLine();
        sb.AppendLine("**Details.** Times are medians of the measured runs. `×N` = N times slower than the fastest implementation of that task on the same machine. " +
                      "**n/a** = the standard library can't do it, **fail** = build/run/verification failed, **—** = not run on this machine.");
        sb.AppendLine();
        ProfileDefinitions(sb, profileCfg, tasks);
        TaskExplanations(sb, tasks);

        foreach (var h in hosts)
        {
            sb.AppendLine($"## Machine: `{h.Label}`");
            sb.AppendLine();
            sb.AppendLine($"{h.Host.Cpu} · {h.Host.Cores} logical cores · {h.Host.MemoryGb} GB RAM · {h.Host.OsVersion} ({h.Host.Arch}) · " +
                          $"{h.Settings.Runs} measured runs + {h.Settings.Warmup} warm-up · input size `{h.Settings.Size}` · updated {h.Updated:yyyy-MM-dd}");
            sb.AppendLine();

            var rows = Rows(h, langs);
            var best = tasks.ToDictionary(t => t.Id, t => rows.Select(r => Get(h, r, t.Id))
                .Where(e => e?.Status == "ok" && e.Summary.ContainsKey("wall_ms")).Select(e => e!.Summary["wall_ms"].Median).DefaultIfEmpty(double.NaN).Min());
            var measured = Profiles.MeasuredTasks(h);
            var unmeasured = tasks.Where(t => !measured.Contains(t.Id)).Select(t => t.Id).ToList();
            // A row that claims a measured task (Profiles.Coverage > 0) without an ok result of its
            // own gets no geo-mean, rather than one over the tasks it happens to have.
            List<string> Incomplete(Row r)
            {
                var l = langById[r.Lang];
                var def = Profiles.VariantsOn(l, h).FirstOrDefault(v => v.Id == r.Variant);
                return tasks.Where(t => measured.Contains(t.Id) && Profiles.Coverage(l, def, t.Id, h) > 0 && Get(h, r, t.Id)?.Status != "ok").Select(t => t.Id).ToList();
            }
            double? Geo(Row r) => r.Partial || Incomplete(r).Count > 0 ? null : GeoRatio(h, r, tasks, best);

            // Overview: wall time
            sb.AppendLine("### Wall time (median)");
            sb.AppendLine();
            sb.AppendLine(unmeasured.Count == 0
                ? $"geo-mean × = geometric mean over all {tasks.Count} tasks of the row's time ÷ the fastest time."
                : $"geo-mean × = geometric mean over the {tasks.Count - unmeasured.Count} tasks measured on this machine, not all {tasks.Count}: " +
                  $"{string.Join(", ", unmeasured.Select(t => $"`{t}`"))} have no results here yet. " +
                  "**incomplete** = the row implements a measured task but has no passing result for it.");
            sb.AppendLine();
            var ordered = rows.Select(r => (Row: r, Mean: Geo(r)))
                .OrderBy(x => x.Row.Partial).ThenBy(x => x.Mean ?? double.MaxValue).ToList();
            foreach (var group in tasks.Chunk(4))
            {
                sb.AppendLine("| Language | Variant | " + string.Join(" | ", group.Select(t => t.Id)) + $" | geo-mean × ({(unmeasured.Count == 0 ? "all" : tasks.Count - unmeasured.Count)} tasks) |");
                sb.AppendLine("|---|---|" + string.Concat(group.Select(_ => "---:|")) + "---:|");
                foreach (var (r, g) in ordered)
                {
                    var cells = group.Select(t =>
                    {
                        var e = Get(h, r, t.Id);
                        if (e == null || e.Status is "missing-toolchain" or "no-display") return "—";
                        if (e.Status is "unsupported") return "n/a";
                        if (e.Status is "todo") return "todo";
                        if (e.Status != "ok") return "fail";
                        var w = e.Summary["wall_ms"].Median;
                        return $"{Util.FormatMs(w)} ×{Ratio(w / best[t.Id])}";
                    });
                    var inc = r.Partial ? new List<string>() : Incomplete(r);
                    var gCell = g.HasValue ? "×" + Ratio(g.Value) : inc.Count > 0 ? $"incomplete ({string.Join(", ", inc)})" : "—";
                    sb.AppendLine($"| {langById[r.Lang].Name} | {r.Label} | {string.Join(" | ", cells)} | {gCell} |");
                }
                sb.AppendLine();
            }

            // Per task details
            foreach (var t in tasks)
            {
                var entries = rows.Select(r => (r, e: Get(h, r, t.Id))).Where(x => x.e?.Status == "ok").OrderBy(x => x.e!.Summary["wall_ms"].Median).ToList();
                if (entries.Count == 0) continue;
                sb.AppendLine($"### `{t.Id}` — {t.Title}");
                sb.AppendLine();
                if (t.Kind == "server")
                {
                    // chat-server reports messages/s instead of requests/s; orders-api adds restart time.
                    var rate = entries.Any(x => M(x.e!, "req_per_s") != null) ? "req_per_s" : "msgs_per_s";
                    bool restart = entries.Any(x => M(x.e!, "restart_ms") != null);
                    sb.AppendLine($"| Language | Variant | {(rate == "req_per_s" ? "req/s" : "msg/s")} | p50 | p99 | CPU / 1k {(rate == "req_per_s" ? "req" : "msg")} | ready |{(restart ? " restart |" : "")} peak mem | bytes on wire |");
                    sb.AppendLine("|---|---|---:|---:|---:|---:|---:|" + (restart ? "---:|" : "") + "---:|---:|");
                    foreach (var (r, e) in entries.OrderByDescending(x => M(x.e!, rate) ?? 0))
                        sb.AppendLine($"| {langById[r.Lang].Name} | {r.Label} | {M(e!, rate):0} | {Ms(M(e!, "lat_p50_ms"))} | {Ms(M(e!, "lat_p99_ms"))} | {Ms(M(e!, "cpu_ms_per_1k_req"))} | {Ms(M(e!, "ready_ms"))} |" +
                                      (restart ? $" {Ms(M(e!, "restart_ms"))} |" : "") + $" {Bytes(M(e!, "peak_rss_kb") * 1024)} | {Bytes((M(e!, "bytes_sent") ?? 0) + (M(e!, "bytes_received") ?? 0))} |");
                }
                else
                {
                    sb.AppendLine("| Language | Variant | wall | CPU | peak mem | I/O read | I/O write | build | artifact |");
                    sb.AppendLine("|---|---|---:|---:|---:|---:|---:|---:|---:|");
                    foreach (var (r, e) in entries)
                        sb.AppendLine($"| {langById[r.Lang].Name} | {r.Label} | {Ms(M(e!, "wall_ms"))} | {Ms(M(e!, "cpu_ms"))} | {Bytes(M(e!, "peak_rss_kb") * 1024)} | {Bytes(M(e!, "io_read_bytes"))} | {Bytes(M(e!, "io_write_bytes"))} | {Ms(e!.BuildMs)} | {Bytes(e.ArtifactBytes)} |");
                }
                sb.AppendLine();
            }

            // Failures
            var fails = h.Results.Values.Where(e => e.Status is "wrong-output" or "runtime-error" or "timeout" or "build-failed" or "error").ToList();
            if (fails.Count > 0)
            {
                sb.AppendLine("### Failures");
                sb.AppendLine();
                foreach (var e in fails) sb.AppendLine($"- `{e.Lang}/{e.Variant}/{e.Task}` **{e.Status}**: {Esc(e.Message ?? "")}");
                sb.AppendLine();
            }

            // Running cost (first VM profile in config + serverless) per 1M executions of each task
            var profiles = costs["servers"]!["profiles"]!.AsArray();
            var profile = profiles.FirstOrDefault(p => p!["id"]?.GetValue<string>() == costs["scenario"]?["profile"]?.GetValue<string>()) ?? profiles[0]!;
            sb.AppendLine($"### Running cost per 1M executions — {profile!["name"]}");
            sb.AppendLine();
            sb.AppendLine("Batch tasks: cost of running the program one million times. `http`: cost of serving one million requests. See [config/costs.json](../config/costs.json).");
            sb.AppendLine();
            sb.AppendLine("| Language | Variant | " + string.Join(" | ", tasks.Select(t => t.Id)) + " |");
            sb.AppendLine("|---|---|" + string.Concat(tasks.Select(_ => "---:|")));
            foreach (var r in rows)
            {
                var cells = tasks.Select(t =>
                {
                    var e = Get(h, r, t.Id);
                    if (e?.Status != "ok") return "—";
                    double? c = t.Kind == "server"
                        ? Costs.HttpCostPerMillion(profile, M(e, "cpu_ms_per_1k_req") ?? 0, M(e, "lat_p50_ms") ?? 0, M(e, "peak_rss_kb"))
                        : Costs.RunCostPerMillion(profile, M(e, "wall_ms") ?? 0, M(e, "cpu_ms"), M(e, "peak_rss_kb"));
                    return Costs.Money(c);
                });
                sb.AppendLine($"| {langById[r.Lang].Name} | {r.Label} | {string.Join(" | ", cells)} |");
            }
            sb.AppendLine();
        }

        // Code size + writing cost (host independent)
        sb.AppendLine("## Code size, dependencies and cost to write");
        sb.AppendLine();
        var models = costs["ai"]!["models"]!.AsArray();
        var defaultModel = costs["ai"]?["default_model"]?.GetValue<string>();
        var aiModel = models.FirstOrDefault(m => m!["name"]!.GetValue<string>() == defaultModel) ?? models[0]!;
        var cheapModel = models.OrderBy(m => m!["output_per_mtok"]!.GetValue<double>()).First()!;
        sb.AppendLine($"Summed over the tasks each language implements. Developer cost assumes {costs["developer"]!["loc_per_hour"]} finished lines/hour " +
                      $"+ {costs["developer"]!["overhead_hours_per_task"]} h per task at the hourly rate in `config/costs.json`. " +
                      $"AI cost assumes {costs["ai"]!["attempts"]} generation attempts per task (prices: {costs["ai"]!["pricing_as_of"]}).");
        sb.AppendLine();
        sb.AppendLine($"| Language | Tasks | Code lines | Comment lines | Avg lines/task | Est. tokens | Imports (distinct) | 3rd-party deps | Developer cost | AI: {aiModel!["name"]} | AI: {cheapModel["name"]} |");
        sb.AppendLine("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|");
        foreach (var l in langs)
        {
            var stats = code[l.Id].Values.Where(s => s != null).Select(s => s!).ToList();
            if (stats.Count == 0) continue;
            var imports = stats.SelectMany(s => s.Imports).Distinct().Count();
            var dev = stats.Sum(s => Costs.DeveloperCost(costs, l.Id, s));
            var ai = stats.Sum(s => Costs.AiCost(costs, aiModel, s));
            var aiCheap = stats.Sum(s => Costs.AiCost(costs, cheapModel, s));
            sb.AppendLine($"| {l.Name} | {stats.Count}/{tasks.Count} | {stats.Sum(s => s.CodeLines)} | {stats.Sum(s => s.CommentLines)} | {stats.Average(s => s.CodeLines):0} | " +
                          $"{stats.Sum(s => s.Tokens):N0} | {imports} | {l.ThirdParty.Count} | {Costs.Money(dev)} | {Costs.Money(ai)} | {Costs.Money(aiCheap)} |");
        }
        sb.AppendLine();

        // Standard library coverage
        sb.AppendLine("## Standard-library gaps");
        sb.AppendLine();
        foreach (var l in langs)
            foreach (var t in tasks)
            {
                if (!l.Tasks.TryGetValue(t.Id, out var st))
                {
                    sb.AppendLine($"- **{l.Name}** has no `{t.Id}` entry in its lang.json (counts as todo)");
                    continue;
                }
                if (st.Status == "todo") sb.AppendLine($"- **{l.Name}** has `{t.Id}` marked todo" + (st.Reason != null ? $": {Esc(st.Reason)}" : ""));
                else if (st.Status == "unsupported") sb.AppendLine($"- **{l.Name}** cannot do `{t.Id}` with its standard library: {Esc(st.Reason ?? "")}");
                else if (st.Status == "implemented" && st.Platforms.Count > 0)
                    sb.AppendLine($"- **{l.Name}** can do `{t.Id}` only on {string.Join(", ", st.Platforms)}" + (st.Reason != null ? $": {Esc(st.Reason)}" : ""));
            }
        sb.AppendLine();

        // GUI-toolkit variants: a language measured with a second UI system on the GUI tasks only.
        // A variant id can be defined once per OS; list it once with all its platforms.
        var kits = langs.SelectMany(l => l.Variants.Where(v => v.Tasks.Count > 0).Select(v => (l, v)))
            .GroupBy(x => (x.l.Id, x.v.Id))
            .Select(g => (g.First().l, g.First().v, os: g.Any(x => x.v.Platforms.Count == 0) ? new List<string>() : g.SelectMany(x => x.v.Platforms).Distinct().ToList()))
            .ToList();
        if (kits.Count > 0)
        {
            sb.AppendLine("## GUI toolkit variants");
            sb.AppendLine();
            sb.AppendLine("Extra variants that run only the tasks listed, to compare a language's other UI systems. They appear in the per-task tables " +
                          "and have no overall geo-mean. Third-party packages are named; everything else ships with the language or the OS SDK.");
            sb.AppendLine();
            sb.AppendLine("| Language | Variant | Tasks | OS | Code lines | Third-party |");
            sb.AppendLine("|---|---|---|---|---:|---|");
            var packageLists = new List<string>();
            foreach (var (l, v, os) in kits)
            {
                var lines = v.Tasks.Select(t => CodeStats.ForVariant(l, v, t)?.CodeLines).Where(n => n != null).Sum();
                var packages = v.ThirdParty.Count == 0 ? "none" : Esc(string.Join(", ", v.ThirdParty));
                if (v.ThirdParty.Count > 3)
                {
                    var anchor = $"packages-{packageLists.Count + 1}";
                    packages = $"[{v.ThirdParty.Count} packages](#{anchor})";
                    packageLists.Add($"<a id=\"{anchor}\"></a>\n<details>\n<summary>{System.Net.WebUtility.HtmlEncode($"{l.Name} · {v.Label} ({v.ThirdParty.Count} packages)")}</summary>\n\n" +
                                     string.Join("\n", v.ThirdParty.Select(name => $"- `{name}`")) + "\n\n</details>\n");
                }
                sb.AppendLine($"| {l.Name} | {Esc(v.Label)} | {string.Join(", ", v.Tasks)} | {(os.Count > 0 ? string.Join(", ", os) : "all")} | " +
                              $"{(lines > 0 ? lines : "—")} | {packages} |");
            }
            sb.AppendLine();
            foreach (var details in packageLists) sb.AppendLine(details);
        }

        Options.AppendMarkdown(sb, Options.Load(), hosts, langs);
        Capabilities.AppendMarkdown(sb, langs, costs, caps, eco);

        // Toolchains
        foreach (var h in hosts)
        {
            sb.AppendLine($"## Toolchains on `{h.Label}`");
            sb.AppendLine();
            sb.AppendLine("| Language | Variant | Version |");
            sb.AppendLine("|---|---|---|");
            foreach (var tc in h.Toolchains.Values.Where(t => t.Missing.Count == 0).OrderBy(t => langById.TryGetValue(t.Lang, out var l) ? l.Order : 999))
                sb.AppendLine($"| {(langById.TryGetValue(tc.Lang, out var l) ? l.Name : tc.Lang)} | {tc.Label} | {Esc(tc.Version)} |");
            sb.AppendLine();
        }
        return sb.ToString();
    }

    /// <summary>What each use-case profile weighs (host independent).</summary>
    /// <summary>One entry per task: what the program does, what it measures, and how the harness
    /// checks it (task.json "about"), so a reader can tell what a number means.</summary>
    static void TaskExplanations(StringBuilder sb, List<TaskDef> tasks)
    {
        sb.AppendLine("## The tasks: what each program does and how it is checked");
        sb.AppendLine();
        sb.AppendLine("Every language implements the same 24 programs from the specs in [`tasks/`](https://github.com/webluke/TestBed/tree/main/tasks). " +
                      "A run counts only if its output passes the check below; a wrong answer is a failure, never a time.");
        sb.AppendLine();
        foreach (var t in tasks)
        {
            sb.AppendLine($"### `{t.Id}`: {t.Title}");
            sb.AppendLine();
            if (t.Does != "") sb.AppendLine($"- **What it does:** {t.Does}");
            if (t.Measures != "") sb.AppendLine($"- **What it measures:** {t.Measures}");
            if (t.Checked != "") sb.AppendLine($"- **How it is checked:** {t.Checked}");
            if (t.Does == "" && t.Measures == "" && t.Checked == "") sb.AppendLine(t.Summary);
            sb.AppendLine();
        }
    }

    static void ProfileDefinitions(StringBuilder sb, JsonObject profiles, List<TaskDef> tasks)
    {
        var list = Profiles.List(profiles).ToList();
        if (list.Count == 0) return;
        var taskIds = tasks.Select(t => t.Id).ToHashSet();
        sb.AppendLine("## Use-case profiles");
        sb.AppendLine();
        sb.AppendLine("Which language fits which kind of job. Each profile scores languages on the tasks that matter for that job, with its own metric weights, " +
                      "required capability areas and ecosystem weight ([config/profiles.json](../config/profiles.json), method in [METHODOLOGY.md](METHODOLOGY.md#use-case-profiles)). " +
                      "The rankings per machine are under [At a glance](#at-a-glance): **first-party only** (the standard library plus packages from the language's own organization), and **with common libraries** (third-party variants included, best row per task).");
        sb.AppendLine();
        sb.AppendLine("| Profile | Runs on | Tasks (weight) | Requires |");
        sb.AppendLine("|---|---|---|---|");
        foreach (var p in list)
        {
            var tw = (p["tasks"] as JsonObject ?? new JsonObject()).Select(kv => kv.Value is JsonValue v && v.TryGetValue<double>(out var w) && w > 0
                ? (taskIds.Contains(kv.Key) ? $"{kv.Key} {w:0.#}" : $"_{kv.Key} {w:0.#}_") : null).Where(x => x != null);
            sb.AppendLine($"| **{Esc(Profiles.Name(p))}**<br>{Esc(p["description"]?.GetValue<string>() ?? "")} | {string.Join(", ", (p["runs_on"] as JsonArray ?? new()).Select(x => x!.GetValue<string>()))} | " +
                          $"{string.Join(", ", tw)} | {string.Join(", ", (p["requires"] as JsonArray ?? new()).Select(x => x!.GetValue<string>()))} |");
        }
        sb.AppendLine();
        sb.AppendLine("_Italic_ tasks are not defined yet and are ignored until they are.");
        sb.AppendLine();
    }

    /// <summary>The top of RESULTS.md: per machine, the top three languages of every use-case profile
    /// in both views, then languages × profiles (best score per column in bold with a star).</summary>
    static void ProfileOverview(StringBuilder sb, JsonObject profiles, JsonObject reportCfg, List<HostResults> hosts, List<TaskDef> tasks,
        List<LangDef> langs, JsonObject caps, JsonObject eco)
    {
        var list = Profiles.List(profiles).ToList();
        if (list.Count == 0) return;
        var langById = langs.ToDictionary(l => l.Id);
        string Short(JsonObject p) => reportCfg["profile_labels"]?[Profiles.Id(p)] is JsonValue v && v.TryGetValue<string>(out var s) ? s
            : Profiles.Name(p).Split('/', '(')[0].Trim();
        string Kind(string lang)
        {
            var id = reportCfg["runtime_kinds"]?["languages"]?[lang]?.GetValue<string>();
            var k = (reportCfg["runtime_kinds"]?["kinds"] as JsonArray)?.FirstOrDefault(x => x?["id"]?.GetValue<string>() == id);
            return k?["label"]?.GetValue<string>() ?? "";
        }
        static string Code(IEnumerable<string> ids) => string.Join(", ", ids.Select(t => $"`{t}`"));
        string Top3(List<Profiles.Score> r)
        {
            var nm = r.FirstOrDefault(s => s.Status == "not-measured");
            if (nm != null) return $"**not measured**: no results here for {Code(nm.Missing)}";
            var inc = r.Where(s => s.Status == "incomplete").ToList();
            var top = r.Any(s => s.Total != null)
                ? string.Join("<br>", r.Where(s => s.Total != null).Take(3).Select((s, i) => $"{i + 1}. {langById[s.Lang].Name} **{s.Total:0}**"
                    + (s.Libs.Count > 0 ? $" (with {string.Join("; ", s.Libs)})" : "")))
                : "no complete results yet";
            return top + (inc.Count > 0 ? $"<br>_incomplete, not ranked:_ {string.Join("; ", inc.Select(s => $"{langById[s.Lang].Name} ({Code(s.Missing)})"))}" : "");
        }

        sb.AppendLine("## At a glance");
        sb.AppendLine();
        sb.AppendLine("Each job scores languages from **0 to 100** on the tasks that matter for that job. Higher is better. Compare scores **within one machine**.");
        sb.AppendLine();
        sb.AppendLine("- **First-party only** includes the standard library and packages from the language’s own organization.");
        sb.AppendLine("- **With common libraries** also includes third-party variants.");
        sb.AppendLine("- **Not measured** means a required task has no results on this machine. **Incomplete** means a language lacks a passing result for a task it implements and cannot rank for that job.");
        sb.AppendLine();
        sb.AppendLine("See the [profile weights](#use-case-profiles) and [scoring method](METHODOLOGY.md#use-case-profiles).");
        sb.AppendLine();
        if (hosts.Count == 0) { sb.AppendLine("No results yet."); sb.AppendLine(); return; }

        foreach (var h in hosts)
        {
            bool anyThirdParty = h.Results.Values.Any(r => r.Status == "ok" && langById.TryGetValue(r.Lang, out var l)
                && (l.ThirdParty.Count > 0 || l.Variants.Any(v => v.Id == r.Variant && v.ThirdParty.Count > 0)));
            var std = list.ToDictionary(Profiles.Id, p => Profiles.Rank(profiles, p, false, h, tasks, langs, caps, eco));
            var libs = anyThirdParty ? list.ToDictionary(Profiles.Id, p => Profiles.Rank(profiles, p, true, h, tasks, langs, caps, eco)) : null;

            sb.AppendLine($"### `{h.Label}`");
            sb.AppendLine();
            sb.AppendLine($"{h.Host.Cpu} · {h.Host.OsVersion} ({h.Host.Arch}) · updated {h.Updated:yyyy-MM-dd}");
            sb.AppendLine();
            sb.AppendLine(libs != null ? "| Job | Top 3, first-party only | Top 3, with common libraries |" : "| Job | Top 3 |");
            sb.AppendLine(libs != null ? "|---|---|---|" : "|---|---|");
            foreach (var p in list)
                sb.AppendLine($"| **{Esc(Profiles.Name(p))}** | {Top3(std[Profiles.Id(p)])} |" + (libs != null ? $" {Top3(libs[Profiles.Id(p)])} |" : ""));
            sb.AppendLine();
            if (libs == null)
                sb.AppendLine("_No third-party variant has results on this machine yet, so the \"with common libraries\" view equals the standard-library one._");
            sb.AppendLine();

            var measuredHere = list.Where(p => std[Profiles.Id(p)].All(s => s.Status != "not-measured")).ToList();
            if (measuredHere.Count == 0)
            {
                sb.AppendLine("No job has results for every task it weights on this machine yet, so no language is ranked by job here.");
                sb.AppendLine();
                continue;
            }
            foreach (var (title, ranked) in new[] { ("first-party only", std), ("with common libraries", libs) })
            {
                if (ranked == null) continue;
                var best = list.ToDictionary(Profiles.Id, p => ranked[Profiles.Id(p)].Where(s => s.Total != null).Select(s => Math.Round(s.Total!.Value)).DefaultIfEmpty(double.NaN).Max());
                var rowsHere = ranked.Values.SelectMany(r => r.Select(s => s.Lang)).Distinct()
                    .Select(id => (id, scores: list.Select(p => ranked[Profiles.Id(p)].FirstOrDefault(s => s.Lang == id)?.Total).ToList()))
                    .OrderByDescending(x => x.scores.Where(v => v != null).Select(v => v!.Value).DefaultIfEmpty(-1).Average())
                    .ThenBy(x => langById[x.id].Order).ToList();
                sb.AppendLine($"#### Job scores · {title}");
                sb.AppendLine();
                sb.AppendLine("**★** Column leader · **n/m** Not measured · **inc.** Incomplete · **—** No passing task for this job");
                sb.AppendLine();
                sb.AppendLine("| Language | Runs as | " + string.Join(" | ", list.Select(Short)) + " |");
                sb.AppendLine("|---|---|" + string.Concat(list.Select(_ => "---:|")));
                foreach (var (id, scores) in rowsHere)
                {
                    var cells = list.Select((p, i) => scores[i] is double v
                        ? (Math.Round(v) == best[Profiles.Id(p)] ? $"**{v:0}** ★" : $"{v:0}")
                        : ranked[Profiles.Id(p)].FirstOrDefault(s => s.Lang == id)?.Status switch { "not-measured" => "n/m", "incomplete" => "inc.", _ => "—" });
                    sb.AppendLine($"| {langById[id].Name} | {Kind(id)} | {string.Join(" | ", cells)} |");
                }
                sb.AppendLine();
            }
        }
    }

    /// <summary>One table row. <c>Partial</c>: the variant runs only some tasks (a GUI-toolkit
    /// variant), so it gets no overall geo-mean. Third-party packages are named in the label.</summary>
    sealed record Row(string Lang, string Variant, string Label, bool Partial = false);

    /// <summary>Language variants that produced at least one real result on this host.</summary>
    static List<Row> Rows(HostResults h, List<LangDef> langs)
    {
        // A variant id can be defined once per OS (e.g. "gcc" for Windows and for Linux), so rows are
        // keyed by id, and the label is the one recorded when the toolchain actually ran here.
        var rows = new List<Row>();
        foreach (var l in langs)
            foreach (var id in l.Variants.Select(v => v.Id).Distinct())
                if (h.Results.Values.Any(r => r.Lang == l.Id && r.Variant == id && r.Status is not ("missing-toolchain" or "no-display" or "unsupported" or "todo")))
                {
                    var def = l.Variants.FirstOrDefault(v => v.Id == id && (v.Platforms.Count == 0 || v.Platforms.Contains(h.Host.Os))) ?? l.Variants.First(v => v.Id == id);
                    var label = h.Toolchains.TryGetValue($"{l.Id}/{id}", out var tc) && tc.Label.Length > 0 ? tc.Label : def.Label;
                    if (def.ThirdParty.Count > 0) label = $"{Profiles.ShortLibs(label)} (third-party, {def.ThirdParty.Count} package{(def.ThirdParty.Count == 1 ? "" : "s")})";
                    else if (def.FirstParty.Count > 0) label += $" (first-party, {def.FirstParty.Count} package{(def.FirstParty.Count == 1 ? "" : "s")})";
                    rows.Add(new Row(l.Id, id, label, def.Tasks.Count > 0));
                }
        return rows;
    }

    static ResultEntry? Get(HostResults h, Row r, string task) => h.Results.GetValueOrDefault($"{r.Lang}/{r.Variant}/{task}");

    static double? GeoRatio(HostResults h, Row r, List<TaskDef> tasks, Dictionary<string, double> best)
    {
        var logs = tasks.Select(t => Get(h, r, t.Id)).Where(e => e?.Status == "ok" && e.Summary.ContainsKey("wall_ms"))
            .Select(e => Math.Log(e!.Summary["wall_ms"].Median / best[e.Task])).ToList();
        return logs.Count == 0 ? null : Math.Exp(logs.Average());
    }

    static double? M(ResultEntry e, string key) => e.Summary.TryGetValue(key, out var s) ? s.Median : null;
    static string Ms(double? ms) => ms.HasValue ? Util.FormatMs(ms.Value) : "—";
    static string Bytes(double? b) => b.HasValue && b > 0 ? Util.FormatBytes(b.Value) : "—";
    static string Ratio(double r) => r < 10 ? r.ToString("0.0", Inv) : r.ToString("0", Inv);
    static string Esc(string s) => s.Replace("|", "\\|").Replace("\r", " ").Replace("\n", " ");
}
