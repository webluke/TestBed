/*
 * Task: biz-desktop - a customer records desktop client: load the customers from the records
 * server, show them in a list and an edit form, validate and save two edits (customer A over the
 * HTTP client API, customer B over a hand-written HTTP/1.1 exchange on a raw TCP socket), then
 * read the widgets back and print them.
 * Third-party variant net-okhttp: OkHttp 5 is the HTTP client for the load and customer A, instead
 * of java.net.http.HttpClient. Customer B stays a hand-written exchange on a raw socket; the Swing
 * window, the JSON code and the flow are the stdlib row's.
 *
 * Approach: Swing (GUI tier 1, part of the JDK that Kotlin/JVM runs on): a JFrame "Customers"
 * with a JList over a DefaultListModel and an edit form (JLabel for the id, JTextFields, a
 * JCheckBox, a multi-line JTextArea for the notes, a Save button) laid out with GridBagLayout,
 * all in one CustomersWindow class. The scripted flow runs on the main thread and touches the
 * widgets only on the event dispatch thread (EDT) through an onEdt { } helper around
 * SwingUtilities.invokeAndWait; the network calls stay off the EDT. Every value is set into its
 * widget and read back from it before it is validated and saved. First paint as in ui-window:
 * paintImmediately + Toolkit.sync on the EDT. The Save button saves the selected customer with
 * OkHttp (the scripted flow calls the save functions directly).
 *
 * Kotlin notes: one shared OkHttpClient (HTTP/1.1 on plain http, its own connection pool) with
 * synchronous Call.execute for the load and customer A (OkHttp's Kotlin API: toRequestBody,
 * toMediaType, use { }); java.net.Socket with a request written by
 * hand for customer B. kotlinx.serialization is a separate library, so a small RFC 8259 parser and
 * a canonical serializer are part of the program. JTextArea keeps "\n" line ends as they are.
 * System.out uses the platform encoding on Windows, so the report is written as UTF-8 bytes.
 */
@file:JvmName("Main")  // fixed entry class name, so the run line can put lib/* on the classpath

import java.awt.BorderLayout
import java.awt.Dimension
import java.awt.GridBagConstraints
import java.awt.GridBagLayout
import java.awt.Insets
import java.awt.Toolkit
import java.io.File
import java.net.Socket
import java.util.concurrent.CountDownLatch
import javax.swing.DefaultListModel
import javax.swing.JButton
import javax.swing.JCheckBox
import javax.swing.JComponent
import javax.swing.JFrame
import javax.swing.JLabel
import javax.swing.JList
import javax.swing.JPanel
import javax.swing.JScrollPane
import javax.swing.JTextArea
import javax.swing.JTextField
import javax.swing.ListSelectionModel
import javax.swing.SwingUtilities
import javax.swing.Timer
import kotlin.system.exitProcess
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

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
class CustomersWindow {
    val frame = JFrame("Customers")
    val model = DefaultListModel<String>()
    val list = JList(model)
    val idLabel = JLabel()
    private val nameBox = JTextField(30)
    private val emailBox = JTextField(30)
    private val phoneBox = JTextField(30)
    private val creditBox = JTextField(30)
    private val activeBox = JCheckBox("Active")
    private val notesBox = JTextArea(10, 30)
    val saveButton = JButton("Save")

    init {
        frame.defaultCloseOperation = JFrame.DISPOSE_ON_CLOSE
        list.selectionMode = ListSelectionModel.SINGLE_SELECTION
        list.prototypeCellValue = "0000 A rather long customer name, for the width"   // fixed row size
        val form = JPanel(GridBagLayout())
        val rows = listOf<Pair<String, JComponent>>("Id" to idLabel, "Name" to nameBox, "Email" to emailBox,
            "Phone" to phoneBox, "Credit limit" to creditBox, "" to activeBox, "Notes" to JScrollPane(notesBox), "" to saveButton)
        for ((i, row) in rows.withIndex()) {
            val c = GridBagConstraints().apply {
                gridy = i
                insets = Insets(4, 8, 4, 8)
                anchor = GridBagConstraints.NORTHWEST
            }
            form.add(JLabel(row.first), c)
            c.gridx = 1
            c.weightx = 1.0
            c.fill = GridBagConstraints.HORIZONTAL
            if (i == rows.lastIndex) c.weighty = 1.0
            form.add(row.second, c)
        }
        frame.contentPane = JPanel(BorderLayout()).apply {
            add(JScrollPane(list).apply { preferredSize = Dimension(300, 600) }, BorderLayout.WEST)
            add(form, BorderLayout.CENTER)
            preferredSize = Dimension(800, 600)                  // inner (client) size
        }
        frame.pack()
        frame.setLocationRelativeTo(null)
    }

