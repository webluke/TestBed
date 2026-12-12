' Task: biz-desktop - a customer records desktop client: load the customers from the records
' server, show them in a list and an edit form, validate and save two edits (customer A over the
' HTTP client API, customer B over a hand-written HTTP/1.1 exchange on a raw TCP socket), then read
' the widgets back and print them.
'
' Approach: WPF (GUI tier 2), code-only (no XAML): a Window "Customers" (800x600 client area via
' SizeToContent) whose content is a Grid with a ListBox on the left (ItemsSource = an
' ObservableCollection of "<id> <name>" rows, UI-virtualized as in ui-list) and an edit form on the
' right: a Label for the id, TextBoxes for name, email, phone and credit limit, a CheckBox for
' active, a multi-line TextBox (AcceptsReturn, AcceptsTab) for the notes and a Save button. The
' customer list is loaded with HttpClient before the window opens. The scripted edits run in an
' Async ContentRendered handler after a dispatcher drain (first paint, as in ui-window); WPF's
' DispatcherSynchronizationContext brings every Await back to the UI thread, so the widgets are
' only touched there. Every value is set into its widget and read back from it before it is
' validated and saved. The Save button's Click handler saves the selected customer with HttpClient
' (the scripted flow calls the save functions directly).
'
' VB.NET notes: HTTP, sockets and JSON are the WinForms row's: HttpClient for A, Socket/NetworkStream
' with a request written by hand for B, JsonDocument to read and Utf8JsonWriter to write the PUT
' body field by field; Utf8JsonWriter escapes non-ASCII as \uXXXX, which the wire contract allows.
' A WPF TextBox stores text as it is set (vbLf stays vbLf); vbCrLf, which the Enter key inserts,
' is converted back to vbLf when the notes are read. The window is a class that Inherits Window;
' handlers are attached with AddHandler. See ui-window.vb for the WPF project settings and
' <STAThread>.
Imports System.Collections.ObjectModel
Imports System.Globalization
Imports System.IO
Imports System.Net.Http
Imports System.Net.Sockets
Imports System.Text
Imports System.Text.Json
Imports System.Windows
Imports System.Windows.Controls
Imports System.Windows.Threading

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
    Inherits Window

    Public ReadOnly Rows As ObservableCollection(Of String)
    Public ReadOnly List As New ListBox With {.Margin = New Thickness(12)}
    Public ReadOnly IdLabel As New Label()
    Private ReadOnly nameBox As New TextBox(), emailBox As New TextBox(), phoneBox As New TextBox(), creditBox As New TextBox()
    Private ReadOnly activeBox As New CheckBox With {.Content = "Active", .Margin = New Thickness(0, 6, 0, 6)}
    Private ReadOnly notesBox As New TextBox With {
        .Height = 200, .AcceptsReturn = True, .AcceptsTab = True,
        .TextWrapping = TextWrapping.NoWrap, .VerticalScrollBarVisibility = ScrollBarVisibility.Auto}
    Public ReadOnly SaveButton As New Button With {.Content = "Save", .HorizontalAlignment = HorizontalAlignment.Left,
                                                   .Padding = New Thickness(12, 2, 12, 2), .Margin = New Thickness(0, 12, 0, 0)}
    Private ReadOnly formGrid As New Grid With {.Margin = New Thickness(12)}

    Public Sub New(rowTexts As IEnumerable(Of String))
        Title = "Customers"
        SizeToContent = SizeToContent.WidthAndHeight
        WindowStartupLocation = WindowStartupLocation.CenterScreen
        Rows = New ObservableCollection(Of String)(rowTexts)
        List.ItemsSource = Rows

        formGrid.ColumnDefinitions.Add(New ColumnDefinition With {.Width = New GridLength(110)})
        formGrid.ColumnDefinitions.Add(New ColumnDefinition())
        AddRow("Id", IdLabel)
        AddRow("Name", nameBox)
        AddRow("Email", emailBox)
        AddRow("Phone", phoneBox)
        AddRow("Credit limit", creditBox)
        AddRow(Nothing, activeBox)
        AddRow("Notes", notesBox)
        AddRow(Nothing, SaveButton)

        Dim root As New Grid With {.Width = 800, .Height = 600}
        root.ColumnDefinitions.Add(New ColumnDefinition With {.Width = New GridLength(320)})
        root.ColumnDefinitions.Add(New ColumnDefinition())
        Grid.SetColumn(formGrid, 1)
        root.Children.Add(List)
        root.Children.Add(formGrid)
        Content = root
    End Sub

    ' One form row: an optional caption in column 0, the widget in column 1.
    Private Sub AddRow(caption As String, widget As UIElement)
        Dim r = formGrid.RowDefinitions.Count
        formGrid.RowDefinitions.Add(New RowDefinition With {.Height = GridLength.Auto})
        If caption IsNot Nothing Then
            Dim label As New Label With {.Content = caption}
            Grid.SetRow(label, r)
            formGrid.Children.Add(label)
        End If
        Grid.SetRow(widget, r)
        Grid.SetColumn(widget, 1)
        formGrid.Children.Add(widget)
    End Sub

    Public Sub SelectCustomer(id As Integer)
        List.SelectedIndex = id - 1
        List.ScrollIntoView(List.SelectedItem)
        IdLabel.Content = id.ToString(CultureInfo.InvariantCulture)
    End Sub

    Public Sub Fill(c As JsonElement)
        nameBox.Text = c.GetProperty("name").GetString()
        emailBox.Text = c.GetProperty("email").GetString()
        phoneBox.Text = c.GetProperty("phone").GetString()
        creditBox.Text = c.GetProperty("credit_limit").GetInt32().ToString(CultureInfo.InvariantCulture)
        activeBox.IsChecked = c.GetProperty("active").GetBoolean()
        notesBox.Text = c.GetProperty("notes").GetString()
    End Sub

    ''' <summary>Sets the widgets named in an edit object (text fields as strings, "active" as a boolean).</summary>
    Public Sub SetFields(edit As JsonElement)
        For Each field In edit.EnumerateObject()
            Select Case field.Name
                Case "name" : nameBox.Text = field.Value.GetString()
                Case "email" : emailBox.Text = field.Value.GetString()
                Case "phone" : phoneBox.Text = field.Value.GetString()
                Case "credit_limit" : creditBox.Text = field.Value.GetString()
                Case "active" : activeBox.IsChecked = field.Value.GetBoolean()
                Case "notes" : notesBox.Text = field.Value.GetString()
            End Select
        Next
    End Sub

    Public Function ReadForm() As FormValues
        Return New FormValues With {
            .Id = Integer.Parse(IdLabel.Content.ToString(), CultureInfo.InvariantCulture), .Name = nameBox.Text, .Email = emailBox.Text,
            .Phone = phoneBox.Text, .CreditLimit = creditBox.Text, .Active = activeBox.IsChecked.GetValueOrDefault(),
            .Notes = notesBox.Text.Replace(vbCrLf, vbLf)}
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
                Dim app As New Application()
                form = New CustomersWindow(list.Select(Function(c) $"{c.GetProperty("id").GetInt32()} {c.GetProperty("name").GetString()}"))
                AddHandler form.SaveButton.Click,
                    Async Sub(sender, e)
                        If form.List.SelectedIndex >= 0 AndAlso Validate(form.ReadForm()).Count = 0 Then Await SaveWithHttpClient(form.ReadForm())
                    End Sub

                Dim exitCode = 1
                AddHandler form.ContentRendered,
                    Async Sub(sender, e)
                        Try
                            form.Dispatcher.Invoke(Sub()
                                                   End Sub, DispatcherPriority.Background)   ' drain queued render/layout work
                            Console.Out.Write(Await RunScript(list, edits.RootElement))
                            Console.Out.Flush()
                            exitCode = 0
                        Catch ex As Exception
                            Console.Error.WriteLine(ex)
                            form.Close()
                            Return
                        End Try
                        CloseAfterHold(form)
                    End Sub
                app.Run(form)
                Return exitCode
            End Using
        End Using
    End Function

    ' Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
    ' open with the dispatcher running for that many ms (a DispatcherTimer), then close it.
    Private Sub CloseAfterHold(window As Window)
        Dim ms As Integer
        If Not Integer.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), ms) OrElse ms <= 0 Then
            window.Close()
            Return
        End If
        Dim timer As New DispatcherTimer With {.Interval = TimeSpan.FromMilliseconds(ms)}
        AddHandler timer.Tick, Sub(sender, e)
                                   timer.Stop()
                                   window.Close()
                               End Sub
        timer.Start()
    End Sub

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
        form.Rows(aId - 1) = $"{aId} {aValues.Name}"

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
        form.Rows(bId - 1) = $"{bId} {bValues.Name}"

        ' 5. Read back from the widgets.
        form.UpdateLayout()
        Dim f = form.ReadForm()
        Return $"window={Esc(form.Title)}{vbLf}customers={form.List.Items.Count}{vbLf}" &
               $"a.id={aId}{vbLf}a.errors={String.Join(",", aErrors)}{vbLf}a.status={aStatus}{vbLf}" &
               $"b.id={bId}{vbLf}b.status={saved.Status}{vbLf}" &
               $"list.a={Esc(form.List.Items(aId - 1).ToString())}{vbLf}list.b={Esc(form.List.Items(bId - 1).ToString())}{vbLf}" &
               $"form.id={Esc(form.IdLabel.Content.ToString())}{vbLf}form.name={Esc(f.Name)}{vbLf}form.email={Esc(f.Email)}{vbLf}" &
               $"form.phone={Esc(f.Phone)}{vbLf}form.credit_limit={Esc(f.CreditLimit)}{vbLf}" &
               $"form.active={If(f.Active, "true", "false")}{vbLf}form.notes={Esc(f.Notes)}{vbLf}"
    End Function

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
