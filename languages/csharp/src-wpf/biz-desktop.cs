// Task: biz-desktop - a customer records desktop client: load the customers from the records
// server, show them in a list and an edit form, validate and save two edits (customer A over the
// HTTP client API, customer B over a hand-written HTTP/1.1 exchange on a raw TCP socket), then read
// the widgets back and print them.
//
// Approach: WPF (GUI tier 2), code-only (no XAML): a Window "Customers" (800x600 client area via
// SizeToContent) whose content is a Grid with a ListBox on the left (ItemsSource = an
// ObservableCollection of "<id> <name>" rows, UI-virtualized as in ui-list) and an edit form on the
// right: a Label for the id, TextBoxes for name, email, phone and credit limit, a CheckBox for
// active, a multi-line TextBox (AcceptsReturn, AcceptsTab, TextWrapping off) for the notes and a
// Save button. The customer list is loaded with HttpClient before the window opens. The scripted
// edits run in an async ContentRendered handler after a dispatcher drain (first paint, as in
// ui-window); WPF's DispatcherSynchronizationContext brings every await back to the UI thread, so
// the widgets are only touched there. Every value is set into its widget and read back from it
// before it is validated and saved. The Save button's Click handler saves the selected customer
// with HttpClient (the scripted flow calls the save functions directly).
//
// C# notes: HttpClient (System.Net.Http) for A; Socket/NetworkStream with a request written by
// hand for B. JSON with a System.Text.Json source-generated context (snake_case, property order =
// field order); the serializer escapes non-ASCII as \uXXXX, which the wire contract allows. A WPF
// TextBox stores text as it is set ("\n" stays "\n"); "\r\n", which the Enter key inserts, is
// converted back to "\n" when the notes are read. See ui-window.cs for the WPF project settings
// and [STAThread]; the WPF SDK leaves System.IO and System.Net.Http out of the implicit usings.
using System.Collections.ObjectModel;
using System.Globalization;
using System.IO;
using System.Net.Http;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

static class Program
{
    static int port;
    static readonly HttpClient http = new();
    static CustomersWindow form = null!;

    [STAThread]
    static int Main(string[] args)
    {
        Console.OutputEncoding = new UTF8Encoding(false);
        port = int.Parse(args[0], CultureInfo.InvariantCulture);
        using var edits = JsonDocument.Parse(File.ReadAllBytes(args[1]));

        // 1. Load the customers with the HTTP client API.
        var customers = JsonSerializer.Deserialize(http.GetByteArrayAsync(Url("/customers")).GetAwaiter().GetResult(),
                                                   Json.Default.CustomersFile)!.Customers;

        // 2. The window.
        var app = new Application();
        form = new CustomersWindow(customers.Select(c => $"{c.Id} {c.Name}"));
        form.SaveButton.Click += async (_, _) =>
        {
            if (form.List.SelectedIndex >= 0 && Validate(form.ReadForm()).Count == 0)
                await SaveWithHttpClient(form.ReadForm());
        };

        int exitCode = 1;
        form.ContentRendered += async (_, _) =>
        {
            try
            {
                form.Dispatcher.Invoke(() => { }, DispatcherPriority.Background);   // drain queued render/layout work
                Console.Out.Write(await RunScript(customers, edits.RootElement));
                Console.Out.Flush();
                exitCode = 0;
            }
            catch (Exception e)
            {
                Console.Error.WriteLine(e);
                form.Close();
                return;
            }
            CloseAfterHold(form);
        };
        app.Run(form);
        return exitCode;
    }

