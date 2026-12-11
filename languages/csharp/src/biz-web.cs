// Task: biz-web - server-rendered customer records web app: a paged list, an edit form, form posts
// with validation, 303 after a save, 422 with the error list after a failed one.
//
// Approach: ASP.NET Core minimal APIs on Kestrel, the web stack that ships with the .NET SDK
// (shared framework Microsoft.AspNetCore.App, referenced in Bench.csproj for this task only). Pages
// are built with a StringBuilder and WebUtility.HtmlEncode for every value from the data (it
// writes &lt; &gt; &amp; &quot; &#39;, plus numeric references for U+00A0-U+00FF and characters
// outside the BMP). Razor Pages/MVC would be the heavier ASP.NET Core choice, but they rely on
// runtime reflection and are not supported under Native AOT; minimal APIs are, so the same program
// runs in both variants. Form bodies are decoded by HttpRequest.ReadFormAsync (application/
// x-www-form-urlencoded: '+' -> space, %XX -> UTF-8 bytes).
// Customers are immutable records in an array indexed by id - 1; a save replaces the element (an
// atomic reference write), so a page renders from consistent records without locking.
//
// C# notes: WebApplication.CreateSlimBuilder is the trimmed-down host meant for Native AOT; the
// customers file is read with a source-generated System.Text.Json context (snake_case names).
// Logging providers are cleared. ASP.NET Core routing ignores case and a trailing '/'; the spec
// matches paths exactly, so a small middleware sends such paths to the 404 handler. Requests that
// match no route, or a route with another method, get "Not Found" from UseStatusCodePages.
// GET /shutdown answers "bye" and stops the host once the response has completed; Main returns 0.
using System.Globalization;
using System.Net;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Primitives;

const int PageSize = 50;
const string Html = "text/html; charset=utf-8";

int port = int.Parse(args[0], CultureInfo.InvariantCulture);
var customers = JsonSerializer.Deserialize(File.ReadAllBytes(args[1]), Json.Default.CustomersFile)!.Customers.ToArray();
int pages = (customers.Length + PageSize - 1) / PageSize;

var builder = WebApplication.CreateSlimBuilder(args);
builder.Logging.ClearProviders();
builder.WebHost.ConfigureKestrel(k => k.Listen(IPAddress.Loopback, port));
var app = builder.Build();

// Exact path matching: all literal segments are lower case and ids are digits.
app.Use((context, next) =>
{
    var path = context.Request.Path.Value ?? "";
    if (path.Length > 1 && (path.EndsWith('/') || path.AsSpan().IndexOfAnyInRange('A', 'Z') >= 0))
        context.SetEndpoint(null);
    return next(context);
});

// Everything else (unknown route, other method, empty 404 from a handler): 404 text/plain.
app.UseStatusCodePages(async context =>
{
    var response = context.HttpContext.Response;
    response.StatusCode = StatusCodes.Status404NotFound;
    response.ContentType = "text/plain";
    await response.WriteAsync("Not Found");
});

app.MapGet("/", (StringValues page) =>
    Digits(Last(page) ?? "1") is { } p && p >= 1 && p <= pages
        ? Results.Content(ListPage((int)p), Html)
        : Results.NotFound());

app.MapGet("/customers/{id}/edit", (string id, StringValues saved) =>
    Find(id) is { } c
        ? Results.Content(EditPage(c.Id, FormValues.Of(c), Last(saved) == "1", []), Html)
        : Results.NotFound());

app.MapPost("/customers/{id}", async (string id, HttpRequest request, HttpResponse response) =>
{
    if (Find(id) is not { } current) return Results.NotFound();
    var form = await request.ReadFormAsync();
    var v = new FormValues(Last(form["name"]) ?? "", Last(form["email"]) ?? "", Last(form["phone"]) ?? "",
                           Last(form["credit_limit"]) ?? "", form.ContainsKey("active"), Last(form["notes"]) ?? "");
    var errors = Validate(v);
    if (errors.Count > 0)
        return Results.Content(EditPage(current.Id, v, false, errors), Html, statusCode: StatusCodes.Status422UnprocessableEntity);
    customers[current.Id - 1] = current with
    {
        Name = v.Name, Email = v.Email, Phone = v.Phone, CreditLimit = int.Parse(v.CreditLimit, CultureInfo.InvariantCulture),
        Active = v.Active, Notes = v.Notes,
    };
    response.Headers.Location = $"/customers/{current.Id}/edit?saved=1";
    return Results.StatusCode(StatusCodes.Status303SeeOther);
});

app.MapGet("/shutdown", (HttpResponse response, IHostApplicationLifetime lifetime) =>
{
    response.OnCompleted(() => { lifetime.StopApplication(); return Task.CompletedTask; });
    return Results.Text("bye", "text/plain");
});

app.Run();
return 0;

// The customer with this path id, or null (not digits, or no such id -> 404).
Customer? Find(string id) => Digits(id) is { } n && n >= 1 && n <= customers.Length ? customers[n - 1] : null;

