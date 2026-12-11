// Task: orders-api - JSON REST service for orders with an append-only journal that is replayed on
// start-up (create, read, list per customer, status workflow new -> paid -> shipped / cancelled).
//
// Approach: ASP.NET Core minimal APIs on Kestrel, the web stack that ships with the .NET SDK
// (shared framework Microsoft.AspNetCore.App, referenced in Bench.csproj for this task only).
// All state (orders by id, order ids per customer, the next id) and the journal are guarded by one
// lock: a change takes the id, updates memory, appends its journal line and flushes it to the OS
// (FileStream.Flush(), no fsync) before the response is written, so the journal order equals the
// order the changes were applied in. Request bodies are parsed with JsonDocument, so the strict
// checks of the spec ("2" is an integer, "2.0" and "2e0" are not) can be made on the raw tokens;
// responses and journal lines are written by a System.Text.Json source-generated serializer
// context (field order = property order, snake_case names), which also makes the program work
// under Native AOT.
//
// C# notes: WebApplication.CreateSlimBuilder is the trimmed-down host meant for Native AOT
// (Kestrel over HTTP/1.1 and HTTP/2, no HTTPS, no IIS integration); logging providers are cleared
// so nothing is written per request. Route parameters are taken as strings and checked as decimal
// digits here ("anything else is 404"). Requests that match no route, or match a route with
// another method (405 in ASP.NET Core), get the spec's 404 JSON through UseStatusCodePages.
// GET /shutdown answers "bye" and stops the host once the response has completed; Main returns 0.
using System.Globalization;
using System.Net;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Primitives;

int port = int.Parse(args[0], CultureInfo.InvariantCulture);
var store = new OrderStore(args[1], args[2]);

var builder = WebApplication.CreateSlimBuilder(args);
builder.Logging.ClearProviders();
builder.WebHost.ConfigureKestrel(k => k.Listen(IPAddress.Loopback, port));
builder.Services.ConfigureHttpJsonOptions(o => o.SerializerOptions.TypeInfoResolverChain.Insert(0, Json.Default));
var app = builder.Build();

// ASP.NET Core routing ignores case and a trailing '/'; the spec matches paths exactly. All literal
// segments here are lower case and ids are digits, so such a path can only be a 404.
app.Use((context, next) =>
{
    var path = context.Request.Path.Value ?? "";
    if (path.Length > 1 && (path.EndsWith('/') || path.AsSpan().IndexOfAnyInRange('A', 'Z') >= 0))
        context.SetEndpoint(null);
    return next(context);
});

// No route, or a route with another method: 404 {"error":"not_found"}.
app.UseStatusCodePages(async context =>
{
    var response = context.HttpContext.Response;
    response.StatusCode = StatusCodes.Status404NotFound;
    await response.WriteAsJsonAsync(new ErrorBody("not_found"), Json.Default.ErrorBody);
});

app.MapPost("/orders", async (HttpRequest request, HttpResponse response) =>
{
    var (order, error) = await ParseNewOrder(request);
    if (order == null) return Error(error!.Value.Status, error.Value.Code);
    var created = store.Create(order.Value.CustomerId, order.Value.Lines);
    response.Headers.Location = $"/orders/{created.Id}";
    return Results.Json(created, Json.Default.Order, statusCode: StatusCodes.Status201Created);
});

app.MapGet("/orders/{id}", (string id) =>
    PathId(id) is { } n && store.Get(n) is { } order
        ? Results.Json(order, Json.Default.Order)
        : Error(404, "not_found"));

app.MapGet("/customers/{id}/orders", (string id, StringValues limit) =>
{
    if (PathId(id) is not { } cid || !store.HasCustomer(cid)) return Error(404, "not_found");
    if (!int.TryParse(limit.Count == 0 ? "10" : limit[limit.Count - 1],  // last value wins
                       NumberStyles.None, CultureInfo.InvariantCulture, out int n) || n < 1 || n > 100)
        return Error(400, "bad_request");
    return Results.Json(new CustomerOrders(cid, store.Latest(cid, n)), Json.Default.CustomerOrders);
});

app.MapMethods("/orders/{id}", ["PATCH"], async (string id, HttpRequest request) =>
{
    if (PathId(id) is not { } n || !store.Exists(n)) return Error(404, "not_found");
    string? status = null;
    try
    {
        using var doc = await JsonDocument.ParseAsync(request.Body);
        if (doc.RootElement.ValueKind == JsonValueKind.Object &&
            doc.RootElement.TryGetProperty("status", out var s) && s.ValueKind == JsonValueKind.String)
            status = s.GetString();
    }
    catch (JsonException) { }
    if (status is not ("new" or "paid" or "shipped" or "cancelled")) return Error(400, "bad_request");
    return store.SetStatus(n, status) switch
    {
        { } order => Results.Json(order, Json.Default.Order),
        null => Error(409, "invalid_transition"),
    };
});

