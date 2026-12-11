<?php
// Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
//
// Formulas are tokenised with one PCRE expression (preg_match_all) and parsed by recursive
// descent into nested arrays: ['n', value], ['ref', key], ['range', c1, r1, c2, r2], ['neg', x],
// ['bin', op, a, b], ['fn', name, args]. The cells a formula mentions (refs and range members, in
// every IF branch) are its static dependencies. Cells are evaluated in dependency order with
// Kahn's algorithm: an explicit queue, no recursion over cells, so the 10,000-long reference
// chain in the input never nests calls. Formula cells the queue never reaches are on, or
// downstream of, a cycle and become #CYCLE.
//
// PHP notes: values are floats or one of the error strings '#CYCLE', '#DIV/0', '#NUM'
// (is_string() tells them apart). Number literals use PHP's (float) cast (zend_strtod, correctly
// rounded); `^` is the ** operator on floats. Dividing a float by 0.0 throws DivisionByZeroError
// in PHP 8, so the zero divisor is checked first, as the spec requires anyway. A cell is
// addressed by the int key col * 2^26 + row. Output: C's %.10g built from sprintf('%.9e') (which
// gives the rounded mantissa and the exponent) and sprintf('%.NF').
declare(strict_types=1);

const DIV0 = '#DIV/0';
const NUM = '#NUM';
const CYCLE = '#CYCLE';
const ROWS = 67108864; // 2^26: key = col * ROWS + row
const TOKEN = '~\G *(?:(\d+(?:\.\d+)?)|([A-Z]+)(\d+)|([A-Z]+)(?= *\()|(<>|<=|>=|[-+*/^(),:<>=]))~';

function col_index(string $letters): int
{
    $n = 0;
    for ($i = 0, $len = strlen($letters); $i < $len; $i++) {
        $n = $n * 26 + ord($letters[$i]) - 64;
    }
    return $n;
}

/** Recursive descent over the token list (tokens: ['n', v], ['ref', col, row], ['fn', name], ['op', op]). */
final class Parser
{
    private array $toks = [];
    private int $i = 0;

    public function __construct(string $text)
    {
        // One preg_match_all() call per formula; \G makes every token start where the previous
        // one ended, so the matched lengths must add up to the whole text.
        $text = rtrim($text, ' ');
        $count = preg_match_all(TOKEN, $text, $all, PREG_SET_ORDER);
        $covered = 0;
        foreach ($all as $m) {
            $covered += strlen($m[0]);
            if (($m[1] ?? '') !== '') {
                $this->toks[] = ['n', (float) $m[1]];
            } elseif (($m[2] ?? '') !== '') {
                $this->toks[] = ['ref', col_index($m[2]), (int) $m[3]];
            } elseif (($m[4] ?? '') !== '') {
                $this->toks[] = ['fn', $m[4]];
            } else {
                $this->toks[] = ['op', $m[5]];
            }
        }
        if ($count === false || $covered !== strlen($text)) {
            throw new RuntimeException("bad formula: $text");
        }
    }

    private function takeOp(string ...$ops): ?string
    {
        $t = $this->toks[$this->i] ?? null;
        if ($t !== null && $t[0] === 'op' && in_array($t[1], $ops, true)) {
            $this->i++;
            return $t[1];
        }
        return null;
    }

    private function expect(string $op): void
    {
        if ($this->takeOp($op) === null) {
            throw new RuntimeException("expected $op");
        }
    }

    public function formula(): array
    {
        $node = $this->compare();
        if ($this->i !== count($this->toks)) {
            throw new RuntimeException('trailing tokens');
        }
        return $node;
    }

    private function compare(): array
    {
        $a = $this->additive();
        $op = $this->takeOp('<', '>', '<=', '>=', '=', '<>');
        return $op === null ? $a : ['bin', $op, $a, $this->additive()];
    }

    private function additive(): array
    {
        $a = $this->term();
        while (($op = $this->takeOp('+', '-')) !== null) {
            $a = ['bin', $op, $a, $this->term()];
        }
        return $a;
    }

    private function term(): array
    {
        $a = $this->unary();
        while (($op = $this->takeOp('*', '/')) !== null) {
            $a = ['bin', $op, $a, $this->unary()];
        }
        return $a;
    }

    private function unary(): array
    {
        return $this->takeOp('-') !== null ? ['neg', $this->unary()] : $this->power();
    }

    private function power(): array
    {
        $base = $this->primary();
        // right-associative; the exponent may be negated
        return $this->takeOp('^') !== null ? ['bin', '^', $base, $this->unary()] : $base;
    }

    private function primary(): array
    {
        $t = $this->toks[$this->i++] ?? throw new RuntimeException('unexpected end of formula');
        switch ($t[0]) {
            case 'n':
                return $t;
            case 'ref':
                return ['ref', $t[1] * ROWS + $t[2]];
            case 'fn':
                $this->expect('(');
                $args = [$this->argument()];
                while ($this->takeOp(',') !== null) {
                    $args[] = $this->argument();
                }
                $this->expect(')');
                return ['fn', $t[1], $args];
        }
        if ($t[1] === '(') {
            $node = $this->compare();
            $this->expect(')');
            return $node;
        }
        throw new RuntimeException("unexpected token {$t[1]}");
    }

