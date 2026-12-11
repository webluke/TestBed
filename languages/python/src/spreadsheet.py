"""Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.

Formulas are tokenised with a regular expression and parsed by recursive descent into tuples.
Cells are evaluated in dependency order with Kahn's algorithm (an explicit queue, no recursion
over cells), so the 10,000-long reference chain in the input cannot overflow the stack; cells left
over when the queue runs dry are on, or downstream of, a reference cycle and become #CYCLE.
Values are floats; errors are the strings "#CYCLE", "#DIV/0" and "#NUM".
"""
import math
import re
import sys
from collections import deque

TOKEN = re.compile(r"\s*(?:(\d+(?:\.\d+)?)|([A-Z]+)(\d+)|([A-Z]+)(?=\s*\()|(<>|<=|>=|[-+*/^(),:<>=]))")
CMP = {"<": lambda a, b: a < b, ">": lambda a, b: a > b, "<=": lambda a, b: a <= b,
       ">=": lambda a, b: a >= b, "=": lambda a, b: a == b, "<>": lambda a, b: a != b}
DIV0, NUM, CYCLE = "#DIV/0", "#NUM", "#CYCLE"


def col_index(letters: str) -> int:
    n = 0
    for ch in letters:
        n = n * 26 + ord(ch) - 64
    return n


class Parser:
    """Recursive descent over the token list. Node shapes:
    ("n", value) ("ref", col, row) ("range", c1, r1, c2, r2) ("neg", x) (op, a, b) ("fn", name, args)."""

    def __init__(self, text: str):
        self.toks = []
        pos, end = 0, len(text.rstrip())
        while pos < end:
            m = TOKEN.match(text, pos)
            if m is None:
                raise ValueError(f"bad formula: {text}")
            num, rc, rr, fn, op = m.groups()
            if num is not None:
                self.toks.append(("n", float(num)))
            elif rc is not None:
                self.toks.append(("ref", col_index(rc), int(rr)))
            elif fn is not None:
                self.toks.append(("fn", fn))
            else:
                self.toks.append(("op", op))
            pos = m.end()
        self.i = 0

    def peek(self):
        return self.toks[self.i] if self.i < len(self.toks) else ("end", None)

    def take_op(self, *ops):
        t = self.peek()
        if t[0] == "op" and t[1] in ops:
            self.i += 1
            return t[1]
        return None

    def expect(self, op):
        if self.take_op(op) is None:
            raise ValueError(f"expected {op!r}")

    def formula(self):
        node = self.compare()
        if self.i != len(self.toks):
            raise ValueError("trailing tokens")
        return node

    def compare(self):
        a = self.additive()
        op = self.take_op("<", ">", "<=", ">=", "=", "<>")
        return (op, a, self.additive()) if op else a

    def additive(self):
        a = self.term()
        while (op := self.take_op("+", "-")):
            a = (op, a, self.term())
        return a

    def term(self):
        a = self.unary()
        while (op := self.take_op("*", "/")):
            a = (op, a, self.unary())
        return a

    def unary(self):
        if self.take_op("-"):
            return ("neg", self.unary())
        return self.power()

    def power(self):
        base = self.primary()
        if self.take_op("^"):
            return ("^", base, self.unary())        # right-associative; the exponent may be negated
        return base

    def primary(self):
        t = self.peek()
        self.i += 1
        if t[0] == "n":
            return t
        if t[0] == "ref":
            return t
        if t[0] == "fn":
            self.expect("(")
            args = [self.argument()]
            while self.take_op(","):
                args.append(self.argument())
            self.expect(")")
            return ("fn", t[1], args)
        if t == ("op", "("):
            node = self.compare()
            self.expect(")")
            return node
        raise ValueError(f"unexpected token {t}")

    def argument(self):
        t = self.peek()
        if t[0] == "ref" and self.i + 2 < len(self.toks) and self.toks[self.i + 1] == ("op", ":"):
            end = self.toks[self.i + 2]
            self.i += 3
            c1, c2 = sorted((t[1], end[1]))
            r1, r2 = sorted((t[2], end[2]))
            return ("range", c1, r1, c2, r2)
        return self.compare()


def fmt(v) -> str:
    if isinstance(v, str):
        return v
    if v == 0:
        return "0"                                   # also for -0.0
    return format(v, ".10g")


