// AppDataBatch.cs - deterministic inputs for the batch app tasks (invoice, log-analyzer,
// spreadsheet, backup-sync, sensor-decode). Like DataGen.cs, every byte comes from the shared
// Park-Miller LCG (one seed per file), so the files are identical on every OS and CPU; the task
// READMEs describe what the files contain, this file is the source of truth for how.
//
//   invoice-customers|products|orders-<size>.csv, invoice-tax.csv, invoice-discounts.csv
//   access-<size>.log      combined log format + response time (us), with malformed lines
//   sheet-<size>.txt       spreadsheet cells and formulas, incl. a long chain, cycles, errors
//   backup-<size>/         src/ and dst/ trees with identical, changed, added, deleted, renamed files
//                          (fingerprinted like the output_dir check: Verify.DirFingerprint)
//   sensor-<size>.bin      binary packet stream with corrupt, truncated and garbage regions
using System.Text;
using System.Text.RegularExpressions;

namespace Bench;

static class AppDataBatch
{
    static readonly UTF8Encoding Utf8 = new(false);

    public static IEnumerable<DataGen.Spec> Files =>
    [
        new("invoice-tax.csv", InvoiceTax),
        new("invoice-discounts.csv", InvoiceDiscounts),
        new("invoice-customers-small.csv", p => InvoiceCustomers(p, InvoiceSmall)),
        new("invoice-customers-default.csv", p => InvoiceCustomers(p, InvoiceDefault)),
        new("invoice-products-small.csv", p => InvoiceProducts(p, InvoiceSmall)),
        new("invoice-products-default.csv", p => InvoiceProducts(p, InvoiceDefault)),
        new("invoice-orders-small.csv", p => InvoiceOrders(p, InvoiceSmall)),
        new("invoice-orders-default.csv", p => InvoiceOrders(p, InvoiceDefault)),
        new("access-small.log", p => AccessLog(p, 3_000)),
        new("access-default.log", p => AccessLog(p, 1_000_000)),
        new("sheet-small.txt", p => Sheet(p, chain: 2_000, rows: 200)),
        new("sheet-default.txt", p => Sheet(p, chain: 10_000, rows: 25_000)),
        new("backup-small", p => Backup(p, 80), Verify.DirFingerprint),
        new("backup-default", p => Backup(p, 5_000), Verify.DirFingerprint),
        new("sensor-small.bin", p => Sensor(p, 200_000)),
        new("sensor-default.bin", p => Sensor(p, 150_000_000)),
    ];

    static StreamWriter Text(string path) => new(path, false, Utf8, 1 << 20) { NewLine = "\n" };

    // =============================================================================================
    // invoice
    // =============================================================================================
    sealed record InvoiceSize(int Customers, int Products, int Lines);
    static readonly InvoiceSize InvoiceSmall = new(25, 40, 400);
    static readonly InvoiceSize InvoiceDefault = new(20_000, 5_000, 1_000_000);

    static readonly string[] First = ["Ana", "Björn", "Chloé", "Dmitri", "Eve", "François", "Gül", "Hiro", "Ingrid", "José",
        "Kai", "Łukasz", "Mia", "Nnamdi", "Olga", "Priya", "Quinn", "Ren", "Søren", "Tomás", "Uma", "Valentina", "Wei",
        "Xóchitl", "Yara", "Zoë", "李", "さくら", "Ahmed", "Ben"];
    static readonly string[] Last = ["Smith", "Müller", "García", "O'Neil", "Kowalski", "Nguyen", "Søndergaard", "Rossi",
        "Dubois", "Ivanov", "Kim", "Haddad", "Singh", "Okafor", "Tanaka", "Silva", "Novák", "Jansen", "Öztürk", "Brown"];
    // VAT-like rates in basis points: (region, standard, reduced).
    static readonly (string Region, int S, int R)[] TaxRates =
        [("AT", 2000, 1000), ("BE", 2100, 600), ("DE", 1900, 700), ("ES", 2100, 1000),
         ("FR", 2000, 550), ("IT", 2200, 1000), ("NL", 2100, 900), ("SE", 2500, 1200)];
    static readonly string[] ProductWords = ["Widget", "Lamp", "Chair", "Kettle", "Drone", "Notebook", "Speaker", "Backpack",
        "Monitor", "Puzzle", "Cable", "Desk", "Mug", "Router", "Charger", "Tent", "Bottle", "Glove", "Helmet", "Scarf"];

