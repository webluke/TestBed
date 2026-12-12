// Selftest.cs - harness self-tests for the app drivers (`bench selftest <name>`).
//
// Each driver runs against an in-process stand-in for the program under test (DriverFakes.cs,
// or for the records server a small C# client): once against a correct one, which must pass,
// and once per deliberate mistake, which the driver must catch. Nothing here touches the
// tasks' real data or results; scratch files go to build/tmp/selftest/<name>/.
//
//   records  HttpClient + raw-socket client (chunked PUT, escaped JSON); wrong field order,
//            wrong value, extra request
//   browser  fake biz-web app; wrong marker, unescaped text, invalid post accepted
//   orders   fake orders API, both phases; duplicate id, id gap, missing journal, no replay on restart
//   chat     fake chat server; one dropped delivery
//   scoring  Profiles.Rank on in-memory fixtures: an unmeasured profile task withholds every
//            total; a language missing a claimed task cannot outrank one that has it; an
//            unsupported latest result means not covered
//   all      every one of the above
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json.Nodes;

namespace Bench;

static class Selftest
{
    /// <summary>Runs one self-test ("records", "browser", "orders", "chat", "scoring" or "all"); returns the exit code.</summary>
    public static int Run(string name)
    {
        var tests = new Dictionary<string, Func<List<string>>>
        {
            ["records"] = Records,
            ["browser"] = Browser,
            ["orders"] = Orders,
            ["chat"] = Chat,
            ["scoring"] = Scoring,
            ["options"] = OptionsScoring,
        };
        var names = name == "all" ? tests.Keys.ToList() : [name];
        if (names.Any(n => !tests.ContainsKey(n)))
        {
            Log.Error($"selftest: unknown name '{name}' (records, browser, orders, chat, scoring, options, all)");
            return 2;
        }
        var failures = new List<string>();
        foreach (var n in names)
        {
            Log.Info(Log.Bold($"selftest {n}"));
            try { failures.AddRange(tests[n]().Select(f => $"{n}: {f}")); }
            catch (Exception e) { failures.Add($"{n}: crashed: {e}"); }
        }
        Log.Info(failures.Count == 0 ? Log.Green("selftest: all passed") : Log.Red($"selftest: {failures.Count} failed"));
        foreach (var f in failures) Log.Info("  " + Log.Red(f));
        return failures.Count == 0 ? 0 : 1;
    }

    // ---- reporting -----------------------------------------------------------------------------

