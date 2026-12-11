/*
 * Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
 *
 * Approach: two passes over the file: the first collects every cell's ref and content (so a
 * formula can refer to cells defined later), the second parses each formula by recursive descent
 * into a small expression tree. A range is resolved at parse time to the indices of its defined
 * cells in row-major order, which is both its dependency list and what SUM/AVG/MIN/MAX iterate.
 * Cells are evaluated in dependency order with Kahn's algorithm (an explicit queue, no recursion
 * over cells), so the 10,000-long chain in the input cannot overflow the stack; formula cells the
 * queue never reaches are on, or downstream of, a cycle and become #CYCLE. Recursion depth is
 * bounded by the nesting of one formula only.
 *
 * Kotlin notes: the tree is a sealed class hierarchy evaluated with an exhaustive `when`; a value
 * is a small data class (Double + error). String.toDouble is the JDK's correctly rounded parser.
 * Neither kotlin-stdlib nor the JDK formats like C's %.10g (Java's %g keeps trailing zeros and
 * rounds from the shortest decimal repr), so it is written out with java.math.BigDecimal: the
 * exact value of the double rounded to 10 significant digits (half-even, like C), then fixed or
 * scientific notation by the exponent, trailing zeros removed.
 */
import java.io.File
import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode

enum class Error(val label: String) { NONE(""), CYCLE("#CYCLE"), DIV0("#DIV/0"), NUM("#NUM") }

/** A cell or expression value: a Double, or an error. */
data class Value(val number: Double, val error: Error = Error.NONE) {
    val isError get() = error != Error.NONE

    companion object {
        fun fail(e: Error) = Value(0.0, e)
        fun finite(d: Double) = if (d.isFinite()) Value(d) else fail(Error.NUM)
    }
}

// Expression tree.
sealed class Node
class Num(val value: Double) : Node()
class Ref(val cell: Int) : Node()                                   // cell = -1: not in the file (value 0)
class CellRange(val cells: IntArray) : Node()                       // defined cells, row-major
class Neg(val x: Node) : Node()
class Binary(val op: Char, val a: Node, val b: Node) : Node()       // + - * / ^
class Compare(val op: String, val a: Node, val b: Node) : Node()    // < > <= >= = <>
class Call(val name: String, val args: List<Node>) : Node()

/** Cell key: column and row packed into one Long. */
fun key(col: Int, row: Int) = (col.toLong() shl 32) or row.toLong()

fun columnNumber(letters: CharSequence) = letters.fold(0) { n, ch -> n * 26 + (ch - 'A' + 1) }

/** Recursive-descent parser for one formula (the grammar in the task README). */
class Parser(private val text: String, private val index: Map<Long, Int>, private val deps: MutableList<Int>) {
    private var pos = 1                                                 // after the formula's leading '='

    fun parseFormula(): Node {
        val node = parseCompare()
        if (peek() != '\u0000') error("unexpected text")
        return node
    }

    private fun parseCompare(): Node {
        val a = parseAdditive()
        skipSpaces()
        for (op in listOf("<=", ">=", "<>", "<", ">", "=")) {
            if (text.startsWith(op, pos)) {
                pos += op.length
                return Compare(op, a, parseAdditive())
            }
        }
        return a
    }

    private fun parseAdditive(): Node {
        var a = parseTerm()
        while (peek() == '+' || peek() == '-') a = Binary(text[pos++], a, parseTerm())
        return a
    }

    private fun parseTerm(): Node {
        var a = parseUnary()
        while (peek() == '*' || peek() == '/') a = Binary(text[pos++], a, parseUnary())
        return a
    }

    private fun parseUnary(): Node {
        if (peek() == '-') {
            pos++
            return Neg(parseUnary())
        }
        val p = parsePrimary()
        if (peek() == '^') {
            pos++
            return Binary('^', p, parseUnary())                         // right-associative, exponent may be negated
        }
        return p
    }

    private fun parsePrimary(): Node {
        val c = peek()
        when {
            c == '(' -> {
                pos++
                val inner = parseCompare()
                expect(')')
                return inner
            }
            c in '0'..'9' -> {
                val start = pos
                while (pos < text.length && (text[pos] in '0'..'9' || text[pos] == '.')) pos++
                return Num(text.substring(start, pos).toDouble())
            }
            c in 'A'..'Z' -> {
                val start = pos
                while (pos < text.length && text[pos] in 'A'..'Z') pos++
                val name = text.substring(start, pos)
                if (peek() == '(') {                                    // a name followed by '(' is a function
                    pos++
                    val args = mutableListOf(parseArg())
                    while (peek() == ',') {
                        pos++
                        args.add(parseArg())
                    }
                    expect(')')
                    return Call(name, args)
                }
                pos = start
                val cell = index[readRef()]
                if (cell != null) deps.add(cell)
                return Ref(cell ?: -1)
            }
            else -> error("unexpected character")
        }
    }