    static void InvoiceTax(string path)
    {
        using var w = Text(path);
        w.Write("region,class,rate_bp\n");
        // Deliberately not sorted, so programs must look rates up rather than rely on order.
        foreach (var (region, s, r) in TaxRates.Reverse()) { w.Write($"{region},R,{r}\n"); w.Write($"{region},S,{s}\n"); }
    }

    static void InvoiceDiscounts(string path)
    {
        using var w = Text(path);
        w.Write("min_qty,discount_bp\n50,750\n10,250\n250,1500\n25,500\n100,1000\n");
    }

    static void InvoiceCustomers(string path, InvoiceSize size)
    {
        var rng = new DataGen.Lcg(501);
        using var w = Text(path);
        w.Write("customer_id,name,region\n");
        for (int i = 1; i <= size.Customers; i++)
            w.Write($"C{i:000000},{First[rng.Below(First.Length)]} {Last[rng.Below(Last.Length)]},{TaxRates[rng.Below(TaxRates.Length)].Region}\n");
    }

    /// <summary>The product list (also needed by the orders generator to pick valid SKUs).</summary>
    static List<(string Sku, string Description, long Price4, char Class)> Products(InvoiceSize size)
    {
        var rng = new DataGen.Lcg(502);
        var used = new HashSet<string>();
        var list = new List<(string, string, long, char)>();
        while (list.Count < size.Products)
        {
            var sku = $"{(char)('A' + rng.Below(26))}{(char)('A' + rng.Below(26))}{(char)('A' + rng.Below(26))}-{rng.Below(10000):0000}";
            if (sku.StartsWith("ZZ") || !used.Add(sku)) continue;   // ZZ* is reserved for unknown SKUs in orders
            double u = rng.NextDouble();
            long price4 = 100 + (long)(u * u * u * 25_000_000);   // 0.0100 .. 2500.0100, most of them cheap
            var desc = $"{ProductWords[rng.Below(ProductWords.Length)]} {ProductWords[rng.Below(ProductWords.Length)]} {1 + rng.Below(99)}";
            list.Add((sku, desc, price4, rng.Below(4) == 0 ? 'R' : 'S'));
        }
        return list;
    }

    static void InvoiceProducts(string path, InvoiceSize size)
    {
        using var w = Text(path);
        w.Write("sku,description,unit_price,tax_class\n");
        foreach (var (sku, desc, price4, cls) in Products(size))
            w.Write($"{sku},{desc},{price4 / 10000}.{price4 % 10000:0000},{cls}\n");
    }

    static void InvoiceOrders(string path, InvoiceSize size)
    {
        var products = Products(size);
        var rng = new DataGen.Lcg(503);
        using var w = Text(path);
        w.Write("order_id,date,customer_id,sku,qty\n");
        int written = 0, order = 0;
        while (written < size.Lines)
        {
            order++;
            double u = rng.NextDouble();
            int customer = 1 + (int)(u * u * size.Customers);     // a few big customers, a long tail
            string date = $"2026-11-{1 + rng.Below(30):00}";
            int n = 1 + rng.Below(8);
            for (int k = 0; k < n && written < size.Lines; k++, written++)
            {
                var p = products[rng.Below(products.Count)];
                double q = rng.NextDouble();
                int qty = 1 + (int)(q * q * q * q * 300);
                string cust = $"C{customer:000000}", sku = p.Sku;
                int bad = rng.Below(1000);
                if (bad < 4) sku = $"ZZ{(char)('A' + rng.Below(26))}-{rng.Below(10000):0000}";   // unknown SKU
                else if (bad < 6) cust = $"C{size.Customers + 1 + rng.Below(500):000000}";       // unknown customer
                else if (bad < 7) qty = 0;                                                        // qty out of range
                else if (bad < 8) qty = 1000 + rng.Below(5000);
                w.Write($"O{order:0000000},{date},{cust},{sku},{qty}\n");
            }
        }
    }

