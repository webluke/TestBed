// ChatDriver.cs - many concurrent TCP clients against the chat-server task (server driver, see
// AppDriver.cs).
//
// Protocol: tasks/chat-server/README.md ("Protocol", "Driver"; contract version 1). UTF-8 lines
// ending in "\n": JOIN <room> <name> -> OK; MSG <text> -> "<room> <name>: <text>" to everyone in
// the room including the sender; QUIT -> BYE and close; SHUTDOWN -> BYE, close all, exit 0;
// anything else (e.g. MSG before JOIN) -> ERR.
//
// Run (driver_args "clients", "rooms", "messages"; optional "timeout_s", default 120):
//   1. wait for the port (ready_ms); a probe connection must get ERR for MSG before JOIN
//   2. open the clients one at a time: client i sends "JOIN room<i % rooms> c<i>" and waits for OK
//   3. every client sends its "messages" lines "MSG c<i>:<seq>:<timestamp> <payload>" as fast as
//      the server takes them, while reading continuously (timestamp = harness Stopwatch ticks at
//      send time, payload with non-ASCII text and an emoji)
//   4. each client reads until it has its room's room-size x messages lines, checking each one
//      as it arrives: right room prefix, a sender of that room, that sender's next sequence
//      number (exactly once, in per-sender order), the exact text; then QUIT -> BYE
//   5. SHUTDOWN on a new connection -> BYE, wait for the exit
//
// Metrics: ready_ms, msgs_per_s (delivered lines per second, from the first send to the last
// delivery), lat_p50/p90/p99/max_ms (send -> receive), load_ms, requests (MSG lines sent),
// delivered, peak_connections, bytes_sent, bytes_received.
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Text;

namespace Bench;

