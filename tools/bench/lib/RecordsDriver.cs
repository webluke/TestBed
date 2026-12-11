// RecordsDriver.cs - the records server of the biz-desktop task (client driver, see AppDriver.cs).
//
// The GUI program under test is the client: it loads customers from this in-process server and
// saves two edited customers back, one through the language's HTTP client API and one through a
// hand-written HTTP/1.1 exchange on a raw TCP socket. The server (MiniHttpServer, raw sockets)
// therefore accepts any well-formed HTTP/1.x client: keep-alive or Connection: close,
// Content-Length or chunked request bodies, Expect: 100-continue; Upgrade headers are ignored.
//
// Wire contract: tasks/biz-desktop/README.md ("Wire contract", contract version 1).
//
//   Data      driver_args "customers" (a file in data/): {"customers":[...]} with the seven fields
//             id, name, email, phone, credit_limit, active, notes in that order; ids 1..N.
//   GET /customers        200, application/json; charset=utf-8, the file's bytes unchanged
//   GET /customers/{id}   200, the current record as canonical JSON (DriverJson.Write)
//   PUT /customers/{id}   body: exactly the seven fields in that order, with their types
//                         (integer id equal to the path id, strings, integer credit_limit,
//                         boolean active); 200 with the stored record in canonical JSON;
//                         anything else 400 {"error":"bad_request"}
//   unknown id, any other request: 404 {"error":"not_found"}
//
// Verification (Finish):
//   1. the requests: exactly GET /customers, PUT /customers/A, GET /customers/B, PUT /customers/B,
//      in that order (A and B from the edits file, the task's second argument, when it can be read)
//   2. the PUT log: one line "PUT /customers/<id>\t<canonical JSON>" per PUT, sorted by id
//      (numerically, stable), equal to expected/<size>.puts.txt.
// The observed log is also written to {tmp}/records-puts.txt. Under `expect`
// (AppDrivers.RecordExpected) the log is written to expected/<size>.puts.txt instead of compared.
//
// Metrics: server_requests, bytes_sent (server -> program), bytes_received (program -> server).
using System.Text;
using System.Text.Json.Nodes;

namespace Bench;

sealed class RecordsDriver : IClientDriver
{
    public string Id => "records";

    /// <summary>The fields of a customer record, in canonical order.</summary>
    static readonly string[] Fields = ["id", "name", "email", "phone", "credit_limit", "active", "notes"];

    MiniHttpServer? server;
    TaskDef? task;
    string size = "", tmpDir = "";
    byte[] listBody = [];
    string? idA, idB;                                    // from the edits file, if readable
    readonly object gate = new();
    readonly List<string> requests = new();              // "METHOD target" in arrival order
    readonly List<(long Id, string Line)> puts = new();
    readonly Dictionary<long, JsonObject> records = new();

    public void Start(int port, TaskDef task, string size, string tmpDir)
    {
        this.task = task;
        this.size = size;
        this.tmpDir = tmpDir;
        var sd = task.Sizes[size];
        var path = DriverUtil.DataPath(sd, "customers", "customers-{size}.json", size);
        if (!File.Exists(path)) throw new FileNotFoundException($"customers data {Paths.Rel(path)} not found (run `gen`)");
        listBody = File.ReadAllBytes(path);
        foreach (var c in DriverUtil.LoadCustomers(path))
        {
            if (!DriverUtil.IsInt(c.Raw["id"], out var id)) throw new InvalidDataException($"{Paths.Rel(path)}: customer id {c.Id} is not an integer");
            if (!records.TryAdd(id, (JsonObject)c.Raw.DeepClone())) throw new InvalidDataException($"{Paths.Rel(path)}: duplicate customer id {id}");
        }
        // The edits file (second argument) names customers A and B; used to check the request order.
        try
        {
            if (DriverUtil.ExpandArg(sd, 1, tmpDir) is string edits && File.Exists(edits) && JsonNode.Parse(File.ReadAllBytes(edits)) is JsonObject e)
            {
                if (DriverUtil.IsInt(e["a"]?["id"], out var a)) idA = a.ToString();
                if (DriverUtil.IsInt(e["b"]?["id"], out var b)) idB = b.ToString();
            }
        }
        catch { /* the PUT log still catches wrong ids */ }
        server = new MiniHttpServer(port, Handle);
    }