    // =============================================================================================
    // log-analyzer
    // =============================================================================================
    static readonly string[] Months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    static readonly string[] Agents = ["Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36",
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15",
        "Mozilla/5.0 (X11; Linux x86_64; rv:133.0) Gecko/20100101 Firefox/133.0",
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148",
        "curl/8.11.0", "python-requests/2.32.3", "Go-http-client/2.0", "Googlebot/2.1 (+http://www.google.com/bot.html)",
        "", "monitoring-probe/1.4"];
    static readonly string[] Users = ["-", "-", "-", "-", "-", "-", "-", "alice", "bob", "svc-backup"];
    static readonly string[] Slugs = ["hello-world", "release-notes-4-2", "how-we-scale", "postmortem-2026-11", "pricing-faq",
        "team", "careers", "roadmap", "security", "status"];

    internal static readonly Regex LogLine = new(
        "^(\\d{1,3}(?:\\.\\d{1,3}){3}) - (\\S+) \\[(\\d{2})/([A-Z][a-z]{2})/(\\d{4}):(\\d{2}):(\\d{2}):(\\d{2}) ([+-]\\d{4})\\] " +
        "\"([A-Z]+) (\\S+) (HTTP/\\d\\.\\d)\" ([1-5]\\d\\d) (\\d+|-) \"([^\"]*)\" \"([^\"]*)\" (\\d+)$", RegexOptions.CultureInvariant);

    static void AccessLog(string path, int lines)
    {
        var rng = new DataGen.Lcg(601);
        var ips = new string[3000];
        for (int i = 0; i < ips.Length; i++)
            ips[i] = (rng.Below(4)) switch
            {
                0 => $"10.{rng.Below(256)}.{rng.Below(256)}.{1 + rng.Below(254)}",
                1 => $"192.168.{rng.Below(256)}.{1 + rng.Below(254)}",
                _ => $"{11 + rng.Below(212)}.{rng.Below(256)}.{rng.Below(256)}.{1 + rng.Below(254)}",
            };
        using var w = Text(path);
        var start = new DateTime(2026, 12, 7, 0, 0, 0, DateTimeKind.Utc);
        const long span = 72 * 3600;
        for (int i = 0; i < lines; i++)
        {
            var t = start.AddSeconds(i * span / lines);
            double u = rng.NextDouble();
            string ip = ips[(int)(u * u * ips.Length)];
            var (method, url, status, bytes, baseUs) = Request(rng);
            string user = Users[rng.Below(Users.Length)];
            string proto = rng.Below(10) == 0 ? "HTTP/1.0" : "HTTP/1.1";
            string referer = rng.Below(2) == 0 ? "-" : "https://shop.example.com" + (rng.Below(3) == 0 ? "/" : "/products?page=" + (1 + rng.Below(9)));
            string agent = Agents[rng.Below(Agents.Length)];
            double f = rng.NextDouble();
            long us = (long)(baseUs * (0.4 + f * 1.2)) + (rng.Below(100) == 0 ? baseUs * (5 + rng.Below(20)) : 0);
            string line = $"{ip} - {user} [{t.Day:00}/{Months[t.Month - 1]}/{t.Year}:{t.Hour:00}:{t.Minute:00}:{t.Second:00} +0000] " +
                          $"\"{method} {url} {proto}\" {status} {bytes} \"{referer}\" \"{agent}\" {us}";
            if (rng.Below(1000) < 4) line = Malform(line, rng);
            else if (!LogLine.IsMatch(line)) throw new InvalidOperationException("generator bug: well-formed line rejected: " + line);
            w.Write(line);
            w.Write('\n');
        }
    }

