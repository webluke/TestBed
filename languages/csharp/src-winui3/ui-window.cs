// Task: ui-window - open a window with a label and a button, wait for the first paint, read the
// widgets back and exit.
//
// Approach: WinUI 3, the UI framework of the Windows App SDK (GUI tier 2 by kind: Microsoft's
// current platform toolkit, but it comes as a THIRD-PARTY NuGet package, Microsoft.WindowsAppSDK,
// not with .NET or the Windows SDK). Code-only WinUI (no XAML files): Main starts the XAML
// framework with Application.Start; App.OnLaunched creates a Window titled "Bench" whose content is
// a StackPanel with a TextBlock (WinUI's label) and a Button, sizes the client area to 480x320
// (physical pixels, AppWindow.ResizeClient) and activates it. WinUI renders through the DirectComposition
// compositor, not WM_PAINT, and has no "first frame shown" event: once the content's Loaded event
// has fired (layout done, element in the live tree), CompositionTarget.Rendering is raised once
// per frame just before it is drawn. The program waits for the second Rendering callback, i.e.
// until the first frame with the content has been submitted. The title (AppWindow.Title, the
// native window's caption) and the texts are then read back from the elements, the window is
// closed and Application.Exit() ends Application.Start.
//
// C# notes: Microsoft.WindowsAppSDK 2.4.0, unpackaged (WindowsPackageType=None) and
// framework-dependent: the WinUI binaries are in the Windows App Runtime 2.4 framework package
// installed on the machine, located at start-up by the SDK's auto-generated bootstrapper (see
// WinUI3.csproj). A code-only app needs three things the XAML templates normally generate: its own
// [STAThread] Main (DISABLE_XAML_GENERATED_MAIN), a DispatcherQueue SynchronizationContext, and an
// App that implements IXamlMetadataProvider by forwarding to XamlControlsXamlMetaDataProvider and
// merges XamlControlsResources (the default control styles). The program stays a console-subsystem
// exe so stdout reaches the harness.
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Markup;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.XamlTypeInfo;
using Windows.Graphics;

static class Program
{
    [STAThread]
    static void Main()
    {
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

        var label = new TextBlock { Text = "Hello, World!", Margin = new Thickness(40, 40, 0, 0) };
        var button = new Button { Content = "Quit", Margin = new Thickness(40, 20, 0, 0) };
        var panel = new StackPanel();
        panel.Children.Add(label);
        panel.Children.Add(button);
        var window = new Window { Title = "Bench", Content = panel };
        window.AppWindow.ResizeClient(new SizeInt32(480, 320));
        button.Click += (_, _) => window.Close();

        int frames = 0;
        void OnRendering(object? sender, object e)
        {
            if (++frames < 2) return;                   // 2nd frame: the first one has been drawn
            CompositionTarget.Rendering -= OnRendering;
            Console.Out.Write($"window={window.AppWindow.Title}\nlabel={label.Text}\nbutton={button.Content}\n");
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
        panel.Loaded += (_, _) => CompositionTarget.Rendering += OnRendering;

        window.Activate();
    }
}
