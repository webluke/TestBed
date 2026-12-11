// ReadyProbe.cs - "is the server accepting connections yet?" for time-to-ready measurements.
//
// Windows does not fail a connect() to a port nobody listens on right away: after the RST it
// waits about 0.5 s and retries. A plain blocking probe therefore reported ~513 ms "ready" for
// every server on Windows (versus ~5 ms on Linux/macOS). Each attempt here gives up after a short
// timeout instead, so time-to-ready is accurate to a few tens of milliseconds on every OS.
using System.Net;
using System.Net.Sockets;

namespace Bench;

static class ReadyProbe
{
    /// <summary>True if a TCP connection to 127.0.0.1:<paramref name="port"/> succeeds within
    /// <paramref name="timeoutMs"/>. A socket that connected to itself (same local and remote
    /// port, possible on loopback) does not count as a server.</summary>
    public static bool TryConnect(int port, int timeoutMs = 25)
    {
        using var s = new Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp);
        try
        {
            using var cts = new CancellationTokenSource(timeoutMs);
            s.ConnectAsync(IPAddress.Loopback, port, cts.Token).AsTask().GetAwaiter().GetResult();
            if (s.LocalEndPoint is IPEndPoint le && le.Port == port) return false;
            s.Shutdown(SocketShutdown.Both);
            return true;
        }
        catch (SocketException) { return false; }
        catch (OperationCanceledException) { return false; }
    }
}
