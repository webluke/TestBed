/*
 * Task: csv - parse an RFC 4180 file and aggregate quantity and revenue per category and customer.
 * Third-party variant data-kotlinx: kotlin-csv 2.1 (com.jsoizo) instead of the hand-written parser.
 *
 * Approach: csvReader().readFromFile streams the file as a lazy Sequence of records (lists of
 * fields); kotlin-csv handles quoted fields, doubled quotes and line breaks inside quotes. Money is
 * kept as Long cents; categories sit in a TreeMap so they come out sorted.
 *
 * Kotlin notes: String comparison orders by UTF-16 unit, which differs from UTF-8 byte order above
 * U+FFFF, so a code-point comparator is used for the byte-order sorts. stdout is written as UTF-8
 * bytes because System.out uses the platform encoding on Windows.
 */
@file:JvmName("Main")  // fixed entry class name, so the run line can put lib/* on the classpath

import com.jsoizo.kotlincsv.csvReader
import com.jsoizo.kotlincsv.reader.readFromFile
import java.io.File
import java.util.TreeMap

/** "642.68" -> 64268, without going through floating point. */
private fun cents(price: String): Long {
    val (whole, frac) = price.split('.')
    return whole.toLong() * 100 + frac.toLong()
}

private fun money(c: Long) = "${c / 100}.${"%02d".format(c % 100)}"

/** Orders strings by Unicode code point, which is the same as UTF-8 byte order. */
private val codePointOrder = Comparator<String> { a, b ->
    var i = 0
    var j = 0
    while (i < a.length && j < b.length) {
        val ca = a.codePointAt(i)
        val cb = b.codePointAt(j)
        if (ca != cb) return@Comparator ca.compareTo(cb)
        i += Character.charCount(ca)
        j += Character.charCount(cb)
    }
    (i < a.length).compareTo(j < b.length)
}

private class Totals(var rows: Long = 0, var quantity: Long = 0, var revenue: Long = 0)

fun main(args: Array<String>) {
    csvReader().readFromFile(File(args[0])) { seq -> run(seq.iterator()) }
}

private fun run(records: Iterator<List<String>>) {
    val header = records.next()
    val ci = header.indexOf("category")
    val qi = header.indexOf("quantity")
    val pi = header.indexOf("unit_price")
    val ui = header.indexOf("customer")
    val mi = header.indexOf("comment")

    var rows = 0L
    var multiline = 0L
    val byCategory = TreeMap<String, Totals>(codePointOrder)
    val byCustomer = HashMap<String, Long>()
    for (rec in records) {
        rows++
        if ('\n' in rec[mi] || '\r' in rec[mi]) multiline++
        val qty = rec[qi].toLong()
        val revenue = qty * cents(rec[pi])
        byCategory.getOrPut(rec[ci]) { Totals() }.apply {
            this.rows++
            quantity += qty
            this.revenue += revenue
        }
        byCustomer.merge(rec[ui], revenue, Long::plus)
    }

    val best = byCustomer.entries.minWith(compareByDescending<Map.Entry<String, Long>> { it.value }.thenBy(codePointOrder) { it.key })

    val out = buildString {
        append("rows=$rows\n")
        append("multiline=$multiline\n")
        for ((category, t) in byCategory) append("$category|${t.rows}|${t.quantity}|${money(t.revenue)}\n")
        append("top_customer=${best.key}|${money(best.value)}\n")
    }
    System.out.writeBytes(out.toByteArray(Charsets.UTF_8))
    System.out.flush()
}
