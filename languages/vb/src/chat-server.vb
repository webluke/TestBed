' Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
'
' Approach: async I/O on the thread pool, no thread per connection. TcpListener accepts; each
' connection runs one async read loop (StreamReader.ReadLineAsync) and one async write loop that
' drains the client's outgoing queue, an unbounded Channel(Of String) (System.Threading.Channels).
' A room is a member set guarded by a lock: a broadcast enqueues the line to every member while
' holding the room's lock, and JOIN adds the member and enqueues its OK under the same lock, so
' every receiver sees one room's messages in one order, a sender's messages in the order it sent
' them, and exactly the messages processed after its OK. Enqueueing never blocks, so a slow reader
' cannot stall its room; its queue grows instead (nothing is dropped). The write loop batches
' whatever is queued into one flush.
'
' VB.NET notes: VB has Async/Await but no Async Sub Main, so Main blocks on the shutdown task with
' GetAwaiter().GetResult(). Fire-and-forget tasks are assigned to a discard variable (VB warns about
' an un-awaited call otherwise). VB allows no Await inside SyncLock, which suits this design: only
' the non-blocking enqueue happens under a room's lock. ReadLineAsync accepts "\n" and "\r\n" line
' ends; the writer is a StreamWriter with UTF-8 without BOM and "\n" line ends. Writes to a client
' that has gone away throw IOException in its write loop only. SHUTDOWN completes a
' TaskCompletionSource: Main stops the listener, closes every connection and returns 0.
Imports System.Collections.Concurrent
Imports System.Globalization
Imports System.IO
Imports System.Net
Imports System.Net.Sockets
Imports System.Text
Imports System.Threading.Channels

