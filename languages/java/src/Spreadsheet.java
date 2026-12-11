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
 * Java notes: the tree is a sealed interface of records, evaluated with a pattern-matching switch
 * (Java 21). A value is a double plus an error code in a tiny record. Double.parseDouble is
 * correctly rounded. Java's %g formatter does not strip zeros and rounds from the shortest decimal
 * repr rather than the exact binary value, so C's %.10g is written out with BigDecimal: the exact
 * value of the double rounded to 10 significant digits (half-even, like C), then fixed or
 * scientific notation by the exponent, trailing zeros removed.
 */
import java.io.IOException;
import java.math.BigDecimal;
import java.math.MathContext;
import java.math.RoundingMode;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

public class Spreadsheet {
    // Error codes (0 = a number).
    static final int NONE = 0, CYCLE = 1, DIV0 = 2, NUM = 3;
    static final String[] ERROR_NAMES = { "", "#CYCLE", "#DIV/0", "#NUM" };
    static final double[] POW10 = { 1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15 };

    /** A cell or expression value: a double, or an error. */
    record Value(double number, int error) {
        static Value of(double d) { return new Value(d, NONE); }
        static Value fail(int e) { return new Value(0, e); }
        boolean isError() { return error != NONE; }
    }

    // Expression tree.
    sealed interface Node permits Num, Ref, CellRange, Neg, Binary, Compare, Call {}
    record Num(double value) implements Node {}
    record Ref(int cell) implements Node {}                       // cell = -1: not in the file (value 0)
    record CellRange(int[] cells) implements Node {}              // defined cells, row-major
    record Neg(Node x) implements Node {}
    record Binary(char op, Node a, Node b) implements Node {}     // + - * / ^
    record Compare(String op, Node a, Node b) implements Node {}  // < > <= >= = <>
    record Call(String name, List<Node> args) implements Node {}

    /** Cell key: column and row packed into one long. */
    static long key(int col, int row) { return ((long) col << 32) | row; }

    public static void main(String[] args) throws IOException {
        // Pass 1: refs and contents, in file order.
        List<String> lines = Files.readAllLines(Path.of(args[0]), StandardCharsets.UTF_8);
        int n = lines.size();
        String[] letters = new String[n], contents = new String[n];
        int[] cols = new int[n], rows = new int[n];
        var index = new HashMap<Long, Integer>(n * 2);
        for (int i = 0; i < n; i++) {
            String line = lines.get(i);
            int eq = line.indexOf('=');
            int digits = 0;
            while (line.charAt(digits) >= 'A' && line.charAt(digits) <= 'Z') digits++;
            letters[i] = line.substring(0, digits);
            cols[i] = columnNumber(letters[i]);
            rows[i] = Integer.parseInt(line, digits, eq, 10);
            contents[i] = line.substring(eq + 1);
            index.put(key(cols[i], rows[i]), i);
        }

        // Pass 2: parse. Number cells get their value now; formula cells a tree and dependency list.
        var values = new Value[n];
        var formulas = new Node[n];
        @SuppressWarnings("unchecked")
        var dependents = (List<Integer>[]) new List[n];   // formula cell -> formula cells that mention it
        int[] pending = new int[n];                         // formula dependencies not yet evaluated
        int formulaCount = 0;
        for (int i = 0; i < n; i++) {
            String c = contents[i];
            if (!c.startsWith("=")) {
                values[i] = Value.of(Double.parseDouble(c));
                continue;
            }
            formulaCount++;
            var deps = new ArrayList<Integer>();
            formulas[i] = new Parser(c, index, deps).parseFormula();
            for (int d : deps) {
                if (contents[d].startsWith("=")) {
                    if (dependents[d] == null) dependents[d] = new ArrayList<>();
                    dependents[d].add(i);
                    pending[i]++;
                }
            }
        }

        // Kahn's algorithm over the formula cells; evaluate each cell as it leaves the queue.
        var queue = new ArrayDeque<Integer>();
        for (int i = 0; i < n; i++)
            if (formulas[i] != null && pending[i] == 0) queue.add(i);
        boolean[] evaluated = new boolean[n];
        while (!queue.isEmpty()) {
            int i = queue.poll();
            values[i] = eval(formulas[i], values);
            evaluated[i] = true;
            if (dependents[i] != null)
                for (int d : dependents[i])
                    if (--pending[d] == 0) queue.add(d);
        }
        int cycles = 0, errors = 0;
        for (int i = 0; i < n; i++) {
            if (formulas[i] != null && !evaluated[i]) {
                values[i] = Value.fail(CYCLE);
                cycles++;
            }
            if (values[i].isError()) errors++;
        }

        // Output.
        var out = new StringBuilder();
        out.append("cells=").append(n).append("\nformulas=").append(formulaCount)
           .append("\nerrors=").append(errors).append("\ncycles=").append(cycles).append('\n');
        for (int i = 0; i < n; i += 97)
            out.append("cell ").append(letters[i]).append(rows[i]).append(' ').append(format(values[i])).append('\n');

        // Per column: cells by row (TreeMap orders columns, then rows).
        var columns = new TreeMap<Integer, TreeMap<Integer, Integer>>();
        for (int i = 0; i < n; i++) columns.computeIfAbsent(cols[i], k -> new TreeMap<>()).put(rows[i], i);
        for (Map<Integer, Integer> column : columns.values()) {
            double sum = 0;
            int errorCount = 0;
            String name = null;
            for (int i : column.values()) {
                name = letters[i];
                if (values[i].isError()) errorCount++;
                else sum += values[i].number();
            }
            out.append("col ").append(name).append(' ').append(format(Value.of(sum))).append(' ').append(errorCount).append('\n');
        }
        System.out.print(out);
        System.out.flush();
    }

