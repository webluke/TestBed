// DriverHttp.cs - shared plumbing for the app drivers (records, browser, orders, chat):
//
//   DriverHttp      raw-socket HTTP/1.1 client: any method, request body, Content-Length,
//                   chunked or close-delimited responses; counts bytes on the wire
//   MiniHttpServer  small thread-per-connection HTTP/1.1 server (records server, self-test fakes)
//   DriverJson      canonical JSON text (same bytes as Python json.dumps(ensure_ascii=False,
//                   separators=(",", ":")), optionally with sorted keys)
//   DriverUtil      first-request retry, percentiles, customers data, driver_args access
//                   (readiness and shutdown are ServerKit's, in AppDriver.cs)
//
// Raw sockets (as in HttpLoad.cs) so no HTTP library behaviour (pooling, retries, keep-alive
// heuristics) skews what is measured, and every byte is counted.
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Bench;

// =============================================================================================
// Client
// =============================================================================================

sealed class DriverResponse
{
    public int Status;
    public Dictionary<string, string> Headers = new(StringComparer.OrdinalIgnoreCase);
    public byte[] BodyBytes = Array.Empty<byte>();
    public string Body = "";
    public long BytesSent, BytesReceived;
    public double Ms;
    public string? Error;

    public string Header(string name) => Headers.TryGetValue(name, out var v) ? v : "";
    public override string ToString() => Error ?? $"status {Status}";
}

static class DriverHttp
{
    /// <summary>Sends one request on a fresh connection (<c>Connection: close</c>) and reads the
    /// whole response. Never throws: socket and protocol problems end up in <c>Error</c>.</summary>
    public static DriverResponse Send(int port, string method, string target, byte[]? body = null,
        string? contentType = null, int timeoutMs = 15000)
    {
        var r = new DriverResponse();
        long t0 = Stopwatch.GetTimestamp();
        try
        {
            using var s = Open(port, timeoutMs);
            var head = new StringBuilder();
            head.Append(method).Append(' ').Append(target).Append(" HTTP/1.1\r\n");
            head.Append("Host: 127.0.0.1:").Append(port).Append("\r\n");
            head.Append("Connection: close\r\n");
            if (body != null)
            {
                if (contentType != null) head.Append("Content-Type: ").Append(contentType).Append("\r\n");
                head.Append("Content-Length: ").Append(body.Length).Append("\r\n");
            }
            head.Append("\r\n");
            var headBytes = Encoding.ASCII.GetBytes(head.ToString());
            var req = body == null ? headBytes : [.. headBytes, .. body];
            SendAll(s, req);
            r.BytesSent = req.Length;
            ReadResponse(s, r);
        }
        catch (Exception e) { r.Error ??= e.Message; }
        r.Ms = Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
        return r;
    }

    public static DriverResponse Get(int port, string target, int timeoutMs = 15000) => Send(port, "GET", target, null, null, timeoutMs);

    public static DriverResponse SendJson(int port, string method, string target, string json) =>
        Send(port, method, target, Encoding.UTF8.GetBytes(json), "application/json");

