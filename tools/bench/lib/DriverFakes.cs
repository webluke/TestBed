// DriverFakes.cs - tiny in-process implementations of the biz-web, orders-api and chat-server
// contracts, used only by `bench selftest` (Selftest.cs) to prove that each driver accepts a
// correct server and rejects a broken one. Each fake can be told to make one specific mistake.
// They stand in for the program under test through FakeProcess, a RunningProcess whose "exit"
// is the fake's shutdown.
using System.Globalization;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Bench;

/// <summary>A RunningProcess stand-in: "exits" when the fake server shuts down.</summary>
sealed class FakeProcess
{
    volatile bool exited;
    public readonly RunningProcess Proc;
    public Action? OnKill;

    public FakeProcess()
    {
        Proc = new RunningProcess { Pid = Environment.ProcessId };
        Proc.Clock.Start();
        Proc.HasExited = () => exited;
        Proc.Kill = () => { OnKill?.Invoke(); exited = true; };
    }

    public void Exit() => exited = true;
}

// =============================================================================================
// biz-web
// =============================================================================================

sealed class FakeWebApp : IDisposable
{
    public enum Flaw { None, WrongMarker, Unescaped, AcceptsInvalid }

    readonly List<CustomerRec> customers;
    readonly Flaw flaw;
    readonly MiniHttpServer server;
    readonly FakeProcess process;
    readonly object gate = new();

    public FakeWebApp(int port, List<CustomerRec> data, FakeProcess process, Flaw flaw = Flaw.None)
    {
        customers = data.Select(c => c.Clone()).ToList();
        this.flaw = flaw;
        this.process = process;
        server = new MiniHttpServer(port, Handle);
        process.OnKill = () => server.Dispose();
    }

    static MiniResponse NotFound() => MiniResponse.Text(404, "Not Found");
    static MiniResponse Html(int status, string body) => MiniResponse.Text(status, body, "text/html; charset=utf-8");

    /// <summary>Escapes &amp; &lt; &gt; " ' and writes characters outside the BMP as hex references,
    /// so the driver's decoder sees both raw UTF-8 and references.</summary>
    string Esc(string s)
    {
        if (flaw == Flaw.Unescaped) return s;
        var sb = new StringBuilder();
        foreach (var r in s.EnumerateRunes())
        {
            switch (r.Value)
            {
                case '&': sb.Append("&amp;"); break;
                case '<': sb.Append("&lt;"); break;
                case '>': sb.Append("&gt;"); break;
                case '"': sb.Append("&quot;"); break;
                case '\'': sb.Append("&#39;"); break;
                default:
                    if (r.Value > 0xFFFF) sb.Append("&#x").Append(r.Value.ToString("X")).Append(';');
                    else sb.Append(r.ToString());
                    break;
            }
        }
        return sb.ToString();
    }

    MiniResponse Handle(MiniRequest req)
    {
        if (req.Method == "GET" && req.Target == "/shutdown")
            return new MiniResponse { Body = "bye"u8.ToArray(), Close = true, After = () => new Thread(() => { server.Dispose(); process.Exit(); }).Start() };
        lock (gate)
        {
            int pages = (customers.Count + 49) / 50;
            if (req.Method == "GET" && req.Path == "/")
            {
                int page = 1;
                var pageText = req.QueryParam("page");   // last value wins
                if (pageText != null && !int.TryParse(pageText, NumberStyles.None, CultureInfo.InvariantCulture, out page)) return NotFound();
                if (page < 1 || page > pages) return NotFound();
                var sb = new StringBuilder("<!doctype html><title>Customers</title>\n");
                sb.Append($"<table data-page=\"{page}\" data-pages=\"{pages}\" data-total=\"{customers.Count}\">\n");
                foreach (var c in customers.Skip((page - 1) * 50).Take(50))
                {
                    var nameMarker = flaw == Flaw.WrongMarker && c.Id == "7" ? "<td data-field='name'>" : "<td data-field=\"name\">";
                    sb.Append($"<tr data-id=\"{c.Id}\">{nameMarker}{Esc(c.Name)}</td><td data-field=\"email\">{Esc(c.Email)}</td>")
                      .Append($"<td data-field=\"credit_limit\">{c.CreditLimit}</td><td data-field=\"active\">{(c.Active ? "yes" : "no")}</td>")
                      .Append($"<td><a href=\"/customers/{c.Id}/edit\">Edit</a></td></tr>\n");
                }
                return Html(200, sb.Append("</table>\n").ToString());
            }
            var parts = req.Path.Split('/');
            if (parts.Length < 3 || parts[1] != "customers" || !int.TryParse(parts[2], NumberStyles.None, CultureInfo.InvariantCulture, out int id)
                || id < 1 || id > customers.Count || parts[2] != id.ToString(CultureInfo.InvariantCulture))
                return NotFound();
            var cust = customers[id - 1];
            if (req.Method == "GET" && parts.Length == 4 && parts[3] == "edit" && (req.Query == "" || req.Query == "saved=1"))
                return Html(200, EditPage(cust.Id, cust.Name, cust.Email, cust.Phone, cust.CreditLimit.ToString(CultureInfo.InvariantCulture), cust.Active, cust.Notes, req.Query == "saved=1", []));
            if (req.Method == "POST" && parts.Length == 3)
            {
                var f = ParseForm(req.BodyText);
                string Get(string k) => f.TryGetValue(k, out var v) ? v : "";
                string name = Get("name"), email = Get("email"), phone = Get("phone"), limit = Get("credit_limit"), notes = Get("notes");
                bool active = f.ContainsKey("active");
                var errors = new List<string>();
                if (name.EnumerateRunes().Count() is < 1 or > 100) errors.Add("name");
                if (!ValidEmail(email)) errors.Add("email");
                if (!(limit.Length is >= 1 and <= 7 && limit.All(char.IsAsciiDigit) && int.Parse(limit, CultureInfo.InvariantCulture) <= 1_000_000)) errors.Add("credit_limit");
                if (errors.Count > 0 && flaw != Flaw.AcceptsInvalid)
                    return Html(422, EditPage(cust.Id, name, email, phone, limit, active, notes, false, errors));
                if (errors.Count == 0)
                    (cust.Name, cust.Email, cust.Phone, cust.CreditLimit, cust.Active, cust.Notes) = (name, email, phone, long.Parse(limit, CultureInfo.InvariantCulture), active, notes);
                return new MiniResponse { Status = 303, Headers = { ("Location", $"/customers/{cust.Id}/edit?saved=1") } };
            }
            return NotFound();
        }
    }

