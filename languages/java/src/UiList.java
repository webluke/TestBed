/*
 * Task: ui-list - fill a Swing JList with every line of a file, select and show the middle item,
 * wait for the paint, read the control back and exit.
 *
 * Approach: Swing (javax.swing, part of every JDK: GUI tier 1). All lines go into a
 * DefaultListModel with one addAll call (a single bulk "interval added" event), and the model is
 * shown by a JList inside a JScrollPane. JList only paints the visible rows; setting a prototype
 * cell value gives it fixed row sizes, which is Swing's documented way to keep a long list from
 * measuring every row. The middle item is selected and scrolled into view with
 * ensureIndexIsVisible, the frame is shown, and a second EDT task forces the first paint
 * (paintImmediately + Toolkit.sync) before reading the control back through its model.
 *
 * Java notes: all Swing calls run on the event dispatch thread (invokeAndWait lets the main
 * thread wait for each step). System.exit(0) ends the JVM without AWT's auto-shutdown delay.
 */
import java.awt.Dimension;
import java.awt.Toolkit;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import javax.swing.DefaultListModel;
import javax.swing.JFrame;
import javax.swing.JList;
import javax.swing.JScrollPane;
import javax.swing.ListSelectionModel;
import javax.swing.SwingUtilities;
import javax.swing.Timer;

public class UiList {
    private static JFrame frame;
    private static JList<String> list;
    private static String report;

    public static void main(String[] args) throws Exception {
        List<String> items = Files.readAllLines(Path.of(args[0]), StandardCharsets.US_ASCII);

        SwingUtilities.invokeAndWait(() -> {
            frame = new JFrame("Bench List");
            frame.setDefaultCloseOperation(JFrame.DISPOSE_ON_CLOSE);
            var model = new DefaultListModel<String>();
            model.addAll(items);
            list = new JList<>(model);
            list.setSelectionMode(ListSelectionModel.SINGLE_SELECTION);
            if (!items.isEmpty()) list.setPrototypeCellValue(items.getFirst());
            var scroll = new JScrollPane(list);
            scroll.setPreferredSize(new Dimension(480, 640));
            frame.setContentPane(scroll);
            frame.pack();
            frame.setLocationRelativeTo(null);
            int mid = items.size() / 2;
            list.setSelectedIndex(mid);
            list.ensureIndexIsVisible(mid);
            frame.setVisible(true);
        });

        SwingUtilities.invokeAndWait(() -> {
            var root = frame.getRootPane();
            root.paintImmediately(0, 0, root.getWidth(), root.getHeight());
            Toolkit.getDefaultToolkit().sync();
            var m = list.getModel();
            int n = m.getSize();
            report = "items=" + n + "\nfirst=" + m.getElementAt(0) + "\nlast=" + m.getElementAt(n - 1)
                    + "\nselected=" + list.getSelectedValue() + "\n";
        });

        System.out.print(report);
        System.out.flush();

        holdForScreenshot();
        SwingUtilities.invokeAndWait(() -> frame.dispose());
        System.exit(0);
    }

    /** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
     *  open with the event loop running for that many ms (a Swing timer on the EDT), then return. */
    static void holdForScreenshot() throws InterruptedException {
        String ms = System.getenv("BENCH_HOLD_MS");
        if (ms == null || ms.isBlank()) return;
        var done = new CountDownLatch(1);
        SwingUtilities.invokeLater(() -> {
            var timer = new Timer(Integer.parseInt(ms.trim()), e -> done.countDown());
            timer.setRepeats(false);
            timer.start();
        });
        done.await();
    }
}