    static async Task<string> RunScript(List<Customer> customers, JsonElement edits)
    {
        // 3. Customer A over the HTTP client API.
        var a = edits.GetProperty("a");
        int aId = a.GetProperty("id").GetInt32();
        form.SelectCustomer(aId);
        form.Fill(customers[aId - 1]);
        form.SetFields(a.GetProperty("invalid"));
        var aErrors = Validate(form.ReadForm());
        form.SetFields(a.GetProperty("valid"));
        var aValues = form.ReadForm();
        if (Validate(aValues).Count != 0) throw new InvalidOperationException("A's valid edit does not validate");
        int aStatus = await SaveWithHttpClient(aValues);
        form.Rows[aId - 1] = $"{aId} {aValues.Name}";

        // 4. Customer B over a raw TCP socket.
        var b = edits.GetProperty("b");
        int bId = b.GetProperty("id").GetInt32();
        form.SelectCustomer(bId);
        var (_, body) = await RawRequest("GET", $"/customers/{bId}", null);
        form.Fill(JsonSerializer.Deserialize(body, Json.Default.Customer)!);
        form.SetFields(b.GetProperty("valid"));
        var bValues = form.ReadForm();
        if (Validate(bValues).Count != 0) throw new InvalidOperationException("B's valid edit does not validate");
        var (bStatus, _) = await RawRequest("PUT", $"/customers/{bId}", JsonSerializer.SerializeToUtf8Bytes(ToCustomer(bValues), Json.Default.Customer));
        form.Rows[bId - 1] = $"{bId} {bValues.Name}";

        // 5. Read back from the widgets.
        form.UpdateLayout();
        var f = form.ReadForm();
        return $"window={Esc(form.Title)}\ncustomers={form.List.Items.Count}\n" +
               $"a.id={aId}\na.errors={string.Join(',', aErrors)}\na.status={aStatus}\n" +
               $"b.id={bId}\nb.status={bStatus}\n" +
               $"list.a={Esc(form.List.Items[aId - 1].ToString()!)}\nlist.b={Esc(form.List.Items[bId - 1].ToString()!)}\n" +
               $"form.id={Esc(form.IdLabel.Content.ToString()!)}\nform.name={Esc(f.Name)}\nform.email={Esc(f.Email)}\n" +
               $"form.phone={Esc(f.Phone)}\nform.credit_limit={Esc(f.CreditLimit)}\n" +
               $"form.active={(f.Active ? "true" : "false")}\nform.notes={Esc(f.Notes)}\n";
    }

    static string Url(string path) => $"http://127.0.0.1:{port}{path}";

    // The shared validation rules; returns the failing fields in order.
    static List<string> Validate(FormValues v)
    {
        var errors = new List<string>();
        if (v.Name.EnumerateRunes().Count() is < 1 or > 100) errors.Add("name");
        int at = v.Email.IndexOf('@');
        string domain = at < 0 ? "" : v.Email[(at + 1)..];
        if (!(at > 0 && v.Email.LastIndexOf('@') == at && domain.Length >= 3 && domain.AsSpan(1, domain.Length - 2).Contains('.')))
            errors.Add("email");
        if (v.CreditLimit.Length is < 1 or > 7 || v.CreditLimit.AsSpan().IndexOfAnyExceptInRange('0', '9') >= 0 ||
            int.Parse(v.CreditLimit, CultureInfo.InvariantCulture) > 1_000_000)
            errors.Add("credit_limit");
        return errors;
    }

    static async Task<int> SaveWithHttpClient(FormValues v)
    {
        var json = JsonSerializer.Serialize(ToCustomer(v), Json.Default.Customer);
        using var response = await http.PutAsync(Url($"/customers/{v.Id}"), new StringContent(json, Encoding.UTF8, "application/json"));
        return (int)response.StatusCode;
    }

    // One hand-written HTTP/1.1 exchange on a new TCP connection; returns the status and the body.
    static async Task<(int Status, byte[] Body)> RawRequest(string method, string path, byte[]? body)
    {
        using var socket = new Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp);
        await socket.ConnectAsync("127.0.0.1", port);
        using var stream = new NetworkStream(socket);
        var head = new StringBuilder($"{method} {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n");
        if (body != null) head.Append($"Content-Type: application/json\r\nContent-Length: {body.Length}\r\n");
        head.Append("Connection: close\r\n\r\n");
        await stream.WriteAsync(Encoding.ASCII.GetBytes(head.ToString()));
        if (body != null) await stream.WriteAsync(body);

        // Read until the server closes the connection, then split head and body.
        var buffer = new MemoryStream();
        await stream.CopyToAsync(buffer);
        var response = buffer.ToArray();
        int end = response.AsSpan().IndexOf("\r\n\r\n"u8);
        var lines = Encoding.ASCII.GetString(response, 0, end).Split("\r\n");
        int status = int.Parse(lines[0].Split(' ')[1], CultureInfo.InvariantCulture);
        int length = response.Length - end - 4;
        foreach (var line in lines.Skip(1))
        {
            int colon = line.IndexOf(':');
            if (colon > 0 && line[..colon].Trim().Equals("Content-Length", StringComparison.OrdinalIgnoreCase))
                length = int.Parse(line[(colon + 1)..].Trim(), CultureInfo.InvariantCulture);
        }
        return (status, response[(end + 4)..(end + 4 + length)]);
    }

    static Customer ToCustomer(FormValues v) =>
        new(v.Id, v.Name, v.Email, v.Phone, int.Parse(v.CreditLimit, CultureInfo.InvariantCulture), v.Active, v.Notes);

    // Output escaping: \ -> \\, newline -> \n, tab -> \t.
    static string Esc(string s) => s.Replace("\\", "\\\\").Replace("\n", "\\n").Replace("\t", "\\t");

    // Screenshots only (bench shots): with BENCH_HOLD_MS set, the window stays up that long with the
    // dispatcher running (a DispatcherTimer), then closes as usual.
    static void CloseAfterHold(Window window)
    {
        if (!int.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), out var ms)) { window.Close(); return; }
        _ = new DispatcherTimer(TimeSpan.FromMilliseconds(Math.Max(1, ms)), DispatcherPriority.Normal,
            (t, _) => { ((DispatcherTimer)t!).Stop(); window.Close(); }, window.Dispatcher);   // starts itself
    }
}