    /// <summary>Connects with zero linger: closing sends a reset instead of a FIN, so the client
    /// side never parks thousands of sockets in TIME_WAIT (see HttpLoad.Get).</summary>
    public static Socket Open(int port, int timeoutMs)
    {
        for (int attempt = 0; ; attempt++)
        {
            var s = new Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp)
            { NoDelay = true, ReceiveTimeout = timeoutMs, SendTimeout = timeoutMs, LingerState = new LingerOption(true, 0) };
            try { s.Connect(IPAddress.Loopback, port); return s; }
            catch (SocketException se) when (attempt < 20 && se.SocketErrorCode is SocketError.AddressAlreadyInUse or SocketError.NoBufferSpaceAvailable)
            {
                s.Dispose();
                Thread.Sleep(50);   // ephemeral ports exhausted by other activity: give the OS a moment
            }
            catch { s.Dispose(); throw; }
        }
    }

    static void SendAll(Socket s, byte[] data)
    {
        int off = 0;
        while (off < data.Length) off += s.Send(data, off, data.Length - off, SocketFlags.None);
    }

    /// <summary>Reads status line, headers and a body framed by Content-Length, chunked
    /// transfer-coding, or end of stream (in that order of preference, as RFC 9112 says).</summary>
    static void ReadResponse(Socket s, DriverResponse r)
    {
        var buf = new List<byte>(16384);
        var chunk = new byte[16384];
        bool eof = false;
        int Fill()
        {
            if (eof) return 0;
            int n = s.Receive(chunk);
            if (n == 0) { eof = true; return 0; }
            for (int i = 0; i < n; i++) buf.Add(chunk[i]);
            r.BytesReceived += n;
            return n;
        }

        // ---- head (skipping any interim 1xx responses) ----
        int headEnd;
        while (true)
        {
            while ((headEnd = IndexOf(buf, "\r\n\r\n"u8, 0)) < 0)
                if (Fill() == 0) { r.Error = buf.Count == 0 ? "connection closed without a response" : "incomplete HTTP response head"; return; }
            var lines = Encoding.Latin1.GetString(buf.GetRange(0, headEnd).ToArray()).Split("\r\n");
            var parts = lines[0].Split(' ', 3);
            if (parts.Length < 2 || !parts[0].StartsWith("HTTP/") || !int.TryParse(parts[1], out r.Status))
            { r.Error = $"bad status line \"{Trunc(lines[0])}\""; return; }
            r.Headers.Clear();
            foreach (var line in lines.Skip(1))
            {
                int c = line.IndexOf(':');
                if (c <= 0) continue;
                var k = line[..c].Trim();
                var v = Encoding.UTF8.GetString(Encoding.Latin1.GetBytes(line[(c + 1)..].Trim()));
                r.Headers[k] = r.Headers.TryGetValue(k, out var prev) ? prev + ", " + v : v;
            }
            buf.RemoveRange(0, headEnd + 4);
            if (r.Status is >= 100 and < 200) continue;
            break;
        }

        // ---- body ----
        if (r.Header("Transfer-Encoding").Contains("chunked", StringComparison.OrdinalIgnoreCase))
        {
            var body = new List<byte>();
            while (true)
            {
                int le;
                while ((le = IndexOf(buf, "\r\n"u8, 0)) < 0) if (Fill() == 0) { r.Error = "truncated chunked body"; return; }
                var sizeText = Encoding.ASCII.GetString(buf.GetRange(0, le).ToArray()).Split(';')[0].Trim();
                if (!int.TryParse(sizeText, System.Globalization.NumberStyles.HexNumber, null, out int size) || size < 0)
                { r.Error = $"bad chunk size \"{Trunc(sizeText)}\""; return; }
                buf.RemoveRange(0, le + 2);
                if (size == 0)
                {
                    // trailers, ending with an empty line (a missing one at end of stream is tolerated)
                    while (true)
                    {
                        int t = IndexOf(buf, "\r\n"u8, 0);
                        if (t == 0) break;
                        if (t > 0) { buf.RemoveRange(0, t + 2); continue; }
                        if (Fill() == 0) break;
                    }
                    break;
                }
                while (buf.Count < size + 2) if (Fill() == 0) { r.Error = "truncated chunked body"; return; }
                body.AddRange(buf.GetRange(0, size));
                buf.RemoveRange(0, size + 2);
            }
            r.BodyBytes = body.ToArray();
        }
        else if (r.Headers.TryGetValue("Content-Length", out var clText))
        {
            if (!int.TryParse(clText.Split(',')[0].Trim(), out int cl) || cl < 0) { r.Error = $"bad Content-Length \"{clText}\""; return; }
            while (buf.Count < cl) if (Fill() == 0) { r.Error = $"Content-Length {cl} but body has {buf.Count} bytes"; return; }
            if (buf.Count > cl) { r.Error = $"Content-Length {cl} but body has more bytes"; return; }
            r.BodyBytes = buf.ToArray();
        }
        else if (r.Status is 204 or 304) r.BodyBytes = Array.Empty<byte>();
        else
        {
            while (Fill() > 0) { }   // close-delimited body (HTTP/1.0 style)
            r.BodyBytes = buf.ToArray();
        }
        r.Body = Encoding.UTF8.GetString(r.BodyBytes);
    }

    public static int IndexOf(List<byte> buf, ReadOnlySpan<byte> pattern, int from)
    {
        for (int i = from; i <= buf.Count - pattern.Length; i++)
        {
            int j = 0;
            while (j < pattern.Length && buf[i + j] == pattern[j]) j++;
            if (j == pattern.Length) return i;
        }
        return -1;
    }

    public static string Trunc(string s, int n = 80) => s.Length > n ? s[..n] + "..." : s;
}