sealed class ChatDriver : IAppDriver
{
    public string Id => "chat";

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
        var conns = new List<ChatConn>();
        string? error = null;
        try { error = Run(ctx, metrics, conns); }
        catch (Exception e) { error = $"chat driver: {e.GetType().Name}: {e.Message}"; }
        finally
        {
            foreach (var c in conns) c.Dispose();
            var end = ServerKit.End(ctx.Proc, () => Shutdown(ctx.Port));
            error ??= end;
        }
        return new DriverResult(error, metrics);
    }

    static string? Shutdown(int port)
    {
        using var c = ChatConn.Connect(port, 5000);
        c.Send("SHUTDOWN\n");
        var line = c.ReadLine();
        return line == "BYE" ? null : $"SHUTDOWN: got {Show(line)}, expected \"BYE\"";
    }

    static string Payload(int client, int seq) => $"Grüße, 世界 😀 #{client}/{seq}";

    static string? Run(DriverContext ctx, Dictionary<string, double> metrics, List<ChatConn> conns)
    {
        int port = ctx.Port;
        int clients = Math.Max(1, DriverUtil.Arg(ctx.SizeDef, "clients", 20));
        int rooms = Math.Clamp(DriverUtil.Arg(ctx.SizeDef, "rooms", 2), 1, clients);
        int messages = Math.Max(1, DriverUtil.Arg(ctx.SizeDef, "messages", 5));
        var timeout = TimeSpan.FromSeconds(Math.Max(5, DriverUtil.Arg(ctx.SizeDef, "timeout_s", 120)));

        // 1. probe: MSG before JOIN is an error, and the connection stays usable
        using (var probe = ConnectFirst(port))
        {
            probe.Send("MSG hello\n");
            var l = probe.ReadLine();
            if (l != "ERR") return $"probe: MSG before JOIN got {Show(l)}, expected \"ERR\"";
            probe.Send("JOIN\n");
            l = probe.ReadLine();
            if (l != "ERR") return $"probe: malformed JOIN got {Show(l)}, expected \"ERR\"";
        }

        // 2. connect and join, one at a time
        for (int i = 0; i < clients; i++)
        {
            ChatConn c;
            try { c = ChatConn.Connect(port, 10000); }
            catch (Exception e) { return $"client c{i}: connect failed after {i} connections: {e.Message}"; }
            conns.Add(c);
            c.Send($"JOIN room{i % rooms} c{i}\n");
            string? ok;
            try { ok = c.ReadLine(); }
            catch (Exception e) { return $"client c{i}: no reply to JOIN: {e.Message}"; }
            if (ok != "OK") return $"client c{i}: JOIN room{i % rooms} c{i} got {Show(ok)}, expected \"OK\"";
        }
        metrics["peak_connections"] = clients;

        // 3.+4. send and receive concurrently
        var roomSize = Enumerable.Range(0, rooms).Select(r => Enumerable.Range(0, clients).Count(i => i % rooms == r)).ToArray();
        using var cts = new CancellationTokenSource(timeout);
        var sw = Stopwatch.StartNew();
        long lastDelivery = 0;
        var tasks = new List<Task<string?>>();
        var lat = new List<double>[clients];
        for (int i = 0; i < clients; i++)
        {
            int me = i;
            var c = conns[i];
            lat[i] = new List<double>(roomSize[me % rooms] * messages);
            tasks.Add(Task.Run(async () =>
            {
                for (int s = 0; s < messages; s++)
                    await c.SendAsync($"MSG c{me}:{s}:{Stopwatch.GetTimestamp()} {Payload(me, s)}\n", cts.Token);
                return (string?)null;
            }));
            tasks.Add(Task.Run(async () =>
            {
                string? err = await Receive(c, me, rooms, clients, messages, roomSize[me % rooms], lat[me], cts.Token);
                lock (lat) lastDelivery = Math.Max(lastDelivery, sw.ElapsedTicks);
                if (err != null) return err;
                await c.SendAsync("QUIT\n", cts.Token);
                var bye = await c.ReadLineAsync(cts.Token);
                return bye == "BYE" ? null : $"client c{me}: QUIT got {Show(bye)}, expected \"BYE\"";
            }));
        }
        try { Task.WaitAll(tasks.ToArray()); }
        catch (AggregateException) { /* reported per task below */ }
        sw.Stop();
        foreach (var t in tasks)
        {
            if (t.IsFaulted)
            {
                var ex = t.Exception!.GetBaseException();
                return ex is OperationCanceledException ? $"timed out after {timeout.TotalSeconds:0} s" : $"{ex.GetType().Name}: {ex.Message}";
            }
            if (t.IsCanceled) return $"timed out after {timeout.TotalSeconds:0} s";
            if (t.Result != null) return t.Result;
        }

        var all = lat.SelectMany(l => l).ToList();
        double loadMs = lastDelivery * 1000.0 / Stopwatch.Frequency;   // first send -> last delivery
        DriverUtil.AddLoadMetrics(metrics, all, loadMs);
        metrics["requests"] = clients * messages;
        metrics["delivered"] = all.Count;
        metrics["msgs_per_s"] = all.Count / Math.Max(loadMs / 1000.0, 1e-6);
        metrics.Remove("req_per_s");
        metrics["bytes_sent"] = conns.Sum(c => c.Sent);
        metrics["bytes_received"] = conns.Sum(c => c.Received);
        return null;
    }

    /// <summary>Reads one client's room traffic and checks each line as it arrives.</summary>
    static async Task<string?> Receive(ChatConn c, int me, int rooms, int clients, int messages, int roomSize,
        List<double> lat, CancellationToken ct)
    {
        int room = me % rooms;
        string prefix = $"room{room} ";
        var nextSeq = new Dictionary<int, int>();
        int want = roomSize * messages;
        for (int got = 0; got < want;)
        {
            string? line;
            try { line = await c.ReadLineAsync(ct); }
            catch (OperationCanceledException) { return $"client c{me}: timed out with {got} of {want} room messages"; }
            long now = Stopwatch.GetTimestamp();
            if (line == null) return $"client c{me}: connection closed after {got} of {want} room messages";
            // "room<r> c<j>: c<j>:<seq>:<ts> <payload>"
            string? bad = null;
            if (!line.StartsWith(prefix, StringComparison.Ordinal)) bad = "wrong room";
            int colon = bad == null ? line.IndexOf(": ", prefix.Length, StringComparison.Ordinal) : -1;
            if (bad == null && colon < 0) bad = "no \": \"";
            int sender = -1, seq = -1;
            long ts = 0;
            if (bad == null)
            {
                var name = line[prefix.Length..colon];
                var text = line[(colon + 2)..];
                var parts = text.Split(' ', 2);
                var head = parts[0].Split(':');
                if (name.Length < 2 || name[0] != 'c' || !int.TryParse(name.AsSpan(1), out sender) || sender < 0 || sender >= clients || sender % rooms != room)
                    bad = "sender is not in this room";
                else if (head.Length != 3 || head[0] != name || !int.TryParse(head[1], out seq) || !long.TryParse(head[2], out ts))
                    bad = "text is not <name>:<seq>:<timestamp> <payload>";
                else if (parts.Length != 2 || parts[1] != Payload(sender, seq))
                    bad = "payload changed";
                else if (seq != nextSeq.GetValueOrDefault(sender))
                    bad = seq < nextSeq.GetValueOrDefault(sender) ? $"duplicate or out of order (expected seq {nextSeq.GetValueOrDefault(sender)})" : $"message lost or out of order (expected seq {nextSeq.GetValueOrDefault(sender)})";
            }
            if (bad != null) return $"client c{me}: {bad}: {Show(line)}";
            nextSeq[sender] = seq + 1;
            lat.Add(Stopwatch.GetElapsedTime(ts, now).TotalMilliseconds);
            got++;
        }
        return null;
    }

    static ChatConn ConnectFirst(int port)
    {
        // Some runtimes accept TCP a moment before they serve it; retry the first connection briefly.
        var sw = Stopwatch.StartNew();
        while (true)
        {
            try { return ChatConn.Connect(port, 10000); }
            catch (SocketException) when (sw.ElapsedMilliseconds < 2000) { Thread.Sleep(20); }
        }
    }

    static string Show(string? line) => line == null ? "end of stream" : $"\"{DriverHttp.Trunc(line, 120)}\"";
}

