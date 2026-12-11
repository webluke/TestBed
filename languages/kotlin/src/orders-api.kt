/*
 * Task: orders-api - JSON REST service for orders with an append-only journal that is replayed on
 * start-up (create, read, list per customer, status workflow new -> paid -> shipped / cancelled).
 *
 * Approach: the JDK's com.sun.net.httpserver.HttpServer (module jdk.httpserver) with one context
 * on "/" that routes by exact path and method; handlers run on virtual threads. All state (orders
 * by id, order lists per customer, the next id) and the journal live in one OrderStore whose
 * members are `synchronized` on one lock: a change takes the id, updates memory, appends its
 * journal line and writes it to the OS (an unbuffered FileOutputStream.write is one write() call;
 * no fsync) before the response is sent, so the journal order equals the order the changes were
 * applied in. Responses are serialized under the same lock, so they show a consistent snapshot.
 *
 * Kotlin notes: kotlinx.serialization is a separate library, so a small RFC 8259 parser is part
 * of the program. It keeps a number written without fraction or exponent as an integer (Long, or
 * BigInteger if it does not fit) and anything else as Double, so the spec's strict "integer" check
 * ("2" yes; "2.0", "2e0", "\"2\"" and true no) is an `is` test. Responses and journal lines are
 * built with buildString in the spec's field order. Request bodies are always read to the end
 * before replying.
 */
import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import java.io.File
import java.io.FileOutputStream
import java.math.BigInteger
import java.net.InetSocketAddress
import java.net.URLDecoder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import kotlin.system.exitProcess

data class OrderLine(val sku: String, val qty: Int)

class Order(val id: Long, val customerId: Long, var status: String, val lines: List<OrderLine>) {
    /** {"id":..,"customer_id":..,"status":..,"lines":[{"sku":..,"qty":..}],"total_qty":..} */
    fun appendJson(sb: StringBuilder) {
        sb.append("{\"id\":$id,\"customer_id\":$customerId,\"status\":\"$status\",\"lines\":[")
        lines.joinTo(sb, ",") { "{\"sku\":\"${it.sku}\",\"qty\":${it.qty}}" }
        sb.append("],\"total_qty\":${lines.sumOf { it.qty }}}")
    }

    fun json() = buildString { appendJson(this) }
}

/** Orders in memory plus the journal; every member holds the one lock. */
class OrderStore(customersPath: String, journalPath: String) {
    private val lock = Any()
    private val customers = HashSet<Long>()
    private val orders = ArrayList<Order>()                      // orders[id - 1]
    private val byCustomer = HashMap<Long, MutableList<Order>>() // ascending id
    private val journal: FileOutputStream

    init {
        val file = JsonParser.parse(File(customersPath).readText()) as Map<*, *>
        for (c in file["customers"] as List<*>) customers.add((c as Map<*, *>)["id"] as Long)
        val journalFile = File(journalPath)
        if (journalFile.exists()) replay(journalFile)
        journal = FileOutputStream(journalFile, true)
    }

    /** Applies every complete line of the journal (a last line without '\n' is ignored). */
    private fun replay(file: File) {
        val text = file.readText()
        for (line in text.substring(0, text.lastIndexOf('\n') + 1).lineSequence()) {
            if (line.isEmpty()) continue
            val entry = JsonParser.parse(line) as Map<*, *>
            if (entry["op"] == "create") {
                val o = entry["order"] as Map<*, *>
                val lines = (o["lines"] as List<*>).map { it as Map<*, *> }
                    .map { OrderLine(it["sku"] as String, (it["qty"] as Long).toInt()) }
                add(Order(o["id"] as Long, o["customer_id"] as Long, o["status"] as String, lines))
            } else {
                orders[(entry["id"] as Long).toInt() - 1].status = entry["status"] as String
            }
        }
    }

    private fun add(order: Order) {
        orders.add(order)
        byCustomer.getOrPut(order.customerId) { mutableListOf() }.add(order)
    }

    /** One journal line, written to the OS before the caller replies. */
    private fun append(json: String) = journal.write("$json\n".toByteArray(Charsets.UTF_8))

    fun hasCustomer(id: Long) = id in customers

    fun exists(id: Long) = synchronized(lock) { id in 1..orders.size }

    fun json(id: Long): String? = synchronized(lock) { if (id in 1..orders.size) orders[id.toInt() - 1].json() else null }

    /** {"customer_id":..,"orders":[...]} with at most `limit` orders, highest id first. */
    fun latestJson(customerId: Long, limit: Int): String = synchronized(lock) {
        buildString {
            append("{\"customer_id\":$customerId,\"orders\":[")
            val list = byCustomer[customerId].orEmpty()
            for ((n, order) in list.asReversed().take(limit).withIndex()) {
                if (n > 0) append(',')
                order.appendJson(this)
            }
            append("]}")
        }
    }

    /** Creates the order; returns its id and JSON. */
    fun create(customerId: Long, lines: List<OrderLine>): Pair<Long, String> = synchronized(lock) {
        val order = Order(orders.size + 1L, customerId, "new", lines)
        add(order)
        val json = order.json()
        append("{\"op\":\"create\",\"order\":$json}")
        order.id to json
    }

