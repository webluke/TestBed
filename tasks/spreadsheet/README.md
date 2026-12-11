# Task 21: `spreadsheet` (formula engine)

**Group:** apps · **Runs as:** batch job · **Profiles:** business, science

**Arguments:** `sheet-path`. The input is `data/sheet-small.txt` (3,640 cells, a 2,000-cell chain) or
`data/sheet-default.txt` (about 210,000 cells, a 10,000-cell chain), created by `bench gen`.

The engine inside every spreadsheet and many business tools: parse cells holding numbers and
formulas, work out the dependency order, evaluate, and handle cycles and errors. Write the parser
and evaluator yourself (no `eval` of the formula text in the host language).

## Input

UTF-8/ASCII text, one cell per line, `\n` line ends, every line ends with `\n`:

```
<ref>=<content>
```

* `<ref>`: column letters `A`–`Z` (one or more; `A`=1 … `Z`=26, `AA`=27, …), then the row number
  (decimal, ≥ 1, no leading zeros). Upper case only. Each cell appears at most once. The data uses
  columns `A`–`J`.
* The **first** `=` ends the ref. If the content starts with another `=`, the rest is a **formula**
  (`C3==SUM(A1:A10)*B2`); otherwise the content is a **number** `-?[0-9]+(\.[0-9]+)?` (`12.5`, `-7`, `0`).
* Cells are listed in no particular order (formulas mostly before the cells they use). A formula
  may refer to cells that appear later in the file. Somewhere in the file is the chain
  `A<N>==A<N-1>+1, ..., A2==A1+1, A1=1` as one block in that order, so evaluating cells in file
  order with plain recursion goes N levels deep: the default size has
  N = 10,000, which overflows the default stack of many runtimes. **Evaluation must not depend on
  call-stack depth** proportional to chain length (use an explicit work list or a topological sort).

## Formula grammar

Spaces (` `) may appear between any two tokens and at the start or end of a formula. In EBNF
(`{ }` = zero or more, `[ ]` = optional):

```
formula    = compare
compare    = additive [ ( "<" | ">" | "<=" | ">=" | "=" | "<>" ) additive ]
additive   = term { ( "+" | "-" ) term }                 left-associative
term       = unary { ( "*" | "/" ) unary }               left-associative
unary      = "-" unary | power
power      = primary [ "^" unary ]                       right-associative
primary    = number | ref | function | "(" compare ")"
function   = name "(" arg { "," arg } ")"
arg        = ref ":" ref | compare                       a range only as a function argument
number     = [0-9]+ ( "." [0-9]+ )?                      no sign, no exponent
name       = SUM | AVG | MIN | MAX | IF | ROUND | ABS
```

Consequences worth spelling out: `-2^2` is `-(2^2)` = **-4**; `2^3^2` is `2^(3^2)` = **512**;
`2^-1` = 0.5; `-A1*0` is `(-A1)*0`. A comparison appears at most once per level (`1<2<3` does not
occur; `(1<2)+(3>2)` does). A range `B5:A1` means the same cells as `A1:B5` (take the minimum and
maximum column and row). A name followed by `(` is a function; letters followed by digits are a ref.

## Values and evaluation

A cell's value is a **number** (IEEE-754 double) or an **error**: `#CYCLE`, `#DIV/0` or `#NUM`.

