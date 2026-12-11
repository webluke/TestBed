/*
 * Task: ui-window - open a window with a label and a button, wait for the first paint, read the
 * widgets back and exit.
 *
 * Approach: Swing (javax.swing, part of the JDK, which is Kotlin/JVM's platform library: GUI
 * tier 1). The frame is built and shown on the event dispatch thread (EDT) as Swing requires.
 * A second task queued on the EDT behind setVisible(true) forces the first paint with
 * JRootPane.paintImmediately (a synchronous paint of the whole component tree) and Toolkit.sync
 * (flushes it to the screen), then reads the title, label and button text back from the widgets,
 * disposes the frame and exits.
 *
 * Kotlin notes: the top-level main compiles to the class Ui_windowKt (the '-' of the file name
 * becomes '_'); @file:JvmName is not used because kotlinc's jar Main-Class detection ignores it.
 * invokeAndWait returns nothing, so each EDT step stores its widgets in lateinit
 * vars. exitProcess(0) ends the JVM without AWT's auto-shutdown delay.
 */
import java.awt.Dimension
import java.awt.FlowLayout
import java.awt.Toolkit
import java.util.concurrent.CountDownLatch
import javax.swing.JButton
import javax.swing.JFrame
import javax.swing.JLabel
import javax.swing.JPanel
import javax.swing.SwingUtilities
import javax.swing.Timer
import kotlin.system.exitProcess

private lateinit var frame: JFrame
private lateinit var label: JLabel
private lateinit var button: JButton
private lateinit var report: String

fun main() {
    SwingUtilities.invokeAndWait {
        frame = JFrame("Bench").apply { defaultCloseOperation = JFrame.DISPOSE_ON_CLOSE }
        label = JLabel("Hello, World!")
        button = JButton("Quit").apply { addActionListener { frame.dispose() } }
        frame.contentPane = JPanel(FlowLayout(FlowLayout.CENTER, 24, 120)).apply {
            preferredSize = Dimension(480, 320)             // inner (client) size
            add(label)
            add(button)
        }
        frame.pack()
        frame.setLocationRelativeTo(null)
        frame.isVisible = true
    }

    SwingUtilities.invokeAndWait {
        val root = frame.rootPane
        root.paintImmediately(0, 0, root.width, root.height)
        Toolkit.getDefaultToolkit().sync()
        report = "window=${frame.title}\nlabel=${label.text}\nbutton=${button.text}\n"
    }

    print(report)
    System.out.flush()

    holdForScreenshot()
    SwingUtilities.invokeAndWait { frame.dispose() }
    exitProcess(0)
}

/** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
 *  open with the event loop running for that many ms (a Swing timer on the EDT), then return. */
fun holdForScreenshot() {
    val ms = System.getenv("BENCH_HOLD_MS")?.trim()?.toIntOrNull() ?: return
    val done = CountDownLatch(1)
    SwingUtilities.invokeLater { Timer(ms) { done.countDown() }.apply { isRepeats = false }.start() }
    done.await()
}
