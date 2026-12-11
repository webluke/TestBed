// OrdersDriver.cs - mixed JSON API load and a durability check for the orders-api task
// (server driver with "restart": true, see AppDriver.cs).
//
// Wire contract: tasks/orders-api/README.md ("Order JSON", "Routes", "Journal", "Driver";
// contract version 1). In short:
//   Order     {"id":7,"customer_id":17,"status":"new","lines":[{"sku":"ABC-1234","qty":2}],"total_qty":2}
//   POST /orders                  201 + Location /orders/<id>; 400 bad_request; 422 unknown_customer,
//                                 invalid_lines, invalid_sku, invalid_qty (first failing check wins)
//   GET /orders/<id>              200 | 404 not_found
//   GET /customers/<id>/orders?limit=N   {"customer_id":C,"orders":[...highest id first]},
//                                 limit default 10, 1..100 else 400; unknown customer 404 first
//   PATCH /orders/<id>            {"status":S}: 200 | 400 bad_request | 404 | 409 invalid_transition
//   errors                        {"error":"<code>"}; all JSON with Content-Type application/json
//   journal                       one line per successful change, flushed before the response:
//                                 {"op":"create","order":{...}} / {"op":"status","id":N,"status":"S"}
//
// Phase 1: smoke checks (unknown order, bad JSON, every 422 code, bad limits), then driver_args
// "requests" operations ("write_pct" % writes) from "clients" threads, one request per
// connection. Client c owns up to "customers_per_client" (default 25) customers - those whose
// index % clients == c - and only touches their orders, so every answer is predictable: status,
// Content-Type, Location and the parsed body (field names, order, types and values; whitespace
// and escaping free). Afterwards: ids exactly 1..N, the journal (the task argument with {tmp})
// has exactly one line per successful change, each order's lines in the order the changes were
// made, in the exact line format. The final state goes to {tmp}/orders-driver-state.json.
// Phase 2 (after the restart): every order and every touched customer's list (limit=100) must
// read back unchanged, GET /orders/<N+1> is 404, and one more POST must get id N+1.
//
// Metrics: ready_ms, requests, req_per_s, lat_p50/p90/p99/max_ms, load_ms, bytes_sent,
// bytes_received, orders_created (phase 1); ready_ms, replayed_orders (phase 2).
using System.Diagnostics;
using System.Text;
using System.Text.Json.Nodes;

namespace Bench;

sealed class OrdersDriver : IAppDriver
{
    public string Id => "orders";
    const string StateFile = "orders-driver-state.json";

    /// <summary>The driver's model of one order.</summary>
    sealed class Order
    {
        public long Id;
        public string Customer = "";                       // customer id (decimal integer)
        public string Status = "new";
        public List<(string Sku, int Qty)> Lines = new();
        /// <summary>The journal lines this order's changes must produce, in order.</summary>
        public List<string> Journal = new();

        public string ToJson(string? status = null)
        {
            var sb = new StringBuilder();
            sb.Append("{\"id\":").Append(Id).Append(",\"customer_id\":").Append(Customer)
              .Append(",\"status\":").Append(DriverJson.Quote(status ?? Status)).Append(",\"lines\":[");
            for (int i = 0; i < Lines.Count; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append("{\"sku\":").Append(DriverJson.Quote(Lines[i].Sku)).Append(",\"qty\":").Append(Lines[i].Qty).Append('}');
            }
            return sb.Append("],\"total_qty\":").Append(Lines.Sum(l => l.Qty)).Append('}').ToString();
        }
    }

    static string ListJson(string customer, IEnumerable<Order> orders, int limit) =>
        "{\"customer_id\":" + customer + ",\"orders\":[" + string.Join(",", orders.OrderByDescending(o => o.Id).Take(limit).Select(o => o.ToJson())) + "]}";

