// Cli.cs - command-line interface.
namespace Bench;

static class Cli
{
    const string Help = """
        Language benchmark harness

        usage: dotnet tools/bench/bench.cs -- <command> [options]

        commands
          doctor              show which languages/toolchains are available on this machine
          list                list languages, variants and per-task implementation status
          gen [--force]       create the input files in data/ (done automatically by run/check)
          check               build + run every implementation once on the small inputs and verify
          run                 the full benchmark (default inputs, warm-up + measured runs), saved
                              to results/runs/<label>/<timestamp>.json
          expect --lang L     record expected outputs from a reference implementation (python)
          report              regenerate docs/index.html, docs/RESULTS.md and docs/data/*.json
          shots               run every GUI task once (small) with its window held open and save a
                              screenshot of it to results/shots/<label>/ (picked up by `report`)
          stats               print code statistics (lines, comments, imports) per implementation
          selftest <name>     harness self-test: app drivers against in-process fakes, scoring on fixtures
                              (records, browser, orders, chat, scoring or all)
          fingerprint <dir>   print the output_dir fingerprint of a folder (and its listing with -v)

        options
          --lang a,b          only these languages (ids = folder names under languages/)
          --task a,b          only these tasks
          --variant a,b       only these variants (e.g. gcc,msvc)
          --all-variants      include variants that are off by default
          --size small|default
          --runs N            measured runs per task (run: 5, check: 1)
          --warmup N          unmeasured warm-up runs (run: 1, check: 0)
          --timeout SEC       per-run timeout (default 300)
          --label NAME        machine label used for the results folder (default: os-arch-cpu)
          --no-save           do not write a results file or regenerate the report
          -v                  verbose (show build output)
        """;

    public static int Run(string[] argv)
    {
        // Customer names, task output and paths contain non-ASCII text; the Windows console
        // otherwise shows it as '?'.
        try { Console.OutputEncoding = System.Text.Encoding.UTF8; } catch (IOException) { }
        var args = argv.ToList();
        if (args.Count > 0 && args[0] == "--") args.RemoveAt(0);   // `dotnet bench.dll -- cmd`
        if (args.Count == 0 || args[0] is "help" or "-h" or "--help" || args.Contains("--help") || args.Contains("-h")) { Console.WriteLine(Help); return 0; }
        var cmd = args[0];
        // Commands with a positional argument.
        if (cmd is "selftest" or "fingerprint")
        {
            var rest = args.Skip(1).Where(a => a is not ("-v" or "--verbose")).ToList();
            if (rest.Count != 1) { Log.Error($"usage: {cmd} <{(cmd == "selftest" ? "name" : "dir")}>"); return 2; }
            try
            {
                if (cmd == "selftest") return Selftest.Run(rest[0]);
                if (!Directory.Exists(rest[0])) { Log.Error($"not a folder: {rest[0]}"); return 2; }
                var listing = Verify.DirListing(rest[0]);
                if (args.Contains("-v") || args.Contains("--verbose")) foreach (var l in listing) Console.WriteLine(l);
                Console.WriteLine(Verify.DirFingerprint(listing));
                return 0;
            }
            catch (Exception e) { Log.Error(e.Message); return 1; }
        }
        Options opt;
        try { opt = ParseOptions(args.Skip(1).ToList()); }
        catch (Exception e) { Log.Error(e.Message); return 2; }
        try
        {
            switch (cmd)
            {
                case "doctor": return Doctor(opt);
                case "list": return List(opt);
                case "gen":
                    return DataGen.EnsureAll(force: opt.Flags.Contains("force"), writeChecksums: opt.Flags.Contains("write-checksums")) ? 0 : 1;
                case "check":
                {
                    var o = opt.ToRunOptions(defaultRuns: 1, defaultWarmup: 0, defaultSize: "small");
                    o.Save = opt.Flags.Contains("save");
                    var run = Runner.Execute(o);
                    return Summarize(run);
                }
                case "run":
                {
                    var o = opt.ToRunOptions(defaultRuns: 5, defaultWarmup: 1, defaultSize: "default");
                    var run = Runner.Execute(o);
                    Summarize(run);
                    // A test run that saves nothing must not rewrite the published page either.
                    if (!opt.Flags.Contains("no-report") && o.Save) Report.Generate();
                    return 0;
                }
                case "expect":
                {
                    if (opt.Langs == null) { Log.Error("expect needs --lang (the reference implementation, normally python)"); return 2; }
                    foreach (var size in (opt.Size ?? "small,default").Split(','))
                    {
                        var o = opt.ToRunOptions(defaultRuns: 0, defaultWarmup: 1, defaultSize: size);
                        o.Size = size;
                        o.RecordExpected = true;
                        o.Save = false;
                        Runner.Execute(o);
                    }
                    return 0;
                }
                case "report": Report.Generate(); return 0;
                case "shots": return Shots.Run(opt.ToRunOptions(defaultRuns: 1, defaultWarmup: 0, defaultSize: "small"));
                case "stats": return Stats(opt);
                default: Log.Error($"unknown command '{cmd}'"); Console.WriteLine(Help); return 2;
            }
        }
        catch (Exception e)
        {
            Log.Error(e.Message);
            if (opt.Flags.Contains("v")) Console.Error.WriteLine(e);
            return 1;
        }
    }

    static int Summarize(RunFile run)
    {
        var groups = run.Results.GroupBy(r => r.Status).OrderBy(g => g.Key).Select(g => $"{g.Key}: {g.Count()}");
        Log.Info("\n" + Log.Bold("Summary  ") + string.Join("   ", groups));
        var bad = run.Results.Where(r => r.Status is "wrong-output" or "runtime-error" or "timeout" or "build-failed" or "error").ToList();
        foreach (var b in bad) Log.Info(Log.Red($"  {b.Lang}/{b.Variant}/{b.Task}: {b.Status}") + $"  {b.Message}");
        return bad.Count == 0 ? 0 : 1;
    }