''' <summary>One connection: its socket, room membership and outgoing queue with its write loop.</summary>
Public NotInheritable Class Client
    Private ReadOnly socket As Socket
    Private ReadOnly outgoing As Channel(Of String) = Channel.CreateUnbounded(Of String)(New UnboundedChannelOptions With {.SingleReader = True})
    Private ReadOnly writeLoopTask As Task

    Public ReadOnly Property Stream As NetworkStream
    Public Property Room As String
    Public Property Name As String = ""

    Public Sub New(socket As Socket)
        Me.socket = socket
        Stream = New NetworkStream(socket, ownsSocket:=True)
        writeLoopTask = WriteLoop()
    End Sub

    ''' <summary>Queues one line; never blocks. Ignored once the connection is closing.</summary>
    Public Sub Send(line As String)
        outgoing.Writer.TryWrite(line)
    End Sub

    Private Async Function WriteLoop() As Task
        Dim writer As New StreamWriter(Stream, New UTF8Encoding(False), 16384) With {.NewLine = vbLf, .AutoFlush = False}
        Try
            Do While Await outgoing.Reader.WaitToReadAsync()
                Dim line As String = Nothing
                Do While outgoing.Reader.TryRead(line)
                    Await writer.WriteLineAsync(line)
                Loop
                Await writer.FlushAsync()
            Loop
        Catch e As IOException
            ' the client has gone away: ignore
        Catch e As ObjectDisposedException
        End Try
    End Function

    ''' <summary>Stops accepting lines, sends what is queued, then closes the connection.</summary>
    Public Async Function CloseAfterQueuedAsync() As Task
        outgoing.Writer.TryComplete()
        Await writeLoopTask
        Close()
    End Function

    Public Sub Close()
        outgoing.Writer.TryComplete()
        Try
            socket.Shutdown(SocketShutdown.Both)
        Catch e As SocketException
        Catch e As ObjectDisposedException
        End Try
        Stream.Dispose()
    End Sub
End Class

Module Program
    Private listener As TcpListener
    Private ReadOnly Rooms As New ConcurrentDictionary(Of String, HashSet(Of Client))(StringComparer.Ordinal)
    Private ReadOnly Clients As New ConcurrentDictionary(Of Client, Byte)()
    Private ReadOnly Shutdown As New TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously)

    Function Main(args As String()) As Integer
        Dim port = Integer.Parse(args(0), CultureInfo.InvariantCulture)
        listener = New TcpListener(IPAddress.Loopback, port)
        listener.Start(backlog:=512)
        Dim accepting = AcceptLoop()
        Shutdown.Task.GetAwaiter().GetResult()
        listener.Stop()
        For Each c In Clients.Keys
            c.Close()
        Next
        Return 0
    End Function

    Private Async Function AcceptLoop() As Task
        Try
            Do
                Dim socket = Await listener.AcceptSocketAsync()
                socket.NoDelay = True
                Dim serving = Serve(New Client(socket))
            Loop
        Catch e As Exception When Shutdown.Task.IsCompleted
            ' the listener was stopped
        End Try
    End Function

    Private Async Function Serve(client As Client) As Task
        Clients.TryAdd(client, 0)
        Try
            ' leaveOpen: the write loop may still be sending (BYE) when reading ends.
            Using reader As New StreamReader(client.Stream, New UTF8Encoding(False), False, 4096, leaveOpen:=True)
                Dim line = Await reader.ReadLineAsync()
                Do While line IsNot Nothing
                    If Not Command(client, line) Then Exit Do
                    line = Await reader.ReadLineAsync()
                Loop
            End Using
        Catch e As IOException
            ' connection reset
        Catch e As ObjectDisposedException
            ' closed by SHUTDOWN
        End Try
        Leave(client)
        Dim removed As Byte
        Clients.TryRemove(client, removed)
        Await client.CloseAfterQueuedAsync()
    End Function

    ' Handles one line; returns False when the connection is to be closed.
    Private Function Command(client As Client, line As String) As Boolean
        If line.StartsWith("MSG ", StringComparison.Ordinal) AndAlso client.Room IsNot Nothing Then
            Dim text = $"{client.Room} {client.Name}: {line.Substring(4)}"
            Dim members = Rooms(client.Room)
            SyncLock members
                For Each member In members
                    member.Send(text)
                Next
            End SyncLock
        ElseIf line.StartsWith("JOIN ", StringComparison.Ordinal) AndAlso client.Room Is Nothing Then
            Dim parts = line.Split(" "c)
            If parts.Length <> 3 OrElse Not IsName(parts(1)) OrElse Not IsName(parts(2)) Then
                client.Send("ERR")
                Return True
            End If
            client.Name = parts(2)
            Dim members = Rooms.GetOrAdd(parts(1), Function(k) New HashSet(Of Client)())
            SyncLock members
                client.Room = parts(1)
                members.Add(client)
                client.Send("OK")
            End SyncLock
        ElseIf line = "QUIT" Then
            Leave(client)
            client.Send("BYE")
            Return False
        ElseIf line = "SHUTDOWN" Then
            client.Send("BYE")
            client.CloseAfterQueuedAsync().ContinueWith(Sub(t) Shutdown.TrySetResult())   ' BYE first, then everything closes
            Return False
        Else
            client.Send("ERR")
        End If
        Return True
    End Function

    Private Sub Leave(client As Client)
        Dim room = client.Room
        If room Is Nothing Then Return
        Dim members = Rooms(room)
        SyncLock members
            members.Remove(client)
        End SyncLock
        client.Room = Nothing
    End Sub

    ' 1-32 characters of A-Z a-z 0-9 _ -
    Private Function IsName(s As String) As Boolean
        Return s.Length >= 1 AndAlso s.Length <= 32 AndAlso
               s.All(Function(ch) (ch >= "A"c AndAlso ch <= "Z"c) OrElse (ch >= "a"c AndAlso ch <= "z"c) OrElse
                                  (ch >= "0"c AndAlso ch <= "9"c) OrElse ch = "_"c OrElse ch = "-"c)
    End Function
End Module