    public DriverResult Drive(DriverContext ctx)
    {
        var metrics = new Dictionary<string, double>();
        var (ready, readyErr) = ServerKit.WaitReady(ctx.Proc, ctx.Port);
        if (readyErr != null)
        {
            ServerKit.End(ctx.Proc, () => null);
            return new DriverResult(readyErr, metrics);
        }
        metrics["ready_ms"] = ready;
        string? error = null;
        try { error = ctx.Phase == 2 ? Verify(ctx, metrics) : Load(ctx, metrics); }
        catch (Exception e) { error = $"orders driver: {e.GetType().Name}: {e.Message}"; }
        finally
        {
            var end = ServerKit.End(ctx.Proc, () => ServerKit.HttpShutdown(ctx.Port));
            error ??= end;
        }
        return new DriverResult(error, metrics);
    }

    // =========================================================================================
    // Phase 1
    // =========================================================================================

    static string? Load(DriverContext ctx, Dictionary<string, double> metrics)
    {
        int port = ctx.Port;
        var path = DriverUtil.DataPath(ctx.SizeDef, "customers", "customers-{size}.json", ctx.Size);
        var customers = DriverUtil.LoadCustomers(path).Select(c => c.Id).ToList();
        if (customers.Count == 0) return $"no customers in {Paths.Rel(path)}";
        if (customers.Any(id => !long.TryParse(id, out _))) return $"{Paths.Rel(path)}: customer ids must be integers";
        int clients = Math.Clamp(DriverUtil.Arg(ctx.SizeDef, "clients", 4), 1, customers.Count);
        int requests = Math.Max(clients, DriverUtil.Arg(ctx.SizeDef, "requests", 300));
        int writePct = Math.Clamp(DriverUtil.Arg(ctx.SizeDef, "write_pct", 30), 1, 100);
        int perClient = Math.Max(1, DriverUtil.Arg(ctx.SizeDef, "customers_per_client", 25));
        var known = customers.ToHashSet();
        string unknownCustomer = Enumerable.Range(0, int.MaxValue).Select(i => (900_000_000L + i).ToString()).First(id => !known.Contains(id));

        // ---- smoke checks (not timed) ------------------------------------------------------
        string c0 = customers[0];
        string line = "{\"sku\":\"ABC-1234\",\"qty\":1}";
        (string What, Func<DriverResponse> Send, int Status, string Body)[] smoke =
        [
            ("GET /orders/999999999", () => DriverHttp.Get(port, "/orders/999999999"), 404, Err("not_found")),
            ("GET /orders/abc", () => DriverHttp.Get(port, "/orders/abc"), 404, Err("not_found")),
            ("PATCH /orders/999999999", () => DriverHttp.SendJson(port, "PATCH", "/orders/999999999", "{\"status\":\"paid\"}"), 404, Err("not_found")),
            ("POST /orders (bad JSON)", () => DriverHttp.SendJson(port, "POST", "/orders", "{\"customer_id\":"), 400, Err("bad_request")),
            ("POST /orders (qty \"2\")", () => DriverHttp.SendJson(port, "POST", "/orders", $"{{\"customer_id\":{c0},\"lines\":[{{\"sku\":\"ABC-1234\",\"qty\":\"2\"}}]}}"), 400, Err("bad_request")),
            ("POST /orders (qty 2.0)", () => DriverHttp.SendJson(port, "POST", "/orders", $"{{\"customer_id\":{c0},\"lines\":[{{\"sku\":\"ABC-1234\",\"qty\":2.0}}]}}"), 400, Err("bad_request")),
            ("POST /orders (unknown customer)", () => DriverHttp.SendJson(port, "POST", "/orders", $"{{\"customer_id\":{unknownCustomer},\"lines\":[]}}"), 422, Err("unknown_customer")),
            ("POST /orders (no lines)", () => DriverHttp.SendJson(port, "POST", "/orders", $"{{\"customer_id\":{c0},\"lines\":[]}}"), 422, Err("invalid_lines")),
            ("POST /orders (bad sku)", () => DriverHttp.SendJson(port, "POST", "/orders", $"{{\"customer_id\":{c0},\"lines\":[{line},{{\"sku\":\"abc-1234\",\"qty\":0}}]}}"), 422, Err("invalid_sku")),
            ("POST /orders (qty 1000)", () => DriverHttp.SendJson(port, "POST", "/orders", $"{{\"customer_id\":{c0},\"lines\":[{{\"sku\":\"ABC-1234\",\"qty\":1000}},{{\"sku\":\"bad\",\"qty\":1}}]}}"), 422, Err("invalid_qty")),
            ($"GET /customers/{c0}/orders", () => DriverHttp.Get(port, $"/customers/{c0}/orders"), 200, ListJson(c0, [], 10)),
            ($"GET /customers/{c0}/orders?limit=0", () => DriverHttp.Get(port, $"/customers/{c0}/orders?limit=0"), 400, Err("bad_request")),
            ($"GET /customers/{c0}/orders?limit=101", () => DriverHttp.Get(port, $"/customers/{c0}/orders?limit=101"), 400, Err("bad_request")),
            ($"GET /customers/{c0}/orders?limit=0&limit=10 (last value wins)", () => DriverHttp.Get(port, $"/customers/{c0}/orders?limit=0&limit=10"), 200, ListJson(c0, [], 10)),
            ($"GET /customers/{c0}/orders?limit=", () => DriverHttp.Get(port, $"/customers/{c0}/orders?limit="), 400, Err("bad_request")),
            ("DELETE /orders/1", () => DriverHttp.SendJson(port, "DELETE", "/orders/1", ""), 404, Err("not_found")),
            ($"GET /customers/{c0}/orders?limit=abc", () => DriverHttp.Get(port, $"/customers/{c0}/orders?limit=abc"), 400, Err("bad_request")),
            ($"GET /customers/{unknownCustomer}/orders?limit=0", () => DriverHttp.Get(port, $"/customers/{unknownCustomer}/orders?limit=0"), 404, Err("not_found")),
        ];
        bool first = true;
        foreach (var (what, send, status, body) in smoke)
        {
            var r = first ? DriverUtil.FirstRequest(send) : send();
            first = false;
            if (Expect(r, status, body) is string e) return $"{what}: {e}";
        }
        // "//" must not be served as "/": 404 not_found per the contract, or a 400 from a server that
        // rejects the target before any app code runs (the JDK's HttpServer does).
        var slash = DriverHttp.Get(port, "//");
        if (!(slash.Error == null && slash.Status == 400) && Expect(slash, 404, Err("not_found")) is string eSlash)
            return $"GET //: {eSlash}";

        // ---- load ----------------------------------------------------------------------------
        var all = new List<Order>();
        var touched = new Dictionary<string, List<Order>>();
        var latencies = new List<double>();
        long sent = 0, recv = 0;
        string? failure = null;
        var sw = Stopwatch.StartNew();
        var threads = Enumerable.Range(0, clients).Select(c => new Thread(() =>
        {
            int ops = requests / clients + (c < requests % clients ? 1 : 0);
            var mine = customers.Where((_, i) => i % clients == c).Take(perClient).ToList();
            var w = new Worker(port, c, mine, unknownCustomer);
            var err = w.Run(ops, writePct, () => Volatile.Read(ref failure) != null);
            if (err != null) Interlocked.CompareExchange(ref failure, $"client {c}: {err}", null);
            lock (all)
            {
                all.AddRange(w.Orders);
                foreach (var (cust, list) in w.ByCustomer) touched[cust] = list;
                latencies.AddRange(w.Latencies);
                sent += w.Sent;
                recv += w.Received;
            }
        }) { IsBackground = true }).ToList();
        threads.ForEach(t => t.Start());
        threads.ForEach(t => t.Join());
        sw.Stop();
        if (failure != null) return failure;

        // ---- ids exactly 1..N ----------------------------------------------------------------
        all.Sort((a, b) => a.Id.CompareTo(b.Id));
        for (int i = 0; i < all.Count; i++)
        {
            if (i > 0 && all[i].Id == all[i - 1].Id) return $"order id {all[i].Id} was returned for two different orders";
            if (all[i].Id != i + 1) return $"order ids are not 1..{all.Count}: the {i + 1}. smallest id is {all[i].Id}";
        }
        if (Expect(DriverHttp.Get(port, $"/orders/{all.Count + 1}"), 404, Err("not_found")) is string e1) return $"GET /orders/{all.Count + 1} (after the last order): {e1}";

        // ---- journal -------------------------------------------------------------------------
        if (CheckJournal(ctx, all) is string e2) return e2;

        DriverUtil.AddLoadMetrics(metrics, latencies, sw.Elapsed.TotalMilliseconds);
        metrics["bytes_sent"] = sent;
        metrics["bytes_received"] = recv;
        metrics["orders_created"] = all.Count;
        SaveState(ctx.TmpDir, all, touched.Keys.ToList());
        return null;
    }