app.MapGet("/shutdown", (HttpResponse response, IHostApplicationLifetime lifetime) =>
{
    response.OnCompleted(() => { lifetime.StopApplication(); return Task.CompletedTask; });
    return Results.Text("bye", "text/plain");
});

app.Run();
store.Dispose();
return 0;

static IResult Error(int status, string code) => Results.Json(new ErrorBody(code), Json.Default.ErrorBody, statusCode: status);

// A path id: decimal digits only (no sign, no spaces), else null (-> 404).
static long? PathId(string text) =>
    text.Length is > 0 and <= 18 && text.AsSpan().IndexOfAnyExceptInRange('0', '9') < 0
        ? long.Parse(text, CultureInfo.InvariantCulture) : null;

// POST /orders body checks, in the spec's order: bad_request, unknown_customer, invalid_lines,
// then per line invalid_sku / invalid_qty.
async Task<((long CustomerId, List<OrderLine> Lines)? Order, (int Status, string Code)? Error)> ParseNewOrder(HttpRequest request)
{
    JsonDocument doc;
    try { doc = await JsonDocument.ParseAsync(request.Body); }
    catch (JsonException) { return (null, (400, "bad_request")); }
    using (doc)
    {
        var root = doc.RootElement;
        if (root.ValueKind != JsonValueKind.Object ||
            !root.TryGetProperty("customer_id", out var cidEl) || !IsInteger(cidEl) ||
            !root.TryGetProperty("lines", out var linesEl) || linesEl.ValueKind != JsonValueKind.Array)
            return (null, (400, "bad_request"));
        var lines = new List<(string Sku, long? Qty)>();
        foreach (var line in linesEl.EnumerateArray())
        {
            if (line.ValueKind != JsonValueKind.Object ||
                !line.TryGetProperty("sku", out var sku) || sku.ValueKind != JsonValueKind.String ||
                !line.TryGetProperty("qty", out var qty) || !IsInteger(qty))
                return (null, (400, "bad_request"));
            lines.Add((sku.GetString()!, qty.TryGetInt64(out long q) ? q : null));   // null: too big for int64
        }
        long? cid = cidEl.TryGetInt64(out long c) ? c : null;
        if (cid is not { } customerId || !store.HasCustomer(customerId)) return (null, (422, "unknown_customer"));
        if (lines.Count is < 1 or > 50) return (null, (422, "invalid_lines"));
        foreach (var (sku, qty) in lines)
        {
            if (!IsSku(sku)) return (null, (422, "invalid_sku"));
            if (qty is not (>= 1 and <= 999)) return (null, (422, "invalid_qty"));
        }
        return ((customerId, lines.ConvertAll(l => new OrderLine(l.Sku, (int)l.Qty!.Value))), null);
    }
}

// A JSON number written without fraction or exponent.
static bool IsInteger(JsonElement e) =>
    e.ValueKind == JsonValueKind.Number && e.GetRawText().AsSpan().IndexOfAny('.', 'e', 'E') < 0;

// ^[A-Z]{3}-[0-9]{4}$, ASCII only.
static bool IsSku(string s) =>
    s.Length == 8 && s[3] == '-' &&
    s.AsSpan(0, 3).IndexOfAnyExceptInRange('A', 'Z') < 0 && s.AsSpan(4).IndexOfAnyExceptInRange('0', '9') < 0;

record struct OrderLine(string Sku, int Qty);

sealed class Order(long id, long customerId, string status, List<OrderLine> lines)
{
    public long Id { get; } = id;
    public long CustomerId { get; } = customerId;
    public string Status { get; set; } = status;
    public List<OrderLine> Lines { get; } = lines;
    public int TotalQty => Lines.Sum(l => l.Qty);
}

record ErrorBody(string Error);
record CustomerOrders(long CustomerId, List<Order> Orders);
record CreateEntry(Order Order) { [JsonPropertyOrder(-1)] public string Op => "create"; }
record StatusEntry(long Id, string Status) { [JsonPropertyOrder(-1)] public string Op => "status"; }

