// The per-OS part of the gui-maui variant, shared by every task: the code-only entry point (no
// App.xaml, no Platforms/ folder), the MauiApp builder, and the first-frame hook.
//
// Every task file defines `BenchApp : Microsoft.Maui.Controls.Application` and builds its window in
// CreateWindow. Program.Args carries the command line into it (MAUI has no portable way to read it).
//
// First paint: MAUI has no frame callback of its own, so after the page's Loaded event (the native
// view is in the window) this waits for the platform's second frame:
//   Windows       Microsoft.UI.Xaml.Media.CompositionTarget.Rendering, as in the WinUI 3 variant;
//   Mac Catalyst  a CADisplayLink on the main run loop (Core Animation's per-frame callback).
// The second callback runs after the first frame has been drawn.
using Microsoft.Maui.Hosting;

static partial class Program
{
    public static string[] Args = [];

    public static MauiApp CreateMauiApp()
    {
        var builder = MauiApp.CreateBuilder();
        builder.UseMauiApp<BenchApp>();
        return builder.Build();
    }

    /// <summary>Runs <paramref name="then"/> on the UI thread once the page's first frame is on screen.</summary>
    public static void AfterFirstFrame(Microsoft.Maui.Controls.VisualElement page, Action then)
    {
        bool started = false;
        void Start()
        {
            if (started) return;
            started = true;
            Platform.OnSecondFrame(then);
        }
        if (page.IsLoaded) Start(); else page.Loaded += (_, _) => Start();
    }

    /// <summary>Writes the task's result lines, then holds the window for screenshots (BENCH_HOLD_MS,
    /// bench shots only) and exits with status 0.</summary>
    public static void Finish(string output)
    {
        // The raw stdout stream. On Mac Catalyst .NET's Console (Out and OpenStandardOutput alike)
        // writes to the system log instead, so there it is file descriptor 1 itself.
        using (var stdout = OperatingSystem.IsMacCatalyst()
            ? new FileStream(new Microsoft.Win32.SafeHandles.SafeFileHandle(1, ownsHandle: false), FileAccess.Write)
            : Console.OpenStandardOutput())
        {
            var bytes = System.Text.Encoding.UTF8.GetBytes(output);
            stdout.Write(bytes, 0, bytes.Length);
            stdout.Flush();
        }
        if (int.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), out var hold))
        {
            var app = Microsoft.Maui.Controls.Application.Current!;
            app.Dispatcher.StartTimer(TimeSpan.FromMilliseconds(Math.Max(1, hold)), () => { Quit(); return false; });
            return;
        }
        Quit();
    }

    /// <summary>Reports a failure on stderr and exits with status 1.</summary>
    public static void Fail(Exception e)
    {
        Console.Error.WriteLine(e);
        Console.Error.Flush();
        Environment.Exit(1);
    }

    static void Quit()
    {
        Console.Out.Flush();
        Environment.Exit(0);
    }
}

#if WINDOWS
static partial class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        Args = args;
        WinRT.ComWrappersSupport.InitializeComWrappers();
        Microsoft.UI.Xaml.Application.Start(_ =>
        {
            SynchronizationContext.SetSynchronizationContext(
                new Microsoft.UI.Dispatching.DispatcherQueueSynchronizationContext(Microsoft.UI.Dispatching.DispatcherQueue.GetForCurrentThread()));
            new WinApp();
        });
    }
}

// MAUI's WinUI application class, created in code instead of from App.xaml. Without App.xaml there
// is no generated XamlTypeInfo, so this class is the app's XAML metadata provider: it asks WinUI's
// own controls provider and the two that MAUI ships (Microsoft.Maui and Microsoft.Maui.Controls,
// whose control templates name MAUI types), as the generated one would.
sealed class WinApp : Microsoft.Maui.MauiWinUIApplication, Microsoft.UI.Xaml.Markup.IXamlMetadataProvider
{
    readonly Microsoft.UI.Xaml.Markup.IXamlMetadataProvider[] providers =
    [
        new Microsoft.UI.Xaml.XamlTypeInfo.XamlControlsXamlMetaDataProvider(),
        new Microsoft.Maui.Core_XamlTypeInfo.XamlMetaDataProvider(),
        new Microsoft.Maui.Controls.Controls_Core_XamlTypeInfo.XamlMetaDataProvider(),
    ];
    public Microsoft.UI.Xaml.Markup.IXamlType? GetXamlType(Type type)
    {
        foreach (var p in providers) if (p.GetXamlType(type) is { } t) return t;
        return null;
    }
    public Microsoft.UI.Xaml.Markup.IXamlType? GetXamlType(string fullName)
    {
        foreach (var p in providers) if (p.GetXamlType(fullName) is { } t) return t;
        return null;
    }
    public Microsoft.UI.Xaml.Markup.XmlnsDefinition[] GetXmlnsDefinitions() =>
        [.. providers.SelectMany(p => p.GetXmlnsDefinitions())];

    public WinApp()
    {
        // A failure inside WinUI otherwise ends the process with a bare stowed-exception code.
        UnhandledException += (_, e) => { Console.Error.WriteLine(e.Exception); Console.Error.Flush(); };
    }

    protected override MauiApp CreateMauiApp() => Program.CreateMauiApp();

    protected override void OnLaunched(Microsoft.UI.Xaml.LaunchActivatedEventArgs args)
    {
        Resources.MergedDictionaries.Add(new Microsoft.UI.Xaml.Controls.XamlControlsResources());
        base.OnLaunched(args);
    }
}

static class Platform
{
    public static void OnSecondFrame(Action then)
    {
        int frames = 0;
        void OnRendering(object? sender, object e)
        {
            if (++frames < 2) return;
            Microsoft.UI.Xaml.Media.CompositionTarget.Rendering -= OnRendering;
            then();
        }
        Microsoft.UI.Xaml.Media.CompositionTarget.Rendering += OnRendering;
    }
}
#elif MACCATALYST
static partial class Program
{
    static void Main(string[] args)
    {
        Args = args;
        UIKit.UIApplication.Main(args, null, typeof(AppDelegate));
    }
}

[Foundation.Register("AppDelegate")]
sealed class AppDelegate : Microsoft.Maui.MauiUIApplicationDelegate
{
    protected override MauiApp CreateMauiApp() => Program.CreateMauiApp();
}

// The UIKit scene lifecycle (named in Info.plist), which the Mac Catalyst 27 SDK requires.
[Foundation.Register("SceneDelegate")]
sealed class SceneDelegate : Microsoft.Maui.MauiUISceneDelegate
{
}

static class Platform
{
    public static void OnSecondFrame(Action then)
    {
        int frames = 0;
        CoreAnimation.CADisplayLink? link = null;
        link = CoreAnimation.CADisplayLink.Create(() =>
        {
            if (++frames < 2) return;
            link!.Invalidate();
            then();
        });
        link.AddToRunLoop(Foundation.NSRunLoop.Main, Foundation.NSRunLoopMode.Common);
    }
}
#endif