    /** arg = ref ":" ref | compare */
    private fun parseArg(): Node {
        skipSpaces()
        val start = pos
        if (peek() in 'A'..'Z') {
            val first = readRef(allowName = true)
            if (first.toInt() > 0 && peek() == ':') {
                pos++
                skipSpaces()
                val second = readRef()
                val (c1, r1) = (first ushr 32).toInt() to first.toInt()
                val (c2, r2) = (second ushr 32).toInt() to second.toInt()
                val cells = mutableListOf<Int>()
                for (r in minOf(r1, r2)..maxOf(r1, r2))
                    for (c in minOf(c1, c2)..maxOf(c1, c2))
                        index[key(c, r)]?.let { cells.add(it) }
                deps.addAll(cells)
                return CellRange(cells.toIntArray())
            }
        }
        pos = start
        return parseCompare()
    }

    /** Column letters and a row number as a key; with allowName, row 0 if no digits follow. */
    private fun readRef(allowName: Boolean = false): Long {
        val start = pos
        while (pos < text.length && text[pos] in 'A'..'Z') pos++
        val col = columnNumber(text.subSequence(start, pos))
        val digits = pos
        while (pos < text.length && text[pos] in '0'..'9') pos++
        if (pos == digits) {
            if (allowName) return key(col, 0)
            error("bad cell reference")
        }
        return key(col, text.substring(digits, pos).toInt())
    }

    private fun peek(): Char {
        skipSpaces()
        return if (pos < text.length) text[pos] else '\u0000'
    }

    private fun skipSpaces() {
        while (pos < text.length && text[pos] == ' ') pos++
    }

    private fun expect(c: Char) {
        if (peek() != c) error("expected '$c'")
        pos++
    }

    private fun error(what: String): Nothing = throw IllegalArgumentException("$what in formula: $text")
}

/** 10^0 .. 10^15 as exact doubles (for ROUND). */
val POW10 = DoubleArray(16) { "1e$it".toDouble() }

fun eval(node: Node, cells: Array<Value?>): Value = when (node) {
    is Num -> Value(node.value)
    is Ref -> if (node.cell < 0) Value(0.0) else cells[node.cell]!!
    is Neg -> eval(node.x, cells).let { x -> if (x.isError) x else Value(-x.number) }
    is Binary -> {
        val a = eval(node.a, cells)
        val b = if (a.isError) a else eval(node.b, cells)
        when {
            a.isError -> a
            b.isError -> b
            else -> when (node.op) {
                '+' -> Value.finite(a.number + b.number)
                '-' -> Value.finite(a.number - b.number)
                '*' -> Value.finite(a.number * b.number)
                '/' -> if (b.number == 0.0) Value.fail(Error.DIV0) else Value.finite(a.number / b.number)
                else -> Value.finite(Math.pow(a.number, b.number))
            }
        }
    }
    is Compare -> {
        val a = eval(node.a, cells)
        val b = if (a.isError) a else eval(node.b, cells)
        when {
            a.isError -> a
            b.isError -> b
            else -> {
                val x = a.number
                val y = b.number
                val result = when (node.op) {
                    "<" -> x < y
                    ">" -> x > y
                    "<=" -> x <= y
                    ">=" -> x >= y
                    "=" -> x == y
                    else -> x != y
                }
                Value(if (result) 1.0 else 0.0)
            }
        }
    }
    is Call -> evalCall(node, cells).let { v -> if (v.isError) v else Value.finite(v.number) }
    is CellRange -> throw IllegalStateException("a range is only allowed as a function argument")
}

fun evalCall(call: Call, cells: Array<Value?>): Value {
    val args = call.args
    when (call.name) {
        "IF" -> {
            val c = eval(args[0], cells)
            if (c.isError) return c
            return eval(if (c.number != 0.0) args[1] else args[2], cells)   // only the chosen branch
        }
        "ABS" -> return eval(args[0], cells).let { x -> if (x.isError) x else Value(Math.abs(x.number)) }
        "ROUND" -> {
            val x = eval(args[0], cells)
            if (x.isError) return x
            val digits = eval(args[1], cells)
            if (digits.isError) return digits
            val kd = if (digits.number < 0) Math.ceil(digits.number) else Math.floor(digits.number)   // truncate
            if (Math.abs(kd) > 15) return Value.fail(Error.NUM)
            val k = kd.toInt()
            val m = POW10[Math.abs(k)]
            val ax = Math.abs(x.number)
            val r = if (k >= 0) Math.floor(ax * m + 0.5) / m else Math.floor(ax / m + 0.5) * m
            return Value(if (x.number < 0) -r else r)
        }
        else -> {                                                            // SUM AVG MIN MAX
            var sum = 0.0
            var min = Double.POSITIVE_INFINITY
            var max = Double.NEGATIVE_INFINITY
            var count = 0
            for (arg in args) {
                val values = if (arg is CellRange) arg.cells.map { cells[it]!! } else listOf(eval(arg, cells))
                for (v in values) {
                    if (v.isError) return v
                    sum += v.number
                    min = minOf(min, v.number)
                    max = maxOf(max, v.number)
                    count++
                }
            }
            return when (call.name) {
                "SUM" -> Value(sum)
                "AVG" -> if (count == 0) Value.fail(Error.DIV0) else Value(sum / count)
                "MIN" -> Value(if (count == 0) 0.0 else min)
                "MAX" -> Value(if (count == 0) 0.0 else max)
                else -> throw IllegalArgumentException("unknown function ${call.name}")
            }
        }
    }
}

