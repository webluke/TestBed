// Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
//
// Two passes over the file: the first collects every cell's ref and content (so a formula can refer
// to cells defined later), the second parses each formula by recursive descent into a small
// expression tree. A range is resolved at parse time to the indices of its defined cells in
// row-major order, which is both its dependency list and what SUM/AVG/MIN/MAX iterate.
// Cells are evaluated in dependency order with Kahn's algorithm (an explicit queue, no recursion
// over cells), so the 10,000-long chain in the input cannot overflow the stack; formula cells the
// queue never reaches are on, or downstream of, a cycle and become #CYCLE. Recursion depth is
// bounded by the nesting of one formula only.
//
// C# notes: a value is a small readonly struct (double + error code). Tree nodes are sealed record
// classes evaluated with a switch expression over their types. Numbers are formatted with "g10",
// which is C's %.10g in .NET Core 3.0+ (correctly rounded, two-digit exponent, trailing zeros
// removed); only -0 needs a special case. double.Parse is correctly rounded.
using System.Globalization;
using System.Text;

var inv = CultureInfo.InvariantCulture;

// Pass 1: refs and contents, in file order.
var refs = new List<(int Col, int Row, string Letters)>();
var contents = new List<string>();
var index = new Dictionary<(int Col, int Row), int>();
foreach (var line in File.ReadLines(args[0]))
{
    int eq = line.IndexOf('=');
    int digits = line.AsSpan(0, eq).IndexOfAnyInRange('0', '9');
    string letters = line[..digits];
    var key = (Sheet.ColumnNumber(letters), int.Parse(line.AsSpan(digits, eq - digits), inv));
    index[key] = refs.Count;
    refs.Add((key.Item1, key.Item2, letters));
    contents.Add(line[(eq + 1)..]);
}
int n = refs.Count;

// Pass 2: parse. Number cells get their value now; formula cells get a tree and dependency list.
var values = new Value[n];
var formulas = new Node?[n];
var dependents = new List<int>[n];   // formula cell -> formula cells that mention it
var pending = new int[n];            // formula cell -> number of formula dependencies not yet evaluated
int formulaCount = 0;
for (int i = 0; i < n; i++)
{
    string c = contents[i];
    if (!c.StartsWith('='))
    {
        values[i] = Value.Of(double.Parse(c, inv));
        continue;
    }
    formulaCount++;
    var deps = new List<int>();
    formulas[i] = new Parser(c, 1, index, deps).ParseFormula();
    foreach (int d in deps)
    {
        if (contents[d].StartsWith('='))
        {
            (dependents[d] ??= []).Add(i);
            pending[i]++;
        }
    }
}

// Kahn's algorithm over the formula cells; evaluate each cell as it leaves the queue.
var queue = new Queue<int>();
for (int i = 0; i < n; i++)
    if (formulas[i] != null && pending[i] == 0) queue.Enqueue(i);
var evaluated = new bool[n];
while (queue.TryDequeue(out int i))
{
    values[i] = Sheet.Eval(formulas[i]!, values);
    evaluated[i] = true;
    if (dependents[i] is { } ds)
        foreach (int d in ds)
            if (--pending[d] == 0) queue.Enqueue(d);
}
int cycles = 0;
for (int i = 0; i < n; i++)
{
    if (formulas[i] != null && !evaluated[i])
    {
        values[i] = Value.Fail(Error.Cycle);
        cycles++;
    }
}

// Output.
var sb = new StringBuilder();
sb.Append($"cells={n}\nformulas={formulaCount}\nerrors={values.Count(v => v.Error != Error.None)}\ncycles={cycles}\n");
for (int i = 0; i < n; i += 97)
    sb.Append($"cell {refs[i].Letters}{refs[i].Row} {Sheet.Format(values[i])}\n");
foreach (var col in Enumerable.Range(0, n).GroupBy(i => refs[i].Col).OrderBy(g => g.Key))
{
    double sum = 0;
    int errors = 0;
    foreach (int i in col.OrderBy(i => refs[i].Row))
    {
        if (values[i].Error != Error.None) errors++;
        else sum += values[i].Number;
    }
    sb.Append($"col {refs[col.First()].Letters} {Sheet.Format(Value.Of(sum))} {errors}\n");
}
Console.Out.Write(sb.ToString());

enum Error : byte { None, Cycle, DivZero, Num }

/// <summary>A cell or expression value: a double, or an error.</summary>
readonly record struct Value(double Number, Error Error)
{
    public static Value Of(double d) => new(d, Error.None);
    public static Value Fail(Error e) => new(0, e);
    public bool IsError => Error != Error.None;
}

// Expression tree.
abstract record Node;
sealed record Num(double Value) : Node;
sealed record Ref(int Cell) : Node;                       // Cell = -1: not in the file (value 0)
sealed record CellRange(int[] Cells) : Node;              // defined cells, row-major
sealed record Neg(Node X) : Node;
sealed record Binary(char Op, Node A, Node B) : Node;     // + - * / ^
sealed record Compare(string Op, Node A, Node B) : Node;  // < > <= >= = <>
sealed record Call(string Name, Node[] Args) : Node;