    /// <summary>One load client: owns some customers and all of their orders.</summary>
    sealed class Worker(int port, int c, List<string> mine, string unknownCustomer)
    {
        public readonly List<Order> Orders = new();
        public readonly Dictionary<string, List<Order>> ByCustomer = new();
        public readonly List<double> Latencies = new();
        public long Sent, Received;
        readonly Random rng = new(1000 + c);
        int invalidKind;

        DriverResponse Req(string method, string target, string? json)
        {
            var r = json == null ? DriverHttp.Get(port, target) : DriverHttp.SendJson(port, method, target, json);
            Latencies.Add(r.Ms);
            Sent += r.BytesSent;
            Received += r.BytesReceived;
            return r;
        }

        public string? Run(int ops, int writePct, Func<bool> stop)
        {
            for (int i = 0; i < ops; i++)
            {
                if (stop()) return null;
                var err = i == 0 ? PostValid() : rng.Next(100) < writePct ? Write() : Read();
                if (err != null) return err;
            }
            return null;
        }

        string Sku() => $"{(char)('A' + rng.Next(26))}{(char)('A' + rng.Next(26))}{(char)('A' + rng.Next(26))}-{rng.Next(10000):0000}";

        string? Write()
        {
            int p = rng.Next(100);
            return p < 55 ? PostValid() : p < 70 ? PostInvalid() : p < 92 ? PatchValid() : PatchInvalid();
        }

