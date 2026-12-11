// Task: ui-list - fill a WPF ListBox with every line of a file, select and show the middle item,
// wait for the paint, read the control back and exit.
//
// Approach: WPF (GUI tier 2), code-only (no XAML). A Window titled "Bench List" (480x640 client
// area via SizeToContent) holds a standard ListBox. All lines go in at once by setting
// ItemsSource to the string[] from File.ReadAllLines, which is WPF's normal bulk path (one
// collection, no per-item notifications). The ListBox is UI-virtualized by default: its
// ItemsPanel is a VirtualizingStackPanel, so WPF creates ListBoxItem containers (and visuals) only
// for the ~30 rows on screen, not for all N items. That is the idiomatic WPF way to show a long
// list and the reason this can be much faster than a native LISTBOX, which stores every string.
// SelectedIndex = N/2 selects the item; ScrollIntoView brings it on screen (before the window is
// loaded, WPF defers that until the items are generated). After ContentRendered and a drain of the
// dispatcher queue (as in ui-window) the count, the first and last item and the selected item are
// read back through the control (Items, SelectedItem).
//
// C# notes: see ui-window.cs for the WPF project settings and [STAThread]. The WPF SDK leaves
// System.IO out of the implicit usings (System.IO.Path vs System.Windows.Shapes.Path), hence the
// explicit using.
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        string[] items = File.ReadAllLines(args[0]);

        var app = new Application();
        var box = new ListBox { Width = 480, Height = 640 };
        var window = new Window
        {
            Title = "Bench List",
            Content = box,
            SizeToContent = SizeToContent.WidthAndHeight,
            WindowStartupLocation = WindowStartupLocation.CenterScreen,
        };

        box.ItemsSource = items;                // bulk: the whole array becomes the items collection
        box.SelectedIndex = items.Length / 2;
        box.ScrollIntoView(box.SelectedItem);

        window.ContentRendered += (_, _) =>
        {
            window.Dispatcher.Invoke(() => { }, DispatcherPriority.Background);   // drain queued render/layout work
            int n = box.Items.Count;
            Console.Out.Write($"items={n}\nfirst={box.Items[0]}\nlast={box.Items[n - 1]}\nselected={box.SelectedItem}\n");
            Console.Out.Flush();
            // Screenshots only (bench shots): BENCH_HOLD_MS keeps the window up with the dispatcher running.
            if (int.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), out var hold))
                _ = new DispatcherTimer(TimeSpan.FromMilliseconds(hold), DispatcherPriority.Normal,
                    (t, _) => { ((DispatcherTimer)t!).Stop(); window.Close(); }, window.Dispatcher);   // starts itself
            else window.Close();
        };
        app.Run(window);
    }
}
