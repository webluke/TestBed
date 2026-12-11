// Task: json - parse a JSON document, aggregate it, and write a filtered, sorted subset back as JSON.
//
// Approach: System.Text.Json's JsonDocument parses the whole file (read as UTF-8 bytes) into a
// read-only DOM; one pass over "records" collects the counts, the score sum, the tag and city
// sets and the active high scorers. The result file is written with Utf8JsonWriter.
//
// C# notes: JsonDocument/Utf8JsonWriter are reflection-free, so this also works under Native AOT
// (JsonSerializer with reflection would not). .NET strings are UTF-16, so the note length is
// counted with EnumerateRunes() (a surrogate pair is one Rune = one code point). Names are sorted
// with string.CompareOrdinal (UTF-16 order); that equals code-point order unless strings mix
// astral characters with U+E000..U+FFFF, which no city name here does. Console.OutputEncoding is
// set to UTF-8 so "Zürich" survives on Windows.
using System.Text;
using System.Text.Json;

Console.OutputEncoding = Encoding.UTF8;

using JsonDocument doc = JsonDocument.Parse(File.ReadAllBytes(args[0]));
JsonElement records = doc.RootElement.GetProperty("records");

int count = 0, active = 0;
long noteCodepoints = 0;
double scoreSum = 0;
var tags = new HashSet<string>();
var cities = new Dictionary<string, int>();
var picked = new List<(long Id, string Name, string City, double Score)>();

foreach (JsonElement r in records.EnumerateArray())
{
    count++;
    bool isActive = r.GetProperty("active").GetBoolean();
    double score = r.GetProperty("score").GetDouble();
    string city = r.GetProperty("address").GetProperty("city").GetString()!;
    if (isActive) active++;
    scoreSum += score;
    foreach (JsonElement t in r.GetProperty("tags").EnumerateArray())
        tags.Add(t.GetString()!);
    JsonElement notes = r.GetProperty("notes");
    if (notes.ValueKind == JsonValueKind.String)
        foreach (Rune _ in notes.GetString()!.EnumerateRunes())
            noteCodepoints++;
    cities[city] = cities.GetValueOrDefault(city) + 1;
    if (isActive && score >= 90)
        picked.Add((r.GetProperty("id").GetInt64(), r.GetProperty("name").GetString()!, city, score));
}

picked.Sort((a, b) => a.Score != b.Score ? b.Score.CompareTo(a.Score) : a.Id.CompareTo(b.Id));
using (FileStream fs = File.Create(args[1]))
using (var w = new Utf8JsonWriter(fs))
{
    w.WriteStartArray();
    foreach (var p in picked)
    {
        w.WriteStartObject();
        w.WriteNumber("id", p.Id);
        w.WriteString("name", p.Name);
        w.WriteString("city", p.City);
        w.WriteNumber("score", p.Score);
        w.WriteEndObject();
    }
    w.WriteEndArray();
}

var top = cities.OrderByDescending(kv => kv.Value).ThenBy(kv => kv.Key, StringComparer.Ordinal).Take(5);
var sb = new StringBuilder();
sb.Append($"records={count}\n");
sb.Append($"active={active}\n");
sb.Append($"score_sum={scoreSum.ToString("F2", System.Globalization.CultureInfo.InvariantCulture)}\n");
sb.Append($"unique_tags={tags.Count}\n");
sb.Append($"note_codepoints={noteCodepoints}\n");
foreach (var (name, n) in top)
    sb.Append($"city={name} {n}\n");
Console.Out.Write(sb.ToString());
