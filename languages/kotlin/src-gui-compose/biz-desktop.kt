/*
 * Task: biz-desktop - a customer records desktop client: load the customers from the records
 * server, show them in a list and an edit form, validate and save two edits (customer A over the
 * HTTP client API, customer B over a hand-written HTTP/1.1 exchange on a raw TCP socket), then
 * read the widgets back and print them. Third-party variant gui-compose: Compose Multiplatform 1.13
 * for desktop.
 *
 * Approach: a Compose Desktop window "Customers" (content 800x600 dp, the window wraps it): a
 * LazyColumn over a snapshot-state list of "<id> <name>" rows on the left, with a selectable,
 * highlighted row for the selection; on the right an edit form with a Text for the id, Material
 * TextFields for name, email, phone and credit limit (single line) and notes (multi-line), a
 * Checkbox for active and a Save button. The text fields are the TextFieldState kind: the field's
 * text lives in its TextFieldState, which the scripted flow writes (setTextAndPlaceCursorAtEnd)
 * and reads back (text). Compose's Checkbox is stateless: it shows a Boolean state, and that state
 * is what is set and read back. The id label and the list's item count are read from what the
 * widgets laid out (the label's text layout, LazyListLayoutInfo.totalItemsCount) after a frame;
 * A's and B's row texts from the state list the LazyColumn shows (a lazy list keeps no row objects
 * for rows out of view).
 * The scripted flow runs in a LaunchedEffect on Compose's UI dispatcher (the AWT event thread);
 * the network calls run on Dispatchers.IO. First paint as in ui-window: the second withFrameNanos
 * callback. The Save button saves the selected customer with HttpClient.
 *
 * HTTP and JSON are the stdlib row's (this variant changes only the GUI): java.net.http.HttpClient
 * pinned to HTTP/1.1 for the load and customer A, java.net.Socket with a hand-written request for
 * customer B, a small RFC 8259 parser and a canonical serializer. System.out uses the platform
 * encoding on Windows, so the report is written as UTF-8 bytes.
 */
@file:JvmName("Main")

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material.Button
import androidx.compose.material.Checkbox
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Text
import androidx.compose.material.TextField
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.application
import androidx.compose.ui.window.rememberWindowState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.PrintStream
import java.net.Socket
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import kotlin.system.exitProcess

/** The process's stdout, kept for the report. System.out itself is pointed at stderr: skiko
 *  (Compose's Skia binding) logs with println, for example "Fallback to next API" when it finds
 *  no usable OpenGL (WSLg) and falls back to software rendering, and that must stay out of the
 *  report. */
val stdout: PrintStream = System.out.also { System.setOut(System.err) }

data class Customer(val id: Int, val name: String, val email: String, val phone: String,
                    val creditLimit: Int, val active: Boolean, val notes: String) {
    constructor(m: Map<*, *>) : this((m["id"] as Long).toInt(), m["name"] as String, m["email"] as String,
        m["phone"] as String, (m["credit_limit"] as Long).toInt(), m["active"] as Boolean, m["notes"] as String)
}

/** The id label and the six form values as read from the widgets (credit limit as text). */
data class FormValues(val id: Int, val name: String, val email: String, val phone: String,
                      val creditLimit: String, val active: Boolean, val notes: String) {
    /** The PUT body: the seven fields in the contract's order, no whitespace. */
    fun toJson() = "{\"id\":$id,\"name\":${quote(name)},\"email\":${quote(email)},\"phone\":${quote(phone)}," +
        "\"credit_limit\":${creditLimit.toInt()},\"active\":$active,\"notes\":${quote(notes)}}"
}

/** The window's state: the list rows and selection, and the form's widget states. Used on the UI thread. */
class CustomersWindow(customers: List<Customer>) {
    val rows = mutableStateListOf<String>().apply { addAll(customers.map { "${it.id} ${it.name}" }) }
    val listState = LazyListState()
    var selected by mutableIntStateOf(-1)
    var idText by mutableStateOf("")
    var idShown = ""                                         // the id label's laid-out text
    val name = TextFieldState()
    val email = TextFieldState()
    val phone = TextFieldState()
    val credit = TextFieldState()
    var active by mutableStateOf(false)
    val notes = TextFieldState()

    suspend fun select(id: Int) {
        selected = id - 1
        listState.scrollToItem(id - 1)
        idText = id.toString()
    }

    fun fill(c: Customer) {
        name.setTextAndPlaceCursorAtEnd(c.name)
        email.setTextAndPlaceCursorAtEnd(c.email)
        phone.setTextAndPlaceCursorAtEnd(c.phone)
        credit.setTextAndPlaceCursorAtEnd(c.creditLimit.toString())
        active = c.active
        notes.setTextAndPlaceCursorAtEnd(c.notes)
    }