string ListPage(int page)
{
    var sb = new StringBuilder("<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customers</title></head><body>\n<h1>Customers</h1>\n");
    sb.Append($"<table data-page=\"{page}\" data-pages=\"{pages}\" data-total=\"{customers.Length}\">\n");
    sb.Append("<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n");
    for (int i = (page - 1) * PageSize; i < Math.Min(page * PageSize, customers.Length); i++)
    {
        var c = customers[i];
        sb.Append($"<tr data-id=\"{c.Id}\"><td data-field=\"name\">{E(c.Name)}</td><td data-field=\"email\">{E(c.Email)}</td>");
        sb.Append($"<td data-field=\"credit_limit\">{c.CreditLimit}</td><td data-field=\"active\">{(c.Active ? "yes" : "no")}</td>");
        sb.Append($"<td><a href=\"/customers/{c.Id}/edit\">Edit</a></td></tr>\n");
    }
    sb.Append("</table>\n<p>");
    if (page > 1) sb.Append($"<a href=\"/?page={page - 1}\">Previous</a> ");
    if (page < pages) sb.Append($"<a href=\"/?page={page + 1}\">Next</a>");
    sb.Append("</p>\n</body></html>\n");
    return sb.ToString();
}

/// <summary>The last value of a repeated query or form key (the contract says the last one wins);
/// a plain string binding would join repeats with commas.</summary>
static string? Last(StringValues values) => values.Count == 0 ? null : values[values.Count - 1];

static string EditPage(int id, FormValues v, bool saved, List<string> errors)
{
    var sb = new StringBuilder($"<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customer {id}</title></head><body>\n<h1>Customer {id}</h1>\n");
    if (saved) sb.Append("<p data-saved=\"1\">Saved</p>\n");
    if (errors.Count > 0)
    {
        sb.Append($"<ul data-errors=\"{errors.Count}\">\n");
        foreach (var field in errors) sb.Append($"<li data-error=\"{field}\">{ErrorText(field)}</li>\n");
        sb.Append("</ul>\n");
    }
    sb.Append($"<form method=\"post\" action=\"/customers/{id}\">\n");
    sb.Append($"<label>Name <input type=\"text\" name=\"name\" value=\"{E(v.Name)}\"></label><br>\n");
    sb.Append($"<label>Email <input type=\"text\" name=\"email\" value=\"{E(v.Email)}\"></label><br>\n");
    sb.Append($"<label>Phone <input type=\"text\" name=\"phone\" value=\"{E(v.Phone)}\"></label><br>\n");
    sb.Append($"<label>Credit limit <input type=\"text\" name=\"credit_limit\" value=\"{E(v.CreditLimit)}\"></label><br>\n");
    sb.Append(v.Active ? "<label><input type=\"checkbox\" name=\"active\" value=\"1\" checked> Active</label><br>\n"
                       : "<label><input type=\"checkbox\" name=\"active\" value=\"1\"> Active</label><br>\n");
    sb.Append($"<label>Notes <textarea name=\"notes\">{E(v.Notes)}</textarea></label><br>\n");
    sb.Append("<button type=\"submit\">Save</button>\n</form>\n<p><a href=\"/\">Back to the list</a></p>\n</body></html>\n");
    return sb.ToString();
}

static string ErrorText(string field) => field switch
{
    "name" => "Name must be 1 to 100 characters.",
    "email" => "Email must look like name@example.com.",
    _ => "Credit limit must be a whole number from 0 to 1000000.",
};

static string E(string text) => WebUtility.HtmlEncode(text);

// Decimal digits only (no sign, no spaces), else null.
static long? Digits(string text) =>
    text.Length is > 0 and <= 18 && text.AsSpan().IndexOfAnyExceptInRange('0', '9') < 0
        ? long.Parse(text, CultureInfo.InvariantCulture) : null;

// The shared validation rules (biz-desktop README); returns the failing fields in order.
static List<string> Validate(FormValues v)
{
    var errors = new List<string>();
    int codePoints = v.Name.EnumerateRunes().Count();
    if (codePoints is < 1 or > 100) errors.Add("name");
    int at = v.Email.IndexOf('@');
    string domain = at < 0 ? "" : v.Email[(at + 1)..];
    bool emailOk = at > 0 && v.Email.LastIndexOf('@') == at && domain.Length >= 3 && domain.AsSpan(1, domain.Length - 2).Contains('.');
    if (!emailOk) errors.Add("email");
    if (v.CreditLimit.Length is < 1 or > 7 || Digits(v.CreditLimit) is not (>= 0 and <= 1_000_000)) errors.Add("credit_limit");
    return errors;
}

/// <summary>The six editable values as text, as shown in (or submitted from) the edit form.</summary>
record FormValues(string Name, string Email, string Phone, string CreditLimit, bool Active, string Notes)
{
    public static FormValues Of(Customer c) =>
        new(c.Name, c.Email, c.Phone, c.CreditLimit.ToString(CultureInfo.InvariantCulture), c.Active, c.Notes);
}

record Customer(int Id, string Name, string Email, string Phone, int CreditLimit, bool Active, string Notes);
record CustomersFile(List<Customer> Customers);

[JsonSourceGenerationOptions(PropertyNamingPolicy = JsonKnownNamingPolicy.SnakeCaseLower)]
[JsonSerializable(typeof(CustomersFile))]
partial class Json : JsonSerializerContext;
