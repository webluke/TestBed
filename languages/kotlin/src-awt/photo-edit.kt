/*
 * Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
 * maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
 *
 * Approach: the PPM is read into a ByteArray (interleaved RGB) and its ASCII header parsed by
 * hand. Brightness +20 and contrast x1.2 are both per-value functions, so they are applied
 * together to every channel value through one 256-entry tone curve (brightness first, then
 * contrast, as the spec orders them). The blur is separable over the whole image, each channel
 * separately with edges clamped: a horizontal [1 4 6 4 1] pass into an IntArray (sums up to 4080),
 * then a vertical pass (sums up to 65280), rounded once at the end with (sum + 128) / 256. The crop
 * copies row slices with copyInto.
 * GUI: AWT (java.awt, the JDK's original toolkit; GUI tier 1). The cropped image goes into a
 * java.awt.image.BufferedImage (TYPE_INT_RGB, filled with setRGB) that a Canvas (a heavyweight
 * component with its own native peer) paints 1:1 with Graphics.drawImage inside a Frame titled
 * "Photo", sized from its insets so the inner area is the image. First paint as in ui-window: the
 * Canvas's paint(Graphics), called when the OS asks it to paint, counts down a latch the first
 * time; the main thread waits for it, then an EDT task flushes drawing with Toolkit.sync and reads
 * the centre pixel back from that BufferedImage with getRGB.
 *
 * Kotlin notes: Byte is signed on the JVM, so pixel bytes are read with toInt() and 0xFF;
 * coerceIn does the edge clamping. The frame is built on the event dispatch thread
 * (EventQueue.invokeAndWait). exitProcess(0) ends the JVM deterministically (AWT's own
 * shutdown after the last window closes comes with a delay).
 */
import java.awt.Canvas
import java.awt.Dimension
import java.awt.EventQueue
import java.awt.Frame
import java.awt.Graphics
import java.awt.Toolkit
import java.awt.image.BufferedImage
import java.io.File
import java.util.concurrent.CountDownLatch
import kotlin.system.exitProcess

/** The next whitespace-separated ASCII token of the PPM header, read from pos. */
class HeaderReader(private val data: ByteArray) {
    var pos = 0

    fun token(): String {
        while (data[pos].toInt().toChar().isWhitespace()) pos++
        val start = pos
        while (!data[pos].toInt().toChar().isWhitespace()) pos++
        return String(data, start, pos - start, Charsets.US_ASCII)
    }
}

fun main(args: Array<String>) {
    val (cx, cy, cw, ch) = args.drop(2).map { it.toInt() }

    // 1. Parse the P6 PPM.
    val ppm = File(args[0]).readBytes()
    val header = HeaderReader(ppm)
    require(header.token() == "P6") { "not a binary PPM (P6)" }
    val w = header.token().toInt()
    val h = header.token().toInt()
    header.token()                                            // maxval, always 255
    val start = header.pos + 1                                // exactly one whitespace byte
    val stride = w * 3
    val image = ppm.copyOfRange(start, start + stride * h)

    // 2 + 3. Brightness +20, then contrast x1.2 around 128, as one tone curve.
    val curve = ByteArray(256) { v ->
        val t = 6 * minOf(255, v + 20) - 128
        (if (t <= 0) 0 else minOf(255, t / 5)).toByte()
    }
    for (i in image.indices) image[i] = curve[image[i].toInt() and 0xFF]

    // 4. Gaussian blur 5x5 (separable), edges clamped.
    val k = intArrayOf(1, 4, 6, 4, 1)
    val hsum = IntArray(image.size)
    for (y in 0 until h) {
        val row = y * stride
        for (x in 0 until w) for (c in 0 until 3) {
            var s = 0
            for (d in -2..2) s += k[d + 2] * (image[row + (x + d).coerceIn(0, w - 1) * 3 + c].toInt() and 0xFF)
            hsum[row + x * 3 + c] = s
        }
    }
    val blurred = ByteArray(image.size)
    for (y in 0 until h) {
        val row = y * stride
        for (i in 0 until stride) {
            var s = 0
            for (d in -2..2) s += k[d + 2] * hsum[(y + d).coerceIn(0, h - 1) * stride + i]
            blurred[row + i] = ((s + 128) / 256).toByte()
        }
    }

    // 5. Crop.
    val cropped = ByteArray(cw * ch * 3)
    for (y in 0 until ch) {
        val from = (cy + y) * stride + cx * 3
        blurred.copyInto(cropped, y * cw * 3, from, from + cw * 3)
    }

    // 6. Show it in a window, 1:1, and wait for the first paint.
    val bitmap = BufferedImage(cw, ch, BufferedImage.TYPE_INT_RGB)
    val rgb = IntArray(cw * ch) { i ->
        (cropped[i * 3].toInt() and 0xFF shl 16) or (cropped[i * 3 + 1].toInt() and 0xFF shl 8) or (cropped[i * 3 + 2].toInt() and 0xFF)
    }
    bitmap.setRGB(0, 0, cw, ch, rgb, 0, cw)
    val painted = CountDownLatch(1)
    lateinit var frame: Frame
    EventQueue.invokeAndWait {
        frame = Frame("Photo").apply {
            add(object : Canvas() {
                override fun paint(g: Graphics) {
                    g.drawImage(bitmap, 0, 0, null)
                    painted.countDown()                     // first (and any later) paint from the OS
                }
            }.apply { preferredSize = Dimension(cw, ch) })
            addNotify()                                     // create the native peers to learn the insets
            setSize(cw + insets.left + insets.right, ch + insets.top + insets.bottom)   // inner size = the image
            isResizable = false
            setLocationRelativeTo(null)
            isVisible = true
        }
    }
    painted.await()
    var title = ""
    var center = 0
    EventQueue.invokeAndWait {
        Toolkit.getDefaultToolkit().sync()
        // 7. Read the centre pixel back from the BufferedImage the window shows.
        title = frame.title
        center = bitmap.getRGB(cw / 2, ch / 2)
    }

    // 8. Write the PPM.
    File(args[1]).outputStream().use {
        it.write("P6\n$cw $ch\n255\n".toByteArray(Charsets.US_ASCII))
        it.write(cropped)
    }

    // 9. Per-channel sums.
    val sums = LongArray(3)
    for (i in cropped.indices) sums[i % 3] += (cropped[i].toInt() and 0xFF).toLong()
    print("window=$title\nwidth=$cw\nheight=$ch\nsum_r=${sums[0]}\nsum_g=${sums[1]}\nsum_b=${sums[2]}\n" +
          "center=${cw / 2},${ch / 2}:${center shr 16 and 0xFF},${center shr 8 and 0xFF},${center and 0xFF}\n")
    System.out.flush()

    holdForScreenshot()
    EventQueue.invokeAndWait { frame.dispose() }
    exitProcess(0)
}

/** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
 *  open for that many ms, then return. AWT has no timer class of its own; its event loop runs on its
 *  own thread (the EDT), so waiting here on the main thread keeps the window live and repainting. */
fun holdForScreenshot() {
    val ms = System.getenv("BENCH_HOLD_MS")?.trim()?.toLongOrNull() ?: return
    Thread.sleep(ms)
}
