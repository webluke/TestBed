/*
 * Task: ui-list - fill the toolkit's list control with every line of a file, select and show the
 * middle item, wait for the paint, read the control back and exit.
 * Third-party variant gui-swt: Eclipse SWT 3.136 (native widgets: Win32, GTK 3, Cocoa).
 *
 * Approach: SWT's control for long lists is a virtual Table (SWT.VIRTUAL, one column, no header):
 * it is given the item count (setItemCount) and fills a row from the lines in its SWT.SetData
 * listener when the row is first needed, which is SWT's documented way to show many items (a
 * Win32 list view in owner-data mode, a GtkTreeView, an NSTableView). The middle row is selected
 * and showSelection() scrolls it into view; the 480x640 shell "Bench List" is opened, and after
 * the table's first SWT.Paint (then the pending events) the count, the first and last items and
 * the selected item are read back through the table (getItem(i).getText(), getSelection()). SWT is
 * single-threaded: main() is the UI thread and runs the event loop itself.
 */
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.eclipse.swt.SWT;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.Table;
import org.eclipse.swt.widgets.TableColumn;
import org.eclipse.swt.widgets.TableItem;

public class UiList {
    static boolean painted, held;

    public static void main(String[] args) throws Exception {
        List<String> items = Files.readAllLines(Path.of(args[0]), StandardCharsets.US_ASCII);

        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("Bench List");
        shell.setLayout(new FillLayout());
        Table table = new Table(shell, SWT.VIRTUAL | SWT.SINGLE | SWT.FULL_SELECTION | SWT.BORDER);
        TableColumn column = new TableColumn(table, SWT.LEFT);
        column.setWidth(440);
        table.addListener(SWT.SetData, e -> {
            TableItem item = (TableItem) e.item;
            item.setText(items.get(table.indexOf(item)));
        });
        table.setItemCount(items.size());
        int mid = items.size() / 2;
        table.setSelection(mid);
        shell.setSize(shell.computeTrim(0, 0, 480, 640).width, shell.computeTrim(0, 0, 480, 640).height);

        table.addListener(SWT.Paint, e -> painted = true);
        shell.open();
        table.showSelection();
        while (!painted) if (!display.readAndDispatch()) display.sleep();
        while (display.readAndDispatch()) { }

        int n = table.getItemCount();
        TableItem[] selected = table.getSelection();
        System.out.print("items=" + n + "\nfirst=" + table.getItem(0).getText() + "\nlast=" + table.getItem(n - 1).getText()
                + "\nselected=" + (selected.length == 0 ? "" : selected[0].getText()) + "\n");
        System.out.flush();

        String ms = System.getenv("BENCH_HOLD_MS");                 // screenshots only
        if (ms != null && !ms.isBlank()) {
            display.timerExec(Integer.parseInt(ms.trim()), () -> held = true);
            while (!held) if (!display.readAndDispatch()) display.sleep();
        }
        shell.dispose();
        display.dispose();
    }
}
