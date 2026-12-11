/*
 * Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices.
 *
 * Approach: matrices are Array<DoubleArray> (a JVM double[][]) and the multiply uses the i-k-j
 * loop order, so the innermost loop walks a row of B and a row of C sequentially.
 *
 * Kotlin notes: String.format is given Locale.ROOT so the decimal separator is always '.'.
 */
import java.util.Locale

private const val MOD = 2147483647L

/** Park-Miller "minimal standard" generator shared by all languages. */
class Lcg(private var state: Long) {
    fun next(): Long {
        state = state * 48271 % MOD
        return state
    }
}

fun Lcg.matrix(n: Int): Array<DoubleArray> = Array(n) { DoubleArray(n) { next() / MOD.toDouble() } }

fun main(args: Array<String>) {
    val n = args[0].toInt()
    val rng = Lcg(42)
    val a = rng.matrix(n)
    val b = rng.matrix(n)

    val c = Array(n) { DoubleArray(n) }
    for (i in 0 until n) {
        val ci = c[i]
        val ai = a[i]
        for (k in 0 until n) {
            val aik = ai[k]
            val bk = b[k]
            for (j in 0 until n) ci[j] += aik * bk[j]
        }
    }

    var trace = 0.0
    var sum = 0.0
    for (i in 0 until n) {
        trace += c[i][i]
        sum += c[i].sum()
    }
    print("trace=%.6f\nsum=%.6f\n".format(Locale.ROOT, trace, sum))
}
