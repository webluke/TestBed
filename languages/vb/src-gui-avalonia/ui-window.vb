' Task: ui-window - open a window with a label and a button, wait for the first paint, read the
' widgets back and exit. Third-party variant gui-avalonia: Avalonia 12.2 (NuGet), code-only.
'
' Approach: an Avalonia Application with the Fluent theme, started with the classic desktop
' lifetime (the standard Avalonia entry point; it ends when the main window closes). The window
' "Bench" has a 480x320 client area (Avalonia's Width/Height are the client size) with a TextBlock
' and a Button in a StackPanel. First paint: after the Opened event, two
' TopLevel.RequestAnimationFrame callbacks. Avalonia runs the callbacks before it renders a frame,
' so the second one runs after the first frame has been rendered and presented. The title and
' texts are read back from the controls (Window.Title, TextBlock.Text, Button.Content).
'
' VB.NET notes: Avalonia has no VB templates and its XAML compiler does not generate VB, so
' everything is built in code: App Inherits Application and adds the theme in Initialize.
' Handlers are attached with AddHandler and lambda Subs. Plain net11.0 (Avalonia has its own
' Win32, X11 and macOS back ends); the program stays a console-subsystem exe so stdout reaches the
' harness.
Imports Avalonia
Imports Avalonia.Controls
Imports Avalonia.Controls.ApplicationLifetimes
Imports Avalonia.Layout
Imports Avalonia.Themes.Fluent
Imports Avalonia.Threading

Module Program
    <STAThread>
    Function Main(args As String()) As Integer
        Return AppBuilder.Configure(Of App)().UsePlatformDetect().StartWithClassicDesktopLifetime(args)
    End Function

    ' Runs andThen on the UI thread once the window's first frame has been rendered.
    Sub AfterFirstFrame(top As TopLevel, andThen As Action)
        top.RequestAnimationFrame(Sub(t1) top.RequestAnimationFrame(Sub(t2) andThen()))
    End Sub

    ' Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
    ' open with the dispatcher running for that many ms (a DispatcherTimer), then close it.
    Sub CloseAfterHold(window As Window)
        Dim ms As Integer
        If Not Integer.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), ms) OrElse ms <= 0 Then
            window.Close()
            Return
        End If
        DispatcherTimer.RunOnce(Sub() window.Close(), TimeSpan.FromMilliseconds(ms))
    End Sub
End Module

Public NotInheritable Class App
    Inherits Application

    Public Overrides Sub Initialize()
        Styles.Add(New FluentTheme())
    End Sub

    Public Overrides Sub OnFrameworkInitializationCompleted()
        Dim desktop = TryCast(ApplicationLifetime, IClassicDesktopStyleApplicationLifetime)
        If desktop Is Nothing Then Return
        Dim label As New TextBlock With {.Text = "Hello, World!", .VerticalAlignment = VerticalAlignment.Center}
        Dim button As New Button With {.Content = "Quit"}
        Dim panel As New StackPanel With {
            .Orientation = Orientation.Horizontal, .Spacing = 24,
            .HorizontalAlignment = HorizontalAlignment.Center, .VerticalAlignment = VerticalAlignment.Center}
        panel.Children.Add(label)
        panel.Children.Add(button)
        Dim window As New Window With {
            .Title = "Bench", .Width = 480, .Height = 320, .CanResize = False,
            .WindowStartupLocation = WindowStartupLocation.CenterScreen, .Content = panel}
        AddHandler button.Click, Sub(sender, e) window.Close()
        AddHandler window.Opened,
            Sub(sender, e)
                AfterFirstFrame(window,
                    Sub()
                        Console.Out.Write($"window={window.Title}" & vbLf & $"label={label.Text}" & vbLf & $"button={button.Content}" & vbLf)
                        Console.Out.Flush()
                        CloseAfterHold(window)
                    End Sub)
            End Sub
        desktop.MainWindow = window
        MyBase.OnFrameworkInitializationCompleted()
    End Sub
End Class