/// <summary>The window: a customer list and an edit form.</summary>
sealed class CustomersWindow : Window
{
    public readonly ObservableCollection<string> Rows;
    public readonly ListBox List = new() { Margin = new Thickness(12) };
    public readonly Label IdLabel = new();
    readonly TextBox nameBox = new(), emailBox = new(), phoneBox = new(), creditBox = new();
    readonly CheckBox activeBox = new() { Content = "Active", Margin = new Thickness(0, 6, 0, 6) };
    readonly TextBox notesBox = new()
    {
        Height = 200, AcceptsReturn = true, AcceptsTab = true,
        TextWrapping = TextWrapping.NoWrap, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
    };
    public readonly Button SaveButton = new() { Content = "Save", HorizontalAlignment = HorizontalAlignment.Left, Padding = new Thickness(12, 2, 12, 2) };

    public CustomersWindow(IEnumerable<string> rows)
    {
        Title = "Customers";
        SizeToContent = SizeToContent.WidthAndHeight;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Rows = new ObservableCollection<string>(rows);
        List.ItemsSource = Rows;

        var form = new Grid { Margin = new Thickness(12) };
        form.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(110) });
        form.ColumnDefinitions.Add(new ColumnDefinition());
        void Row(string? caption, UIElement widget)
        {
            int r = form.RowDefinitions.Count;
            form.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            if (caption != null)
            {
                var label = new Label { Content = caption };
                Grid.SetRow(label, r);
                form.Children.Add(label);
            }
            Grid.SetRow(widget, r);
            Grid.SetColumn(widget, 1);
            form.Children.Add(widget);
        }
        Row("Id", IdLabel);
        Row("Name", nameBox);
        Row("Email", emailBox);
        Row("Phone", phoneBox);
        Row("Credit limit", creditBox);
        Row(null, activeBox);
        Row("Notes", notesBox);
        Row(null, SaveButton);
        SaveButton.Margin = new Thickness(0, 12, 0, 0);

        var root = new Grid { Width = 800, Height = 600 };
        root.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(320) });
        root.ColumnDefinitions.Add(new ColumnDefinition());
        Grid.SetColumn(form, 1);
        root.Children.Add(List);
        root.Children.Add(form);
        Content = root;
    }

    public void SelectCustomer(int id)
    {
        List.SelectedIndex = id - 1;
        List.ScrollIntoView(List.SelectedItem);
        IdLabel.Content = id.ToString(CultureInfo.InvariantCulture);
    }

    public void Fill(Customer c)
    {
        nameBox.Text = c.Name;
        emailBox.Text = c.Email;
        phoneBox.Text = c.Phone;
        creditBox.Text = c.CreditLimit.ToString(CultureInfo.InvariantCulture);
        activeBox.IsChecked = c.Active;
        notesBox.Text = c.Notes;
    }

    /// <summary>Sets the widgets named in an edit object (text fields as strings, "active" as a boolean).</summary>
    public void SetFields(JsonElement edit)
    {
        foreach (var field in edit.EnumerateObject())
        {
            switch (field.Name)
            {
                case "name": nameBox.Text = field.Value.GetString(); break;
                case "email": emailBox.Text = field.Value.GetString(); break;
                case "phone": phoneBox.Text = field.Value.GetString(); break;
                case "credit_limit": creditBox.Text = field.Value.GetString(); break;
                case "active": activeBox.IsChecked = field.Value.GetBoolean(); break;
                case "notes": notesBox.Text = field.Value.GetString(); break;
            }
        }
    }

    /// <summary>The id label and the six form values as read from the widgets (credit limit as text).</summary>
    public FormValues ReadForm() =>
        new(int.Parse(IdLabel.Content.ToString()!, CultureInfo.InvariantCulture), nameBox.Text, emailBox.Text, phoneBox.Text,
            creditBox.Text, activeBox.IsChecked == true, notesBox.Text.Replace("\r\n", "\n"));
}

record FormValues(int Id, string Name, string Email, string Phone, string CreditLimit, bool Active, string Notes);
record Customer(int Id, string Name, string Email, string Phone, int CreditLimit, bool Active, string Notes);
record CustomersFile(List<Customer> Customers);

[JsonSourceGenerationOptions(PropertyNamingPolicy = JsonKnownNamingPolicy.SnakeCaseLower)]
[JsonSerializable(typeof(CustomersFile))]
partial class Json : JsonSerializerContext;