    static bool ValidEmail(string e)
    {
        int at = e.IndexOf('@');
        if (at <= 0 || e.IndexOf('@', at + 1) >= 0) return false;
        var domain = e[(at + 1)..];
        for (int i = 1; i < domain.Length - 1; i++) if (domain[i] == '.') return true;
        return false;
    }

    string EditPage(string id, string name, string email, string phone, string limit, bool active, string notes, bool saved, List<string> errors)
    {
        var sb = new StringBuilder("<!doctype html><title>Edit</title>\n");
        if (saved) sb.Append("<p data-saved=\"1\">Saved</p>\n");
        if (errors.Count > 0)
        {
            sb.Append($"<ul data-errors=\"{errors.Count}\">\n");
            if (errors.Contains("name")) sb.Append("<li data-error=\"name\">Name must be 1 to 100 characters.</li>\n");
            if (errors.Contains("email")) sb.Append("<li data-error=\"email\">Email must look like name@example.com.</li>\n");
            if (errors.Contains("credit_limit")) sb.Append("<li data-error=\"credit_limit\">Credit limit must be a whole number from 0 to 1000000.</li>\n");
            sb.Append("</ul>\n");
        }
        sb.Append($"<form method=\"post\" action=\"/customers/{id}\">\n")
          .Append($"<label>Name <input type=\"text\" name=\"name\" value=\"{Esc(name)}\"></label>\n")
          .Append($"<input type=\"text\" name=\"email\" value=\"{Esc(email)}\">\n")
          .Append($"<input type=\"text\" name=\"phone\" value=\"{Esc(phone)}\">\n")
          .Append($"<input type=\"text\" name=\"credit_limit\" value=\"{Esc(limit)}\">\n")
          .Append(active ? "<input type=\"checkbox\" name=\"active\" value=\"1\" checked>\n" : "<input type=\"checkbox\" name=\"active\" value=\"1\">\n")
          .Append($"<textarea name=\"notes\">{Esc(notes)}</textarea>\n<button>Save</button>\n</form>\n");
        return sb.ToString();
    }

    public static Dictionary<string, string> ParseForm(string body)
    {
        var d = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var pair in body.Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            int eq = pair.IndexOf('=');
            string k = eq < 0 ? pair : pair[..eq], v = eq < 0 ? "" : pair[(eq + 1)..];
            d[Uri.UnescapeDataString(k.Replace('+', ' '))] = Uri.UnescapeDataString(v.Replace('+', ' '));
        }
        return d;
    }

    public void Dispose() => server.Dispose();
}

// =============================================================================================
// orders-api
// =============================================================================================

sealed class FakeOrdersApi : IDisposable
{
    public enum Flaw { None, DuplicateId, SkipsId, NoJournal }

    sealed class O { public long Id; public long Customer; public string Status = "new"; public JsonArray Lines = new(); public long Total; }

