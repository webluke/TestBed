// HttpLoad.cs - the client side of the `http` task. Uses raw TCP sockets so every byte on the
// wire is counted and no HTTP library behaviour (pooling, keep-alive, retries) skews results.
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Text;

namespace Bench;

sealed class HttpResponse
{
    public int Status;
    public string Body = "";
    public Dictionary<string, string> Headers = new(StringComparer.OrdinalIgnoreCase);
    public int BytesSent, BytesReceived;
    public string? Error;
}

sealed class HttpLoadResult
{
    public string? Failure;          // correctness problem (null = all good)
    public double ReadyMs;           // process start -> port accepts connections
    public int Requests, Errors;
    public double LoadMs, ReqPerSec, P50, P90, P99, MaxMs;
    public long BytesSent, BytesReceived;
}

static class HttpLoad
{
    /// <summary>A free port in 20000-29999, below the ephemeral (client) port ranges of Linux
    /// (32768+), Windows and macOS (49152+). A server port inside the ephemeral range can collide
    /// with the harness's own client sockets, including a TCP "self-connect" of the readiness
    /// probe to the not-yet-listening port, which then also blocks the server's bind.</summary>
    public static int FreePort()
    {
        for (int attempt = 0; attempt < 200; attempt++)
        {
            int port = Random.Shared.Next(20000, 30000);
            try
            {
                var l = new TcpListener(IPAddress.Loopback, port);
                l.Start();
                l.Stop();
                return port;
            }
            catch (SocketException) { /* in use, try another */ }
        }
        var any = new TcpListener(IPAddress.Loopback, 0);
        any.Start();
        int p = ((IPEndPoint)any.LocalEndpoint).Port;
        any.Stop();
        return p;
    }

    public static HttpResponse Get(int port, string path, int timeoutMs = 10000)
    {
        var r = new HttpResponse();
        try
        {
            // Zero linger: once the whole response is in, close with a reset rather than a FIN, so the
            // client side never parks the socket in TIME_WAIT. Thousands of requests per run would
            // otherwise exhaust ephemeral ports (Windows keeps TIME_WAIT for 120 s), and later runs
            // fail with "Only one usage of each socket address".
            using var s = Open(port, timeoutMs);
            var req = Encoding.ASCII.GetBytes($"GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nConnection: close\r\n\r\n");
            s.Send(req);
            r.BytesSent = req.Length;
            var ms = new MemoryStream();
            var buf = new byte[16384];
            int n, bodyStart = -1, contentLength = -1;
            while ((n = s.Receive(buf)) > 0)
            {
                ms.Write(buf, 0, n);
                if (bodyStart < 0) (bodyStart, contentLength) = ParseHead(ms, r);
                // Servers that keep the connection open: stop once the full body has arrived.
                if (bodyStart >= 0 && contentLength >= 0 && ms.Length >= bodyStart + contentLength) break;
            }
            r.BytesReceived = (int)ms.Length;
            if (bodyStart < 0) { r.Error = "no complete HTTP response head"; return r; }
            var all = ms.ToArray();
            r.Body = Encoding.UTF8.GetString(all, bodyStart, all.Length - bodyStart);
            if (contentLength < 0) r.Error = "missing Content-Length";
            else if (contentLength != all.Length - bodyStart) r.Error = $"Content-Length {contentLength} but body has {all.Length - bodyStart} bytes";
        }
        catch (Exception e) { r.Error = e.Message; }
        return r;
    }

    static Socket Open(int port, int timeoutMs)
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

    static (int bodyStart, int contentLength) ParseHead(MemoryStream ms, HttpResponse r)
    {
        var data = ms.GetBuffer().AsSpan(0, (int)ms.Length);
        int end = data.IndexOf("\r\n\r\n"u8);
        if (end < 0) return (-1, -1);
        var head = Encoding.ASCII.GetString(data[..end]).Split("\r\n");
        var statusParts = head[0].Split(' ');
        if (statusParts.Length >= 2) int.TryParse(statusParts[1], out r.Status);
        foreach (var line in head.Skip(1))
        {
            int c = line.IndexOf(':');
            if (c > 0) r.Headers[line[..c].Trim()] = line[(c + 1)..].Trim();
        }
        int cl = r.Headers.TryGetValue("Content-Length", out var v) && int.TryParse(v, out var x) ? x : -1;
        return (end + 4, cl);
    }

    public static string ExpectedJson(int n)
    {
        var sb = new StringBuilder();
        long sum = 0;
        for (int i = 0; i < n; i++) sum += (long)i * i;
        sb.Append("{\"n\":").Append(n).Append(",\"sum\":").Append(sum).Append(",\"items\":[");
        for (int i = 0; i < n; i++)
        {
            if (i > 0) sb.Append(',');
            sb.Append("{\"id\":").Append(i).Append(",\"sq\":").Append((long)i * i).Append('}');
        }
        return sb.Append("]}").ToString();
    }