    static int columnNumber(CharSequence letters) {
        int n = 0;
        for (int i = 0; i < letters.length(); i++) n = n * 26 + letters.charAt(i) - 'A' + 1;
        return n;
    }

    /** Recursive-descent parser for one formula (the grammar in the task README). */
    static final class Parser {
        private final String text;
        private final Map<Long, Integer> index;
        private final List<Integer> deps;
        private int pos = 1;                                  // after the formula's leading '='

        Parser(String text, Map<Long, Integer> index, List<Integer> deps) {
            this.text = text;
            this.index = index;
            this.deps = deps;
        }

        Node parseFormula() {
            Node node = parseCompare();
            if (peek() != '\0') throw error("unexpected text");
            return node;
        }

        private Node parseCompare() {
            Node a = parseAdditive();
            skipSpaces();
            for (String op : new String[] { "<=", ">=", "<>", "<", ">", "=" }) {
                if (text.startsWith(op, pos)) {
                    pos += op.length();
                    return new Compare(op, a, parseAdditive());
                }
            }
            return a;
        }

        private Node parseAdditive() {
            Node a = parseTerm();
            for (char c = peek(); c == '+' || c == '-'; c = peek()) {
                pos++;
                a = new Binary(c, a, parseTerm());
            }
            return a;
        }

        private Node parseTerm() {
            Node a = parseUnary();
            for (char c = peek(); c == '*' || c == '/'; c = peek()) {
                pos++;
                a = new Binary(c, a, parseUnary());
            }
            return a;
        }

        private Node parseUnary() {
            if (peek() == '-') {
                pos++;
                return new Neg(parseUnary());
            }
            Node p = parsePrimary();
            if (peek() == '^') {
                pos++;
                return new Binary('^', p, parseUnary());      // right-associative, exponent may be negated
            }
            return p;
        }

