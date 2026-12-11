/*
 * Task: biz-web - server-rendered customer records web app: a paged list, an edit form, form posts
 * with validation, 303 after a save, 422 with the error list after a failed one.
 *
 * Approach: the JDK's com.sun.net.httpserver.HttpServer (module jdk.httpserver, part of the JDK
 * that is Kotlin/JVM's platform library) with one context on "/" that routes by exact path and
 * method in a `when`, so a trailing '/', another case or another method is a 404. Handlers run on
 * virtual threads. Pages are built with buildString; every value from the data goes through a
 * small HTML escaper (neither kotlin-stdlib nor the JDK has one): & < > " ' become &amp; &lt; &gt;
 * &quot; &#39;, everything else stays raw UTF-8. Form bodies are split on '&' and the first '=',
 * then decoded with java.net.URLDecoder ('+' -> space, %XX -> UTF-8 bytes). Customers are
 * immutable data classes in an AtomicReferenceArray indexed by id - 1: a save replaces one
 * element, so pages render from consistent records without a lock.
 *
 * Kotlin notes: kotlinx.serialization is a separate library, so the customers file is read by a
 * small hand-written RFC 8259 parser (JsonParser below). sendResponseHeaders(status, length) sets
 * Content-Length (-1 = no body, sent as Content-length: 0). Request bodies are always read to the
 * end before replying. GET /shutdown answers "bye", then the main thread stops the server and
 * exits with status 0.
 */
import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import java.io.File
import java.net.InetSocketAddress
import java.net.URLDecoder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicReferenceArray
import kotlin.system.exitProcess

const val PAGE_SIZE = 50
const val HTML = "text/html; charset=utf-8"

data class Customer(val id: Int, val name: String, val email: String, val phone: String,
                    val creditLimit: Int, val active: Boolean, val notes: String)

/** The six editable values as text, as shown in (or submitted from) the edit form. */
data class FormValues(val name: String, val email: String, val phone: String,
                      val creditLimit: String, val active: Boolean, val notes: String) {
    constructor(c: Customer) : this(c.name, c.email, c.phone, c.creditLimit.toString(), c.active, c.notes)
}

lateinit var customers: AtomicReferenceArray<Customer>
var pages = 0
val stopRequested = CountDownLatch(1)

fun main(args: Array<String>) {
    val port = args[0].toInt()
    val list = (JsonParser.parse(File(args[1]).readText()) as Map<*, *>)["customers"] as List<*>
    customers = AtomicReferenceArray(list.map { it as Map<*, *> }.map {
        Customer((it["id"] as Long).toInt(), it["name"] as String, it["email"] as String, it["phone"] as String,
                 (it["credit_limit"] as Long).toInt(), it["active"] as Boolean, it["notes"] as String)
    }.toTypedArray())
    pages = (customers.length() + PAGE_SIZE - 1) / PAGE_SIZE

    val server = HttpServer.create(InetSocketAddress("127.0.0.1", port), 512)
    server.createContext("/", ::handle)
    server.executor = Executors.newVirtualThreadPerTaskExecutor()
    server.start()

    stopRequested.await()
    server.stop(1)              // returns as soon as in-flight exchanges are done (max 1 s)
    exitProcess(0)
}

fun handle(ex: HttpExchange) {
    val body = ex.requestBody.readAllBytes()                 // always drain the body first
    val path = ex.requestURI.rawPath
    val query = decodePairs(ex.requestURI.rawQuery)
    val seg = path.split('/')                                 // "/customers/7/edit" -> "", customers, 7, edit
    val method = ex.requestMethod
    when {
        method == "GET" && path == "/" -> {
            val page = digits(query["page"] ?: "1")
            if (page != null && page in 1..pages) ex.reply(200, HTML, listPage(page.toInt())) else ex.notFound()
        }
        method == "GET" && seg.size == 4 && seg[1] == "customers" && seg[3] == "edit" -> {
            val c = find(seg[2])
            if (c == null) ex.notFound() else ex.reply(200, HTML, editPage(c.id, FormValues(c), query["saved"] == "1", emptyList()))
        }
        method == "POST" && seg.size == 3 && seg[1] == "customers" -> {
            val current = find(seg[2]) ?: return ex.notFound()
            val form = decodePairs(body.toString(Charsets.UTF_8))
            val v = FormValues(form["name"] ?: "", form["email"] ?: "", form["phone"] ?: "",
                               form["credit_limit"] ?: "", "active" in form, form["notes"] ?: "")
            val errors = validate(v)
            if (errors.isNotEmpty()) return ex.reply(422, HTML, editPage(current.id, v, false, errors))
            customers.set(current.id - 1, current.copy(name = v.name, email = v.email, phone = v.phone,
                creditLimit = v.creditLimit.toInt(), active = v.active, notes = v.notes))
            ex.responseHeaders.set("Location", "/customers/${current.id}/edit?saved=1")
            ex.sendResponseHeaders(303, -1)
            ex.close()
        }
        method == "GET" && path == "/shutdown" -> {
            ex.reply(200, "text/plain", "bye")
            stopRequested.countDown()
        }
        else -> ex.notFound()
    }
}

fun HttpExchange.reply(status: Int, contentType: String, body: String) {
    val bytes = body.toByteArray(Charsets.UTF_8)
    responseHeaders.set("Content-Type", contentType)
    sendResponseHeaders(status, bytes.size.toLong())
    responseBody.use { it.write(bytes) }
}

fun HttpExchange.notFound() = reply(404, "text/plain", "Not Found")

/** The customer with this path id, or null (not digits, or no such id -> 404). */
fun find(id: String): Customer? {
    val n = digits(id) ?: return null
    return if (n in 1..customers.length()) customers.get(n.toInt() - 1) else null
}

/** Decimal digits only (no sign, no spaces, 1-18 of them), else null. */
fun digits(text: String): Long? =
    if (text.length in 1..18 && text.all { it in '0'..'9' }) text.toLong() else null

/** Query string or urlencoded form: pairs split on '&', key and value on the first '='; the last value wins. */
fun decodePairs(raw: String?): Map<String, String> {
    if (raw == null) return emptyMap()
    return raw.split('&').filter { it.isNotEmpty() }.associate { pair ->
        URLDecoder.decode(pair.substringBefore('='), Charsets.UTF_8) to
            URLDecoder.decode(if ('=' in pair) pair.substringAfter('=') else "", Charsets.UTF_8)
    }
}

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

/** HTML escaping for text and attribute values. */
fun esc(s: String) = buildString(s.length + 16) {
    for (c in s) {
        when (c) {
            '&' -> append("&amp;")
            '<' -> append("&lt;")
            '>' -> append("&gt;")
            '"' -> append("&quot;")
            '\'' -> append("&#39;")
            else -> append(c)
        }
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

/** Minimal RFC 8259 parser into LinkedHashMap / ArrayList / String / Long / Double / Boolean / null. */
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
        return if (integer) text.toLong() else text.toDouble()
    }

    private fun digits(): Boolean {
        val start = pos
        while (pos < s.length && s[pos] in '0'..'9') pos++
        return pos > start
    }
}