/** Removes trailing zeros after a decimal point, and the point itself if nothing follows it. */
fun stripZeros(s: String) = if ('.' in s) s.trimEnd('0').trimEnd('.') else s

/** C's %.10g; 0 and -0 both print as "0"; errors print as their name. */
fun format(v: Value): String {
    if (v.isError) return v.error.label
    val d = v.number
    if (d == 0.0) return "0"
    val r = BigDecimal(d).round(MathContext(10, RoundingMode.HALF_EVEN))
    val exp = r.precision() - r.scale() - 1                                  // decimal exponent of the rounded value
    if (exp in -4..9) return stripZeros(r.setScale(maxOf(0, 9 - exp), RoundingMode.UNNECESSARY).toPlainString())
    val digits = r.unscaledValue().abs().toString().padEnd(10, '0').take(10)
    val mantissa = stripZeros("${digits[0]}.${digits.substring(1)}")
    val sign = if (d < 0) "-" else ""
    return "$sign${mantissa}e${if (exp < 0) '-' else '+'}${Math.abs(exp).toString().padStart(2, '0')}"
}

fun main(args: Array<String>) {
    // Pass 1: refs and contents, in file order.
    val lines = File(args[0]).readLines()
    val n = lines.size
    val letters = arrayOfNulls<String>(n)
    val contents = arrayOfNulls<String>(n)
    val cols = IntArray(n)
    val rows = IntArray(n)
    val index = HashMap<Long, Int>(n * 2)
    for ((i, line) in lines.withIndex()) {
        val eq = line.indexOf('=')
        val digits = line.indexOfFirst { it in '0'..'9' }
        letters[i] = line.substring(0, digits)
        cols[i] = columnNumber(line.substring(0, digits))
        rows[i] = line.substring(digits, eq).toInt()
        contents[i] = line.substring(eq + 1)
        index[key(cols[i], rows[i])] = i
    }

    // Pass 2: parse. Number cells get their value now; formula cells a tree and dependency list.
    val values = arrayOfNulls<Value>(n)
    val formulas = arrayOfNulls<Node>(n)
    val dependents = arrayOfNulls<MutableList<Int>>(n)     // formula cell -> formula cells that mention it
    val pending = IntArray(n)                               // formula dependencies not yet evaluated
    var formulaCount = 0
    for (i in 0 until n) {
        val c = contents[i]!!
        if (!c.startsWith('=')) {
            values[i] = Value(c.toDouble())
            continue
        }
        formulaCount++
        val deps = mutableListOf<Int>()
        formulas[i] = Parser(c, index, deps).parseFormula()
        for (d in deps) {
            if (contents[d]!!.startsWith('=')) {
                (dependents[d] ?: mutableListOf<Int>().also { dependents[d] = it }).add(i)
                pending[i]++
            }
        }
    }

    // Kahn's algorithm over the formula cells; evaluate each cell as it leaves the queue.
    val queue = ArrayDeque<Int>()
    for (i in 0 until n) if (formulas[i] != null && pending[i] == 0) queue.addLast(i)
    val evaluated = BooleanArray(n)
    while (queue.isNotEmpty()) {
        val i = queue.removeFirst()
        values[i] = eval(formulas[i]!!, values)
        evaluated[i] = true
        dependents[i]?.forEach { d -> if (--pending[d] == 0) queue.addLast(d) }
    }
    var cycles = 0
    for (i in 0 until n) {
        if (formulas[i] != null && !evaluated[i]) {
            values[i] = Value.fail(Error.CYCLE)
            cycles++
        }
    }

    // Output.
    val out = StringBuilder()
    out.append("cells=$n\nformulas=$formulaCount\nerrors=${values.count { it!!.isError }}\ncycles=$cycles\n")
    for (i in 0 until n step 97) out.append("cell ${letters[i]}${rows[i]} ${format(values[i]!!)}\n")
    for ((_, cellsOfColumn) in (0 until n).groupBy { cols[it] }.toSortedMap()) {
        var sum = 0.0
        var errors = 0
        for (i in cellsOfColumn.sortedBy { rows[it] }) {
            if (values[i]!!.isError) errors++ else sum += values[i]!!.number
        }
        out.append("col ${letters[cellsOfColumn[0]]} ${format(Value(sum))} $errors\n")
    }
    print(out)
    System.out.flush()
}
