' Task: ui-list - fill a list with every line of a file, select and show the middle item, wait
' for the paint, read the control back and exit. Third-party variant gui-avalonia: Avalonia 12.2
' (NuGet), code-only.
'
' Approach: Avalonia's standard ListBox in a window "Bench List" (480x640 client area). All lines
' go in at once as the ListBox's ItemsSource (a String()), Avalonia's bulk path; the ListBox's
' default panel is a VirtualizingStackPanel, so only the rows in view get containers. The middle
' item is selected with SelectedIndex and scrolled into view with ScrollIntoView once the window
' is open. First paint as in ui-window: after Opened, two RequestAnimationFrame callbacks. The
' count, item 0, item N-1 and the selected item are read back through the control (ItemCount,
' Items, SelectedItem).
'
' VB.NET notes: see ui-window.vb (code-only Application, classic desktop lifetime, console exe).
Imports System.IO
Imports Avalonia
Imports Avalonia.Controls
Imports Avalonia.Controls.ApplicationLifetimes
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
        Dim items = File.ReadAllLines(desktop.Args(0))
        Dim middle = items.Length \ 2
        Dim box As New ListBox With {.ItemsSource = items, .SelectedIndex = middle}
        Dim window As New Window With {
            .Title = "Bench List", .Width = 480, .Height = 640,
            .WindowStartupLocation = WindowStartupLocation.CenterScreen, .Content = box}
        AddHandler window.Opened,
            Sub(sender, e)
                box.ScrollIntoView(middle)
                AfterFirstFrame(window,
                    Sub()
                        Dim n = box.ItemCount
                        Console.Out.Write($"items={n}" & vbLf & $"first={box.Items(0)}" & vbLf &
                                          $"last={box.Items(n - 1)}" & vbLf & $"selected={box.SelectedItem}" & vbLf)
                        Console.Out.Flush()
                        CloseAfterHold(window)
                    End Sub)
            End Sub
        desktop.MainWindow = window
        MyBase.OnFrameworkInitializationCompleted()
    End Sub
End Class
