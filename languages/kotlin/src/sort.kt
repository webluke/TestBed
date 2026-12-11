/*
 * Task: sort - generate N LCG integers into an ArrayList, sort with the standard library, print
 * statistics.
 *
 * Kotlin notes: MutableList<Int> on the JVM is a java.util.ArrayList of boxed Integer objects,
 * and MutableList.sort() delegates to java.util.Collections.sort (TimSort). An IntArray with
 * sort() would avoid the boxing, but the task asks for the standard growable list.
 */
fun main(args: Array<String>) {
    val n = args[0].toInt()
    var state = 12345L
    val values = ArrayList<Int>()
    repeat(n) {
        state = state * 48271 % 2147483647L
        values.add(state.toInt())              // always < 2^31 - 1, so it fits an Int
    }
    values.sort()

    var checksum = 0L
    values.forEachIndexed { i, v -> checksum += (v % 1000).toLong() * (i % 1000) }

    print(buildString {
        appendLine("min=${values.first()}")
        appendLine("max=${values.last()}")
        appendLine("median=${values[n / 2]}")
        appendLine("checksum=$checksum")
    })
}
