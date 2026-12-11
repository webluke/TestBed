/*
 * Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
 *
 * Approach: read the file into a ByteArray, parse the ASCII header by hand, then work on flat
 * IntArrays indexed y*w+x. The blur is separable: a horizontal 3-tap sum per row, then a vertical
 * 3-tap sum of those, then integer division by 9. This equals summing the 9 clamped neighbours.
 *
 * Kotlin notes: bytes are signed, so pixel values are read with `and 0xFF`. coerceIn/coerceAtMost
 * express the edge clamping.
 */
import java.io.File

/** Parsed header fields plus the offset of the first pixel byte. */
data class PpmHeader(val width: Int, val height: Int, val offset: Int)

private fun Byte.isSpace() = this == ' '.code.toByte() || this == '\t'.code.toByte() ||
    this == '\r'.code.toByte() || this == '\n'.code.toByte()

fun parseHeader(data: ByteArray): PpmHeader {
    var pos = 0
    val fields = List(4) {                     // magic, width, height, maxval
        while (data[pos].isSpace()) pos++
        val start = pos
        while (!data[pos].isSpace()) pos++
        String(data, start, pos - start, Charsets.US_ASCII)
    }
    pos++                                      // the single whitespace byte after maxval
    require(fields[0] == "P6") { "not a binary PPM" }
    return PpmHeader(fields[1].toInt(), fields[2].toInt(), pos)
}

fun main(args: Array<String>) {
    val data = File(args[0]).readBytes()
    val (w, h, offset) = parseHeader(data)

    // grayscale: g = (299R + 587G + 114B) / 1000
    val gray = IntArray(w * h) { i ->
        val p = offset + i * 3
        val r = data[p].toInt() and 0xFF
        val g = data[p + 1].toInt() and 0xFF
        val b = data[p + 2].toInt() and 0xFF
        (299 * r + 587 * g + 114 * b) / 1000
    }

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
