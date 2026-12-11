' Task: ui-list - fill a WinForms ListBox with every line of a file, select and show the middle
' item, wait for the paint, read the control back and exit.
'
' Approach: Windows Forms (GUI tier 2). A Form titled "Bench List" (480x640 client area) docks a
' standard ListBox. All lines are added in one ListBox.Items.AddRange call between
' BeginUpdate/EndUpdate (WM_SETREDRAW off), which is WinForms' bulk path; underneath it is one
' LB_ADDSTRING per item into the native Win32 LISTBOX. The native control is created first (by
' reading box.Handle): items added before that are only kept in the managed collection and pushed
' into the control at Show time without redraw off, which was many times slower. Setting
' SelectedIndex sends LB_SETCURSEL, which also scrolls the item into view. After the Shown event,
' Refresh() and DoEvents() (as in ui-window) the count, the first and last item and the selected
' item are read back through the control: SelectedIndex queries the native control (LB_GETCURSEL).
'
' VB.NET notes: see ui-window.vb for the WinForms project settings and <STAThread>.
Imports System.Drawing
Imports System.IO
Imports System.Windows.Forms

Module Program
    <STAThread>
    Sub Main(args As String())
        Dim items = File.ReadAllLines(args(0))

        Application.EnableVisualStyles()
        Using form As New Form With {.Text = "Bench List", .ClientSize = New Size(480, 640), .StartPosition = FormStartPosition.CenterScreen}
            Dim box As New ListBox With {.Dock = DockStyle.Fill, .IntegralHeight = False}
            form.Controls.Add(box)
            Dim unused = box.Handle         ' create the native LISTBOX (and the form) before filling it

            box.BeginUpdate()
            box.Items.AddRange(items)
            box.EndUpdate()
            box.SelectedIndex = items.Length \ 2    ' LB_SETCURSEL selects and scrolls into view

            AddHandler form.Shown,
                Sub(sender, e)
                    form.Refresh()
                    Application.DoEvents()
                    Dim n = box.Items.Count
                    Dim sel = box.SelectedIndex
                    Console.Out.Write($"items={n}" & vbLf &
                                      $"first={box.GetItemText(box.Items(0))}" & vbLf &
                                      $"last={box.GetItemText(box.Items(n - 1))}" & vbLf &
                                      $"selected={box.GetItemText(box.Items(sel))}" & vbLf)
                    Console.Out.Flush()
                    CloseAfterHold(form)
                End Sub
            Application.Run(form)
        End Using
    End Sub

    ' Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
    ' open with the message loop running for that many ms (a WinForms timer), then close it.
    Private Sub CloseAfterHold(form As Form)
        Dim ms As Integer
        If Not Integer.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), ms) OrElse ms <= 0 Then
            form.Close()
            Return
        End If
        Dim timer As New Timer With {.Interval = ms}
        AddHandler timer.Tick, Sub(sender, e)
                                   timer.Stop()
                                   form.Close()
                               End Sub
        timer.Start()
    End Sub
End Module
