/*
 * Task: biz-desktop - a customer records desktop client: load the customers from the records
 * server, show them in a list and an edit form, validate and save two edits (customer A over the
 * HTTP client API, customer B over a hand-written HTTP/1.1 exchange on a raw TCP socket), then
 * read the widgets back and print them.
 *
 * Approach: AWT (java.awt, the JDK's original toolkit; GUI tier 1), heavyweight components with
 * native peers (on Windows a native LISTBOX, EDIT controls and a BUTTON): a Frame "Customers" with
 * a java.awt.List (filled before the peer exists, so the peer gets all items at once, as in
 * ui-list) and an edit form (Label for the id, TextFields, a Checkbox, a multi-line TextArea for
 * the notes, a Save Button) laid out with GridBagLayout, all in one CustomersWindow class; the
 * frame is sized from its insets so the inner area is 800x600. The scripted flow runs on the main
 * thread and touches the widgets only on the event dispatch thread (EDT) through an onEdt { }
 * helper around EventQueue.invokeAndWait; the network calls stay off the EDT. Every value is set
 * into its widget and read back from it before it is validated and saved. First paint as in
 * ui-window: the Frame's paint(Graphics) counts down a latch the first time the OS asks it to
 * paint, then Toolkit.sync on the EDT. List items are replaced with replaceItem. The Save button
 * saves the selected customer with HttpClient (the scripted flow calls the save functions
 * directly).
 *
 * Kotlin notes: the JDK's java.net.http.HttpClient for customer A, pinned to HTTP/1.1 (its default
 * HTTP/2 would add an h2c Upgrade header on plain http); java.net.Socket with a request written by
 * hand for customer B. kotlinx.serialization is a separate library, so a small RFC 8259 parser and
 * a canonical serializer are part of the program. AWT's TextArea peer converts line ends to and
 * from the native control's ("\r\n" in a Win32 EDIT control), so Kotlin code sees "\n"; a "\r\n"
 * read back is still folded to "\n" to be safe.
 * System.out uses the platform encoding on Windows, so the report is written as UTF-8 bytes.
 */
import java.awt.BorderLayout
import java.awt.Button
import java.awt.Checkbox
import java.awt.Component
import java.awt.Dimension
import java.awt.EventQueue
import java.awt.Frame
import java.awt.Graphics
import java.awt.GridBagConstraints
import java.awt.GridBagLayout
import java.awt.Insets
import java.awt.Label
import java.awt.Panel
import java.awt.TextArea
import java.awt.TextField
import java.awt.Toolkit
import java.io.File
import java.net.Socket
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.util.concurrent.CountDownLatch
import kotlin.system.exitProcess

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

/** The window: a customer list and an edit form. Used on the EDT only. */
class CustomersWindow(rows: List<String>) {
    val painted = CountDownLatch(1)
    val frame = object : Frame("Customers") {
        override fun paint(g: Graphics) {
            super.paint(g)
            painted.countDown()                                  // first (and any later) paint from the OS
        }
    }
    val list = java.awt.List(30, false)
    val idLabel = Label()
    private val nameBox = TextField(30)
    private val emailBox = TextField(30)
    private val phoneBox = TextField(30)
    private val creditBox = TextField(30)
    private val activeBox = Checkbox("Active")
    private val notesBox = TextArea("", 10, 30, TextArea.SCROLLBARS_VERTICAL_ONLY)
    val saveButton = Button("Save")

    init {
        for (row in rows) list.add(row)                          // before the peer exists: one bulk hand-over
        list.preferredSize = Dimension(300, 600)
        val form = Panel(GridBagLayout())
        val fields = listOf<Pair<String, Component>>("Id" to idLabel, "Name" to nameBox, "Email" to emailBox,
            "Phone" to phoneBox, "Credit limit" to creditBox, "" to activeBox, "Notes" to notesBox, "" to saveButton)
        for ((i, row) in fields.withIndex()) {
            val c = GridBagConstraints().apply {
                gridy = i
                insets = Insets(4, 8, 4, 8)
                anchor = GridBagConstraints.NORTHWEST
            }
            form.add(Label(row.first), c)
            c.gridx = 1
            c.weightx = 1.0
            c.fill = if (i == fields.lastIndex) GridBagConstraints.NONE else GridBagConstraints.HORIZONTAL
            if (i == fields.lastIndex) c.weighty = 1.0
            form.add(row.second, c)
        }
        frame.add(list, BorderLayout.WEST)
        frame.add(form, BorderLayout.CENTER)
        frame.addNotify()                                        // create the native peers to learn the insets
        val ins = frame.insets
        frame.setSize(800 + ins.left + ins.right, 600 + ins.top + ins.bottom)   // inner size 800x600
        frame.setLocationRelativeTo(null)
    }

    /** Flushes the window's drawing to the screen (AWT peers paint themselves natively). */
    fun paintNow() {
        frame.validate()
        Toolkit.getDefaultToolkit().sync()
    }

    fun select(id: Int) {
        list.select(id - 1)
        list.makeVisible(id - 1)
        idLabel.text = id.toString()
    }

    fun fill(c: Customer) {
        nameBox.text = c.name
        emailBox.text = c.email
        phoneBox.text = c.phone
        creditBox.text = c.creditLimit.toString()
        activeBox.state = c.active
        notesBox.text = c.notes
    }