// =============================================================================================
// Server
// =============================================================================================

sealed class MiniRequest
{
    public string Method = "", Target = "", Path = "", Query = "", Version = "HTTP/1.1";
    public Dictionary<string, string> Headers = new(StringComparer.OrdinalIgnoreCase);
    public byte[] Body = Array.Empty<byte>();
    public string BodyText => Encoding.UTF8.GetString(Body);

    /// <summary>Decoded query parameter (last one wins), or null.</summary>
    public string? QueryParam(string name)
    {
        string? found = null;
        foreach (var kv in Query.Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            int eq = kv.IndexOf('=');
            var k = Uri.UnescapeDataString((eq < 0 ? kv : kv[..eq]).Replace('+', ' '));
            if (k == name) found = eq < 0 ? "" : Uri.UnescapeDataString(kv[(eq + 1)..].Replace('+', ' '));
        }
        return found;
    }
}

sealed class MiniResponse
{
    public int Status = 200;
    public string ContentType = "text/plain; charset=utf-8";
    public byte[] Body = Array.Empty<byte>();
    public List<(string, string)> Headers = new();
    /// <summary>Close the connection after this response even if the client wants keep-alive.</summary>
    public bool Close { get; init; }
    /// <summary>Called after the response has been written (and the connection closed, if it is).</summary>
    public Action? After { get; init; }

    public static MiniResponse Text(int status, string text, string type = "text/plain; charset=utf-8") =>
        new() { Status = status, ContentType = type, Body = Encoding.UTF8.GetBytes(text) };
    public static MiniResponse Json(int status, string json) => Text(status, json, "application/json; charset=utf-8");
}

/// <summary>A small HTTP/1.1 server on raw sockets, one thread per connection, keep-alive
/// honoured (HTTP/1.1 default on, HTTP/1.0 default off). Request bodies may be framed by
/// Content-Length or chunked; <c>Expect: 100-continue</c> is answered. Good enough for one GUI
/// client or a test fake; it is not on any measured path except the records server's, where the
/// program under test is the client.</summary>
sealed class MiniHttpServer : IDisposable
{
    readonly TcpListener listener;
    readonly Func<MiniRequest, MiniResponse> handler;
    readonly Thread acceptThread;
    readonly List<Socket> open = new();
    volatile bool stopping;
    long requests, bytesIn, bytesOut;

    public int Port { get; }
    public long Requests => Interlocked.Read(ref requests);
    /// <summary>Bytes received from clients (requests).</summary>
    public long BytesIn => Interlocked.Read(ref bytesIn);
    /// <summary>Bytes sent to clients (responses).</summary>
    public long BytesOut => Interlocked.Read(ref bytesOut);
    /// <summary>First protocol problem seen on any connection (bad request line etc.), or null.</summary>
    public string? ProtocolError { get; private set; }

    public MiniHttpServer(int port, Func<MiniRequest, MiniResponse> handler)
    {
        this.handler = handler;
        listener = new TcpListener(IPAddress.Loopback, port);
        listener.Server.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
        listener.Start(512);
        Port = ((IPEndPoint)listener.LocalEndpoint).Port;
        acceptThread = new Thread(AcceptLoop) { IsBackground = true, Name = $"mini-http-{Port}" };
        acceptThread.Start();
    }

    void AcceptLoop()
    {
        while (!stopping)
        {
            Socket c;
            try { c = listener.AcceptSocket(); }
            catch { break; }
            c.NoDelay = true;
            lock (open) open.Add(c);
            new Thread(() => Serve(c)) { IsBackground = true }.Start();
        }
    }

