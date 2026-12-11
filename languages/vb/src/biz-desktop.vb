' Task: biz-desktop - a customer records desktop client: load the customers from the records
' server, show them in a list and an edit form, validate and save two edits (customer A over the
' HTTP client API, customer B over a hand-written HTTP/1.1 exchange on a raw TCP socket), then read
' the widgets back and print them.
'
' Approach: Windows Forms (GUI tier 2: the platform toolkit as the .NET SDK exposes it): a Form
' "Customers" with a ListBox and an edit form (Label, TextBoxes, CheckBox, multi-line TextBox, Save
' button). The customer list is loaded with HttpClient before the window opens. The scripted edits
' run in an Async Shown handler, after Refresh() + Application.DoEvents() (first paint, as in
' ui-window); WinForms' SynchronizationContext brings every Await back to the UI thread, so the
' widgets are only touched there. Every value is set into its widget and read back from it before
' it is validated and saved. The Save button's Click handler saves the selected customer with
' HttpClient (the scripted flow calls the save functions directly).
'
' VB.NET notes: HttpClient (System.Net.Http) for A; Socket/NetworkStream with a request written by
' hand for B. JSON: JsonDocument to read and Utf8JsonWriter to write the PUT body field by field
' (C#'s source-generated serializer is C#-only); Utf8JsonWriter escapes non-ASCII as \uXXXX, which
' the wire contract allows. The WinForms multi-line TextBox uses "\r\n", so notes are converted on
' the way in and out. The window is a class that Inherits Form; handlers are attached with
' AddHandler. WinForms exists on Windows only and needs an STA thread (<STAThread> Main); the
' program stays a console-subsystem exe so stdout reaches the harness.
Imports System.Drawing
Imports System.Globalization
Imports System.IO
Imports System.Net.Http
Imports System.Net.Sockets
Imports System.Text
Imports System.Text.Json
Imports System.Windows.Forms

''' <summary>The id label and the six form values as read from the widgets (credit limit as text).</summary>
Public Structure FormValues
    Public Id As Integer, Name As String, Email As String, Phone As String, CreditLimit As String, Active As Boolean, Notes As String

    ''' <summary>The PUT body: the seven fields in the contract's order.</summary>
    Public Function ToJson() As Byte()
        Using buffer As New MemoryStream()
            Using w As New Utf8JsonWriter(buffer)
                w.WriteStartObject()
                w.WriteNumber("id", Id)
                w.WriteString("name", Name)
                w.WriteString("email", Email)
                w.WriteString("phone", Phone)
                w.WriteNumber("credit_limit", Integer.Parse(CreditLimit, CultureInfo.InvariantCulture))
                w.WriteBoolean("active", Active)
                w.WriteString("notes", Notes)
                w.WriteEndObject()
            End Using
            Return buffer.ToArray()
        End Using
    End Function
End Structure

