// Task: csv - parse an RFC 4180 file and aggregate rows, quantity and revenue per category and
// revenue per customer, in exact integer cents.
// Third-party variant data-csvhelper: CsvHelper 34 reads the file instead of the hand-written parser.
//
// Approach: CsvReader.FromFile with CsvReaderOptions (RFC 4180 mode, header row, ',' separator;
// line breaks inside quotes are allowed by default). CsvHelper 34 parses the UTF-8 bytes itself:
// quoted fields with commas, line breaks and doubled quotes are handled by the library.
// ReadHeader + GetFieldIndex find the columns; GetString(int) returns each field as a string.
// Prices are parsed as cents ("12.34" -> 1234), never as floating point.
//
// C# notes: categories and customers are ordered with string.CompareOrdinal, which equals UTF-8
// byte order for text without astral characters (true for this data). Dictionary values are
// updated in place with CollectionsMarshal.GetValueRefOrAddDefault.
using System.Runtime.InteropServices;
using System.Text;
using CsvHelper;

Console.OutputEncoding = Encoding.UTF8;

using var csv = CsvReader.FromFile(args[0], new CsvReaderOptions { Separator = ',', Mode = CsvMode.Rfc4180, HasHeader = true });
csv.ReadHeader();
int ci = csv.GetFieldIndex("category"), qi = csv.GetFieldIndex("quantity"), pi = csv.GetFieldIndex("unit_price"),
    ui = csv.GetFieldIndex("customer"), mi = csv.GetFieldIndex("comment");

long rows = 0, multiline = 0;
var byCategory = new Dictionary<string, (long Rows, long Quantity, long Revenue)>();
var byCustomer = new Dictionary<string, long>();
while (csv.Read())
{
    rows++;
    if (csv.GetString(mi).AsSpan().IndexOfAny('\r', '\n') >= 0) multiline++;
    long qty = long.Parse(csv.GetString(qi));
    long revenue = qty * Cents(csv.GetString(pi));
    ref var agg = ref CollectionsMarshal.GetValueRefOrAddDefault(byCategory, csv.GetString(ci), out _);
    agg = (agg.Rows + 1, agg.Quantity + qty, agg.Revenue + revenue);
    CollectionsMarshal.GetValueRefOrAddDefault(byCustomer, csv.GetString(ui), out _) += revenue;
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