    /** Sets the widgets named in an edit object (text fields as strings, "active" as a boolean). */
    fun setFields(edit: Map<*, *>) {
        for ((field, value) in edit) {
            when (field) {
                "name" -> name.setTextAndPlaceCursorAtEnd(value as String)
                "email" -> email.setTextAndPlaceCursorAtEnd(value as String)
                "phone" -> phone.setTextAndPlaceCursorAtEnd(value as String)
                "credit_limit" -> credit.setTextAndPlaceCursorAtEnd(value as String)
                "active" -> active = value as Boolean
                "notes" -> notes.setTextAndPlaceCursorAtEnd(value as String)
                else -> throw IllegalArgumentException("unknown field $field")
            }
        }
    }

    /** Reads the form after a frame, so the id label has laid out its current text. */
    suspend fun readForm(): FormValues {
        nextFrames()
        return FormValues(idShown.toInt(), name.text.toString(), email.text.toString(), phone.text.toString(),
                          credit.text.toString(), active, notes.text.toString())
    }

    @Composable
    fun Content(onSave: () -> Unit) {
        Row(Modifier.size(800.dp, 600.dp)) {
            LazyColumn(Modifier.width(300.dp).fillMaxHeight(), listState) {
                itemsIndexed(rows) { i, text ->
                    val isSelected = i == selected
                    Text(text,
                        Modifier.fillMaxWidth()
                            .selectable(isSelected, onClick = { selected = i })
                            .background(if (isSelected) MaterialTheme.colors.primary.copy(alpha = 0.25f)
                                        else MaterialTheme.colors.surface)
                            .padding(horizontal = 8.dp, vertical = 2.dp),
                        maxLines = 1)
                }
            }
            Column(Modifier.padding(12.dp).fillMaxWidth(), Arrangement.spacedBy(6.dp)) {
                Row {
                    Text("Id: ")
                    Text(idText, onTextLayout = { idShown = it.layoutInput.text.text })
                }
                field("Name", name)
                field("Email", email)
                field("Phone", phone)
                field("Credit limit", credit)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(active, onCheckedChange = { active = it })
                    Text("Active")
                }
                TextField(notes, Modifier.fillMaxWidth().height(120.dp), label = { Text("Notes") },
                          lineLimits = TextFieldLineLimits.MultiLine())
                Button(onClick = onSave) { Text("Save") }
            }
        }
    }

    @Composable
    private fun field(label: String, state: TextFieldState) =
        TextField(state, Modifier.fillMaxWidth(), label = { Text(label) }, lineLimits = TextFieldLineLimits.SingleLine)
}

var port = 0
val http: HttpClient = HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).build()

fun url(path: String): URI = URI.create("http://127.0.0.1:$port$path")

/** Waits until the next frame has been drawn (two frame callbacks, as for the first paint). */
suspend fun nextFrames() {
    withFrameNanos { }
    withFrameNanos { }
}

fun main(args: Array<String>) {
    port = args[0].toInt()
    val edits = JsonParser.parse(File(args[1]).readText()) as Map<*, *>

    // 1. Load the customers with the HTTP client API.
    val body = http.send(HttpRequest.newBuilder(url("/customers")).GET().build(), HttpResponse.BodyHandlers.ofString()).body()
    val customers = ((JsonParser.parse(body) as Map<*, *>)["customers"] as List<*>).map { Customer(it as Map<*, *>) }

    application(exitProcessOnExit = false) {
        // 2. The window, shown and painted.
        val win = CustomersWindow(customers)
        Window(onCloseRequest = ::exitApplication, title = "Customers",
               state = rememberWindowState(size = DpSize.Unspecified)) {
            val scope = rememberCoroutineScope()
            MaterialTheme {
                win.Content(onSave = {
                    scope.launch {
                        val v = win.readForm()
                        if (win.selected >= 0 && validate(v).isEmpty()) withContext(Dispatchers.IO) { saveWithHttpClient(v) }
                    }
                })
            }
            LaunchedEffect(Unit) {
                nextFrames()                         // the first frame has been drawn

                // 3. Customer A over the HTTP client API.
                val a = edits["a"] as Map<*, *>
                val aId = (a["id"] as Long).toInt()
                win.select(aId)
                win.fill(customers[aId - 1])
                win.setFields(a["invalid"] as Map<*, *>)
                val aErrors = validate(win.readForm())
                win.setFields(a["valid"] as Map<*, *>)
                val aValues = win.readForm()
                check(validate(aValues).isEmpty()) { "A's valid edit does not validate" }
                val aStatus = withContext(Dispatchers.IO) { saveWithHttpClient(aValues) }
                win.rows[aId - 1] = "$aId ${aValues.name}"

                // 4. Customer B over a raw TCP socket.
                val b = edits["b"] as Map<*, *>
                val bId = (b["id"] as Long).toInt()
                win.select(bId)
                val (_, loaded) = withContext(Dispatchers.IO) { rawRequest("GET", "/customers/$bId", null) }
                win.fill(Customer(JsonParser.parse(loaded.toString(Charsets.UTF_8)) as Map<*, *>))
                win.setFields(b["valid"] as Map<*, *>)
                val bValues = win.readForm()
                check(validate(bValues).isEmpty()) { "B's valid edit does not validate" }
                val bJson = bValues.toJson().toByteArray(Charsets.UTF_8)
                val (bStatus, _) = withContext(Dispatchers.IO) { rawRequest("PUT", "/customers/$bId", bJson) }
                win.rows[bId - 1] = "$bId ${bValues.name}"

                // 5. Read back from the widgets.
                val f = win.readForm()
                val report = buildString {
                    append("window=${esc(window.title)}\ncustomers=${win.listState.layoutInfo.totalItemsCount}\n")
                    append("a.id=$aId\na.errors=${aErrors.joinToString(",")}\na.status=$aStatus\n")
                    append("b.id=$bId\nb.status=$bStatus\n")
                    append("list.a=${esc(win.rows[aId - 1])}\nlist.b=${esc(win.rows[bId - 1])}\n")
                    append("form.id=${esc(win.idShown)}\nform.name=${esc(f.name)}\nform.email=${esc(f.email)}\n")
                    append("form.phone=${esc(f.phone)}\nform.credit_limit=${esc(f.creditLimit)}\n")
                    append("form.active=${f.active}\nform.notes=${esc(f.notes)}\n")
                }
                stdout.writeBytes(report.toByteArray(Charsets.UTF_8))
                stdout.flush()

                // 6. Close and exit.
                holdForScreenshot()
                exitApplication()
            }
        }
    }
    exitProcess(0)
}

/** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
 *  open for that many ms. delay() suspends on Compose's UI dispatcher, so the event loop keeps
 *  running and repainting. */
suspend fun holdForScreenshot() {
    val ms = System.getenv("BENCH_HOLD_MS")?.trim()?.toLongOrNull() ?: return
    delay(ms)
}

/** The shared validation rules; returns the failing fields in order. */
fun validate(v: FormValues): List<String> = buildList {
    if (v.name.codePointCount(0, v.name.length) !in 1..100) add("name")
    val at = v.email.indexOf('@')
    val domain = if (at < 0) "" else v.email.substring(at + 1)
    if (!(at > 0 && v.email.lastIndexOf('@') == at && domain.length >= 3 && '.' in domain.substring(1, domain.length - 1)))
        add("email")
    val limit = v.creditLimit
    if (limit.length !in 1..7 || !limit.all { it in '0'..'9' } || limit.toInt() > 1_000_000) add("credit_limit")
}

fun saveWithHttpClient(v: FormValues): Int {
    val put = HttpRequest.newBuilder(url("/customers/${v.id}"))
        .header("Content-Type", "application/json")
        .PUT(HttpRequest.BodyPublishers.ofByteArray(v.toJson().toByteArray(Charsets.UTF_8)))   // Content-Length
        .build()
    return http.send(put, HttpResponse.BodyHandlers.discarding()).statusCode()
}

/** One hand-written HTTP/1.1 exchange on a new TCP connection; returns the status and the body. */
fun rawRequest(method: String, path: String, body: ByteArray?): Pair<Int, ByteArray> {
    Socket("127.0.0.1", port).use { socket ->
        val head = buildString {
            append("$method $path HTTP/1.1\r\nHost: 127.0.0.1:$port\r\n")
            if (body != null) append("Content-Type: application/json\r\nContent-Length: ${body.size}\r\n")
            append("Connection: close\r\n\r\n")
        }
        val out = socket.getOutputStream()
        out.write(head.toByteArray(Charsets.US_ASCII))
        if (body != null) out.write(body)
        out.flush()

        // Read until the server closes the connection, then split head and body.
        val response = socket.getInputStream().readAllBytes()
        var end = 0
        while (!(response[end] == '\r'.code.toByte() && response[end + 1] == '\n'.code.toByte() &&
                 response[end + 2] == '\r'.code.toByte() && response[end + 3] == '\n'.code.toByte())) end++
        val lines = String(response, 0, end, Charsets.US_ASCII).split("\r\n")
        val status = lines[0].split(' ')[1].toInt()
        val length = lines.drop(1).firstOrNull { it.substringBefore(':').trim().equals("Content-Length", ignoreCase = true) }
            ?.substringAfter(':')?.trim()?.toInt() ?: (response.size - end - 4)
        return status to response.copyOfRange(end + 4, end + 4 + length)
    }
}

/** A JSON string: escapes for '"', '\' and control characters, everything else raw. */
fun quote(s: String) = buildString(s.length + 2) {
    append('"')
    for (c in s) {
        when (c) {
            '"' -> append("\\\"")
            '\\' -> append("\\\\")
            '\n' -> append("\\n")
            '\r' -> append("\\r")
            '\t' -> append("\\t")
            '\b' -> append("\\b")
            '\u000C' -> append("\\f")
            else -> if (c < ' ') append("\\u%04x".format(c.code)) else append(c)
        }
    }
    append('"')
}

/** Output escaping: \ -> \\, newline -> \n, tab -> \t. */
fun esc(s: String) = s.replace("\\", "\\\\").replace("\n", "\\n").replace("\t", "\\t")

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
