/*
 * Task: biz-web - server-rendered customer records web app: a paged list, an edit form, form posts
 * with validation, 303 after a save, 422 with the error list after a failed one.
 * First-party package variant web-ktor: Ktor 3.6 (JetBrains) on its own CIO engine instead of the
 * JDK's com.sun.net.httpserver.
 *
 * Approach: embeddedServer(CIO) with a routing block: get("/"), get("/customers/{id}/edit"),
 * post("/customers/{id}") and get("/shutdown"). Query values come from queryParameters and the form
 * from receiveParameters() (Ktor decodes the urlencoded body: '+' is a space, %XX bytes as UTF-8);
 * for a repeated key the last of getAll() wins. Pages are built with buildString (the stdlib row's
 * markup; kotlinx.html would write checked="checked", not the contract's bare checked) and every
 * value goes through esc() (& < > " ' only). The customers file is read with kotlinx.serialization's
 * JSON tree. Customers are immutable data classes in an AtomicReferenceArray indexed by id - 1, so
 * pages render without a lock while CIO runs requests on several threads.
 * Anything else, including a known path with another method, falls through to a tailcard route
 * that answers the plain-text 404; an intercept rejects a raw path starting with "//" (Ktor's router
 * drops empty segments). /shutdown answers "bye" and stops the server from a second thread.
 */
@file:JvmName("Main")  // fixed entry class name, so the run line can put lib/* on the classpath

package bench

import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.http.Parameters
import io.ktor.http.withCharset
import io.ktor.server.application.ApplicationCall
import io.ktor.server.application.ApplicationCallPipeline
import io.ktor.server.application.call
import io.ktor.server.cio.CIO
import io.ktor.server.engine.EmbeddedServer
import io.ktor.server.engine.embeddedServer
import io.ktor.server.request.receiveParameters
import io.ktor.server.request.uri
import io.ktor.server.response.header
import io.ktor.server.response.respondText
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.route
import io.ktor.server.routing.routing
import java.io.File
import java.util.concurrent.atomic.AtomicReferenceArray
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

const val PAGE_SIZE = 50
val HTML = ContentType.Text.Html.withCharset(Charsets.UTF_8)

data class Customer(val id: Int, val name: String, val email: String, val phone: String,
                    val creditLimit: Int, val active: Boolean, val notes: String)

/** The six editable values as text, as shown in (or submitted from) the edit form. */
data class FormValues(val name: String, val email: String, val phone: String,
                      val creditLimit: String, val active: Boolean, val notes: String) {
    constructor(c: Customer) : this(c.name, c.email, c.phone, c.creditLimit.toString(), c.active, c.notes)
}

lateinit var customers: AtomicReferenceArray<Customer>
var pages = 0
lateinit var server: EmbeddedServer<*, *>

fun main(args: Array<String>) {
    val list = Json.parseToJsonElement(File(args[1]).readText()).jsonObject["customers"]!!.jsonArray
    customers = AtomicReferenceArray(list.map {
        val o = it.jsonObject
        fun s(k: String) = o[k]!!.jsonPrimitive.content
        Customer(o["id"]!!.jsonPrimitive.int, s("name"), s("email"), s("phone"),
                 o["credit_limit"]!!.jsonPrimitive.int, o["active"]!!.jsonPrimitive.boolean, s("notes"))
    }.toTypedArray())
    pages = (customers.length() + PAGE_SIZE - 1) / PAGE_SIZE

    server = embeddedServer(CIO, port = args[0].toInt(), host = "127.0.0.1") {
        intercept(ApplicationCallPipeline.Plugins) {
            if (call.request.uri.startsWith("//")) { call.notFound(); finish() }
        }
        routing {
            get("/") {
                val page = digits(call.request.queryParameters.last("page") ?: "1")
                if (page == null || page !in 1..pages) return@get call.notFound()
                call.respondText(listPage(page.toInt()), HTML)
            }
            get("/customers/{id}/edit") {
                val c = find(call.parameters["id"]!!) ?: return@get call.notFound()
                val saved = call.request.queryParameters.last("saved") == "1"
                call.respondText(editPage(c.id, FormValues(c), saved, emptyList()), HTML)
            }
            post("/customers/{id}") {
                val form = call.receiveParameters()            // read the body before deciding on 404
                val current = find(call.parameters["id"]!!) ?: return@post call.notFound()
                fun field(k: String) = form.last(k) ?: ""
                val v = FormValues(field("name"), field("email"), field("phone"), field("credit_limit"),
                                   form.last("active") != null, field("notes"))
                val errors = validate(v)
                if (errors.isNotEmpty())
                    return@post call.respondText(editPage(current.id, v, false, errors), HTML, HttpStatusCode.UnprocessableEntity)
                customers.set(current.id - 1, Customer(current.id, v.name, v.email, v.phone, v.creditLimit.toInt(), v.active, v.notes))
                call.response.header(HttpHeaders.Location, "/customers/${current.id}/edit?saved=1")
                call.respondText("", ContentType.Text.Plain, HttpStatusCode.SeeOther)
            }
            get("/shutdown") {
                call.respondText("bye", ContentType.Text.Plain)
                Thread.ofPlatform().start { server.stop(100, 2000) }
            }
            route("{...}") { handle { call.notFound() } }
        }
    }
    server.start(wait = true)
}