/// <summary>One chat client connection: line-based reads (blocking or async) over a socket.</summary>
sealed class ChatConn : IDisposable
{
    readonly Socket s;
    byte[] buf = new byte[65536];
    int start, end;
    public long Sent, Received;

    ChatConn(Socket s) => this.s = s;

    public static ChatConn Connect(int port, int timeoutMs)
    {
        var s = new Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp)
        { NoDelay = true, ReceiveTimeout = timeoutMs, SendTimeout = timeoutMs, LingerState = new LingerOption(true, 0) };
        try { s.Connect(IPAddress.Loopback, port); }
        catch { s.Dispose(); throw; }
        return new ChatConn(s);
    }

    public void Send(string text)
    {
        var data = Encoding.UTF8.GetBytes(text);
        int off = 0;
        while (off < data.Length) off += s.Send(data, off, data.Length - off, SocketFlags.None);
        Sent += data.Length;
    }

    public async Task SendAsync(string text, CancellationToken ct)
    {
        var data = Encoding.UTF8.GetBytes(text);
        int off = 0;
        while (off < data.Length) off += await s.SendAsync(data.AsMemory(off), SocketFlags.None, ct);
        Interlocked.Add(ref Sent, data.Length);
    }

    /// <summary>The next line without its "\n", or null at end of stream (blocking, with the socket timeout).</summary>
    public string? ReadLine()
    {
        while (true)
        {
            if (TakeLine() is string line) return line;
            if (!MakeRoom()) throw new InvalidDataException("line longer than 64 KiB");
            int n = s.Receive(buf, end, buf.Length - end, SocketFlags.None);
            if (n == 0) return null;
            end += n;
            Received += n;
        }
    }

    public async Task<string?> ReadLineAsync(CancellationToken ct)
    {
        while (true)
        {
            if (TakeLine() is string line) return line;
            if (!MakeRoom()) throw new InvalidDataException("line longer than 64 KiB");
            int n = await s.ReceiveAsync(buf.AsMemory(end), SocketFlags.None, ct);
            if (n == 0) return null;
            end += n;
            Interlocked.Add(ref Received, n);
        }
    }

    string? TakeLine()
    {
        int nl = Array.IndexOf(buf, (byte)'\n', start, end - start);
        if (nl < 0) return null;
        var line = Encoding.UTF8.GetString(buf, start, nl - start);
        start = nl + 1;
        return line;
    }

    /// <summary>Moves unread bytes to the front; false if the buffer is full of one line.</summary>
    bool MakeRoom()
    {
        if (start > 0)
        {
            Buffer.BlockCopy(buf, start, buf, 0, end - start);
            end -= start;
            start = 0;
        }
        return end < buf.Length;
    }

    public void Dispose()
    {
        try { s.Close(0); } catch { }
    }
}
