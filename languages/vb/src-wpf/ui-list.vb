' Task: ui-list - fill a WPF ListBox with every line of a file, select and show the middle item,
' wait for the paint, read the control back and exit.
'
' Approach: WPF (GUI tier 2), code-only (no XAML). A Window titled "Bench List" (480x640 client
' area via SizeToContent) holds a standard ListBox. All lines go in at once by setting
' ItemsSource to the String() from File.ReadAllLines, which is WPF's normal bulk path (one
' collection, no per-item notifications). The ListBox is UI-virtualized by default: its ItemsPanel
' is a VirtualizingStackPanel, so WPF creates ListBoxItem containers (and visuals) only for the
' rows on screen, not for all N items. That is the idiomatic WPF way to show a long list and the
' reason this can be much faster than a native LISTBOX, which stores every string.
' SelectedIndex = N\2 selects the item; ScrollIntoView brings it on screen (before the window is
' loaded, WPF defers that until the items are generated). After ContentRendered and a drain of the
' dispatcher queue (as in ui-window) the count, the first and last item and the selected item are
' read back through the control (Items, SelectedItem).
'
' VB.NET notes: see ui-window.vb for the WPF project settings and <STAThread>.
Imports System.IO
Imports System.Windows
Imports System.Windows.Controls
Imports System.Windows.Threading

Module Program
    <STAThread>
    Sub Main(args As String())
        Dim items = File.ReadAllLines(args(0))

        Dim app As New Application()
        Dim box As New ListBox With {.Width = 480, .Height = 640}
        Dim window As New Window With {
            .Title = "Bench List",
            .Content = box,
            .SizeToContent = SizeToContent.WidthAndHeight,
            .WindowStartupLocation = WindowStartupLocation.CenterScreen
        }

        box.ItemsSource = items                 ' bulk: the whole array becomes the items collection
        box.SelectedIndex = items.Length \ 2
        box.ScrollIntoView(box.SelectedItem)

        AddHandler window.ContentRendered,
            Sub(sender, e)
                window.Dispatcher.Invoke(Sub()
                                         End Sub, DispatcherPriority.Background)   ' drain queued render/layout work
                Dim n = box.Items.Count
                Console.Out.Write($"items={n}" & vbLf &
                                  $"first={box.Items(0)}" & vbLf &
                                  $"last={box.Items(n - 1)}" & vbLf &
                                  $"selected={box.SelectedItem}" & vbLf)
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