    void Serve(Socket c)
    {
        var buf = new List<byte>(8192);
        var chunk = new byte[16384];
        bool Fill()
        {
            int n;
            try { n = c.Receive(chunk); } catch { return false; }
            if (n <= 0) return false;
            Interlocked.Add(ref bytesIn, n);
            for (int i = 0; i < n; i++) buf.Add(chunk[i]);
            return true;
        }
        try
        {
            while (!stopping)
            {
                int headEnd;
                while ((headEnd = DriverHttp.IndexOf(buf, "\r\n\r\n"u8, 0)) < 0)
                {
                    if (!Fill()) return;
                    if (buf.Count > 1 << 20) { Fail("request head larger than 1 MiB"); return; }
                }
                var lines = Encoding.Latin1.GetString(buf.GetRange(0, headEnd).ToArray()).Split("\r\n");
                buf.RemoveRange(0, headEnd + 4);
                var parts = lines[0].Split(' ');
                if (parts.Length != 3 || !parts[2].StartsWith("HTTP/1."))
                {
                    Fail($"bad request line \"{DriverHttp.Trunc(lines[0])}\"");
                    Write(c, MiniResponse.Text(400, "Bad Request"), close: true);
                    return;
                }
                var req = new MiniRequest { Method = parts[0], Target = parts[1], Version = parts[2] };
                int q = req.Target.IndexOf('?');
                req.Path = q < 0 ? req.Target : req.Target[..q];
                req.Query = q < 0 ? "" : req.Target[(q + 1)..];
                foreach (var line in lines.Skip(1))
                {
                    int col = line.IndexOf(':');
                    if (col <= 0) continue;
                    var k = line[..col].Trim();
                    var v = Encoding.UTF8.GetString(Encoding.Latin1.GetBytes(line[(col + 1)..].Trim()));
                    req.Headers[k] = req.Headers.TryGetValue(k, out var prev) ? prev + ", " + v : v;
                }
                if (req.Headers.TryGetValue("Expect", out var ex) && ex.Equals("100-continue", StringComparison.OrdinalIgnoreCase))
                {
                    var cont = "HTTP/1.1 100 Continue\r\n\r\n"u8.ToArray();
                    c.Send(cont);
                    Interlocked.Add(ref bytesOut, cont.Length);
                }

                // body
                if (req.Headers.TryGetValue("Transfer-Encoding", out var te) && te.Contains("chunked", StringComparison.OrdinalIgnoreCase))
                {
                    var body = new List<byte>();
                    while (true)
                    {
                        int le;
                        while ((le = DriverHttp.IndexOf(buf, "\r\n"u8, 0)) < 0) if (!Fill()) return;
                        var sizeText = Encoding.ASCII.GetString(buf.GetRange(0, le).ToArray()).Split(';')[0].Trim();
                        if (!int.TryParse(sizeText, System.Globalization.NumberStyles.HexNumber, null, out int size)) { Fail("bad chunk size in request"); return; }
                        buf.RemoveRange(0, le + 2);
                        if (size == 0)
                        {
                            while (true)
                            {
                                int t;
                                while ((t = DriverHttp.IndexOf(buf, "\r\n"u8, 0)) < 0) if (!Fill()) return;
                                buf.RemoveRange(0, t + 2);
                                if (t == 0) break;
                            }
                            break;
                        }
                        while (buf.Count < size + 2) if (!Fill()) return;
                        body.AddRange(buf.GetRange(0, size));
                        buf.RemoveRange(0, size + 2);
                    }
                    req.Body = body.ToArray();
                }
                else if (req.Headers.TryGetValue("Content-Length", out var clText))
                {
                    if (!int.TryParse(clText, out int cl) || cl < 0) { Fail($"bad Content-Length \"{clText}\""); return; }
                    while (buf.Count < cl) if (!Fill()) return;
                    req.Body = buf.GetRange(0, cl).ToArray();
                    buf.RemoveRange(0, cl);
                }

                Interlocked.Increment(ref requests);
                MiniResponse resp;
                try { resp = handler(req); }
                catch (Exception e) { resp = MiniResponse.Text(500, "harness handler error: " + e.Message); }

                var conn = req.Headers.TryGetValue("Connection", out var cv) ? cv.ToLowerInvariant() : "";
                bool keepAlive = req.Version == "HTTP/1.1" ? !conn.Contains("close") : conn.Contains("keep-alive");
                bool close = resp.Close || !keepAlive || stopping;
                Write(c, resp, close);
                if (close)
                {
                    try { c.Shutdown(SocketShutdown.Send); } catch { }
                    // Let the client read everything before the socket goes away.
                    try { c.ReceiveTimeout = 2000; while (c.Receive(chunk) > 0) { } } catch { }
                    resp.After?.Invoke();
                    return;
                }
                resp.After?.Invoke();
            }
        }
        catch { /* connection reset etc.: the client side reports what matters */ }
        finally
        {
            lock (open) open.Remove(c);
            try { c.Dispose(); } catch { }
        }
    }

