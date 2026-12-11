// Shots.cs - `bench shots`: a screenshot of every GUI task's window, for the report.
//
// The GUI tasks (kind "gui" in task.json: ui-window, ui-list, biz-desktop, photo-edit) run through
// the normal Runner path (build, drivers such as the records server, verification), once, at size
// small, with BENCH_HOLD_MS=3000 in the environment (tasks/ui-window/README.md, "Screenshot
// hold"): after printing its output the program keeps its window open, event loop running, for
// three seconds. The capture runs as the Runner's "while running" callback:
//
//   1. wait until the program has written its output to stdout (as many bytes as the expected
//      output, or no new bytes for 0.5 s), then 400 ms more for painting;
//   2. find the window: top-level, visible, titled as the task's "window_title", preferring one
//      owned by the started process or its descendants (launchers such as java, dotnet or a shell
//      script start children);
//   3. capture it (ShotCapture.cs, per OS) and write results/shots/<label>/<file>.png.
//
// A program that does not honour the hold has usually closed its window by then: that is
// "closed-early", not a failure of the run. The program's output is still verified as usual.
//
// results/shots/<label>/shots.json keeps one entry per language/variant/task (the latest attempt):
//   lang, lang_name, variant, variant_label, task, title, os, label, toolkit, file, width, height,
//   date, status (ok | closed-early | no-window | capture-failed | run-failed), message, run_status.
// `bench report` copies the PNGs next to docs/index.html and lists them (Report.Shots).
using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO.Compression;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Bench;

static class Shots
{
    public const int HoldMs = 3000;

    /// <summary>The `shots` command. Returns 1 if a run itself failed (build, output), else 0.</summary>
    public static int Run(RunOptions o)
    {
        var guiTasks = Config.LoadTasks().Where(t => t.Kind == "gui" && (o.Tasks == null || o.Tasks.Contains(t.Id))).ToList();
        var gui = guiTasks.Select(t => t.Id).ToHashSet();
        if (gui.Count == 0) { Log.Error("no GUI task selected (shots covers tasks with \"kind\": \"gui\")"); return 2; }
        if (Gui.Unavailable() is string why) { Log.Error($"cannot take screenshots here: {why}"); return 1; }
        o.Runs = 1;
        o.Warmup = 0;
        o.Save = false;   // screenshots never write results/runs
        o.Shots = new ShotSession(o.Label);
        // Most windows look the same at any size; a task can ask for a bigger one ("shots_size",
        // e.g. photo-edit, whose small image is only 128x96). One Runner pass per size.
        var results = new List<ResultEntry>();
        foreach (var bySize in guiTasks.GroupBy(t => t.ShotsSize ?? "small"))
        {
            o.Tasks = bySize.Select(t => t.Id).ToHashSet();
            o.Size = bySize.Key;
            results.AddRange(Runner.Execute(o).Results);
        }

        var shots = o.Shots.Recorded;
        Log.Info("\n" + Log.Bold("Screenshots  ") + string.Join("   ", shots.GroupBy(s => s.Status).OrderBy(g => g.Key).Select(g => $"{g.Key}: {g.Count()}"))
                 + Log.Dim($"   -> {Paths.Rel(o.Shots.Dir)}/"));
        foreach (var s in shots.Where(s => s.Status != "ok"))
            Log.Info(Log.Dim($"  {s.Lang}/{s.Variant}/{s.Task}: {s.Status}  {s.Message}"));
        var bad = results.Where(r => r.Status is "wrong-output" or "runtime-error" or "timeout" or "build-failed" or "error").ToList();
        foreach (var b in bad) Log.Info(Log.Red($"  {b.Lang}/{b.Variant}/{b.Task}: {b.Status}") + $"  {b.Message}");
        return bad.Count == 0 ? 0 : 1;
    }
}

/// <summary>One shots.json entry.</summary>
sealed class ShotEntry
{
    public string Lang = "", LangName = "", Variant = "", VariantLabel = "", Task = "", Title = "", Os = "", Label = "", Toolkit = "";
    public string File = "", Status = "", Message = "", RunStatus = "";
    public int Width, Height;
    public DateTimeOffset Date;

    public string Key => $"{Lang}/{Variant}/{Task}";

    public JsonObject ToJson() => new()
    {
        ["lang"] = Lang, ["lang_name"] = LangName, ["variant"] = Variant, ["variant_label"] = VariantLabel, ["task"] = Task,
        ["title"] = Title, ["os"] = Os, ["label"] = Label, ["toolkit"] = Toolkit, ["file"] = File,
        ["width"] = Width, ["height"] = Height, ["date"] = Date.ToString("o"),
        ["status"] = Status, ["message"] = Message, ["run_status"] = RunStatus,
    };

