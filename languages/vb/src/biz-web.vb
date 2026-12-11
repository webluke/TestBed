' Task: biz-web - server-rendered customer records web app: a paged list, an edit form, form posts
' with validation, 303 after a save, 422 with the error list after a failed one.
'
' Approach: ASP.NET Core minimal APIs on Kestrel, the web stack that ships with the .NET SDK
' (shared framework Microsoft.AspNetCore.App, referenced in Bench.vbproj for this task only). Pages
' are built with a StringBuilder and WebUtility.HtmlEncode for every value from the data (it writes
' &lt; &gt; &amp; &quot; &#39;, plus numeric references for U+00A0-U+00FF and characters outside
' the BMP). Form bodies are decoded by HttpRequest.ReadFormAsync (application/x-www-form-urlencoded:
' "+" -> space, %XX -> UTF-8 bytes). Customers are immutable objects in an array indexed by id - 1;
' a save replaces the element (an atomic reference write, published with Volatile.Write), so a page
' renders from consistent records without locking.
'
' VB.NET notes: the endpoints are plain RequestDelegates (Async Functions taking the HttpContext,
' attached with AddressOf): C#'s minimal-API parameter binding comes from the request delegate
' source generator, which only runs on C#. Every response body is written as UTF-8 bytes with an
' explicit Content-Length. When a query or form key is repeated, the last value wins (StringValues
' keeps them all; its ToString would join them with commas). ASP.NET Core routing ignores case and a
' trailing "/"; the spec matches paths exactly, so a small middleware sends such paths to the 404
' handler, and UseStatusCodePages turns every empty 404 or 405 into "Not Found". GET /shutdown
' answers "bye" and stops the host once the response has completed; Main returns 0.
Imports System.Globalization
Imports System.IO
Imports System.Net
Imports System.Text
Imports System.Text.Json
Imports System.Threading
Imports Microsoft.AspNetCore.Builder
Imports Microsoft.AspNetCore.Diagnostics
Imports Microsoft.AspNetCore.Hosting
Imports Microsoft.AspNetCore.Http
Imports Microsoft.Extensions.Hosting
Imports Microsoft.Extensions.Logging
Imports Microsoft.Extensions.Primitives

