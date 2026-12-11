/*
 * Task: photo-edit - brightness, contrast and a 5x5 Gaussian blur over a PPM in exact integer
 * maths, crop, show the result in a window, read a pixel back from the shown image, save a PPM.
 * Third-party variant gui-compose: Compose Multiplatform 1.13 for desktop.
 *
 * Approach: the pixel maths is the stdlib row's (one 256-entry tone curve for brightness +20 and
 * contrast x1.2, a separable [1 4 6 4 1] blur with clamped edges rounded once at the end, a crop of
 * row slices). GUI: the cropped RGB bytes are expanded to RGBA and installed into a Skia Bitmap
 * (RGBA_8888, opaque), which becomes a Compose ImageBitmap shown by an Image composable at 1:1 (the
 * image size in pixels converted to dp with the window's density, FilterQuality.None) in a window
 * titled "Photo" that wraps its content. First paint as in ui-window: the second withFrameNanos
 * callback. The centre pixel is read back from that ImageBitmap with readPixels.
 *
 * Kotlin notes: Byte is signed on the JVM, so pixel bytes are read with toInt() and 0xFF;
 * @file:JvmName("Main"); the Compose compiler plugin comes through the kotlinc @argfile.
 */
@file:JvmName("Main")

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asComposeImageBitmap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import kotlinx.coroutines.delay
import org.jetbrains.skia.Bitmap
import org.jetbrains.skia.ColorAlphaType
import org.jetbrains.skia.ColorType
import org.jetbrains.skia.ImageInfo
import java.io.File
import java.io.PrintStream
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

/** The process's stdout, kept for the report. System.out itself is pointed at stderr: skiko
 *  (Compose's Skia binding) logs with println, for example "Fallback to next API" when it finds
 *  no usable OpenGL (WSLg) and falls back to software rendering, and that must stay out of the
 *  report. */
val stdout: PrintStream = System.out.also { System.setOut(System.err) }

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
    val rgba = ByteArray(cw * ch * 4)
    for (i in 0 until cw * ch) {
        rgba[i * 4] = cropped[i * 3]
        rgba[i * 4 + 1] = cropped[i * 3 + 1]
        rgba[i * 4 + 2] = cropped[i * 3 + 2]
        rgba[i * 4 + 3] = -1                                  // alpha 255
    }
    val skiaBitmap = Bitmap()
    skiaBitmap.allocPixels(ImageInfo(cw, ch, ColorType.RGBA_8888, ColorAlphaType.OPAQUE))
    skiaBitmap.installPixels(rgba)
    skiaBitmap.setImmutable()
    val bitmap = skiaBitmap.asComposeImageBitmap()
    var title = ""
    var center = 0
    application(exitProcessOnExit = false) {
        Window(onCloseRequest = ::exitApplication, title = "Photo",
               state = rememberWindowState(size = DpSize.Unspecified), resizable = false) {
            val size = with(LocalDensity.current) { DpSize(cw.toDp(), ch.toDp()) }
            Image(bitmap, null, Modifier.size(size), filterQuality = FilterQuality.None)
            LaunchedEffect(Unit) {
                withFrameNanos { }
                withFrameNanos { }                   // the first frame has been drawn
                // 7. Read the centre pixel back from the ImageBitmap the window shows (ARGB).
                title = window.title
                val px = IntArray(1)
                bitmap.readPixels(px, cw / 2, ch / 2, 1, 1)
                center = px[0]

                // 8. Write the PPM.
                File(args[1]).outputStream().use {
                    it.write("P6\n$cw $ch\n255\n".toByteArray(Charsets.US_ASCII))
                    it.write(cropped)
                }

                // 9. Per-channel sums.
                val sums = LongArray(3)
                for (i in cropped.indices) sums[i % 3] += (cropped[i].toInt() and 0xFF).toLong()
                stdout.print("window=$title\nwidth=$cw\nheight=$ch\nsum_r=${sums[0]}\nsum_g=${sums[1]}\nsum_b=${sums[2]}\n" +
                      "center=${cw / 2},${ch / 2}:${center shr 16 and 0xFF},${center shr 8 and 0xFF},${center and 0xFF}\n")
                stdout.flush()
                holdForScreenshot()
                exitApplication()
            }
        }
    }
    exitProcess(0)
}

/** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
 *  open for that many ms. delay() suspends on Compose's UI dispatcher, so the event loop keeps
 *  running and repainting. */
suspend fun holdForScreenshot() {
    val ms = System.getenv("BENCH_HOLD_MS")?.trim()?.toLongOrNull() ?: return
    delay(ms)
}
