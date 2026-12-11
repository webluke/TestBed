// Toolchain.cs - finds the executables a language variant needs, builds the environment it runs
// in (including the Visual Studio developer environment for MSVC), expands {placeholders} in
// commands, and records toolchain versions.
using System.Diagnostics;
using System.Text.RegularExpressions;

namespace Bench;

/// <summary>A language variant that has been resolved on this machine.</summary>
sealed class ResolvedVariant
{
    public required LangDef Lang;
    public required VariantDef Variant;
    public Dictionary<string, string> Tools = new();           // logical name -> absolute path
    public List<string> Missing = new();                        // logical names not found
    public Dictionary<string, string> Env = new();              // full environment for child processes
    public string? EnvError;
    public bool Ok => Missing.Count == 0 && EnvError == null;
    public string Key => $"{Lang.Id}/{Variant.Id}";
    string? _version;

    public string Version => _version ??= Toolchain.QueryVersion(this);
}

static class Toolchain
{
    static Dictionary<string, string>? _msvcEnv;
    static string? _msvcError;
    static readonly Dictionary<string, string> Overrides = Config.LocalToolOverrides();

    public static ResolvedVariant Resolve(LangDef lang, VariantDef v)
    {
        var r = new ResolvedVariant { Lang = lang, Variant = v };
        var env = CurrentEnv();
        if (v.Env == "msvc")
        {
            var msvc = MsvcEnv();
            if (msvc == null) r.EnvError = _msvcError ?? "Visual Studio C++ tools not found";
            // The Visual Studio environment replaces ours, then config/local.json is layered on top
            // again. Its folders go after the Visual Studio ones so cl/link from VS always win.
            else env = ApplyLocal(new Dictionary<string, string>(msvc, StringComparer.OrdinalIgnoreCase), append: true);
        }
        foreach (var (k, val) in v.SetEnv) env[k] = Util.ExpandEnv(val);
        r.Env = env;

        foreach (var (name, candidates) in v.Tools)
        {
            var path = FindTool(lang.Id, v.Id, name, candidates, env);
            if (path != null) r.Tools[name] = path; else r.Missing.Add(name);
        }
        // Put each tool's folder on PATH so helper programs it launches (linkers, runtimes) are found.
        var extra = r.Tools.Values.Select(Path.GetDirectoryName).Where(d => d != null).Distinct().ToList();
        var pathKey = env.Keys.FirstOrDefault(k => k.Equals("PATH", StringComparison.OrdinalIgnoreCase)) ?? "PATH";
        env[pathKey] = string.Join(Plat.PathSep, extra.Append(env.GetValueOrDefault(pathKey, "")));
        return r;
    }

    public static Dictionary<string, string> CurrentEnv()
    {
        var d = new Dictionary<string, string>(OperatingSystem.IsWindows() ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal);
        foreach (System.Collections.DictionaryEntry e in Environment.GetEnvironmentVariables())
            d[(string)e.Key] = (string?)e.Value ?? "";
        return ApplyLocal(d, append: false);
    }

    /// <summary>Adds config/local.json's { "path": [...], "env": {...} } to an environment.</summary>
    static Dictionary<string, string> ApplyLocal(Dictionary<string, string> d, bool append)
    {
        var (extraPath, extraEnv) = Config.LocalEnv();
        foreach (var (k, v) in extraEnv) d[k] = v;
        if (extraPath.Count > 0)
        {
            var key = d.Keys.FirstOrDefault(k => k.Equals("PATH", StringComparison.OrdinalIgnoreCase)) ?? "PATH";
            var cur = d.GetValueOrDefault(key, "");
            d[key] = append ? string.Join(Plat.PathSep, new[] { cur }.Concat(extraPath))
                            : string.Join(Plat.PathSep, extraPath.Append(cur));
        }
        return d;
    }

    static string? FindTool(string lang, string variant, string name, List<string> candidates, Dictionary<string, string> env)
    {
        foreach (var key in new[] { $"{lang}/{variant}/{name}", $"{lang}/{name}", name })
            if (Overrides.TryGetValue(key, out var o))
                return File.Exists(Util.ExpandEnv(o)) ? Path.GetFullPath(Util.ExpandEnv(o)) : null;

        var pathVar = env.FirstOrDefault(kv => kv.Key.Equals("PATH", StringComparison.OrdinalIgnoreCase)).Value ?? "";
        foreach (var cand in candidates)
        {
            var c = Util.ExpandEnv(cand);
            if (c.Contains('/') || c.Contains('\\'))
            {
                // Explicit path, possibly with wildcards: pick the newest (last in natural order).
                var match = Util.Glob(c).LastOrDefault();
                if (match != null) return match;
            }
            else if (Which(c, pathVar) is string found) return found;
        }
        return null;
    }

    /// <summary>Searches PATH like a shell would (PATHEXT on Windows).</summary>
    public static string? Which(string name, string? pathVar = null)
    {
        pathVar ??= Environment.GetEnvironmentVariable("PATH") ?? "";
        var exts = OperatingSystem.IsWindows() && !Path.HasExtension(name)
            ? new[] { ".exe", ".cmd", ".bat", ".com" }
            : new[] { "" };
        foreach (var dir in pathVar.Split(Path.PathSeparator, StringSplitOptions.RemoveEmptyEntries))
        {
            // The WindowsApps "python.exe" is a Microsoft Store stub, not a real interpreter.
            if (OperatingSystem.IsWindows() && dir.Contains("WindowsApps", StringComparison.OrdinalIgnoreCase)
                && name.StartsWith("python", StringComparison.OrdinalIgnoreCase)) continue;
            foreach (var ext in exts)
            {
                var p = Path.Combine(dir.Trim('"'), name + ext);
                if (File.Exists(p)) return ResolveShim(Path.GetFullPath(p));
            }
        }
        return null;
    }