    /** Synchronous paint of the whole window, flushed to the screen. */
    fun paintNow() {
        val root = frame.rootPane
        root.paintImmediately(0, 0, root.width, root.height)
        Toolkit.getDefaultToolkit().sync()
    }

    fun select(id: Int) {
        list.selectedIndex = id - 1
        list.ensureIndexIsVisible(id - 1)
        idLabel.text = id.toString()
    }

    fun fill(c: Customer) {
        nameBox.text = c.name
        emailBox.text = c.email
        phoneBox.text = c.phone
        creditBox.text = c.creditLimit.toString()
        activeBox.isSelected = c.active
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
                "active" -> activeBox.isSelected = value as Boolean
                "notes" -> notesBox.text = value as String
                else -> throw IllegalArgumentException("unknown field $field")
            }
        }
    }

    fun readForm() = FormValues(idLabel.text.toInt(), nameBox.text, emailBox.text, phoneBox.text,
                                creditBox.text, activeBox.isSelected, notesBox.text)
}

var port = 0
val http = OkHttpClient()
val jsonType = "application/json".toMediaType()

/** Runs a step on the EDT and returns its result to the calling (main) thread. */
fun <T> onEdt(step: () -> T): T {
    var result: Result<T>? = null
    SwingUtilities.invokeAndWait { result = runCatching(step) }
    return result!!.getOrThrow()
}

fun url(path: String) = "http://127.0.0.1:$port$path"

fun main(args: Array<String>) {
    port = args[0].toInt()
    val edits = JsonParser.parse(File(args[1]).readText()) as Map<*, *>

    // 1. Load the customers with the HTTP client API.
    val body = http.newCall(Request.Builder().url(url("/customers")).build()).execute().use { it.body.bytes().toString(Charsets.UTF_8) }
    val customers = ((JsonParser.parse(body) as Map<*, *>)["customers"] as List<*>).map { Customer(it as Map<*, *>) }

    // 2. The window, shown and painted.
    val win = onEdt {
        CustomersWindow().apply {
            model.addAll(customers.map { "${it.id} ${it.name}" })
            saveButton.addActionListener {
                val v = readForm()
                if (list.selectedIndex >= 0 && validate(v).isEmpty()) Thread.ofVirtual().start { saveWithHttpClient(v) }
            }
            frame.isVisible = true
        }
    }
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
    onEdt { win.model.set(aId - 1, "$aId ${aValues.name}") }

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
    onEdt { win.model.set(bId - 1, "$bId ${bValues.name}") }

    // 5. Read back from the widgets.
    val report = onEdt {
        win.paintNow()
        val f = win.readForm()
        val items = win.list.model
        buildString {
            append("window=${esc(win.frame.title)}\ncustomers=${items.size}\n")
            append("a.id=$aId\na.errors=${aErrors.joinToString(",")}\na.status=$aStatus\n")
            append("b.id=$bId\nb.status=$bStatus\n")
            append("list.a=${esc(items.getElementAt(aId - 1))}\nlist.b=${esc(items.getElementAt(bId - 1))}\n")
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
    val put = Request.Builder().url(url("/customers/${v.id}"))
        .put(v.toJson().toByteArray(Charsets.UTF_8).toRequestBody(jsonType))   // Content-Length
        .build()
    return http.newCall(put).execute().use { it.code }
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
 *  open with the event loop running for that many ms (a Swing timer on the EDT), then return. */
fun holdForScreenshot() {
    val ms = System.getenv("BENCH_HOLD_MS")?.trim()?.toIntOrNull() ?: return
    val done = CountDownLatch(1)
    SwingUtilities.invokeLater { Timer(ms) { done.countDown() }.apply { isRepeats = false }.start() }
    done.await()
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
