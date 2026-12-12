/*
 * Task: ui-window - open a window with a label and a button, wait for the first paint, read the
 * widgets back and exit.
 * Third-party variant gui-swt: Eclipse SWT 3.136 (native widgets: Win32, GTK 3, Cocoa).
 *
 * Approach: a Shell titled "Bench" with an inner size of 480x320 holding a Label and a Button
 * (Quit) centred by a GridLayout. SWT is single-threaded: main() is the UI thread and runs the
 * event loop itself (readAndDispatch, sleep), so the flow stays a plain script. "Painted" is the
 * toolkit's own event: the shell's first SWT.Paint. On Windows the label and the button are child
 * windows with paint messages of their own, so the events still pending after it are drained
 * before the texts are read back from getText(). macOS needs -XstartOnFirstThread (the run line
 * has it), as Cocoa's main thread must run the UI.
 */
import org.eclipse.swt.SWT;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.Button;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.Shell;

public class UiWindow {
    static boolean painted, held;

    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("Bench");
        shell.setLayout(new GridLayout(1, false));
        Label label = new Label(shell, SWT.CENTER);
        label.setText("Hello, World!");
        label.setLayoutData(new GridData(SWT.FILL, SWT.END, true, true));
        Button button = new Button(shell, SWT.PUSH);
        button.setText("Quit");
        button.setLayoutData(new GridData(SWT.CENTER, SWT.BEGINNING, true, true));
        button.addListener(SWT.Selection, e -> shell.close());
        shell.setSize(shell.computeTrim(0, 0, 480, 320).width, shell.computeTrim(0, 0, 480, 320).height);

        shell.addListener(SWT.Paint, e -> painted = true);
        shell.open();
        while (!painted) if (!display.readAndDispatch()) display.sleep();
        while (display.readAndDispatch()) { }

        System.out.print("window=" + shell.getText() + "\nlabel=" + label.getText() + "\nbutton=" + button.getText() + "\n");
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
