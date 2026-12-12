/*
 * Task: orders-api - JSON REST service for orders with an append-only journal that is replayed on
 * start-up (create, read, list per customer, status workflow new -> paid -> shipped / cancelled).
 * First-party package variant web-ktor: Ktor 3.6 (JetBrains) on its own CIO engine and
 * kotlinx.serialization's JSON tree instead of com.sun.net.httpserver and a hand-written parser.
 *
 * Approach: embeddedServer(CIO) with post("/orders"), get/patch("/orders/{id}"),
 * get("/customers/{id}/orders") and get("/shutdown"). Bodies are read with receiveText() and parsed
 * into a JsonElement (Json.parseToJsonElement: strict, no trailing tokens), so the spec's checks run
 * in the spec's order; an integer is an unquoted primitive whose text is a JSON integer literal
 * ("2" yes; "2.0", "2e0", "\"2\"", true and null no). Responses and journal lines are JsonObjects
 * built in the spec's field order; toString() is compact JSON. An OrderStore holds the state and the
 * journal behind one lock (CIO runs handlers on several threads): a change takes the id, updates
 * memory, appends its journal line and writes it to the OS (an unbuffered FileOutputStream.write; no
 * fsync) before the response is sent. Unknown paths and other methods go to a tailcard route that
 * answers 404 {"error":"not_found"}; an intercept rejects a raw path starting with "//".
 * /shutdown answers "bye" and stops the server from a second thread; main then closes the journal.
 */
@file:JvmName("Main")  // fixed entry class name, so the run line can put lib/* on the classpath

package bench

import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.ApplicationCall
import io.ktor.server.application.ApplicationCallPipeline
import io.ktor.server.application.call
import io.ktor.server.cio.CIO
import io.ktor.server.engine.EmbeddedServer
import io.ktor.server.engine.embeddedServer
import io.ktor.server.request.receiveText
import io.ktor.server.request.uri
import io.ktor.server.response.header
import io.ktor.server.response.respondText
import io.ktor.server.routing.get
import io.ktor.server.routing.patch
import io.ktor.server.routing.post
import io.ktor.server.routing.route
import io.ktor.server.routing.routing
import java.io.File
import java.io.FileOutputStream
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

val STATUSES = setOf("new", "paid", "shipped", "cancelled")
val INTEGER = Regex("-?(0|[1-9][0-9]*)")

data class OrderLine(val sku: String, val qty: Int)

class Order(val id: Long, val customerId: Long, var status: String, val lines: List<OrderLine>) {
    /** The order as the API shows it: {"id","customer_id","status","lines","total_qty"}. */
    fun view(): JsonObject = buildJsonObject {
        put("id", id)
        put("customer_id", customerId)
        put("status", status)
        putJsonArray("lines") { for (l in lines) addJsonObject { put("sku", l.sku); put("qty", l.qty) } }
        put("total_qty", lines.sumOf { it.qty })
    }
}

/** Orders in memory plus the journal; every member holds the one lock. */
class OrderStore(customersPath: String, journalPath: String) {
    private val lock = Any()
    private val customers = HashSet<Long>()
    private val orders = ArrayList<Order>()                      // orders[id - 1]
    private val byCustomer = HashMap<Long, MutableList<Order>>() // ascending id
    private val journal: FileOutputStream

    init {
        val root = Json.parseToJsonElement(File(customersPath).readText()).jsonObject
        for (c in root["customers"]!!.jsonArray) customers.add(c.jsonObject["id"]!!.jsonPrimitive.long)
        val journalFile = File(journalPath)
        if (journalFile.exists()) replay(journalFile)
        journal = FileOutputStream(journalFile, true)
    }

