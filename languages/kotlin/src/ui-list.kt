/*
 * Task: ui-list - fill a Swing JList with every line of a file, select and show the middle item,
 * wait for the paint, read the control back and exit.
 *
 * Approach: Swing (javax.swing, part of the JDK: GUI tier 1). All lines go into a
 * DefaultListModel with one addAll call (a single bulk "interval added" event), and the model is
 * shown by a JList inside a JScrollPane. JList only paints the visible rows; setting a prototype
 * cell value gives it fixed row sizes, which is Swing's documented way to keep a long list from
 * measuring every row. The middle item is selected and scrolled into view with
 * ensureIndexIsVisible, the frame is shown, and a second EDT task forces the first paint
 * (paintImmediately + Toolkit.sync) before reading the control back through its model.
 *
 * Kotlin notes: the top-level main compiles to the class Ui_listKt (the '-' of the file name
 * becomes '_'); @file:JvmName is not used because kotlinc's jar Main-Class detection ignores it.
 * All Swing calls run on the event dispatch thread; exitProcess(0) ends the JVM
 * without AWT's auto-shutdown delay.
 */
import java.awt.Dimension
import java.awt.Toolkit
import java.io.File
import java.util.concurrent.CountDownLatch
import javax.swing.DefaultListModel
import javax.swing.JFrame
import javax.swing.JList
import javax.swing.JScrollPane
import javax.swing.ListSelectionModel
import javax.swing.SwingUtilities
import javax.swing.Timer
import kotlin.system.exitProcess

private lateinit var frame: JFrame
private lateinit var list: JList<String>
private lateinit var report: String

fun main(args: Array<String>) {
    val items = File(args[0]).readLines(Charsets.US_ASCII)

    SwingUtilities.invokeAndWait {
        val model = DefaultListModel<String>().apply { addAll(items) }
        list = JList(model).apply {
            selectionMode = ListSelectionModel.SINGLE_SELECTION
            if (items.isNotEmpty()) prototypeCellValue = items.first()
        }
        frame = JFrame("Bench List").apply {
            defaultCloseOperation = JFrame.DISPOSE_ON_CLOSE
            contentPane = JScrollPane(list).apply { preferredSize = Dimension(480, 640) }
            pack()
            setLocationRelativeTo(null)
        }
        val mid = items.size / 2
        list.selectedIndex = mid
        list.ensureIndexIsVisible(mid)
        frame.isVisible = true
    }

    SwingUtilities.invokeAndWait {
        val root = frame.rootPane
        root.paintImmediately(0, 0, root.width, root.height)
        Toolkit.getDefaultToolkit().sync()
        val m = list.model
        val n = m.size
        report = "items=$n\nfirst=${m.getElementAt(0)}\nlast=${m.getElementAt(n - 1)}\nselected=${list.selectedValue}\n"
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
