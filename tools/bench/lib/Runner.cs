// Runner.cs - the build -> run -> verify -> record loop.
//
// For every selected language variant and task:
//   1. resolve the toolchain (missing tools => "missing-toolchain")
//   2. build into build/<lang>/<variant>/<task>/ (timed; artifact size recorded)
//   3. run `warmup` unmeasured + `runs` measured times, verifying the output of every run
//   4. summarise each metric (median/min/max/mean/stdev) and append to the results file
using System.Runtime.InteropServices;

namespace Bench;

sealed class RunOptions
{
    public HashSet<string>? Langs, Tasks, Variants;
    public string Size = "default";
    public int Runs = 5, Warmup = 1;
    public TimeSpan Timeout = TimeSpan.FromMinutes(5);
    public string Label = HostProbe.DefaultLabel();
    public bool Save = true;
    public bool AllVariants;          // include variants marked "default": false
    public bool RecordExpected;       // `expect` command: write expected outputs instead of checking
    public bool Verbose;
    public ShotSession? Shots;        // `shots` command: GUI programs hold their window, the harness captures it
}

static class Runner
{
    public static RunFile Execute(RunOptions o)
    {
        var tasks = Config.LoadTasks().Where(t => o.Tasks == null || o.Tasks.Contains(t.Id)).ToList();
        var langs = Config.LoadLanguages().Where(l => o.Langs == null || o.Langs.Contains(l.Id)).ToList();
        Directory.CreateDirectory(Paths.Tmp);
        AppDrivers.RecordExpected = o.RecordExpected;
        if (!DataGen.EnsureAll()) throw new InvalidOperationException("input data does not match tasks/data-checksums.json");

        var run = new RunFile
        {
            RunId = DateTimeOffset.Now.ToString("yyyyMMdd-HHmmss"),
            Label = o.Label,
            Started = DateTimeOffset.Now,
            Host = HostProbe.Probe(o.Label),
            Settings = new RunSettings { Size = o.Size, Runs = o.Runs, Warmup = o.Warmup, TimeoutSec = o.Timeout.TotalSeconds, ExcludedCpus = Config.ExcludedCpus(),
                PrivateDesktopTasks = tasks.Where(t => UsesPrivateDesktop(t, o)).Select(t => t.Id).ToList() },
        };
        var file = Path.Combine(Paths.Results, Util.Slug(o.Label), run.RunId + ".json");

        foreach (var lang in langs)
        {
            var variants = lang.Variants.Where(v => v.AvailableOnThisPlatform
                && (o.Variants == null ? (v.Default || o.AllVariants) : o.Variants.Contains(v.Id))).ToList();
            if (variants.Count == 0)
            {
                Log.Info(Log.Dim($"{lang.Name}: no variant for {Plat.Os}/{Plat.Arch}"));
                continue;
            }
            foreach (var v in variants)
            {
                var rv = Toolchain.Resolve(lang, v);
                run.Toolchains.Add(new ToolchainInfo
                {
                    Lang = lang.Id, Variant = v.Id, Label = v.Label, Tools = rv.Tools, Missing = rv.Missing,
                    Version = rv.Ok ? rv.Version : "",
                });
                Log.Info(Log.Bold($"\n{lang.Name} [{v.Label}]") + "  " + Log.Dim(rv.Ok ? rv.Version : "missing: " + string.Join(", ", rv.Missing) + (rv.EnvError ?? "")));
                foreach (var task in tasks.Where(t => v.RunsTask(t.Id)))
                {
                    Log.Running(Log.Dim($"  {task.Id,-13} running..."), $"{lang.Name} [{v.Label}] {task.Id}");
                    var entry = RunOne(rv, task, o);
                    Log.RunningDone();
                    entry.At = DateTimeOffset.Now;
                    run.Results.Add(entry);
                    PrintLine(entry);
                    o.Shots?.Record(rv, task, entry);
                    if (o.Save) { run.Finished = DateTimeOffset.Now; BenchJson.WriteRun(file, run); }
                }
            }
        }
        run.Finished = DateTimeOffset.Now;
        if (o.Save && run.Results.Count > 0)
        {
            BenchJson.WriteRun(file, run);
            Log.Info($"\nSaved {Paths.Rel(file)}");
        }
        return run;
    }

