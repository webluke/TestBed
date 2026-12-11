// Task: invoice - a month-end invoice run with exact money arithmetic.
// Third-party variant data-csvhelper: the five input files are read with CsvHelper 34 (CsvReader,
// header row skipped, each record as a string[]) instead of string.Split. Everything else is the stdlib row.
//
// Reads customers, products, tax rates, discount tiers and order lines with CsvHelper, prices every accepted order line, groups the lines into one
// invoice per customer (ascending customer id) and writes the invoices file plus a stdout summary.
//
// C# notes: money is System.Decimal, the type C# programs use for money. It is an exact base-10
// type (96-bit integer + scale), so "1907.4015" parses to exactly 1907.4015 and every product,
// sum and division by 10000 below is exact. The spec's half-up roundings are
// Math.Round(x, digits, MidpointRounding.AwayFromZero): every value here is >= 0, where
// "away from zero" is "half-up". (Banker's rounding, the Math.Round default, would be wrong.)
// The results are byte-identical to the spec's integer formulas; the formatted output uses the
// invariant culture ("0.00" / "0.0000"), so the decimal separator is always '.'.
// The orders file is streamed record by record; the output goes through one buffered
// StreamWriter with "\n" line ends.
using System.Globalization;
using System.Text;
using CsvHelper;

var inv = CultureInfo.InvariantCulture;
string customersPath = args[0], productsPath = args[1], ordersPath = args[2],
       taxPath = args[3], discountsPath = args[4], outPath = args[5];

var customers = new Dictionary<string, (string Name, string Region)>();
foreach (var f in Rows(customersPath)) customers[f[0]] = (f[1], f[2]);

var products = new Dictionary<string, (decimal Price, char Class)>();
foreach (var f in Rows(productsPath)) products[f[0]] = (decimal.Parse(f[2], inv), f[3][0]);

var rates = new Dictionary<(string Region, char Class), int>();
foreach (var f in Rows(taxPath)) rates[(f[0], f[1][0])] = int.Parse(f[2], inv);

// Discount tiers, largest threshold first: the first tier with min_qty <= qty applies.
var tiers = Rows(discountsPath).Select(f => (MinQty: int.Parse(f[0], inv), Bp: int.Parse(f[1], inv)))
                               .OrderByDescending(t => t.MinQty).ToArray();

// Accepted lines per customer, in file order.
var lines = new Dictionary<string, List<Line>>();
long rejected = 0;
foreach (var f in Rows(ordersPath))
{
    string cid = f[2], sku = f[3];
    int qty = int.Parse(f[4], inv);
    if (!customers.ContainsKey(cid) || !products.TryGetValue(sku, out var product) || qty < 1 || qty > 999)
    {
        rejected++;
        continue;
    }
    int bp = DiscountBp(qty);
    decimal gross = qty * product.Price;                                                  // exact, 4 decimals
    decimal discount = Math.Round(gross * bp / 10000m, 4, MidpointRounding.AwayFromZero);  // half-up to 1/10000
    decimal amount = Math.Round(gross - discount, 2, MidpointRounding.AwayFromZero);       // half-up to cents
    if (!lines.TryGetValue(cid, out var list)) lines[cid] = list = [];
    list.Add(new Line(f[0], sku, qty, product.Price, bp, amount, product.Class));
}

using var output = new StreamWriter(outPath, false, new UTF8Encoding(false), 1 << 16) { NewLine = "\n" };
long invoices = 0, accepted = 0;
decimal grandSub = 0, grandTax = 0;
(string Id, decimal Total) largest = ("", -1);
foreach (var cid in lines.Keys.Order(StringComparer.Ordinal))   // ASCII ids: ordinal == byte order
{
    var (name, region) = customers[cid];
    invoices++;
    output.WriteLine($"INVOICE|{invoices}|{cid}|{name}|{region}");
    decimal taxableS = 0, taxableR = 0;
    foreach (var l in lines[cid])
    {
        output.WriteLine(string.Create(inv, $"LINE|{l.OrderId}|{l.Sku}|{l.Qty}|{l.Price:0.0000}|{l.Bp}|{l.Amount:0.00}"));
        if (l.Class == 'S') taxableS += l.Amount; else taxableR += l.Amount;
        accepted++;
    }
    decimal subtotal = taxableS + taxableR;
    output.WriteLine(string.Create(inv, $"SUBTOTAL|{subtotal:0.00}"));
    decimal tax = 0;
    foreach (var (cls, taxable) in new[] { ('S', taxableS), ('R', taxableR) })
    {
        int rate = rates[(region, cls)];
        decimal t = Math.Round(taxable * rate / 10000m, 2, MidpointRounding.AwayFromZero);   // per class
        tax += t;
        output.WriteLine(string.Create(inv, $"TAX|{cls}|{rate}|{taxable:0.00}|{t:0.00}"));
    }
    decimal total = subtotal + tax;
    output.WriteLine(string.Create(inv, $"TOTAL|{total:0.00}"));
    output.WriteLine("END");
    grandSub += subtotal;
    grandTax += tax;
    if (total > largest.Total) largest = (cid, total);   // first (lowest id) wins ties
}
output.WriteLine(string.Create(inv, $"GRAND|{invoices}|{accepted}|{grandSub:0.00}|{grandTax:0.00}|{grandSub + grandTax:0.00}"));
output.Close();

Console.Out.Write(string.Create(inv,
    $"customers={customers.Count}\ninvoices={invoices}\nlines={accepted}\nrejected={rejected}\n" +
    $"subtotal={grandSub:0.00}\ntax={grandTax:0.00}\ntotal={grandSub + grandTax:0.00}\n" +
    $"largest={largest.Id}|{largest.Total:0.00}\n"));

int DiscountBp(int qty)
{
    foreach (var (minQty, bp) in tiers)
        if (qty >= minQty) return bp;
    return 0;
}

/// <summary>The fields of every data row (the header line is skipped), read lazily.</summary>
static IEnumerable<string[]> Rows(string path)
{
    using var csv = CsvReader.FromFile(path, new CsvReaderOptions { Separator = ',', HasHeader = true });
    foreach (CsvRow row in csv) yield return row.ToArray();
}

/// <summary>One accepted, priced order line.</summary>
record struct Line(string OrderId, string Sku, int Qty, decimal Price, int Bp, decimal Amount, char Class);
