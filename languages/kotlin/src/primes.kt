/*
 * Task: primes - Sieve of Eratosthenes up to N.
 *
 * Approach: a BooleanArray of N+1 flags (a JVM boolean[]), cleared with the classic nested loop,
 * then one pass to collect count, sum and the largest prime.
 *
 * Kotlin notes: the loops use Long indexes so i*i and j+i cannot overflow for large N; the
 * inner loop is a `step` range, which the compiler turns into a plain counted loop.
 */
fun main(args: Array<String>) {
    val n = args[0].toInt()
    val composite = BooleanArray(n + 1)        // false = still possibly prime
    composite[0] = true
    if (n >= 1) composite[1] = true

    var i = 2L
    while (i * i <= n) {
        if (!composite[i.toInt()]) {
            for (j in i * i..n.toLong() step i) composite[j.toInt()] = true
        }
        i++
    }

    var count = 0L
    var sum = 0L
    var last = 0
    for (p in 2..n) {
        if (!composite[p]) {
            count++
            sum += p
            last = p
        }
    }
    print("count=$count\nsum=$sum\nlast=$last\n")
}