    static int Doctor(Options opt)
    {
        Log.Info(Log.Bold($"Host: ") + $"{Plat.Os} {Plat.Arch}, {HostProbe.Cpu()}, {Environment.ProcessorCount} logical cores");
        Log.Info(Log.Bold("Label: ") + HostProbe.DefaultLabel() + "\n");
        foreach (var lang in Config.LoadLanguages().Where(l => opt.Langs == null || opt.Langs.Contains(l.Id)))
        {
            foreach (var v in lang.Variants)
            {
                var name = $"{lang.Name} [{v.Label}]";
                if (!v.AvailableOnThisPlatform) { Log.Info($"  {Log.Dim("n/a ")} {name,-38} {Log.Dim("not for " + Plat.Os + "/" + Plat.Arch)}"); continue; }
                var rv = Toolchain.Resolve(lang, v);
                if (rv.Ok) Log.Info($"  {Log.Green("ok  ")} {name,-38} {rv.Version}" + (v.Default ? "" : Log.Dim("  (off by default)")));
                else Log.Info($"  {Log.Yellow("miss")} {name,-38} {Log.Dim(rv.EnvError ?? "not found: " + string.Join(", ", rv.Missing.Select(m => $"{m} ({string.Join("|", v.Tools[m])})")))}");
            }
        }
        return 0;
    }

    static int List(Options opt)
    {
        var tasks = Config.LoadTasks();
        int w = Math.Max(10, tasks.Max(t => t.Id.Length) + 1);   // column width: the longest task id
        Log.Info($"{"language",-14}" + string.Concat(tasks.Select(t => t.Id.PadRight(w))));
        foreach (var lang in Config.LoadLanguages().Where(l => opt.Langs == null || opt.Langs.Contains(l.Id)))
        {
            var line = $"{lang.Id,-14}";
            foreach (var t in tasks)
            {
                var st = lang.TaskStatus(t.Id);
                var cell = st.Status == "implemented" && !File.Exists(lang.SourcePath(t.Id)) ? "missing" : st.Status switch
                {
                    "implemented" => "yes", "unsupported" => "n/a", _ => st.Status,
                };
                line += cell switch { "yes" => Log.Green(cell.PadRight(w)), "n/a" => Log.Dim(cell.PadRight(w)), _ => Log.Yellow(cell.PadRight(w)) };
            }
            Log.Info(line + Log.Dim("  " + string.Join(", ", lang.Variants.Where(v => v.AvailableOnThisPlatform).Select(v => v.Default ? v.Id : v.Id + "*").Distinct())));
        }
        return 0;
    }

    static int Stats(Options opt)
    {
        var tasks = Config.LoadTasks();
        Log.Info($"{"language",-14}{"task",-10}{"lines",7}{"code",7}{"comment",9}{"bytes",8}  imports");
        foreach (var lang in Config.LoadLanguages().Where(l => opt.Langs == null || opt.Langs.Contains(l.Id)))
            foreach (var t in tasks.Where(t => opt.Tasks == null || opt.Tasks.Contains(t.Id)))
            {
                var s = CodeStats.For(lang, t.Id);
                if (s == null) continue;
                Log.Info($"{lang.Id,-14}{t.Id,-10}{s.Lines,7}{s.CodeLines,7}{s.CommentLines,9}{s.Bytes,8}  {string.Join(", ", s.Imports)}");
            }
        return 0;
    }

    sealed class Options
    {
        public HashSet<string>? Langs, Tasks, Variants;
        public string? Size, Label;
        public int? Runs, Warmup;
        public double? Timeout;
        public HashSet<string> Flags = new();

        public RunOptions ToRunOptions(int defaultRuns, int defaultWarmup, string defaultSize) => new()
        {
            Langs = Langs, Tasks = Tasks, Variants = Variants,
            Size = Size ?? defaultSize,
            Runs = Runs ?? defaultRuns,
            Warmup = Warmup ?? defaultWarmup,
            Timeout = TimeSpan.FromSeconds(Timeout ?? 300),
            Label = Label ?? HostProbe.DefaultLabel(),
            Save = !Flags.Contains("no-save"),
            AllVariants = Flags.Contains("all-variants"),
            Verbose = Flags.Contains("v"),
        };
    }

    static Options ParseOptions(List<string> a)
    {
        var o = new Options();
        for (int i = 0; i < a.Count; i++)
        {
            string Next() => i + 1 < a.Count ? a[++i] : throw new ArgumentException($"{a[i]} needs a value");
            HashSet<string> Set() => Next().Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).ToHashSet();
            switch (a[i])
            {
                case "--lang": case "--langs": o.Langs = Set(); break;
                case "--task": case "--tasks": o.Tasks = Set(); break;
                case "--variant": case "--variants": o.Variants = Set(); break;
                case "--size": o.Size = Next(); break;
                case "--label": o.Label = Next(); break;
                case "--runs": o.Runs = int.Parse(Next()); break;
                case "--warmup": o.Warmup = int.Parse(Next()); break;
                case "--timeout": o.Timeout = double.Parse(Next(), System.Globalization.CultureInfo.InvariantCulture); break;
                case "-v": case "--verbose": o.Flags.Add("v"); break;
                default:
                    if (a[i].StartsWith("--")) o.Flags.Add(a[i][2..]);
                    else throw new ArgumentException($"unexpected argument '{a[i]}'");
                    break;
            }
        }
        return o;
    }
}