    /// <summary>
    /// Scoop installs small launcher executables ("shims") on PATH. A shim would be an extra process
    /// in every measurement, so when a shim simply forwards to a real executable we use that instead.
    /// Shims that add arguments are kept as they are.
    /// </summary>
    static string ResolveShim(string exe)
    {
        if (!OperatingSystem.IsWindows() || !exe.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) return exe;
        var shim = Path.ChangeExtension(exe, ".shim");
        if (!File.Exists(shim)) return exe;
        string? target = null;
        foreach (var line in File.ReadLines(shim))
        {
            var parts = line.Split('=', 2);
            if (parts.Length != 2) continue;
            var key = parts[0].Trim().ToLowerInvariant();
            if (key == "args" && parts[1].Trim().Length > 0) return exe;
            if (key == "path") target = parts[1].Trim().Trim('"');
        }
        return target != null && File.Exists(target) ? Path.GetFullPath(target) : exe;
    }

    /// <summary>Loads the environment produced by vcvars64.bat (cached for the session).</summary>
    public static Dictionary<string, string>? MsvcEnv()
    {
        if (_msvcEnv != null || _msvcError != null) return _msvcEnv;
        if (!OperatingSystem.IsWindows()) { _msvcError = "MSVC is Windows-only"; return null; }
        var vswhere = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
            "Microsoft Visual Studio", "Installer", "vswhere.exe");
        if (!File.Exists(vswhere)) { _msvcError = "vswhere.exe not found (install Visual Studio with C++ tools)"; return null; }
        var inst = Process.RunAndCaptureText(vswhere, ["-latest", "-products", "*", "-requires",
            "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"]).StandardOutput.Trim();
        var bat = Path.Combine(inst, "VC", "Auxiliary", "Build", Plat.Arch == "arm64" ? "vcvarsarm64.bat" : "vcvars64.bat");
        if (inst.Length == 0 || !File.Exists(bat)) { _msvcError = "Visual Studio C++ workload not installed"; return null; }
        var psi = new ProcessStartInfo("cmd.exe") { Arguments = $"/d /s /c \"\"{bat}\" >nul && set\"", RedirectStandardOutput = true, RedirectStandardError = true };
        var res = Process.RunAndCaptureText(psi, TimeSpan.FromSeconds(60));
        var env = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var line in res.StandardOutput.Split('\n'))
        {
            int eq = line.IndexOf('=');
            if (eq > 0) env[line[..eq]] = line[(eq + 1)..].TrimEnd('\r');
        }
        if (!env.ContainsKey("VCToolsInstallDir")) { _msvcError = "vcvars64.bat did not set up the environment"; return null; }
        return _msvcEnv = env;
    }

    /// <summary>Replaces {name} placeholders. Unknown names are an error so typos are caught early.</summary>
    public static string Expand(string s, IReadOnlyDictionary<string, string> vars) =>
        Regex.Replace(s, @"\{(\w+)\}", m => vars.TryGetValue(m.Groups[1].Value, out var v) ? v
            : throw new InvalidDataException($"unknown placeholder {m.Value} in \"{s}\""));

    /// <summary>The standard placeholder set for one variant + task.</summary>
    public static Dictionary<string, string> Vars(ResolvedVariant rv, string taskId, string outDir)
    {
        var src = rv.Lang.SourcePath(taskId, rv.Variant);
        var vars = new Dictionary<string, string>
        {
            ["src"] = src,
            ["srcdir"] = Path.GetDirectoryName(src)!,
            ["langdir"] = rv.Lang.Dir,
            ["root"] = Paths.Root,
            ["out"] = outDir,
            ["task"] = taskId,
            ["Task"] = Util.PascalCase(taskId),
            ["exe"] = Plat.Exe,
            ["obj"] = Plat.Obj,
            ["pathsep"] = Plat.PathSep,
            ["os"] = Plat.Os,
            ["arch"] = Plat.Arch,
            ["data"] = Paths.Data,
            ["tmp"] = Paths.Tmp,
        };
        foreach (var (k, v) in rv.Tools) vars[k] = v;
        return vars;
    }

    public static string QueryVersion(ResolvedVariant rv)
    {
        if (!rv.Ok || rv.Variant.Version == null || rv.Variant.Version.Count == 0) return "";
        try
        {
            var vars = Vars(rv, "hello", Paths.Tmp);
            var argv = rv.Variant.Version.Select(a => Expand(a, vars)).ToList();
            var psi = new ProcessStartInfo(argv[0], argv.Skip(1)) { RedirectStandardOutput = true, RedirectStandardError = true, RedirectStandardInput = true };
            psi.Environment.Clear();
            foreach (var (k, v) in rv.Env) psi.Environment[k] = v;
            var res = Process.RunAndCaptureText(psi, TimeSpan.FromSeconds(60));
            var text = (res.StandardOutput + "\n" + res.StandardError).Split('\n')
                .Select(l => l.Trim()).FirstOrDefault(l => l.Length > 0) ?? "";
            return text.Length > 120 ? text[..120] : text;
        }
        catch (Exception e) { return "version query failed: " + e.Message; }
    }
}
