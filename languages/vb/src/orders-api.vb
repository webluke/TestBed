' Task: orders-api - JSON REST service for orders with an append-only journal that is replayed on
' start-up (create, read, list per customer, status workflow new -> paid -> shipped / cancelled).
'
' Approach: ASP.NET Core minimal APIs on Kestrel, the web stack that ships with the .NET SDK
' (shared framework Microsoft.AspNetCore.App, referenced in Bench.vbproj for this task only).
' All state (orders by id, order lists per customer, the next id) and the journal are guarded by
' one lock (SyncLock): a change takes the id, updates memory, appends its journal line and flushes
' it to the OS (FileStream.Flush(), no fsync) before the response is written, so the journal order
' equals the order the changes were applied in. Request bodies are parsed with JsonDocument, so the
' strict checks of the spec ("2" is an integer, "2.0" and "2e0" are not) can be made on the raw
' tokens; responses and journal lines are written with Utf8JsonWriter, field by field in the
' spec's order, while the lock is held (a consistent snapshot).
'
' VB.NET notes: the endpoints are plain RequestDelegates (Async Functions taking the HttpContext,
' attached with AddressOf): C#'s minimal-API parameter binding and its source-generated JSON
' serializer both come from source generators that only run on C#, so VB reads with JsonDocument
' and writes with Utf8JsonWriter. Route ids are taken from RouteValues and checked as decimal
' digits ("anything else is 404"). Requests that match no route, or a route with another method
' (405 in ASP.NET Core), get the spec's 404 JSON through UseStatusCodePages; a small middleware
' turns paths that ASP.NET Core would match loosely (other case, trailing "/") into 404s.
' GET /shutdown answers "bye" and stops the host once the response has completed; Main returns 0.
Imports System.Globalization
Imports System.IO
Imports System.Net
Imports System.Text
Imports System.Text.Json
Imports Microsoft.AspNetCore.Builder
Imports Microsoft.AspNetCore.Diagnostics
Imports Microsoft.AspNetCore.Hosting
Imports Microsoft.AspNetCore.Http
Imports Microsoft.Extensions.Hosting
Imports Microsoft.Extensions.Logging
Imports Microsoft.Extensions.Primitives

Public Structure OrderLine
    Public Sku As String, Qty As Integer
End Structure