    /// <summary>A request: method, URL (maybe with a query string), status, bytes field, typical response time in us.</summary>
    static (string Method, string Url, int Status, string Bytes, long BaseUs) Request(DataGen.Lcg rng)
    {
        int r = rng.Below(1000);
        string method = "GET", url;
        long baseUs, size;
        int status = 200;
        if (r < 220) { url = rng.Below(2) == 0 ? "/" : "/index.html"; baseUs = 900; size = 5120; }
        else if (r < 420)
        {
            url = (rng.Below(4)) switch { 0 => "/static/app.js", 1 => "/static/style.css", 2 => "/static/logo.png", _ => "/favicon.ico" };
            baseUs = 250; size = 20_000 + rng.Below(90_000);
            if (rng.Below(4) == 0) status = 304;
        }
        else if (r < 600)
        {
            int id = 1 + rng.Below(420);
            url = $"/products/{id}" + (rng.Below(6) == 0 ? "?ref=search" : "");
            baseUs = 2_500 + id * 5; size = 8_000 + rng.Below(4_000);
            if (id > 400) status = 404;
        }
        else if (r < 680) { url = "/products?page=" + (1 + rng.Below(20)) + (rng.Below(2) == 0 ? "&sort=price" : ""); baseUs = 6_000; size = 30_000; }
        else if (r < 740) { url = "/search?q=" + ProductWords[rng.Below(ProductWords.Length)].ToLowerInvariant(); baseUs = 18_000; size = 12_000; }
        else if (r < 830)
        {
            int id = 1 + rng.Below(900);
            int m = rng.Below(10);
            method = m < 7 ? "GET" : m < 9 ? "PUT" : "DELETE";
            url = $"/api/v1/orders/{id}"; baseUs = 4_000; size = 600;
            if (method == "DELETE") { status = 204; size = -1; }
            else if (rng.Below(50) == 0) status = 409;
        }
        else if (r < 880) { method = "POST"; url = "/api/v1/orders"; baseUs = 12_000; size = 300; status = rng.Below(8) == 0 ? 422 : 201; }
        else if (r < 910) { url = $"/api/v1/customers/{1 + rng.Below(300)}"; baseUs = 3_000; size = 900; if (rng.Below(20) == 0) status = 401; }
        else if (r < 925) { url = "/api/v1/reports/daily"; baseUs = 250_000; size = 120_000; }
        else if (r < 935) { url = "/api/v1/export.csv?from=2026-11-01"; baseUs = 900_000; size = 2_400_000; }
        else if (r < 965) { url = "/blog/" + Slugs[rng.Below(Slugs.Length)]; baseUs = 1_500; size = 15_000; }
        else if (r < 975) { method = rng.Below(2) == 0 ? "POST" : "GET"; url = "/login"; baseUs = 30_000; size = 2_000; status = method == "POST" ? (rng.Below(3) == 0 ? 401 : 302) : 200; }
        else if (r < 980) { url = "/ws"; baseUs = 400; size = -1; status = 101; }
        else if (r < 990) { method = "HEAD"; url = "/health"; baseUs = 120; size = -1; }
        else { url = $"/images/{1 + rng.Below(250)}.jpg"; baseUs = 700; size = 40_000 + rng.Below(200_000); if (rng.Below(30) == 0) status = 404; }
        if (rng.Below(400) == 0) status = 500;
        else if (rng.Below(1500) == 0) status = 503;
        if (status is 304 or 204 or 101) size = -1;
        return (method, url, status, size < 0 ? "-" : size.ToString(), baseUs);
    }

