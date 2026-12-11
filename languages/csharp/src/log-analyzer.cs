// Task: log-analyzer - web access log analysis (combined log format + response time in us).
//
// Streams the log line by line (StreamReader.ReadLine) and matches every line against one anchored
// regular expression; lines that don't match, or whose month name is unknown, are malformed.
// Per-URL response times are kept in List<int> (the exact nearest-rank p95 needs them all);
// everything else is counters. Results are sorted at the end and printed in one write.
//
// C# notes: the regex is System.Text.RegularExpressions with the [GeneratedRegex] source generator,
// the idiomatic modern form: the matcher is generated as C# at build time, so it is compiled code
// under the JIT and under Native AOT alike (RegexOptions.Compiled would fall back to the
// interpreter under AOT). RegexOptions.CultureInvariant; .NET's \d also matches non-ASCII digits,
// which cannot occur here (the input is ASCII). The anchors are \A and \z, because .NET's $ also
// matches before a final '\n'. Hour keys and URLs are compared ordinally (ASCII: byte order).
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

const int MinP95Requests = 20;
string[] months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

long lines = 0, malformed = 0, totalBytes = 0;
var ips = new HashSet<string>();
var statusClass = new long[6];
var hours = new Dictionary<string, long>();
var times = new Dictionary<string, List<int>>();
var line = Log.Line();

using (var reader = new StreamReader(args[0], Encoding.ASCII, false, 1 << 16))
{
    string? text;
    while ((text = reader.ReadLine()) != null)
    {
        lines++;
        var m = line.Match(text);
        int month = m.Success ? Array.IndexOf(months, m.Groups[4].Value) + 1 : 0;
        if (month == 0)
        {
            malformed++;
            continue;
        }
        var g = m.Groups;
        ips.Add(g[1].Value);
        statusClass[g[13].ValueSpan[0] - '0']++;
        if (g[14].ValueSpan is not "-") totalBytes += long.Parse(g[14].ValueSpan, CultureInfo.InvariantCulture);
        string key = $"{g[5].ValueSpan}-{month:D2}-{g[3].ValueSpan}T{g[6].ValueSpan}";
        CollectionsMarshal.GetValueRefOrAddDefault(hours, key, out _)++;
        var target = g[11].ValueSpan;
        int q = target.IndexOf('?');
        string url = (q < 0 ? target : target[..q]).ToString();
        ref var bucket = ref CollectionsMarshal.GetValueRefOrAddDefault(times, url, out _);
        bucket ??= [];
        bucket.Add(int.Parse(g[17].ValueSpan, CultureInfo.InvariantCulture));
    }
}

long requests = lines - malformed;
var sb = new StringBuilder();
sb.Append($"lines={lines}\nrequests={requests}\nmalformed={malformed}\nunique_ips={ips.Count}\nbytes={totalBytes}\n");
for (int c = 1; c <= 5; c++)
    sb.Append($"status {c}xx {statusClass[c]} {Percent(statusClass[c], requests)}\n");
foreach (var (key, count) in hours.OrderBy(kv => kv.Key, StringComparer.Ordinal))
    sb.Append($"hour {key} {count}\n");

int rank = 0;
foreach (var (url, ts) in times.OrderByDescending(kv => kv.Value.Count).ThenBy(kv => kv.Key, StringComparer.Ordinal).Take(10))
    sb.Append($"top_count {++rank} {ts.Count} {url}\n");

var p95 = new List<(int P95, int Count, string Url)>();
foreach (var (url, ts) in times)
{
    if (ts.Count < MinP95Requests) continue;
    ts.Sort();
    p95.Add((ts[(95 * ts.Count + 99) / 100 - 1], ts.Count, url));   // nearest rank: ceil(0.95 n)
}
rank = 0;
foreach (var (p, n, url) in p95.OrderByDescending(t => t.P95).ThenBy(t => t.Url, StringComparer.Ordinal).Take(10))
    sb.Append($"top_p95 {++rank} {p} {n} {url}\n");
Console.Out.Write(sb.ToString());

// count/total as a percentage with two decimals, rounded half-up in integer arithmetic.
static string Percent(long count, long total)
{
    long h = total == 0 ? 0 : (count * 20000 + total) / (2 * total);
    return $"{h / 100}.{h % 100:D2}";
}

static partial class Log
{
    /// <summary>The spec's expression, anchored to the whole line.</summary>
    [GeneratedRegex("""\A(\d{1,3}(?:\.\d{1,3}){3}) - (\S+) \[(\d{2})/([A-Z][a-z]{2})/(\d{4}):(\d{2}):(\d{2}):(\d{2}) ([+-]\d{4})\] "([A-Z]+) (\S+) (HTTP/\d\.\d)" ([1-5]\d\d) (\d+|-) "([^"]*)" "([^"]*)" (\d+)\z""",
        RegexOptions.CultureInvariant)]
    internal static partial Regex Line();
}
