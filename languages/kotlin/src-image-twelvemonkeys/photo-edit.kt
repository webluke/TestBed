/*
 * Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
 * maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
 *
 * Third-party variant image-twelvemonkeys: the PPM is decoded by TwelveMonkeys imageio-pnm 3.15
 * (an ImageIO plugin, found by ImageIO.read through the jar's service registration). The decoded
 * BufferedImage's Raster gives the R, G, B samples (getPixels), which become the interleaved RGB
 * ByteArray the rest works on. Everything after the decode stays as in the stdlib row, including the
 * PPM header: TwelveMonkeys' PNM writer always adds a "# CREATOR" comment line, and the expected
 * file starts with exactly "P6\n<w> <h>\n255\n".
 *
 * Approach: Brightness +20 and contrast x1.2 are both per-value functions, so they are applied
 * together to every channel value through one 256-entry tone curve (brightness first, then
 * contrast, as the spec orders them). The blur is separable over the whole image, each channel
 * separately with edges clamped: a horizontal [1 4 6 4 1] pass into an IntArray (sums up to 4080),
 * then a vertical pass (sums up to 65280), rounded once at the end with (sum + 128) / 256. The crop
 * copies row slices with copyInto.
 * GUI: Swing (GUI tier 1, part of the JDK that Kotlin/JVM runs on). The cropped image goes into a
 * java.awt.image.BufferedImage (TYPE_INT_RGB, filled with setRGB) that a small JComponent paints
 * 1:1 with Graphics.drawImage inside a JFrame titled "Photo". As in ui-window, the frame is shown on
 * the event dispatch thread (EDT), then a second EDT task forces the first paint with
 * paintImmediately + Toolkit.sync and reads the centre pixel back from that BufferedImage with
 * getRGB.
 *
 * Kotlin notes: @file:JvmName("Main") gives the class a fixed name for the run line. Byte is
 * signed on the JVM, so pixel bytes are read with toInt() and 0xFF; coerceIn does the edge
 * clamping. exitProcess(0) ends the JVM deterministically (AWT's own shutdown after the last window
 * closes comes with a delay).
 */
@file:JvmName("Main")

import java.awt.Dimension
import java.awt.Graphics
import java.awt.Toolkit
import java.awt.image.BufferedImage
import java.io.File
import java.io.IOException
import java.util.concurrent.CountDownLatch
import javax.swing.JComponent
import javax.swing.JFrame
import javax.swing.SwingUtilities
import javax.swing.Timer
import javax.imageio.ImageIO
import kotlin.system.exitProcess

fun main(args: Array<String>) {
    val (cx, cy, cw, ch) = args.drop(2).map { it.toInt() }

    // 1. Decode the P6 PPM with ImageIO (TwelveMonkeys).
    val decoded = ImageIO.read(File(args[0])) ?: throw IOException("no ImageIO reader for ${args[0]}")
    val w = decoded.width
    val h = decoded.height
    if (decoded.raster.numBands != 3) throw IOException("not an RGB image")
    val samples = decoded.raster.getPixels(0, 0, w, h, null as IntArray?)   // R, G, B per pixel
    val stride = w * 3
    val image = ByteArray(stride * h) { samples[it].toByte() }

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
    lateinit var frame: JFrame
    SwingUtilities.invokeAndWait {
        frame = JFrame("Photo").apply {
            defaultCloseOperation = JFrame.DISPOSE_ON_CLOSE
            contentPane = object : JComponent() {
                override fun paintComponent(g: Graphics) {
                    g.drawImage(bitmap, 0, 0, null)
                }
            }.apply { preferredSize = Dimension(cw, ch) }    // inner (client) size
            pack()
            setLocationRelativeTo(null)
            isVisible = true
        }
    }
    var title = ""
    var center = 0
    SwingUtilities.invokeAndWait {
        val root = frame.rootPane
        root.paintImmediately(0, 0, root.width, root.height)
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