    public static ShotEntry FromJson(JsonObject j)
    {
        string S(string k) => j[k] is JsonValue v && v.TryGetValue<string>(out var s) ? s : "";
        int I(string k) => j[k] is JsonValue v && v.TryGetValue<int>(out var i) ? i : 0;
        return new ShotEntry
        {
            Lang = S("lang"), LangName = S("lang_name"), Variant = S("variant"), VariantLabel = S("variant_label"), Task = S("task"),
            Title = S("title"), Os = S("os"), Label = S("label"), Toolkit = S("toolkit"), File = S("file"),
            Width = I("width"), Height = I("height"),
            Date = DateTimeOffset.TryParse(S("date"), out var d) ? d : default,
            Status = S("status"), Message = S("message"), RunStatus = S("run_status"),
        };
    }

    /// <summary>Reads a shots.json file (an array of entries).</summary>
    public static List<ShotEntry> Load(string path)
    {
        if (!System.IO.File.Exists(path)) return new();
        return (Config.ReadJson(path) as JsonArray ?? new JsonArray()).OfType<JsonObject>().Select(FromJson).ToList();
    }
}

/// <summary>The state of one `bench shots` run: what was captured, written as it goes.</summary>
sealed class ShotSession
{
    sealed class Pending
    {
        public string Status = "", Message = "", File = "";
        public int Width, Height;
    }

    public readonly string Dir;
    readonly string label, jsonPath;
    readonly Dictionary<string, ShotEntry> entries;
    readonly ConcurrentDictionary<string, Pending> pending = new();
    public readonly List<ShotEntry> Recorded = new();
    int permissionHintShown;

    public ShotSession(string label)
    {
        this.label = label;
        Dir = Path.Combine(Paths.Shots, Util.Slug(label));
        jsonPath = Path.Combine(Dir, "shots.json");
        Directory.CreateDirectory(Dir);
        entries = ShotEntry.Load(jsonPath).ToDictionary(e => e.Key);
    }

    static string Key(ResolvedVariant rv, TaskDef task) => $"{rv.Lang.Id}/{rv.Variant.Id}/{task.Id}";

    /// <summary>File name of a screenshot: &lt;lang&gt;[--&lt;variant&gt;]--&lt;task&gt;.png; the variant is left out for the
    /// language's first (main) variant.</summary>
    static string FileName(ResolvedVariant rv, TaskDef task) =>
        rv.Lang.Id + (rv.Lang.Variants.FirstOrDefault()?.Id == rv.Variant.Id ? "" : "--" + rv.Variant.Id) + "--" + task.Id + ".png";

    /// <summary>The program's environment in shots mode.</summary>
    public Dictionary<string, string> Env(Dictionary<string, string> env)
    {
        var e = new Dictionary<string, string>(env, StringComparer.Ordinal) { ["BENCH_HOLD_MS"] = Shots.HoldMs.ToString() };
        // The capture reads X11 windows; GTK 4 would otherwise pick Wayland where it can (WSLg).
        // On XWayland GTK 4 draws with GL, and XGetImage of a GL window is blank, so the shot also
        // asks for its software (cairo) renderer. Shots only: measured runs keep the defaults.
        if (OperatingSystem.IsLinux()) { e["GDK_BACKEND"] = "x11"; e["GSK_RENDERER"] = "cairo"; }
        return e;
    }

    /// <summary>Runner callback while the GUI program runs: waits for its output, captures its window.</summary>
    public void Capture(RunningProcess rp, ResolvedVariant rv, TaskDef task, string? expected)
    {
        var p = new Pending();
        try { CaptureCore(rp, rv, task, expected, p); }
        catch (Exception e) { p.Status = "capture-failed"; p.Message = $"{e.GetType().Name}: {e.Message}"; }
        pending[Key(rv, task)] = p;
    }