    static ResultEntry RunOne(ResolvedVariant rv, TaskDef task, RunOptions o)
    {
        var e = new ResultEntry { Lang = rv.Lang.Id, Variant = rv.Variant.Id, Task = task.Id };
        var lt = rv.Lang.TaskStatus(task.Id, null, rv.Variant);
        if (lt.Status != "implemented") { e.Status = lt.Status; e.Message = lt.Reason; return e; }
        var src = rv.Lang.SourcePath(task.Id, rv.Variant);
        if (!File.Exists(src)) { e.Status = "todo"; e.Message = $"source file missing: {Paths.Rel(src)}"; return e; }
        if (!rv.Ok) { e.Status = "missing-toolchain"; e.Message = rv.EnvError ?? "not found: " + string.Join(", ", rv.Missing); return e; }
        if (!task.Sizes.TryGetValue(o.Size, out var size)) { e.Status = "error"; e.Message = $"task has no size '{o.Size}'"; return e; }
        if (task.Kind == "gui" && Gui.Unavailable() is string why) { e.Status = "no-display"; e.Message = why; return e; }
        if (task.Driver != null && !AppDrivers.Exists(task.Driver)) { e.Status = "error"; e.Message = $"unknown driver '{task.Driver}' in task.json"; return e; }
        if (task.Restart && AppDrivers.Server(task.Driver) == null) { e.Status = "error"; e.Message = "\"restart\": true needs a server driver"; return e; }

        var outDir = Path.Combine(Paths.Build, rv.Lang.Id, rv.Variant.Id, task.Id);
        try { if (Directory.Exists(outDir)) Directory.Delete(outDir, true); } catch { }
        Directory.CreateDirectory(outDir);
        var vars = Toolchain.Vars(rv, task.Id, outDir);
        // A private scratch folder per language/variant/task, so concurrent runs never share output files.
        var tmpDir = Path.Combine(Paths.Tmp, rv.Lang.Id, rv.Variant.Id, task.Id);
        Directory.CreateDirectory(tmpDir);
        vars["tmp"] = tmpDir;

        // ---- build -------------------------------------------------------------------------
        double buildMs = 0;
        foreach (var cmd in rv.Variant.Build)
        {
            var argv = cmd.Select(a => Toolchain.Expand(a, vars)).ToList();
            var (code, output, ms, timedOut) = ProcessRun.Simple(argv[0], argv.Skip(1), outDir, rv.Env, TimeSpan.FromMinutes(10));
            buildMs += ms;
            if (o.Verbose && output.Length > 0) Log.Info(Log.Dim(output));
            if (code != 0 || timedOut)
            {
                e.Status = "build-failed";
                e.Message = $"`{string.Join(' ', argv.Select(Path.GetFileName))}` exited {code}: {Tail(output, 1500)}";
                return e;
            }
        }
        if (rv.Variant.Build.Count > 0) e.BuildMs = Math.Round(buildMs, 1);
        if (rv.Variant.Artifact != null) e.ArtifactBytes = Util.SizeOf(Toolchain.Expand(rv.Variant.Artifact, vars));

        // ---- runs ----------------------------------------------------------------------------
        var expectedFile = task.ExpectedPath(o.Size);
        string? expected = File.Exists(expectedFile) ? File.ReadAllText(expectedFile) : null;
        if (expected == null && !o.RecordExpected && task.ComparesStdout)
        { e.Status = "error"; e.Message = $"no expected output {Paths.Rel(expectedFile)} (run the `expect` command)"; return e; }

        int total = o.Warmup + o.Runs;
        for (int i = 0; i < total; i++)
        {
            bool measured = i >= o.Warmup;
            // App tasks start every run from an empty {tmp}: a journal or copied files left by the
            // previous run must not change what this run sees.
            if (task.IsApp) EmptyDir(tmpDir);
            int port = task.Kind == "server" || task.Driver != null ? HttpLoad.FreePort() : 0;
            vars["port"] = port.ToString();
            var args = size.Args.Select(a => Toolchain.Expand(a, vars)).ToList();
            var spec = Spec(rv, vars, args, outDir, o);
            spec.PrivateDesktop = UsesPrivateDesktop(task, o);
            if (spec.PrivateDesktop)
            {
                // The run owns the screen, so a hung program must not keep it for the full timeout.
                if (spec.Timeout > PrivateDesktopTimeout) spec.Timeout = PrivateDesktopTimeout;
                spec.PrivateDesktopLabel = $"{rv.Lang.Name} [{rv.Variant.Label}]  {task.Id}, size {o.Size}";
            }
            // `bench shots`: the program holds its window open (BENCH_HOLD_MS) while the harness captures it.
            Action<RunningProcess>? shot = null;
            if (o.Shots != null && task.Kind == "gui" && measured)
            {
                spec.Env = o.Shots.Env(spec.Env);
                spec.StreamStdout = true;
                var session = o.Shots;
                shot = rp => session.Capture(rp, rv, task, expected);
            }

            HttpLoadResult? http = null;
            DriverResult? drv = null;
            Measured m;
            if (task.Driver != null) (m, drv) = RunApp(task, o.Size, size, spec, port, tmpDir, phase: 1, shot);
            else if (task.Kind == "server")
                m = ProcessRun.Run(spec, rp => http = HttpLoad.Drive(rp, port, Math.Max(1, size.Requests), size.Concurrency, TimeSpan.FromSeconds(60)));
            else m = ProcessRun.Run(spec, shot);

            // ---- verify ------------------------------------------------------------------
            string? fail = null, status = null;
            bool serverDriver = AppDrivers.Server(task.Driver) != null;
            if (m.StartError != null) (status, fail) = ("error", m.StartError);
            else if (m.TimedOut) (status, fail) = ("timeout", $"exceeded {spec.Timeout.TotalSeconds:0} s" + (spec.PrivateDesktop ? " (private-desktop limit)" : ""));
            else if (task.Kind == "server" && task.Driver == null)
            {
                if (http?.Failure != null)
                {
                    var err = m.StderrText.Trim(); if (err.Length > 400) err = err[..400] + "...";
                    var exit = m.ExitCode != 0 && !(http.Failure.Contains("killed")) ? $" (server exit code {m.ExitCode})" : "";
                    (status, fail) = ("wrong-output", http.Failure + exit + (err.Length > 0 ? $". Server stderr: {err}" : ""));
                }
                else if (m.ExitCode != 0) (status, fail) = ("runtime-error", $"exit code {m.ExitCode} after /shutdown. {Tail(m.StderrText, 400)}");
            }
            // A server driver's failure comes first: it usually is why the program was killed.
            else if (serverDriver && drv?.Error != null) (status, fail) = ("wrong-output", ServerFailure(drv.Error, m));
            else if (m.ExitCode != 0) (status, fail) = ("runtime-error", $"exit code {m.ExitCode}{(serverDriver ? " after shutdown" : "")}: {Tail(m.StderrText, 800)}");
            else if (drv?.Error != null) (status, fail) = ("wrong-output", drv.Error);
            else if (o.RecordExpected)
            {
                RecordExpected(task, o.Size, expectedFile, m.StdoutText, args);
                if (File.Exists(expectedFile)) expected = File.ReadAllText(expectedFile);
            }
            else
            {
                var stdout = rv.Variant.DropLeadingBlankLines ? Verify.DropLeadingBlankLines(m.StdoutText) : m.StdoutText;
                var diff = (task.ComparesStdout ? Verify.CompareOutput(task, expected!, stdout) : null)
                           ?? Verify.CheckOutputFile(task, o.Size, args) ?? Verify.CheckOutputDir(task, o.Size, args);
                if (diff != null) (status, fail) = ("wrong-output", diff);
            }

            // ---- restart (durability check): same arguments and {tmp}, new port ------------
            double? restartMs = null;
            if (fail == null && task.Restart)
            {
                int port2 = HttpLoad.FreePort();
                vars["port"] = port2.ToString();
                var args2 = size.Args.Select(a => Toolchain.Expand(a, vars)).ToList();
                var (m2, drv2) = RunApp(task, o.Size, size, Spec(rv, vars, args2, outDir, o), port2, tmpDir, phase: 2);
                if (m2.StartError != null) (status, fail) = ("error", "restart: " + m2.StartError);
                else if (m2.TimedOut) (status, fail) = ("timeout", $"restart: exceeded {o.Timeout.TotalSeconds:0} s");
                else if (drv2?.Error != null) (status, fail) = ("wrong-output", "restart: " + ServerFailure(drv2.Error, m2));
                else if (m2.ExitCode != 0) (status, fail) = ("runtime-error", $"restart: exit code {m2.ExitCode} after shutdown: {Tail(m2.StderrText, 800)}");
                else if (drv2 != null && drv2.Metrics.TryGetValue("ready_ms", out var r2)) restartMs = r2;
            }
            if (fail != null) { e.Status = status!; e.Message = fail; return e; }
            if (!measured) continue;

            var s = new Dictionary<string, double> { ["wall_ms"] = Math.Round(m.WallMs, 3) };
            void Put(string k, double? val) { if (val.HasValue && !double.IsNaN(val.Value) && !double.IsInfinity(val.Value)) s[k] = Math.Round(val.Value, 3); }
            Put("cpu_ms", m.CpuMs);
            Put("user_ms", m.UserMs);
            Put("sys_ms", m.SysMs);
            Put("cpu_util", m.CpuMs / Math.Max(m.WallMs, 0.001));
            Put("peak_rss_kb", m.PeakRssKb);
            Put("peak_private_kb", m.PeakPrivateKb);
            Put("io_read_bytes", m.IoReadBytes);
            Put("io_write_bytes", m.IoWriteBytes);
            Put("processes", m.Processes);
            if (http != null)
            {
                Put("ready_ms", http.ReadyMs);
                Put("req_per_s", http.ReqPerSec);
                Put("lat_p50_ms", http.P50);
                Put("lat_p90_ms", http.P90);
                Put("lat_p99_ms", http.P99);
                Put("lat_max_ms", http.MaxMs);
                Put("load_ms", http.LoadMs);
                Put("bytes_sent", http.BytesSent);
                Put("bytes_received", http.BytesReceived);
                Put("cpu_ms_per_1k_req", m.CpuMs * 1000.0 / Math.Max(1, http.Requests));
            }
            if (drv != null)
            {
                // The driver's own numbers can't overwrite what the runner measured.
                foreach (var (k, v) in drv.Metrics) if (!s.ContainsKey(k)) Put(k, v);
                if (serverDriver && drv.Metrics.TryGetValue("requests", out var reqs) && reqs > 0)
                    Put("cpu_ms_per_1k_req", m.CpuMs * 1000.0 / reqs);
            }
            Put("restart_ms", restartMs);
            e.Samples.Add(s);
        }
        if (o.RecordExpected && e.Samples.Count == 0 && (task.ComparesStdout || task.OutputFile != null || task.OutputDir != null))
        { e.Status = "ok"; e.Message = "expected output recorded"; return e; }
        e.Status = "ok";
        foreach (var key in e.Samples.SelectMany(x => x.Keys).Distinct())
        {
            var xs = e.Samples.Where(x => x.ContainsKey(key)).Select(x => x[key]).ToList();
            if (xs.Count > 0) e.Summary[key] = Stat.Of(xs);
        }
        return e;
    }

