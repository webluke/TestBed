' Task: http - minimal HTTP server on 127.0.0.1:<port> using System.Net.HttpListener.
'
' Approach: HttpListener is the highest-level HTTP server in the base .NET framework (ASP.NET Core
' is a separate shared framework, so it is not used). The main thread accepts requests with
' GetContext() and hands each one to the thread pool, so several requests are served concurrently.
' /shutdown answers "bye" and then stops the listener; the blocked GetContext() call fails, the
' accept loop ends and Main returns, so the process exits with code 0.
'
' VB.NET notes: VB has no Async Sub Main, so the accept loop is synchronous. On Windows HttpListener
' wraps the kernel's HTTP.sys driver; on Linux/macOS it is managed code over System.Net.Sockets.
' The literal prefix http://127.0.0.1:<port>/ needs no admin rights on Windows (wildcard prefixes do).
Imports System.Globalization
Imports System.Net
Imports System.Text
Imports System.Threading.Tasks

Module Program
    Private ReadOnly Listener As New HttpListener()

    Sub Main(args As String())
        Dim port = Integer.Parse(args(0), CultureInfo.InvariantCulture)
        Listener.Prefixes.Add($"http://127.0.0.1:{port}/")
        Listener.Start()
        Try
            Do
                Dim context = Listener.GetContext()
                Task.Run(Sub() Handle(context))
            Loop
        Catch e As Exception When Not Listener.IsListening
            ' Stop() was called by the /shutdown handler: this ends the accept loop.
        End Try
        Listener.Close()
    End Sub

    Private Sub Handle(context As HttpListenerContext)
        Try
            Dim path = If(context.Request.Url?.AbsolutePath, "/")
            Select Case path
                Case "/"
                    Reply(context.Response, 200, "text/plain", Encoding.ASCII.GetBytes("Hello, World!"))
                Case "/json"
                    Dim n As Integer
                    If Not Integer.TryParse(context.Request.QueryString("n"), NumberStyles.None,
                                            CultureInfo.InvariantCulture, n) Then n = 0
                    Reply(context.Response, 200, "application/json", JsonBody(n))
                Case "/shutdown"
                    Reply(context.Response, 200, "text/plain", Encoding.ASCII.GetBytes("bye"))
                    Listener.Stop()
                Case Else
                    Reply(context.Response, 404, "text/plain", Encoding.ASCII.GetBytes("Not Found"))
            End Select
        Catch e As HttpListenerException
            Console.Error.WriteLine($"http: {e.Message}")       ' client went away; keep serving
        End Try
    End Sub

    Private Sub Reply(response As HttpListenerResponse, status As Integer, contentType As String, body As Byte())
        response.StatusCode = status
        response.ContentType = contentType
        response.KeepAlive = False
        response.Close(body, willBlock:=True)     ' sets Content-Length and writes the body
    End Sub

    ''' <summary>{"n":K,"sum":S,"items":[{"id":0,"sq":0},...]} with S = sum of i*i for i &lt; K.</summary>
    Private Function JsonBody(n As Integer) As Byte()
        Dim sum As Long = 0
        Dim items As New StringBuilder()
        For i = 0 To n - 1
            Dim sq = CLng(i) * i
            sum += sq
            If i > 0 Then items.Append(","c)
            items.Append("{""id"":").Append(i).Append(",""sq"":").Append(sq).Append("}"c)
        Next
        Return Encoding.UTF8.GetBytes($"{{""n"":{n},""sum"":{sum},""items"":[{items}]}}")
    End Function
End Module
