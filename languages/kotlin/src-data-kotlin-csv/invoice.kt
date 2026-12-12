/*
 * Task: invoice - a month-end invoice run with exact money arithmetic.
 * Third-party variant data-kotlinx: the five input files are read with kotlin-csv 2.1 (com.jsoizo)
 * instead of String.split. Everything else is the stdlib row.
 *
 * Approach: reads customers, products, tax rates, discount tiers and order lines with kotlin-csv
 * (the orders file as a lazy Sequence of records), prices every accepted order line, groups the lines
 * into one invoice per customer (ascending customer id, a sorted map) and writes the invoices file
 * plus a stdout summary.
 *
 * Kotlin notes: money is a plain Long in the spec's integer units (ten-thousandths for prices and
 * line amounts before rounding, cents after), with the half-up steps written as (x + d/2) / d.
 * java.math.BigDecimal would also be exact, but every value here fits a Long. Unit prices are
 * parsed as integers (digits before the point * 10000 + the four after it), never via Double.
 * The output goes through one BufferedWriter with "\n" line ends (UTF-8).
 * Customer ids are ASCII, so String order is byte order.
 */
@file:JvmName("Main")  // fixed entry class name, so the run line can put lib/* on the classpath

import com.jsoizo.kotlincsv.csvReader
import com.jsoizo.kotlincsv.reader.readAllFromFile
import com.jsoizo.kotlincsv.reader.readFromFile
import java.io.File
import java.util.TreeMap

data class Customer(val name: String, val region: String)
data class Product(val price4: Long, val taxClass: Char)
data class Line(val orderId: String, val sku: String, val qty: Int, val price4: Long, val bp: Int, val amount: Long, val taxClass: Char)

/** The fields of every data row of a small file (the header line is skipped). */
fun rows(path: String): List<List<String>> = csvReader().readAllFromFile(File(path)).drop(1)

/** "1907.4015" -> 19074015 (exactly four decimals), without going through a Double. */
fun parsePrice4(text: String): Long =
    text.substringBefore('.').toLong() * 10000 + text.substringAfter('.').toLong()

/** Cents as <cents/100>.<cents%100, 2 digits>. */
fun money(cents: Long) = "${cents / 100}.${(cents % 100).toString().padStart(2, '0')}"

/** Ten-thousandths as <v/10000>.<v%10000, 4 digits>. */
fun price4(v: Long) = "${v / 10000}.${(v % 10000).toString().padStart(4, '0')}"

fun main(args: Array<String>) {
    val customers = rows(args[0]).associate { it[0] to Customer(it[1], it[2]) }
    val products = rows(args[1]).associate { it[0] to Product(parsePrice4(it[2]), it[3][0]) }
    val rates = rows(args[3]).associate { (it[0] to it[1][0]) to it[2].toInt() }
    // Discount tiers, largest threshold first: the first tier with min_qty <= qty applies.
    val tiers = rows(args[4]).map { it[0].toInt() to it[1].toInt() }.sortedByDescending { it.first }

    // Accepted lines per customer (file order), customers in ascending id order.
    val invoiceLines = TreeMap<String, MutableList<Line>>()
    var rejected = 0L
    csvReader().readFromFile(File(args[2])) { records ->
        for (f in records.drop(1)) {
            val cid = f[2]
            val sku = f[3]
            val qty = f[4].toInt()
            val product = products[sku]
            if (cid !in customers || product == null || qty !in 1..999) {
                rejected++
                continue
            }
            val bp = tiers.firstOrNull { qty >= it.first }?.second ?: 0
            val gross4 = qty * product.price4
            val discount4 = (gross4 * bp + 5000) / 10000             // half-up to 1/10000
            val amount = (gross4 - discount4 + 50) / 100              // half-up to cents
            invoiceLines.getOrPut(cid) { mutableListOf() }
                .add(Line(f[0], sku, qty, product.price4, bp, amount, product.taxClass))
        }
    }

    var invoices = 0L
    var accepted = 0L
    var grandSub = 0L
    var grandTax = 0L
    var largest = "" to -1L
    File(args[5]).bufferedWriter().use { out ->
        for ((cid, lines) in invoiceLines) {
            val c = customers.getValue(cid)
            invoices++
            out.write("INVOICE|$invoices|$cid|${c.name}|${c.region}\n")
            var taxableS = 0L
            var taxableR = 0L
            for (l in lines) {
                out.write("LINE|${l.orderId}|${l.sku}|${l.qty}|${price4(l.price4)}|${l.bp}|${money(l.amount)}\n")
                if (l.taxClass == 'S') taxableS += l.amount else taxableR += l.amount
                accepted++
            }
            val subtotal = taxableS + taxableR
            out.write("SUBTOTAL|${money(subtotal)}\n")
            var tax = 0L
            for ((cls, taxable) in listOf('S' to taxableS, 'R' to taxableR)) {
                val rate = rates.getValue(c.region to cls)
                val t = (taxable * rate + 5000) / 10000               // half-up to cents, per class
                tax += t
                out.write("TAX|$cls|$rate|${money(taxable)}|${money(t)}\n")
            }
            val total = subtotal + tax
            out.write("TOTAL|${money(total)}\nEND\n")
            grandSub += subtotal
            grandTax += tax
            if (total > largest.second) largest = cid to total        // first (lowest id) wins ties
        }
        out.write("GRAND|$invoices|$accepted|${money(grandSub)}|${money(grandTax)}|${money(grandSub + grandTax)}\n")
    }

    print(buildString {
        append("customers=${customers.size}\ninvoices=$invoices\nlines=$accepted\nrejected=$rejected\n")
        append("subtotal=${money(grandSub)}\ntax=${money(grandTax)}\ntotal=${money(grandSub + grandTax)}\n")
        append("largest=${largest.first}|${money(largest.second)}\n")
    })
    System.out.flush()
}
