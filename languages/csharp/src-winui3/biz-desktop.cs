// Task: biz-desktop - a customer records desktop client: load the customers from the records
// server, show them in a list and an edit form, validate and save two edits (customer A over the
// HTTP client API, customer B over a hand-written HTTP/1.1 exchange on a raw TCP socket), then read
// the widgets back and print them.
//
// Approach: WinUI 3 (Windows App SDK; see ui-window.cs), code-only. A Window "Customers" (800x600
// client area) whose content is a Grid with a ListView on the left (ItemsSource = an
// ObservableCollection of "<id> <name>" rows, UI-virtualized as in ui-list) and an edit form on the
// right: a TextBlock for the id, TextBoxes for name, email, phone and credit limit, a CheckBox for
// active, a multi-line TextBox (AcceptsReturn, no wrapping) for the notes and a Save button. The
// customer list is loaded with HttpClient before the XAML framework starts. The scripted edits run
// once the first frame is drawn (Loaded, then the second CompositionTarget.Rendering frame, as in
// ui-window); the DispatcherQueueSynchronizationContext brings every await back to the UI thread,
// so the widgets are only touched there. Every value is set into its widget and read back from it
// before it is validated and saved. The Save button's Click handler saves the selected customer
// with HttpClient (the scripted flow calls the save functions directly).
//
// C# notes: HttpClient (System.Net.Http) for A; Socket/NetworkStream with a request written by
// hand for B. JSON with a System.Text.Json source-generated context (snake_case, property order =
// field order); the serializer escapes non-ASCII as \uXXXX, which the wire contract allows. The
// WinUI TextBox (a RichEdit control underneath) stores every line end as "\r", so the notes are
// converted back to "\n" when they are read. See ui-window.cs for the unpackaged Windows App SDK
// set-up and the code-only App.
using System.Collections.ObjectModel;
using System.Globalization;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Markup;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.XamlTypeInfo;
using Windows.Graphics;

static class Program
{
    static int port;
    static readonly HttpClient http = new();
    public static int ExitCode = 1;
    public static List<Customer> Customers = [];
    public static JsonElement Edits;

    [STAThread]
    static int Main(string[] args)
    {
        Console.OutputEncoding = new UTF8Encoding(false);
        port = int.Parse(args[0], CultureInfo.InvariantCulture);
        Edits = JsonDocument.Parse(File.ReadAllBytes(args[1])).RootElement;

        // 1. Load the customers with the HTTP client API.
        Customers = JsonSerializer.Deserialize(http.GetByteArrayAsync(Url("/customers")).GetAwaiter().GetResult(),
                                               Json.Default.CustomersFile)!.Customers;

        WinRT.ComWrappersSupport.InitializeComWrappers();
        Application.Start(p =>
        {
            SynchronizationContext.SetSynchronizationContext(
                new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread()));
            new App();
        });
        return ExitCode;
    }

    public static async Task<string> RunScript(CustomersWindow form)
    {
        // 3. Customer A over the HTTP client API.
        var a = Edits.GetProperty("a");
        int aId = a.GetProperty("id").GetInt32();
        form.SelectCustomer(aId);
        form.Fill(Customers[aId - 1]);
        form.SetFields(a.GetProperty("invalid"));
        var aErrors = Validate(form.ReadForm());
        form.SetFields(a.GetProperty("valid"));
        var aValues = form.ReadForm();
        if (Validate(aValues).Count != 0) throw new InvalidOperationException("A's valid edit does not validate");
        int aStatus = await SaveWithHttpClient(aValues);
        form.Rows[aId - 1] = $"{aId} {aValues.Name}";

        // 4. Customer B over a raw TCP socket.
        var b = Edits.GetProperty("b");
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
        form.Window.Content.UpdateLayout();
        var f = form.ReadForm();
        return $"window={Esc(form.Window.AppWindow.Title)}\ncustomers={form.List.Items.Count}\n" +
               $"a.id={aId}\na.errors={string.Join(',', aErrors)}\na.status={aStatus}\n" +
               $"b.id={bId}\nb.status={bStatus}\n" +
               $"list.a={Esc(form.List.Items[aId - 1].ToString()!)}\nlist.b={Esc(form.List.Items[bId - 1].ToString()!)}\n" +
               $"form.id={Esc(form.IdLabel.Text)}\nform.name={Esc(f.Name)}\nform.email={Esc(f.Email)}\n" +
               $"form.phone={Esc(f.Phone)}\nform.credit_limit={Esc(f.CreditLimit)}\n" +
               $"form.active={(f.Active ? "true" : "false")}\nform.notes={Esc(f.Notes)}\n";
    }

    static string Url(string path) => $"http://127.0.0.1:{port}{path}";

    // The shared validation rules; returns the failing fields in order.
    public static List<string> Validate(FormValues v)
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

    public static async Task<int> SaveWithHttpClient(FormValues v)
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
}