    void CaptureCore(RunningProcess rp, ResolvedVariant rv, TaskDef task, string? expected, Pending p)
    {
        const string Closed = "window closed before capture (does the program honour BENCH_HOLD_MS?)";
        // 1. The output: as many bytes as the expected output (normalised, so a program's own output
        //    is at least as long), or, without an expected output, no new bytes for 0.5 s.
        long want = expected != null ? Encoding.UTF8.GetByteCount(Verify.Normalize(expected)) : long.MaxValue;
        var clock = Stopwatch.StartNew();
        long last = -1;
        double stableSince = 0;
        while (true)
        {
            if (rp.HasExited()) { (p.Status, p.Message) = ("closed-early", Closed); return; }
            long n = rp.StdoutBytes();
            if (n >= want) break;
            if (n != last) { last = n; stableSince = clock.Elapsed.TotalMilliseconds; }
            else if (n > 0 && clock.Elapsed.TotalMilliseconds - stableSince > 500) break;
            if (clock.Elapsed.TotalSeconds > 120) { (p.Status, p.Message) = ("no-window", "no output after 120 s"); return; }
            Thread.Sleep(10);
        }
        Thread.Sleep(400);   // let the toolkit finish painting
        if (rp.HasExited()) { (p.Status, p.Message) = ("closed-early", Closed); return; }

        // 2. + 3. Find the window and capture it.
        var title = task.WindowTitle ?? throw new InvalidOperationException($"tasks/{task.Id}/task.json has no \"window_title\"");
        var cap = ShotCapture.Capture(title, rp.Pids);
        if (rp.HasExited()) { (p.Status, p.Message) = ("closed-early", Closed + " (it closed during the capture)"); return; }
        if (cap.PermissionDenied && Interlocked.Exchange(ref permissionHintShown, 1) == 0) Log.Warn(ShotCapture.MacPermissionHint);
        if (cap.Status != "ok") { (p.Status, p.Message) = (cap.Status, cap.Message ?? ""); return; }

        var png = cap.Png ?? Png.Encode(cap.Image!.Width, cap.Image.Height, cap.Image.Rgb);
        var size = Png.Size(png) ?? (0, 0);
        var file = FileName(rv, task);
        File.WriteAllBytes(Path.Combine(Dir, file), png);
        (p.Status, p.Message, p.File, p.Width, p.Height) = ("ok", cap.Message ?? "", file, size.W, size.H);
    }

    /// <summary>Runner callback after each task: records the attempt (with the run's own status) in shots.json.</summary>
    public void Record(ResolvedVariant rv, TaskDef task, ResultEntry run)
    {
        if (task.Kind != "gui" || run.Status is "unsupported" or "todo" or "missing-toolchain" or "no-display") return;
        var key = Key(rv, task);
        pending.TryRemove(key, out var p);
        // No picture because the run itself failed (build, start, crash): say that rather than "closed-early".
        if ((p == null || p.Status != "ok") && run.Status != "ok")
            p = new Pending { Status = "run-failed", Message = run.Status + (run.Message != null ? $": {Trim(run.Message)}" : "") };
        p ??= new Pending { Status = "no-window", Message = "the capture did not run" };

        var vNotes = rv.Variant.TaskStatus.GetValueOrDefault(task.Id)?.Notes;
        var lNotes = rv.Lang.Tasks.GetValueOrDefault(task.Id)?.Notes;
        var e = new ShotEntry
        {
            Lang = rv.Lang.Id, LangName = rv.Lang.Name, Variant = rv.Variant.Id, VariantLabel = rv.Variant.Label, Task = task.Id,
            Title = task.WindowTitle ?? "", Os = Plat.Os, Label = label,
            // A GUI-toolkit variant (own sources) describes its toolkit in its notes; otherwise the task's notes do.
            Toolkit = vNotes ?? (rv.Variant.Source != null ? rv.Variant.Notes : lNotes) ?? "",
            File = p.File, Width = p.Width, Height = p.Height, Date = DateTimeOffset.Now,
            Status = p.Status, Message = p.Message, RunStatus = run.Status,
        };
        // A failed attempt must not leave an older picture behind under the same name.
        if (e.Status != "ok")
        {
            var stale = Path.Combine(Dir, FileName(rv, task));
            if (File.Exists(stale)) File.Delete(stale);
        }
        entries[key] = e;
        Recorded.Add(e);
        Save();
        Log.Info(e.Status == "ok" ? Log.Dim($"                shot {e.Width}x{e.Height} {Paths.Rel(Path.Combine(Dir, e.File))}")
                                  : Log.Yellow($"                shot {e.Status}") + Log.Dim("  " + Trim(e.Message)));
    }

    void Save()
    {
        var arr = new JsonArray(entries.Values.OrderBy(e => e.Lang).ThenBy(e => e.Variant).ThenBy(e => e.Task).Select(e => (JsonNode)e.ToJson()).ToArray());
        var tmp = jsonPath + ".tmp";
        File.WriteAllText(tmp, arr.ToJsonString(new JsonSerializerOptions { WriteIndented = true, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping }) + "\n");
        File.Move(tmp, jsonPath, overwrite: true);
    }

    static string Trim(string s)
    {
        s = s.Replace('\r', ' ').Replace('\n', ' ').Trim();
        return s.Length <= 300 ? s : s[..300] + "...";
    }
}