    void Write(Socket c, MiniResponse r, bool close)
    {
        var sb = new StringBuilder();
        sb.Append("HTTP/1.1 ").Append(r.Status).Append(' ').Append(Reason(r.Status)).Append("\r\n");
        sb.Append("Content-Type: ").Append(r.ContentType).Append("\r\n");
        sb.Append("Content-Length: ").Append(r.Body.Length).Append("\r\n");
        foreach (var (k, v) in r.Headers) sb.Append(k).Append(": ").Append(v).Append("\r\n");
        if (close) sb.Append("Connection: close\r\n");
        sb.Append("\r\n");
        byte[] data = [.. Encoding.UTF8.GetBytes(sb.ToString()), .. r.Body];
        int off = 0;
        while (off < data.Length) off += c.Send(data, off, data.Length - off, SocketFlags.None);
        Interlocked.Add(ref bytesOut, data.Length);
    }

    void Fail(string why) { lock (open) ProtocolError ??= why; }

    public static string Reason(int status) => status switch
    {
        200 => "OK", 201 => "Created", 204 => "No Content", 303 => "See Other", 400 => "Bad Request",
        404 => "Not Found", 405 => "Method Not Allowed", 409 => "Conflict", 422 => "Unprocessable Content",
        500 => "Internal Server Error", _ => "Status",
    };

    public void Dispose()
    {
        stopping = true;
        try { listener.Stop(); } catch { }
        lock (open) foreach (var s in open) { try { s.Close(0); } catch { } }
        acceptThread.Join(2000);
    }
}

// =============================================================================================
// JSON
// =============================================================================================

static class DriverJson
{
    /// <summary>Compact JSON text in a fixed, language-neutral form: no whitespace; strings keep
    /// non-ASCII characters as raw UTF-8 and escape only <c>"</c>, <c>\</c> and control characters
    /// (<c>\b \f \n \r \t</c>, others as <c>\u00xx</c>); numbers exactly as their JSON token. With <paramref name="sortKeys"/>
    /// object keys are sorted ordinally (by UTF-16 code unit), recursively. This equals Python
    /// <c>json.dumps(v, ensure_ascii=False, separators=(",", ":"), sort_keys=...)</c> for the
    /// data the app tasks use (strings, integers, booleans, null).</summary>
    public static string Write(JsonNode? node, bool sortKeys = false)
    {
        var sb = new StringBuilder();
        Append(sb, node, sortKeys);
        return sb.ToString();
    }

    static void Append(StringBuilder sb, JsonNode? node, bool sortKeys)
    {
        switch (node)
        {
            case null: sb.Append("null"); break;
            case JsonObject o:
                sb.Append('{');
                bool first = true;
                IEnumerable<KeyValuePair<string, JsonNode?>> props = sortKeys ? o.OrderBy(p => p.Key, StringComparer.Ordinal) : o;
                foreach (var (k, v) in props)
                {
                    if (!first) sb.Append(',');
                    first = false;
                    AppendString(sb, k);
                    sb.Append(':');
                    Append(sb, v, sortKeys);
                }
                sb.Append('}');
                break;
            case JsonArray a:
                sb.Append('[');
                for (int i = 0; i < a.Count; i++)
                {
                    if (i > 0) sb.Append(',');
                    Append(sb, a[i], sortKeys);
                }
                sb.Append(']');
                break;
            case JsonValue v:
                switch (v.GetValueKind())
                {
                    case JsonValueKind.String: AppendString(sb, v.GetValue<string>()); break;
                    case JsonValueKind.True: sb.Append("true"); break;
                    case JsonValueKind.False: sb.Append("false"); break;
                    case JsonValueKind.Null: sb.Append("null"); break;
                    case JsonValueKind.Number:
                        // The number token as written (parsed values keep their text): 2 and 2.0
                        // stay different, so a wrong number format is visible in comparisons.
                        sb.Append(v.ToJsonString());
                        break;
                    default: sb.Append(v.ToJsonString()); break;
                }
                break;
        }
    }