def main() -> None:
    refs: list[str] = []
    cols: list[int] = []
    rows: list[int] = []
    raw: list[str] = []
    index: dict[tuple[int, int], int] = {}
    with open(sys.argv[1], encoding="utf-8") as f:
        for line in f:
            ref, content = line.rstrip("\n").split("=", 1)
            m = re.fullmatch(r"([A-Z]+)(\d+)", ref)
            key = (col_index(m.group(1)), int(m.group(2)))
            index[key] = len(refs)
            refs.append(ref)
            cols.append(key[0])
            rows.append(key[1])
            raw.append(content)
    n = len(refs)
    values: list = [None] * n
    ast: list = [None] * n
    deps: list[set[int]] = [set() for _ in range(n)]

    def range_cells(node):
        _, c1, r1, c2, r2 = node
        out = []
        for r in range(r1, r2 + 1):                  # row-major: top to bottom, left to right
            for c in range(c1, c2 + 1):
                j = index.get((c, r))
                if j is not None:
                    out.append(j)
        return out

    def collect(node, into: set[int]):
        kind = node[0]
        if kind == "ref":
            j = index.get((node[1], node[2]))
            if j is not None:
                into.add(j)
        elif kind == "range":
            into.update(range_cells(node))
        elif kind == "fn":
            for a in node[2]:
                collect(a, into)
        elif kind == "neg":
            collect(node[1], into)
        elif kind != "n":
            collect(node[1], into)
            collect(node[2], into)

    formulas = 0
    for i, content in enumerate(raw):
        if content.startswith("="):
            formulas += 1
            ast[i] = Parser(content[1:]).formula()
            collect(ast[i], deps[i])
        else:
            values[i] = float(content)

    def ev(node):
        kind = node[0]
        if kind == "n":
            return node[1]
        if kind == "ref":
            j = index.get((node[1], node[2]))
            return 0.0 if j is None else values[j]
        if kind == "neg":
            x = ev(node[1])
            return x if isinstance(x, str) else -x
        if kind == "fn":
            return call(node[1], node[2])
        a = ev(node[1])
        if isinstance(a, str):
            return a
        b = ev(node[2])
        if isinstance(b, str):
            return b
        if kind == "+":
            r = a + b
        elif kind == "-":
            r = a - b
        elif kind == "*":
            r = a * b
        elif kind == "/":
            if b == 0:
                return DIV0
            r = a / b
        elif kind == "^":
            try:
                r = math.pow(a, b)
            except (ValueError, OverflowError):
                return NUM
        else:
            return 1.0 if CMP[kind](a, b) else 0.0
        return r if math.isfinite(r) else NUM

    def arg_values(args):
        """Numbers from SUM/AVG/MIN/MAX arguments, or the first error."""
        out = []
        for a in args:
            if a[0] == "range":
                for j in range_cells(a):
                    v = values[j]
                    if isinstance(v, str):
                        return v
                    out.append(v)
            else:
                v = ev(a)
                if isinstance(v, str):
                    return v
                out.append(v)
        return out

    def call(name, args):
        if name == "IF":
            c = ev(args[0])
            if isinstance(c, str):
                return c
            return ev(args[1]) if c != 0 else ev(args[2])
        if name == "ABS":
            x = ev(args[0])
            return x if isinstance(x, str) else abs(x)
        if name == "ROUND":
            x = ev(args[0])
            if isinstance(x, str):
                return x
            d = ev(args[1])
            if isinstance(d, str):
                return d
            k = int(d)                               # truncates toward zero
            if abs(k) > 15:
                return NUM
            m = float(10 ** abs(k))
            t = abs(x) * m + 0.5 if k >= 0 else abs(x) / m + 0.5
            if not math.isfinite(t):
                return NUM
            r = math.floor(t) / m if k >= 0 else math.floor(t) * m
            return -r if x < 0 else r
        vs = arg_values(args)
        if isinstance(vs, str):
            return vs
        if name == "SUM" or name == "AVG":
            s = 0.0
            for v in vs:
                s += v
            if name == "AVG":
                if not vs:
                    return DIV0
                s /= len(vs)
            return s if math.isfinite(s) else NUM
        if not vs:
            return 0.0
        return min(vs) if name == "MIN" else max(vs)

    # Kahn's algorithm over the formula cells.
    waiting = [0] * n
    users: list[list[int]] = [[] for _ in range(n)]
    for i in range(n):
        if ast[i] is not None:
            for j in deps[i]:
                if ast[j] is not None:               # constants are ready from the start
                    waiting[i] += 1
                    users[j].append(i)
    ready = deque(i for i in range(n) if ast[i] is not None and waiting[i] == 0)
    while ready:
        i = ready.popleft()
        values[i] = ev(ast[i])
        for u in users[i]:
            waiting[u] -= 1
            if waiting[u] == 0:
                ready.append(u)
    cycles = 0
    for i in range(n):
        if values[i] is None:
            values[i] = CYCLE
            cycles += 1

    errors = sum(1 for v in values if isinstance(v, str))
    out = [f"cells={n}", f"formulas={formulas}", f"errors={errors}", f"cycles={cycles}"]
    for i in range(0, n, 97):
        out.append(f"cell {refs[i]} {fmt(values[i])}")
    by_col: dict[int, list[int]] = {}
    for i in range(n):
        by_col.setdefault(cols[i], []).append(i)
    for c in sorted(by_col):
        s, errs = 0.0, 0
        for i in sorted(by_col[c], key=lambda i: rows[i]):
            v = values[i]
            if isinstance(v, str):
                errs += 1
            else:
                s += v
        name = re.match(r"[A-Z]+", refs[by_col[c][0]]).group(0)
        out.append(f"col {name} {fmt(s)} {errs}")
    print("\n".join(out))


if __name__ == "__main__":
    main()
