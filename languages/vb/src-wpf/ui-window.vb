' Task: ui-window - open a window with a label and a button, wait for the first paint, read the
' widgets back and exit.
'
' Approach: WPF (Windows Presentation Foundation; GUI tier 2: the platform toolkit as the .NET SDK
' exposes it). Code-only WPF, no XAML: a Window titled "Bench" whose content is a 480x320 StackPanel
' (SizeToContent, so that is the client area, in device-independent pixels) holding a Label and a
' Button. WPF renders with Direct3D on its own render thread, not with WM_PAINT. The Window's
' ContentRendered event is WPF's "the window's content has been rendered for the first time"
' signal; a Dispatcher.Invoke at Background priority then drains any layout/render work still
' queued (the WPF counterpart of Application.DoEvents). The title and texts are read back from the
' elements (Title, Label.Content, Button.Content), then the window is closed; with the default
' ShutdownMode (OnLastWindowClose) that ends Application.Run.
'
' VB.NET notes: WPF is part of the Microsoft.WindowsDesktop.App shared framework (not NuGet),
' enabled by Wpf.vbproj (net10.0-windows + UseWPF, MyType Empty so no Application.xaml / My
' application framework is generated), so it exists on Windows only. Sub Main is marked
' <STAThread> as WPF requires. The program stays a console-subsystem exe so stdout reaches the
' harness. Handlers are attached with AddHandler and lambda Subs. (WinUI 3 does not support Visual
' Basic, so there is no VB WinUI variant.)
Imports System.Windows
Imports System.Windows.Controls
Imports System.Windows.Threading

Module Program
    <STAThread>
    Sub Main()
        Dim app As New Application()
        Dim label As New Label With {.Content = "Hello, World!", .Margin = New Thickness(40, 40, 0, 0)}
        Dim button As New Button With {.Content = "Quit", .HorizontalAlignment = HorizontalAlignment.Left,
                                       .Margin = New Thickness(40, 20, 0, 0), .Padding = New Thickness(12, 2, 12, 2)}
        Dim panel As New StackPanel With {.Width = 480, .Height = 320}
        panel.Children.Add(label)
        panel.Children.Add(button)
        Dim window As New Window With {
            .Title = "Bench",
            .Content = panel,
            .SizeToContent = SizeToContent.WidthAndHeight,
            .WindowStartupLocation = WindowStartupLocation.CenterScreen
        }
        AddHandler button.Click, Sub(sender, e) window.Close()

        AddHandler window.ContentRendered,
            Sub(sender, e)
                window.Dispatcher.Invoke(Sub()
                                         End Sub, DispatcherPriority.Background)   ' drain queued render/layout work
                Console.Out.Write($"window={window.Title}" & vbLf & $"label={label.Content}" & vbLf & $"button={button.Content}" & vbLf)
                Console.Out.Flush()
                CloseAfterHold(window)
            End Sub
        app.Run(window)
    End Sub

    ' Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
    ' open with the dispatcher running for that many ms (a DispatcherTimer), then close it.
    Private Sub CloseAfterHold(window As Window)
        Dim ms As Integer
        If Not Integer.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), ms) OrElse ms <= 0 Then
            window.Close()
            Return
        End If
        Dim timer As New DispatcherTimer With {.Interval = TimeSpan.FromMilliseconds(ms)}
        AddHandler timer.Tick, Sub(sender, e)
                                   timer.Stop()
                                   window.Close()
                               End Sub
        timer.Start()
    End Sub
End Module