    static string Malform(string line, DataGen.Lcg rng)
    {
        for (int attempt = 0; ; attempt++)
        {
            string bad = (rng.Below(9)) switch
            {
                0 => line[..(1 + rng.Below(line.LastIndexOf('"')))],                       // cut off
                1 => new string(Enumerable.Range(0, 5 + rng.Below(60)).Select(_ => (char)(32 + rng.Below(95))).ToArray()),
                2 => Regex.Replace(line, "\" (\\d)\\d\\d ", m => $"\" {m.Groups[1].Value}O0 "),   // letter O in status
                3 => line[..line.LastIndexOf(' ')],                                            // no response time
                4 => Regex.Replace(line, "/(Dec)/", "/Dez/"),                                   // unknown month
                5 => line.Replace("] \"", "]  \""),                                             // two spaces
                6 => Regex.Replace(line, "\"(GET|POST|PUT|DELETE|HEAD) ", m => "\"" + m.Groups[1].Value.ToLowerInvariant() + " "),
                7 => "::1" + line[line.IndexOf(" - ")..],                                       // IPv6 client
                _ => line + " 17",                                                              // extra field
            };
            if (!LogLine.IsMatch(bad)) return bad;
            if (attempt > 50) throw new InvalidOperationException("generator bug: cannot malform " + line);
        }
    }

    // =============================================================================================
    // spreadsheet
    // =============================================================================================
    static string Num(long hundredths)
    {
        long a = Math.Abs(hundredths);
        string s = (a % 100) switch { 0 => $"{a / 100}", var f when f % 10 == 0 => $"{a / 100}.{f / 10}", var f => $"{a / 100}.{f:00}" };
        return hundredths < 0 ? "-" + s : s;
    }

