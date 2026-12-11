/*
 * Task: json - parse a JSON document, aggregate it, and write a filtered, sorted subset back as JSON.
 *
 * Approach: neither kotlin-stdlib nor the JDK has a JSON API (kotlinx.serialization is a separate
 * library plus a compiler plugin), so this file contains a small RFC 8259 recursive-descent parser
 * and a serializer. The file is read into a String and parsed into plain types: objects become
 * LinkedHashMap<String, Any?>, arrays ArrayList<Any?>, numbers Long or Double, plus String,
 * Boolean and null. Aggregation uses the collection extension functions (count, sumOf, groupingBy).
 *
 * Kotlin notes: Kotlin/JVM strings are Java's UTF-16 strings, so a "😀" escape pair just
 * becomes two chars and codePointCount counts it as one code point. String comparison orders by
 * UTF-16 unit, so the city tie-break uses a code-point comparator. stdout is written as UTF-8
 * bytes because System.out uses the platform encoding on Windows.
 */
import java.io.File

/** Minimal RFC 8259 parser: accepts any valid JSON text, rejects malformed input. */
private class JsonParser(private val s: String) {
    private var pos = 0

    fun parseDocument(): Any? {
        skipWhitespace()
        val value = parseValue()
        skipWhitespace()
        if (pos != s.length) fail("trailing characters")
        return value
    }

    private fun fail(what: String): Nothing = throw IllegalArgumentException("JSON: $what at offset $pos")

    private fun peek(): Char = if (pos < s.length) s[pos] else '\u0000'

    private fun skipWhitespace() {
        while (pos < s.length && s[pos].let { it == ' ' || it == '\t' || it == '\n' || it == '\r' }) pos++
    }

    private fun expect(c: Char) {
        if (pos >= s.length || s[pos] != c) fail("expected '$c'")
        pos++
    }

    private fun parseValue(): Any? {
        if (pos >= s.length) fail("unexpected end of input")
        return when (val c = s[pos]) {
            '{' -> parseObject()
            '[' -> parseArray()
            '"' -> parseString()
            't' -> literal("true", true)
            'f' -> literal("false", false)
            'n' -> literal("null", null)
            '-', in '0'..'9' -> parseNumber()
            else -> fail("unexpected character '$c'")
        }
    }

    private fun literal(word: String, value: Any?): Any? {
        if (!s.startsWith(word, pos)) fail("invalid literal")
        pos += word.length
        return value
    }

    private fun parseObject(): Map<String, Any?> {
        val map = LinkedHashMap<String, Any?>()
        pos++                                               // '{'
        skipWhitespace()
        if (peek() == '}') { pos++; return map }
        while (true) {
            skipWhitespace()
            if (peek() != '"') fail("expected object key")
            val key = parseString()
            skipWhitespace()
            expect(':')
            skipWhitespace()
            map[key] = parseValue()
            skipWhitespace()
            if (peek() == ',') { pos++; continue }
            expect('}')
            return map
        }
    }

    private fun parseArray(): List<Any?> {
        val list = ArrayList<Any?>()
        pos++                                               // '['
        skipWhitespace()
        if (peek() == ']') { pos++; return list }
        while (true) {
            skipWhitespace()
            list.add(parseValue())
            skipWhitespace()
            if (peek() == ',') { pos++; continue }
            expect(']')
            return list
        }
    }

    private fun parseString(): String {
        pos++                                               // opening quote
        val start = pos
        // Fast path: no escapes, just a substring.
        while (pos < s.length) {
            val c = s[pos]
            if (c == '"') return s.substring(start, pos++)
            if (c == '\\') break
            if (c < ' ') fail("control character in string")
            pos++
        }
        val sb = StringBuilder().append(s, start, pos)
        while (true) {
            if (pos >= s.length) fail("unterminated string")
            val c = s[pos++]
            when {
                c == '"' -> return sb.toString()
                c < ' ' -> fail("control character in string")
                c != '\\' -> sb.append(c)
                else -> {
                    if (pos >= s.length) fail("unterminated escape")
                    when (val e = s[pos++]) {
                        '"', '\\', '/' -> sb.append(e)
                        'b' -> sb.append('\b')
                        'f' -> sb.append('\u000C')
                        'n' -> sb.append('\n')
                        'r' -> sb.append('\r')
                        't' -> sb.append('\t')
                        'u' -> {
                            // A surrogate pair arrives as two \u escapes; appending both chars
                            // recombines it, because the strings are UTF-16.
                            if (pos + 4 > s.length) fail("short \\u escape")
                            val hex = s.substring(pos, pos + 4)
                            if (!hex.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) fail("bad \\u escape")
                            sb.append(hex.toInt(16).toChar())
                            pos += 4
                        }
                        else -> fail("invalid escape '\\$e'")
                    }
                }
            }
        }
    }