suspend fun ApplicationCall.notFound() = respondText("Not Found", ContentType.Text.Plain, HttpStatusCode.NotFound)

/** The last value of a query or form key (a repeated key: the last one wins), or null. */
fun Parameters.last(key: String): String? = getAll(key)?.lastOrNull()

/** The customer with this path id, or null (not digits, or no such id -> 404). */
fun find(id: String): Customer? {
    val n = digits(id) ?: return null
    return if (n in 1..customers.length()) customers.get(n.toInt() - 1) else null
}

/** Decimal digits only (no sign, no spaces, 1-18 of them), else null. */
fun digits(text: String): Long? =
    if (text.length in 1..18 && text.all { it in '0'..'9' }) text.toLong() else null

fun listPage(page: Int) = buildString {
    append("<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customers</title></head><body>\n<h1>Customers</h1>\n")
    append("<table data-page=\"$page\" data-pages=\"$pages\" data-total=\"${customers.length()}\">\n")
    append("<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n")
    for (i in (page - 1) * PAGE_SIZE until minOf(page * PAGE_SIZE, customers.length())) {
        val c = customers.get(i)
        append("<tr data-id=\"${c.id}\"><td data-field=\"name\">${esc(c.name)}</td><td data-field=\"email\">${esc(c.email)}</td>")
        append("<td data-field=\"credit_limit\">${c.creditLimit}</td><td data-field=\"active\">${if (c.active) "yes" else "no"}</td>")
        append("<td><a href=\"/customers/${c.id}/edit\">Edit</a></td></tr>\n")
    }
    append("</table>\n<p>")
    if (page > 1) append("<a href=\"/?page=${page - 1}\">Previous</a> ")
    if (page < pages) append("<a href=\"/?page=${page + 1}\">Next</a>")
    append("</p>\n</body></html>\n")
}

fun editPage(id: Int, v: FormValues, saved: Boolean, errors: List<String>) = buildString {
    append("<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customer $id</title></head><body>\n<h1>Customer $id</h1>\n")
    if (saved) append("<p data-saved=\"1\">Saved</p>\n")
    if (errors.isNotEmpty()) {
        append("<ul data-errors=\"${errors.size}\">\n")
        for (field in errors) append("<li data-error=\"$field\">${errorText(field)}</li>\n")
        append("</ul>\n")
    }
    append("<form method=\"post\" action=\"/customers/$id\">\n")
    append("<label>Name <input type=\"text\" name=\"name\" value=\"${esc(v.name)}\"></label><br>\n")
    append("<label>Email <input type=\"text\" name=\"email\" value=\"${esc(v.email)}\"></label><br>\n")
    append("<label>Phone <input type=\"text\" name=\"phone\" value=\"${esc(v.phone)}\"></label><br>\n")
    append("<label>Credit limit <input type=\"text\" name=\"credit_limit\" value=\"${esc(v.creditLimit)}\"></label><br>\n")
    append(if (v.active) "<label><input type=\"checkbox\" name=\"active\" value=\"1\" checked> Active</label><br>\n"
           else "<label><input type=\"checkbox\" name=\"active\" value=\"1\"> Active</label><br>\n")
    append("<label>Notes <textarea name=\"notes\">${esc(v.notes)}</textarea></label><br>\n")
    append("<button type=\"submit\">Save</button>\n</form>\n<p><a href=\"/\">Back to the list</a></p>\n</body></html>\n")
}

fun errorText(field: String) = when (field) {
    "name" -> "Name must be 1 to 100 characters."
    "email" -> "Email must look like name@example.com."
    else -> "Credit limit must be a whole number from 0 to 1000000."
}

/** HTML escaping for text and attribute values: & < > " ' only (the page is UTF-8). */
fun esc(s: String): String = buildString(s.length + 16) {
    for (ch in s) when (ch) {
        '&' -> append("&amp;"); '<' -> append("&lt;"); '>' -> append("&gt;")
        '"' -> append("&quot;"); '\'' -> append("&#39;"); else -> append(ch)
    }
}

/** The shared validation rules (biz-desktop README); returns the failing fields in order. */
fun validate(v: FormValues): List<String> = buildList {
    if (v.name.codePointCount(0, v.name.length) !in 1..100) add("name")
    val at = v.email.indexOf('@')
    val domain = if (at < 0) "" else v.email.substring(at + 1)
    if (!(at > 0 && v.email.lastIndexOf('@') == at && domain.length >= 3 && '.' in domain.substring(1, domain.length - 1)))
        add("email")
    val limit = if (v.creditLimit.length <= 7) digits(v.creditLimit) else null
    if (limit == null || limit > 1_000_000) add("credit_limit")
}