    public static void AppendString(StringBuilder sb, string s)
    {
        sb.Append('"');
        foreach (char ch in s)
        {
            switch (ch)
            {
                case '"': sb.Append("\\\""); break;
                case '\\': sb.Append("\\\\"); break;
                case '\n': sb.Append("\\n"); break;
                case '\r': sb.Append("\\r"); break;
                case '\t': sb.Append("\\t"); break;
                case '\b': sb.Append("\\b"); break;
                case '\f': sb.Append("\\f"); break;
                default:
                    if (ch < 0x20) sb.Append("\\u").Append(((int)ch).ToString("x4"));
                    else sb.Append(ch);
                    break;
            }
        }
        sb.Append('"');
    }

    public static string Quote(string s) { var sb = new StringBuilder(); AppendString(sb, s); return sb.ToString(); }

    /// <summary>Parses JSON text; null plus an error message if it is not valid JSON.</summary>
    public static JsonNode? TryParse(string text, out string? error)
    {
        try { error = null; return JsonNode.Parse(text); }
        catch (JsonException e) { error = "invalid JSON: " + e.Message; return null; }
    }
}

// =============================================================================================
// Shared driver helpers
// =============================================================================================

/// <summary>One customer record of <c>data/customers-&lt;size&gt;.json</c> (shared by biz-desktop,
/// biz-web and orders-api). <c>Raw</c> keeps the record exactly as in the file.</summary>
sealed class CustomerRec
{
    public string Id = "";
    public string Name = "", Email = "", Phone = "", Notes = "";
    public long CreditLimit;
    public bool Active;
    public JsonObject Raw = new();

    public CustomerRec Clone() => (CustomerRec)MemberwiseClone();
}

static class DriverUtil
{
    /// <summary>Integer setting from the size's <c>driver_args</c>, or <paramref name="dflt"/>.</summary>
    public static int Arg(SizeDef s, string key, int dflt) =>
        s.DriverArgs?[key] is JsonValue v && v.TryGetValue<int>(out var x) ? x : dflt;

    public static string? ArgText(SizeDef s, string key) =>
        s.DriverArgs?[key] is JsonValue v && v.TryGetValue<string>(out var x) ? x : null;

    /// <summary>Path of a data file named in <c>driver_args[key]</c> (or <paramref name="dfltPattern"/>),
    /// <c>{size}</c> replaced; a relative name is relative to <c>data/</c>.</summary>
    public static string DataPath(SizeDef s, string key, string dfltPattern, string size)
    {
        var p = (ArgText(s, key) ?? dfltPattern).Replace("{size}", size).Replace("{data}", Paths.Data);
        return Path.IsPathRooted(p) ? p : Path.Combine(Paths.Data, p);
    }

    /// <summary>A JSON integer: a number token without fraction or exponent that fits in int64.</summary>
    public static bool IsInt(JsonNode? n, out long value)
    {
        value = 0;
        if (n is not JsonValue v || v.GetValueKind() != JsonValueKind.Number) return false;
        var t = v.ToJsonString();
        return !t.Contains('.') && !t.Contains('e') && !t.Contains('E') && long.TryParse(t, out value);
    }

    public static bool IsString(JsonNode? n, out string value)
    {
        value = "";
        if (n is not JsonValue v || v.GetValueKind() != JsonValueKind.String) return false;
        value = v.GetValue<string>();
        return true;
    }