    /** Applies every complete line of the journal (a last line without '\n' is ignored). */
    private fun replay(file: File) {
        val text = file.readText()
        for (line in text.substring(0, text.lastIndexOf('\n') + 1).lineSequence()) {
            if (line.isEmpty()) continue
            val entry = Json.parseToJsonElement(line).jsonObject
            if (entry["op"]!!.jsonPrimitive.content == "create") {
                val o = entry["order"]!!.jsonObject
                val lines = o["lines"]!!.jsonArray.map {
                    OrderLine(it.jsonObject["sku"]!!.jsonPrimitive.content, it.jsonObject["qty"]!!.jsonPrimitive.int)
                }
                add(Order(o["id"]!!.jsonPrimitive.long, o["customer_id"]!!.jsonPrimitive.long, o["status"]!!.jsonPrimitive.content, lines))
            } else {
                orders[entry["id"]!!.jsonPrimitive.int - 1].status = entry["status"]!!.jsonPrimitive.content
            }
        }
    }

    private fun add(order: Order) {
        orders.add(order)
        byCustomer.getOrPut(order.customerId) { mutableListOf() }.add(order)
    }

    /** One journal line, written to the OS before the caller replies. */
    private fun append(entry: JsonObject) = journal.write((entry.toString() + "\n").toByteArray())

    fun hasCustomer(id: Long) = id in customers

    fun exists(id: Long) = synchronized(lock) { id in 1..orders.size }

    fun view(id: Long): JsonObject? = synchronized(lock) { if (id in 1..orders.size) orders[id.toInt() - 1].view() else null }

    /** At most `limit` of the customer's orders, highest id first. */
    fun latest(customerId: Long, limit: Int): List<JsonObject> = synchronized(lock) {
        byCustomer[customerId].orEmpty().asReversed().take(limit).map { it.view() }
    }

    fun create(customerId: Long, lines: List<OrderLine>): JsonObject = synchronized(lock) {
        val order = Order(orders.size + 1L, customerId, "new", lines)
        add(order)
        val view = order.view()
        append(buildJsonObject { put("op", "create"); put("order", view) })
        view
    }

    /** Applies an allowed transition and returns the order; null for an invalid one. */
    fun setStatus(id: Long, status: String): JsonObject? = synchronized(lock) {
        val order = orders[id.toInt() - 1]
        val allowed = when (order.status to status) {
            "new" to "paid", "paid" to "shipped", "new" to "cancelled" -> true
            else -> false
        }
        if (!allowed) return null
        order.status = status
        append(buildJsonObject { put("op", "status"); put("id", id); put("status", status) })
        order.view()
    }

    fun close() = journal.close()
}

lateinit var store: OrderStore
lateinit var server: EmbeddedServer<*, *>