    /** Applies an allowed transition and returns the order's JSON; null for an invalid one. */
    fun setStatus(id: Long, status: String): String? = synchronized(lock) {
        val order = orders[id.toInt() - 1]
        val allowed = when (order.status to status) {
            "new" to "paid", "paid" to "shipped", "new" to "cancelled" -> true
            else -> false
        }
        if (!allowed) return null
        order.status = status
        append("{\"op\":\"status\",\"id\":$id,\"status\":\"$status\"}")
        order.json()
    }

    fun close() = journal.close()
}

val STATUSES = setOf("new", "paid", "shipped", "cancelled")
val stopRequested = CountDownLatch(1)
lateinit var store: OrderStore

fun main(args: Array<String>) {
    val port = args[0].toInt()
    store = OrderStore(args[1], args[2])

    val server = HttpServer.create(InetSocketAddress("127.0.0.1", port), 512)
    server.createContext("/", ::handle)
    server.executor = Executors.newVirtualThreadPerTaskExecutor()
    server.start()

    stopRequested.await()
    server.stop(1)              // returns as soon as in-flight exchanges are done (max 1 s)
    store.close()
    exitProcess(0)
}

fun handle(ex: HttpExchange) {
    val body = ex.requestBody.readAllBytes().toString(Charsets.UTF_8)   // always drain the body first
    val path = ex.requestURI.rawPath
    val seg = path.split('/')                                             // "/orders/7" -> "", orders, 7
    val method = ex.requestMethod
    when {
        method == "POST" && path == "/orders" -> createOrder(ex, body)
        method == "GET" && seg.size == 3 && seg[1] == "orders" -> {
            val json = digits(seg[2])?.let { store.json(it) }
            if (json != null) ex.reply(200, json) else ex.error(404, "not_found")
        }
        method == "PATCH" && seg.size == 3 && seg[1] == "orders" -> patchOrder(ex, digits(seg[2]), body)
        method == "GET" && seg.size == 4 && seg[1] == "customers" && seg[3] == "orders" -> listOrders(ex, digits(seg[2]))
        method == "GET" && path == "/shutdown" -> {
            val bye = "bye".toByteArray()
            ex.responseHeaders.set("Content-Type", "text/plain")
            ex.sendResponseHeaders(200, bye.size.toLong())
            ex.responseBody.use { it.write(bye) }
            stopRequested.countDown()
        }
        else -> ex.error(404, "not_found")
    }
}

/** POST /orders: checks in the spec's order, the first failure decides the answer. */
fun createOrder(ex: HttpExchange, body: String) {
    val root = try {
        JsonParser.parse(body)
    } catch (e: IllegalArgumentException) {
        return ex.error(400, "bad_request")
    }
    val lines = (root as? Map<*, *>)?.get("lines") as? List<*>
    if (root !is Map<*, *> || !isInteger(root["customer_id"]) || lines == null ||
        lines.any { it !is Map<*, *> || it["sku"] !is String || !isInteger(it["qty"]) })
        return ex.error(400, "bad_request")
    val cid = root["customer_id"] as? Long
    if (cid == null || !store.hasCustomer(cid)) return ex.error(422, "unknown_customer")
    if (lines.size !in 1..50) return ex.error(422, "invalid_lines")
    val orderLines = ArrayList<OrderLine>()
    for (line in lines.map { it as Map<*, *> }) {
        val sku = line["sku"] as String
        if (!isSku(sku)) return ex.error(422, "invalid_sku")
        val qty = line["qty"] as? Long
        if (qty == null || qty !in 1..999) return ex.error(422, "invalid_qty")
        orderLines.add(OrderLine(sku, qty.toInt()))
    }
    val (id, json) = store.create(cid, orderLines)
    ex.responseHeaders.set("Location", "/orders/$id")
    ex.reply(201, json)
}

/** PATCH /orders/<id>: unknown order (404) before the body (400), then the transition (409). */
fun patchOrder(ex: HttpExchange, id: Long?, body: String) {
    if (id == null || !store.exists(id)) return ex.error(404, "not_found")
    val status = try {
        (JsonParser.parse(body) as? Map<*, *>)?.get("status") as? String
    } catch (e: IllegalArgumentException) {
        null
    }
    if (status == null || status !in STATUSES) return ex.error(400, "bad_request")
    val json = store.setStatus(id, status) ?: return ex.error(409, "invalid_transition")
    ex.reply(200, json)
}

/** GET /customers/<id>/orders?limit=N: unknown customer (404) before a bad limit (400). */
fun listOrders(ex: HttpExchange, cid: Long?) {
    if (cid == null || !store.hasCustomer(cid)) return ex.error(404, "not_found")
    var limitText = "10"
    for (pair in ex.requestURI.rawQuery?.split('&').orEmpty()) {          // the last "limit" wins
        if (URLDecoder.decode(pair.substringBefore('='), Charsets.UTF_8) == "limit")
            limitText = URLDecoder.decode(if ('=' in pair) pair.substringAfter('=') else "", Charsets.UTF_8)
    }
    val limit = digits(limitText)
    if (limit == null || limit !in 1..100) return ex.error(400, "bad_request")
    ex.reply(200, store.latestJson(cid, limit.toInt()))
}

