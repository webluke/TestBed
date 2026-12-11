/*
 * Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
 *
 * Third-party variant image-twelvemonkeys: the PPM is decoded by TwelveMonkeys imageio-pnm 3.15
 * (an ImageIO plugin, found by ImageIO.read through the jar's service registration).
 *
 * Approach: ImageIO.read returns a BufferedImage; its Raster's getPixels gives the R, G, B samples
 * of every pixel in row-major order. Everything after the decode stays hand-written on flat
 * IntArrays indexed y*w+x, because the spec's integer formulas are not what a library computes. The blur is separable: a horizontal 3-tap sum per row, then a vertical
 * 3-tap sum of those, then integer division by 9. This equals summing the 9 clamped neighbours.
 *
 * The PGM is written by hand too: TwelveMonkeys' PNM writer always adds a "# CREATOR" comment
 * line, and the expected file starts with exactly "P5\n<w> <h>\n255\n".
 *
 * Kotlin notes: coerceAtLeast/coerceAtMost express the edge clamping. @file:JvmName("Main") gives
 * the class a fixed name for the run line (the library jars are on the classpath, not in the jar).
 */
@file:JvmName("Main")

import java.io.File
import java.io.IOException
import javax.imageio.ImageIO

fun main(args: Array<String>) {
    val img = ImageIO.read(File(args[0])) ?: throw IOException("no ImageIO reader for ${args[0]}")
    val w = img.width
    val h = img.height
    if (img.raster.numBands != 3) throw IOException("not an RGB image")
    val rgb = img.raster.getPixels(0, 0, w, h, null as IntArray?)    // R, G, B per pixel

    // grayscale: g = (299R + 587G + 114B) / 1000
    val gray = IntArray(w * h) { i -> (299 * rgb[i * 3] + 587 * rgb[i * 3 + 1] + 114 * rgb[i * 3 + 2]) / 1000 }

    // horizontal 3-tap sums with clamped edges
    val hsum = IntArray(w * h)
    for (y in 0 until h) {
        val row = y * w
        for (x in 0 until w) {
            hsum[row + x] = gray[row + (x - 1).coerceAtLeast(0)] + gray[row + x] + gray[row + (x + 1).coerceAtMost(w - 1)]
        }
    }

    // vertical 3-tap sums with clamped edges, then / 9
    val out = ByteArray(w * h)
    for (y in 0 until h) {
        val up = (y - 1).coerceAtLeast(0) * w
        val mid = y * w
        val down = (y + 1).coerceAtMost(h - 1) * w
        for (x in 0 until w) out[mid + x] = ((hsum[up + x] + hsum[mid + x] + hsum[down + x]) / 9).toByte()
    }

    File(args[1]).outputStream().use {
        it.write("P5\n$w $h\n255\n".toByteArray(Charsets.US_ASCII))
        it.write(out)
    }

    var sum = 0L
    var weighted = 0L
    out.forEachIndexed { i, b ->
        val v = b.toInt() and 0xFF
        sum += v
        weighted += v.toLong() * (i % 251 + 1)
    }
    print("width=$w\nheight=$h\nsum=$sum\nweighted=$weighted\n")
}
