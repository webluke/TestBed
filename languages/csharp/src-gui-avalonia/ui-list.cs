// Task: ui-list - fill a list with every line of a file, select and show the middle item, wait
// for the paint, read the control back and exit. Third-party variant gui-avalonia: Avalonia 12.2
// (NuGet), code-only.
//
// Approach: Avalonia's standard ListBox in a window "Bench List" (480x640 client area). All lines
// go in at once as the ListBox's ItemsSource (a string[]), Avalonia's bulk path; the ListBox's
// default panel is a VirtualizingStackPanel, so only the rows in view get containers. The middle
// item is selected with SelectedIndex and scrolled into view with ScrollIntoView once the window
// is open. First paint as in ui-window: after Opened, two RequestAnimationFrame callbacks. The
// count, item 0, item N-1 and the selected item are read back through the control (ItemCount,
// Items, SelectedItem).
//
// C# notes: see ui-window.cs (code-only Application, classic desktop lifetime, console exe).
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Themes.Fluent;
using Avalonia.Threading;

static class Program
{
    [STAThread]
    static int Main(string[] args) =>
        AppBuilder.Configure<App>().UsePlatformDetect().StartWithClassicDesktopLifetime(args);
}

sealed class App : Application
{
    public override void Initialize() => Styles.Add(new FluentTheme());

    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is not IClassicDesktopStyleApplicationLifetime desktop) return;
        string[] items = File.ReadAllLines(desktop.Args![0]);
        int mid = items.Length / 2;
        var box = new ListBox { ItemsSource = items, SelectedIndex = mid };
        var window = new Window
        {
            Title = "Bench List", Width = 480, Height = 640,
            WindowStartupLocation = WindowStartupLocation.CenterScreen, Content = box,
        };
        window.Opened += (_, _) =>
        {
            box.ScrollIntoView(mid);
            AfterFirstFrame(window, () =>
            {
                int n = box.ItemCount;
                Console.Out.Write($"items={n}\nfirst={box.Items[0]}\nlast={box.Items[n - 1]}\nselected={box.SelectedItem}\n");
                Console.Out.Flush();
                CloseAfterHold(window);
            });
        };
        desktop.MainWindow = window;
        base.OnFrameworkInitializationCompleted();
    }

    // Runs then on the UI thread once the window's first frame has been rendered.
    static void AfterFirstFrame(TopLevel top, Action then) =>
        top.RequestAnimationFrame(_ => top.RequestAnimationFrame(_ => then()));

    // Screenshots only (bench shots): with BENCH_HOLD_MS set, the window stays up that long with the
    // dispatcher running (a DispatcherTimer), then closes as usual.
    static void CloseAfterHold(Window window)
    {
        if (!int.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), out var ms)) { window.Close(); return; }
        DispatcherTimer.RunOnce(window.Close, TimeSpan.FromMilliseconds(Math.Max(1, ms)));
    }
}
