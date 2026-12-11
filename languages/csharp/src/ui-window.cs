// Task: ui-window - open a window with a label and a button, wait for the first paint, read the
// widgets back and exit.
//
// Approach: Windows Forms (GUI tier 2: the platform toolkit as the .NET SDK exposes it). A Form
// titled "Bench" with a 480x320 client area holds a Label and a Button. The Form's Shown event
// fires after the window is first displayed; Refresh() then forces a synchronous WM_PAINT of the
// form and its children, and Application.DoEvents() drains anything still queued. The title and
// texts are read back from the controls' Text properties, then the form is closed, which ends
// Application.Run.
//
// C# notes: WinForms is part of the Microsoft.WindowsDesktop.App shared framework (not NuGet),
// enabled for ui-* tasks only by Bench.csproj (net10.0-windows + UseWindowsForms), so it exists on
// Windows only. The UI thread must be an STA thread, hence an explicit [STAThread] Main instead of
// top-level statements. The program stays a console-subsystem exe so stdout reaches the harness.
// Under Native AOT, WinForms is not officially supported (the SDK's trimming error is suppressed
// in Bench.csproj); this simple form works there anyway.
using System.Drawing;
using System.Windows.Forms;

static class Program
{
    [STAThread]
    static void Main()
    {
        Application.EnableVisualStyles();
        using var form = new Form { Text = "Bench", ClientSize = new Size(480, 320), StartPosition = FormStartPosition.CenterScreen };
        var label = new Label { Text = "Hello, World!", AutoSize = true, Location = new Point(40, 40) };
        var button = new Button { Text = "Quit", AutoSize = true, Location = new Point(40, 100) };
        button.Click += (_, _) => form.Close();
        form.Controls.Add(label);
        form.Controls.Add(button);

        form.Shown += (_, _) =>
        {
            form.Refresh();             // synchronous paint of the form and its children
            Application.DoEvents();
            Console.Out.Write($"window={form.Text}\nlabel={label.Text}\nbutton={button.Text}\n");
            Console.Out.Flush();
            CloseAfterHold(form);
        };
        Application.Run(form);
    }

    // Screenshots only (bench shots): with BENCH_HOLD_MS set, the form stays up that long with the
    // message loop running (a WinForms Timer), then closes as usual.
    static void CloseAfterHold(Form form)
    {
        if (!int.TryParse(Environment.GetEnvironmentVariable("BENCH_HOLD_MS"), out var ms)) { form.Close(); return; }
        var timer = new System.Windows.Forms.Timer { Interval = Math.Max(1, ms) };
        timer.Tick += (_, _) => { timer.Dispose(); form.Close(); };
        timer.Start();
    }
}