''' <summary>The window: a customer list and an edit form.</summary>
Public NotInheritable Class CustomersWindow
    Inherits Form

    Public ReadOnly List As New ListBox With {.Location = New Point(12, 12), .Size = New Size(300, 576), .IntegralHeight = False}
    Public ReadOnly IdLabel As New Label With {.Location = New Point(440, 16), .AutoSize = True}
    Private ReadOnly nameBox As New TextBox With {.Location = New Point(440, 48), .Width = 340}
    Private ReadOnly emailBox As New TextBox With {.Location = New Point(440, 80), .Width = 340}
    Private ReadOnly phoneBox As New TextBox With {.Location = New Point(440, 112), .Width = 340}
    Private ReadOnly creditBox As New TextBox With {.Location = New Point(440, 144), .Width = 340}
    Private ReadOnly activeBox As New CheckBox With {.Location = New Point(440, 176), .Text = "Active", .AutoSize = True}
    Private ReadOnly notesBox As New TextBox With {
        .Location = New Point(440, 208), .Size = New Size(340, 200),
        .Multiline = True, .AcceptsReturn = True, .AcceptsTab = True, .ScrollBars = ScrollBars.Vertical}
    Public ReadOnly SaveButton As New Button With {.Location = New Point(440, 424), .Text = "Save", .AutoSize = True}

    Public Sub New()
        Text = "Customers"
        ClientSize = New Size(800, 600)
        StartPosition = FormStartPosition.CenterScreen
        Dim captions = {"Id", "Name", "Email", "Phone", "Credit limit"}
        For i = 0 To captions.Length - 1
            Controls.Add(New Label With {.Text = captions(i), .Location = New Point(330, 16 + 32 * i), .AutoSize = True})
        Next
        Controls.Add(New Label With {.Text = "Notes", .Location = New Point(330, 208), .AutoSize = True})
        Controls.AddRange(New Control() {List, IdLabel, nameBox, emailBox, phoneBox, creditBox, activeBox, notesBox, SaveButton})
    End Sub

    Public Sub SelectCustomer(id As Integer)
        List.SelectedIndex = id - 1
        IdLabel.Text = id.ToString(CultureInfo.InvariantCulture)
    End Sub

    Public Sub Fill(c As JsonElement)
        nameBox.Text = c.GetProperty("name").GetString()
        emailBox.Text = c.GetProperty("email").GetString()
        phoneBox.Text = c.GetProperty("phone").GetString()
        creditBox.Text = c.GetProperty("credit_limit").GetInt32().ToString(CultureInfo.InvariantCulture)
        activeBox.Checked = c.GetProperty("active").GetBoolean()
        notesBox.Text = ToControl(c.GetProperty("notes").GetString())
    End Sub

    ''' <summary>Sets the widgets named in an edit object (text fields as strings, "active" as a boolean).</summary>
    Public Sub SetFields(edit As JsonElement)
        For Each field In edit.EnumerateObject()
            Select Case field.Name
                Case "name" : nameBox.Text = field.Value.GetString()
                Case "email" : emailBox.Text = field.Value.GetString()
                Case "phone" : phoneBox.Text = field.Value.GetString()
                Case "credit_limit" : creditBox.Text = field.Value.GetString()
                Case "active" : activeBox.Checked = field.Value.GetBoolean()
                Case "notes" : notesBox.Text = ToControl(field.Value.GetString())
            End Select
        Next
    End Sub

    Public Function ReadForm() As FormValues
        Return New FormValues With {
            .Id = Integer.Parse(IdLabel.Text, CultureInfo.InvariantCulture), .Name = nameBox.Text, .Email = emailBox.Text,
            .Phone = phoneBox.Text, .CreditLimit = creditBox.Text, .Active = activeBox.Checked, .Notes = FromControl(notesBox.Text)}
    End Function

    ' The multi-line Win32 edit control uses "\r\n" line ends.
    Private Shared Function ToControl(text As String) As String
        Return text.Replace(vbLf, vbCrLf)
    End Function

    Private Shared Function FromControl(text As String) As String
        Return text.Replace(vbCrLf, vbLf)
    End Function
End Class

