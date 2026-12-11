// AppDriver.cs - how the harness drives the app tasks that are not plain batch programs.
//
// A task.json "driver" picks one:
//   records  client driver: an in-process records server the GUI program loads from and saves to
//   browser  server driver: scripted browser sessions against a server-rendered web app
//   orders   server driver: mixed JSON API load, then (with "restart": true) a durability check
//   chat     server driver: many TCP clients exchanging room messages
//
// How the runner (Runner.cs, RunApp) uses a driver for one run of the program:
//
//   * Every app run gets a fresh free port in {port} (20000-29999, like the http task) and an
//     empty {tmp} folder (build/tmp/<lang>/<variant>/<task>/, emptied before each run).
//
//   * Server driver (IAppDriver): the program is started and measured as usual; Drive() is called
//     on a background thread as soon as the process exists. The driver owns the whole protocol:
//       1. wait until the port accepts connections        ServerKit.WaitReady  -> "ready_ms"
//       2. check routes and drive the load
//       3. end the program through the task's shutdown     ServerKit.End: sends the shutdown
//          route, then wait up to 10 s for it to exit,     request, waits, kills on timeout
//          kill it otherwise (exactly like the http task)  (RunningProcess.Killed = true)
//     It must end the program on every path (try/finally), also after a failed check, so the
//     process's CPU time and memory can be read. If Drive() throws or returns while the program
//     is still running, the runner kills the program and reports an error.
//     The runner then verifies: driver error -> wrong-output; exit code != 0 -> runtime-error;
//     stdout against expected/<size>.txt unless the task's "compare" is "none" or "http".
//
//   * Client driver (IClientDriver), for a GUI program that talks to a server the harness provides:
//       Start(port, ...)  before the program starts (the server must accept connections on return)
//       <the program runs, measured like any GUI task; it finds the server at {port}>
//       Finish()          after the program has exited, timed out or failed to start; stops the
//                         server and checks what the program did (e.g. the PUTs it sent)
//     The runner verifies the exit code, then the driver's error, then stdout.
//
//   * Restart ("restart": true, server drivers only): after phase 1 has been verified, the runner
//     starts the program a second time with the same arguments, the same {tmp} folder (so its
//     journal survives) and a new {port}, and calls Drive() with Phase = 2. The driver checks the
//     replayed state and ends the program as before. Only one number is kept from phase 2: its
//     "ready_ms" becomes "restart_ms" of the measured sample (time from process start until the
//     port accepts connections, so it includes replaying the journal). Phase 2's CPU, memory and
//     wall time are not recorded. A phase 2 failure fails the run ("restart: ...").
//
//   * Metrics: DriverResult.Metrics are merged into the run's sample, next to wall_ms, cpu_ms,
//     peak_rss_kb, ... Use these names where they apply: req_per_s, lat_p50_ms, lat_p90_ms,
//     lat_p99_ms, lat_max_ms, load_ms, ready_ms, bytes_sent, bytes_received, msgs_per_s,
//     peak_connections, server_requests (requests the harness's own server saw), requests
//     (requests or messages the load phase sent; the runner then adds
//     cpu_ms_per_1k_req = program CPU ms × 1000 / requests). restart_ms is set by the runner.
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;

namespace Bench;

/// <param name="Phase">1 = the measured run; 2 = after the restart of a "restart": true task.</param>
sealed record DriverContext(RunningProcess Proc, int Port, TaskDef Task, string Size, SizeDef SizeDef, string TmpDir, int Phase);

/// <param name="Error">null = verified; otherwise why the run is wrong.</param>
/// <param name="Metrics">Merged into the result summary (see the header for the names).</param>
sealed record DriverResult(string? Error, Dictionary<string, double> Metrics);

/// <summary>Drives a server program that is already running, and ends it.</summary>
interface IAppDriver
{
    string Id { get; }
    DriverResult Drive(DriverContext ctx);
}