    static void Sheet(string path, int chain, int rows)
    {
        var rng = new DataGen.Lcg(701);
        var cells = new List<(double Key, string Ref, string Content)>();
        double Key() => rng.NextDouble();

        // Column A: A1 = 1, A(n) = A(n-1) + 1, written as one block in reverse order (A<chain> first),
        // so evaluating cells in file order with naive recursion would go <chain> levels deep.
        for (int n = 1; n <= chain; n++) cells.Add((0.5 + (chain - n) * 1e-9, $"A{n}", n == 1 ? "1" : $"=A{n - 1}+1"));

        // Columns B and C: constants (about 3% zeros, some negative, 0-2 decimals).
        for (int r = 1; r <= rows; r++)
            foreach (var col in "BC")
                cells.Add((Key(), $"{col}{r}", rng.Below(33) == 0 ? "0" : Num(rng.Below(200_001) - 50_000)));

        // Columns D..I: formulas. A random permutation orders them; a formula only refers to formula
        // cells earlier in that order (so these are acyclic), and the file lists them consumers first.
        var formulas = new List<string>();
        for (int r = 1; r <= rows; r++) foreach (var col in "DEFGHI") formulas.Add($"{col}{r}");
        for (int i = formulas.Count - 1; i > 0; i--) { int j = rng.Below(i + 1); (formulas[i], formulas[j]) = (formulas[j], formulas[i]); }
        for (int k = 0; k < formulas.Count; k++)
        {
            string F() => k == 0 ? K() : rng.Below(5) == 0 ? K() : formulas[rng.Below(k)];
            string K() => $"{(rng.Below(2) == 0 ? 'B' : 'C')}{1 + rng.Below(rows)}";
            string Range(string cols, int maxLen)
            {
                int a = 1 + rng.Below(rows), len = 1 + rng.Below(maxLen), b = Math.Min(rows, a + len);
                return rng.Below(4) == 0 ? $"{cols[1]}{b}:{cols[0]}{a}" : $"{cols[0]}{a}:{cols[1]}{b}";   // some written "backwards"
            }
            string ChainRange() { int a = 1 + rng.Below(chain), b = Math.Min(chain, a + rng.Below(100)); return $"A{a}:A{b}"; }
            string c1 = rng.Below(2) == 0 ? "BB" : "BC", guard = K();
            string f = rng.Below(17) switch
            {
                0 => $"SUM({Range(c1, 40)})",
                1 => $"AVG({Range("CC", 30)})",
                2 => $"{F()}+{F()}",
                3 => $"{F()}-{K()}*0.5",
                4 => $"ROUND({F()}/(ABS({K()})+1),{rng.Below(4)})",
                5 => $"IF({guard}<>0,{F()}/{guard},0)",
                6 => $"IF({F()}>{F()},{F()},{F()})-1",
                7 => $"MAX({F()},{F()},{K()})",
                8 => $"MIN({Range(c1, 25)})",
                9 => $"ABS({F()})*0.1+A{1 + rng.Below(chain)}",
                10 => rng.Below(2) == 0 ? $"{K()}^2+{K()}" : $"ABS({K()})^0.5",
                11 => $"-{F()}+({F()}>={K()})*10",
                12 => $"({F()}+{F()})/2",
                13 => $"SUM({ChainRange()})/100",
                14 => $"{F()}*1.01",
                15 => $"MAX({Range("BC", 20)})-MIN({Range("BC", 20)})",
                _ => $"IF({F()}={K()},1,2)*{F()}",
            };
            if (k == formulas.Count / 3 || k == formulas.Count / 2 || k == formulas.Count - 3)
                f = $"{F()}/({guard}-{guard})";   // three #DIV/0 cells; the error spreads to formulas that use them
            if (rng.Below(4) == 0) f = Regex.Replace(f, "<>|>=|<=|[-+*/<>=]", m => $" {m.Value} ").Replace(",", ", ");
            cells.Add((1 - (k + 0.5) / formulas.Count, formulas[k], "=" + f));
        }

        // Column J: edge cases (cycles, errors, precedence, rounding, formatting); see the README.
        string last = $"A{chain}";
        string[] specials =
        [
            "=J1+1", "=J3*2", "=J2+1", "=J5+1", "=J6+1", "=J4+1", "=J4+10", "=IF(1,5,J2)", "=(-2)^0.5", "=10^400",
            "=1/0", "=J11+1", "=IF(J11>0,1,2)", "=IF(1,2,J11)", "=SUM(J11:J14)", "=AVG(Z1:Z5)", "=MIN(Z1:Z5)+MAX(Z1:Z5)+Z99",
            "=-2^2", "=2^3^2", "=2^-1", "=ROUND(2.5,0)+ROUND(-2.5,0)+ROUND(1.005,2)*1000", "=ROUND(1234.5678,-2)",
            "=(1<2)+(2<=2)+(3>2)+(3>=4)+(1=1)+(1<>1)", $"={last}-A1", "=SUM(D1:I3)", "=MAX(J9,1)", "=1-0.9-0.1",
            "=0.1+0.2", "=123456789012", "=-J28*0", "=ROUND(-0.4,0)", "=( 1 + 2 ) * 3", "=ABS(-7.25)-MIN(3,4,J28)",
            "=IF(J1>0,1,0)", "=1/3", "=0.00001234", "=-1234567.891", "=2^0.5*2^0.5-2", "=AVG(B1:B5)", "=-(-(3))",
        ];
        for (int i = 0; i < specials.Length; i++) cells.Add((Key(), $"J{i + 1}", specials[i]));

        using var w = Text(path);
        foreach (var c in cells.Select((c, i) => (c, i)).OrderBy(x => x.c.Key).ThenBy(x => x.i)) w.Write($"{c.c.Ref}={c.c.Content}\n");
    }

    // =============================================================================================
    // backup-sync
    // =============================================================================================
    static readonly string[] DirWords = ["photos", "Fotos", "docs", "projects", "music", "café", "Überblick", "資料", "ñandú",
        "src", "build", "notes", "2026", "archive", "Ølstue", "résumé", "tmp", "vendor"];
    static readonly string[] FileWords = ["report", "photo", "notes", "data", "backup", "draft", "invoice", "readme", "config",
        "track", "café", "Überblick", "資料", "ñandú", "résumé", "Ølstue", "main", "index"];
    static readonly string[] FileExts = [".txt", ".txt", ".md", ".json", ".jpg", ".png", ".pdf", ".cs", ".py", ".dat", ".tar.gz", ".JPG", "", ""];

