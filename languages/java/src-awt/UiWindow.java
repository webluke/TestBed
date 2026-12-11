/*
 * Task: ui-window - open a window with a label and a button, wait for the first paint, read the
 * widgets back and exit.
 *
 * Approach: AWT (java.awt, the JDK's original toolkit that Swing is built on; part of every JDK:
 * GUI tier 1). Where a Swing JFrame draws all of its widgets itself in Java, every AWT component
 * has its own "heavyweight" peer: on Windows the Frame is a Win32 window and the Button a native
 * BUTTON control, on Linux (XToolkit) each component is its own X11 window, and on macOS (LWAWT)
 * the Frame is an NSWindow whose components are drawn by the JDK. Label and Button are added
 * straight to the Frame (FlowLayout), and the frame is sized from its insets so the inner area is
 * 480x320.
 *
 * First paint: AWT has no paintImmediately. It calls a component's paint(Graphics) when the OS
 * asks the window to paint itself (WM_PAINT, an X11 Expose, the macOS view's draw), so the Frame
 * overrides paint and counts down a latch the first time. The main thread waits for that latch,
 * then one task on the event dispatch thread (EDT) flushes drawing with Toolkit.sync, reads the
 * title, label and button text back from the components, and disposes the frame.
 *
 * Java notes: AWT, unlike Swing, does not require building components on the EDT, but it is done
 * there anyway (invokeAndWait) so paint and the read-back see the same thread. System.exit(0)
 * ends the JVM without AWT's auto-shutdown delay.
 */
import java.awt.Button;
import java.awt.EventQueue;
import java.awt.FlowLayout;
import java.awt.Frame;
import java.awt.Graphics;
import java.awt.Insets;
import java.awt.Label;
import java.awt.Toolkit;
import java.util.concurrent.CountDownLatch;

public class UiWindow {
    private static final CountDownLatch painted = new CountDownLatch(1);
    private static Frame frame;
    private static Label label;
    private static Button button;
    private static String report;

    public static void main(String[] args) throws Exception {
        EventQueue.invokeAndWait(() -> {
            frame = new Frame("Bench") {
                @Override
                public void paint(Graphics g) {
                    super.paint(g);
                    painted.countDown();              // first (and any later) paint from the OS
                }
            };
            frame.setLayout(new FlowLayout(FlowLayout.CENTER, 24, 120));
            label = new Label("Hello, World!");
            button = new Button("Quit");
            button.addActionListener(e -> frame.dispose());
            frame.add(label);
            frame.add(button);
            frame.addNotify();                        // create the native peers to learn the insets
            Insets in = frame.getInsets();
            frame.setSize(480 + in.left + in.right, 320 + in.top + in.bottom);   // inner size 480x320
            frame.setLocationRelativeTo(null);
            frame.setVisible(true);
        });

        painted.await();

        EventQueue.invokeAndWait(() -> {
            Toolkit.getDefaultToolkit().sync();
            report = "window=" + frame.getTitle() + "\nlabel=" + label.getText() + "\nbutton=" + button.getLabel() + "\n";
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
