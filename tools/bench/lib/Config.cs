// Config.cs - loads the task definitions (tasks/*/task.json) and the language definitions
// (languages/*/lang.json). See languages/README.md for the lang.json format.
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Bench;

sealed class SizeDef
{
    public List<string> Args = new();
    public int Requests;      // http task only
    public int Concurrency;   // http task only
    public JsonObject? DriverArgs;   // app tasks: free-form settings for the task's driver
}

sealed class TaskDef
{
    public string Id = "", Title = "", Category = "", Group = "core", Kind = "batch", Summary = "", Compare = "exact";
    public int Order;
    public double Tolerance = 1e-9;
    public Dictionary<string, SizeDef> Sizes = new();
    public JsonObject? OutputFile;
    public JsonObject? OutputDir;            // {"arg": n, "expected_sha256_from": "..."}: a directory the program writes
    public List<string> Profiles = new();    // use-case profiles (config/profiles.json) this task feeds
    public string? Driver;                   // app driver: records | browser | orders | chat (null = classic behaviour)
    public bool Restart;                     // run the program a second time after the driver (durability check)
    public string? WindowTitle;              // gui tasks: the title of the program's window (`bench shots` finds it by it)
    public string? ShotsSize;                // gui tasks: the size `bench shots` runs at (default "small")
    public string? WindowsDesktop;           // gui tasks: "private" = measured runs on Windows use a desktop of their own (ProcessRun.cs)
    public string Does = "", Measures = "", Checked = "";   // "about": plain-language explanation for the report
    public string Dir = "";

    public string ExpectedPath(string size) => Path.Combine(Dir, "expected", size + ".txt");

    /// <summary>stdout is compared with expected/&lt;size&gt;.txt unless "compare" is "http" (the http
    /// task: its load client checks the responses), "driver" (an app whose driver checks everything)
    /// or "none" (same as "driver").</summary>
    public bool ComparesStdout => Compare is not ("http" or "driver" or "none");

    /// <summary>An app task (group "apps", or one with a driver or output folder): every run starts
    /// with an empty {tmp} folder.</summary>
    public bool IsApp => Group == "apps" || Driver != null || OutputDir != null;
}

sealed class LangTask
{
    public string Status = "implemented";   // implemented | unsupported | todo
    public string? Reason;                   // why unsupported (or why only on some platforms)
    public string? Notes;
    public List<string> Platforms = new();   // implemented only on these OSes (empty = all)
}

sealed class VariantDef
{
    public string Id = "", Label = "";
    public List<string> Platforms = new();        // empty = all
    public List<string> Arch = new();             // empty = all
    public Dictionary<string, List<string>> Tools = new();  // logical tool -> candidates for this OS
    public string? Env;                           // "msvc" = load the Visual Studio developer environment
    public Dictionary<string, string> SetEnv = new();
    public List<string>? Version;
    public List<List<string>> Build = new();
    public List<string> Run = new();
    public string? Artifact;
    public bool Default = true;
    public string? Notes;
    public List<string> Tasks = new();            // runs only these tasks (empty = all), e.g. a GUI-toolkit variant
    public string? Source;                        // overrides the language's "source" pattern for this variant
    public List<string> ThirdParty = new();       // packages this variant needs beyond the standard library
    // Packages installed separately but published by the organization that develops the language itself
    // (Microsoft for C#/VB, JetBrains for Kotlin, OpenJDK for Java, the Rust project, ...): first-party, so
    // they do not make the row third-party. Shown in the report; not counted as dependencies.
    public List<string> FirstParty = new();
    public Dictionary<string, LangTask> TaskStatus = new();  // per-variant override of the language's task status
    public bool DropLeadingBlankLines;            // the runtime itself prints empty lines before the program's output (electron.exe on Windows)

    public bool RunsTask(string taskId) => Tasks.Count == 0 || Tasks.Contains(taskId);

    public bool AvailableOnThisPlatform =>
        (Platforms.Count == 0 || Platforms.Contains(Plat.Os)) && (Arch.Count == 0 || Arch.Contains(Plat.Arch));
}

sealed class LangDef
{
    public string Id = "", Name = "", Family = "", Typing = "", Execution = "", Description = "", Website = "";
    public int Order;
    public string Source = "src/{task}";
    public List<string> LineComments = new();
    public List<(string Open, string Close)> BlockComments = new();
    public List<string> ImportPatterns = new();
    public List<string> ThirdParty = new();
    public List<VariantDef> Variants = new();
    public Dictionary<string, LangTask> Tasks = new();
    public string Dir = "";

    public string SourcePath(string taskId, VariantDef? v = null) =>
        Path.Combine(Dir, (v?.Source ?? Source).Replace("{task}", taskId).Replace("{Task}", Util.PascalCase(taskId)).Replace('/', Path.DirectorySeparatorChar));

