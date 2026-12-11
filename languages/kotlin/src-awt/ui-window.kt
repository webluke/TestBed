/*
 * Task: ui-window - open a window with a label and a button, wait for the first paint, read the
 * widgets back and exit.
 *
 * Approach: AWT (java.awt, the JDK's original toolkit that Swing is built on; part of the JDK,
 * which is Kotlin/JVM's platform library: GUI tier 1). Where a Swing JFrame draws all of its
 * widgets itself in Java, every AWT component has its own "heavyweight" peer: on Windows the
 * Frame is a Win32 window and the Button a native BUTTON control, on Linux (XToolkit) each
 * component is its own X11 window, and on macOS (LWAWT) the Frame is an NSWindow whose components
 * are drawn by the JDK. Label and Button are added straight to the Frame (FlowLayout), and the
 * frame is sized from its insets so the inner area is 480x320.
 *
 * First paint: AWT has no paintImmediately. It calls a component's paint(Graphics) when the OS
 * asks the window to paint itself (WM_PAINT, an X11 Expose, the macOS view's draw), so the Frame
 * (an anonymous subclass) overrides paint and counts down a latch the first time. The main thread
 * waits for that latch, then one task on the event dispatch thread (EDT) flushes drawing with
 * Toolkit.sync, reads the title, label and button text back from the components, and disposes
 * the frame.
 *
 * Kotlin notes: the top-level main compiles to the class Ui_windowKt (the '-' of the file name
 * becomes '_'). invokeAndWait returns nothing, so each EDT step stores its components in lateinit
 * vars. exitProcess(0) ends the JVM without AWT's auto-shutdown delay.
 */
import java.awt.Button
import java.awt.EventQueue
import java.awt.FlowLayout
import java.awt.Frame
import java.awt.Graphics
import java.awt.Label
import java.awt.Toolkit
import java.util.concurrent.CountDownLatch
import kotlin.system.exitProcess

private val painted = CountDownLatch(1)
private lateinit var frame: Frame
private lateinit var label: Label
private lateinit var button: Button
private lateinit var report: String

fun main() {
    EventQueue.invokeAndWait {
        frame = object : Frame("Bench") {
            override fun paint(g: Graphics) {
                super.paint(g)
                painted.countDown()                     // first (and any later) paint from the OS
            }
        }
        label = Label("Hello, World!")
        button = Button("Quit").apply { addActionListener { frame.dispose() } }
        frame.apply {
            layout = FlowLayout(FlowLayout.CENTER, 24, 120)
            add(label)
            add(button)
            addNotify()                                 // create the native peers to learn the insets
            setSize(480 + insets.left + insets.right, 320 + insets.top + insets.bottom)   // inner 480x320
            setLocationRelativeTo(null)
            isVisible = true
        }
    }

    painted.await()

    EventQueue.invokeAndWait {
        Toolkit.getDefaultToolkit().sync()
        report = "window=${frame.title}\nlabel=${label.text}\nbutton=${button.label}\n"
    }

    print(report)
    System.out.flush()

    holdForScreenshot()
    EventQueue.invokeAndWait { frame.dispose() }
    exitProcess(0)
}

/** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
 *  open for that many ms, then return. AWT has no timer class of its own; its event loop runs on
 *  its own thread (the EDT), so waiting here on the main thread keeps the window live and
 *  repainting. */
fun holdForScreenshot() {
    val ms = System.getenv("BENCH_HOLD_MS")?.trim()?.toLongOrNull() ?: return
    Thread.sleep(ms)
}
