/*
 * Task: orders-api - JSON REST service for orders with an append-only journal that is replayed on
 * start-up (create, read, list per customer, status workflow new -> paid -> shipped / cancelled).
 * Third-party variant web-spring: Spring Boot 4.2 (Spring MVC on embedded Tomcat) and its Jackson 3
 * instead of com.sun.net.httpserver and a hand-written JSON parser.
 *
 * Approach: a @SpringBootApplication and one @RestController with @PostMapping("/orders"),
 * @GetMapping / @PatchMapping("/orders/{id}"), @GetMapping("/customers/{id}/orders") and
 * @GetMapping("/shutdown"). Request bodies arrive as ByteArray and are parsed into Jackson's tree
 * (JsonNode), so the spec's checks run in the spec's order: a number without fraction or exponent
 * is an integral node ("2" yes; "2.0", "2e0", "\"2\"" and true no). Responses and journal lines are
 * data classes with @JsonPropertyOrder / @get:JsonProperty, written by Jackson in the spec's field
 * order. An OrderStore holds the state and the journal behind one lock: a change takes the id,
 * updates memory, appends its journal line and writes it to the OS (an unbuffered
 * FileOutputStream.write; no fsync) before the response is sent. Unknown paths and other methods
 * (Spring's 405) become 404 {"error":"not_found"} in a @RestControllerAdvice.
 *
 * Kotlin notes: @SpringBootApplication(proxyBeanMethods = false) needs no CGLIB subclass, so the
 * Kotlin classes stay final (no all-open plugin). The controllers are registered with @Import:
 * component scanning finds nothing in the jar kotlinc writes, which has no directory entries.
 * A JsonNode is used as Iterable<JsonNode> for the collection functions, because Jackson 3's
 * JsonNode has members of its own with those names.
 * Bodies are returned as ByteArray so Spring sets Content-Length (its streaming Jackson converter
 * goes chunked above Tomcat's 8 KB buffer). /shutdown answers "bye" and starts a thread that
 * closes the context (graceful: the in-flight response finishes) and exits with status 0.
 */
@file:JvmName("Main")  // fixed entry class name, so the run line can put lib/* on the classpath

package bench

import com.fasterxml.jackson.annotation.JsonProperty
import com.fasterxml.jackson.annotation.JsonPropertyOrder
import jakarta.servlet.http.HttpServletRequest
import java.io.File
import java.io.FileOutputStream
import java.net.URI
import kotlin.system.exitProcess
import org.springframework.boot.SpringApplication
import org.springframework.boot.autoconfigure.SpringBootApplication
import org.springframework.boot.runApplication
import org.springframework.context.ConfigurableApplicationContext
import org.springframework.context.annotation.Import
import org.springframework.http.HttpStatus
import org.springframework.http.MediaType
import org.springframework.http.ResponseEntity
import org.springframework.web.HttpRequestMethodNotSupportedException
import org.springframework.web.bind.annotation.ExceptionHandler
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PatchMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RestController
import org.springframework.web.bind.annotation.RestControllerAdvice
import org.springframework.web.servlet.NoHandlerFoundException
import tools.jackson.core.JacksonException
import tools.jackson.databind.DeserializationFeature
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper

val JSON: JsonMapper = JsonMapper.builder().enable(DeserializationFeature.FAIL_ON_TRAILING_TOKENS).build()
val STATUSES = setOf("new", "paid", "shipped", "cancelled")

@JsonPropertyOrder("sku", "qty")
data class OrderLine(val sku: String, val qty: Int)

/** The order as the API shows it: {"id","customer_id","status","lines","total_qty"}. */
@JsonPropertyOrder("id", "customer_id", "status", "lines", "total_qty")
data class OrderView(val id: Long, @get:JsonProperty("customer_id") val customerId: Long, val status: String,
                     val lines: List<OrderLine>, @get:JsonProperty("total_qty") val totalQty: Int)

@JsonPropertyOrder("customer_id", "orders")
data class CustomerOrders(@get:JsonProperty("customer_id") val customerId: Long, val orders: List<OrderView>)

@JsonPropertyOrder("op", "order")
data class CreateEntry(val op: String, val order: OrderView)

@JsonPropertyOrder("op", "id", "status")
data class StatusEntry(val op: String, val id: Long, val status: String)

data class ErrorBody(val error: String)

class Order(val id: Long, val customerId: Long, var status: String, val lines: List<OrderLine>) {
    fun view() = OrderView(id, customerId, status, lines, lines.sumOf { it.qty })
}

