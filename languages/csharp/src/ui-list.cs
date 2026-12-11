// Task: ui-list - fill a WinForms ListBox with every line of a file, select and show the middle
// item, wait for the paint, read the control back and exit.
//
// Approach: Windows Forms (GUI tier 2). A Form titled "Bench List" (480x640 client area) docks a
// standard ListBox. All lines are added in one ListBox.Items.AddRange call between
// BeginUpdate/EndUpdate (WM_SETREDRAW off), which is WinForms' bulk path; underneath it is one
// LB_ADDSTRING per item into the native Win32 LISTBOX. The native control is created first (by
// reading box.Handle): items added before that are only kept in the managed collection and pushed
// into the control at Show time *without* redraw off, which repaints the scrollbar per item and was
// 5-90x slower here. Setting SelectedIndex sends LB_SETCURSEL, which also scrolls the item into
// view. After the Shown event, Refresh() and DoEvents() (as in
// ui-window) the count, the first and last item and the selected item are read back through the
// control: SelectedIndex queries the native control (LB_GETCURSEL).
//
// C# notes: see ui-window.cs for the WinForms project settings, [STAThread] and Native AOT.
using System.Drawing;
using System.Windows.Forms;

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        string[] items = File.ReadAllLines(args[0]);

        Application.EnableVisualStyles();
        using var form = new Form { Text = "Bench List", ClientSize = new Size(480, 640), StartPosition = FormStartPosition.CenterScreen };
        var box = new ListBox { Dock = DockStyle.Fill, IntegralHeight = false };
        form.Controls.Add(box);
        _ = box.Handle;                 // create the native LISTBOX (and the form) before filling it

        box.BeginUpdate();
        box.Items.AddRange(items);
        box.EndUpdate();
        box.SelectedIndex = items.Length / 2;   // LB_SETCURSEL selects and scrolls into view

        form.Shown += (_, _) =>
        {
            form.Refresh();
            Application.DoEvents();
            int n = box.Items.Count;
            int sel = box.SelectedIndex;
            Console.Out.Write($"items={n}\nfirst={box.GetItemText(box.Items[0])}\nlast={box.GetItemText(box.Items[n - 1])}\nselected={box.GetItemText(box.Items[sel])}\n");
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
