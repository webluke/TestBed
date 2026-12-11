/*
 * Task: log-analyzer - web access log analysis (combined log format + response time in us).
 *
 * Approach: streams the log line by line (useLines, a lazy Sequence) and matches every line
 * against the spec's regular expression; lines that don't match, or whose month name is unknown,
 * are malformed. Per-URL response times are kept in a growable IntArray (the exact nearest-rank
 * p95 needs them all); everything else is counters. Results are sorted at the end and printed in
 * one write.
 *
 * Kotlin notes: kotlin.text.Regex on the JVM is a thin wrapper over java.util.regex.Pattern, so
 * the JDK's engine does the matching; matchEntire matches the whole line (no ^/$ anchors needed)
 * and destructured lets the groups be named. \d is ASCII-only in java.util.regex; \S also
 * excludes tabs, which the ASCII input never contains. The file is read as ISO-8859-1 (a plain
 * byte-to-char copy of the ASCII). sortedMapOf / compareBy give ordinal (byte) order for ASCII.
 */
import java.io.File

val LINE = Regex(
    """(\d{1,3}(?:\.\d{1,3}){3}) - (\S+) \[(\d{2})/([A-Z][a-z]{2})/(\d{4}):(\d{2}):(\d{2}):(\d{2}) ([+-]\d{4})\] """ +
    """"([A-Z]+) (\S+) (HTTP/\d\.\d)" ([1-5]\d\d) (\d+|-) "([^"]*)" "([^"]*)" (\d+)"""
)
val MONTHS = listOf("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")
const val MIN_P95_REQUESTS = 20

/** A growable list of Int response times. */
class Times {
    var values = IntArray(8)
    var size = 0

    fun add(v: Int) {
        if (size == values.size) values = values.copyOf(size * 2)
        values[size++] = v
    }
}

/** count/total as a percentage with two decimals, rounded half-up in integer arithmetic. */
fun percent(count: Long, total: Long): String {
    val h = if (total == 0L) 0L else (count * 20000 + total) / (2 * total)
    return "${h / 100}.${(h % 100).toString().padStart(2, '0')}"
}

fun main(args: Array<String>) {
    var lines = 0L
    var malformed = 0L
    var bytes = 0L
    val ips = HashSet<String>()
    val statusClass = LongArray(6)
    val hours = sortedMapOf<String, Long>()
    val times = HashMap<String, Times>()

    File(args[0]).useLines(Charsets.ISO_8859_1) { input ->
        for (text in input) {
            lines++
            val m = LINE.matchEntire(text)
            val month = if (m == null) 0 else MONTHS.indexOf(m.groupValues[4]) + 1
            if (m == null || month == 0) {
                malformed++
                continue
            }
            val (ip, _, day, _, year, hour) = m.destructured
            val g = m.groupValues
            ips.add(ip)
            statusClass[g[13][0] - '0']++
            if (g[14] != "-") bytes += g[14].toLong()
            val key = "$year-${month.toString().padStart(2, '0')}-${day}T$hour"
            hours.merge(key, 1L, Long::plus)
            val url = g[11].substringBefore('?')
            times.getOrPut(url) { Times() }.add(g[17].toInt())
        }
    }

    val requests = lines - malformed
    val out = StringBuilder()
    out.append("lines=$lines\nrequests=$requests\nmalformed=$malformed\nunique_ips=${ips.size}\nbytes=$bytes\n")
    for (c in 1..5) out.append("status ${c}xx ${statusClass[c]} ${percent(statusClass[c], requests)}\n")
    for ((key, count) in hours) out.append("hour $key $count\n")

    times.entries.sortedWith(compareByDescending<Map.Entry<String, Times>> { it.value.size }.thenBy { it.key })
        .take(10)
        .forEachIndexed { i, (url, t) -> out.append("top_count ${i + 1} ${t.size} $url\n") }

    data class P95(val p95: Int, val count: Int, val url: String)
    times.filterValues { it.size >= MIN_P95_REQUESTS }
        .map { (url, t) ->
            t.values.sort(0, t.size)
            P95(t.values[(95 * t.size + 99) / 100 - 1], t.size, url)      // nearest rank: ceil(0.95 n)
        }
        .sortedWith(compareByDescending<P95> { it.p95 }.thenBy { it.url })
        .take(10)
        .forEachIndexed { i, p -> out.append("top_p95 ${i + 1} ${p.p95} ${p.count} ${p.url}\n") }
    print(out)
    System.out.flush()
}
