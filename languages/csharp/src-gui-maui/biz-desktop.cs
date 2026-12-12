// Task: biz-desktop - a customer records desktop client: load the customers from the records
// server, show them in a list and an edit form, validate and save two edits (customer A over the
// HTTP client API, customer B over a hand-written HTTP/1.1 exchange on a raw TCP socket), then read
// the widgets back and print them. First-party package variant gui-maui: .NET MAUI (Microsoft),
// code-only.
//
// Approach: a MAUI window "Customers" (800x600): a CollectionView over an ObservableCollection of
// "<id> <name>" rows (virtualized), and an edit form in a Grid: a Label for the id, Entry fields
// for name, email, phone and credit limit, a CheckBox for active, an Editor (multi-line) for the
// notes and a Save button. The customer list is loaded with HttpClient before the window is built.
// The scripted edits run in an async callback after the first frame (Platform.cs); the UI thread's
// SynchronizationContext brings every await back to it, so the widgets are only touched there.
// Every value is set into its widget and read back from it before it is validated and saved. The
// Save button saves the selected customer with HttpClient (the scripted flow calls the save
// functions directly).
//
// HTTP and JSON are the stdlib row's (this variant changes only the GUI): HttpClient for A, with
// the managed SocketsHttpHandler named explicitly because on Mac Catalyst HttpClient's default
// handler is Apple's NSURLSession; Socket/NetworkStream with a request written by hand for B; a
// System.Text.Json source-generated context. WinUI's multi-line TextBox (under the Editor) stores
// line ends as "\r", so the notes are read back with "\r" turned into "\n", as the task allows for
// controls that use their own line ends. Platform.cs has the code-only entry point (see
// ui-window.cs).
using System.Collections.ObjectModel;
using System.Globalization;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.Maui;
using Microsoft.Maui.Controls;

sealed class BenchApp : Application
{
    static int port;
    static readonly HttpClient http = new(new SocketsHttpHandler());
    static CustomersForm form = null!;

    protected override Window CreateWindow(IActivationState? activationState)
    {
        string[] args = Program.Args;
        port = int.Parse(args[0], CultureInfo.InvariantCulture);
        var edits = JsonDocument.Parse(File.ReadAllBytes(args[1]));

        // 1. Load the customers with the HTTP client API.
        var customers = JsonSerializer.Deserialize(http.GetByteArrayAsync(Url("/customers")).GetAwaiter().GetResult(),
                                                   Json.Default.CustomersFile)!.Customers;

        // 2. The window.
        form = new CustomersForm(customers.Select(c => $"{c.Id} {c.Name}"));
        form.SaveButton.Clicked += async (_, _) =>
        {
            if (form.List.SelectedItem != null && Validate(form.ReadForm()).Count == 0)
                await SaveWithHttpClient(form.ReadForm());
        };
        var window = new Window(form) { Title = "Customers", Width = 800, Height = 600 };
        Program.AfterFirstFrame(form, async () =>
        {
            string output;
            try
            {
                output = await RunScript(window, customers, edits.RootElement);
            }
            catch (Exception e)
            {
                Program.Fail(e);
                return;
            }
            Program.Finish(output);
        });
        return window;
    }

    static async Task<string> RunScript(Window window, List<Customer> customers, JsonElement edits)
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
        form.SetRowText(aId, $"{aId} {aValues.Name}");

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
        form.SetRowText(bId, $"{bId} {bValues.Name}");

        // 5. Read back from the widgets.
        var f = form.ReadForm();
        return $"window={Esc(window.Title)}\ncustomers={form.Rows.Count}\n" +
               $"a.id={aId}\na.errors={string.Join(',', aErrors)}\na.status={aStatus}\n" +
               $"b.id={bId}\nb.status={bStatus}\n" +
               $"list.a={Esc(form.Rows[aId - 1])}\nlist.b={Esc(form.Rows[bId - 1])}\n" +
               $"form.id={Esc(form.IdLabel.Text)}\nform.name={Esc(f.Name)}\nform.email={Esc(f.Email)}\n" +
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
}

/// <summary>The page: a customer list and an edit form.</summary>
sealed class CustomersForm : ContentPage
{
    public readonly ObservableCollection<string> Rows;
    public readonly CollectionView List;
    public readonly Label IdLabel = new() { VerticalOptions = LayoutOptions.Center };
    readonly Entry nameBox = new();
    readonly Entry emailBox = new();
    readonly Entry phoneBox = new();
    readonly Entry creditBox = new();
    readonly CheckBox activeBox = new();
    readonly Editor notesBox = new() { HeightRequest = 160 };
    public readonly Button SaveButton = new() { Text = "Save", HorizontalOptions = LayoutOptions.Start };

    public CustomersForm(IEnumerable<string> rows)
    {
        Rows = new ObservableCollection<string>(rows);
        List = new CollectionView { ItemsSource = Rows, SelectionMode = SelectionMode.Single, WidthRequest = 300 };
        var grid = new Grid { Padding = new Thickness(12), RowSpacing = 6, ColumnSpacing = 8 };
        grid.ColumnDefinitions.Add(new ColumnDefinition(GridLength.Auto));
        grid.ColumnDefinitions.Add(new ColumnDefinition(GridLength.Star));
        View[] fields = [IdLabel, nameBox, emailBox, phoneBox, creditBox, activeBox, notesBox, SaveButton];
        string[] captions = ["Id", "Name", "Email", "Phone", "Credit limit", "Active", "Notes", ""];
        for (int i = 0; i < fields.Length; i++)
        {
            grid.RowDefinitions.Add(new RowDefinition(GridLength.Auto));
            grid.Add(new Label { Text = captions[i], VerticalOptions = LayoutOptions.Center }, 0, i);
            grid.Add(fields[i], 1, i);
        }
        var root = new Grid();
        root.ColumnDefinitions.Add(new ColumnDefinition(GridLength.Auto));
        root.ColumnDefinitions.Add(new ColumnDefinition(GridLength.Star));
        root.Add(List, 0, 0);
        root.Add(grid, 1, 0);
        Content = root;
    }

    public void SelectCustomer(int id)
    {
        List.SelectedItem = Rows[id - 1];
        List.ScrollTo(id - 1, position: ScrollToPosition.MakeVisible, animate: false);
        IdLabel.Text = id.ToString(CultureInfo.InvariantCulture);
    }

    // Replacing an ObservableCollection item drops the CollectionView's selection of it: keep it.
    public void SetRowText(int id, string text)
    {
        bool selected = Equals(List.SelectedItem, Rows[id - 1]);
        Rows[id - 1] = text;
        if (selected) List.SelectedItem = text;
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
        new(int.Parse(IdLabel.Text, CultureInfo.InvariantCulture), nameBox.Text ?? "", emailBox.Text ?? "", phoneBox.Text ?? "",
            creditBox.Text ?? "", activeBox.IsChecked, (notesBox.Text ?? "").Replace("\r\n", "\n").Replace('\r', '\n'));
}

record FormValues(int Id, string Name, string Email, string Phone, string CreditLimit, bool Active, string Notes);
record Customer(int Id, string Name, string Email, string Phone, int CreditLimit, bool Active, string Notes);
record CustomersFile(List<Customer> Customers);

[JsonSourceGenerationOptions(PropertyNamingPolicy = JsonKnownNamingPolicy.SnakeCaseLower)]
[JsonSerializable(typeof(CustomersFile))]
partial class Json : JsonSerializerContext;
