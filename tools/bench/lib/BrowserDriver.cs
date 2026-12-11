// BrowserDriver.cs - scripted browser sessions against the biz-web task's server-rendered web app
// (server driver, see AppDriver.cs).
//
// Wire and HTML contract: tasks/biz-web/README.md ("Routes", "HTML contract", "Driver"; contract
// version 1). In short:
//   GET / , /?page=N                list page: <table data-page="P" data-pages="Q" data-total="T">,
//                                   one <tr data-id="ID"> per customer (50 per page, id order) with
//                                   <td data-field="name|email|credit_limit|active">TEXT</td>
//   GET /customers/ID/edit[?saved=1] edit form with exact <input ...>/<textarea> markers;
//                                   <p data-saved="1">Saved</p> only with ?saved=1
//   POST /customers/ID              urlencoded; valid: 303, Location /customers/ID/edit?saved=1;
//                                   invalid: 422, the form with the submitted values and
//                                   <ul data-errors="K"><li data-error="F">MESSAGE</li>...</ul>
//   bad page, unknown id, else      404 text/plain "Not Found";  GET /shutdown: "bye", exit 0
// Escaped text is read from a marker to the next "<" (cells, textarea) or the next '"'
// (attribute values); it must not contain < > " and every & must start one of the references
// &amp; &lt; &gt; &quot; &apos; &#NN; &#xHH; - those are decoded and the result compared.
//
// Load: driver_args "clients" concurrent clients run "sessions" sessions in total. Client c owns
// the customers whose index % clients == c; it runs its sessions on its first customers (wrapping
// around if it has more sessions than customers). Session: list page -> edit form -> valid POST
// -> GET the Location -> invalid POST (422). A list row is checked in full when its value is known
// to this client (its own customers, and customers no client edits); other rows by id only. After
// the load every list page is re-read and compared with the merged final state.
//
// Metrics: ready_ms, requests, req_per_s, lat_p50/p90/p99/max_ms, load_ms, bytes_sent,
// bytes_received (harness side), sessions.
using System.Diagnostics;
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace Bench;

sealed partial class BrowserDriver : IAppDriver
{
    public string Id => "browser";
    const int PageSize = 50;

    static readonly (string Field, string Message)[] ErrorMessages =
    [
        ("name", "Name must be 1 to 100 characters."),
        ("email", "Email must look like name@example.com."),
        ("credit_limit", "Credit limit must be a whole number from 0 to 1000000."),
    ];

