/*
 * Task: ui-list - fill an AWT List with every line of a file, select and show the middle item,
 * wait for the paint, read the control back and exit.
 *
 * Approach: AWT (java.awt, the JDK's original toolkit; part of every JDK: GUI tier 1).
 * java.awt.List is AWT's standard list control and has a heavyweight peer: a native Win32
 * LISTBOX on Windows, its own X11 window drawn by the JDK on Linux, and a JDK-drawn list in the
 * NSWindow on macOS.
 *
 * Bulk insert: java.awt.List has no addAll and no way to suspend redraw (no BeginUpdate /
 * WM_SETREDRAW equivalent in its API); add(String) is the only way in. What AWT does offer is
 * that a List without a peer only stores the strings in a Java Vector: when the peer is created
 * (frame.pack -> addNotify), it receives all items at once (on Windows WListPeer passes them to
 * the native LISTBOX in a single addItems call). So every line is added before the frame is
 * packed, which is the closest AWT gets to a bulk insert with redraw off. The middle item is
 * then selected and scrolled into view (select + makeVisible).
 *
 * First paint: the List overrides paint(Graphics), which AWT calls after the OS asked the control
 * to paint (on Windows after the native LISTBOX has drawn itself); the first call counts down a
 * latch. The main thread waits for it, then an EDT task flushes drawing with Toolkit.sync and
 * reads the control back: the count and texts come from the List, the selection from its peer.
 *
 * Java notes: components are built on the event dispatch thread (invokeAndWait lets the main
 * thread wait). System.exit(0) ends the JVM without AWT's auto-shutdown delay.
 */
import java.awt.Insets;
import java.awt.EventQueue;
import java.awt.Frame;
import java.awt.Graphics;
import java.awt.List;
import java.awt.Toolkit;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.CountDownLatch;

public class UiList {
    private static final CountDownLatch painted = new CountDownLatch(1);
    private static Frame frame;
    private static List list;
    private static String report;

    public static void main(String[] args) throws Exception {
        java.util.List<String> items = Files.readAllLines(Path.of(args[0]), StandardCharsets.US_ASCII);

        EventQueue.invokeAndWait(() -> {
            list = new List(0, false) {               // single selection
                @Override
                public void paint(Graphics g) {
                    super.paint(g);
                    painted.countDown();              // first (and any later) paint from the OS
                }
            };
            for (String item : items) list.add(item); // no peer yet: stored only, no redraw
            frame = new Frame("Bench List");
            frame.add(list);                          // BorderLayout.CENTER fills the frame
            frame.pack();                             // creates the peers: all items in one go
            // java.awt.List sizes itself by row count (4 rows when given 0) and ignores a preferred
            // size, so set the frame size directly: a 480x640 inside, like the other toolkits.
            Insets in = frame.getInsets();
            frame.setSize(480 + in.left + in.right, 640 + in.top + in.bottom);
            frame.setLocationRelativeTo(null);
            int mid = items.size() / 2;
            list.select(mid);
            list.makeVisible(mid);
            frame.setVisible(true);
        });

        painted.await();

        EventQueue.invokeAndWait(() -> {
            Toolkit.getDefaultToolkit().sync();
            int n = list.getItemCount();
            report = "items=" + n + "\nfirst=" + list.getItem(0) + "\nlast=" + list.getItem(n - 1)
                    + "\nselected=" + list.getSelectedItem() + "\n";
        });

        System.out.print(report);
        System.out.flush();

        holdForScreenshot();
        EventQueue.invokeAndWait(() -> frame.dispose());
        System.exit(0);
    }

    /** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
     *  open for that many ms, then return. AWT has no timer class of its own; its event loop runs on
     *  its own thread (the EDT), so waiting here on the main thread keeps the window live and
     *  repainting. */
    static void holdForScreenshot() throws InterruptedException {
        String ms = System.getenv("BENCH_HOLD_MS");
        if (ms == null || ms.isBlank()) return;
        Thread.sleep(Long.parseLong(ms.trim()));
    }
}
