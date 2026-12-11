/*
 * Task: http - minimal HTTP server using the JDK's built-in com.sun.net.httpserver.HttpServer.
 *
 * Approach: one context on "/" routes by path with a `when` expression. Handlers run on virtual
 * threads (Executors.newVirtualThreadPerTaskExecutor). /shutdown sends "bye", then releases a
 * latch; the main thread stops the server (waiting for in-flight exchanges) and exits with 0.
 *
 * Kotlin notes: Kotlin/JVM's standard library is kotlin-stdlib plus the JDK, and the JDK's
 * jdk.httpserver module (an exported, supported API) is its HTTP server. Virtual threads need a
 * Java 21+ runtime.
 */
import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import java.net.InetSocketAddress
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import kotlin.system.exitProcess

private val stopRequested = CountDownLatch(1)

fun jsonBody(n: Int): String {
    val sum = (0L until n).sumOf { it * it }
    return (0L until n).joinToString(",", prefix = """{"n":$n,"sum":$sum,"items":[""", postfix = "]}") {
        """{"id":$it,"sq":${it * it}}"""
    }
}

/** The integer value of the "n" query parameter, or 0 if it is missing. */
fun queryN(query: String?): Int =
    query?.split('&')?.firstOrNull { it.startsWith("n=") }?.substring(2)?.toInt() ?: 0

fun HttpExchange.reply(status: Int, contentType: String, body: String) {
    val bytes = body.toByteArray()
    responseHeaders.set("Content-Type", contentType)
    sendResponseHeaders(status, bytes.size.toLong())     // also sets Content-Length
    responseBody.use { it.write(bytes) }
}

fun handle(ex: HttpExchange) {
    val uri = ex.requestURI
    when (uri.path) {
        "/" -> ex.reply(200, "text/plain", "Hello, World!")
        "/json" -> ex.reply(200, "application/json", jsonBody(queryN(uri.rawQuery)))
        "/shutdown" -> {
            ex.reply(200, "text/plain", "bye")
            stopRequested.countDown()
        }
        else -> ex.reply(404, "text/plain", "Not Found")
    }
}

fun main(args: Array<String>) {
    val server = HttpServer.create(InetSocketAddress("127.0.0.1", args[0].toInt()), 0)
    server.createContext("/", ::handle)
    server.executor = Executors.newVirtualThreadPerTaskExecutor()
    server.start()

    stopRequested.await()
    server.stop(1)          // returns as soon as in-flight exchanges are done (max 1 s)
    exitProcess(0)
}