    /// <summary>Deletes everything inside <paramref name="dir"/> (the folder itself stays).</summary>
    static void EmptyDir(string dir)
    {
        Directory.CreateDirectory(dir);
        foreach (var f in Directory.GetFiles(dir)) { File.SetAttributes(f, FileAttributes.Normal); File.Delete(f); }
        foreach (var d in Directory.GetDirectories(dir)) Directory.Delete(d, true);
    }

    /// <summary>Whether this task's program runs on a private desktop (Windows only). The ui-list
    /// task asks for one: out-of-context WinEvent hooks on the interactive desktop (Stardock
    /// Start11's EVENT_OBJECT_CREATE hook in explorer.exe, screen readers) receive one event per
    /// LB_ADDSTRING and made native list boxes several times slower. A hook only sees the desktop
    /// it was registered on. `bench shots` keeps the visible desktop, so the window can be captured.
    /// BENCH_DESKTOP=interactive measures on the interactive desktop on purpose.</summary>
    /// <summary>Time limit for a run on the private desktop: it has the screen, and a hung GUI program
    /// would otherwise hold it for the whole run timeout. Windows ui-list normally takes 1-20 s.</summary>
    static readonly TimeSpan PrivateDesktopTimeout = TimeSpan.FromSeconds(60);

    static bool UsesPrivateDesktop(TaskDef task, RunOptions o) =>
        OperatingSystem.IsWindows() && task.WindowsDesktop == "private" && o.Shots == null
        && !string.Equals(Environment.GetEnvironmentVariable("BENCH_DESKTOP"), "interactive", StringComparison.OrdinalIgnoreCase);

