// Task: csv - parse an RFC 4180 file and aggregate rows, quantity and revenue per category and
// revenue per customer, in exact integer cents.
//
// Approach: the base class library has no CSV reader, so this file contains a small RFC 4180
// parser: a state machine over the whole file text that handles quoted fields with commas, CR/LF
// line breaks and doubled quotes, unquoted fields, empty fields and CRLF record ends. Each record's
// fields go into a reused List<string>. Prices are parsed as cents ("12.34" -> 1234), never as
// floating point.
//
// C# notes: File.ReadAllText decodes UTF-8 into one string; fields are sliced out of it with
// AsSpan, and only quoted fields that contain "" need a Replace. Categories and customers are
// ordered with string.CompareOrdinal, which equals UTF-8 byte order for text without astral
// characters (true for this data; see the json task for the general caveat).
// Dictionary values are updated in place with CollectionsMarshal.GetValueRefOrAddDefault.
using System.Runtime.InteropServices;
using System.Text;

Console.OutputEncoding = Encoding.UTF8;

var reader = new CsvReader(File.ReadAllText(args[0], Encoding.UTF8));
var rec = new List<string>();
reader.Read(rec);
int ci = rec.IndexOf("category"), qi = rec.IndexOf("quantity"), pi = rec.IndexOf("unit_price"),
    ui = rec.IndexOf("customer"), mi = rec.IndexOf("comment");

long rows = 0, multiline = 0;
var byCategory = new Dictionary<string, (long Rows, long Quantity, long Revenue)>();
var byCustomer = new Dictionary<string, long>();
while (reader.Read(rec))
{
    rows++;
    if (rec[mi].AsSpan().IndexOfAny('\r', '\n') >= 0) multiline++;
    long qty = long.Parse(rec[qi]);
    long revenue = qty * Cents(rec[pi]);
    ref var agg = ref CollectionsMarshal.GetValueRefOrAddDefault(byCategory, rec[ci], out _);
    agg = (agg.Rows + 1, agg.Quantity + qty, agg.Revenue + revenue);
    CollectionsMarshal.GetValueRefOrAddDefault(byCustomer, rec[ui], out _) += revenue;
}

var sb = new StringBuilder();
sb.Append($"rows={rows}\nmultiline={multiline}\n");
foreach (var (cat, a) in byCategory.OrderBy(kv => kv.Key, StringComparer.Ordinal))
    sb.Append($"{cat}|{a.Rows}|{a.Quantity}|{Money(a.Revenue)}\n");
var best = byCustomer.OrderByDescending(kv => kv.Value).ThenBy(kv => kv.Key, StringComparer.Ordinal).First();
sb.Append($"top_customer={best.Key}|{Money(best.Value)}\n");
Console.Out.Write(sb.ToString());

static long Cents(string price)
{
    int dot = price.IndexOf('.');
    return long.Parse(price.AsSpan(0, dot)) * 100 + long.Parse(price.AsSpan(dot + 1));
}

static string Money(long cents) => $"{cents / 100}.{cents % 100:D2}";

/// <summary>Minimal RFC 4180 reader over an in-memory string.</summary>
sealed class CsvReader(string text)
{
    int pos;

    /// <summary>Reads the next record into <paramref name="fields"/>; false at end of input.</summary>
    public bool Read(List<string> fields)
    {
        fields.Clear();
        if (pos >= text.Length) return false;
        while (true)
        {
            string field;
            if (text[pos] == '"')
            {
                // Quoted field: runs to the next quote that is not doubled.
                int start = ++pos;
                bool doubled = false;
                while (true)
                {
                    int q = text.IndexOf('"', pos);
                    if (q < 0) throw new FormatException("unterminated quoted field");
                    if (q + 1 < text.Length && text[q + 1] == '"') { doubled = true; pos = q + 2; continue; }
                    field = text.Substring(start, q - start);
                    pos = q + 1;
                    break;
                }
                if (doubled) field = field.Replace("\"\"", "\"");
            }
            else
            {
                int end = text.AsSpan(pos).IndexOfAny(',', '\r', '\n');
                end = end < 0 ? text.Length : pos + end;
                field = text.Substring(pos, end - pos);
                pos = end;
            }
            fields.Add(field);

            if (pos >= text.Length) return true;
            char c = text[pos++];
            if (c == ',') continue;
            if (c == '\r' && pos < text.Length && text[pos] == '\n') pos++;   // CRLF (or a bare LF/CR)
            return true;
        }
    }
}
