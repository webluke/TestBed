/*
 * Task: http - minimal HTTP server.
 * Third-party variant web-spring: Spring Boot 4.2 (Spring MVC on embedded Tomcat) instead of the
 * JDK's com.sun.net.httpserver.
 *
 * Approach: a @SpringBootApplication started with runApplication and one @RestController with
 * @GetMapping handlers for "/", "/json" and "/shutdown". /json serializes data classes (Reply, Item)
 * with Spring Boot's JsonMapper (Jackson 3); @JsonPropertyOrder pins the field order to the spec's
 * byte sequence. The body is returned as ByteArray so Spring sets Content-Length (its streaming
 * Jackson converter goes chunked above Tomcat's 8 KB buffer). Anything else is 404 "Not Found":
 * static resources are off, so an unknown path raises NoHandlerFoundException, which a
 * @RestControllerAdvice turns (with a wrong method, Spring's 405) into the plain-text 404.
 *
 * Kotlin notes: @SpringBootApplication(proxyBeanMethods = false) needs no CGLIB subclass, so the
 * Kotlin classes stay final (no all-open plugin). The controllers are registered with @Import:
 * component scanning finds nothing in the jar kotlinc writes, which has no directory entries.
 * Configuration is in code (no application.properties). /shutdown answers "bye" and starts a thread that closes the
 * context (graceful: the in-flight response finishes) and exits with status 0.
 */
@file:JvmName("Main")  // fixed entry class name, so the run line can put lib/* on the classpath

package bench

import com.fasterxml.jackson.annotation.JsonPropertyOrder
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
import org.springframework.web.bind.annotation.RequestParam
import org.springframework.web.bind.annotation.RestController
import org.springframework.web.bind.annotation.RestControllerAdvice
import org.springframework.web.servlet.NoHandlerFoundException
import tools.jackson.databind.json.JsonMapper

@JsonPropertyOrder("id", "sq")
data class Item(val id: Int, val sq: Long)

@JsonPropertyOrder("n", "sum", "items")
data class Reply(val n: Int, val sum: Long, val items: List<Item>)

@SpringBootApplication(proxyBeanMethods = false)   // no CGLIB subclass, so the class can stay final
@Import(Routes::class, NotFoundAdvice::class)      // the jar kotlinc writes has no directory entries to scan
class HttpApp

fun main(args: Array<String>) {
    runApplication<HttpApp>(*args) {
        setDefaultProperties(mapOf(
            "server.port" to args[0],
            "server.address" to "127.0.0.1",
            "spring.main.banner-mode" to "off",
            "logging.level.root" to "warn",
            "spring.web.resources.add-mappings" to "false"))
    }
}

@RestController
class Routes(private val context: ConfigurableApplicationContext, private val json: JsonMapper) {
    @GetMapping("/")
    fun hello(): ResponseEntity<String> = ResponseEntity.ok().contentType(MediaType.TEXT_PLAIN).body("Hello, World!")

    @GetMapping("/json")
    fun json(@RequestParam(defaultValue = "0") n: Int): ResponseEntity<ByteArray> {
        val items = List(n) { Item(it, it.toLong() * it) }
        val reply = Reply(n, items.sumOf { it.sq }, items)
        return ResponseEntity.ok().contentType(MediaType.APPLICATION_JSON).body(json.writeValueAsBytes(reply))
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
    fun notFound(): ResponseEntity<String> =
        ResponseEntity.status(HttpStatus.NOT_FOUND).contentType(MediaType.TEXT_PLAIN).body("Not Found")
}