        private Node parsePrimary() {
            char c = peek();
            if (c == '(') {
                pos++;
                Node inner = parseCompare();
                expect(')');
                return inner;
            }
            if (c >= '0' && c <= '9') {
                int start = pos;
                while (pos < text.length() && (Character.isDigit(text.charAt(pos)) || text.charAt(pos) == '.')) pos++;
                return new Num(Double.parseDouble(text.substring(start, pos)));
            }
            if (c >= 'A' && c <= 'Z') {
                int start = pos;
                while (pos < text.length() && isUpper(text.charAt(pos))) pos++;
                String name = text.substring(start, pos);
                if (peek() == '(') {                          // a name followed by '(' is a function
                    pos++;
                    var callArgs = new ArrayList<Node>();
                    callArgs.add(parseArg());
                    while (peek() == ',') {
                        pos++;
                        callArgs.add(parseArg());
                    }
                    expect(')');
                    return new Call(name, callArgs);
                }
                pos = start;
                long ref = readRef(false);
                Integer cell = index.get(ref);
                if (cell != null) deps.add(cell);
                return new Ref(cell == null ? -1 : cell);
            }
            throw error("unexpected character");
        }

        /** arg = ref ":" ref | compare */
        private Node parseArg() {
            skipSpaces();
            int start = pos;
            if (isUpper(peek())) {
                long first = readRef(true);
                if ((int) first > 0 && peek() == ':') {
                    pos++;
                    skipSpaces();
                    long second = readRef(false);
                    int c1 = (int) (first >>> 32), r1 = (int) first, c2 = (int) (second >>> 32), r2 = (int) second;
                    var cells = new ArrayList<Integer>();
                    for (int r = Math.min(r1, r2); r <= Math.max(r1, r2); r++)
                        for (int c = Math.min(c1, c2); c <= Math.max(c1, c2); c++) {
                            Integer cell = index.get(key(c, r));
                            if (cell != null) cells.add(cell);
                        }
                    deps.addAll(cells);
                    return new CellRange(cells.stream().mapToInt(Integer::intValue).toArray());
                }
            }
            pos = start;
            return parseCompare();
        }

        /** Column letters and a row number as a key; with allowName, row 0 if no digits follow. */
        private long readRef(boolean allowName) {
            int start = pos;
            while (pos < text.length() && isUpper(text.charAt(pos))) pos++;
            int col = columnNumber(text.subSequence(start, pos));
            int digits = pos;
            while (pos < text.length() && Character.isDigit(text.charAt(pos))) pos++;
            if (pos == digits) {
                if (allowName) return key(col, 0);
                throw error("bad cell reference");
            }
            return key(col, Integer.parseInt(text, digits, pos, 10));
        }

        private static boolean isUpper(char c) { return c >= 'A' && c <= 'Z'; }

        private char peek() {
            skipSpaces();
            return pos < text.length() ? text.charAt(pos) : '\0';
        }

        private void skipSpaces() {
            while (pos < text.length() && text.charAt(pos) == ' ') pos++;
        }

        private void expect(char c) {
            if (peek() != c) throw error("expected '" + c + "'");
            pos++;
        }

        private IllegalArgumentException error(String what) {
            return new IllegalArgumentException(what + " in formula: " + text);
        }
    }

    static Value finite(double d) {
        return Double.isFinite(d) ? Value.of(d) : Value.fail(NUM);
    }

    static Value eval(Node node, Value[] cells) {
        switch (node) {
            case Num num -> { return Value.of(num.value()); }
            case Ref r -> { return r.cell() < 0 ? Value.of(0) : cells[r.cell()]; }
            case Neg neg -> {
                Value x = eval(neg.x(), cells);
                return x.isError() ? x : Value.of(-x.number());
            }
            case Binary bin -> {
                Value a = eval(bin.a(), cells);
                if (a.isError()) return a;
                Value b = eval(bin.b(), cells);
                if (b.isError()) return b;
                return switch (bin.op()) {
                    case '+' -> finite(a.number() + b.number());
                    case '-' -> finite(a.number() - b.number());
                    case '*' -> finite(a.number() * b.number());
                    case '/' -> b.number() == 0 ? Value.fail(DIV0) : finite(a.number() / b.number());
                    default -> finite(Math.pow(a.number(), b.number()));
                };
            }
            case Compare cmp -> {
                Value a = eval(cmp.a(), cells);
                if (a.isError()) return a;
                Value b = eval(cmp.b(), cells);
                if (b.isError()) return b;
                double x = a.number(), y = b.number();
                boolean result = switch (cmp.op()) {
                    case "<" -> x < y;
                    case ">" -> x > y;
                    case "<=" -> x <= y;
                    case ">=" -> x >= y;
                    case "=" -> x == y;
                    default -> x != y;
                };
                return Value.of(result ? 1 : 0);
            }
            case Call call -> {
                Value v = evalCall(call, cells);
                return v.isError() ? v : finite(v.number());
            }
            case CellRange range -> throw new IllegalStateException("a range is only allowed as a function argument");
        }
    }