    readonly HashSet<long> customers;
    readonly string journal;
    readonly Flaw flaw;
    readonly MiniHttpServer server;
    readonly FakeProcess process;
    readonly object gate = new();
    readonly Dictionary<long, O> orders = new();
    long nextId = 1;
    int creates;

    public FakeOrdersApi(int port, IEnumerable<long> customerIds, string journalPath, FakeProcess process, Flaw flaw = Flaw.None)
    {
        customers = customerIds.ToHashSet();
        journal = journalPath;
        this.flaw = flaw;
        this.process = process;
        if (File.Exists(journal))
        {
            var text = File.ReadAllText(journal);
            foreach (var line in text.Split('\n')[..^1])
            {
                var j = JsonNode.Parse(line)!;
                if ((string)j["op"]! == "create")
                {
                    var o = j["order"]!;
                    var ord = new O { Id = (long)o["id"]!, Customer = (long)o["customer_id"]!, Status = (string)o["status"]!, Lines = (JsonArray)o["lines"]!.DeepClone(), Total = (long)o["total_qty"]! };
                    orders[ord.Id] = ord;
                    nextId = Math.Max(nextId, ord.Id + 1);
                }
                else orders[(long)j["id"]!].Status = (string)j["status"]!;
            }
        }
        server = new MiniHttpServer(port, Handle);
        process.OnKill = () => server.Dispose();
    }

    static MiniResponse Err(int status, string code) => MiniResponse.Json(status, $"{{\"error\":\"{code}\"}}");

    static string Json(O o) =>
        $"{{\"id\":{o.Id},\"customer_id\":{o.Customer},\"status\":\"{o.Status}\",\"lines\":{DriverJson.Write(o.Lines)},\"total_qty\":{o.Total}}}";

    void Append(string line)
    {
        if (flaw == Flaw.NoJournal) return;
        using var fs = new FileStream(journal, FileMode.Append, FileAccess.Write, FileShare.ReadWrite);
        var b = Encoding.UTF8.GetBytes(line + "\n");
        fs.Write(b);
    }

    MiniResponse Handle(MiniRequest req)
    {
        if (req.Method == "GET" && req.Target == "/shutdown")
            return new MiniResponse { Body = "bye"u8.ToArray(), Close = true, After = () => new Thread(() => { server.Dispose(); process.Exit(); }).Start() };
        var p = req.Path.Split('/');
        lock (gate)
        {
            if (req.Method == "POST" && req.Path == "/orders") return Create(req.BodyText);
            if (p.Length == 3 && p[1] == "orders" && long.TryParse(p[2], NumberStyles.None, CultureInfo.InvariantCulture, out var id))
            {
                if (!orders.TryGetValue(id, out var o)) return Err(404, "not_found");
                if (req.Method == "GET") return MiniResponse.Json(200, Json(o));
                if (req.Method != "PATCH") return Err(404, "not_found");
                var body = DriverJson.TryParse(req.BodyText, out _) as JsonObject;
                if (!DriverUtil.IsString(body?["status"], out var to) || to is not ("new" or "paid" or "shipped" or "cancelled")) return Err(400, "bad_request");
                bool ok = (o.Status, to) is ("new", "paid") or ("paid", "shipped") or ("new", "cancelled");
                if (!ok) return Err(409, "invalid_transition");
                o.Status = to;
                Append($"{{\"op\":\"status\",\"id\":{o.Id},\"status\":\"{to}\"}}");
                return MiniResponse.Json(200, Json(o));
            }
            if (req.Method == "GET" && p.Length == 4 && p[1] == "customers" && p[3] == "orders" && long.TryParse(p[2], NumberStyles.None, CultureInfo.InvariantCulture, out var cid))
            {
                if (!customers.Contains(cid)) return Err(404, "not_found");
                int limit = 10;
                var lim = req.QueryParam("limit");
                if (lim != null && !(lim.All(char.IsAsciiDigit) && int.TryParse(lim, out limit) && limit is >= 1 and <= 100)) return Err(400, "bad_request");
                var list = orders.Values.Where(o => o.Customer == cid).OrderByDescending(o => o.Id).Take(limit).Select(Json);
                return MiniResponse.Json(200, $"{{\"customer_id\":{cid},\"orders\":[{string.Join(",", list)}]}}");
            }
            return Err(404, "not_found");
        }
    }