/** Orders in memory plus the journal; every member holds the one lock. */
class OrderStore(customersPath: String, journalPath: String) {
    private val lock = Any()
    private val customers = HashSet<Long>()
    private val orders = ArrayList<Order>()                      // orders[id - 1]
    private val byCustomer = HashMap<Long, MutableList<Order>>() // ascending id
    private val journal: FileOutputStream

    init {
        for (c in JSON.readTree(File(customersPath))["customers"]) customers.add(c["id"].longValue())
        val journalFile = File(journalPath)
        if (journalFile.exists()) replay(journalFile)
        journal = FileOutputStream(journalFile, true)
    }

    /** Applies every complete line of the journal (a last line without '\n' is ignored). */
    private fun replay(file: File) {
        val text = file.readText()
        for (line in text.substring(0, text.lastIndexOf('\n') + 1).lineSequence()) {
            if (line.isEmpty()) continue
            val entry = JSON.readTree(line)
            if (entry["op"].stringValue() == "create") {
                val o = entry["order"]
                val lines = (o["lines"] as Iterable<JsonNode>).map { OrderLine(it["sku"].stringValue(), it["qty"].intValue()) }
                add(Order(o["id"].longValue(), o["customer_id"].longValue(), o["status"].stringValue(), lines))
            } else {
                orders[entry["id"].intValue() - 1].status = entry["status"].stringValue()
            }
        }
    }

    private fun add(order: Order) {
        orders.add(order)
        byCustomer.getOrPut(order.customerId) { mutableListOf() }.add(order)
    }

    /** One journal line, written to the OS before the caller replies. */
    private fun append(entry: Any) = journal.write(JSON.writeValueAsBytes(entry) + '\n'.code.toByte())

    fun hasCustomer(id: Long) = id in customers

    fun exists(id: Long) = synchronized(lock) { id in 1..orders.size }

    fun view(id: Long): OrderView? = synchronized(lock) { if (id in 1..orders.size) orders[id.toInt() - 1].view() else null }

    /** At most `limit` of the customer's orders, highest id first. */
    fun latest(customerId: Long, limit: Int): List<OrderView> = synchronized(lock) {
        byCustomer[customerId].orEmpty().asReversed().take(limit).map { it.view() }
    }

    fun create(customerId: Long, lines: List<OrderLine>): OrderView = synchronized(lock) {
        val order = Order(orders.size + 1L, customerId, "new", lines)
        add(order)
        val view = order.view()
        append(CreateEntry("create", view))
        view
    }

    /** Applies an allowed transition and returns the order; null for an invalid one. */
    fun setStatus(id: Long, status: String): OrderView? = synchronized(lock) {
        val order = orders[id.toInt() - 1]
        val allowed = when (order.status to status) {
            "new" to "paid", "paid" to "shipped", "new" to "cancelled" -> true
            else -> false
        }
        if (!allowed) return null
        order.status = status
        append(StatusEntry("status", id, status))
        order.view()
    }

    fun close() = journal.close()
}

lateinit var store: OrderStore

@SpringBootApplication(proxyBeanMethods = false)   // no CGLIB subclass, so the class can stay final
@Import(Routes::class, NotFoundAdvice::class)      // the jar kotlinc writes has no directory entries to scan
class OrdersApp

fun main(args: Array<String>) {
    store = OrderStore(args[1], args[2])
    runApplication<OrdersApp>(*args) {
        setDefaultProperties(mapOf(
            "server.port" to args[0],
            "server.address" to "127.0.0.1",
            "spring.main.banner-mode" to "off",
            "logging.level.root" to "warn",
            "spring.web.resources.add-mappings" to "false"))
    }
}

@RestController
class Routes(private val context: ConfigurableApplicationContext) {
    // POST /orders: checks in the spec's order, the first failure decides the answer.
    @PostMapping("/orders")
    fun create(@RequestBody(required = false) body: ByteArray?): ResponseEntity<ByteArray> {
        val root = parse(body)
        val lines = root?.get("lines")
        if (root == null || !root.isObject || !isInteger(root["customer_id"]) || lines == null || !lines.isArray)
            return error(HttpStatus.BAD_REQUEST, "bad_request")
        if ((lines as Iterable<JsonNode>).any { !it.isObject || it["sku"]?.isString != true || !isInteger(it["qty"]) })
            return error(HttpStatus.BAD_REQUEST, "bad_request")
        val cid = root["customer_id"]
        if (!cid.canConvertToLong() || !store.hasCustomer(cid.longValue())) return error(HttpStatus.UNPROCESSABLE_CONTENT, "unknown_customer")
        if (lines.size() !in 1..50) return error(HttpStatus.UNPROCESSABLE_CONTENT, "invalid_lines")
        val orderLines = ArrayList<OrderLine>()
        for (l in lines) {
            val sku = l["sku"].stringValue()
            if (!isSku(sku)) return error(HttpStatus.UNPROCESSABLE_CONTENT, "invalid_sku")
            val qty = l["qty"]
            if (!qty.canConvertToInt() || qty.intValue() !in 1..999) return error(HttpStatus.UNPROCESSABLE_CONTENT, "invalid_qty")
            orderLines.add(OrderLine(sku, qty.intValue()))
        }
        val view = store.create(cid.longValue(), orderLines)
        return ResponseEntity.status(HttpStatus.CREATED).location(URI.create("/orders/${view.id}"))
            .contentType(MediaType.APPLICATION_JSON).body(JSON.writeValueAsBytes(view))
    }

