// Task: ui-window - open a window with a label and a button, wait for the first paint, read the
// widgets back and exit.
//
// Approach: WPF (Windows Presentation Foundation; GUI tier 2: the platform toolkit as the .NET SDK
// exposes it). Code-only WPF, no XAML: a Window titled "Bench" whose content is a 480x320 StackPanel
// (SizeToContent, so that is the client area, in device-independent pixels) holding a Label and a
// Button. WPF renders with Direct3D on its own render thread, not with WM_PAINT. The Window's
// ContentRendered event is WPF's "the window's content has been rendered for the first time"
// signal; a Dispatcher.Invoke at Background priority then drains any layout/render work still queued
// (the WPF counterpart of Application.DoEvents). The title and texts are read back from the
// elements (Title, Label.Content, Button.Content), then the window is closed; with the default
// ShutdownMode (OnLastWindowClose) that ends Application.Run.
//
// C# notes: WPF is part of the Microsoft.WindowsDesktop.App shared framework (not NuGet), enabled by
// Wpf.csproj (net10.0-windows + UseWPF), so it exists on Windows only. The UI thread must be an STA
// thread, hence an explicit [STAThread] Main. The program stays a console-subsystem exe so stdout
// reaches the harness.
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

static class Program
{
    [STAThread]
    static void Main()
    {
        var app = new Application();
        var label = new Label { Content = "Hello, World!", Margin = new Thickness(40, 40, 0, 0) };
        var button = new Button { Content = "Quit", HorizontalAlignment = HorizontalAlignment.Left, Margin = new Thickness(40, 20, 0, 0), Padding = new Thickness(12, 2, 12, 2) };
        var panel = new StackPanel { Width = 480, Height = 320 };
        panel.Children.Add(label);
        panel.Children.Add(button);
        var window = new Window
        {
            Title = "Bench",
            Content = panel,
            SizeToContent = SizeToContent.WidthAndHeight,
            WindowStartupLocation = WindowStartupLocation.CenterScreen,
        };
        button.Click += (_, _) => window.Close();

        window.ContentRendered += (_, _) =>
        {
            window.Dispatcher.Invoke(() => { }, DispatcherPriority.Background);   // drain queued render/layout work
            Console.Out.Write($"window={window.Title}\nlabel={label.Content}\nbutton={button.Content}\n");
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
