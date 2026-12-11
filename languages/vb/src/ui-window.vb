' Task: ui-window - open a window with a label and a button, wait for the first paint, read the
' widgets back and exit.
'
' Approach: Windows Forms (GUI tier 2: the platform toolkit as the .NET SDK exposes it). A Form
' titled "Bench" with a 480x320 client area holds a Label and a Button. The Form's Shown event
' fires after the window is first displayed; Refresh() then forces a synchronous WM_PAINT of the
' form and its children, and Application.DoEvents() drains anything still queued. The title and
' texts are read back from the controls' Text properties, then the form is closed, which ends
' Application.Run.
'
' VB.NET notes: WinForms is part of the Microsoft.WindowsDesktop.App shared framework (not NuGet),
' enabled for ui-* tasks only by Bench.vbproj (net10.0-windows + UseWindowsForms, MyType Empty so
' the VB "application framework" is not generated), so it exists on Windows only. Sub Main is
' marked <STAThread> as WinForms requires. The program stays a console-subsystem exe so stdout
' reaches the harness. Handlers are attached with AddHandler and lambda Subs instead of WithEvents
' fields, to keep everything in Main as in the other languages.
Imports System.Drawing
Imports System.Windows.Forms

Module Program
    <STAThread>
    Sub Main()
        Application.EnableVisualStyles()
        Using form As New Form With {.Text = "Bench", .ClientSize = New Size(480, 320), .StartPosition = FormStartPosition.CenterScreen}
            Dim label As New Label With {.Text = "Hello, World!", .AutoSize = True, .Location = New Point(40, 40)}
            Dim button As New Button With {.Text = "Quit", .AutoSize = True, .Location = New Point(40, 100)}
            AddHandler button.Click, Sub(sender, e) form.Close()
            form.Controls.Add(label)
            form.Controls.Add(button)

            AddHandler form.Shown,
                Sub(sender, e)
                    form.Refresh()          ' synchronous paint of the form and its children
                    Application.DoEvents()
                    Console.Out.Write($"window={form.Text}" & vbLf & $"label={label.Text}" & vbLf & $"button={button.Text}" & vbLf)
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