    static ProcSpec Spec(ResolvedVariant rv, Dictionary<string, string> vars, List<string> args, string outDir, RunOptions o)
    {
        var runArgv = rv.Variant.Run.Select(a => Toolchain.Expand(a, vars)).ToList();
        return new ProcSpec { File = runArgv[0], Args = runArgv.Skip(1).Concat(args).ToList(), Cwd = outDir, Env = rv.Env, Timeout = o.Timeout };
    }

    /// <summary>A server driver's failure, with the program's exit code and stderr when they help.</summary>
    static string ServerFailure(string error, Measured m)
    {
        var err = m.StderrText.Trim(); if (err.Length > 400) err = err[..400] + "...";
        var exit = m.ExitCode != 0 && !error.Contains("killed") ? $" (server exit code {m.ExitCode})" : "";
        return error + exit + (err.Length > 0 ? $". Server stderr: {err}" : "");
    }

    /// <summary>Runs one app-task program with its driver (see AppDriver.cs for the contract).
    /// The driver result is never null for a known driver; driver exceptions become errors.</summary>
    static (Measured, DriverResult?) RunApp(TaskDef task, string sizeName, SizeDef size, ProcSpec spec, int port, string tmpDir, int phase,
        Action<RunningProcess>? whileRunning = null)
    {
        static DriverResult Crash(string what, Exception ex) => new($"{what} failed: {ex.GetType().Name}: {ex.Message}", new());

        if (AppDrivers.Server(task.Driver) is { } server)
        {
            DriverResult? d = null;
            var m = ProcessRun.Run(spec, rp =>
            {
                try { d = server.Drive(new DriverContext(rp, port, task, sizeName, size, tmpDir, phase)); }
                catch (Exception ex) { d = Crash($"{server.Id} driver", ex); }
                finally
                {
                    // Safety net: a driver must end the program itself (ServerKit.End). If it did not,
                    // give the program a moment, then kill it so the run can finish.
                    var grace = System.Diagnostics.Stopwatch.StartNew();
                    while (!rp.HasExited() && grace.ElapsedMilliseconds < 2000) Thread.Sleep(5);
                    if (!rp.HasExited())
                    {
                        rp.Killed = true;
                        rp.Kill();
                        var r = d ?? new DriverResult(null, new());
                        d = r with { Error = r.Error != null ? r.Error + "; the program was still running afterwards (killed)"
                                                              : $"{server.Id} driver returned while the program was still running (killed)" };
                    }
                }
            });
            return (m, d ?? new DriverResult($"{server.Id} driver did not finish", new()));
        }

        var client = AppDrivers.Client(task.Driver)!;
        try { client.Start(port, task, sizeName, tmpDir); }
        catch (Exception ex)
        {
            try { client.Finish(); } catch { /* already broken; the start error is what matters */ }
            return (new Measured { StartError = $"{client.Id} driver failed to start: {ex.Message}" }, null);
        }
        Measured mc;
        DriverResult dc;
        try { mc = ProcessRun.Run(spec, whileRunning); }
        finally
        {
            try { dc = client.Finish(); }
            catch (Exception ex) { dc = Crash($"{client.Id} driver", ex); }
        }
        return (mc, dc);
    }