/// <summary>Recursive-descent parser for one formula (the grammar in the task README).</summary>
sealed class Parser(string text, int pos, Dictionary<(int, int), int> index, List<int> deps)
{
    public Node ParseFormula()
    {
        var node = ParseCompare();
        SkipSpaces();
        if (pos != text.Length) throw new FormatException($"unexpected text in formula: {text}");
        return node;
    }

    Node ParseCompare()
    {
        var a = ParseAdditive();
        SkipSpaces();
        foreach (var op in (ReadOnlySpan<string>)["<=", ">=", "<>", "<", ">", "="])
        {
            if (text.AsSpan(pos).StartsWith(op))
            {
                pos += op.Length;
                return new Compare(op, a, ParseAdditive());
            }
        }
        return a;
    }

    Node ParseAdditive()
    {
        var a = ParseTerm();
        while (Peek() is '+' or '-') a = new Binary(text[pos++], a, ParseTerm());
        return a;
    }

    Node ParseTerm()
    {
        var a = ParseUnary();
        while (Peek() is '*' or '/') a = new Binary(text[pos++], a, ParseUnary());
        return a;
    }

    Node ParseUnary()
    {
        if (Peek() == '-')
        {
            pos++;
            return new Neg(ParseUnary());
        }
        var p = ParsePrimary();
        if (Peek() == '^')
        {
            pos++;
            return new Binary('^', p, ParseUnary());   // right-associative, exponent may be negated
        }
        return p;
    }

    Node ParsePrimary()
    {
        char c = Peek();
        if (c == '(')
        {
            pos++;
            var inner = ParseCompare();
            Expect(')');
            return inner;
        }
        if (char.IsAsciiDigit(c))
        {
            int start = pos;
            while (pos < text.Length && (char.IsAsciiDigit(text[pos]) || text[pos] == '.')) pos++;
            return new Num(double.Parse(text.AsSpan(start, pos - start), CultureInfo.InvariantCulture));
        }
        if (char.IsAsciiLetterUpper(c))
        {
            int start = pos;
            while (pos < text.Length && char.IsAsciiLetterUpper(text[pos])) pos++;
            string name = text[start..pos];
            if (Peek() == '(')                          // a name followed by '(' is a function
            {
                pos++;
                var args = new List<Node> { ParseArg() };
                while (Peek() == ',')
                {
                    pos++;
                    args.Add(ParseArg());
                }
                Expect(')');
                return new Call(name, [.. args]);
            }
            pos = start;
            var (col, row) = ReadRef();
            int cell = index.GetValueOrDefault((col, row), -1);
            if (cell >= 0) deps.Add(cell);
            return new Ref(cell);
        }
        throw new FormatException($"unexpected character in formula: {text}");
    }

    /// <summary>arg = ref ":" ref | compare</summary>
    Node ParseArg()
    {
        SkipSpaces();
        int start = pos;
        if (char.IsAsciiLetterUpper(Peek()))
        {
            var (c1, r1) = ReadRef(allowName: true);
            if (r1 > 0 && Peek() == ':')
            {
                pos++;
                SkipSpaces();
                var (c2, r2) = ReadRef();
                var cells = new List<int>();
                for (int r = Math.Min(r1, r2); r <= Math.Max(r1, r2); r++)
                    for (int c = Math.Min(c1, c2); c <= Math.Max(c1, c2); c++)
                        if (index.TryGetValue((c, r), out int cell)) cells.Add(cell);
                deps.AddRange(cells);
                return new CellRange([.. cells]);
            }
        }
        pos = start;
        return ParseCompare();
    }

    /// <summary>Reads column letters and a row number. With allowName, returns row 0 if no digits follow.</summary>
    (int Col, int Row) ReadRef(bool allowName = false)
    {
        int start = pos;
        while (pos < text.Length && char.IsAsciiLetterUpper(text[pos])) pos++;
        int col = Sheet.ColumnNumber(text.AsSpan(start, pos - start));
        int digits = pos;
        while (pos < text.Length && char.IsAsciiDigit(text[pos])) pos++;
        if (pos == digits)
        {
            if (allowName) return (col, 0);
            throw new FormatException($"bad cell reference in formula: {text}");
        }
        return (col, int.Parse(text.AsSpan(digits, pos - digits), CultureInfo.InvariantCulture));
    }

    char Peek()
    {
        SkipSpaces();
        return pos < text.Length ? text[pos] : '\0';
    }

    void SkipSpaces()
    {
        while (pos < text.Length && text[pos] == ' ') pos++;
    }

    void Expect(char c)
    {
        if (Peek() != c) throw new FormatException($"expected '{c}' in formula: {text}");
        pos++;
    }
}