/// <summary>Serves a client program: started before it runs, checked after it exits.</summary>
interface IClientDriver
{
    string Id { get; }
    /// <summary>Starts serving on <paramref name="port"/> for one run of the program.</summary>
    void Start(int port, TaskDef task, string size, string tmpDir);
    /// <summary>Stops serving and verifies what the program did.</summary>
    DriverResult Finish();
}

static class AppDrivers
{
    /// <summary>True while the `expect` command runs: a driver that compares against an expected
    /// file of its own (e.g. records' expected/&lt;size&gt;.puts.txt) writes that file instead and
    /// reports no error for the difference. Set by Runner.Execute.</summary>
    public static bool RecordExpected { get; set; }

    public static IAppDriver? Server(string? id) => id switch
    {
        "browser" => new BrowserDriver(),
        "orders" => new OrdersDriver(),
        "chat" => new ChatDriver(),
        _ => null,
    };

    public static IClientDriver? Client(string? id) => id switch
    {
        "records" => new RecordsDriver(),
        _ => null,
    };

    /// <summary>Whether <paramref name="id"/> names any driver (server or client).</summary>
    public static bool Exists(string? id) => Server(id) != null || Client(id) != null;
}

/// <summary>The start and end of a server program, shared by the server drivers so every
/// server task is started and stopped the same way as the classic http task.</summary>
static class ServerKit
{
    /// <summary>Polls until <paramref name="port"/> accepts a TCP connection. Returns the time since
    /// the process started ("ready_ms"), or an error if the program exited or took too long
    /// (default 60 s, as for the http task).</summary>
    public static (double ReadyMs, string? Error) WaitReady(RunningProcess proc, int port, TimeSpan? timeout = null)
    {
        var limit = timeout ?? TimeSpan.FromSeconds(60);
        while (true)
        {
            if (proc.HasExited()) return (0, "server exited before accepting connections");
            if (proc.Clock.Elapsed > limit) return (0, $"port {port} not accepting connections after {limit.TotalSeconds:0}s");
            // ReadyProbe keeps each attempt short: Windows retries a refused connect for ~0.5 s.
            if (ReadyProbe.TryConnect(port)) return (proc.Clock.Elapsed.TotalMilliseconds, null);
            Thread.Sleep(5);
        }
    }

    /// <summary>Ends the program: runs <paramref name="shutdown"/> (sends the task's shutdown request
    /// and returns null, or what went wrong), then waits up to <paramref name="graceMs"/> for the
    /// process to exit and kills it otherwise. Returns the first problem, or null.</summary>
    public static string? End(RunningProcess proc, Func<string?> shutdown, int graceMs = 10000)
    {
        string? problem = null;
        if (!proc.HasExited())
        {
            try { problem = shutdown(); }
            catch (Exception e) { problem = "shutdown request failed: " + e.Message; }
        }
        var deadline = Stopwatch.StartNew();
        while (!proc.HasExited() && deadline.ElapsedMilliseconds < graceMs) Thread.Sleep(5);
        if (!proc.HasExited())
        {
            proc.Killed = true;
            proc.Kill();
            problem ??= $"server did not exit within {graceMs / 1000} s after the shutdown request (killed)";
        }
        return problem;
    }

    /// <summary>The http task's shutdown: <c>GET /shutdown</c> must answer with the body "bye".
    /// For use as the <c>shutdown</c> argument of <see cref="End"/>.</summary>
    public static string? HttpShutdown(int port, string path = "/shutdown", string expectBody = "bye")
    {
        var bye = HttpLoad.Get(port, path, 5000);
        if (bye.Error != null) return $"GET {path}: {bye.Error}";
        return bye.Body == expectBody ? null : $"GET {path}: body \"{(bye.Body.Length > 60 ? bye.Body[..60] + "..." : bye.Body)}\", expected \"{expectBody}\"";
    }
}