Public NotInheritable Class Order
    Public ReadOnly Id As Long, CustomerId As Long, Lines As List(Of OrderLine)
    Public Status As String

    Public Sub New(id As Long, customerId As Long, status As String, lines As List(Of OrderLine))
        Me.Id = id
        Me.CustomerId = customerId
        Me.Status = status
        Me.Lines = lines
    End Sub

    ''' <summary>{"id":..,"customer_id":..,"status":..,"lines":[{"sku":..,"qty":..}],"total_qty":..}</summary>
    Public Sub WriteTo(w As Utf8JsonWriter)
        w.WriteStartObject()
        w.WriteNumber("id", Id)
        w.WriteNumber("customer_id", CustomerId)
        w.WriteString("status", Status)
        w.WriteStartArray("lines")
        For Each l In Lines
            w.WriteStartObject()
            w.WriteString("sku", l.Sku)
            w.WriteNumber("qty", l.Qty)
            w.WriteEndObject()
        Next
        w.WriteEndArray()
        w.WriteNumber("total_qty", Lines.Sum(Function(l) l.Qty))
        w.WriteEndObject()
    End Sub
End Class

''' <summary>Orders in memory plus the journal; every member takes the one lock.</summary>
Public NotInheritable Class OrderStore
    Implements IDisposable

    Private ReadOnly gate As New Object()
    Private ReadOnly customers As New HashSet(Of Long)()
    Private ReadOnly orders As New List(Of Order)()                          ' orders(id - 1)
    Private ReadOnly byCustomer As New Dictionary(Of Long, List(Of Order))() ' ascending id
    Private ReadOnly journal As FileStream

    Public Sub New(customersPath As String, journalPath As String)
        Using doc = JsonDocument.Parse(File.ReadAllBytes(customersPath))
            For Each c In doc.RootElement.GetProperty("customers").EnumerateArray()
                customers.Add(c.GetProperty("id").GetInt64())
            Next
        End Using
        If File.Exists(journalPath) Then Replay(journalPath)
        journal = New FileStream(journalPath, FileMode.Append, FileAccess.Write, FileShare.Read, 4096)
    End Sub

    ' Applies every complete line of the journal (a last line without "\n" is ignored).
    Private Sub Replay(path As String)
        Dim text = File.ReadAllText(path, Encoding.UTF8)
        For Each line In text.Substring(0, text.LastIndexOf(ControlChars.Lf) + 1).Split(ControlChars.Lf)
            If line.Length = 0 Then Continue For
            Using doc = JsonDocument.Parse(line)
                Dim root = doc.RootElement
                If root.GetProperty("op").GetString() = "create" Then
                    Dim o = root.GetProperty("order")
                    Dim lines = o.GetProperty("lines").EnumerateArray().Select(
                        Function(l) New OrderLine With {.Sku = l.GetProperty("sku").GetString(), .Qty = l.GetProperty("qty").GetInt32()}).ToList()
                    Add(New Order(o.GetProperty("id").GetInt64(), o.GetProperty("customer_id").GetInt64(), o.GetProperty("status").GetString(), lines))
                Else
                    orders(CInt(root.GetProperty("id").GetInt64()) - 1).Status = root.GetProperty("status").GetString()
                End If
            End Using
        Next
    End Sub

    Private Sub Add(order As Order)
        orders.Add(order)
        Dim list As List(Of Order) = Nothing
        If Not byCustomer.TryGetValue(order.CustomerId, list) Then
            list = New List(Of Order)()
            byCustomer(order.CustomerId) = list
        End If
        list.Add(order)
    End Sub

    ' One journal line, flushed to the OS (no fsync). The caller holds the lock.
    Private Sub Append(write As Action(Of Utf8JsonWriter))
        Dim line = Program.ToJson(write)
        journal.Write(line, 0, line.Length)
        journal.WriteByte(10)
        journal.Flush()
    End Sub

    Public Function HasCustomer(id As Long) As Boolean
        Return customers.Contains(id)
    End Function

    Public Function Exists(id As Long) As Boolean
        SyncLock gate
            Return id >= 1 AndAlso id <= orders.Count
        End SyncLock
    End Function

    ''' <summary>The order's JSON, or Nothing.</summary>
    Public Function Json(id As Long) As Byte()
        SyncLock gate
            If id < 1 OrElse id > orders.Count Then Return Nothing
            Return Program.ToJson(AddressOf orders(CInt(id) - 1).WriteTo)
        End SyncLock
    End Function

    ''' <summary>{"customer_id":..,"orders":[...]} with at most limit orders, highest id first.</summary>
    Public Function LatestJson(customerId As Long, limit As Integer) As Byte()
        SyncLock gate
            Dim list As List(Of Order) = Nothing
            byCustomer.TryGetValue(customerId, list)
            Return Program.ToJson(
                Sub(w)
                    w.WriteStartObject()
                    w.WriteNumber("customer_id", customerId)
                    w.WriteStartArray("orders")
                    If list IsNot Nothing Then
                        Dim i = list.Count - 1
                        Do While i >= 0 AndAlso list.Count - 1 - i < limit
                            list(i).WriteTo(w)
                            i -= 1
                        Loop
                    End If
                    w.WriteEndArray()
                    w.WriteEndObject()
                End Sub)
        End SyncLock
    End Function

    ''' <summary>Creates the order; returns its id and JSON.</summary>
    Public Function Create(customerId As Long, lines As List(Of OrderLine)) As (Id As Long, Json As Byte())
        SyncLock gate
            Dim order As New Order(orders.Count + 1, customerId, "new", lines)
            Add(order)
            Append(Sub(w)
                       w.WriteStartObject()
                       w.WriteString("op", "create")
                       w.WritePropertyName("order")
                       order.WriteTo(w)
                       w.WriteEndObject()
                   End Sub)
            Return (order.Id, Program.ToJson(AddressOf order.WriteTo))
        End SyncLock
    End Function

    ''' <summary>Applies an allowed transition and returns the order's JSON; Nothing for an invalid one.</summary>
    Public Function SetStatus(id As Long, status As String) As Byte()
        SyncLock gate
            Dim order = orders(CInt(id) - 1)
            Dim transition = order.Status & ">" & status
            If transition <> "new>paid" AndAlso transition <> "paid>shipped" AndAlso transition <> "new>cancelled" Then Return Nothing
            order.Status = status
            Append(Sub(w)
                       w.WriteStartObject()
                       w.WriteString("op", "status")
                       w.WriteNumber("id", id)
                       w.WriteString("status", status)
                       w.WriteEndObject()
                   End Sub)
            Return Program.ToJson(AddressOf order.WriteTo)
        End SyncLock
    End Function

    Public Sub Dispose() Implements IDisposable.Dispose
        journal.Dispose()
    End Sub
End Class