fun main(args: Array<String>) {
    store = OrderStore(args[1], args[2])
    server = embeddedServer(CIO, port = args[0].toInt(), host = "127.0.0.1") {
        intercept(ApplicationCallPipeline.Plugins) {
            if (call.request.uri.startsWith("//")) { call.error(HttpStatusCode.NotFound, "not_found"); finish() }
        }
        routing {
            // POST /orders: checks in the spec's order, the first failure decides the answer.
            post("/orders") {
                val root = parse(call.receiveText()) as? JsonObject
                val lines = root?.get("lines") as? JsonArray
                if (root == null || !isInteger(root["customer_id"]) || lines == null)
                    return@post call.error(HttpStatusCode.BadRequest, "bad_request")
                if (lines.any { l -> l !is JsonObject || (l["sku"] as? JsonPrimitive)?.isString != true || !isInteger(l["qty"]) })
                    return@post call.error(HttpStatusCode.BadRequest, "bad_request")
                val cid = root["customer_id"]!!.jsonPrimitive.content.toLongOrNull()
                if (cid == null || !store.hasCustomer(cid)) return@post call.error(HttpStatusCode.UnprocessableEntity, "unknown_customer")
                if (lines.size !in 1..50) return@post call.error(HttpStatusCode.UnprocessableEntity, "invalid_lines")
                val orderLines = ArrayList<OrderLine>()
                for (l in lines) {
                    val sku = l.jsonObject["sku"]!!.jsonPrimitive.content
                    if (!isSku(sku)) return@post call.error(HttpStatusCode.UnprocessableEntity, "invalid_sku")
                    val qty = l.jsonObject["qty"]!!.jsonPrimitive.content.toIntOrNull()
                    if (qty == null || qty !in 1..999) return@post call.error(HttpStatusCode.UnprocessableEntity, "invalid_qty")
                    orderLines.add(OrderLine(sku, qty))
                }
                val view = store.create(cid, orderLines)
                call.response.header(HttpHeaders.Location, "/orders/${view["id"]}")
                call.json(HttpStatusCode.Created, view)
            }
            get("/orders/{id}") {
                val view = digits(call.parameters["id"]!!)?.let { store.view(it) }
                    ?: return@get call.error(HttpStatusCode.NotFound, "not_found")
                call.json(HttpStatusCode.OK, view)
            }
            // PATCH /orders/<id>: unknown order (404) before the body (400), then the transition (409).
            patch("/orders/{id}") {
                val body = call.receiveText()
                val n = digits(call.parameters["id"]!!)
                if (n == null || !store.exists(n)) return@patch call.error(HttpStatusCode.NotFound, "not_found")
                val status = ((parse(body) as? JsonObject)?.get("status") as? JsonPrimitive)?.takeIf { it.isString }?.content
                if (status == null || status !in STATUSES) return@patch call.error(HttpStatusCode.BadRequest, "bad_request")
                val view = store.setStatus(n, status) ?: return@patch call.error(HttpStatusCode.Conflict, "invalid_transition")
                call.json(HttpStatusCode.OK, view)
            }
            // GET /customers/<id>/orders?limit=N: unknown customer (404) before a bad limit (400).
            get("/customers/{id}/orders") {
                val cid = digits(call.parameters["id"]!!)
                if (cid == null || !store.hasCustomer(cid)) return@get call.error(HttpStatusCode.NotFound, "not_found")
                val limit = digits(call.request.queryParameters.getAll("limit")?.lastOrNull() ?: "10")   // the last "limit" wins
                if (limit == null || limit !in 1..100) return@get call.error(HttpStatusCode.BadRequest, "bad_request")
                val views = store.latest(cid, limit.toInt())
                call.json(HttpStatusCode.OK, buildJsonObject { put("customer_id", cid); put("orders", JsonArray(views)) })
            }
            get("/shutdown") {
                call.respondText("bye", ContentType.Text.Plain)
                Thread.ofPlatform().start { server.stop(100, 2000) }
            }
            route("{...}") { handle { call.error(HttpStatusCode.NotFound, "not_found") } }
        }
    }
    server.start(wait = true)
    store.close()
}

suspend fun ApplicationCall.json(status: HttpStatusCode, body: JsonElement) =
    respondText(body.toString(), ContentType.Application.Json, status)

suspend fun ApplicationCall.error(status: HttpStatusCode, code: String) =
    json(status, buildJsonObject { put("error", code) })

/** The request body as a JSON tree, or null if it is empty or not valid JSON. */
fun parse(body: String): JsonElement? =
    if (body.isEmpty()) null else try { Json.parseToJsonElement(body) } catch (e: IllegalArgumentException) { null }

/** A JSON number written without fraction or exponent (an unquoted primitive; true and null are not). */
fun isInteger(v: JsonElement?) = v is JsonPrimitive && !v.isString && INTEGER.matches(v.content)

/** ^[A-Z]{3}-[0-9]{4}$, ASCII only. */
fun isSku(s: String) =
    s.length == 8 && s[3] == '-' && (0..2).all { s[it] in 'A'..'Z' } && (4..7).all { s[it] in '0'..'9' }

/** Decimal digits only (no sign, no spaces, 1-18 of them), else null. */
fun digits(text: String): Long? =
    if (text.length in 1..18 && text.all { it in '0'..'9' }) text.toLong() else null
