/*
 * Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
 *
 * Approach: blocking sockets on virtual threads (JDK 21+): the accept loop starts, per connection,
 * a reader thread that parses lines and a writer thread that drains the client's outgoing queue
 * (an unbounded LinkedBlockingQueue), so a slow reader never blocks its room; its queue grows
 * instead and nothing is dropped. A room is a member set guarded by its own lock: a broadcast
 * enqueues the line to every member while holding the room's lock, and JOIN adds the member and
 * enqueues its OK under the same lock, so every receiver sees one room's messages in one order, a
 * sender's messages in the order it sent them, and exactly the messages processed after its OK.
 * The writer sends whatever is queued and flushes once per batch.
 *
 * Kotlin notes: kotlinx.coroutines would be the usual Kotlin choice for this, but it is a separate
 * library; the JDK's virtual threads give the same cheap thread-per-connection style. Lines are
 * split by hand on '\n' (one trailing '\r' stripped) and decoded as UTF-8. QUIT and a lost
 * connection enqueue an end marker: the writer sends what is queued (BYE), then closes the socket,
 * so the reader never closes a socket the writer still needs. Writes to a client that has gone
 * away throw IOException in its writer only. SHUTDOWN sends BYE, waits for that writer, closes
 * every connection and exits with status 0.
 */
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.LinkedBlockingQueue
import kotlin.system.exitProcess

/** One outgoing queue entry: a line, or the end marker. */
sealed interface Outgoing
data class Text(val line: String) : Outgoing
data object End : Outgoing

/** One connection: its socket, room membership and outgoing queue with its writer thread. */
class Client(val socket: Socket) {
    private val outgoing = LinkedBlockingQueue<Outgoing>()
    val writer: Thread = Thread.ofVirtual().start(::writeLoop)
    var room: String? = null
    var name = ""

    /** Queues one line; never blocks. */
    fun send(line: String) = outgoing.add(Text(line))

    /** Sends what is queued, then closes the connection. */
    fun closeAfterQueued() = outgoing.add(End)

    private fun writeLoop() {
        try {
            socket.getOutputStream().buffered(16384).use { out ->
                val batch = ArrayList<Outgoing>()
                while (true) {
                    batch.add(outgoing.take())
                    outgoing.drainTo(batch)
                    for (item in batch) {
                        when (item) {
                            is End -> return                   // closes the stream, which flushes it
                            is Text -> {
                                out.write(item.line.toByteArray(Charsets.UTF_8))
                                out.write('\n'.code)
                            }
                        }
                    }
                    out.flush()
                    batch.clear()
                }
            }
        } catch (e: IOException) {
            // the client has gone away: ignore
        } catch (e: InterruptedException) {
        } finally {
            close()
        }
    }

    fun close() = try { socket.close() } catch (e: IOException) { }
}

val rooms = ConcurrentHashMap<String, MutableSet<Client>>()
val clients: MutableSet<Client> = ConcurrentHashMap.newKeySet()
lateinit var listener: ServerSocket

fun main(args: Array<String>) {
    listener = ServerSocket(args[0].toInt(), 512, InetAddress.getLoopbackAddress())
    try {
        while (true) {
            val socket = listener.accept()
            socket.tcpNoDelay = true
            val client = Client(socket)
            clients.add(client)
            Thread.ofVirtual().start { serve(client) }
        }
    } catch (e: IOException) {
        // the listener was closed by SHUTDOWN
    }
}

fun serve(me: Client) {
    try {
        // Not closed here: closing a socket's input stream closes the socket, and the writer may
        // still be sending (BYE). The writer closes the socket after the end marker.
        val input = me.socket.getInputStream()
        val line = ByteArrayOutputStream(256)
        val buf = ByteArray(8192)
        while (true) {
            val n = input.read(buf)
            if (n <= 0) break
            for (i in 0 until n) {
                if (buf[i] != '\n'.code.toByte()) {
                    line.write(buf[i].toInt())
                    continue
                }
                val bytes = line.toByteArray()
                line.reset()
                val len = if (bytes.isNotEmpty() && bytes.last() == '\r'.code.toByte()) bytes.size - 1 else bytes.size
                if (!command(me, String(bytes, 0, len, Charsets.UTF_8))) return
            }
        }
    } catch (e: IOException) {
        // connection reset
    } finally {
        leave(me)
        clients.remove(me)
        me.closeAfterQueued()
    }
}

/** Handles one line; returns false when the connection is to be closed. */
fun command(me: Client, line: String): Boolean {
    val room = me.room
    when {
        line.startsWith("MSG ") && room != null -> {
            val text = "$room ${me.name}: ${line.substring(4)}"
            val members = rooms.getValue(room)
            synchronized(members) { members.forEach { it.send(text) } }
        }
        line.startsWith("JOIN ") && room == null -> {
            val parts = line.split(' ')
            if (parts.size != 3 || !isName(parts[1]) || !isName(parts[2])) {
                me.send("ERR")
                return true
            }
            me.name = parts[2]
            val members = rooms.computeIfAbsent(parts[1]) { LinkedHashSet() }
            synchronized(members) {
                me.room = parts[1]
                members.add(me)
                me.send("OK")
            }
        }
        line == "QUIT" -> {
            leave(me)
            me.send("BYE")
            return false
        }
        line == "SHUTDOWN" -> shutdown(me)
        else -> me.send("ERR")
    }
    return true
}

fun leave(me: Client) {
    val room = me.room ?: return
    val members = rooms.getValue(room)
    synchronized(members) { members.remove(me) }
    me.room = null
}

/** BYE to this client (and wait until it is sent), then close everything and exit. */
fun shutdown(me: Client): Nothing {
    me.send("BYE")
    me.closeAfterQueued()
    me.writer.join()
    try { listener.close() } catch (e: IOException) { }
    clients.toList().forEach { it.close() }
    exitProcess(0)
}

/** 1-32 characters of A-Z a-z 0-9 _ - */
fun isName(s: String) = s.length in 1..32 && s.all { it in 'A'..'Z' || it in 'a'..'z' || it in '0'..'9' || it == '_' || it == '-' }