Module Program
    Private ReadOnly Statuses As String() = {"new", "paid", "shipped", "cancelled"}
    Private store As OrderStore
    Private lifetime As IHostApplicationLifetime

    Function Main(args As String()) As Integer
        Dim port = Integer.Parse(args(0), CultureInfo.InvariantCulture)
        store = New OrderStore(args(1), args(2))

        Dim builder = WebApplication.CreateSlimBuilder(args)
        builder.Logging.ClearProviders()
        builder.WebHost.ConfigureKestrel(Sub(k) k.Listen(IPAddress.Loopback, port))
        Dim app = builder.Build()
        lifetime = app.Lifetime

        app.Use(New Func(Of HttpContext, RequestDelegate, Task)(AddressOf ExactPaths))
        app.UseStatusCodePages(New Func(Of StatusCodeContext, Task)(AddressOf NotFoundJson))
        app.MapPost("/orders", AddressOf CreateRoute)
        app.MapGet("/orders/{id}", AddressOf GetRoute)
        app.MapGet("/customers/{id}/orders", AddressOf ListRoute)
        app.MapMethods("/orders/{id}", {"PATCH"}, AddressOf PatchRoute)
        app.MapGet("/shutdown", AddressOf ShutdownRoute)
        app.Run()
        store.Dispose()
        Return 0
    End Function

    ''' <summary>Runs a writer callback and returns the UTF-8 JSON it wrote.</summary>
    Public Function ToJson(write As Action(Of Utf8JsonWriter)) As Byte()
        Using buffer As New MemoryStream()
            Using w As New Utf8JsonWriter(buffer)
                write(w)
            End Using
            Return buffer.ToArray()
        End Using
    End Function

    ' ASP.NET Core routing ignores case and a trailing "/"; the spec matches paths exactly. All
    ' literal segments here are lower case and ids are digits, so such a path can only be a 404.
    Private Function ExactPaths(context As HttpContext, nextStep As RequestDelegate) As Task
        Dim path = If(context.Request.Path.Value, "")
        If path.Length > 1 AndAlso (path.EndsWith("/"c) OrElse path.Any(Function(ch) ch >= "A"c AndAlso ch <= "Z"c)) Then
            context.SetEndpoint(Nothing)
        End If
        Return nextStep(context)
    End Function

    ' No route, or a route with another method: 404 {"error":"not_found"}.
    Private Function NotFoundJson(context As StatusCodeContext) As Task
        Return ErrorReply(context.HttpContext.Response, 404, "not_found")
    End Function

    Private Function Reply(response As HttpResponse, status As Integer, json As Byte()) As Task
        response.StatusCode = status
        response.ContentType = "application/json"
        response.ContentLength = json.Length
        Return response.Body.WriteAsync(json, 0, json.Length)
    End Function

    Private Function ErrorReply(response As HttpResponse, status As Integer, code As String) As Task
        Return Reply(response, status, Encoding.UTF8.GetBytes($"{{""error"":""{code}""}}"))
    End Function

    ' A path id: decimal digits only (no sign, no spaces, 1 to 18 of them), else -1 (-> 404).
    Private Function PathId(context As HttpContext) As Long
        Dim text = CStr(context.Request.RouteValues("id"))
        If text Is Nothing OrElse text.Length = 0 OrElse text.Length > 18 OrElse text.Any(Function(ch) ch < "0"c OrElse ch > "9"c) Then Return -1
        Return Long.Parse(text, CultureInfo.InvariantCulture)
    End Function

    ' POST /orders: checks in the spec's order, the first failure decides the answer.
    Private Async Function CreateRoute(context As HttpContext) As Task
        Dim doc As JsonDocument = Nothing
        Try
            doc = Await JsonDocument.ParseAsync(context.Request.Body)
        Catch e As JsonException
            ' not JSON: answered below (VB allows no Await inside Catch)
        End Try
        If doc Is Nothing Then
            Await ErrorReply(context.Response, 400, "bad_request")
            Return
        End If
        Dim code As String = Nothing, status = 0
        Dim customerId As Long
        Dim lines As New List(Of OrderLine)()
        Using doc
            Dim root = doc.RootElement
            Dim cidEl, linesEl As JsonElement
            If root.ValueKind <> JsonValueKind.Object OrElse
               Not root.TryGetProperty("customer_id", cidEl) OrElse Not IsInteger(cidEl) OrElse
               Not root.TryGetProperty("lines", linesEl) OrElse linesEl.ValueKind <> JsonValueKind.Array OrElse
               linesEl.EnumerateArray().Any(AddressOf IsBadLine) Then
                code = "bad_request" : status = 400
            ElseIf Not cidEl.TryGetInt64(customerId) OrElse Not store.HasCustomer(customerId) Then
                code = "unknown_customer" : status = 422
            ElseIf linesEl.GetArrayLength() < 1 OrElse linesEl.GetArrayLength() > 50 Then
                code = "invalid_lines" : status = 422
            Else
                For Each line In linesEl.EnumerateArray()
                    Dim sku = line.GetProperty("sku").GetString()
                    Dim qty As Long
                    If Not IsSku(sku) Then
                        code = "invalid_sku" : status = 422
                        Exit For
                    End If
                    If Not line.GetProperty("qty").TryGetInt64(qty) OrElse qty < 1 OrElse qty > 999 Then
                        code = "invalid_qty" : status = 422
                        Exit For
                    End If
                    lines.Add(New OrderLine With {.Sku = sku, .Qty = CInt(qty)})
                Next
            End If
        End Using
        If code IsNot Nothing Then
            Await ErrorReply(context.Response, status, code)
            Return
        End If
        Dim created = store.Create(customerId, lines)
        context.Response.Headers.Location = $"/orders/{created.Id}"
        Await Reply(context.Response, 201, created.Json)
    End Function

    ' A line that is not an object, or whose sku is not a string or qty not an integer.
    Private Function IsBadLine(line As JsonElement) As Boolean
        Dim sku, qty As JsonElement
        Return line.ValueKind <> JsonValueKind.Object OrElse
               Not line.TryGetProperty("sku", sku) OrElse sku.ValueKind <> JsonValueKind.String OrElse
               Not line.TryGetProperty("qty", qty) OrElse Not IsInteger(qty)
    End Function

    Private Function GetRoute(context As HttpContext) As Task
        Dim json = store.Json(PathId(context))
        If json Is Nothing Then Return ErrorReply(context.Response, 404, "not_found")
        Return Reply(context.Response, 200, json)
    End Function

    ' GET /customers/<id>/orders?limit=N: unknown customer (404) before a bad limit (400).
    Private Function ListRoute(context As HttpContext) As Task
        Dim cid = PathId(context)
        If cid < 0 OrElse Not store.HasCustomer(cid) Then Return ErrorReply(context.Response, 404, "not_found")
        Dim values = context.Request.Query("limit")
        Dim text = If(values.Count = 0, "10", values(values.Count - 1))   ' a repeated key's last value wins
        Dim limit As Integer
        If Not Integer.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, limit) OrElse limit < 1 OrElse limit > 100 Then
            Return ErrorReply(context.Response, 400, "bad_request")
        End If
        Return Reply(context.Response, 200, store.LatestJson(cid, limit))
    End Function

    ' PATCH /orders/<id>: unknown order (404) before the body (400), then the transition (409).
    Private Async Function PatchRoute(context As HttpContext) As Task
        Dim id = PathId(context)
        If id < 0 OrElse Not store.Exists(id) Then
            Await ErrorReply(context.Response, 404, "not_found")
            Return
        End If
        Dim status As String = Nothing
        Try
            Using doc = Await JsonDocument.ParseAsync(context.Request.Body)
                Dim s As JsonElement
                If doc.RootElement.ValueKind = JsonValueKind.Object AndAlso doc.RootElement.TryGetProperty("status", s) AndAlso
                   s.ValueKind = JsonValueKind.String Then status = s.GetString()
            End Using
        Catch e As JsonException
            ' not JSON: bad_request below
        End Try
        If status Is Nothing OrElse Not Statuses.Contains(status) Then
            Await ErrorReply(context.Response, 400, "bad_request")
            Return
        End If
        Dim json = store.SetStatus(id, status)
        If json Is Nothing Then
            Await ErrorReply(context.Response, 409, "invalid_transition")
        Else
            Await Reply(context.Response, 200, json)
        End If
    End Function

    Private Function ShutdownRoute(context As HttpContext) As Task
        context.Response.OnCompleted(Function()
                                         lifetime.StopApplication()
                                         Return Task.CompletedTask
                                     End Function)
        Dim bye = Encoding.ASCII.GetBytes("bye")
        context.Response.ContentType = "text/plain"
        context.Response.ContentLength = bye.Length
        Return context.Response.Body.WriteAsync(bye, 0, bye.Length)
    End Function

    ' A JSON number written without fraction or exponent.
    Private Function IsInteger(e As JsonElement) As Boolean
        Return e.ValueKind = JsonValueKind.Number AndAlso e.GetRawText().IndexOfAny({"."c, "e"c, "E"c}) < 0
    End Function

    ' ^[A-Z]{3}-[0-9]{4}$, ASCII only.
    Private Function IsSku(s As String) As Boolean
        Return s.Length = 8 AndAlso s(3) = "-"c AndAlso
               s.Substring(0, 3).All(Function(ch) ch >= "A"c AndAlso ch <= "Z"c) AndAlso
               s.Substring(4).All(Function(ch) ch >= "0"c AndAlso ch <= "9"c)
    End Function
End Module