[JsonSourceGenerationOptions(PropertyNamingPolicy = JsonKnownNamingPolicy.SnakeCaseLower)]
[JsonSerializable(typeof(Order))]
[JsonSerializable(typeof(ErrorBody))]
[JsonSerializable(typeof(CustomerOrders))]
[JsonSerializable(typeof(CreateEntry))]
[JsonSerializable(typeof(StatusEntry))]
partial class Json : JsonSerializerContext;

/// <summary>Orders in memory plus the journal; every member takes the one lock.</summary>
sealed class OrderStore : IDisposable
{
    readonly Lock gate = new();
    readonly HashSet<long> customers = [];
    readonly List<Order> orders = [];                         // orders[id - 1]
    readonly Dictionary<long, List<Order>> byCustomer = [];   // ascending id
    readonly FileStream journal;

    public OrderStore(string customersPath, string journalPath)
    {
        using (var doc = JsonDocument.Parse(File.ReadAllBytes(customersPath)))
            foreach (var c in doc.RootElement.GetProperty("customers").EnumerateArray())
                customers.Add(c.GetProperty("id").GetInt64());
        if (File.Exists(journalPath)) Replay(journalPath);
        journal = new FileStream(journalPath, FileMode.Append, FileAccess.Write, FileShare.Read, 4096);
    }

    // Applies every complete line of the journal (a last line without '\n' is ignored).
    void Replay(string path)
    {
        var text = File.ReadAllText(path, Encoding.UTF8);
        int end = text.LastIndexOf('\n');
        foreach (var line in text.AsSpan(0, end + 1).EnumerateLines())
        {
            if (line.IsEmpty) continue;
            using var doc = JsonDocument.Parse(line.ToString());
            var root = doc.RootElement;
            if (root.GetProperty("op").GetString() == "create")
            {
                var o = root.GetProperty("order");
                var lines = o.GetProperty("lines").EnumerateArray()
                             .Select(l => new OrderLine(l.GetProperty("sku").GetString()!, l.GetProperty("qty").GetInt32())).ToList();
                Add(new Order(o.GetProperty("id").GetInt64(), o.GetProperty("customer_id").GetInt64(),
                              o.GetProperty("status").GetString()!, lines));
            }
            else
            {
                orders[(int)root.GetProperty("id").GetInt64() - 1].Status = root.GetProperty("status").GetString()!;
            }
        }
    }

    void Add(Order order)
    {
        orders.Add(order);
        if (!byCustomer.TryGetValue(order.CustomerId, out var list)) byCustomer[order.CustomerId] = list = [];
        list.Add(order);
    }

    void Append(byte[] json)
    {
        journal.Write(json);
        journal.WriteByte((byte)'\n');
        journal.Flush();   // to the OS, no fsync
    }

    public bool HasCustomer(long id) => customers.Contains(id);

    public bool Exists(long id)
    {
        lock (gate) return id >= 1 && id <= orders.Count;
    }

    /// <summary>Snapshot of an order (status can change later), or null.</summary>
    public Order? Get(long id)
    {
        lock (gate) return id >= 1 && id <= orders.Count ? Copy(orders[(int)id - 1]) : null;
    }

    public List<Order> Latest(long customerId, int limit)
    {
        lock (gate)
        {
            if (!byCustomer.TryGetValue(customerId, out var list)) return [];
            var result = new List<Order>(Math.Min(limit, list.Count));
            for (int i = list.Count - 1; i >= 0 && result.Count < limit; i--) result.Add(Copy(list[i]));
            return result;
        }
    }

    public Order Create(long customerId, List<OrderLine> lines)
    {
        lock (gate)
        {
            var order = new Order(orders.Count + 1, customerId, "new", lines);
            Add(order);
            Append(JsonSerializer.SerializeToUtf8Bytes(new CreateEntry(order), Json.Default.CreateEntry));
            return Copy(order);
        }
    }

    /// <summary>Applies an allowed transition and returns the order; null for an invalid one.</summary>
    public Order? SetStatus(long id, string status)
    {
        lock (gate)
        {
            var order = orders[(int)id - 1];
            bool allowed = (order.Status, status) is ("new", "paid") or ("paid", "shipped") or ("new", "cancelled");
            if (!allowed) return null;
            order.Status = status;
            Append(JsonSerializer.SerializeToUtf8Bytes(new StatusEntry(id, status), Json.Default.StatusEntry));
            return Copy(order);
        }
    }

    static Order Copy(Order o) => new(o.Id, o.CustomerId, o.Status, o.Lines);

    public void Dispose() => journal.Dispose();
}