    /// <summary>What a form submits (and an edit page shows): the raw texts and the box.</summary>
    sealed record FormValues(string Name, string Email, string Phone, string Limit, bool Active, string Notes)
    {
        public static FormValues Of(CustomerRec c) => new(c.Name, c.Email, c.Phone, c.CreditLimit.ToString(CultureInfo.InvariantCulture), c.Active, c.Notes);
    }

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
        try { error = Run(ctx, metrics); }
        catch (Exception e) { error = $"browser driver: {e.GetType().Name}: {e.Message}"; }
        finally
        {
            var end = ServerKit.End(ctx.Proc, () => ServerKit.HttpShutdown(ctx.Port));
            error ??= end;
        }
        return new DriverResult(error, metrics);
    }

    static string? Run(DriverContext ctx, Dictionary<string, double> metrics)
    {
        int port = ctx.Port;
        var path = DriverUtil.DataPath(ctx.SizeDef, "customers", "customers-{size}.json", ctx.Size);
        var customers = DriverUtil.LoadCustomers(path);
        int n = customers.Count;
        if (n == 0) return $"no customers in {Paths.Rel(path)}";
        int clients = Math.Clamp(DriverUtil.Arg(ctx.SizeDef, "clients", 4), 1, n);
        int sessions = Math.Max(1, DriverUtil.Arg(ctx.SizeDef, "sessions", 40));
        int pages = (n + PageSize - 1) / PageSize;

        // Who edits which customer: -1 = nobody, so its file values stay valid all the time.
        var owner = Enumerable.Repeat(-1, n).ToArray();
        var plan = new List<int>[clients];
        for (int c = 0; c < clients; c++)
        {
            var mine = Enumerable.Range(0, n).Where(i => i % clients == c).ToList();
            int count = sessions / clients + (c < sessions % clients ? 1 : 0);
            plan[c] = Enumerable.Range(0, count).Select(j => mine[j % mine.Count]).ToList();
            foreach (var i in plan[c]) owner[i] = c;
        }

        // ---- smoke checks before the load (not timed) ------------------------------------
        CustomerRec? FileValue(int i) => owner[i] == -1 ? customers[i] : null;
        var first = DriverUtil.FirstRequest(() => DriverHttp.Get(port, "/"));
        if (CheckList(first, "GET /", 1, pages, customers, FileValue) is string e1) return e1;
        if (CheckDoubleSlash(DriverHttp.Get(port, "//")) is string eSlash) return $"GET //: {eSlash}";
        foreach (var bad in new[] { "/?page=", "/?page=0", $"/?page={pages + 1}", "/?page=abc", $"/customers/{n + 1}/edit", "/customers/abc/edit", "/no-such-page" })
            if (CheckNotFound(DriverHttp.Get(port, bad)) is string e2) return $"GET {bad}: {e2}";
        // A repeated key: the last value wins (neither the first one nor "0,1").
        if (CheckList(DriverHttp.Get(port, "/?page=0&page=1"), "GET /?page=0&page=1", 1, pages, customers, FileValue) is string e4) return e4;

        // ---- sessions ----------------------------------------------------------------------
        var latencies = new List<double>();
        long sent = 0, recv = 0;
        string? failure = null;
        var finalState = new CustomerRec?[n];
        var sw = Stopwatch.StartNew();
        var threads = Enumerable.Range(0, clients).Select(c => new Thread(() =>
        {
            var state = new Dictionary<int, CustomerRec>();      // this client's customers as last saved
            var lat = new List<double>();
            CustomerRec? Known(int i) => owner[i] == -1 ? customers[i] : owner[i] == c ? (state.TryGetValue(i, out var s) ? s : customers[i]) : null;
            DriverResponse Req(Func<DriverResponse> f)
            {
                var r = f();
                lat.Add(r.Ms);
                Interlocked.Add(ref sent, r.BytesSent);
                Interlocked.Add(ref recv, r.BytesReceived);
                return r;
            }
            for (int j = 0; j < plan[c].Count && Volatile.Read(ref failure) == null; j++)
            {
                int idx = plan[c][j];
                var err = Session(port, c, j, idx, Known(idx)!, pages, customers, Known, Req, out var saved);
                if (err != null) { Interlocked.CompareExchange(ref failure, $"client {c} session {j} (customer {customers[idx].Id}): {err}", null); break; }
                state[idx] = saved;
            }
            lock (latencies)
            {
                latencies.AddRange(lat);
                foreach (var (i, s) in state) finalState[i] = s;
            }
        }) { IsBackground = true }).ToList();
        threads.ForEach(t => t.Start());
        threads.ForEach(t => t.Join());
        sw.Stop();
        if (failure != null) return failure;

        DriverUtil.AddLoadMetrics(metrics, latencies, sw.Elapsed.TotalMilliseconds);
        metrics["bytes_sent"] = sent;
        metrics["bytes_received"] = recv;
        metrics["sessions"] = sessions;

        // ---- every list page against the final state (not timed) ---------------------------
        for (int p = 1; p <= pages; p++)
            if (CheckList(DriverHttp.Get(port, $"/?page={p}"), $"after the load, GET /?page={p}", p, pages, customers, i => finalState[i] ?? customers[i]) is string e3)
                return e3;
        return null;
    }

    /// <summary>One scripted session; <paramref name="saved"/> is the customer after the valid edit.</summary>
    static string? Session(int port, int c, int j, int idx, CustomerRec cur, int pages, List<CustomerRec> all,
        Func<int, CustomerRec?> known, Func<Func<DriverResponse>, DriverResponse> req, out CustomerRec saved)
    {
        saved = cur;
        string id = cur.Id, editPath = $"/customers/{id}/edit";

        // 1. the list page that holds the customer
        int page = idx / PageSize + 1;
        string listPath = page == 1 && j % 2 == 0 ? "/" : $"/?page={page}";
        if (CheckList(req(() => DriverHttp.Get(port, listPath)), $"GET {listPath}", page, pages, all, known) is string e1) return e1;

        // 2. the edit form
        var form = req(() => DriverHttp.Get(port, editPath));
        if ((CheckHtml(form, 200) ?? CheckForm(form.Body, id, FormValues.Of(cur), saved: false, errors: [])) is string e2) return $"GET {editPath}: {e2}";

        // 3. a valid edit
        var edit = ValidEdit(c, j, cur);
        var post = req(() => PostForm(port, id, edit));
        if (post.Error != null) return $"POST /customers/{id} (valid): {post.Error}";
        if (post.Status != 303) return $"POST /customers/{id} (valid): status {post.Status}, expected 303{Snippet(post)}";
        if (post.Header("Location") != editPath + "?saved=1") return $"POST /customers/{id} (valid): Location \"{post.Header("Location")}\", expected \"{editPath}?saved=1\"";
        var next = cur.Clone();
        (next.Name, next.Email, next.Phone, next.CreditLimit, next.Active, next.Notes) =
            (edit.Name, edit.Email, edit.Phone, long.Parse(edit.Limit, CultureInfo.InvariantCulture), edit.Active, edit.Notes);

        // 4. follow the redirect
        var shown = req(() => DriverHttp.Get(port, editPath + "?saved=1"));
        if ((CheckHtml(shown, 200) ?? CheckForm(shown.Body, id, FormValues.Of(next), saved: true, errors: [])) is string e4) return $"GET {editPath}?saved=1: {e4}";
        saved = next;

        // 5. an invalid edit: 422, the errors, the submitted values; nothing stored (the next
        //    session on this customer, and the final list check, would see a change)
        var (bad, errors) = InvalidEdit(j, FormValues.Of(next));
        var badPost = req(() => PostForm(port, id, bad));
        if ((CheckHtml(badPost, 422) ?? CheckForm(badPost.Body, id, bad, saved: false, errors)) is string e5)
            return $"POST /customers/{id} (invalid {string.Join("+", errors)}): {e5}";
        return null;
    }

    /// <summary>A valid edit with hostile text: non-ASCII, emoji, &, +, %, =, quotes, <, \n, \t.</summary>
    static FormValues ValidEdit(int c, int j, CustomerRec cur)
    {
        string name = (j % 4) switch
        {
            0 => cur.Name,
            1 => $"Zoë O'Neil-{c}.{j} <b>&amp; Co</b> \"Q\" 😀",
            2 => string.Concat(Enumerable.Repeat("😀", 100)),            // 100 code points, 200 UTF-16 units
            _ => $"José 李 さくら {c}/{j} + 50% = ½",
        };
        string limit = (j % 5) switch { 0 => "0", 1 => "1000000", 2 => "007", 3 => "42", _ => (c * 1000 + j).ToString(CultureInfo.InvariantCulture) };
        return new FormValues(
            name,
            $"user.{c}.{j}+tag%=x@mail-{c}.example.co.uk",
            $"+1 (555) {c:000}-{j:0000} ext. 7 & <x>",
            limit,
            (c + j) % 2 == 0,
            $"Session {c}/{j}: café ☕ <script>alert(\"x\")</script> & 100% + a=b\nLine 2\twith tab 😀 \\ back");
    }

    /// <summary>An invalid edit and its error fields (in contract order).</summary>
    static (FormValues Values, string[] Errors) InvalidEdit(int j, FormValues v) => (j % 8) switch
    {
        0 => (v with { Email = "no-at-sign.example.com" }, ["email"]),
        1 => (v with { Email = "a@b@example.com", Limit = "1000001" }, ["email", "credit_limit"]),
        2 => (v with { Name = "" }, ["name"]),
        3 => (v with { Name = string.Concat(Enumerable.Repeat("😀", 101)), Limit = "12.5" }, ["name", "credit_limit"]),
        4 => (v with { Email = "user@localhost", Limit = "-1" }, ["email", "credit_limit"]),
        5 => (v with { Email = "@example.com", Limit = "12345678" }, ["email", "credit_limit"]),
        6 => (v with { Name = new string('x', 101), Email = "u@.example", Limit = " 5" }, ["name", "email", "credit_limit"]),
        _ => (v with { Email = "u@example.", Limit = "" }, ["email", "credit_limit"]),
    };

    static DriverResponse PostForm(int port, string id, FormValues v)
    {
        var sb = new StringBuilder();
        void Add(string k, string val)
        {
            if (sb.Length > 0) sb.Append('&');
            sb.Append(k).Append('=').Append(Uri.EscapeDataString(val).Replace("%20", "+"));
        }
        Add("name", v.Name); Add("email", v.Email); Add("phone", v.Phone); Add("credit_limit", v.Limit);
        if (v.Active) Add("active", "1");
        Add("notes", v.Notes);
        return DriverHttp.Send(port, "POST", $"/customers/{id}", Encoding.UTF8.GetBytes(sb.ToString()), "application/x-www-form-urlencoded");
    }

    // =========================================================================================
    // Page checks
    // =========================================================================================

    /// <summary>Status and Content-Type (text/html; charset=utf-8) of an HTML page.</summary>
    static string? CheckHtml(DriverResponse r, int status)
    {
        if (r.Error != null) return r.Error;
        if (r.Status != status) return $"status {r.Status}, expected {status}{Snippet(r)}";
        var ct = r.Header("Content-Type").Replace(" ", "").ToLowerInvariant();
        if (!ct.StartsWith("text/html") || !ct.Contains("charset=utf-8")) return $"Content-Type \"{r.Header("Content-Type")}\", expected text/html; charset=utf-8";
        return null;
    }

    /// <summary>"//" must not be served as "/". A 404 is the contract; a 400 from a server that
    /// rejects the target before any app code runs (the JDK's HttpServer does) also passes.</summary>
    internal static string? CheckDoubleSlash(DriverResponse r) =>
        r.Error == null && r.Status == 400 ? null : CheckNotFound(r);

    static string? CheckNotFound(DriverResponse r)
    {
        if (r.Error != null) return r.Error;
        if (r.Status != 404) return $"status {r.Status}, expected 404{Snippet(r)}";
        return r.Body.Trim() == "Not Found" ? null : $"body \"{DriverHttp.Trunc(r.Body)}\", expected \"Not Found\"";
    }

    /// <summary>A list page: the table marker, exactly the page's ids in order, and all four
    /// cells of every row whose value <paramref name="known"/> returns.</summary>
    static string? CheckList(DriverResponse r, string what, int page, int pages, List<CustomerRec> all, Func<int, CustomerRec?> known)
    {
        if (CheckHtml(r, 200) is string e) return $"{what}: {e}";
        var html = r.Body;
        var table = $"<table data-page=\"{page}\" data-pages=\"{pages}\" data-total=\"{all.Count}\">";
        if (!html.Contains(table, StringComparison.Ordinal)) return $"{what}: no {table}";

        int from = (page - 1) * PageSize, count = Math.Min(PageSize, all.Count - from);
        var rows = RowRx().Matches(html);
        if (rows.Count != CountOf(html, "data-id=")) return $"{what}: a data-id attribute outside <tr data-id=\"...\">";
        if (rows.Count != count) return $"{what}: {rows.Count} rows, expected {count}";
        for (int k = 0; k < count; k++)
        {
            var exp = all[from + k];
            var m = rows[k];
            if (m.Groups[1].Value != exp.Id) return $"{what}: row {k + 1} is data-id=\"{m.Groups[1].Value}\", expected \"{exp.Id}\"";
            if (known(from + k) is not CustomerRec c) continue;
            int end = html.IndexOf("</tr>", m.Index, StringComparison.Ordinal);
            if (end < 0) return $"{what}: row data-id=\"{exp.Id}\" has no </tr>";
            var row = html[m.Index..end];
            foreach (var (field, want) in new[] { ("name", c.Name), ("email", c.Email), ("credit_limit", c.CreditLimit.ToString(CultureInfo.InvariantCulture)), ("active", c.Active ? "yes" : "no") })
                if (Marked(row, $"<td data-field=\"{field}\">", '<', "</td>", want) is string bad) return $"{what}: customer {exp.Id} {field}: {bad}";
        }
        return null;
    }

    /// <summary>An edit page shows <paramref name="v"/>, the saved notice exactly when
    /// <paramref name="saved"/>, and exactly the error list <paramref name="errors"/>.</summary>
    static string? CheckForm(string html, string id, FormValues v, bool saved, string[] errors)
    {
        var form = $"<form method=\"post\" action=\"/customers/{id}\">";
        if (!html.Contains(form, StringComparison.Ordinal)) return $"no {form}";
        foreach (var (field, want) in new[] { ("name", v.Name), ("email", v.Email), ("phone", v.Phone), ("credit_limit", v.Limit) })
            if (Marked(html, $"<input type=\"text\" name=\"{field}\" value=\"", '"', "\">", want) is string bad) return $"input {field}: {bad}";
        const string on = "<input type=\"checkbox\" name=\"active\" value=\"1\" checked>", off = "<input type=\"checkbox\" name=\"active\" value=\"1\">";
        bool hasOn = html.Contains(on, StringComparison.Ordinal), hasOff = html.Contains(off, StringComparison.Ordinal);
        if (hasOn == hasOff) return hasOn ? "both checkbox forms present" : $"no {off} (or with checked)";
        if (hasOn != v.Active) return $"checkbox is {(hasOn ? "checked" : "not checked")}, expected {(v.Active ? "checked" : "not checked")}";
        if (Marked(html, "<textarea name=\"notes\">", '<', "</textarea>", v.Notes) is string bn) return $"textarea notes: {bn}";

        bool hasSaved = html.Contains("data-saved", StringComparison.Ordinal);
        if (saved && !html.Contains("<p data-saved=\"1\">Saved</p>", StringComparison.Ordinal)) return "no <p data-saved=\"1\">Saved</p>";
        if (!saved && hasSaved) return "data-saved present";

        if (errors.Length == 0) return html.Contains("data-errors", StringComparison.Ordinal) ? "data-errors present" : null;
        var ul = $"<ul data-errors=\"{errors.Length}\">";
        int at = html.IndexOf(ul, StringComparison.Ordinal);
        if (at < 0) return $"no {ul} (errors expected: {string.Join(",", errors)})";
        var items = ErrorRx().Matches(html, at).Select(m => (m.Groups[1].Value, m.Groups[2].Value)).ToList();
        var wantErrors = ErrorMessages.Where(em => errors.Contains(em.Field)).ToList();
        if (!items.SequenceEqual(wantErrors))
            return $"error list [{string.Join("; ", items.Select(x => $"{x.Item1}: {x.Item2}"))}], expected [{string.Join("; ", wantErrors.Select(x => $"{x.Field}: {x.Message}"))}]";
        return null;
    }

    /// <summary>The escaped text after <paramref name="marker"/> up to <paramref name="stop"/>,
    /// which must be followed by <paramref name="close"/>, decodes to <paramref name="want"/>.</summary>
    static string? Marked(string html, string marker, char stop, string close, string want)
    {
        int at = html.IndexOf(marker, StringComparison.Ordinal);
        if (at < 0) return $"no {marker}";
        int start = at + marker.Length;
        int end = html.IndexOf(stop, start);
        if (end < 0 || string.CompareOrdinal(html, end, close, 0, close.Length) != 0) return $"{marker}... is not closed by {close}";
        var raw = html[start..end];
        if (raw.IndexOfAny(['<', '>', '"']) is int bad && bad >= 0) return $"unescaped '{raw[bad]}' in \"{DriverHttp.Trunc(raw)}\"";
        var text = Decode(raw, out var err);
        if (err != null) return $"{err} in \"{DriverHttp.Trunc(raw)}\"";
        return text == want ? null : $"shows \"{DriverHttp.Trunc(text, 120)}\", expected \"{DriverHttp.Trunc(want, 120)}\"";
    }

    /// <summary>Decodes &amp;amp; &amp;lt; &amp;gt; &amp;quot; &amp;apos; and numeric references; any
    /// other "&amp;" is an error.</summary>
    internal static string Decode(string raw, out string? error)
    {
        error = null;
        if (!raw.Contains('&')) return raw;
        var sb = new StringBuilder(raw.Length);
        for (int i = 0; i < raw.Length; i++)
        {
            if (raw[i] != '&') { sb.Append(raw[i]); continue; }
            int semi = raw.IndexOf(';', i);
            var entity = semi < 0 ? "" : raw[(i + 1)..semi];
            string? s = entity switch { "amp" => "&", "lt" => "<", "gt" => ">", "quot" => "\"", "apos" => "'", _ => null };
            if (s == null && entity.Length > 1 && entity[0] == '#')
            {
                bool hex = entity[1] is 'x' or 'X';
                var digits = hex ? entity[2..] : entity[1..];
                bool ok = digits.Length > 0 && digits.All(ch => hex ? Uri.IsHexDigit(ch) : char.IsAsciiDigit(ch));
                if (ok && int.TryParse(digits, hex ? NumberStyles.HexNumber : NumberStyles.None, CultureInfo.InvariantCulture, out int cp)
                    && cp is > 0 and <= 0x10FFFF and not (>= 0xD800 and <= 0xDFFF))
                    s = char.ConvertFromUtf32(cp);
            }
            if (s == null) { error = $"unescaped \"&\" (not &amp; &lt; &gt; &quot; &apos; &#NN; or &#xHH;) at \"{DriverHttp.Trunc(raw[i..], 12)}\""; return raw; }
            sb.Append(s);
            i = semi;
        }
        return sb.ToString();
    }

    static int CountOf(string s, string what)
    {
        int count = 0;
        for (int i = s.IndexOf(what, StringComparison.Ordinal); i >= 0; i = s.IndexOf(what, i + what.Length, StringComparison.Ordinal)) count++;
        return count;
    }

    static string Snippet(DriverResponse r) =>
        r.Body.Length == 0 ? "" : $" (body: \"{DriverHttp.Trunc(r.Body.Replace('\n', ' '), 120)}\")";

    [GeneratedRegex("<tr data-id=\"([^\"]*)\">")]
    private static partial Regex RowRx();
    [GeneratedRegex("<li data-error=\"([^\"]*)\">([^<]*)</li>")]
    private static partial Regex ErrorRx();
}
