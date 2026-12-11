// Task: ui-window - open a window with a label and a button, wait for the first paint, read the
// widgets back and exit. Third-party variant gui-avalonia: Avalonia 12.2 (NuGet), code-only.
//
// Approach: an Avalonia Application with the Fluent theme, started with the classic desktop
// lifetime (the standard Avalonia entry point; it ends when the main window closes). The window
// "Bench" has a 480x320 client area (Avalonia's Width/Height are the client size) with a TextBlock
// and a Button in a StackPanel. First paint: after the Opened event, two
// TopLevel.RequestAnimationFrame callbacks. Avalonia runs the callbacks before it renders a frame,
// so the second one runs after the first frame has been rendered and presented. The title and
// texts are read back from the controls (Window.Title, TextBlock.Text, Button.Content).
//
// C# notes: code-only, so no XAML compiler and no App.axaml: the theme is added in
// Application.Initialize. Plain net11.0 (Avalonia has its own Win32, X11 and macOS back ends); the
// program stays a console-subsystem exe so stdout reaches the harness.
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Layout;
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
        var label = new TextBlock { Text = "Hello, World!", VerticalAlignment = VerticalAlignment.Center };
        var button = new Button { Content = "Quit" };
        var window = new Window
        {
            Title = "Bench", Width = 480, Height = 320, CanResize = false,
            WindowStartupLocation = WindowStartupLocation.CenterScreen,
            Content = new StackPanel
            {
                Orientation = Orientation.Horizontal, Spacing = 24,
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
                Children = { label, button },
            },
        };
        button.Click += (_, _) => window.Close();
        window.Opened += (_, _) => AfterFirstFrame(window, () =>
        {
            Console.Out.Write($"window={window.Title}\nlabel={label.Text}\nbutton={button.Content}\n");
            Console.Out.Flush();
            CloseAfterHold(window);
        });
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
