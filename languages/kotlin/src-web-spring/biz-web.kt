/*
 * Task: biz-web - server-rendered customer records web app: a paged list, an edit form, form posts
 * with validation, 303 after a save, 422 with the error list after a failed one.
 * Third-party variant web-spring: Spring Boot 4.2 (Spring MVC on embedded Tomcat) instead of the
 * JDK's com.sun.net.httpserver.
 *
 * Approach: a @SpringBootApplication started with runApplication, and one @RestController class
 * (constructor injection) with @GetMapping("/"), @GetMapping("/customers/{id}/edit"),
 * @PostMapping("/customers/{id}") and @GetMapping("/shutdown"); Spring MVC matches exact,
 * case-sensitive paths. Anything else, including a known path with another method (Spring's 405),
 * is turned into the plain-text 404 by a @RestControllerAdvice. Query and form values come from the
 * servlet request (Tomcat decodes the urlencoded body as UTF-8); for a repeated key the last of
 * getParameterValues wins. Pages are built with buildString (the stdlib row's markup), and every
 * value goes through Spring's HtmlUtils.htmlEscape(s, "UTF-8") (& < > " ' only). The customers file
 * is read with Jackson 3 (Spring Boot's JSON library). Customers are immutable data classes in an
 * AtomicReferenceArray indexed by id - 1, so pages render without a lock.
 *
 * Kotlin notes: @SpringBootApplication(proxyBeanMethods = false) needs no CGLIB subclass, so the
 * Kotlin classes stay final (no all-open plugin). The controllers are registered with @Import:
 * component scanning finds nothing in the jar kotlinc writes, which has no directory entries.
 * kotlin-reflect lets Spring read Kotlin parameter names and nullability. String bodies go
 * through StringHttpMessageConverter, which sets Content-Length; the 303 has no body and Tomcat sends Content-Length: 0. /shutdown answers "bye" and starts a thread that closes the
 * context (graceful: the in-flight response finishes) and exits with status 0.
 */
@file:JvmName("Main")  // fixed entry class name, so the run line can put lib/* on the classpath

package bench

import jakarta.servlet.http.HttpServletRequest
import java.io.File
import java.net.URI
import java.util.concurrent.atomic.AtomicReferenceArray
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
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RestController
import org.springframework.web.bind.annotation.RestControllerAdvice
import org.springframework.web.servlet.NoHandlerFoundException
import org.springframework.web.util.HtmlUtils
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper

const val PAGE_SIZE = 50
val HTML: MediaType = MediaType.parseMediaType("text/html; charset=utf-8")

data class Customer(val id: Int, val name: String, val email: String, val phone: String,
                    val creditLimit: Int, val active: Boolean, val notes: String)

/** The six editable values as text, as shown in (or submitted from) the edit form. */
data class FormValues(val name: String, val email: String, val phone: String,
                      val creditLimit: String, val active: Boolean, val notes: String) {
    constructor(c: Customer) : this(c.name, c.email, c.phone, c.creditLimit.toString(), c.active, c.notes)
}

lateinit var customers: AtomicReferenceArray<Customer>
var pages = 0

@SpringBootApplication(proxyBeanMethods = false)   // no CGLIB subclass, so the class can stay final
@Import(Routes::class, NotFoundAdvice::class)      // the jar kotlinc writes has no directory entries to scan
class BizWebApp

fun main(args: Array<String>) {
    val list = JsonMapper.shared().readTree(File(args[1]))["customers"]
    customers = AtomicReferenceArray((list as Iterable<JsonNode>).map {
        Customer(it["id"].intValue(), it["name"].stringValue(), it["email"].stringValue(), it["phone"].stringValue(),
                 it["credit_limit"].intValue(), it["active"].booleanValue(), it["notes"].stringValue())
    }.toTypedArray())
    pages = (customers.length() + PAGE_SIZE - 1) / PAGE_SIZE

    runApplication<BizWebApp>(*args) {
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
    @GetMapping("/")
    fun list(request: HttpServletRequest): ResponseEntity<String> {
        val page = digits(request.last("page") ?: "1")
        if (page == null || page !in 1..pages) return notFound()
        return html(HttpStatus.OK, listPage(page.toInt()))
    }

    @GetMapping("/customers/{id}/edit")
    fun edit(@PathVariable id: String, request: HttpServletRequest): ResponseEntity<String> {
        val c = find(id) ?: return notFound()
        return html(HttpStatus.OK, editPage(c.id, FormValues(c), request.last("saved") == "1", emptyList()))
    }

    @PostMapping("/customers/{id}")
    fun save(@PathVariable id: String, request: HttpServletRequest): ResponseEntity<String> {
        val current = find(id) ?: return notFound()
        val v = FormValues(request.field("name"), request.field("email"), request.field("phone"),
                           request.field("credit_limit"), request.last("active") != null, request.field("notes"))
        val errors = validate(v)
        if (errors.isNotEmpty()) return html(HttpStatus.UNPROCESSABLE_CONTENT, editPage(current.id, v, false, errors))
        customers.set(current.id - 1, Customer(current.id, v.name, v.email, v.phone, v.creditLimit.toInt(), v.active, v.notes))
        return ResponseEntity.status(HttpStatus.SEE_OTHER).location(URI.create("/customers/${current.id}/edit?saved=1")).build()
    }

    @GetMapping("/shutdown")
    fun shutdown(): ResponseEntity<String> {
        Thread.ofPlatform().start { exitProcess(SpringApplication.exit(context)) }
        return ResponseEntity.ok().contentType(MediaType.TEXT_PLAIN).body("bye")
    }
}

/** Unknown paths and wrong methods: 404 "Not Found" (Spring's own answers would be 404 JSON / 405). */
@RestControllerAdvice
class NotFoundAdvice {
    @ExceptionHandler(NoHandlerFoundException::class, HttpRequestMethodNotSupportedException::class)
    fun notFound(): ResponseEntity<String> = bench.notFound()
}

fun html(status: HttpStatus, page: String): ResponseEntity<String> = ResponseEntity.status(status).contentType(HTML).body(page)

fun notFound(): ResponseEntity<String> =
    ResponseEntity.status(HttpStatus.NOT_FOUND).contentType(MediaType.TEXT_PLAIN).body("Not Found")

/** The last value of a query or form key (a repeated key: the last one wins), or null. */
fun HttpServletRequest.last(key: String): String? = getParameterValues(key)?.last()

/** A text field of the form: missing is the empty string. */
fun HttpServletRequest.field(key: String): String = last(key) ?: ""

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
fun esc(s: String): String = HtmlUtils.htmlEscape(s, "UTF-8")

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
