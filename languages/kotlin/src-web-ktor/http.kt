/*
 * Task: http - minimal HTTP server.
 * First-party package variant web-ktor: Ktor 3.6 (JetBrains, the developer of Kotlin) on its own
 * CIO engine (coroutine-based, pure Kotlin) instead of the JDK's com.sun.net.httpserver.
 *
 * Approach: embeddedServer(CIO) with a routing block: get("/"), get("/json"), get("/shutdown").
 * /json builds a JsonObject with kotlinx.serialization's builders (insertion order = the spec's
 * field order) and its toString() is compact JSON, the task's exact bytes; respondText sets
 * Content-Length. Anything else, including a known path with another method, falls through to a
 * tailcard route that answers the plain-text 404 (Ktor's own 404 has an empty body). Ktor drops
 * empty path segments when it routes, so an intercept rejects a raw path that starts with "//".
 * /shutdown answers "bye" and starts a thread that stops the server (100 ms grace, so the
 * in-flight response finishes); main then returns and the JVM exits with 0.
 */
@file:JvmName("Main")  // fixed entry class name, so the run line can put lib/* on the classpath

package bench

import io.ktor.http.ContentType
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.ApplicationCallPipeline
import io.ktor.server.application.call
import io.ktor.server.cio.CIO
import io.ktor.server.engine.EmbeddedServer
import io.ktor.server.engine.embeddedServer
import io.ktor.server.request.uri
import io.ktor.server.response.respondText
import io.ktor.server.routing.get
import io.ktor.server.routing.route
import io.ktor.server.routing.routing
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

lateinit var server: EmbeddedServer<*, *>

fun main(args: Array<String>) {
    server = embeddedServer(CIO, port = args[0].toInt(), host = "127.0.0.1") {
        intercept(ApplicationCallPipeline.Plugins) {
            if (call.request.uri.startsWith("//")) {     // "//" is not "/" in the contract
                call.respondText("Not Found", ContentType.Text.Plain, HttpStatusCode.NotFound)
                finish()
            }
        }
        routing {
            get("/") { call.respondText("Hello, World!", ContentType.Text.Plain) }
            get("/json") {
                val n = call.request.queryParameters["n"]?.toInt() ?: 0
                val body = buildJsonObject {
                    put("n", n)
                    put("sum", (0 until n).sumOf { it.toLong() * it })
                    putJsonArray("items") {
                        for (i in 0 until n) addJsonObject { put("id", i); put("sq", i.toLong() * i) }
                    }
                }
                call.respondText(body.toString(), ContentType.Application.Json)
            }
            get("/shutdown") {
                call.respondText("bye", ContentType.Text.Plain)
                Thread.ofPlatform().start { server.stop(100, 2000) }
            }
            route("{...}") {
                handle { call.respondText("Not Found", ContentType.Text.Plain, HttpStatusCode.NotFound) }
            }
        }
    }
    server.start(wait = true)
}