    /// <summary>Full protocol for one run: wait for ready, verify routes, drive load, shut down.</summary>
    public static HttpLoadResult Drive(RunningProcess proc, int port, int requests, int concurrency, TimeSpan readyTimeout)
    {
        var res = new HttpLoadResult();
        // 1) time-to-ready: poll until the port accepts a connection.
        while (true)
        {
            if (proc.HasExited()) { res.Failure = "server exited before accepting connections"; return res; }
            if (proc.Clock.Elapsed > readyTimeout) { res.Failure = $"port {port} not accepting connections after {readyTimeout.TotalSeconds:0}s"; return res; }
            if (ReadyProbe.TryConnect(port)) { res.ReadyMs = proc.Clock.Elapsed.TotalMilliseconds; break; }
            Thread.Sleep(5);
        }

        try
        {
            // 2) correctness checks
            (string path, int status, string body)[] checks =
            {
                ("/", 200, "Hello, World!"),
                ("/json?n=0", 200, ExpectedJson(0)),
                ("/json?n=10", 200, ExpectedJson(10)),
                ("/json?n=1000", 200, ExpectedJson(1000)),
                ("/does-not-exist", 404, "Not Found"),
            };
            bool first = true;
            foreach (var (path, status, body) in checks)
            {
                var r = Get(port, path);
                // The port accepting a TCP connection doesn't always mean the HTTP layer is ready
                // (e.g. .NET's managed HttpListener on Linux/macOS can reset the very first request).
                // Retry only the first request, only on a reset/refused connection, for up to 2 s.
                var settle = Stopwatch.StartNew();
                while (first && r.Error != null && settle.ElapsedMilliseconds < 2000 &&
                       (r.Error.Contains("reset", StringComparison.OrdinalIgnoreCase) || r.Error.Contains("refused", StringComparison.OrdinalIgnoreCase)))
                {
                    Thread.Sleep(20);
                    r = Get(port, path);
                }
                first = false;
                if (r.Error != null) { res.Failure = $"GET {path}: {r.Error}"; return res; }
                if (r.Status != status) { res.Failure = $"GET {path}: status {r.Status}, expected {status}"; return res; }
                if (r.Body != body) { res.Failure = $"GET {path}: body \"{Trunc(r.Body)}\" != \"{Trunc(body)}\""; return res; }
            }

            // 3) load: `concurrency` threads share a counter of remaining requests.
            var json100 = ExpectedJson(100);
            var latencies = new double[requests];
            int next = -1, errors = 0;
            long sent = 0, recv = 0;
            string? firstError = null;
            var sw = Stopwatch.StartNew();
            var threads = Enumerable.Range(0, Math.Max(1, concurrency)).Select(_ => new Thread(() =>
            {
                int i;
                while ((i = Interlocked.Increment(ref next)) < requests)
                {
                    var path = i % 2 == 0 ? "/" : "/json?n=100";
                    long t0 = Stopwatch.GetTimestamp();
                    var r = Get(port, path);
                    latencies[i] = Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
                    Interlocked.Add(ref sent, r.BytesSent);
                    Interlocked.Add(ref recv, r.BytesReceived);
                    bool good = r.Error == null && r.Status == 200 && r.Body == (i % 2 == 0 ? "Hello, World!" : json100);
                    if (!good)
                    {
                        Interlocked.Increment(ref errors);
                        Interlocked.CompareExchange(ref firstError, $"GET {path}: {r.Error ?? $"status {r.Status}"}", null);
                    }
                }
            }) { IsBackground = true }).ToList();
            threads.ForEach(t => t.Start());
            threads.ForEach(t => t.Join());
            sw.Stop();

            var sorted = latencies.OrderBy(x => x).ToArray();
            double Pct(double p) => sorted[Math.Min(sorted.Length - 1, (int)Math.Ceiling(p * sorted.Length) - 1)];
            res.Requests = requests;
            res.Errors = errors;
            res.LoadMs = sw.Elapsed.TotalMilliseconds;
            res.ReqPerSec = requests / sw.Elapsed.TotalSeconds;
            res.P50 = Pct(0.50); res.P90 = Pct(0.90); res.P99 = Pct(0.99); res.MaxMs = sorted[^1];
            res.BytesSent = sent; res.BytesReceived = recv;
            if (errors > 0) res.Failure = $"{errors}/{requests} requests failed; first: {firstError}";
            return res;
        }
        finally
        {
            // 4) shut down (always, so the process exits and its resources can be measured)
            var bye = Get(port, "/shutdown", 5000);
            if (res.Failure == null && (bye.Error != null || bye.Body != "bye"))
                res.Failure = $"GET /shutdown: {bye.Error ?? $"body \"{Trunc(bye.Body)}\""}";
            var deadline = Stopwatch.StartNew();
            while (!proc.HasExited() && deadline.ElapsedMilliseconds < 10000) Thread.Sleep(5);
            if (!proc.HasExited())
            {
                proc.Killed = true;
                proc.Kill();
                res.Failure ??= "server did not exit within 10 s after /shutdown (killed)";
            }
        }
    }

    static string Trunc(string s) => s.Length > 60 ? s[..60] + "..." : s;
}