    static void Backup(string root, int baseFiles)
    {
        var rng = new DataGen.Lcg(801);
        // A pool of random bytes that file contents are cut from.
        var pool = new byte[3 << 20];
        for (int i = 0; i < pool.Length; i++) pool[i] = (byte)rng.Below(256);

        var dirs = new List<(string Rel, int Depth)> { ("", 0) };
        for (int i = 1; i < Math.Max(4, baseFiles / 12); i++)
        {
            (string Rel, int Depth) parent;
            do parent = dirs[rng.Below(dirs.Count)]; while (parent.Depth >= 5);
            var name = $"{DirWords[rng.Below(DirWords.Length)]}_{i}";
            dirs.Add((parent.Rel.Length == 0 ? name : parent.Rel + "/" + name, parent.Depth + 1));
        }
        string Join(string dir, string name) => dir.Length == 0 ? name : dir + "/" + name;

        byte[] Content(int id)
        {
            int size;
            int pick = rng.Below(1000);
            if (pick < 20) size = 0;
            else if (pick < 996) { double u = rng.NextDouble(); size = 1 + (int)(u * u * u * u * u * 40_000); }
            else size = 200_000 + rng.Below(800_000);
            var data = new byte[size];
            int off = rng.Below(pool.Length - size + 1);
            Array.Copy(pool, off, data, 0, size);
            var tag = Encoding.ASCII.GetBytes($"file {id}\n");
            Array.Copy(tag, data, Math.Min(tag.Length, size));
            return data;
        }

        var src = Path.Combine(root, "src");
        var dst = Path.Combine(root, "dst");
        void Put(string tree, string rel, byte[] data)
        {
            var full = Path.Combine(tree, rel);
            Directory.CreateDirectory(Path.GetDirectoryName(full)!);
            File.WriteAllBytes(full, data);
        }
        Directory.CreateDirectory(src);
        Directory.CreateDirectory(dst);
        for (int i = 0; i < baseFiles; i++)
        {
            var dir = dirs[rng.Below(dirs.Count)].Rel;
            string name = rng.Below(40) == 0 ? $".hidden{i}" : $"{FileWords[rng.Below(FileWords.Length)]}{i}{FileExts[rng.Below(FileExts.Length)]}";
            var rel = Join(dir, name);
            var data = Content(i);
            int kind = rng.Below(100);
            if (kind < 70) { Put(src, rel, data); Put(dst, rel, data); }                    // identical
            else if (kind < 76)                                                               // changed, same size
            {
                var old = (byte[])data.Clone();
                if (old.Length == 0) old = [0x41];
                else for (int k = 0, n = 1 + rng.Below(3); k < n; k++) { int p = rng.Below(old.Length); old[p] ^= (byte)(1 + rng.Below(255)); }
                Put(src, rel, data); Put(dst, rel, old);
            }
            else if (kind < 81)                                                               // changed size
            {
                byte[] old = rng.Below(2) == 0 && data.Length > 0 ? data[..rng.Below(data.Length)] : [.. data, .. pool.AsSpan(rng.Below(1000), 1 + rng.Below(100)).ToArray()];
                Put(src, rel, data); Put(dst, rel, old);
            }
            else if (kind < 88) Put(src, rel, data);                                          // added
            else if (kind < 94) Put(dst, rel, data);                                          // deleted
            else                                                                              // renamed or moved
            {
                var newRel = rng.Below(2) == 0 ? Join(dir, $"renamed{i}_{name}") : Join(dirs[rng.Below(dirs.Count)].Rel, $"moved{i}_{name}");
                Put(src, newRel, data); Put(dst, rel, data);
            }
        }
    }

    // =============================================================================================
    // sensor-decode
    // =============================================================================================
    static ushort Crc16(ReadOnlySpan<byte> data)
    {
        ushort crc = 0xFFFF;
        foreach (var b in data)
        {
            crc ^= (ushort)(b << 8);
            for (int k = 0; k < 8; k++) crc = (crc & 0x8000) != 0 ? (ushort)((crc << 1) ^ 0x1021) : (ushort)(crc << 1);
        }
        return crc;
    }