    /// <summary>Records one case: <paramref name="expectError"/> null = must pass; otherwise the
    /// driver's error must contain that text.</summary>
    static void Case(List<string> fails, string what, DriverResult r, string? expectError)
    {
        bool ok = expectError == null ? r.Error == null : r.Error != null && r.Error.Contains(expectError, StringComparison.OrdinalIgnoreCase);
        string detail = r.Error != null ? Log.Dim("  -> " + DriverHttp.Trunc(r.Error, 220))
            : Log.Dim("  " + string.Join(", ", r.Metrics.Where(kv => kv.Key is "requests" or "req_per_s" or "lat_p99_ms" or "msgs_per_s" or "server_requests" or "orders_created" or "replayed_orders")
                .Select(kv => $"{kv.Key}={kv.Value:0.##}")));
        Log.Info($"  {(ok ? Log.Green("ok  ") : Log.Red("FAIL"))} {what}{detail}");
        if (!ok) fails.Add(expectError == null ? $"{what}: unexpected error: {r.Error}" : $"{what}: expected an error containing \"{expectError}\", got {(r.Error == null ? "none" : $"\"{r.Error}\"")}");
    }

    static void Check(List<string> fails, string what, bool ok, string detail = "")
    {
        Log.Info($"  {(ok ? Log.Green("ok  ") : Log.Red("FAIL"))} {what}{(detail.Length > 0 ? Log.Dim("  " + detail) : "")}");
        if (!ok) fails.Add($"{what} {detail}");
    }

    // ---- shared test data ----------------------------------------------------------------------

    static string Dir(string name)
    {
        var d = Path.Combine(Paths.Tmp, "selftest", name);
        if (Directory.Exists(d)) Directory.Delete(d, true);
        Directory.CreateDirectory(d);
        return d;
    }

    static readonly string[] HostileNames =
    [
        "Ana Smith", "Zoë O'Neil", "李 さくら", "😀 Smiley", "<script>alert(1)</script>", "Tom & Jerry &amp; Co",
        "José García", "\"Quoted\" Name", "مرحبا بالعالم", "a+b%c=d", "back\\slash", "Ünïcødé ☕",
    ];

    /// <summary>Writes a customers file in the biz-desktop format ({"customers":[...]}, ids 1..n).</summary>
    static string WriteCustomers(string dir, int n)
    {
        var arr = new JsonArray();
        for (int i = 1; i <= n; i++)
            arr.Add(new JsonObject
            {
                ["id"] = i,
                ["name"] = HostileNames[i % HostileNames.Length] + (i > HostileNames.Length ? $" {i}" : ""),
                ["email"] = $"c{i}@example.com",
                ["phone"] = $"+1 555 {i:0000}",
                ["credit_limit"] = i * 1000 % 1_000_001,
                ["active"] = i % 3 != 0,
                ["notes"] = i % 4 == 0 ? $"Line one & <two>\n\tindented \"{i}\" 😀" : "",
            });
        var path = Path.Combine(dir, "customers.json");
        var sb = new StringBuilder("{\"customers\":[\n");
        for (int i = 0; i < arr.Count; i++) sb.Append(DriverJson.Write(arr[i])).Append(i + 1 < arr.Count ? ",\n" : "\n");
        File.WriteAllText(path, sb.Append("]}\n").ToString(), new UTF8Encoding(false));
        return path;
    }

    static TaskDef FakeTask(string dir, string id, string driver, SizeDef size) =>
        new() { Id = id, Driver = driver, Dir = dir, Sizes = { ["small"] = size } };

    // =========================================================================================
    // records
    // =========================================================================================

    static List<string> Records()
    {
        var fails = new List<string>();

        // The canonical JSON writer must match Python's json.dumps(ensure_ascii=False, separators=(",",":")).
        var canon = DriverJson.Write(JsonNode.Parse("{ \"s\" : \"a\\\"b\\\\c\\n\\t\\u0001\\u00e9\\ud83d\\ude00</&\", \"n\": [1, -2, true, null] }"));
        Check(fails, "canonical JSON", canon == "{\"s\":\"a\\\"b\\\\c\\n\\t\\u0001é😀</&\",\"n\":[1,-2,true,null]}", canon);

        var dir = Dir("records");
        var customers = WriteCustomers(dir, 6);
        var edits = Path.Combine(dir, "edits.json");
        File.WriteAllText(edits, "{\"a\":{\"id\":2},\"b\":{\"id\":4}}");
        var size = new SizeDef { Args = ["{port}", edits], DriverArgs = new JsonObject { ["customers"] = customers } };
        var task = FakeTask(dir, "biz-desktop", "records", size);
        // Written by hand (not with DriverJson) so the test is independent of the code it checks.
        const string putA = "{\"id\":2,\"name\":\"Zoë \\\"Q\\\" <b>&amp;</b> 😀\",\"email\":\"z@example.com\",\"phone\":\"+1 555\",\"credit_limit\":250000,\"active\":false,\"notes\":\"line1\\nline2\\ttab \\\\ back\"}";
        const string putB = "{\"id\":4,\"name\":\"李 さくら\",\"email\":\"b@example.org\",\"phone\":\"\",\"credit_limit\":0,\"active\":true,\"notes\":\"\"}";
        Directory.CreateDirectory(Path.Combine(dir, "expected"));
        File.WriteAllText(Path.Combine(dir, "expected", "small.puts.txt"), $"PUT /customers/2\t{putA}\nPUT /customers/4\t{putB}\n", new UTF8Encoding(false));

        // A's body with escapes and whitespace (canonicalised by the server), B's as given.
        const string bodyA = "{ \"id\": 2, \"name\": \"Zo\\u00eb \\\"Q\\\" <b>&amp;</b> \\ud83d\\ude00\", \"email\": \"z@example.com\", \"phone\": \"+1 555\",\n \"credit_limit\": 250000, \"active\": false, \"notes\": \"line1\\nline2\\ttab \\\\ back\" }";

        DriverResult Session(Action<int> client)
        {
            var d = new RecordsDriver();
            int port = HttpLoad.FreePort();
            d.Start(port, task, "small", dir);
            try { client(port); } catch (Exception e) { Log.Info(Log.Dim($"  (client: {e.Message})")); }
            return d.Finish();
        }

        void GoodA(int port, HttpClient http)
        {
            var list = http.GetByteArrayAsync($"http://127.0.0.1:{port}/customers").Result;
            if (!list.AsSpan().SequenceEqual(File.ReadAllBytes(customers))) throw new Exception("GET /customers is not the file's bytes");
            var put = http.PutAsync($"http://127.0.0.1:{port}/customers/2", new StringContent(bodyA, Encoding.UTF8, "application/json")).Result;
            if ((int)put.StatusCode != 200) throw new Exception($"PUT A: {(int)put.StatusCode}");
        }

        Case(fails, "HttpClient + raw socket (chunked PUT)", Session(port =>
        {
            using var http = new HttpClient();
            GoodA(port, http);
            var get = Raw(port, "GET /customers/4 HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n");
            if (!get.Contains(" 200 ") || !get.Contains("{\"id\":4,\"name\":\"<script>alert(1)</script>\"")) throw new Exception("raw GET B: " + get);
            var bytes = Encoding.UTF8.GetBytes(putB);
            int half = bytes.Length / 2;
            var chunked = Encoding.ASCII.GetBytes($"PUT /customers/4 HTTP/1.1\r\nHost: x\r\nContent-Type: application/json\r\nTransfer-Encoding: chunked\r\nExpect: 100-continue\r\nConnection: close\r\n\r\n{half:x}\r\n")
                .Concat(bytes[..half]).Concat(Encoding.ASCII.GetBytes($"\r\n{bytes.Length - half:x}\r\n")).Concat(bytes[half..]).Concat("\r\n0\r\n\r\n"u8.ToArray()).ToArray();
            var put = Raw(port, chunked);
            if (!put.Contains(" 200 ")) throw new Exception("raw PUT B: " + put);
        }), null);

        Case(fails, "PUT with fields in the wrong order (400, log differs)", Session(port =>
        {
            using var http = new HttpClient();
            GoodA(port, http);
            Raw(port, "GET /customers/4 HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n");
            var swapped = "{\"name\":\"李 さくら\",\"id\":4,\"email\":\"b@example.org\",\"phone\":\"\",\"credit_limit\":0,\"active\":true,\"notes\":\"\"}";
            var put = Raw(port, PutRequest(4, swapped));
            if (!put.Contains(" 400 ") || !put.Contains("{\"error\":\"bad_request\"}")) throw new Exception("expected 400 bad_request: " + put);
        }), "PUT log differs");

        Case(fails, "PUT with a wrong value", Session(port =>
        {
            using var http = new HttpClient();
            GoodA(port, http);
            Raw(port, "GET /customers/4 HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n");
            Raw(port, PutRequest(4, putB.Replace("\"credit_limit\":0", "\"credit_limit\":7")));
        }), "PUT log differs");

        Case(fails, "an extra request", Session(port =>
        {
            using var http = new HttpClient();
            GoodA(port, http);
            Raw(port, "GET /customers/4 HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n");
            Raw(port, PutRequest(4, putB));
            Raw(port, "GET /customers HTTP/1.0\r\n\r\n");
        }), "unexpected extra request");
        return fails;
    }

    static string PutRequest(int id, string json)
    {
        int len = Encoding.UTF8.GetByteCount(json);
        return $"PUT /customers/{id} HTTP/1.1\r\nHost: x\r\nContent-Type: application/json\r\nContent-Length: {len}\r\nConnection: close\r\n\r\n{json}";
    }

    static string Raw(int port, string request) => Raw(port, Encoding.UTF8.GetBytes(request));

    /// <summary>Sends raw bytes, reads until the server closes, returns the response as text.</summary>
    static string Raw(int port, byte[] request)
    {
        using var s = new Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp) { ReceiveTimeout = 5000 };
        s.Connect(IPAddress.Loopback, port);
        s.Send(request);
        var ms = new MemoryStream();
        var buf = new byte[8192];
        int n;
        while ((n = s.Receive(buf)) > 0) ms.Write(buf, 0, n);
        return Encoding.UTF8.GetString(ms.ToArray());
    }

    // =========================================================================================
    // browser
    // =========================================================================================

    static List<string> Browser()
    {
        var fails = new List<string>();
        string? DecodeErr(string s) { BrowserDriver.Decode(s, out var e); return e; }
        var decoded = BrowserDriver.Decode("&amp;amp; &lt;&gt;&quot;&apos;&#39;&#x27;&#x1F600;&#233;", out var decodeErr);
        Check(fails, "entity decoding", decoded == "&amp; <>\"'''😀é" && decodeErr == null, $"{decoded} {decodeErr}");
        foreach (var bad in new[] { "Tom & Jerry", "&eacute;", "&#xD800;", "&#;", "&#x;" })
            Check(fails, $"entity decoding rejects \"{bad}\"", DecodeErr(bad) != null);

        var dir = Dir("browser");
        var data = WriteCustomers(dir, 120);
        var customers = DriverUtil.LoadCustomers(data);
        var size = new SizeDef { DriverArgs = new JsonObject { ["clients"] = 4, ["sessions"] = 40, ["customers"] = data } };
        var task = FakeTask(dir, "biz-web", "browser", size);

        foreach (var (flaw, expect) in new[]
        {
            (FakeWebApp.Flaw.None, (string?)null),
            (FakeWebApp.Flaw.WrongMarker, "data-field=\"name\""),
            (FakeWebApp.Flaw.Unescaped, "unescaped"),
            (FakeWebApp.Flaw.AcceptsInvalid, "status 303, expected 422"),
        })
        {
            int port = HttpLoad.FreePort();
            var fp = new FakeProcess();
            using var app = new FakeWebApp(port, customers, fp, flaw);
            var r = new BrowserDriver().Drive(new DriverContext(fp.Proc, port, task, "small", size, dir, 1));
            Case(fails, flaw == FakeWebApp.Flaw.None ? "correct app" : $"app with flaw {flaw}", r, expect);
            Check(fails, "  ...and the app was shut down", fp.Proc.HasExited());
        }
        return fails;
    }

    // =========================================================================================
    // orders
    // =========================================================================================

    static List<string> Orders()
    {
        var fails = new List<string>();
        var dir = Dir("orders");
        var data = WriteCustomers(dir, 60);
        var ids = Enumerable.Range(1, 60).Select(i => (long)i).ToList();
        var size = new SizeDef
        {
            Args = ["{port}", data, "{tmp}/orders-journal.jsonl"],
            DriverArgs = new JsonObject { ["clients"] = 4, ["requests"] = 400, ["write_pct"] = 30, ["customers"] = data },
        };
        var task = FakeTask(dir, "orders-api", "orders", size);

        DriverResult Phase(int phase, string tmp, FakeOrdersApi.Flaw flaw)
        {
            int port = HttpLoad.FreePort();
            var fp = new FakeProcess();
            using var api = new FakeOrdersApi(port, ids, Path.Combine(tmp, "orders-journal.jsonl"), fp, flaw);
            var r = new OrdersDriver().Drive(new DriverContext(fp.Proc, port, task, "small", size, tmp, phase));
            if (!fp.Proc.HasExited()) fails.Add($"phase {phase} ({flaw}): the fake was not shut down");
            return r;
        }
        string FreshTmp(string name)
        {
            var t = Path.Combine(dir, name);
            Directory.CreateDirectory(t);
            return t;
        }

        var good = FreshTmp("good");
        Case(fails, "correct API, phase 1", Phase(1, good, FakeOrdersApi.Flaw.None), null);
        Case(fails, "correct API, phase 2 (replayed journal)", Phase(2, good, FakeOrdersApi.Flaw.None), null);

        Case(fails, "API that reuses an id", Phase(1, FreshTmp("dup"), FakeOrdersApi.Flaw.DuplicateId), "");
        Case(fails, "API that skips an id", Phase(1, FreshTmp("gap"), FakeOrdersApi.Flaw.SkipsId), "not 1..");
        Case(fails, "API without a journal", Phase(1, FreshTmp("nojournal"), FakeOrdersApi.Flaw.NoJournal), "journal");

        var amnesia = FreshTmp("amnesia");
        Case(fails, "phase 1 before a restart that loses the journal", Phase(1, amnesia, FakeOrdersApi.Flaw.None), null);
        File.Delete(Path.Combine(amnesia, "orders-journal.jsonl"));
        Case(fails, "phase 2 without the journal", Phase(2, amnesia, FakeOrdersApi.Flaw.None), "after restart");
        return fails;
    }

    // =========================================================================================
    // chat
    // =========================================================================================

    static List<string> Chat()
    {
        var fails = new List<string>();
        var dir = Dir("chat");
        var size = new SizeDef { Args = ["{port}"], DriverArgs = new JsonObject { ["clients"] = 20, ["rooms"] = 3, ["messages"] = 5, ["timeout_s"] = 10 } };
        var task = FakeTask(dir, "chat-server", "chat", size);
        foreach (var (flaw, expect) in new[] { (FakeChatServer.Flaw.None, (string?)null), (FakeChatServer.Flaw.DropsOne, "lost") })
        {
            int port = HttpLoad.FreePort();
            var fp = new FakeProcess();
            using var server = new FakeChatServer(port, fp, flaw);
            var r = new ChatDriver().Drive(new DriverContext(fp.Proc, port, task, "small", size, dir, 1));
            Case(fails, flaw == FakeChatServer.Flaw.None ? "correct server" : $"server with flaw {flaw}", r, expect);
            Check(fails, "  ...and the server was shut down", fp.Proc.HasExited());
        }
        return fails;
    }

    // =========================================================================================
    // scoring (Profiles.Rank; docs/METHODOLOGY.md "Use-case profiles")
    // =========================================================================================

    static List<string> Scoring()
    {
        var fails = new List<string>();
        var tasks = new List<TaskDef> { new() { Id = "http", Order = 1 }, new() { Id = "orders-api", Order = 2, Group = "apps" } };
        // Parsed from text, as config/profiles.json is (a JsonValue built from an int is not a double).
        var cfg = JsonNode.Parse("""
            { "defaults": { "coverage": 15, "capabilities": 10, "dependencies": 5 },
              "profiles": [ { "id": "fixture", "tasks": { "orders-api": 3, "http": 2 }, "metrics": { "speed": 100 } } ] }
            """)!.AsObject();
        var profile = Profiles.List(cfg).Single();
        var caps = new JsonObject { ["languages"] = new JsonObject() };
        var eco = new JsonObject { ["languages"] = new JsonObject(), ["weights"] = new JsonObject() };
        // Dir does not exist, so there are no code statistics; only speed counts.
        var nowhere = Path.Combine(Paths.Tmp, "selftest", "scoring-no-such-dir");
        LangDef Lang(string id, int order, params (string task, string status)[] st)
        {
            var l = new LangDef { Id = id, Name = id.ToUpperInvariant(), Order = order, Dir = nowhere };
            l.Variants.Add(new VariantDef { Id = "std", Label = "std" });
            foreach (var (t, s) in st) l.Tasks[t] = new LangTask { Status = s };
            return l;
        }
        var t0 = DateTimeOffset.Parse("2026-12-01T00:00:00Z");
        HostResults Host(params (string lang, string task, string status, double ms)[] rs)
        {
            var h = new HostResults { Label = "fixture", Host = new HostInfo { Os = "linux", Arch = "x86_64" } };
            int i = 0;
            foreach (var (lang, task, status, ms) in rs)
                h.Results[$"{lang}/std/{task}"] = new ResultEntry
                {
                    Lang = lang, Variant = "std", Task = task, Status = status, At = t0.AddMinutes(i++),
                    Summary = status == "ok" ? new() { ["wall_ms"] = new Stat { Median = ms } } : new(),
                };
            return h;
        }
        List<Profiles.Score> Rank(HostResults h, List<LangDef> langs) => Profiles.Rank(cfg, profile, false, h, tasks, langs, caps, eco);
        string Show(List<Profiles.Score> r) => string.Join("; ", r.Select(s => $"{s.Lang} {(s.Total is double v ? v.ToString("0.0") : s.Status)}{(s.Missing.Count > 0 ? " [" + string.Join(",", s.Missing) + "]" : "")}"));
        var both = new[] { ("http", "implemented"), ("orders-api", "implemented") };

        // (a) Nobody has orders-api: the profile is not measured, no language gets a total.
        {
            var langs = new List<LangDef> { Lang("a", 1, both), Lang("b", 2, both) };
            var h = Host(("a", "http", "ok", 10), ("b", "http", "ok", 20));
            var r = Rank(h, langs);
            Check(fails, "(a) no orders-api results: no language gets a total",
                r.Count == 2 && r.All(s => s.Total == null && s.Status == "not-measured" && s.Missing.SequenceEqual(["orders-api"])), Show(r));
            Check(fails, "(a) Unmeasured lists orders-api", Profiles.Unmeasured(profile, h, tasks).SequenceEqual(["orders-api"]));
        }

        // (b) A is fastest on http and has no orders-api; B has both and is slower on http.
        {
            var langs = new List<LangDef> { Lang("a", 1, both), Lang("b", 2, both) };
            var h = Host(("a", "http", "ok", 10), ("b", "http", "ok", 20), ("b", "orders-api", "ok", 50));
            var r = Rank(h, langs);
            var a = r.Single(s => s.Lang == "a");
            var b = r.Single(s => s.Lang == "b");
            Check(fails, "(b) A (fast http, no orders-api) has its total withheld as incomplete",
                a.Total == null && a.Status == "incomplete" && a.Missing.SequenceEqual(["orders-api"]), Show(r));
            Check(fails, "(b) B has a total and ranks above A", b.Total != null && r.IndexOf(b) < r.IndexOf(a), Show(r));
            // Control: with A's orders-api measured too, A (faster everywhere) does rank first.
            var h2 = Host(("a", "http", "ok", 10), ("b", "http", "ok", 20), ("b", "orders-api", "ok", 50), ("a", "orders-api", "ok", 40));
            var r2 = Rank(h2, langs);
            Check(fails, "(b) control: with both measured, A ranks first", r2.Count == 2 && r2.All(s => s.Total != null) && r2[0].Lang == "a", Show(r2));
            // A language that does not claim orders-api is not withheld; it loses coverage instead.
            var c = Lang("c", 3, ("http", "implemented"), ("orders-api", "unsupported"));
            var r3 = Rank(Host(("a", "http", "ok", 10), ("b", "http", "ok", 20), ("b", "orders-api", "ok", 50), ("c", "http", "ok", 15)), [.. langs, c]);
            var cs = r3.Single(s => s.Lang == "c");
            Check(fails, "(b) unimplemented orders-api is a coverage penalty only", cs.Total != null && cs.Parts["coverage"] is double cov && Math.Abs(cov - 40) < 1e-9, Show(r3));
        }

        // (c) lang.json says implemented, the latest saved result is unsupported: not covered,
        //     and not "incomplete" either; a newer ok makes it covered again.
        {
            var c = Lang("c", 3, both);
            var others = new List<LangDef> { Lang("a", 1, both), c };
            var h = Host(("a", "http", "ok", 10), ("a", "orders-api", "ok", 40), ("c", "orders-api", "ok", 60), ("c", "http", "unsupported", 0));
            Check(fails, "(c) implemented + latest result unsupported: coverage 0", Profiles.Coverage(c, c.Variants[0], "http", h) == 0);
            var cs = Rank(h, others).Single(s => s.Lang == "c");
            Check(fails, "(c) ... so the profile counts http as not covered (coverage 60)",
                cs.Total != null && cs.Status == "ok" && cs.Parts["coverage"] is double cov && Math.Abs(cov - 60) < 1e-9, Show([cs]));
            h.Results["c/std/http"] = new ResultEntry { Lang = "c", Variant = "std", Task = "http", Status = "ok", At = t0.AddDays(1), Summary = new() { ["wall_ms"] = new Stat { Median = 30 } } };
            Check(fails, "(c) a newer ok result: covered again", Profiles.Coverage(c, c.Variants[0], "http", h) == 1);
            h.Results["c/std/http"].Status = "todo";
            Check(fails, "(c) latest result todo: not covered", Profiles.Coverage(c, c.Variants[0], "http", h) == 0);
            // A second toolchain that never ran on this machine does not bring http back.
            h.Results["c/std/http"].Status = "unsupported";
            var c2 = Lang("c", 3, both);
            c2.Variants.Add(new VariantDef { Id = "alt", Label = "alt", Default = false });
            var cs2 = Rank(h, [others[0], c2]).Single(s => s.Lang == "c");
            Check(fails, "(c) ... also with a second variant that has no results here (coverage 60)",
                cs2.Parts["coverage"] is double cov2 && Math.Abs(cov2 - 60) < 1e-9, Show([cs2]));
            var winOnly = Lang("w", 4, ("http", "implemented"));
            winOnly.Tasks["http"].Platforms = ["windows"];
            Check(fails, "(c) implemented only on windows: not covered on a linux machine", Profiles.Coverage(winOnly, winOnly.Variants[0], "http", h) == 0);
        }
        return fails;
    }

    /// <summary>GUI/web options (Options.cs): only passing results count, first-party above third-party,
    /// raw options do not avoid the no-option penalty, and the std view ignores third-party options.</summary>
    static List<string> OptionsScoring()
    {
        var fails = new List<string>();
        var cfg = JsonNode.Parse("""
            { "kind_weight": { "first": 1.0, "basic": 0.5, "third": 0.6, "raw": 0.2 },
              "points": { "0": 0, "1": 50, "2": 75, "3": 90, "4": 100 },
              "no_option_penalty": 15,
              "areas": { "gui": { "label": "Desktop GUI", "capability": "desktop_gui", "tasks": ["ui-window", "photo-edit"] } },
              "languages": {
                "a": { "gui": [ { "name": "Kit", "kind": "first", "variants": ["std"] }, { "name": "Lib", "kind": "third", "variants": ["tp"] } ] },
                "r": { "gui": [ { "name": "OS API", "kind": "raw", "variants": ["std"] } ] } } }
            """)!.AsObject();
        LangDef Lang(string id)
        {
            var l = new LangDef { Id = id, Name = id, Dir = Path.Combine(Paths.Tmp, "selftest", "options-no-such-dir") };
            l.Variants.Add(new VariantDef { Id = "std", Label = "std" });
            l.Variants.Add(new VariantDef { Id = "tp", Label = "tp", ThirdParty = ["lib"], Tasks = ["ui-window", "photo-edit"] });
            l.Tasks["ui-window"] = new LangTask { Status = "implemented" };
            l.Tasks["photo-edit"] = new LangTask { Status = "implemented" };
            return l;
        }
        var langs = new List<LangDef> { Lang("a"), Lang("r") };
        var h = new HostResults { Label = "fixture", Host = new HostInfo { Os = "linux", Arch = "x86_64" } };
        void Ok(string lang, string variant, string task, string status = "ok") => h.Results[$"{lang}/{variant}/{task}"] = new ResultEntry
            { Lang = lang, Variant = variant, Task = task, Status = status, Summary = status == "ok" ? new() { ["wall_ms"] = new Stat { Median = 100 } } : new() };
        Ok("a", "std", "ui-window"); Ok("a", "std", "photo-edit", "fail");
        Ok("a", "tp", "ui-window"); Ok("a", "tp", "photo-edit");
        Ok("r", "std", "ui-window"); Ok("r", "std", "photo-edit");
        var c = Options.Compute(cfg, h, langs);
        double Cnt(string l, bool libs) => c[l]["gui"].Count(cfg, libs);
        Check(fails, "first-party credit = share of passing tasks (1 of 2 -> 0.5)", Math.Abs(Cnt("a", false) - 0.5) < 1e-9, $"{Cnt("a", false)}");
        Check(fails, "libs view adds the third-party option at 0.6", Math.Abs(Cnt("a", true) - 1.1) < 1e-9, $"{Cnt("a", true)}");
        Check(fails, "points interpolate (1.1 -> 52.5)", Math.Abs(Options.Points(cfg, 1.1) - 52.5) < 1e-9, $"{Options.Points(cfg, 1.1)}");
        Check(fails, "points cap at the last entry", Options.Points(cfg, 9) == 100);
        Check(fails, "a raw-only language has no real option", !c["r"]["gui"].HasReal(true) && c["a"]["gui"].HasReal(false));
        var (_, pen, miss) = Options.Score(cfg, c, "r", ["gui"], true);
        Check(fails, "raw-only: penalty 15 for the gui area", pen == 15 && miss.SequenceEqual(["gui"]), $"{pen}");
        // An option with no saved result counts nothing (built but not measured).
        h.Results.Remove("a/tp/ui-window"); h.Results.Remove("a/tp/photo-edit");
        var c2 = Options.Compute(cfg, h, langs);
        Check(fails, "an option without passing results counts 0", Math.Abs(c2["a"]["gui"].Count(cfg, true) - 0.5) < 1e-9);

        // In a job that requires desktop_gui, the raw-only language loses the penalty.
        var tasks = new List<TaskDef> { new() { Id = "ui-window", Order = 1 } };
        var pcfg = JsonNode.Parse("""
            { "defaults": { "coverage": 0, "capabilities": 0, "options": 0, "dependencies": 0 },
              "profiles": [ { "id": "fx", "tasks": { "ui-window": 1 }, "metrics": { "speed": 100 }, "requires": ["desktop_gui"] } ] }
            """)!.AsObject();
        var caps = new JsonObject { ["languages"] = new JsonObject() };
        var eco = new JsonObject { ["languages"] = new JsonObject(), ["weights"] = new JsonObject() };
        var r = Profiles.Rank(pcfg, Profiles.List(pcfg).Single(), false, h, tasks, langs, caps, eco, cfg);
        var sa = r.Single(s => s.Lang == "a"); var sr = r.Single(s => s.Lang == "r");
        Check(fails, "job: equal speed, raw-only language is 15 points lower", sa.Total is double ta && sr.Total is double tr && Math.Abs(ta - tr - 15) < 1e-9 && sr.NoOption.SequenceEqual(["gui"]),
            $"a {sa.Total} r {sr.Total}");

        // config/options.json names only variants that exist in the languages' lang.json.
        var real = Options.Load();
        var all = Config.LoadLanguages().ToDictionary(l => l.Id);
        var bad = new List<string>();
        foreach (var (lid, node) in real["languages"] as JsonObject ?? new JsonObject())
        {
            if (!all.TryGetValue(lid, out var l)) { bad.Add($"{lid} (no such language)"); continue; }
            foreach (var (area, list) in node!.AsObject())
                foreach (var o in (list as JsonArray ?? new JsonArray()).OfType<JsonObject>())
                    foreach (var v in (o["variants"] as JsonArray ?? new JsonArray()).Select(x => x!.GetValue<string>()))
                        if (!l.Variants.Any(x => x.Id == v)) bad.Add($"{lid}/{area}/{o["name"]}: {v}");
        }
        Check(fails, "config/options.json variants exist in lang.json", bad.Count == 0, string.Join("; ", bad));
        return fails;
    }
}
