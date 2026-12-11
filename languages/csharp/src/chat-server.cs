// Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
//
// Approach: async I/O on the thread pool, no thread per connection. TcpListener accepts; each
// connection runs one async read loop (StreamReader.ReadLineAsync) and one async write loop that
// drains the client's outgoing queue, an unbounded Channel<string> (System.Threading.Channels).
// A room is a member set guarded by a lock: a broadcast enqueues the line to every member while
// holding the room's lock, and JOIN adds the member and enqueues its OK under the same lock, so
// every receiver sees one room's messages in one order, a sender's messages in the order it sent
// them, and exactly the messages processed after its OK. Enqueueing never blocks, so a slow reader
// cannot stall its room; its queue grows instead (nothing is dropped). The write loop batches
// whatever is queued into one flush.
//
// C# notes: ReadLineAsync accepts "\n" and "\r\n" line ends. The writer is a StreamWriter with
// UTF-8 without BOM and "\n" line ends. Writes to a client that has gone away throw IOException in
// its write loop, which is caught and ends that loop only. SHUTDOWN completes a TaskCompletionSource:
// the main flow stops the listener, closes every connection and returns 0.
using System.Collections.Concurrent;
using System.Globalization;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading.Channels;

int port = int.Parse(args[0], CultureInfo.InvariantCulture);
var listener = new TcpListener(IPAddress.Loopback, port);
listener.Start(backlog: 512);

var rooms = new ConcurrentDictionary<string, HashSet<Client>>(StringComparer.Ordinal);
var clients = new ConcurrentDictionary<Client, byte>();
var shutdown = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);

_ = AcceptLoop();
await shutdown.Task;
listener.Stop();
foreach (var c in clients.Keys) c.Close();
return 0;

async Task AcceptLoop()
{
    try
    {
        while (true)
        {
            var socket = await listener.AcceptSocketAsync();
            socket.NoDelay = true;
            _ = Serve(new Client(socket));
        }
    }
    catch (Exception) when (shutdown.Task.IsCompleted) { }   // the listener was stopped
}

async Task Serve(Client me)
{
    clients.TryAdd(me, 0);
    try
    {
        // leaveOpen: the write loop may still be sending (BYE) when reading ends.
        using var reader = new StreamReader(me.Stream, new UTF8Encoding(false), false, 4096, leaveOpen: true);
        while (await reader.ReadLineAsync() is { } line)
        {
            if (!await Command(me, line)) break;
        }
    }
    catch (IOException) { }                  // connection reset
    catch (ObjectDisposedException) { }      // closed by SHUTDOWN
    finally
    {
        Leave(me);
        clients.TryRemove(me, out _);
        await me.CloseAfterQueuedAsync();
    }
}

// Handles one line; returns false when the connection is to be closed.
async Task<bool> Command(Client me, string line)
{
    if (line.StartsWith("MSG ", StringComparison.Ordinal) && me.Room != null)
    {
        string text = $"{me.Room} {me.Name}: {line.AsSpan(4)}";
        var members = rooms[me.Room];
        lock (members)
        {
            foreach (var member in members) member.Send(text);
        }
    }
    else if (line.StartsWith("JOIN ", StringComparison.Ordinal) && me.Room == null)
    {
        var parts = line.Split(' ');
        if (parts.Length != 3 || !IsName(parts[1]) || !IsName(parts[2]))
        {
            me.Send("ERR");
            return true;
        }
        me.Name = parts[2];
        var members = rooms.GetOrAdd(parts[1], _ => []);
        lock (members)
        {
            me.Room = parts[1];
            members.Add(me);
            me.Send("OK");
        }
    }
    else if (line == "QUIT")
    {
        Leave(me);
        me.Send("BYE");
        return false;
    }
    else if (line == "SHUTDOWN")
    {
        me.Send("BYE");
        await me.CloseAfterQueuedAsync();     // BYE reaches this client before everything closes
        shutdown.TrySetResult();
        return false;
    }
    else
    {
        me.Send("ERR");
    }
    return true;
}

void Leave(Client me)
{
    if (me.Room is not { } room) return;
    var members = rooms[room];
    lock (members) members.Remove(me);
    me.Room = null;
}

// 1-32 characters of A-Z a-z 0-9 _ -
static bool IsName(string s) =>
    s.Length is >= 1 and <= 32 && s.AsSpan().IndexOfAnyExcept(Client.NameChars) < 0;

/// <summary>One connection: its socket, room membership and outgoing queue with its write loop.</summary>
sealed class Client
{
    public static readonly System.Buffers.SearchValues<char> NameChars =
        System.Buffers.SearchValues.Create("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-");

    readonly Socket socket;
    readonly Channel<string> outgoing = Channel.CreateUnbounded<string>(new UnboundedChannelOptions { SingleReader = true });
    readonly Task writeLoop;

    public NetworkStream Stream { get; }
    public string? Room { get; set; }
    public string Name { get; set; } = "";

    public Client(Socket socket)
    {
        this.socket = socket;
        Stream = new NetworkStream(socket, ownsSocket: true);
        writeLoop = WriteLoop();
    }

    /// <summary>Queues one line; never blocks. Ignored once the connection is closing.</summary>
    public void Send(string line) => outgoing.Writer.TryWrite(line);

    async Task WriteLoop()
    {
        var writer = new StreamWriter(Stream, new UTF8Encoding(false), 16384) { NewLine = "\n", AutoFlush = false };
        try
        {
            while (await outgoing.Reader.WaitToReadAsync())
            {
                while (outgoing.Reader.TryRead(out var line)) await writer.WriteLineAsync(line);
                await writer.FlushAsync();
            }
        }
        catch (IOException) { }               // the client has gone away: ignore
        catch (ObjectDisposedException) { }
    }

    /// <summary>Stops accepting lines, sends what is queued, then closes the connection.</summary>
    public async Task CloseAfterQueuedAsync()
    {
        outgoing.Writer.TryComplete();
        await writeLoop;
        Close();
    }

    public void Close()
    {
        outgoing.Writer.TryComplete();
        try { socket.Shutdown(SocketShutdown.Both); } catch (SocketException) { } catch (ObjectDisposedException) { }
        Stream.Dispose();
    }
}