fun HttpExchange.reply(status: Int, json: String) {
    val bytes = json.toByteArray(Charsets.UTF_8)
    responseHeaders.set("Content-Type", "application/json")
    sendResponseHeaders(status, bytes.size.toLong())
    responseBody.use { it.write(bytes) }
}

fun HttpExchange.error(status: Int, code: String) = reply(status, "{\"error\":\"$code\"}")

/** A JSON number written without fraction or exponent. */
fun isInteger(v: Any?) = v is Long || v is BigInteger

/** ^[A-Z]{3}-[0-9]{4}$, ASCII only. */
fun isSku(s: String) =
    s.length == 8 && s[3] == '-' && s.substring(0, 3).all { it in 'A'..'Z' } && s.substring(4).all { it in '0'..'9' }

/** Decimal digits only (no sign, no spaces, 1-18 of them), else null. */
fun digits(text: String): Long? =
    if (text.length in 1..18 && text.all { it in '0'..'9' }) text.toLong() else null

/** Minimal RFC 8259 parser into LinkedHashMap / ArrayList / String / Long / BigInteger / Double / Boolean / null. */
class JsonParser private constructor(private val s: String) {
    private var pos = 0

    companion object {
        fun parse(text: String): Any? {
            val p = JsonParser(text)
            val value = p.value()
            p.ws()
            if (p.pos != text.length) p.fail("trailing characters")
            return value
        }
    }

    private fun fail(what: String): Nothing = throw IllegalArgumentException("JSON: $what at offset $pos")

    private fun ws() {
        while (pos < s.length && s[pos] in " \t\r\n") pos++
    }

    private fun next(): Char = if (pos < s.length) s[pos++] else fail("unexpected end")

    private fun value(): Any? {
        ws()
        return when (val c = next()) {
            '{' -> obj()
            '[' -> array()
            '"' -> string()
            't' -> literal("rue", true)
            'f' -> literal("alse", false)
            'n' -> literal("ull", null)
            else -> {
                if (c != '-' && c !in '0'..'9') fail("unexpected character '$c'")
                pos--
                number()
            }
        }
    }

    private fun obj(): Map<String, Any?> {
        val map = LinkedHashMap<String, Any?>()
        ws()
        if (pos < s.length && s[pos] == '}') { pos++; return map }
        while (true) {
            ws()
            if (next() != '"') fail("expected a key")
            val key = string()
            ws()
            if (next() != ':') fail("expected ':'")
            map[key] = value()
            ws()
            when (next()) {
                '}' -> return map
                ',' -> continue
                else -> fail("expected ',' or '}'")
            }
        }
    }

    private fun array(): List<Any?> {
        val list = ArrayList<Any?>()
        ws()
        if (pos < s.length && s[pos] == ']') { pos++; return list }
        while (true) {
            list.add(value())
            ws()
            when (next()) {
                ']' -> return list
                ',' -> continue
                else -> fail("expected ',' or ']'")
            }
        }
    }

    private fun literal(rest: String, value: Any?): Any? {
        if (!s.startsWith(rest, pos)) fail("bad literal")
        pos += rest.length
        return value
    }

    private fun string(): String {
        val sb = StringBuilder()
        while (true) {
            val c = next()
            when {
                c == '"' -> return sb.toString()
                c < ' ' -> fail("control character in string")
                c != '\\' -> sb.append(c)
                else -> when (val e = next()) {
                    '"', '\\', '/' -> sb.append(e)
                    'b' -> sb.append('\b')
                    'f' -> sb.append('\u000C')
                    'n' -> sb.append('\n')
                    'r' -> sb.append('\r')
                    't' -> sb.append('\t')
                    'u' -> {
                        if (pos + 4 > s.length) fail("bad \\u escape")
                        sb.append(s.substring(pos, pos + 4).toIntOrNull(16)?.toChar() ?: fail("bad \\u escape"))
                        pos += 4
                    }
                    else -> fail("bad escape")
                }
            }
        }
    }

    private fun number(): Any {
        val start = pos
        if (pos < s.length && s[pos] == '-') pos++
        if (pos < s.length && s[pos] == '0') pos++ else if (!digits()) fail("bad number")
        var integer = true
        if (pos < s.length && s[pos] == '.') {
            pos++
            if (!digits()) fail("bad fraction")
            integer = false
        }
        if (pos < s.length && (s[pos] == 'e' || s[pos] == 'E')) {
            pos++
            if (pos < s.length && (s[pos] == '+' || s[pos] == '-')) pos++
            if (!digits()) fail("bad exponent")
            integer = false
        }
        val text = s.substring(start, pos)
        if (!integer) return text.toDouble()
        return text.toLongOrNull() ?: BigInteger(text)          // an integer too big for a Long stays an integer
    }

    private fun digits(): Boolean {
        val start = pos
        while (pos < s.length && s[pos] in '0'..'9') pos++
        return pos > start
    }
}