static class Sheet
{
    /// <summary>10^0 .. 10^15 as exact doubles (for ROUND).</summary>
    static readonly double[] Pow10 = [1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15];

    public static int ColumnNumber(ReadOnlySpan<char> letters)
    {
        int n = 0;
        foreach (char ch in letters) n = n * 26 + ch - 'A' + 1;
        return n;
    }

    /// <summary>C's %.10g; 0 and -0 both print as "0"; errors print as their name.</summary>
    public static string Format(Value v) => v.Error switch
    {
        Error.Cycle => "#CYCLE",
        Error.DivZero => "#DIV/0",
        Error.Num => "#NUM",
        _ => v.Number == 0 ? "0" : v.Number.ToString("g10", CultureInfo.InvariantCulture),
    };

    static Value Finite(double d) => double.IsFinite(d) ? Value.Of(d) : Value.Fail(Error.Num);

    public static Value Eval(Node node, Value[] cells)
    {
        switch (node)
        {
            case Num num:
                return Value.Of(num.Value);
            case Ref r:
                return r.Cell < 0 ? Value.Of(0) : cells[r.Cell];
            case Neg neg:
            {
                var x = Eval(neg.X, cells);
                return x.IsError ? x : Value.Of(-x.Number);
            }
            case Binary bin:
            {
                var a = Eval(bin.A, cells);
                if (a.IsError) return a;
                var b = Eval(bin.B, cells);
                if (b.IsError) return b;
                return bin.Op switch
                {
                    '+' => Finite(a.Number + b.Number),
                    '-' => Finite(a.Number - b.Number),
                    '*' => Finite(a.Number * b.Number),
                    '/' => b.Number == 0 ? Value.Fail(Error.DivZero) : Finite(a.Number / b.Number),
                    _ => Finite(Math.Pow(a.Number, b.Number)),
                };
            }
            case Compare cmp:
            {
                var a = Eval(cmp.A, cells);
                if (a.IsError) return a;
                var b = Eval(cmp.B, cells);
                if (b.IsError) return b;
                bool result = cmp.Op switch
                {
                    "<" => a.Number < b.Number,
                    ">" => a.Number > b.Number,
                    "<=" => a.Number <= b.Number,
                    ">=" => a.Number >= b.Number,
                    "=" => a.Number == b.Number,
                    _ => a.Number != b.Number,
                };
                return Value.Of(result ? 1 : 0);
            }
            case Call call:
                return Finite(call, cells);
            default:
                throw new InvalidOperationException("a range is only allowed as a function argument");
        }
    }

    static Value Finite(Call call, Value[] cells)
    {
        var v = EvalCall(call, cells);
        return v.IsError ? v : Finite(v.Number);
    }

    static Value EvalCall(Call call, Value[] cells)
    {
        switch (call.Name)
        {
            case "IF":
            {
                var c = Eval(call.Args[0], cells);
                if (c.IsError) return c;
                return Eval(c.Number != 0 ? call.Args[1] : call.Args[2], cells);   // only the chosen branch
            }
            case "ABS":
            {
                var x = Eval(call.Args[0], cells);
                return x.IsError ? x : Value.Of(Math.Abs(x.Number));
            }
            case "ROUND":
            {
                var x = Eval(call.Args[0], cells);
                if (x.IsError) return x;
                var digits = Eval(call.Args[1], cells);
                if (digits.IsError) return digits;
                double kd = Math.Truncate(digits.Number);
                if (Math.Abs(kd) > 15) return Value.Fail(Error.Num);
                int k = (int)kd;
                double m = Pow10[Math.Abs(k)];
                double ax = Math.Abs(x.Number);
                double r = k >= 0 ? Math.Floor(ax * m + 0.5) / m : Math.Floor(ax / m + 0.5) * m;
                return Value.Of(x.Number < 0 ? -r : r);
            }
            default:   // SUM AVG MIN MAX
            {
                double sum = 0, min = double.PositiveInfinity, max = double.NegativeInfinity;
                int count = 0;
                foreach (var arg in call.Args)
                {
                    if (arg is CellRange range)
                    {
                        foreach (int cell in range.Cells)
                            if (Add(cells[cell]) is { } err) return err;
                    }
                    else if (Add(Eval(arg, cells)) is { } err) return err;
                }
                return call.Name switch
                {
                    "SUM" => Value.Of(sum),
                    "AVG" => count == 0 ? Value.Fail(Error.DivZero) : Value.Of(sum / count),
                    "MIN" => Value.Of(count == 0 ? 0 : min),
                    "MAX" => Value.Of(count == 0 ? 0 : max),
                    _ => throw new FormatException($"unknown function {call.Name}"),
                };

                Value? Add(Value v)
                {
                    if (v.IsError) return v;
                    sum += v.Number;
                    min = Math.Min(min, v.Number);
                    max = Math.Max(max, v.Number);
                    count++;
                    return null;
                }
            }
        }
    }
}
