/*
 * Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
 *
 * Approach: read the whole file into a ByteArray, scan it once, and turn every maximal run of
 * ASCII letters into a lower-case String (ISO-8859-1 decoding is a plain byte copy). Counts live
 * in a HashMap<String, Int> updated with merge(). The entries are then sorted by count
 * descending, word ascending, with compareByDescending/thenBy.
 *
 * Kotlin notes: lower-casing is done by hand on the bytes (only A-Z change) to avoid allocating a
 * second String per word; for ASCII, String comparison equals byte-wise comparison.
 */
import java.io.File

private fun Byte.isAsciiLetter(): Boolean {
    val c = toInt()
    return c in 'a'.code..'z'.code || c in 'A'.code..'Z'.code
}

fun main(args: Array<String>) {
    val data = File(args[0]).readBytes()
    val counts = HashMap<String, Int>()
    var total = 0L

    var i = 0
    while (i < data.size) {
        if (!data[i].isAsciiLetter()) { i++; continue }
        val start = i
        while (i < data.size && data[i].isAsciiLetter()) {
            if (data[i] <= 'Z'.code) data[i] = (data[i] + ('a' - 'A')).toByte()   // ASCII lower-case
            i++
        }
        counts.merge(String(data, start, i - start, Charsets.ISO_8859_1), 1, Int::plus)
        total++
    }

    val top = counts.entries
        .sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key })
        .take(10)

    print(buildString {
        appendLine("total=$total")
        appendLine("unique=${counts.size}")
        for ((word, count) in top) appendLine("$word $count")
    })
}