    /// <summary>Loads customers: a JSON array of objects, or <c>{"customers": [...]}</c>.
    /// Fields read: id (number or string), name, email, phone, credit_limit, active, notes.</summary>
    public static List<CustomerRec> LoadCustomers(string path)
    {
        var root = JsonNode.Parse(File.ReadAllBytes(path));
        var arr = root as JsonArray ?? root?["customers"] as JsonArray
                  ?? throw new InvalidDataException($"{Paths.Rel(path)}: expected a JSON array of customers");
        var list = new List<CustomerRec>(arr.Count);
        foreach (var n in arr)
        {
            if (n is not JsonObject o) throw new InvalidDataException($"{Paths.Rel(path)}: customer is not an object");
            list.Add(new CustomerRec
            {
                Id = o["id"] is JsonValue iv ? (iv.GetValueKind() == JsonValueKind.String ? iv.GetValue<string>() : DriverJson.Write(iv)) : "",
                Name = Str(o, "name"), Email = Str(o, "email"), Phone = Str(o, "phone"), Notes = Str(o, "notes"),
                CreditLimit = o["credit_limit"] is JsonValue cv && cv.TryGetValue<long>(out var cl) ? cl : 0,
                Active = o["active"] is JsonValue av && av.GetValueKind() == JsonValueKind.True,
                Raw = o,
            });
        }
        return list;
    }

    static string Str(JsonObject o, string k) => o[k] is JsonValue v && v.GetValueKind() == JsonValueKind.String ? v.GetValue<string>() : "";

    /// <summary>First request after the port opened: some frameworks accept TCP before their HTTP
    /// layer is ready and reset the first connection. Retries a reset/refused/empty answer for up
    /// to 2 s, like HttpLoad.Drive.</summary>
    public static DriverResponse FirstRequest(Func<DriverResponse> send)
    {
        var r = send();
        var settle = Stopwatch.StartNew();
        while (r.Error != null && settle.ElapsedMilliseconds < 2000 &&
               (r.Error.Contains("reset", StringComparison.OrdinalIgnoreCase) || r.Error.Contains("refused", StringComparison.OrdinalIgnoreCase)
                || r.Error.Contains("without a response", StringComparison.OrdinalIgnoreCase)))
        {
            Thread.Sleep(20);
            r = send();
        }
        return r;
    }

    /// <summary>Nearest-rank percentile of an ascending array (p in 0..1).</summary>
    public static double Pct(double[] sorted, double p) =>
        sorted.Length == 0 ? 0 : sorted[Math.Clamp((int)Math.Ceiling(p * sorted.Length) - 1, 0, sorted.Length - 1)];

    /// <summary>A task argument with {data} and {tmp} expanded (the runner does the same).</summary>
    public static string? ExpandArg(SizeDef s, int index, string tmpDir) =>
        index < s.Args.Count ? s.Args[index].Replace("{data}", Paths.Data).Replace("{tmp}", tmpDir) : null;

    /// <summary>The usual latency/throughput metrics of a load phase.</summary>
    public static void AddLoadMetrics(Dictionary<string, double> m, List<double> latencies, double loadMs)
    {
        var sorted = latencies.OrderBy(x => x).ToArray();
        m["requests"] = sorted.Length;
        m["load_ms"] = loadMs;
        m["req_per_s"] = sorted.Length / Math.Max(loadMs / 1000.0, 1e-6);
        m["lat_p50_ms"] = Pct(sorted, 0.50);
        m["lat_p90_ms"] = Pct(sorted, 0.90);
        m["lat_p99_ms"] = Pct(sorted, 0.99);
        m["lat_max_ms"] = sorted.Length > 0 ? sorted[^1] : 0;
    }

    /// <summary>First line where two texts differ, for error messages.</summary>
    public static string FirstDiff(string expected, string actual)
    {
        var e = expected.Split('\n');
        var a = actual.Split('\n');
        for (int i = 0; i < Math.Max(e.Length, a.Length); i++)
        {
            var el = i < e.Length ? e[i] : "<missing>";
            var al = i < a.Length ? a[i] : "<missing>";
            if (el != al) return $"line {i + 1}: expected \"{DriverHttp.Trunc(el, 160)}\", got \"{DriverHttp.Trunc(al, 160)}\"";
        }
        return "texts are equal";
    }
}