**Cycles are decided first, from the formulas' text (statically):** cell X *depends on* cell Y if
Y is a defined cell that X's formula mentions as a ref or inside a range, **in any branch of an
`IF`**, taken or not. A formula cell gets `#CYCLE` if it is on a dependency cycle (a cell that
mentions itself counts) **or depends, directly or indirectly, on such a cell**. In other words: run
a topological sort (e.g. Kahn's algorithm) over the formula cells; every formula cell it cannot
order is `#CYCLE`. All other formula cells are evaluated, each after the cells it depends on.
Number cells are never errors.

Evaluating an expression:

* **number** literal → its double value (parse with the language's standard, correctly rounded
  decimal-to-double conversion).
* **ref** → the referenced cell's value (number or error); a ref to a cell that is **not in the
  file** is `0`.
* **Errors propagate**: an operator or function whose operand is an error returns that error.
  Operands are evaluated left to right and the **first** error found wins (`#DIV/0 + #NUM` →
  `#DIV/0`).
* `a + b`, `a - b`, `a * b`, `-a`: IEEE double arithmetic. `a / b`: `#DIV/0` if `b` is 0, else
  `a / b`.
* `a ^ b`: `pow(a, b)` from the language's maths library (`0^0` = 1).
* Any `+ - * / ^` result, and any function result, that is not finite (infinity or NaN) becomes
  `#NUM` (`(-2)^0.5`, `10^400`).
* Comparisons compare the two numbers exactly and give `1` (true) or `0` (false); `=` is equality,
  `<>` inequality.
* `SUM`, `AVG`, `MIN`, `MAX` take one or more arguments, each a range or an expression. Values are
  taken argument by argument, left to right; a range contributes its **defined** cells in row-major
  order (rows top to bottom, within a row columns left to right) and **skips cells not in the
  file**. The first error among them is the result.
  * `SUM` adds the values in that order, starting from `0`.
  * `AVG` = that sum / number of values; with no values: `#DIV/0`.
  * `MIN` / `MAX`: the smallest / largest value; with no values: `0`.
* `IF(c, a, b)`: evaluate `c`; if it is an error, that error; if `c` ≠ 0 evaluate and return `a`,
  otherwise evaluate and return `b`. **Only the chosen branch is evaluated**, so
  `IF(1, 2, 1/0)` is `2`. (Remember that cycles were already decided from the text.)
* `ABS(x)`: absolute value.
* `ROUND(x, n)`: half away from zero to `n` decimals. Let `k` = `n` truncated toward zero; if
  `|k| > 15` the result is `#NUM`. Let `m = 10^|k|` as an exact double (e.g. `1000.0`). If `k ≥ 0`:
  `r = floor(|x| × m + 0.5) / m`; else `r = floor(|x| / m + 0.5) × m`. The result is `r` with the
  sign of `x` (`-r` if `x < 0`). Do exactly these double operations in this order, so for example
  `ROUND(1.005, 2)` = 1 (because `1.005 × 100` = 100.49999999999999 in doubles) and
  `ROUND(-0.4, 0)` = -0, printed `0`.

## Output

Number formatting (C's `%.10g`, spelled out): `0` and `-0` print as `0`. Otherwise round the value
to 10 significant digits; let `X` be the decimal exponent of the rounded value (`1234.5` → 3). If
`-4 ≤ X < 10` print it in fixed notation with `9 − X` decimals, else in scientific notation
`d.ddddddddde±XX` (exponent sign always, at least two exponent digits); then remove trailing zeros
after the decimal point, and the point itself if nothing follows it. Examples: `0.3333333333`,
`1999`, `-4`, `1.23456789e+11`, `1.234e-05`, `-2.775557562e-17`. Errors print as their name.

```
cells=<number of cells>
formulas=<number of formula cells>
errors=<number of cells whose value is an error>
cycles=<number of #CYCLE cells>
cell <ref> <value>          for the cells at 0-based file position 0, 97, 194, ... (every 97th line)
col <letters> <sum> <errors>  for each column that has cells, in column order (A, B, ..., Z, AA, ...)
```

`<sum>` is the sum of the column's number values (errors skipped), added in ascending row order
starting from `0`; `<errors>` is the column's error count.

The harness compares numbers with a relative tolerance of 1e-9 (and an absolute one of 1e-6), so
other correct spellings of the same number (`1.5e3`) and last-digit differences from a different
`pow` are accepted; error names, counts and the line layout must match exactly.

## Edge cases in the data

Column `J` holds hand-written cases; the values the reference implementation gives:

| Cell | Formula | Value | Cell | Formula | Value |
|---|---|---|---|---|---|
| J1 | `=J1+1` | `#CYCLE` | J18 | `=-2^2` | `-4` |
| J2, J3 | `=J3*2`, `=J2+1` | `#CYCLE` | J19 | `=2^3^2` | `512` |
| J4–J6 | 3-cycle | `#CYCLE` | J20 | `=2^-1` | `0.5` |
| J7 | `=J4+10` | `#CYCLE` | J21 | `=ROUND(2.5,0)+ROUND(-2.5,0)+ROUND(1.005,2)*1000` | `1000` |
| J8 | `=IF(1,5,J2)` | `#CYCLE` (static) | J22 | `=ROUND(1234.5678,-2)` | `1200` |
| J9 | `=(-2)^0.5` | `#NUM` | J23 | `=(1<2)+(2<=2)+(3>2)+(3>=4)+(1=1)+(1<>1)` | `4` |
| J10 | `=10^400` | `#NUM` | J27 | `=1-0.9-0.1` | `-2.775557562e-17` |
| J11 | `=1/0` | `#DIV/0` | J29 | `=123456789012` | `1.23456789e+11` |
| J13 | `=IF(J11>0,1,2)` | `#DIV/0` | J30 | `=-J28*0` | `0` (negative zero) |
| J14 | `=IF(1,2,J11)` | `2` | J31 | `=ROUND(-0.4,0)` | `0` |
| J15 | `=SUM(J11:J14)` | `#DIV/0` | J32 | `=( 1 + 2 ) * 3` | `9` |
| J16 | `=AVG(Z1:Z5)` | `#DIV/0` | J35 | `=1/3` | `0.3333333333` |
| J17 | `=MIN(Z1:Z5)+MAX(Z1:Z5)+Z99` | `0` | J36 | `=0.00001234` | `1.234e-05` |