        string? PostValid()
        {
            var cust = mine[rng.Next(mine.Count)];
            int n = rng.Next(25) == 0 ? 50 : 1 + rng.Next(5);
            var o = new Order { Customer = cust };
            for (int i = 0; i < n; i++) o.Lines.Add((Sku(), rng.Next(10) switch { 0 => 1, 1 => 999, _ => 1 + rng.Next(20) }));
            // Key order and an unknown extra field are free for the client; vary them a little.
            var lines = string.Join(",", o.Lines.Select(l => rng.Next(2) == 0
                ? $"{{\"sku\":\"{l.Sku}\",\"qty\":{l.Qty}}}" : $"{{ \"qty\": {l.Qty}, \"sku\": \"{l.Sku}\" }}"));
            var body = rng.Next(4) == 0 ? $"{{\"lines\":[{lines}],\"customer_id\":{cust},\"note\":\"x\"}}" : $"{{\"customer_id\":{cust},\"lines\":[{lines}]}}";
            var r = Req("POST", "/orders", body);
            if (CheckJson(r, 201, out var node) is string e) return $"POST /orders: {e}";
            if (node is not JsonObject obj || !DriverUtil.IsInt(obj["id"], out var id)) return $"POST /orders: no integer \"id\" in {DriverHttp.Trunc(r.Body)}";
            o.Id = id;
            if (Same(node, o.ToJson()) is string e2) return $"POST /orders: {e2}";
            if (r.Header("Location") != $"/orders/{id}") return $"POST /orders: Location \"{r.Header("Location")}\", expected \"/orders/{id}\"";
            o.Journal.Add($"{{\"op\":\"create\",\"order\":{o.ToJson()}}}");
            Orders.Add(o);
            if (!ByCustomer.TryGetValue(cust, out var list)) ByCustomer[cust] = list = new();
            list.Add(o);
            return null;
        }