    static void RecordExpected(TaskDef task, string size, string expectedFile, string stdout, List<string> args)
    {
        if (task.ComparesStdout)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(expectedFile)!);
            File.WriteAllText(expectedFile, Verify.Normalize(stdout) + "\n");
        }
        if (task.OutputFile?["expected_json_from"] is { } jsonRef && task.OutputFile["arg"] is { } jArg && File.Exists(args[jArg.GetValue<int>()]))
        {
            // Store a canonical, indented copy so the expected file is readable and diffable.
            var node = System.Text.Json.Nodes.JsonNode.Parse(File.ReadAllBytes(args[jArg.GetValue<int>()]));
            var dest = Path.Combine(task.Dir, jsonRef.GetValue<string>().Replace("{size}", size));
            File.WriteAllText(dest, node!.ToJsonString(new System.Text.Json.JsonSerializerOptions
            { WriteIndented = true, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping }) + "\n");
        }
        if (task.OutputFile?["expected_sha256_from"] is { } shaRef && task.OutputFile["arg"] is { } argIdx)
        {
            var outPath = args[argIdx.GetValue<int>()];
            if (File.Exists(outPath))
                File.WriteAllText(Path.Combine(task.Dir, shaRef.GetValue<string>().Replace("{size}", size)), Util.Sha256File(outPath) + "\n");
        }
        Verify.CheckOutputFile(task, size, args);   // also cleans up the output file
        Verify.RecordOutputDir(task, size, args);   // expected/<size>.dir.sha256 (+ listing), then cleans up
    }

    static void PrintLine(ResultEntry e)
    {
        string status = e.Status switch
        {
            "ok" => Log.Green("ok  "),
            "unsupported" or "todo" => Log.Dim(e.Status),
            "missing-toolchain" or "no-display" => Log.Yellow("skip"),
            _ => Log.Red(e.Status),
        };
        var line = $"  {e.Task,-13} {status}";
        if (e.Summary.TryGetValue("wall_ms", out var w))
        {
            line += $"  {Util.FormatMs(w.Median),9} wall";
            if (e.Summary.TryGetValue("cpu_ms", out var c)) line += $"  {Util.FormatMs(c.Median),9} cpu";
            if (e.Summary.TryGetValue("peak_rss_kb", out var r)) line += $"  {Util.FormatBytes(r.Median * 1024),8} mem";
            if (e.Summary.TryGetValue("req_per_s", out var q)) line += $"  {q.Median,7:0} req/s";
            if (e.Summary.TryGetValue("msgs_per_s", out var mq)) line += $"  {mq.Median,7:0} msg/s";
            if (e.Summary.TryGetValue("restart_ms", out var rs)) line += $"  restart {Util.FormatMs(rs.Median)}";
            if (e.BuildMs.HasValue) line += Log.Dim($"  build {Util.FormatMs(e.BuildMs.Value)}");
        }
        else if (e.Message != null && e.Status != "ok") line += "  " + Log.Dim(Tail(e.Message.Replace('\n', ' '), 160));
        Log.Info(line);
    }

    static string Tail(string s, int n)
    {
        s = s.Trim();
        return s.Length <= n ? s : "..." + s[^n..];
    }
}