/// <summary>An opaque 8-bit RGB image, rows top to bottom.</summary>
sealed record RgbImage(int Width, int Height, byte[] Rgb);

/// <summary>A minimal PNG writer (8-bit RGB, no alpha) and reader of the image size.</summary>
static class Png
{
    static readonly uint[] CrcTable = Enumerable.Range(0, 256).Select(n =>
    {
        uint c = (uint)n;
        for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
        return c;
    }).ToArray();

    static uint Crc(ReadOnlySpan<byte> data, uint crc = 0xFFFFFFFFu)
    {
        foreach (var b in data) crc = CrcTable[(crc ^ b) & 0xFF] ^ (crc >> 8);
        return crc;
    }

    public static byte[] Encode(int width, int height, byte[] rgb)
    {
        int stride = width * 3;
        if (rgb.Length < stride * height) throw new ArgumentException("pixel buffer too small");
        // Filtered scanlines: per row the filter (None, Sub, Up, Average, Paeth) with the smallest sum
        // of absolute values, the usual heuristic. Screenshots compress far better than unfiltered.
        var raw = new byte[(stride + 1) * height];
        var cand = new byte[5][];
        for (int f = 0; f < 5; f++) cand[f] = new byte[stride];
        for (int y = 0; y < height; y++)
        {
            int row = y * stride, up = row - stride;
            int best = 0;
            long bestSum = long.MaxValue;
            for (int f = 0; f < 5; f++)
            {
                long sum = 0;
                var c = cand[f];
                for (int x = 0; x < stride; x++)
                {
                    int cur = rgb[row + x];
                    int a = x >= 3 ? rgb[row + x - 3] : 0;
                    int b = y > 0 ? rgb[up + x] : 0;
                    int cc = x >= 3 && y > 0 ? rgb[up + x - 3] : 0;
                    int pred = f switch
                    {
                        0 => 0,
                        1 => a,
                        2 => b,
                        3 => (a + b) >> 1,
                        _ => Paeth(a, b, cc),
                    };
                    byte v = (byte)(cur - pred);
                    c[x] = v;
                    sum += v < 128 ? v : 256 - v;
                }
                if (sum < bestSum) { bestSum = sum; best = f; }
            }
            raw[y * (stride + 1)] = (byte)best;
            Buffer.BlockCopy(cand[best], 0, raw, y * (stride + 1) + 1, stride);
        }
        byte[] idat;
        using (var ms = new MemoryStream())
        {
            using (var z = new ZLibStream(ms, CompressionLevel.SmallestSize, leaveOpen: true)) z.Write(raw);
            idat = ms.ToArray();
        }
        var ihdr = new byte[13];
        WriteBE(ihdr, 0, (uint)width);
        WriteBE(ihdr, 4, (uint)height);
        ihdr[8] = 8;   // bit depth
        ihdr[9] = 2;   // colour type: truecolour (RGB)
        using var png = new MemoryStream();
        png.Write([0x89, (byte)'P', (byte)'N', (byte)'G', 0x0D, 0x0A, 0x1A, 0x0A]);
        Chunk(png, "IHDR", ihdr);
        Chunk(png, "IDAT", idat);
        Chunk(png, "IEND", []);
        return png.ToArray();
    }

    static int Paeth(int a, int b, int c)
    {
        int p = a + b - c, pa = Math.Abs(p - a), pb = Math.Abs(p - b), pc = Math.Abs(p - c);
        return pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
    }

    static void Chunk(Stream s, string type, byte[] data)
    {
        var head = new byte[8];
        WriteBE(head, 0, (uint)data.Length);
        Encoding.ASCII.GetBytes(type, 0, 4, head, 4);
        s.Write(head);
        s.Write(data);
        var crc = new byte[4];
        WriteBE(crc, 0, Crc(data, Crc(head.AsSpan(4, 4))) ^ 0xFFFFFFFFu);
        s.Write(crc);
    }

    static void WriteBE(byte[] b, int at, uint v)
    {
        b[at] = (byte)(v >> 24); b[at + 1] = (byte)(v >> 16); b[at + 2] = (byte)(v >> 8); b[at + 3] = (byte)v;
    }

    /// <summary>Width and height from a PNG's IHDR, or null if it is not a PNG.</summary>
    public static (int W, int H)? Size(byte[] png)
    {
        if (png.Length < 24 || png[0] != 0x89 || png[1] != (byte)'P' || png[12] != (byte)'I' || png[13] != (byte)'H') return null;
        static int BE(byte[] b, int at) => (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3];
        return (BE(png, 16), BE(png, 20));
    }
}
