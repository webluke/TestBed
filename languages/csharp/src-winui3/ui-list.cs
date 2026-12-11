// Task: ui-list - fill a WinUI 3 ListView with every line of a file, select and show the middle
// item, wait for the paint, read the control back and exit.
//
// Approach: WinUI 3 (Windows App SDK, third-party NuGet package; see ui-window.cs), code-only.
// A Window titled "Bench List" (480x640 client area) holds a ListView, WinUI's standard list
// control (WinUI also has a ListBox, but ListView is the one Microsoft recommends for lists of
// data). All lines go in at once by setting ItemsSource to the string[] from File.ReadAllLines,
// the normal bulk path. Like WPF, the ListView is UI-virtualized by default (its ItemsPanel is an
// ItemsStackPanel): containers are created only for the rows in view. SelectedIndex = N/2 selects
// the item; ScrollIntoView brings it on screen once the ListView has loaded (it needs the layout).
// The first-paint wait is the same as ui-window (Loaded, then the second CompositionTarget.Rendering
// frame); then the count, the first and last item and the selected item are read back through the
// control (Items, SelectedItem).
//
// C# notes: see ui-window.cs for the unpackaged Windows App SDK set-up and the code-only App.
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Markup;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.XamlTypeInfo;
using Windows.Graphics;

static class Program
{
    public static string[] Items = [];

    [STAThread]
    static void Main(string[] args)
    {
        Items = File.ReadAllLines(args[0]);

        WinRT.ComWrappersSupport.InitializeComWrappers();
        Application.Start(p =>
        {
            SynchronizationContext.SetSynchronizationContext(
                new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread()));
            new App();
        });
    }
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

        string[] items = Program.Items;
        var list = new ListView { SelectionMode = ListViewSelectionMode.Single };
        var window = new Window { Title = "Bench List", Content = list };
        window.AppWindow.ResizeClient(new SizeInt32(480, 640));

        list.ItemsSource = items;               // bulk: the whole array becomes the items collection
        list.SelectedIndex = items.Length / 2;

        int frames = 0;
        void OnRendering(object? sender, object e)
        {
            if (++frames < 2) return;                   // 2nd frame: the first one has been drawn
            CompositionTarget.Rendering -= OnRendering;
            int n = list.Items.Count;
            Console.Out.Write($"items={n}\nfirst={list.Items[0]}\nlast={list.Items[n - 1]}\nselected={list.SelectedItem}\n");
            Console.Out.Flush();
            // Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with the dispatcher running.
            if (int.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), out var hold))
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
        list.Loaded += (_, _) =>
        {
            list.ScrollIntoView(list.SelectedItem);
            CompositionTarget.Rendering += OnRendering;
        };

        window.Activate();
    }
}