    static void Sensor(string path, int targetBytes)
    {
        if (Crc16("123456789"u8) != 0x29B1) throw new InvalidOperationException("CRC-16 self-check failed");
        var rng = new DataGen.Lcg(901);
        var o = new MemoryStream(targetBytes + 64);
        int temp = -150, battery = 4200;
        int lat = -4_000, lon = -1_799_990_000;
        // Arrange a packet straddling the first 64 KiB boundary and one whose sync byte is the last
        // byte of the second chunk.
        var aligned = new Queue<long>([65_536 - 5, 131_072 - 1]);

        byte[] Packet()
        {
            int r = rng.Below(100);
            byte type; byte[] p;
            if (r < 35)
            {
                temp = rng.Below(100) == 0 ? rng.Below(12_501) - 4_000 : Math.Clamp(temp + rng.Below(41) - 20, -4_000, 8_500);
                type = 1; p = BitConverter.GetBytes((short)temp);
            }
            else if (r < 70)
            {
                int Axis(int center) => rng.Below(200) == 0 ? (rng.Below(2) == 0 ? -1 : 1) * (8_000 + rng.Below(8_001)) : center + rng.Below(1_601) - 800;
                type = 2; p = [.. BitConverter.GetBytes((short)Axis(0)), .. BitConverter.GetBytes((short)Axis(0)), .. BitConverter.GetBytes((short)Axis(1000))];
            }
            else if (r < 85)
            {
                lat += rng.Below(201) - 97;
                lon = lon > 1_799_000_000 ? -1_799_990_000 : lon + rng.Below(5_001) + 120_000;
                type = 3; p = [.. BitConverter.GetBytes(lat), .. BitConverter.GetBytes(lon)];
            }
            else
            {
                if (rng.Below(1000) == 0) battery = Math.Max(3_300, battery - 1);
                type = 4; p = BitConverter.GetBytes((ushort)(battery + rng.Below(7) - 3));
            }
            if (!BitConverter.IsLittleEndian) Array.Reverse(p);   // (fields are little-endian; the generator never runs big-endian)
            var pkt = new byte[3 + p.Length + 2];
            pkt[0] = 0xA5; pkt[1] = type; pkt[2] = (byte)p.Length;
            p.CopyTo(pkt, 3);
            ushort crc = Crc16(pkt.AsSpan(1, 2 + p.Length));
            pkt[^2] = (byte)(crc >> 8); pkt[^1] = (byte)crc;
            return pkt;
        }

        while (o.Length < targetBytes)
        {
            if (aligned.Count > 0 && o.Length + 1000 > aligned.Peek())
            {
                long at = aligned.Dequeue();
                while (o.Length < at) o.WriteByte(0x00);            // filler, then a good packet exactly there
                o.Write(Packet());
                continue;
            }
            var pkt = Packet();
            if (rng.Below(150) != 0) { o.Write(pkt); continue; }
            switch (rng.Below(20))
            {
                case < 6: pkt[1 + rng.Below(pkt.Length - 1)] ^= (byte)(1 << rng.Below(8)); o.Write(pkt); break;   // bit flip
                case < 10: o.Write(pkt, 0, 1 + rng.Below(pkt.Length - 1)); break;                                  // cut short
                case < 15: for (int k = 0, n = 1 + rng.Below(200); k < n; k++) o.WriteByte((byte)rng.Below(256)); o.Write(pkt); break;   // garbage
                case < 17: o.Write([0xA5, (byte)(5 + rng.Below(250)), (byte)rng.Below(16)]); o.Write(pkt); break;   // unknown type
                case < 18: o.Write([0xA5, pkt[1], (byte)(pkt[2] + 1)]); o.Write(pkt); break;                         // wrong length
                case < 19: o.WriteByte(0xA5); o.Write(pkt); break;                                                   // doubled sync
                default: for (int k = 0, n = 16 + rng.Below(500); k < n; k++) o.WriteByte(0); o.Write(pkt); break;  // zero run
            }
        }
        var tail = Packet();
        o.Write(tail, 0, 6);                                       // the stream ends inside a packet
        File.WriteAllBytes(path, o.ToArray());
    }
}