    private function argument(): array
    {
        $t = $this->toks[$this->i] ?? null;
        $colon = $this->toks[$this->i + 1] ?? null;
        $end = $this->toks[$this->i + 2] ?? null;
        if ($t !== null && $t[0] === 'ref' && $colon === ['op', ':'] && $end !== null && $end[0] === 'ref') {
            $this->i += 3;
            return ['range', min($t[1], $end[1]), min($t[2], $end[2]), max($t[1], $end[1]), max($t[2], $end[2])];
        }
        return $this->compare();
    }
}

/** C's %.10g, spelled out by the spec; -0 and 0 print as "0". */
function fmt(float|string $v): string
{
    if (is_string($v)) {
        return $v;
    }
    if ($v == 0) {
        return '0';
    }
    $e = sprintf('%.9e', $v);                    // e.g. "1.234000000e-5": rounded to 10 digits
    $ePos = strpos($e, 'e');
    $x = (int) substr($e, $ePos + 1);
    $strip = fn (string $s): string => str_contains($s, '.') ? rtrim(rtrim($s, '0'), '.') : $s;
    if ($x < -4 || $x >= 10) {
        return $strip(substr($e, 0, $ePos)) . 'e' . ($x < 0 ? '-' : '+') . str_pad((string) abs($x), 2, '0', STR_PAD_LEFT);
    }
    return $strip(sprintf('%.' . (9 - $x) . 'F', $v));
}

final class Sheet
{
    /** @var array<int, int> key => cell number */
    public array $index = [];
    /** @var list<float|string|null> */
    public array $values = [];

    /** @return list<int> the defined cells of a range, row-major */
    public function rangeCells(array $node): array
    {
        [, $c1, $r1, $c2, $r2] = $node;
        $out = [];
        for ($r = $r1; $r <= $r2; $r++) {
            for ($c = $c1; $c <= $c2; $c++) {
                $j = $this->index[$c * ROWS + $r] ?? null;
                if ($j !== null) {
                    $out[] = $j;
                }
            }
        }
        return $out;
    }

    /** Adds every defined cell the expression mentions (in any IF branch) to $into (as keys). */
    public function collect(array $node, array &$into): void
    {
        switch ($node[0]) {
            case 'n':
                return;
            case 'ref':
                if (isset($this->index[$node[1]])) {
                    $into[$this->index[$node[1]]] = true;
                }
                return;
            case 'range':
                foreach ($this->rangeCells($node) as $j) {
                    $into[$j] = true;
                }
                return;
            case 'neg':
                $this->collect($node[1], $into);
                return;
            case 'bin':
                $this->collect($node[2], $into);
                $this->collect($node[3], $into);
                return;
            case 'fn':
                foreach ($node[2] as $a) {
                    $this->collect($a, $into);
                }
        }
    }

    public function ev(array $node): float|string
    {
        switch ($node[0]) {
            case 'n':
                return $node[1];
            case 'ref':
                $j = $this->index[$node[1]] ?? null;
                return $j === null ? 0.0 : $this->values[$j];
            case 'neg':
                $x = $this->ev($node[1]);
                return is_string($x) ? $x : -$x;
            case 'fn':
                return $this->call($node[1], $node[2]);
        }
        $a = $this->ev($node[2]);
        if (is_string($a)) {
            return $a;
        }
        $b = $this->ev($node[3]);
        if (is_string($b)) {
            return $b;
        }
        switch ($node[1]) {
            case '+': $r = $a + $b; break;
            case '-': $r = $a - $b; break;
            case '*': $r = $a * $b; break;
            case '/':
                if ($b == 0) {
                    return DIV0;
                }
                $r = $a / $b;
                break;
            case '^': $r = $a ** $b; break;
            case '<': return $a < $b ? 1.0 : 0.0;
            case '>': return $a > $b ? 1.0 : 0.0;
            case '<=': return $a <= $b ? 1.0 : 0.0;
            case '>=': return $a >= $b ? 1.0 : 0.0;
            case '=': return $a == $b ? 1.0 : 0.0;
            default: return $a != $b ? 1.0 : 0.0; // '<>'
        }
        return is_finite($r) ? $r : NUM;
    }

    /** @return list<float>|string the numbers of SUM/AVG/MIN/MAX arguments, or the first error */
    private function argValues(array $args): array|string
    {
        $out = [];
        foreach ($args as $a) {
            if ($a[0] === 'range') {
                foreach ($this->rangeCells($a) as $j) {
                    $v = $this->values[$j];
                    if (is_string($v)) {
                        return $v;
                    }
                    $out[] = $v;
                }
            } else {
                $v = $this->ev($a);
                if (is_string($v)) {
                    return $v;
                }
                $out[] = $v;
            }
        }
        return $out;
    }