Module Program
    Private port As Integer
    Private ReadOnly Http As New HttpClient()
    Private form As CustomersWindow

    <STAThread>
    Function Main(args As String()) As Integer
        Console.OutputEncoding = New UTF8Encoding(False)
        port = Integer.Parse(args(0), CultureInfo.InvariantCulture)
        Using edits = JsonDocument.Parse(File.ReadAllBytes(args(1)))
            ' 1. Load the customers with the HTTP client API.
            Using customers = JsonDocument.Parse(Http.GetByteArrayAsync(Url("/customers")).GetAwaiter().GetResult())
                Dim list = customers.RootElement.GetProperty("customers").EnumerateArray().ToList()

                ' 2. The window.
                Application.EnableVisualStyles()
                form = New CustomersWindow()
                form.List.BeginUpdate()
                form.List.Items.AddRange(list.Select(Function(c) CObj($"{c.GetProperty("id").GetInt32()} {c.GetProperty("name").GetString()}")).ToArray())
                form.List.EndUpdate()
                AddHandler form.SaveButton.Click,
                    Async Sub(sender, e)
                        If form.List.SelectedIndex >= 0 AndAlso Validate(form.ReadForm()).Count = 0 Then Await SaveWithHttpClient(form.ReadForm())
                    End Sub

                Dim exitCode = 1
                AddHandler form.Shown,
                    Async Sub(sender, e)
                        Try
                            form.Refresh()                    ' synchronous paint of the form and its children
                            Application.DoEvents()
                            Console.Out.Write(Await RunScript(list, edits.RootElement))
                            Console.Out.Flush()
                            exitCode = 0
                        Catch ex As Exception
                            Console.Error.WriteLine(ex)
                        End Try
                        CloseAfterHold(form)
                    End Sub
                Application.Run(form)
                Return exitCode
            End Using
        End Using
    End Function

    Private Async Function RunScript(customers As List(Of JsonElement), edits As JsonElement) As Task(Of String)
        ' 3. Customer A over the HTTP client API.
        Dim a = edits.GetProperty("a")
        Dim aId = a.GetProperty("id").GetInt32()
        form.SelectCustomer(aId)
        form.Fill(customers(aId - 1))
        form.SetFields(a.GetProperty("invalid"))
        Dim aErrors = Validate(form.ReadForm())
        form.SetFields(a.GetProperty("valid"))
        Dim aValues = form.ReadForm()
        If Validate(aValues).Count <> 0 Then Throw New InvalidOperationException("A's valid edit does not validate")
        Dim aStatus = Await SaveWithHttpClient(aValues)
        form.List.Items(aId - 1) = $"{aId} {aValues.Name}"

        ' 4. Customer B over a raw TCP socket.
        Dim b = edits.GetProperty("b")
        Dim bId = b.GetProperty("id").GetInt32()
        form.SelectCustomer(bId)
        Dim loaded = Await RawRequest("GET", $"/customers/{bId}", Nothing)
        Using record = JsonDocument.Parse(loaded.Body)
            form.Fill(record.RootElement)
        End Using
        form.SetFields(b.GetProperty("valid"))
        Dim bValues = form.ReadForm()
        If Validate(bValues).Count <> 0 Then Throw New InvalidOperationException("B's valid edit does not validate")
        Dim saved = Await RawRequest("PUT", $"/customers/{bId}", bValues.ToJson())
        form.List.Items(bId - 1) = $"{bId} {bValues.Name}"

        ' 5. Read back from the widgets.
        form.Refresh()
        Dim f = form.ReadForm()
        Return $"window={Esc(form.Text)}{vbLf}customers={form.List.Items.Count}{vbLf}" &
               $"a.id={aId}{vbLf}a.errors={String.Join(",", aErrors)}{vbLf}a.status={aStatus}{vbLf}" &
               $"b.id={bId}{vbLf}b.status={saved.Status}{vbLf}" &
               $"list.a={Esc(form.List.Items(aId - 1).ToString())}{vbLf}list.b={Esc(form.List.Items(bId - 1).ToString())}{vbLf}" &
               $"form.id={Esc(form.IdLabel.Text)}{vbLf}form.name={Esc(f.Name)}{vbLf}form.email={Esc(f.Email)}{vbLf}" &
               $"form.phone={Esc(f.Phone)}{vbLf}form.credit_limit={Esc(f.CreditLimit)}{vbLf}" &
               $"form.active={If(f.Active, "true", "false")}{vbLf}form.notes={Esc(f.Notes)}{vbLf}"
    End Function

    ' Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
    ' open with the message loop running for that many ms (a WinForms timer), then close it.
    Private Sub CloseAfterHold(window As Form)
        Dim ms As Integer
        If Not Integer.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), ms) OrElse ms <= 0 Then
            window.Close()
            Return
        End If
        Dim timer As New Timer With {.Interval = ms}
        AddHandler timer.Tick, Sub(sender, e)
                                   timer.Stop()
                                   window.Close()
                               End Sub
        timer.Start()
    End Sub

    Private Function Url(path As String) As String
        Return $"http://127.0.0.1:{port}{path}"
    End Function

    ' The shared validation rules; returns the failing fields in order.
    Private Function Validate(v As FormValues) As List(Of String)
        Dim errors As New List(Of String)()
        Dim codePoints = v.Name.EnumerateRunes().Count()
        If codePoints < 1 OrElse codePoints > 100 Then errors.Add("name")
        Dim at = v.Email.IndexOf("@"c)
        Dim domain = If(at < 0, "", v.Email.Substring(at + 1))
        If Not (at > 0 AndAlso v.Email.LastIndexOf("@"c) = at AndAlso domain.Length >= 3 AndAlso domain.Substring(1, domain.Length - 2).Contains("."c)) Then
            errors.Add("email")
        End If
        If v.CreditLimit.Length < 1 OrElse v.CreditLimit.Length > 7 OrElse v.CreditLimit.Any(Function(ch) ch < "0"c OrElse ch > "9"c) OrElse
           Integer.Parse(v.CreditLimit, CultureInfo.InvariantCulture) > 1_000_000 Then
            errors.Add("credit_limit")
        End If
        Return errors
    End Function

    Private Async Function SaveWithHttpClient(v As FormValues) As Task(Of Integer)
        Using content As New ByteArrayContent(v.ToJson())       ' sent with Content-Length
            content.Headers.ContentType = New Headers.MediaTypeHeaderValue("application/json")
            Using response = Await Http.PutAsync(Url($"/customers/{v.Id}"), content)
                Return CInt(response.StatusCode)
            End Using
        End Using
    End Function

    ' One hand-written HTTP/1.1 exchange on a new TCP connection; returns the status and the body.
    Private Async Function RawRequest(method As String, path As String, body As Byte()) As Task(Of (Status As Integer, Body As Byte()))
        Using socket As New Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp)
            Await socket.ConnectAsync("127.0.0.1", port)
            Using stream As New NetworkStream(socket)
                Dim head As New StringBuilder($"{method} {path} HTTP/1.1{vbCrLf}Host: 127.0.0.1:{port}{vbCrLf}")
                If body IsNot Nothing Then head.Append($"Content-Type: application/json{vbCrLf}Content-Length: {body.Length}{vbCrLf}")
                head.Append($"Connection: close{vbCrLf}{vbCrLf}")
                Dim headBytes = Encoding.ASCII.GetBytes(head.ToString())
                Await stream.WriteAsync(headBytes, 0, headBytes.Length)
                If body IsNot Nothing Then Await stream.WriteAsync(body, 0, body.Length)

                ' Read until the server closes the connection, then split head and body.
                Dim received As New MemoryStream()   ' not "buffer": VB names are case-insensitive and Buffer.BlockCopy is used below
                Await stream.CopyToAsync(received)
                Dim response = received.ToArray()
                Dim text = Encoding.ASCII.GetString(response)            ' byte offsets = char offsets
                Dim headEnd = text.IndexOf(vbCrLf & vbCrLf, StringComparison.Ordinal)
                Dim lines = text.Substring(0, headEnd).Split(vbCrLf)
                Dim status = Integer.Parse(lines(0).Split(" "c)(1), CultureInfo.InvariantCulture)
                Dim length = response.Length - headEnd - 4
                For Each line In lines.Skip(1)
                    Dim colon = line.IndexOf(":"c)
                    If colon > 0 AndAlso line.Substring(0, colon).Trim().Equals("Content-Length", StringComparison.OrdinalIgnoreCase) Then
                        length = Integer.Parse(line.Substring(colon + 1).Trim(), CultureInfo.InvariantCulture)
                    End If
                Next
                Dim result(length - 1) As Byte
                Buffer.BlockCopy(response, headEnd + 4, result, 0, length)
                Return (status, result)
            End Using
        End Using
    End Function

    ' Output escaping: \ -> \\, newline -> \n, tab -> \t.
    Private Function Esc(s As String) As String
        Return s.Replace("\", "\\").Replace(vbLf, "\n").Replace(vbTab, "\t")
    End Function
End Module