    @GetMapping("/orders/{id}")
    fun get(@PathVariable id: String): ResponseEntity<ByteArray> {
        val view = digits(id)?.let { store.view(it) } ?: return error(HttpStatus.NOT_FOUND, "not_found")
        return json(HttpStatus.OK, view)
    }

    // PATCH /orders/<id>: unknown order (404) before the body (400), then the transition (409).
    @PatchMapping("/orders/{id}")
    fun patch(@PathVariable id: String, @RequestBody(required = false) body: ByteArray?): ResponseEntity<ByteArray> {
        val n = digits(id)
        if (n == null || !store.exists(n)) return error(HttpStatus.NOT_FOUND, "not_found")
        val status = parse(body)?.takeIf { it.isObject }?.get("status")?.takeIf { it.isString }?.stringValue()
        if (status == null || status !in STATUSES) return error(HttpStatus.BAD_REQUEST, "bad_request")
        val view = store.setStatus(n, status) ?: return error(HttpStatus.CONFLICT, "invalid_transition")
        return json(HttpStatus.OK, view)
    }

    // GET /customers/<id>/orders?limit=N: unknown customer (404) before a bad limit (400).
    @GetMapping("/customers/{id}/orders")
    fun list(@PathVariable id: String, request: HttpServletRequest): ResponseEntity<ByteArray> {
        val cid = digits(id)
        if (cid == null || !store.hasCustomer(cid)) return error(HttpStatus.NOT_FOUND, "not_found")
        val limit = digits(request.getParameterValues("limit")?.last() ?: "10")   // the last "limit" wins
        if (limit == null || limit !in 1..100) return error(HttpStatus.BAD_REQUEST, "bad_request")
        return json(HttpStatus.OK, CustomerOrders(cid, store.latest(cid, limit.toInt())))
    }

    @GetMapping("/shutdown")
    fun shutdown(): ResponseEntity<String> {
        Thread.ofPlatform().start {
            val code = SpringApplication.exit(context)
            store.close()
            exitProcess(code)
        }
        return ResponseEntity.ok().contentType(MediaType.TEXT_PLAIN).body("bye")
    }
}

/** Unknown paths and other methods: 404 {"error":"not_found"} (Spring's own answers would be 404 / 405). */
@RestControllerAdvice
class NotFoundAdvice {
    @ExceptionHandler(NoHandlerFoundException::class, HttpRequestMethodNotSupportedException::class)
    fun notFound(): ResponseEntity<ByteArray> = error(HttpStatus.NOT_FOUND, "not_found")
}

fun json(status: HttpStatus, body: Any): ResponseEntity<ByteArray> =
    ResponseEntity.status(status).contentType(MediaType.APPLICATION_JSON).body(JSON.writeValueAsBytes(body))

fun error(status: HttpStatus, code: String) = json(status, ErrorBody(code))

/** The request body as a JSON tree, or null if it is missing or not valid JSON. */
fun parse(body: ByteArray?): JsonNode? =
    if (body == null || body.isEmpty()) null else try { JSON.readTree(body) } catch (e: JacksonException) { null }

/** A JSON number written without fraction or exponent. */
fun isInteger(v: JsonNode?) = v != null && v.isIntegralNumber

/** ^[A-Z]{3}-[0-9]{4}$, ASCII only. */
fun isSku(s: String) =
    s.length == 8 && s[3] == '-' && (0..2).all { s[it] in 'A'..'Z' } && (4..7).all { s[it] in '0'..'9' }

/** Decimal digits only (no sign, no spaces, 1-18 of them), else null. */
fun digits(text: String): Long? =
    if (text.length in 1..18 && text.all { it in '0'..'9' }) text.toLong() else null