        string? PostInvalid()
        {
            string cust = mine[rng.Next(mine.Count)], ok = "{\"sku\":\"ABC-1234\",\"qty\":1}";
            var (why, body, status, code) = (invalidKind++ % 9) switch
            {
                0 => ("unknown customer", $"{{\"customer_id\":{unknownCustomer},\"lines\":[{ok}]}}", 422, "unknown_customer"),
                1 => ("51 lines", $"{{\"customer_id\":{cust},\"lines\":[{string.Join(",", Enumerable.Repeat(ok, 51))}]}}", 422, "invalid_lines"),
                2 => ("qty 0", $"{{\"customer_id\":{cust},\"lines\":[{ok},{{\"sku\":\"XYZ-0001\",\"qty\":0}}]}}", 422, "invalid_qty"),
                3 => ("sku ABC-123", $"{{\"customer_id\":{cust},\"lines\":[{{\"sku\":\"ABC-123\",\"qty\":1}}]}}", 422, "invalid_sku"),
                4 => ("sku with full-width digits", $"{{\"customer_id\":{cust},\"lines\":[{{\"sku\":\"ABC-１２３４\",\"qty\":1}}]}}", 422, "invalid_sku"),
                5 => ("customer_id as string", $"{{\"customer_id\":\"{cust}\",\"lines\":[{ok}]}}", 400, "bad_request"),
                6 => ("lines not an array", $"{{\"customer_id\":{cust},\"lines\":{ok}}}", 400, "bad_request"),
                7 => ("qty true", $"{{\"customer_id\":{cust},\"lines\":[{{\"sku\":\"ABC-1234\",\"qty\":true}}]}}", 400, "bad_request"),
                _ => ("not an object", "[1,2,3]", 400, "bad_request"),
            };
            return Expect(Req("POST", "/orders", body), status, Err(code)) is string e ? $"POST /orders ({why}): {e}" : null;
        }

        string? PatchValid()
        {
            var open = Orders.Where(o => o.Status is "new" or "paid").ToList();
            if (open.Count == 0) return PostValid();
            var o = open[rng.Next(open.Count)];
            string to = o.Status == "paid" ? "shipped" : rng.Next(4) == 0 ? "cancelled" : "paid";
            var r = Req("PATCH", $"/orders/{o.Id}", $"{{\"status\":\"{to}\"}}");
            if (Expect(r, 200, o.ToJson(to)) is string e) return $"PATCH /orders/{o.Id} {o.Status} -> {to}: {e}";
            o.Status = to;
            o.Journal.Add($"{{\"op\":\"status\",\"id\":{o.Id},\"status\":\"{to}\"}}");
            return null;
        }

        string? PatchInvalid()
        {
            var o = Orders[rng.Next(Orders.Count)];
            var (why, target, body, status, code) = rng.Next(6) switch
            {
                0 => ("unknown status", $"/orders/{o.Id}", "{\"status\":\"lost\"}", 400, "bad_request"),
                1 => ("status missing", $"/orders/{o.Id}", "{\"state\":\"paid\"}", 400, "bad_request"),
                2 => ("unknown order", "/orders/999999999", "{\"status\":\"paid\"}", 404, "not_found"),
                _ => ("transition", $"/orders/{o.Id}", $"{{\"status\":\"{Invalid(o.Status)}\"}}", 409, "invalid_transition"),
            };
            return Expect(Req("PATCH", target, body), status, Err(code)) is string e ? $"PATCH {target} ({why}, order is {o.Status}): {e}" : null;
        }

        string Invalid(string from) => from switch
        {
            "new" => rng.Next(2) == 0 ? "shipped" : "new",
            "paid" => new[] { "paid", "cancelled", "new" }[rng.Next(3)],
            _ => new[] { "new", "paid", "shipped", "cancelled" }[rng.Next(4)],
        };