    static Value evalCall(Call call, Value[] cells) {
        List<Node> args = call.args();
        switch (call.name()) {
            case "IF" -> {
                Value c = eval(args.get(0), cells);
                if (c.isError()) return c;
                return eval(c.number() != 0 ? args.get(1) : args.get(2), cells);   // only the chosen branch
            }
            case "ABS" -> {
                Value x = eval(args.get(0), cells);
                return x.isError() ? x : Value.of(Math.abs(x.number()));
            }
            case "ROUND" -> {
                Value x = eval(args.get(0), cells);
                if (x.isError()) return x;
                Value digits = eval(args.get(1), cells);
                if (digits.isError()) return digits;
                double kd = digits.number() < 0 ? Math.ceil(digits.number()) : Math.floor(digits.number());
                if (Math.abs(kd) > 15) return Value.fail(NUM);
                int k = (int) kd;
                double m = POW10[Math.abs(k)], ax = Math.abs(x.number());
                double r = k >= 0 ? Math.floor(ax * m + 0.5) / m : Math.floor(ax / m + 0.5) * m;
                return Value.of(x.number() < 0 ? -r : r);
            }
            default -> {                                      // SUM AVG MIN MAX
                double sum = 0, min = Double.POSITIVE_INFINITY, max = Double.NEGATIVE_INFINITY;
                int count = 0;
                for (Node arg : args) {
                    if (arg instanceof CellRange range) {
                        for (int cell : range.cells()) {
                            Value v = cells[cell];
                            if (v.isError()) return v;
                            sum += v.number();
                            min = Math.min(min, v.number());
                            max = Math.max(max, v.number());
                            count++;
                        }
                    } else {
                        Value v = eval(arg, cells);
                        if (v.isError()) return v;
                        sum += v.number();
                        min = Math.min(min, v.number());
                        max = Math.max(max, v.number());
                        count++;
                    }
                }
                return switch (call.name()) {
                    case "SUM" -> Value.of(sum);
                    case "AVG" -> count == 0 ? Value.fail(DIV0) : Value.of(sum / count);
                    case "MIN" -> Value.of(count == 0 ? 0 : min);
                    case "MAX" -> Value.of(count == 0 ? 0 : max);
                    default -> throw new IllegalArgumentException("unknown function " + call.name());
                };
            }
        }
    }

    /** C's %.10g; 0 and -0 both print as "0"; errors print as their name. */
    static String format(Value v) {
        if (v.isError()) return ERROR_NAMES[v.error()];
        double d = v.number();
        if (d == 0) return "0";
        BigDecimal r = new BigDecimal(d).round(new MathContext(10, RoundingMode.HALF_EVEN));
        int exp = r.precision() - r.scale() - 1;              // decimal exponent of the rounded value
        if (exp >= -4 && exp < 10) {
            String s = r.setScale(Math.max(0, 9 - exp), RoundingMode.UNNECESSARY).toPlainString();
            return stripZeros(s);
        }
        String digits = r.unscaledValue().abs().toString();
        digits = (digits + "0000000000").substring(0, 10);
        String mantissa = stripZeros(digits.charAt(0) + "." + digits.substring(1));
        String e = Integer.toString(Math.abs(exp));
        return (d < 0 ? "-" : "") + mantissa + "e" + (exp < 0 ? "-" : "+") + (e.length() < 2 ? "0" : "") + e;
    }

    /** Removes trailing zeros after a decimal point, and the point itself if nothing follows it. */
    static String stripZeros(String s) {
        if (s.indexOf('.') < 0) return s;
        int end = s.length();
        while (s.charAt(end - 1) == '0') end--;
        if (s.charAt(end - 1) == '.') end--;
        return s.substring(0, end);
    }
}