Module Program
    Private Const PageSize As Integer = 50
    Private Const Html As String = "text/html; charset=utf-8"

    Private NotInheritable Class Customer
        Public ReadOnly Id As Integer, Name As String, Email As String, Phone As String, CreditLimit As Integer, Active As Boolean, Notes As String

        Public Sub New(id As Integer, name As String, email As String, phone As String, creditLimit As Integer, active As Boolean, notes As String)
            Me.Id = id
            Me.Name = name
            Me.Email = email
            Me.Phone = phone
            Me.CreditLimit = creditLimit
            Me.Active = active
            Me.Notes = notes
        End Sub
    End Class

    ''' <summary>The six editable values as text, as shown in (or submitted from) the edit form.</summary>
    Private Structure FormValues
        Public Name As String, Email As String, Phone As String, CreditLimit As String, Active As Boolean, Notes As String

        Public Shared Function [Of](c As Customer) As FormValues
            Return New FormValues With {.Name = c.Name, .Email = c.Email, .Phone = c.Phone,
                                        .CreditLimit = c.CreditLimit.ToString(CultureInfo.InvariantCulture), .Active = c.Active, .Notes = c.Notes}
        End Function
    End Structure

    Private customers As Customer()
    Private pages As Integer
    Private lifetime As IHostApplicationLifetime

    Function Main(args As String()) As Integer
        Dim port = Integer.Parse(args(0), CultureInfo.InvariantCulture)
        Using doc = JsonDocument.Parse(File.ReadAllBytes(args(1)))
            customers = doc.RootElement.GetProperty("customers").EnumerateArray().Select(
                Function(c) New Customer(c.GetProperty("id").GetInt32(), c.GetProperty("name").GetString(), c.GetProperty("email").GetString(),
                                         c.GetProperty("phone").GetString(), c.GetProperty("credit_limit").GetInt32(),
                                         c.GetProperty("active").GetBoolean(), c.GetProperty("notes").GetString())).ToArray()
        End Using
        pages = (customers.Length + PageSize - 1) \ PageSize

        Dim builder = WebApplication.CreateSlimBuilder(args)
        builder.Logging.ClearProviders()
        builder.WebHost.ConfigureKestrel(Sub(k) k.Listen(IPAddress.Loopback, port))
        Dim app = builder.Build()
        lifetime = app.Lifetime

        app.Use(New Func(Of HttpContext, RequestDelegate, Task)(AddressOf ExactPaths))
        app.UseStatusCodePages(New Func(Of StatusCodeContext, Task)(AddressOf NotFoundPage))
        app.MapGet("/", AddressOf ListRoute)
        app.MapGet("/customers/{id}/edit", AddressOf EditRoute)
        app.MapPost("/customers/{id}", AddressOf SaveRoute)
        app.MapGet("/shutdown", AddressOf ShutdownRoute)
        app.Run()
        Return 0
    End Function

    ' Exact path matching: all literal segments are lower case and ids are digits.
    Private Function ExactPaths(context As HttpContext, nextStep As RequestDelegate) As Task
        Dim path = If(context.Request.Path.Value, "")
        If path.Length > 1 AndAlso (path.EndsWith("/"c) OrElse path.Any(Function(ch) ch >= "A"c AndAlso ch <= "Z"c)) Then
            context.SetEndpoint(Nothing)
        End If
        Return nextStep(context)
    End Function

    ' Everything else (unknown route, other method, empty 404 from a handler): 404 text/plain.
    Private Function NotFoundPage(context As StatusCodeContext) As Task
        Return Reply(context.HttpContext.Response, 404, "text/plain", "Not Found")
    End Function

    Private Function ListRoute(context As HttpContext) As Task
        Dim page = Digits(LastValue(context.Request.Query("page"), "1"))
        If page < 1 OrElse page > pages Then Return NotFound(context)
        Return Reply(context.Response, 200, Html, ListPage(CInt(page)))
    End Function

    Private Function EditRoute(context As HttpContext) As Task
        Dim c = Find(context)
        If c Is Nothing Then Return NotFound(context)
        Dim saved = LastValue(context.Request.Query("saved"), "") = "1"
        Return Reply(context.Response, 200, Html, EditPage(c.Id, FormValues.Of(c), saved, New List(Of String)()))
    End Function

    Private Async Function SaveRoute(context As HttpContext) As Task
        Dim current = Find(context)
        If current Is Nothing Then
            Await NotFound(context)
            Return
        End If
        Dim form = Await context.Request.ReadFormAsync()
        Dim v As New FormValues With {
            .Name = LastValue(form("name"), ""), .Email = LastValue(form("email"), ""), .Phone = LastValue(form("phone"), ""),
            .CreditLimit = LastValue(form("credit_limit"), ""), .Active = form.ContainsKey("active"), .Notes = LastValue(form("notes"), "")}
        Dim errors = Validate(v)
        If errors.Count > 0 Then
            Await Reply(context.Response, 422, Html, EditPage(current.Id, v, False, errors))
            Return
        End If
        Volatile.Write(customers(current.Id - 1),
                       New Customer(current.Id, v.Name, v.Email, v.Phone, Integer.Parse(v.CreditLimit, CultureInfo.InvariantCulture), v.Active, v.Notes))
        context.Response.StatusCode = StatusCodes.Status303SeeOther
        context.Response.Headers.Location = $"/customers/{current.Id}/edit?saved=1"
        context.Response.ContentLength = 0
    End Function

    Private Function ShutdownRoute(context As HttpContext) As Task
        context.Response.OnCompleted(Function()
                                         lifetime.StopApplication()
                                         Return Task.CompletedTask
                                     End Function)
        Return Reply(context.Response, 200, "text/plain", "bye")
    End Function

    Private Function Reply(response As HttpResponse, status As Integer, contentType As String, body As String) As Task
        Dim bytes = Encoding.UTF8.GetBytes(body)
        response.StatusCode = status
        response.ContentType = contentType
        response.ContentLength = bytes.Length
        Return response.Body.WriteAsync(bytes, 0, bytes.Length)
    End Function

    ' An empty 404: UseStatusCodePages writes the "Not Found" body.
    Private Function NotFound(context As HttpContext) As Task
        context.Response.StatusCode = StatusCodes.Status404NotFound
        Return Task.CompletedTask
    End Function

    ' The last of a key's values (a repeated key's last value wins), or the default if there is none.
    Private Function LastValue(values As StringValues, fallback As String) As String
        Return If(values.Count = 0, fallback, values(values.Count - 1))
    End Function

    ' The customer with the route's id, or Nothing (not digits, or no such id -> 404).
    Private Function Find(context As HttpContext) As Customer
        Dim n = Digits(CStr(context.Request.RouteValues("id")))
        Return If(n >= 1 AndAlso n <= customers.Length, Volatile.Read(customers(CInt(n) - 1)), Nothing)
    End Function

    ' Decimal digits only (no sign, no spaces, 1 to 18 of them), else -1.
    Private Function Digits(text As String) As Long
        If text Is Nothing OrElse text.Length = 0 OrElse text.Length > 18 OrElse text.Any(Function(ch) ch < "0"c OrElse ch > "9"c) Then Return -1
        Return Long.Parse(text, CultureInfo.InvariantCulture)
    End Function

    Private Function ListPage(page As Integer) As String
        Dim sb As New StringBuilder("<!DOCTYPE html>" & vbLf & "<html><head><meta charset=""utf-8""><title>Customers</title></head><body>" & vbLf & "<h1>Customers</h1>" & vbLf)
        sb.Append($"<table data-page=""{page}"" data-pages=""{pages}"" data-total=""{customers.Length}"">{vbLf}")
        sb.Append("<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>" & vbLf)
        For i = (page - 1) * PageSize To Math.Min(page * PageSize, customers.Length) - 1
            Dim c = Volatile.Read(customers(i))
            sb.Append($"<tr data-id=""{c.Id}""><td data-field=""name"">{E(c.Name)}</td><td data-field=""email"">{E(c.Email)}</td>")
            sb.Append($"<td data-field=""credit_limit"">{c.CreditLimit}</td><td data-field=""active"">{If(c.Active, "yes", "no")}</td>")
            sb.Append($"<td><a href=""/customers/{c.Id}/edit"">Edit</a></td></tr>{vbLf}")
        Next
        sb.Append("</table>" & vbLf & "<p>")
        If page > 1 Then sb.Append($"<a href=""/?page={page - 1}"">Previous</a> ")
        If page < pages Then sb.Append($"<a href=""/?page={page + 1}"">Next</a>")
        sb.Append("</p>" & vbLf & "</body></html>" & vbLf)
        Return sb.ToString()
    End Function

    Private Function EditPage(id As Integer, v As FormValues, saved As Boolean, errors As List(Of String)) As String
        Dim sb As New StringBuilder($"<!DOCTYPE html>{vbLf}<html><head><meta charset=""utf-8""><title>Customer {id}</title></head><body>{vbLf}<h1>Customer {id}</h1>{vbLf}")
        If saved Then sb.Append("<p data-saved=""1"">Saved</p>" & vbLf)
        If errors.Count > 0 Then
            sb.Append($"<ul data-errors=""{errors.Count}"">{vbLf}")
            For Each field In errors
                sb.Append($"<li data-error=""{field}"">{ErrorText(field)}</li>{vbLf}")
            Next
            sb.Append("</ul>" & vbLf)
        End If
        sb.Append($"<form method=""post"" action=""/customers/{id}"">{vbLf}")
        sb.Append($"<label>Name <input type=""text"" name=""name"" value=""{E(v.Name)}""></label><br>{vbLf}")
        sb.Append($"<label>Email <input type=""text"" name=""email"" value=""{E(v.Email)}""></label><br>{vbLf}")
        sb.Append($"<label>Phone <input type=""text"" name=""phone"" value=""{E(v.Phone)}""></label><br>{vbLf}")
        sb.Append($"<label>Credit limit <input type=""text"" name=""credit_limit"" value=""{E(v.CreditLimit)}""></label><br>{vbLf}")
        sb.Append(If(v.Active, "<label><input type=""checkbox"" name=""active"" value=""1"" checked> Active</label><br>",
                               "<label><input type=""checkbox"" name=""active"" value=""1""> Active</label><br>") & vbLf)
        sb.Append($"<label>Notes <textarea name=""notes"">{E(v.Notes)}</textarea></label><br>{vbLf}")
        sb.Append("<button type=""submit"">Save</button>" & vbLf & "</form>" & vbLf & "<p><a href=""/"">Back to the list</a></p>" & vbLf & "</body></html>" & vbLf)
        Return sb.ToString()
    End Function

    Private Function ErrorText(field As String) As String
        Select Case field
            Case "name" : Return "Name must be 1 to 100 characters."
            Case "email" : Return "Email must look like name@example.com."
            Case Else : Return "Credit limit must be a whole number from 0 to 1000000."
        End Select
    End Function

    Private Function E(text As String) As String
        Return WebUtility.HtmlEncode(text)
    End Function

    ' The shared validation rules (biz-desktop README); returns the failing fields in order.
    Private Function Validate(v As FormValues) As List(Of String)
        Dim errors As New List(Of String)()
        Dim codePoints = v.Name.EnumerateRunes().Count()
        If codePoints < 1 OrElse codePoints > 100 Then errors.Add("name")
        Dim at = v.Email.IndexOf("@"c)
        Dim domain = If(at < 0, "", v.Email.Substring(at + 1))
        If Not (at > 0 AndAlso v.Email.LastIndexOf("@"c) = at AndAlso domain.Length >= 3 AndAlso domain.Substring(1, domain.Length - 2).Contains("."c)) Then
            errors.Add("email")
        End If
        Dim limit = If(v.CreditLimit.Length <= 7, Digits(v.CreditLimit), -1)
        If limit < 0 OrElse limit > 1_000_000 Then errors.Add("credit_limit")
        Return errors
    End Function
End Module