/// <summary>Whether GUI tasks can open windows here. Set BENCH_GUI=0 to skip them, BENCH_GUI=1 to force.</summary>
static class Gui
{
    public static string? Unavailable()
    {
        var force = Environment.GetEnvironmentVariable("BENCH_GUI");
        if (force == "0") return "GUI tasks disabled (BENCH_GUI=0)";
        if (force == "1") return null;
        if (OperatingSystem.IsLinux() && string.IsNullOrEmpty(Environment.GetEnvironmentVariable("DISPLAY"))
            && string.IsNullOrEmpty(Environment.GetEnvironmentVariable("WAYLAND_DISPLAY")))
            return "no display (DISPLAY/WAYLAND_DISPLAY not set)";
        if (OperatingSystem.IsWindows() && !Environment.UserInteractive) return "not an interactive desktop session";
        return null;
    }
}

/// <summary>Describes the machine. Deliberately does not record the hostname or user name, so
/// result files are safe to publish.</summary>
static class HostProbe
{
    public static string Cpu()
    {
        try
        {
            if (OperatingSystem.IsWindows())
            {
                using var k = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"HARDWARE\DESCRIPTION\System\CentralProcessor\0");
                return (k?.GetValue("ProcessorNameString") as string)?.Trim() ?? "";
            }
            if (OperatingSystem.IsLinux())
                return File.ReadLines("/proc/cpuinfo").FirstOrDefault(l => l.StartsWith("model name"))?.Split(':', 2)[1].Trim()
                       ?? File.ReadLines("/proc/cpuinfo").FirstOrDefault(l => l.StartsWith("Model"))?.Split(':', 2)[1].Trim() ?? "";
            if (OperatingSystem.IsMacOS())
                return System.Diagnostics.Process.RunAndCaptureText("sysctl", ["-n", "machdep.cpu.brand_string"]).StandardOutput.Trim();
        }
        catch { }
        return "";
    }

    public static string DefaultLabel()
    {
        var cpu = Cpu();
        cpu = System.Text.RegularExpressions.Regex.Replace(cpu, @"\(R\)|\(TM\)|CPU|Processor|\d+-Core|@.*$", "", System.Text.RegularExpressions.RegexOptions.IgnoreCase);
        // WSL shares the Windows machine's CPU, so say so in the label.
        var os = Plat.Os == "linux" && IsWsl() ? "linux-wsl2" : Plat.Os;
        return Util.Slug($"{os}-{Plat.Arch}-{cpu}");
    }

    static bool IsWsl()
    {
        try { return File.ReadAllText("/proc/version").Contains("microsoft", StringComparison.OrdinalIgnoreCase); }
        catch { return false; }
    }

    public static HostInfo Probe(string label) => new()
    {
        Label = label,
        Os = Plat.Os,
        OsVersion = RuntimeInformation.OSDescription,
        Arch = Plat.Arch,
        Cpu = Cpu(),
        Cores = Environment.ProcessorCount,
        MemoryGb = Math.Round(GC.GetGCMemoryInfo().TotalAvailableMemoryBytes / 1073741824.0, 1),
        Dotnet = RuntimeInformation.FrameworkDescription,
    };
}