    private fun parseNumber(): Any {
        val start = pos
        var integral = true
        if (peek() == '-') pos++
        if (peek() == '0') pos++ else if (!digits()) fail("invalid number")
        if (peek() == '.') {
            pos++
            integral = false
            if (!digits()) fail("digit expected after '.'")
        }
        if (peek() == 'e' || peek() == 'E') {
            pos++
            integral = false
            if (peek() == '+' || peek() == '-') pos++
            if (!digits()) fail("digit expected in exponent")
        }
        val text = s.substring(start, pos)
        return if (integral) text.toLongOrNull() ?: text.toDouble() else text.toDouble()
    }

    private fun digits(): Boolean {
        val start = pos
        while (peek() in '0'..'9') pos++
        return pos > start
    }
}

/** Serializer for the same value types; non-ASCII text is written raw (the file is UTF-8). */
private fun StringBuilder.appendJson(v: Any?) {
    when (v) {
        null -> append("null")
        is String -> appendJsonString(v)
        is Boolean, is Long, is Int -> append(v)
        is Double -> {
            require(v.isFinite()) { "JSON has no NaN/Infinity" }
            append(v)                                       // e.g. 95.57 or 1.0E-5: both valid JSON
        }
        is Map<*, *> -> {
            append('{')
            v.entries.forEachIndexed { i, (key, value) ->
                if (i > 0) append(',')
                appendJsonString(key as String)
                append(':')
                appendJson(value)
            }
            append('}')
        }
        is List<*> -> {
            append('[')
            v.forEachIndexed { i, item ->
                if (i > 0) append(',')
                appendJson(item)
            }
            append(']')
        }
        else -> throw IllegalArgumentException("cannot serialize ${v::class}")
    }
}

private fun StringBuilder.appendJsonString(str: String) {
    append('"')
    for (c in str) {
        when (c) {
            '"' -> append("\\\"")
            '\\' -> append("\\\\")
            '\n' -> append("\\n")
            '\r' -> append("\\r")
            '\t' -> append("\\t")
            else -> if (c < ' ') append("\\u%04x".format(c.code)) else append(c)
        }
    }
    append('"')
}

/** Orders strings by Unicode code point (= UTF-8 byte order), unlike String.compareTo. */
private val codePointOrder = Comparator<String> { a, b ->
    var i = 0
    var j = 0
    while (i < a.length && j < b.length) {
        val ca = a.codePointAt(i)
        val cb = b.codePointAt(j)
        if (ca != cb) return@Comparator ca.compareTo(cb)
        i += Character.charCount(ca)
        j += Character.charCount(cb)
    }
    (i < a.length).compareTo(j < b.length)
}

@Suppress("UNCHECKED_CAST")
private fun Any?.obj() = this as Map<String, Any?>

@Suppress("UNCHECKED_CAST")
private fun Any?.arr() = this as List<Any?>

private fun Any?.num() = (this as Number).toDouble()

fun main(args: Array<String>) {
    val doc = JsonParser(File(args[0]).readText(Charsets.UTF_8)).parseDocument()
    val records = doc.obj()["records"].arr().map { it.obj() }

    val active = records.count { it["active"] == true }
    val scoreSum = records.sumOf { it["score"].num() }
    val uniqueTags = records.flatMapTo(HashSet()) { it["tags"].arr() }.size
    val noteCodePoints = records.sumOf { r -> (r["notes"] as? String)?.let { it.codePointCount(0, it.length).toLong() } ?: 0L }
    val topCities = records.groupingBy { it["address"].obj()["city"] as String }.eachCount()
        .entries
        .sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy(codePointOrder) { it.key })
        .take(5)

    val picked = records
        .filter { it["active"] == true && it["score"].num() >= 90 }
        .sortedWith(compareByDescending<Map<String, Any?>> { it["score"].num() }.thenBy { (it["id"] as Number).toLong() })
        .map { r -> linkedMapOf("id" to r["id"], "name" to r["name"], "city" to r["address"].obj()["city"], "score" to r["score"]) }
    File(args[1]).writeText(buildString { appendJson(picked) }, Charsets.UTF_8)

    val out = buildString {
        append("records=${records.size}\n")
        append("active=$active\n")
        append("score_sum=${"%.2f".format(java.util.Locale.ROOT, scoreSum)}\n")
        append("unique_tags=$uniqueTags\n")
        append("note_codepoints=$noteCodePoints\n")
        for ((city, count) in topCities) append("city=$city $count\n")
    }
    System.out.writeBytes(out.toByteArray(Charsets.UTF_8))
    System.out.flush()
}
