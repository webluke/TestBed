// Model.cs - the schema of results/runs/<label>/<timestamp>.json, shared by the runner and the
// report generator. Serialised with System.Text.Json source generation (no reflection).
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Bench;

sealed class RunFile
{
    public int Schema { get; set; } = 1;
    public string RunId { get; set; } = "";
    public string Label { get; set; } = "";
    public DateTimeOffset Started { get; set; }
    public DateTimeOffset Finished { get; set; }
    public HostInfo Host { get; set; } = new();
    public RunSettings Settings { get; set; } = new();
    public List<ToolchainInfo> Toolchains { get; set; } = new();
    public List<ResultEntry> Results { get; set; } = new();
}

sealed class HostInfo
{
    public string Label { get; set; } = "";
    public string Os { get; set; } = "";
    public string OsVersion { get; set; } = "";
    public string Arch { get; set; } = "";
    public string Cpu { get; set; } = "";
    public int Cores { get; set; }
    public double MemoryGb { get; set; }
    public string Dotnet { get; set; } = "";
}

sealed class RunSettings
{
    public string Size { get; set; } = "default";
    public int Runs { get; set; }
    public int Warmup { get; set; }
    public double TimeoutSec { get; set; }
    /// <summary>Logical CPUs kept out of measurements (config/local.json "exclude_cpus").</summary>
    public List<int> ExcludedCpus { get; set; } = new();
    /// <summary>Windows: tasks whose measured runs used a private desktop (task.json "windows_desktop").</summary>
    public List<string> PrivateDesktopTasks { get; set; } = new();
}

sealed class ToolchainInfo
{
    public string Lang { get; set; } = "";
    public string Variant { get; set; } = "";
    public string Label { get; set; } = "";
    public string Version { get; set; } = "";
    public Dictionary<string, string> Tools { get; set; } = new();
    public List<string> Missing { get; set; } = new();
}

sealed class ResultEntry
{
    public string Lang { get; set; } = "";
    public string Variant { get; set; } = "";
    public string Task { get; set; } = "";
    /// <summary>ok | wrong-output | runtime-error | timeout | build-failed | missing-toolchain | no-display | unsupported | todo | error</summary>
    public string Status { get; set; } = "";
    public string? Message { get; set; }
    public DateTimeOffset At { get; set; }
    public double? BuildMs { get; set; }
    public double? ArtifactBytes { get; set; }
    public List<Dictionary<string, double>> Samples { get; set; } = new();
    public Dictionary<string, Stat> Summary { get; set; } = new();
}

sealed class Stat
{
    public double Median { get; set; }
    public double Min { get; set; }
    public double Max { get; set; }
    public double Mean { get; set; }
    public double Stdev { get; set; }

    public static Stat Of(IReadOnlyList<double> xs)
    {
        var s = xs.OrderBy(x => x).ToArray();
        double mean = s.Average();
        double median = s.Length % 2 == 1 ? s[s.Length / 2] : (s[s.Length / 2 - 1] + s[s.Length / 2]) / 2;
        double sd = s.Length > 1 ? Math.Sqrt(s.Sum(x => (x - mean) * (x - mean)) / (s.Length - 1)) : 0;
        return new Stat { Median = R(median), Min = R(s[0]), Max = R(s[^1]), Mean = R(mean), Stdev = R(sd) };
    }

    static double R(double x) => Math.Round(x, 3);
}

[JsonSourceGenerationOptions(WriteIndented = true, PropertyNamingPolicy = JsonKnownNamingPolicy.SnakeCaseLower,
    DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull)]
[JsonSerializable(typeof(RunFile))]
[JsonSerializable(typeof(List<RunFile>))]
partial class BenchJson : JsonSerializerContext
{
    public static RunFile? ReadRun(string path) =>
        JsonSerializer.Deserialize(File.ReadAllText(path), Default.RunFile);

    public static void WriteRun(string path, RunFile run)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var tmp = path + ".tmp";
        File.WriteAllText(tmp, JsonSerializer.Serialize(run, Default.RunFile));
        File.Move(tmp, path, overwrite: true);
    }
}