    private function call(string $name, array $args): float|string
    {
        switch ($name) {
            case 'IF':
                $c = $this->ev($args[0]);
                if (is_string($c)) {
                    return $c;
                }
                return $c != 0 ? $this->ev($args[1]) : $this->ev($args[2]);
            case 'ABS':
                $x = $this->ev($args[0]);
                return is_string($x) ? $x : abs($x);
            case 'ROUND':
                $x = $this->ev($args[0]);
                if (is_string($x)) {
                    return $x;
                }
                $d = $this->ev($args[1]);
                if (is_string($d)) {
                    return $d;
                }
                if (!(abs($d) < 16)) {              // |trunc(d)| > 15 (also catches NaN)
                    return NUM;
                }
                $k = (int) $d;                      // truncates toward zero
                $m = (float) (10 ** abs($k));       // exact
                $t = $k >= 0 ? abs($x) * $m + 0.5 : abs($x) / $m + 0.5;
                if (!is_finite($t)) {
                    return NUM;
                }
                $r = $k >= 0 ? floor($t) / $m : floor($t) * $m;
                return $x < 0 ? -$r : $r;
        }
        $vs = $this->argValues($args);
        if (is_string($vs)) {
            return $vs;
        }
        if ($name === 'SUM' || $name === 'AVG') {
            $s = 0.0;
            foreach ($vs as $v) {
                $s += $v;
            }
            if ($name === 'AVG') {
                if (!$vs) {
                    return DIV0;
                }
                $s /= count($vs);
            }
            return is_finite($s) ? $s : NUM;
        }
        if (!$vs) {
            return 0.0;
        }
        return $name === 'MIN' ? min($vs) : max($vs);
    }
}

function main(string $path): void
{
    $sheet = new Sheet();
    $refs = $cols = $rows = $raw = [];
    $in = fopen($path, 'rb');
    while (($line = fgets($in)) !== false) {
        $line = rtrim($line, "\n");
        $eq = strpos($line, '=');
        $ref = substr($line, 0, $eq);
        $d = strspn($ref, 'ABCDEFGHIJKLMNOPQRSTUVWXYZ');
        $col = col_index(substr($ref, 0, $d));
        $row = (int) substr($ref, $d);
        $sheet->index[$col * ROWS + $row] = count($refs);
        $refs[] = $ref;
        $cols[] = $col;
        $rows[] = $row;
        $raw[] = substr($line, $eq + 1);
    }
    fclose($in);
    $n = count($refs);

    $values = array_fill(0, $n, null);
    $ast = array_fill(0, $n, null);
    $formulas = 0;
    $waiting = array_fill(0, $n, 0);
    $users = array_fill(0, $n, []);
    $isFormula = [];
    for ($i = 0; $i < $n; $i++) {
        if (($raw[$i][0] ?? '') === '=') {
            $isFormula[$i] = true;
        }
    }
    for ($i = 0; $i < $n; $i++) {
        if (!isset($isFormula[$i])) {
            $values[$i] = (float) $raw[$i];
            continue;
        }
        $formulas++;
        $ast[$i] = (new Parser(substr($raw[$i], 1)))->formula();
        $deps = [];
        $sheet->collect($ast[$i], $deps);
        foreach ($deps as $j => $_) {
            if (isset($isFormula[$j])) {           // number cells are ready from the start
                $waiting[$i]++;
                $users[$j][] = $i;
            }
        }
    }
    $sheet->values = $values;

    // Kahn's algorithm over the formula cells.
    $queue = [];
    for ($i = 0; $i < $n; $i++) {
        if (isset($isFormula[$i]) && $waiting[$i] === 0) {
            $queue[] = $i;
        }
    }
    for ($head = 0; $head < count($queue); $head++) {
        $i = $queue[$head];
        $sheet->values[$i] = $sheet->ev($ast[$i]);
        foreach ($users[$i] as $u) {
            if (--$waiting[$u] === 0) {
                $queue[] = $u;
            }
        }
    }
    $values = $sheet->values;
    $cycles = $errors = 0;
    for ($i = 0; $i < $n; $i++) {
        if ($values[$i] === null) {
            $values[$i] = CYCLE;
            $cycles++;
        }
        if (is_string($values[$i])) {
            $errors++;
        }
    }

    $out = ["cells=$n", "formulas=$formulas", "errors=$errors", "cycles=$cycles"];
    for ($i = 0; $i < $n; $i += 97) {
        $out[] = "cell {$refs[$i]} " . fmt($values[$i]);
    }
    $byCol = [];   // col => [row => cell]
    for ($i = 0; $i < $n; $i++) {
        $byCol[$cols[$i]][$rows[$i]] = $i;
    }
    ksort($byCol);
    foreach ($byCol as $cells) {
        ksort($cells);
        $s = 0.0;
        $errs = 0;
        foreach ($cells as $i) {
            if (is_string($values[$i])) {
                $errs++;
            } else {
                $s += $values[$i];
            }
        }
        $first = $refs[reset($cells)];
        $out[] = 'col ' . substr($first, 0, strspn($first, 'ABCDEFGHIJKLMNOPQRSTUVWXYZ')) . ' ' . fmt($s) . " $errs";
    }
    echo implode("\n", $out), "\n";
}

main($argv[1]);
