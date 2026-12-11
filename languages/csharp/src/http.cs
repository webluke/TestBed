// Task: http - minimal HTTP server on 127.0.0.1:<port> using System.Net.HttpListener.
//
// Approach: HttpListener is the highest-level HTTP server in the base .NET framework (ASP.NET
// Core/Kestrel is a separate shared framework, so it is not used). An async accept loop hands each
// request to the thread pool, so several requests are served concurrently. /shutdown answers
// "bye", then completes a TaskCompletionSource that lets the main flow stop the listener and exit 0.
//
// C# notes: on Windows HttpListener is a thin wrapper over the kernel's HTTP.sys driver (which
// parses requests and owns the socket); on Linux and macOS it is a managed implementation on top
// of System.Net.Sockets. Binding the literal prefix http://127.0.0.1:<port>/ works without admin
// rights on Windows; only wildcard prefixes (http://+:<port>/) need a URL ACL reservation.
// HttpListenerResponse.Close(body, ...) sets Content-Length and writes the body in one call.
using System.Globalization;
using System.Net;
using System.Text;

int port = int.Parse(args[0], CultureInfo.InvariantCulture);

using var listener = new HttpListener();
listener.Prefixes.Add($"http://127.0.0.1:{port}/");
listener.Start();

var shutdown = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
_ = AcceptLoop();
await shutdown.Task;
listener.Stop();
return 0;

async Task AcceptLoop()
{
    try
    {
        while (true)
        {
            HttpListenerContext context = await listener.GetContextAsync();
            _ = Task.Run(() => Handle(context));
        }
    }
    catch (Exception) when (!listener.IsListening)
    {
        // Stop() was called after /shutdown: the pending GetContextAsync fails, which ends the loop.
    }
}

void Handle(HttpListenerContext context)
{
    try
    {
        string path = context.Request.Url?.AbsolutePath ?? "/";
        switch (path)
        {
            case "/":
                Reply(context.Response, 200, "text/plain", "Hello, World!"u8.ToArray());
                break;
            case "/json":
                int n = int.TryParse(context.Request.QueryString["n"], NumberStyles.None,
                                     CultureInfo.InvariantCulture, out int k) ? k : 0;
                Reply(context.Response, 200, "application/json", JsonBody(n));
                break;
            case "/shutdown":
                Reply(context.Response, 200, "text/plain", "bye"u8.ToArray());
                shutdown.TrySetResult();
                break;
            default:
                Reply(context.Response, 404, "text/plain", "Not Found"u8.ToArray());
                break;
        }
    }
    catch (HttpListenerException e)
    {
        Console.Error.WriteLine($"http: {e.Message}");     // client went away; keep serving
    }
}

static void Reply(HttpListenerResponse response, int status, string contentType, byte[] body)
{
    response.StatusCode = status;
    response.ContentType = contentType;
    response.KeepAlive = false;
    response.Close(body, willBlock: true);
}

// {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]} with S = sum of i*i for i < K.
static byte[] JsonBody(int n)
{
    long sum = 0;
    var items = new StringBuilder();
    for (int i = 0; i < n; i++)
    {
        long sq = (long)i * i;
        sum += sq;
        if (i > 0) items.Append(',');
        items.Append("{\"id\":").Append(i).Append(",\"sq\":").Append(sq).Append('}');
    }
    string json = $"{{\"n\":{n},\"sum\":{sum},\"items\":[{items}]}}";
    return Encoding.UTF8.GetBytes(json);
}