    /// <summary>The task's status on <paramref name="os"/> (default: this machine). A task that is
    /// implemented only for some platforms is "unsupported" elsewhere, with the lang.json reason.</summary>
    public LangTask TaskStatus(string taskId, string? os = null, VariantDef? v = null)
    {
        if ((v == null || !v.TaskStatus.TryGetValue(taskId, out var t)) && !Tasks.TryGetValue(taskId, out t))
            return new LangTask { Status = "todo", Reason = "not implemented yet" };
        os ??= Plat.Os;
        if (t.Status == "implemented" && t.Platforms.Count > 0 && !t.Platforms.Contains(os))
            return new LangTask { Status = "unsupported", Reason = $"not available on {os}" + (t.Reason != null ? ": " + t.Reason : ""), Platforms = t.Platforms };
        return t;
    }

    /// <summary>Implemented on at least one platform (used for code statistics).</summary>
    public bool Implements(string taskId) => Tasks.TryGetValue(taskId, out var t) && t.Status == "implemented";
}

static class Config
{
    static readonly JsonDocumentOptions JsonOpts = new() { CommentHandling = JsonCommentHandling.Skip, AllowTrailingCommas = true };

    public static JsonNode ReadJson(string path) =>
        JsonNode.Parse(File.ReadAllText(path), documentOptions: JsonOpts)
        ?? throw new InvalidDataException($"{path}: empty JSON");

    public static List<TaskDef> LoadTasks()
    {
        var list = new List<TaskDef>();
        foreach (var dir in Directory.GetDirectories(Paths.Tasks))
        {
            var file = Path.Combine(dir, "task.json");
            if (!File.Exists(file)) continue;
            var j = ReadJson(file).AsObject();
            var t = new TaskDef
            {
                Id = Str(j, "id") ?? Path.GetFileName(dir),
                Title = Str(j, "title") ?? "",
                Category = Str(j, "category") ?? "",
                Kind = Str(j, "kind") ?? "batch",
                Group = Str(j, "group") ?? (Str(j, "kind") switch { "server" => "server", "gui" => "ui", _ => "core" }),
                Summary = Str(j, "summary") ?? "",
                Compare = Str(j, "compare") ?? "exact",
                Order = j["order"]?.GetValue<int>() ?? 99,
                Tolerance = j["tolerance"]?.GetValue<double>() ?? 1e-9,
                OutputFile = j["output_file"] as JsonObject,
                OutputDir = j["output_dir"] as JsonObject,
                Profiles = StrList(j["profiles"]),
                Driver = Str(j, "driver"),
                Restart = j["restart"]?.GetValue<bool>() ?? false,
                WindowTitle = Str(j, "window_title"),
                ShotsSize = Str(j, "shots_size"),
                WindowsDesktop = Str(j, "windows_desktop"),
                Does = (j["about"] as JsonObject) is { } ab1 ? Str(ab1, "does") ?? "" : "",
                Measures = (j["about"] as JsonObject) is { } ab2 ? Str(ab2, "measures") ?? "" : "",
                Checked = (j["about"] as JsonObject) is { } ab3 ? Str(ab3, "checked") ?? "" : "",
                Dir = dir,
            };
            foreach (var (name, node) in j["sizes"]!.AsObject())
            {
                var s = node!.AsObject();
                t.Sizes[name] = new SizeDef
                {
                    Args = s["args"]?.AsArray().Select(a => a!.GetValue<string>()).ToList() ?? new(),
                    Requests = s["requests"]?.GetValue<int>() ?? 0,
                    Concurrency = s["concurrency"]?.GetValue<int>() ?? 1,
                    DriverArgs = s["driver_args"] as JsonObject,
                };
            }
            list.Add(t);
        }
        return list.OrderBy(t => t.Order).ToList();
    }

    public static List<LangDef> LoadLanguages()
    {
        var list = new List<LangDef>();
        foreach (var dir in Directory.GetDirectories(Paths.Languages))
        {
            var file = Path.Combine(dir, "lang.json");
            if (!File.Exists(file)) continue;
            try { list.Add(ParseLang(ReadJson(file).AsObject(), dir)); }
            catch (Exception e) { Log.Error($"{Paths.Rel(file)}: {e.Message}"); }
        }
        return list.OrderBy(l => l.Order).ThenBy(l => l.Id).ToList();
    }