    MiniResponse Handle(MiniRequest req)
    {
        static MiniResponse NotFound() => MiniResponse.Json(404, "{\"error\":\"not_found\"}");
        static MiniResponse Bad() => MiniResponse.Json(400, "{\"error\":\"bad_request\"}");

        lock (gate)
        {
            requests.Add(req.Method + " " + req.Target);
            if (req.Target == "/customers")
                return req.Method == "GET" ? new MiniResponse { ContentType = "application/json; charset=utf-8", Body = listBody } : NotFound();
            if (!req.Target.StartsWith("/customers/") || !long.TryParse(req.Target["/customers/".Length..], out var id)
                || id.ToString() != req.Target["/customers/".Length..] || !records.TryGetValue(id, out var rec))
                return NotFound();
            switch (req.Method)
            {
                case "GET":
                    return MiniResponse.Json(200, DriverJson.Write(rec));
                case "PUT":
                    if (DriverJson.TryParse(req.BodyText, out _) is not JsonObject obj || !ValidRecord(obj, id)) return Bad();
                    var canonical = DriverJson.Write(obj);
                    puts.Add((id, $"PUT /customers/{id}\t{canonical}"));
                    records[id] = obj;
                    return MiniResponse.Json(200, canonical);
                default:
                    return NotFound();
            }
        }
    }

    /// <summary>Exactly the seven fields, in order, with the right types, and the path's id.</summary>
    static bool ValidRecord(JsonObject o, long pathId)
    {
        if (!o.Select(p => p.Key).SequenceEqual(Fields)) return false;
        return DriverUtil.IsInt(o["id"], out var id) && id == pathId
            && DriverUtil.IsString(o["name"], out _) && DriverUtil.IsString(o["email"], out _) && DriverUtil.IsString(o["phone"], out _)
            && DriverUtil.IsInt(o["credit_limit"], out _)
            && o["active"] is JsonValue a && a.GetValueKind() is System.Text.Json.JsonValueKind.True or System.Text.Json.JsonValueKind.False
            && DriverUtil.IsString(o["notes"], out _);
    }

    public DriverResult Finish()
    {
        var metrics = new Dictionary<string, double>();
        if (server == null) return new DriverResult("records server was not started", metrics);
        server.Dispose();
        metrics["server_requests"] = server.Requests;
        metrics["bytes_sent"] = server.BytesOut;
        metrics["bytes_received"] = server.BytesIn;

        List<string> seen;
        string actual;
        lock (gate)
        {
            seen = requests.ToList();
            actual = string.Concat(puts.OrderBy(p => p.Id).Select(p => p.Line + "\n"));
        }
        var logFile = Path.Combine(tmpDir, "records-puts.txt");
        try { File.WriteAllText(logFile, actual, new UTF8Encoding(false)); } catch { }

        if (server.ProtocolError != null) return new DriverResult("records server: " + server.ProtocolError, metrics);
        if (CheckRequests(seen) is string reqErr) return new DriverResult(reqErr, metrics);

        var expectedFile = ExpectedPutsPath(task!, size);
        if (AppDrivers.RecordExpected)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(expectedFile)!);
            File.WriteAllText(expectedFile, actual, new UTF8Encoding(false));
            return new DriverResult(null, metrics);
        }
        if (!File.Exists(expectedFile))
            return new DriverResult($"no expected PUT log {Paths.Rel(expectedFile)} (run the `expect` command); this run's log is {Paths.Rel(logFile)}", metrics);
        var expected = File.ReadAllText(expectedFile).Replace("\r\n", "\n").TrimEnd('\n');
        if (expected != actual.TrimEnd('\n'))
            return new DriverResult($"PUT log differs from {Paths.Rel(expectedFile)}: {DriverUtil.FirstDiff(expected, actual.TrimEnd('\n'))}", metrics);
        return new DriverResult(null, metrics);
    }

    /// <summary>Exactly GET /customers, PUT /customers/A, GET /customers/B, PUT /customers/B.</summary>
    string? CheckRequests(List<string> seen)
    {
        string a = idA ?? (seen.Count > 1 && seen[1].StartsWith("PUT /customers/") ? seen[1]["PUT /customers/".Length..] : "<A>");
        string b = idB ?? (seen.Count > 2 && seen[2].StartsWith("GET /customers/") ? seen[2]["GET /customers/".Length..] : "<B>");
        string[] want = ["GET /customers", $"PUT /customers/{a}", $"GET /customers/{b}", $"PUT /customers/{b}"];
        for (int i = 0; i < Math.Max(want.Length, seen.Count); i++)
        {
            if (i >= seen.Count) return $"the program sent {seen.Count} requests; missing request {i + 1}: {want[i]}";
            if (i >= want.Length) return $"unexpected extra request {i + 1}: {DriverHttp.Trunc(seen[i])} (exactly 4 expected)";
            if (seen[i] != want[i]) return $"request {i + 1} was \"{DriverHttp.Trunc(seen[i])}\", expected \"{want[i]}\"";
        }
        return null;
    }

    public static string ExpectedPutsPath(TaskDef task, string size) => Path.Combine(task.Dir, "expected", size + ".puts.txt");
}
