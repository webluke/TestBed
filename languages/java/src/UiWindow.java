/*
 * Task: ui-window - open a window with a label and a button, wait for the first paint, read the
 * widgets back and exit.
 *
 * Approach: Swing (javax.swing, part of every JDK: GUI tier 1). The frame is built and shown on
 * the event dispatch thread (EDT) as Swing requires. A second task queued on the EDT behind
 * setVisible(true) forces the first paint with JRootPane.paintImmediately (a synchronous paint of
 * the whole component tree) and Toolkit.sync (flushes it to the screen), then reads the title,
 * label and button text back from the widgets, disposes the frame and exits.
 *
 * Java notes: invokeAndWait is used instead of invokeLater only so the main thread can wait for
 * each EDT step. The JVM would also exit by itself once the last window is disposed (AWT
 * auto-shutdown), but that happens after a delay, so System.exit(0) ends it deterministically.
 */
import java.awt.Dimension;
import java.awt.FlowLayout;
import java.awt.Toolkit;
import java.util.concurrent.CountDownLatch;
import javax.swing.JButton;
import javax.swing.JFrame;
import javax.swing.JLabel;
import javax.swing.JPanel;
import javax.swing.SwingUtilities;
import javax.swing.Timer;

public class UiWindow {
    private static JFrame frame;
    private static JLabel label;
    private static JButton button;
    private static String report;

    public static void main(String[] args) throws Exception {
        SwingUtilities.invokeAndWait(() -> {
            frame = new JFrame("Bench");
            frame.setDefaultCloseOperation(JFrame.DISPOSE_ON_CLOSE);
            label = new JLabel("Hello, World!");
            button = new JButton("Quit");
            button.addActionListener(e -> frame.dispose());
            var panel = new JPanel(new FlowLayout(FlowLayout.CENTER, 24, 120));
            panel.setPreferredSize(new Dimension(480, 320));   // inner (client) size
            panel.add(label);
            panel.add(button);
            frame.setContentPane(panel);
            frame.pack();
            frame.setLocationRelativeTo(null);
            frame.setVisible(true);
        });

        SwingUtilities.invokeAndWait(() -> {
            var root = frame.getRootPane();
            root.paintImmediately(0, 0, root.getWidth(), root.getHeight());
            Toolkit.getDefaultToolkit().sync();
            report = "window=" + frame.getTitle() + "\nlabel=" + label.getText() + "\nbutton=" + button.getText() + "\n";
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