    static LangDef ParseLang(JsonObject j, string dir)
    {
        var l = new LangDef
        {
            Id = Str(j, "id") ?? Path.GetFileName(dir),
            Name = Str(j, "name") ?? Path.GetFileName(dir),
            Family = Str(j, "family") ?? "",
            Typing = Str(j, "typing") ?? "",
            Execution = Str(j, "execution") ?? "",
            Description = Str(j, "description") ?? "",
            Website = Str(j, "website") ?? "",
            Order = j["order"]?.GetValue<int>() ?? 100,
            Source = Str(j, "source") ?? "src/{task}",
            Dir = dir,
        };
        if (j["comments"] is JsonObject c)
        {
            l.LineComments = StrList(c["line"]);
            if (c["block"] is JsonArray blocks)
                foreach (var b in blocks)
                {
                    var pair = StrList(b);
                    if (pair.Count == 2) l.BlockComments.Add((pair[0], pair[1]));
                }
        }
        l.ImportPatterns = StrList(j["imports"]);
        l.ThirdParty = StrList(j["third_party"]);

        foreach (var vn in j["variants"]?.AsArray() ?? new JsonArray())
        {
            var v = vn!.AsObject();
            var vd = new VariantDef
            {
                Id = Str(v, "id") ?? "default",
                Label = Str(v, "label") ?? Str(v, "id") ?? "default",
                Platforms = StrList(v["platforms"]),
                Arch = StrList(v["arch"]),
                Env = Str(v, "env"),
                Version = v["version"] is JsonArray va ? StrList(va) : null,
                Run = StrList(v["run"]),
                Artifact = Str(v, "artifact"),
                Default = v["default"]?.GetValue<bool>() ?? true,
                Notes = Str(v, "notes"),
                Tasks = StrList(v["tasks"]),
                Source = Str(v, "source"),
                ThirdParty = StrList(v["third_party"]),
                FirstParty = StrList(v["first_party"]),
                DropLeadingBlankLines = v["drop_leading_blank_lines"]?.GetValue<bool>() ?? false,
            };
            if (v["task_status"] is JsonObject ts)
                foreach (var (tid, tn) in ts) vd.TaskStatus[tid] = ParseTask(tn);
            if (v["build"] is JsonArray build)
                foreach (var cmd in build) vd.Build.Add(StrList(cmd));
            if (v["set_env"] is JsonObject se)
                foreach (var (k, val) in se)
                {
                    // Either "value" or {"darwin": "...", "linux": "...", "windows": "...", "default": "..."}
                    var chosen = val is JsonObject perOs ? perOs[Plat.Os] ?? perOs["default"] : val;
                    if (chosen != null) vd.SetEnv[k] = chosen.GetValue<string>();
                }
            if (v["tools"] is JsonObject tools)
                foreach (var (name, cand) in tools)
                {
                    // Either ["a","b"] or {"windows":[...], "darwin":[...], "linux":[...], "default":[...]}
                    if (cand is JsonObject perOs)
                        vd.Tools[name] = StrList(perOs[Plat.Os] ?? perOs["default"]);
                    else
                        vd.Tools[name] = StrList(cand);
                }
            l.Variants.Add(vd);
        }

        if (j["tasks"] is JsonObject tasks)
            foreach (var (id, tn) in tasks)
            {
                l.Tasks[id] = ParseTask(tn);
            }
        return l;
    }

    static LangTask ParseTask(JsonNode? tn)
    {
        var t = new LangTask();
        if (tn is JsonObject to)
        {
            t.Status = Str(to, "status") ?? "implemented";
            t.Reason = Str(to, "reason");
            t.Notes = Str(to, "notes");
            t.Platforms = StrList(to["platforms"]);
        }
        return t;
    }

    static string? Str(JsonObject o, string key) => o[key] is JsonValue v && v.TryGetValue<string>(out var s) ? s : null;

    static List<string> StrList(JsonNode? n) => n switch
    {
        JsonArray a => a.Select(x => x!.GetValue<string>()).ToList(),
        JsonValue v when v.TryGetValue<string>(out var s) => new List<string> { s },
        _ => new List<string>(),
    };

    /// <summary>Extra PATH folders and environment variables from config/local.json.</summary>
    public static (List<string> Path, Dictionary<string, string> Env) LocalEnv()
    {
        var file = Path.Combine(Paths.Config, "local.json");
        var env = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        if (!File.Exists(file)) return (new(), env);
        var j = ReadJson(file);
        var path = StrList(j["path"]).Select(Util.ExpandEnv).ToList();
        if (j["env"] is JsonObject e)
            foreach (var (k, v) in e) env[k] = Util.ExpandEnv(v!.GetValue<string>());
        return (path, env);
    }

    /// <summary>Logical CPUs the measured programs must not run on (config/local.json "exclude_cpus"),
    /// e.g. a core that produces wrong results. Applied on Windows through the Job Object affinity.</summary>
    public static List<int> ExcludedCpus()
    {
        var file = Path.Combine(Paths.Config, "local.json");
        if (!File.Exists(file) || ReadJson(file)["exclude_cpus"] is not JsonArray a) return new();
        return a.Select(x => x!.GetValue<int>()).Where(c => c is >= 0 and < 64 && c < Environment.ProcessorCount).Distinct().Order().ToList();
    }

    /// <summary>Optional machine-specific overrides in config/local.json (git-ignored), e.g.
    /// { "tools": { "java": "C:/Program Files/Microsoft/jdk-25/bin/java.exe", "kotlin/jvm/java": "..." } }</summary>
    public static Dictionary<string, string> LocalToolOverrides()
    {
        var file = Path.Combine(Paths.Config, "local.json");
        var d = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        if (!File.Exists(file)) return d;
        if (ReadJson(file)["tools"] is JsonObject tools)
            foreach (var (k, v) in tools) d[k] = v!.GetValue<string>();
        return d;
    }
}