    /** Sets the widgets named in an edit object (text fields as strings, "active" as a boolean). */
    fun setFields(edit: Map<*, *>) {
        for ((field, value) in edit) {
            when (field) {
                "name" -> nameBox.text = value as String
                "email" -> emailBox.text = value as String
                "phone" -> phoneBox.text = value as String
                "credit_limit" -> creditBox.text = value as String
                "active" -> activeBox.state = value as Boolean
                "notes" -> notesBox.text = value as String
                else -> throw IllegalArgumentException("unknown field $field")
            }
        }
    }

    fun readForm() = FormValues(idLabel.text.toInt(), nameBox.text, emailBox.text, phoneBox.text,
                                creditBox.text, activeBox.state, notesBox.text.replace("\r\n", "\n"))
}

var port = 0
val http: HttpClient = HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).build()

/** Runs a step on the EDT and returns its result to the calling (main) thread. */
fun <T> onEdt(step: () -> T): T {
    var result: Result<T>? = null
    EventQueue.invokeAndWait { result = runCatching(step) }
    return result!!.getOrThrow()
}

fun url(path: String): URI = URI.create("http://127.0.0.1:$port$path")

fun main(args: Array<String>) {
    port = args[0].toInt()
    val edits = JsonParser.parse(File(args[1]).readText()) as Map<*, *>

    // 1. Load the customers with the HTTP client API.
    val body = http.send(HttpRequest.newBuilder(url("/customers")).GET().build(), HttpResponse.BodyHandlers.ofString()).body()
    val customers = ((JsonParser.parse(body) as Map<*, *>)["customers"] as List<*>).map { Customer(it as Map<*, *>) }

    // 2. The window, shown and painted.
    val win = onEdt {
        CustomersWindow(customers.map { "${it.id} ${it.name}" }).apply {
            saveButton.addActionListener {
                val v = readForm()
                if (list.selectedIndex >= 0 && validate(v).isEmpty()) Thread.ofVirtual().start { saveWithHttpClient(v) }
            }
            frame.isVisible = true
        }
    }
    win.painted.await()
    onEdt { win.paintNow() }

    // 3. Customer A over the HTTP client API.
    val a = edits["a"] as Map<*, *>
    val aId = (a["id"] as Long).toInt()
    val aErrors = onEdt {
        win.select(aId)
        win.fill(customers[aId - 1])
        win.setFields(a["invalid"] as Map<*, *>)
        validate(win.readForm())
    }
    val aValues = onEdt {
        win.setFields(a["valid"] as Map<*, *>)
        win.readForm()
    }
    check(validate(aValues).isEmpty()) { "A's valid edit does not validate" }
    val aStatus = saveWithHttpClient(aValues)
    onEdt { win.list.replaceItem("$aId ${aValues.name}", aId - 1) }

    // 4. Customer B over a raw TCP socket.
    val b = edits["b"] as Map<*, *>
    val bId = (b["id"] as Long).toInt()
    onEdt { win.select(bId) }
    val (_, loaded) = rawRequest("GET", "/customers/$bId", null)
    val bRecord = Customer(JsonParser.parse(loaded.toString(Charsets.UTF_8)) as Map<*, *>)
    val bValues = onEdt {
        win.fill(bRecord)
        win.setFields(b["valid"] as Map<*, *>)
        win.readForm()
    }
    check(validate(bValues).isEmpty()) { "B's valid edit does not validate" }
    val (bStatus, _) = rawRequest("PUT", "/customers/$bId", bValues.toJson().toByteArray(Charsets.UTF_8))
    onEdt { win.list.replaceItem("$bId ${bValues.name}", bId - 1) }

    // 5. Read back from the widgets.
    val report = onEdt {
        win.paintNow()
        val f = win.readForm()
        val items = win.list
        buildString {
            append("window=${esc(win.frame.title)}\ncustomers=${items.itemCount}\n")
            append("a.id=$aId\na.errors=${aErrors.joinToString(",")}\na.status=$aStatus\n")
            append("b.id=$bId\nb.status=$bStatus\n")
            append("list.a=${esc(items.getItem(aId - 1))}\nlist.b=${esc(items.getItem(bId - 1))}\n")
            append("form.id=${esc(win.idLabel.text)}\nform.name=${esc(f.name)}\nform.email=${esc(f.email)}\n")
            append("form.phone=${esc(f.phone)}\nform.credit_limit=${esc(f.creditLimit)}\n")
            append("form.active=${f.active}\nform.notes=${esc(f.notes)}\n")
        }
    }
    System.out.writeBytes(report.toByteArray(Charsets.UTF_8))
    System.out.flush()

    // 6. Close and exit.
    holdForScreenshot()
    onEdt { win.frame.dispose() }
    exitProcess(0)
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

/** Screenshot hold, only for the harness's screenshots: with BENCH_HOLD_MS set, keep the window
 *  open for that many ms, then return. AWT has no timer class of its own; its event loop runs on its
 *  own thread (the EDT), so waiting here on the main thread keeps the window live. */
fun holdForScreenshot() {
    val ms = System.getenv("BENCH_HOLD_MS")?.trim()?.toLongOrNull() ?: return
    Thread.sleep(ms)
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
