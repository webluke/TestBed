// Costs.cs - the cost model (config/costs.json). The same formulas run in the browser
// (tools/bench/report/template.html) so the page can recompute them interactively; keep both in sync.
//
//   developer cost  = (code_lines / loc_per_hour + overhead_hours) * hourly_rate[lang]
//   AI cost         = input_tokens * in_price + output_tokens * out_price, where
//                     output = source_tokens * attempts,
//                     input  = attempts * context_tokens + (attempts - 1) * source_tokens
//   VM run cost     = usd_per_hour / runs_per_hour,
//                     runs_per_hour = min(vcpu * 3.6e6 / cpu_ms, floor(mem / peak) * 3.6e6 / wall_ms)
//   serverless cost = ceil(peak / step) * step / 1024 * wall_s * usd_per_gb_s + per-request fee
using System.Text.Json.Nodes;

namespace Bench;

static class Costs
{
    public static JsonObject Load() => (JsonObject)Config.ReadJson(Path.Combine(Paths.Config, "costs.json"));

    static double D(JsonNode? n, double fallback = 0) => n?.GetValue<double>() ?? fallback;

    public static double DeveloperCost(JsonObject cfg, string lang, CodeStat s)
    {
        var dev = cfg["developer"]!;
        double rate = dev["hourly_rate"]?[lang]?.GetValue<double>() ?? D(dev["hourly_rate_default"], 70);
        double hours = s.CodeLines / D(dev["loc_per_hour"], 20) + D(dev["overhead_hours_per_task"], 0.5);
        return hours * rate;
    }

    public static double AiCost(JsonObject cfg, JsonNode model, CodeStat s)
    {
        var ai = cfg["ai"]!;
        double attempts = D(ai["attempts"], 3), ctx = D(ai["context_tokens_per_attempt"], 6000);
        double output = s.Tokens * attempts;
        double input = attempts * ctx + (attempts - 1) * s.Tokens;
        return input / 1e6 * D(model["input_per_mtok"]) + output / 1e6 * D(model["output_per_mtok"]);
    }

    /// <summary>Cost of one million executions of a batch task on a server profile.</summary>
    public static double? RunCostPerMillion(JsonNode profile, double wallMs, double? cpuMs, double? peakKb)
    {
        double peakMb = Math.Max(1, (peakKb ?? 0) / 1024);
        if (profile["type"]?.GetValue<string>() == "serverless")
        {
            double step = D(profile["memory_step_mb"], 128), min = D(profile["memory_min_mb"], 128);
            double mem = Math.Ceiling(Math.Max(peakMb, min) / step) * step;
            return 1e6 * (mem / 1024 * wallMs / 1000 * D(profile["usd_per_gb_second"])) + D(profile["usd_per_million_requests"]);
        }
        double cpu = Math.Max(cpuMs ?? wallMs, 0.001);
        double byCpu = D(profile["vcpu"]) * 3.6e6 / cpu;
        double byMem = Math.Max(1, Math.Floor(D(profile["memory_gb"]) * 1024 / peakMb)) * 3.6e6 / Math.Max(wallMs, 0.001);
        double perHour = Math.Min(byCpu, byMem);
        return perHour <= 0 ? null : 1e6 / perHour * D(profile["usd_per_hour"]);
    }

    /// <summary>Cost of one million HTTP requests (server already running).</summary>
    public static double? HttpCostPerMillion(JsonNode profile, double cpuMsPer1k, double p50Ms, double? peakKb)
    {
        if (profile["type"]?.GetValue<string>() == "serverless")
        {
            double step = D(profile["memory_step_mb"], 128), min = D(profile["memory_min_mb"], 128);
            double mem = Math.Ceiling(Math.Max((peakKb ?? 0) / 1024, min) / step) * step;
            return 1e6 * mem / 1024 * p50Ms / 1000 * D(profile["usd_per_gb_second"]) + D(profile["usd_per_million_requests"]);
        }
        double hours = 1e6 * (cpuMsPer1k / 1000) / 3.6e6 / D(profile["vcpu"], 1);
        return hours * D(profile["usd_per_hour"]);
    }

    public static string Money(double? usd) => usd switch
    {
        null => "-",
        < 0.01 => $"${usd:0.0000}",
        < 1 => $"${usd:0.000}",
        < 100 => $"${usd:0.00}",
        _ => $"${usd:N0}",
    };
}