sealed class App : Application, IXamlMetadataProvider
{
    readonly XamlControlsXamlMetaDataProvider provider = new();
    public IXamlType GetXamlType(Type type) => provider.GetXamlType(type);
    public IXamlType GetXamlType(string fullName) => provider.GetXamlType(fullName);
    public XmlnsDefinition[] GetXmlnsDefinitions() => provider.GetXmlnsDefinitions();

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        Resources.MergedDictionaries.Add(new XamlControlsResources());

        // 2. The window.
        var form = new CustomersWindow(Program.Customers.Select(c => $"{c.Id} {c.Name}"));
        var window = form.Window;
        form.SaveButton.Click += async (_, _) =>
        {
            if (form.List.SelectedIndex >= 0 && Program.Validate(form.ReadForm()).Count == 0)
                await Program.SaveWithHttpClient(form.ReadForm());
        };

        int frames = 0;
        async void OnRendering(object? sender, object e)
        {
            if (++frames < 2) return;                   // 2nd frame: the first one has been drawn
            CompositionTarget.Rendering -= OnRendering;
            try
            {
                Console.Out.Write(await Program.RunScript(form));
                Console.Out.Flush();
                Program.ExitCode = 0;
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine(ex);
            }
            // Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with the dispatcher running.
            if (Program.ExitCode == 0 && int.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), out var hold))
            {
                var timer = window.DispatcherQueue.CreateTimer();
                timer.Interval = TimeSpan.FromMilliseconds(hold);
                timer.IsRepeating = false;
                timer.Tick += (_, _) => { window.Close(); Exit(); };
                timer.Start();
                return;
            }
            window.Close();
            Exit();
        }
        ((FrameworkElement)window.Content).Loaded += (_, _) => CompositionTarget.Rendering += OnRendering;

        window.Activate();
    }
}

/// <summary>The window: a customer list and an edit form.</summary>
sealed class CustomersWindow
{
    public readonly Window Window;
    public readonly ObservableCollection<string> Rows;
    public readonly ListView List = new() { SelectionMode = ListViewSelectionMode.Single, Margin = new Thickness(12) };
    public readonly TextBlock IdLabel = new() { VerticalAlignment = VerticalAlignment.Center };
    readonly TextBox nameBox = new(), emailBox = new(), phoneBox = new(), creditBox = new();
    readonly CheckBox activeBox = new() { Content = "Active" };
    readonly TextBox notesBox = new() { Height = 200, AcceptsReturn = true, TextWrapping = TextWrapping.NoWrap };
    public readonly Button SaveButton = new() { Content = "Save" };

    public CustomersWindow(IEnumerable<string> rows)
    {
        Rows = new ObservableCollection<string>(rows);
        List.ItemsSource = Rows;
        ScrollViewer.SetVerticalScrollBarVisibility(notesBox, ScrollBarVisibility.Auto);

        var form = new Grid { Margin = new Thickness(12), RowSpacing = 6, ColumnSpacing = 12 };
        form.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(100) });
        form.ColumnDefinitions.Add(new ColumnDefinition());
        void Row(string? caption, FrameworkElement widget)
        {
            int r = form.RowDefinitions.Count;
            form.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            if (caption != null)
            {
                var label = new TextBlock { Text = caption, VerticalAlignment = VerticalAlignment.Center };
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

        var root = new Grid();
        root.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(320) });
        root.ColumnDefinitions.Add(new ColumnDefinition());
        Grid.SetColumn(form, 1);
        root.Children.Add(List);
        root.Children.Add(form);
        Window = new Window { Title = "Customers", Content = root };
        Window.AppWindow.ResizeClient(new SizeInt32(800, 600));
    }

    public void SelectCustomer(int id)
    {
        List.SelectedIndex = id - 1;
        List.ScrollIntoView(List.SelectedItem);
        IdLabel.Text = id.ToString(CultureInfo.InvariantCulture);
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
        new(int.Parse(IdLabel.Text, CultureInfo.InvariantCulture), nameBox.Text, emailBox.Text, phoneBox.Text,
            creditBox.Text, activeBox.IsChecked == true, FromControl(notesBox.Text));

    // The WinUI TextBox keeps line ends as "\r".
    static string FromControl(string text) => text.Replace("\r\n", "\n").Replace('\r', '\n');
}

record FormValues(int Id, string Name, string Email, string Phone, string CreditLimit, bool Active, string Notes);
record Customer(int Id, string Name, string Email, string Phone, int CreditLimit, bool Active, string Notes);
record CustomersFile(List<Customer> Customers);

[JsonSourceGenerationOptions(PropertyNamingPolicy = JsonKnownNamingPolicy.SnakeCaseLower)]
[JsonSerializable(typeof(CustomersFile))]
partial class Json : JsonSerializerContext;