    MiniResponse Create(string text)
    {
        if (DriverJson.TryParse(text, out _) is not JsonObject b || !DriverUtil.IsInt(b["customer_id"], out var cust) || b["lines"] is not JsonArray lines)
            return Err(400, "bad_request");
        foreach (var l in lines)
            if (l is not JsonObject lo || !DriverUtil.IsString(lo["sku"], out _) || !DriverUtil.IsInt(lo["qty"], out _)) return Err(400, "bad_request");
        if (!customers.Contains(cust)) return Err(422, "unknown_customer");
        if (lines.Count is < 1 or > 50) return Err(422, "invalid_lines");
        var clean = new JsonArray();
        long total = 0;
        foreach (var l in lines)
        {
            DriverUtil.IsString(l!["sku"], out var sku);
            DriverUtil.IsInt(l["qty"], out var qty);
            if (!System.Text.RegularExpressions.Regex.IsMatch(sku, "^[A-Z]{3}-[0-9]{4}$")) return Err(422, "invalid_sku");
            if (qty is < 1 or > 999) return Err(422, "invalid_qty");
            clean.Add(new JsonObject { ["sku"] = sku, ["qty"] = qty });
            total += qty;
        }
        creates++;
        var o = new O { Id = nextId, Customer = cust, Lines = clean, Total = total };
        if (!(flaw == Flaw.DuplicateId && creates == 5)) nextId++;   // flaw: the 5th order's id is reused
        if (flaw == Flaw.SkipsId && creates == 5) nextId++;          // flaw: an id after the 5th order is skipped
        orders[o.Id] = o;
        var json = Json(o);
        Append($"{{\"op\":\"create\",\"order\":{json}}}");
        return new MiniResponse { Status = 201, ContentType = "application/json", Body = Encoding.UTF8.GetBytes(json), Headers = { ("Location", $"/orders/{o.Id}") } };
    }

    public void Dispose() => server.Dispose();
}

// =============================================================================================
// chat-server
// =============================================================================================

sealed class FakeChatServer : IDisposable
{
    public enum Flaw { None, DropsOne }

    sealed class Client { public required Socket S; public string? Room, Name; }

    readonly TcpListener listener;
    readonly Flaw flaw;
    readonly FakeProcess process;
    readonly object gate = new();
    readonly List<Client> all = new();
    int deliveries;
    volatile bool stopping;

    public FakeChatServer(int port, FakeProcess process, Flaw flaw = Flaw.None)
    {
        this.flaw = flaw;
        this.process = process;
        listener = new TcpListener(IPAddress.Loopback, port);
        listener.Start(1024);
        process.OnKill = Stop;
        new Thread(() =>
        {
            while (!stopping)
            {
                Socket s;
                try { s = listener.AcceptSocket(); } catch { break; }
                var c = new Client { S = s };
                lock (gate) all.Add(c);
                new Thread(() => Serve(c)) { IsBackground = true }.Start();
            }
        }) { IsBackground = true }.Start();
    }

    void Send(Client c, string line)
    {
        try { c.S.Send(Encoding.UTF8.GetBytes(line + "\n")); } catch { /* gone: ignored */ }
    }

    void Serve(Client c)
    {
        var buf = new List<byte>();
        var chunk = new byte[8192];
        try
        {
            while (true)
            {
                int n = c.S.Receive(chunk);
                if (n <= 0) break;
                buf.AddRange(chunk.AsSpan(0, n));
                int nl;
                while ((nl = buf.IndexOf((byte)'\n')) >= 0)
                {
                    var line = Encoding.UTF8.GetString(buf.GetRange(0, nl).ToArray()).TrimEnd('\r');
                    buf.RemoveRange(0, nl + 1);
                    if (!Line(c, line)) return;
                }
            }
        }
        catch { }
        finally
        {
            lock (gate) all.Remove(c);
            try { c.S.Close(); } catch { }
        }
    }

    /// <summary>Handles one line; false = close this connection.</summary>
    bool Line(Client c, string line)
    {
        lock (gate)
        {
            var w = line.Split(' ');
            if (line == "QUIT") { Send(c, "BYE"); return false; }
            if (line == "SHUTDOWN") { Send(c, "BYE"); new Thread(Stop).Start(); return false; }
            if (w.Length == 3 && w[0] == "JOIN" && c.Room == null) { (c.Room, c.Name) = (w[1], w[2]); Send(c, "OK"); return true; }
            if (line.StartsWith("MSG ") && c.Room != null)
            {
                var text = $"{c.Room} {c.Name}: {line[4..]}";
                foreach (var o in all.Where(o => o.Room == c.Room))
                    if (!(flaw == Flaw.DropsOne && ++deliveries == 7)) Send(o, text);
                return true;
            }
            Send(c, "ERR");
            return true;
        }
    }

    void Stop()
    {
        stopping = true;
        try { listener.Stop(); } catch { }
        lock (gate) foreach (var c in all) { try { c.S.Close(); } catch { } }
        process.Exit();
    }

    public void Dispose() => Stop();
}