        string? Read()
        {
            if (Orders.Count > 0 && rng.Next(10) < 6)
            {
                var o = Orders[rng.Next(Orders.Count)];
                return Expect(Req("GET", $"/orders/{o.Id}", null), 200, o.ToJson()) is string e ? $"GET /orders/{o.Id}: {e}" : null;
            }
            var cust = mine[rng.Next(mine.Count)];
            int pick = rng.Next(12);
            int limit = pick == 0 ? 10 : pick == 1 ? 100 : 1 + rng.Next(12);
            var target = pick == 0 ? $"/customers/{cust}/orders" : $"/customers/{cust}/orders?limit={limit}";
            var orders = ByCustomer.TryGetValue(cust, out var l) ? l : new List<Order>();
            return Expect(Req("GET", target, null), 200, ListJson(cust, orders, limit)) is string e2 ? $"GET {target}: {e2}" : null;
        }
    }

    /// <summary>The journal holds exactly the expected lines; per order in change order.</summary>
    static string? CheckJournal(DriverContext ctx, List<Order> orders)
    {
        var arg = ctx.SizeDef.Args.FindIndex(a => a.Contains("{tmp}"));
        if (arg < 0) return null;   // the task gives the program no journal path in {tmp}: nothing to check
        var file = DriverUtil.ExpandArg(ctx.SizeDef, arg, ctx.TmpDir)!;
        if (!File.Exists(file)) return $"journal {Paths.Rel(file)} does not exist after the load";
        string text;
        // The program still has the journal open for appending: share read and write.
        using (var fs = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
        using (var sr = new StreamReader(fs, new UTF8Encoding(false)))
            text = sr.ReadToEnd();
        if (text.Length > 0 && !text.EndsWith('\n')) return $"journal {Paths.Rel(file)} does not end with a newline";
        var lines = text.Split('\n')[..^1];
        int expected = orders.Sum(o => o.Journal.Count);
        if (lines.Length != expected) return $"journal has {lines.Length} lines, expected {expected} (one per successful change)";
        var byId = orders.ToDictionary(o => o.Id);
        var pos = new Dictionary<long, int>();
        for (int i = 0; i < lines.Length; i++)
        {
            var node = DriverJson.TryParse(lines[i], out var err);
            long id = 0;
            bool ok = err == null && node is JsonObject o &&
                      (DriverUtil.IsInt(o["id"], out id) || DriverUtil.IsInt(o["order"]?["id"], out id));
            if (!ok || !byId.TryGetValue(id, out var order)) return $"journal line {i + 1} names no known order: {DriverHttp.Trunc(lines[i], 160)}";
            int k = pos.GetValueOrDefault(id);
            if (k >= order.Journal.Count || lines[i] != order.Journal[k])
                return $"journal line {i + 1}: \"{DriverHttp.Trunc(lines[i], 160)}\", expected \"{DriverHttp.Trunc(k < order.Journal.Count ? order.Journal[k] : "<no more changes of this order>", 160)}\"";
            pos[id] = k + 1;
        }
        return null;
    }

    // =========================================================================================
    // Phase 2
    // =========================================================================================

    static string? Verify(DriverContext ctx, Dictionary<string, double> metrics)
    {
        int port = ctx.Port;
        var state = LoadState(ctx.TmpDir);
        if (state == null) return $"phase 1 state {StateFile} missing in {Paths.Rel(ctx.TmpDir)}";
        var (orders, touched) = state.Value;
        metrics["replayed_orders"] = orders.Count;

        bool first = true;
        foreach (var o in orders)
        {
            Func<DriverResponse> get = () => DriverHttp.Get(port, $"/orders/{o.Id}");
            var r = first ? DriverUtil.FirstRequest(get) : get();
            first = false;
            if (Expect(r, 200, o.ToJson()) is string e) return $"after restart, GET /orders/{o.Id}: {e}";
        }
        foreach (var cust in touched)
        {
            var mine = orders.Where(o => o.Customer == cust);
            if (Expect(DriverHttp.Get(port, $"/customers/{cust}/orders?limit=100"), 200, ListJson(cust, mine, 100)) is string e)
                return $"after restart, GET /customers/{cust}/orders?limit=100: {e}";
        }
        long next = orders.Count + 1;
        if (Expect(DriverHttp.Get(port, $"/orders/{next}"), 404, Err("not_found")) is string e3) return $"after restart, GET /orders/{next}: {e3}";

        // The id counter continues after the replayed orders.
        var cust0 = touched.Count > 0 ? touched[0] : DriverUtil.LoadCustomers(DriverUtil.DataPath(ctx.SizeDef, "customers", "customers-{size}.json", ctx.Size))[0].Id;
        var nu = new Order { Id = next, Customer = cust0, Lines = { ("RST-0001", 3) } };
        var r2 = DriverHttp.SendJson(port, "POST", "/orders", $"{{\"customer_id\":{cust0},\"lines\":[{{\"sku\":\"RST-0001\",\"qty\":3}}]}}");
        if (Expect(r2, 201, nu.ToJson()) is string e4) return $"after restart, POST /orders (expected id {next}): {e4}";
        if (r2.Header("Location") != $"/orders/{next}") return $"after restart, POST /orders: Location \"{r2.Header("Location")}\", expected \"/orders/{next}\"";
        return null;
    }

    // =========================================================================================
    // Checks and state
    // =========================================================================================

    static string Err(string code) => $"{{\"error\":\"{code}\"}}";

    /// <summary>A JSON response with the given status; <paramref name="node"/> is its parsed body.</summary>
    static string? CheckJson(DriverResponse r, int status, out JsonNode? node)
    {
        node = null;
        if (r.Error != null) return r.Error;
        if (r.Status != status) return $"status {r.Status}, expected {status} (body: {DriverHttp.Trunc(r.Body, 120)})";
        if (!r.Header("Content-Type").StartsWith("application/json", StringComparison.OrdinalIgnoreCase))
            return $"Content-Type \"{r.Header("Content-Type")}\", expected application/json";
        node = DriverJson.TryParse(r.Body, out var err);
        return err != null ? $"{err} (body: {DriverHttp.Trunc(r.Body)})" : null;
    }

    /// <summary>Status, Content-Type and a body equal (after parsing) to <paramref name="json"/>.</summary>
    static string? Expect(DriverResponse r, int status, string json) =>
        CheckJson(r, status, out var node) ?? Same(node, json);

    /// <summary>The parsed body, written compactly in its own field order, equals the expected
    /// JSON: names, order, types and values count; whitespace and string escaping do not.</summary>
    static string? Same(JsonNode? node, string expected)
    {
        var actual = DriverJson.Write(node);
        return actual == expected ? null : $"got {DriverHttp.Trunc(actual, 200)}, expected {DriverHttp.Trunc(expected, 200)}";
    }

    static void SaveState(string dir, List<Order> orders, List<string> touched)
    {
        var arr = new JsonArray();
        foreach (var o in orders)
            arr.Add(new JsonObject
            {
                ["id"] = o.Id, ["customer"] = o.Customer, ["status"] = o.Status,
                ["lines"] = new JsonArray(o.Lines.Select(l => (JsonNode)new JsonArray(l.Sku, l.Qty)).ToArray()),
            });
        Directory.CreateDirectory(dir);
        File.WriteAllText(Path.Combine(dir, StateFile),
            new JsonObject { ["orders"] = arr, ["touched"] = new JsonArray(touched.Select(t => (JsonNode)t).ToArray()) }.ToJsonString());
    }

    static (List<Order> Orders, List<string> Touched)? LoadState(string dir)
    {
        var file = Path.Combine(dir, StateFile);
        if (!File.Exists(file)) return null;
        var root = JsonNode.Parse(File.ReadAllText(file))!;
        var list = root["orders"]!.AsArray().Select(n => new Order
        {
            Id = n!["id"]!.GetValue<long>(),
            Customer = n["customer"]!.GetValue<string>(),
            Status = n["status"]!.GetValue<string>(),
            Lines = n["lines"]!.AsArray().Select(l => (l![0]!.GetValue<string>(), l[1]!.GetValue<int>())).ToList(),
        }).ToList();
        var touched = root["touched"]!.AsArray().Select(t => t!.GetValue<string>()).ToList();
        return (list, touched);
    }
}
