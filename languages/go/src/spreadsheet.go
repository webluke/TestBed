// Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
//
// Approach: each formula is tokenised by a hand-written scanner and parsed by recursive descent
// into a small tree of *node values (the spec's grammar, one function per level). The cells a
// formula mentions (refs and range members, in every IF branch) are its static dependencies.
// Cells are evaluated in dependency order with Kahn's algorithm (an explicit queue, no recursion
// over cells), so the 10,000-long reference chain cannot overflow anything; formula cells the
// queue never reaches are on, or downstream of, a cycle and become #CYCLE. Recursion is used only
// inside one formula's tree, whose depth is bounded by the formula text.
//
// Go notes: a value is a small struct {num float64; err string} - err == "" means a number - so
// no interface boxing is needed. Number literals use strconv.ParseFloat (correctly rounded) and
// output uses strconv.FormatFloat(v, 'g', 10, 64), which follows C's %.10g rules (exponent at
// least two digits, trailing zeros removed). Converting a huge float to int is not defined in
// Go, so ROUND checks |n| > 15 on the truncated float before converting.
package main

import (
	"bufio"
	"errors"
	"fmt"
	"math"
	"os"
	"slices"
	"strconv"
	"strings"
)

const (
	errDiv0  = "#DIV/0"
	errNum   = "#NUM"
	errCycle = "#CYCLE"
)

type value struct {
	num float64
	err string // "" = a number
}

type cellKey struct{ col, row int }

// Node kinds.
const (
	kNum = iota
	kRef
	kRange
	kNeg
	kBin // op in node.op: + - * / ^ < > <= >= = <>
	kFn
)

type node struct {
	kind           int
	op             string // binary operator or function name
	num            float64
	c1, r1, c2, r2 int // ref uses c1/r1; range all four (normalised: c1<=c2, r1<=r2)
	kids           []*node
}

// ---- tokenizer ----

type token struct {
	kind     byte // 'n' number, 'r' ref, 'f' function name, 'o' operator, 0 end
	text     string
	num      float64
	col, row int
}

func colIndex(letters string) int {
	n := 0
	for i := 0; i < len(letters); i++ {
		n = n*26 + int(letters[i]-'A'+1)
	}
	return n
}

func isDigit(c byte) bool { return c >= '0' && c <= '9' }
func isUpper(c byte) bool { return c >= 'A' && c <= 'Z' }

func tokenize(s string) ([]token, error) {
	var toks []token
	i := 0
	for {
		for i < len(s) && s[i] == ' ' {
			i++
		}
		if i == len(s) {
			return toks, nil
		}
		c := s[i]
		switch {
		case isDigit(c):
			j := i
			for j < len(s) && isDigit(s[j]) {
				j++
			}
			if j+1 < len(s) && s[j] == '.' && isDigit(s[j+1]) {
				j++
				for j < len(s) && isDigit(s[j]) {
					j++
				}
			}
			v, err := strconv.ParseFloat(s[i:j], 64)
			if err != nil {
				return nil, err
			}
			toks = append(toks, token{kind: 'n', num: v})
			i = j
		case isUpper(c):
			j := i
			for j < len(s) && isUpper(s[j]) {
				j++
			}
			letters := s[i:j]
			if j < len(s) && isDigit(s[j]) { // letters + digits = a cell reference
				k := j
				for k < len(s) && isDigit(s[k]) {
					k++
				}
				row, _ := strconv.Atoi(s[j:k])
				toks = append(toks, token{kind: 'r', col: colIndex(letters), row: row})
				i = k
			} else {
				toks = append(toks, token{kind: 'f', text: letters})
				i = j
			}
		default:
			op := string(c)
			if i+1 < len(s) {
				if two := s[i : i+2]; two == "<>" || two == "<=" || two == ">=" {
					op = two
				}
			}
			if !strings.Contains("+-*/^(),:<>=", string(c)) {
				return nil, fmt.Errorf("bad character %q in formula %q", c, s)
			}
			toks = append(toks, token{kind: 'o', text: op})
			i += len(op)
		}
	}
}

// ---- recursive-descent parser ----

type parser struct {
	toks []token
	i    int
}

func (p *parser) peek() token {
	if p.i < len(p.toks) {
		return p.toks[p.i]
	}
	return token{}
}

// takeOp consumes the next token if it is one of the given operators.
func (p *parser) takeOp(ops ...string) (string, bool) {
	t := p.peek()
	if t.kind == 'o' && slices.Contains(ops, t.text) {
		p.i++
		return t.text, true
	}
	return "", false
}

func (p *parser) expect(op string) error {
	if _, ok := p.takeOp(op); !ok {
		return fmt.Errorf("expected %q", op)
	}
	return nil
}

func (p *parser) formula() (*node, error) {
	n, err := p.compare()
	if err == nil && p.i != len(p.toks) {
		err = errors.New("trailing tokens")
	}
	return n, err
}

func (p *parser) compare() (*node, error) {
	a, err := p.additive()
	if err != nil {
		return nil, err
	}
	if op, ok := p.takeOp("<", ">", "<=", ">=", "=", "<>"); ok {
		b, err := p.additive()
		if err != nil {
			return nil, err
		}
		return &node{kind: kBin, op: op, kids: []*node{a, b}}, nil
	}
	return a, nil
}

func (p *parser) additive() (*node, error) {
	a, err := p.term()
	for err == nil {
		op, ok := p.takeOp("+", "-")
		if !ok {
			break
		}
		var b *node
		if b, err = p.term(); err == nil {
			a = &node{kind: kBin, op: op, kids: []*node{a, b}}
		}
	}
	return a, err
}

func (p *parser) term() (*node, error) {
	a, err := p.unary()
	for err == nil {
		op, ok := p.takeOp("*", "/")
		if !ok {
			break
		}
		var b *node
		if b, err = p.unary(); err == nil {
			a = &node{kind: kBin, op: op, kids: []*node{a, b}}
		}
	}
	return a, err
}

func (p *parser) unary() (*node, error) {
	if _, ok := p.takeOp("-"); ok {
		x, err := p.unary()
		return &node{kind: kNeg, kids: []*node{x}}, err
	}
	return p.power()
}

func (p *parser) power() (*node, error) {
	base, err := p.primary()
	if err != nil {
		return nil, err
	}
	if _, ok := p.takeOp("^"); ok {
		exp, err := p.unary() // right-associative; the exponent may be negated
		return &node{kind: kBin, op: "^", kids: []*node{base, exp}}, err
	}
	return base, nil
}

func (p *parser) primary() (*node, error) {
	t := p.peek()
	p.i++
	switch {
	case t.kind == 'n':
		return &node{kind: kNum, num: t.num}, nil
	case t.kind == 'r':
		return &node{kind: kRef, c1: t.col, r1: t.row}, nil
	case t.kind == 'f':
		if err := p.expect("("); err != nil {
			return nil, err
		}
		fn := &node{kind: kFn, op: t.text}
		for {
			a, err := p.argument()
			if err != nil {
				return nil, err
			}
			fn.kids = append(fn.kids, a)
			if _, ok := p.takeOp(","); !ok {
				break
			}
		}
		return fn, p.expect(")")
	case t.kind == 'o' && t.text == "(":
		n, err := p.compare()
		if err != nil {
			return nil, err
		}
		return n, p.expect(")")
	}
	return nil, fmt.Errorf("unexpected token %+v", t)
}

func (p *parser) argument() (*node, error) {
	t := p.peek()
	if t.kind == 'r' && p.i+2 < len(p.toks) && p.toks[p.i+1].kind == 'o' && p.toks[p.i+1].text == ":" {
		end := p.toks[p.i+2]
		p.i += 3
		return &node{kind: kRange,
			c1: min(t.col, end.col), r1: min(t.row, end.row),
			c2: max(t.col, end.col), r2: max(t.row, end.row)}, nil
	}
	return p.compare()
}

// ---- the sheet ----

type sheet struct {
	index  map[cellKey]int
	values []value
	done   []bool // value is final (numbers from the start, formulas once evaluated)
}

// rangeCells appends the defined cells of a range in row-major order.
func (s *sheet) rangeCells(n *node, out []int) []int {
	for r := n.r1; r <= n.r2; r++ {
		for c := n.c1; c <= n.c2; c++ {
			if j, ok := s.index[cellKey{c, r}]; ok {
				out = append(out, j)
			}
		}
	}
	return out
}

// collect adds every defined cell the formula mentions to deps (IF branches included).
func (s *sheet) collect(n *node, deps []int) []int {
	switch n.kind {
	case kRef:
		if j, ok := s.index[cellKey{n.c1, n.r1}]; ok {
			deps = append(deps, j)
		}
	case kRange:
		deps = s.rangeCells(n, deps)
	default:
		for _, k := range n.kids {
			deps = s.collect(k, deps)
		}
	}
	return deps
}

func num(v float64) value { return value{num: v} }

// finite turns infinities and NaN into #NUM.
func finite(v float64) value {
	if math.IsInf(v, 0) || math.IsNaN(v) {
		return value{err: errNum}
	}
	return num(v)
}

func (s *sheet) eval(n *node) value {
	switch n.kind {
	case kNum:
		return num(n.num)
	case kRef:
		if j, ok := s.index[cellKey{n.c1, n.r1}]; ok {
			return s.values[j]
		}
		return num(0)
	case kNeg:
		x := s.eval(n.kids[0])
		if x.err != "" {
			return x
		}
		return num(-x.num)
	case kFn:
		return s.call(n)
	}
	a := s.eval(n.kids[0])
	if a.err != "" {
		return a
	}
	b := s.eval(n.kids[1])
	if b.err != "" {
		return b
	}
	x, y := a.num, b.num
	switch n.op {
	case "+":
		return finite(x + y)
	case "-":
		return finite(x - y)
	case "*":
		return finite(x * y)
	case "/":
		if y == 0 {
			return value{err: errDiv0}
		}
		return finite(x / y)
	case "^":
		return finite(math.Pow(x, y))
	}
	var r bool
	switch n.op {
	case "<":
		r = x < y
	case ">":
		r = x > y
	case "<=":
		r = x <= y
	case ">=":
		r = x >= y
	case "=":
		r = x == y
	case "<>":
		r = x != y
	}
	if r {
		return num(1)
	}
	return num(0)
}

// argValues collects the numbers of SUM/AVG/MIN/MAX arguments, or returns the first error.
func (s *sheet) argValues(args []*node) ([]float64, string) {
	var out []float64
	var cells []int
	for _, a := range args {
		if a.kind == kRange {
			cells = s.rangeCells(a, cells[:0])
			for _, j := range cells {
				v := s.values[j]
				if v.err != "" {
					return nil, v.err
				}
				out = append(out, v.num)
			}
		} else {
			v := s.eval(a)
			if v.err != "" {
				return nil, v.err
			}
			out = append(out, v.num)
		}
	}
	return out, ""
}

func (s *sheet) call(n *node) value {
	args := n.kids
	switch n.op {
	case "IF":
		c := s.eval(args[0])
		if c.err != "" {
			return c
		}
		if c.num != 0 {
			return s.eval(args[1])
		}
		return s.eval(args[2])
	case "ABS":
		x := s.eval(args[0])
		if x.err != "" {
			return x
		}
		return num(math.Abs(x.num))
	case "ROUND":
		x := s.eval(args[0])
		if x.err != "" {
			return x
		}
		d := s.eval(args[1])
		if d.err != "" {
			return d
		}
		kf := math.Trunc(d.num)
		if math.Abs(kf) > 15 {
			return value{err: errNum}
		}
		k := int(kf)
		m := math.Pow(10, float64(max(k, -k))) // exact for 10^0 .. 10^15
		var r float64
		if k >= 0 {
			t := math.Abs(x.num)*m + 0.5
			if math.IsInf(t, 0) {
				return value{err: errNum}
			}
			r = math.Floor(t) / m
		} else {
			r = math.Floor(math.Abs(x.num)/m+0.5) * m
		}
		if x.num < 0 {
			r = -r
		}
		return finite(r)
	}
	vs, e := s.argValues(args)
	if e != "" {
		return value{err: e}
	}
	switch n.op {
	case "SUM", "AVG":
		sum := 0.0
		for _, v := range vs {
			sum += v
		}
		if n.op == "AVG" {
			if len(vs) == 0 {
				return value{err: errDiv0}
			}
			sum /= float64(len(vs))
		}
		return finite(sum)
	case "MIN", "MAX":
		if len(vs) == 0 {
			return num(0)
		}
		if n.op == "MIN" {
			return num(slices.Min(vs))
		}
		return num(slices.Max(vs))
	}
	return value{err: errNum} // unknown function: the grammar has none
}

func format(v value) string {
	if v.err != "" {
		return v.err
	}
	if v.num == 0 {
		return "0" // also -0
	}
	return strconv.FormatFloat(v.num, 'g', 10, 64)
}

func run(path string) error {
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()

	var refs, raw []string
	var keys []cellKey
	index := map[cellKey]int{}
	sc := bufio.NewScanner(bufio.NewReaderSize(f, 1<<16))
	for sc.Scan() {
		ref, content, ok := strings.Cut(sc.Text(), "=")
		if !ok {
			return fmt.Errorf("bad line %q", sc.Text())
		}
		split := strings.IndexFunc(ref, func(r rune) bool { return r < 'A' || r > 'Z' })
		row, err := strconv.Atoi(ref[split:])
		if err != nil || split <= 0 {
			return fmt.Errorf("bad ref %q", ref)
		}
		key := cellKey{colIndex(ref[:split]), row}
		index[key] = len(refs)
		refs = append(refs, ref)
		keys = append(keys, key)
		raw = append(raw, content)
	}
	if err := sc.Err(); err != nil {
		return err
	}

	n := len(refs)
	s := &sheet{index: index, values: make([]value, n), done: make([]bool, n)}
	asts := make([]*node, n)
	formulas := 0
	for i, content := range raw {
		if formula, ok := strings.CutPrefix(content, "="); ok {
			formulas++
			toks, err := tokenize(formula)
			if err != nil {
				return err
			}
			p := &parser{toks: toks}
			if asts[i], err = p.formula(); err != nil {
				return fmt.Errorf("%s: %w", refs[i], err)
			}
		} else {
			v, err := strconv.ParseFloat(content, 64)
			if err != nil {
				return err
			}
			s.values[i] = num(v)
			s.done[i] = true
		}
	}

	// Kahn's algorithm over the formula cells; number cells are ready from the start.
	waiting := make([]int, n)
	users := make([][]int, n)
	var deps []int
	for i, ast := range asts {
		if ast == nil {
			continue
		}
		deps = s.collect(ast, deps[:0])
		slices.Sort(deps)
		deps = slices.Compact(deps) // a cell mentioned twice is still one dependency
		for _, j := range deps {
			if asts[j] != nil {
				waiting[i]++
				users[j] = append(users[j], i)
			}
		}
	}
	queue := make([]int, 0, n)
	for i, ast := range asts {
		if ast != nil && waiting[i] == 0 {
			queue = append(queue, i)
		}
	}
	for head := 0; head < len(queue); head++ {
		i := queue[head]
		s.values[i] = s.eval(asts[i])
		s.done[i] = true
		for _, u := range users[i] {
			waiting[u]--
			if waiting[u] == 0 {
				queue = append(queue, u)
			}
		}
	}
	cycles, errs := 0, 0
	for i := range n {
		if !s.done[i] {
			s.values[i] = value{err: errCycle}
			cycles++
		}
		if s.values[i].err != "" {
			errs++
		}
	}

	w := bufio.NewWriter(os.Stdout)
	defer w.Flush()
	fmt.Fprintf(w, "cells=%d\nformulas=%d\nerrors=%d\ncycles=%d\n", n, formulas, errs, cycles)
	for i := 0; i < n; i += 97 {
		fmt.Fprintf(w, "cell %s %s\n", refs[i], format(s.values[i]))
	}
	// Columns in column order, each summed in ascending row order.
	order := make([]int, n)
	for i := range order {
		order[i] = i
	}
	slices.SortFunc(order, func(a, b int) int {
		if keys[a].col != keys[b].col {
			return keys[a].col - keys[b].col
		}
		return keys[a].row - keys[b].row
	})
	for start := 0; start < n; {
		col := keys[order[start]].col
		sum, colErrs := 0.0, 0
		end := start
		for ; end < n && keys[order[end]].col == col; end++ {
			v := s.values[order[end]]
			if v.err != "" {
				colErrs++
			} else {
				sum += v.num
			}
		}
		ref := refs[order[start]]
		letters := ref[:strings.IndexFunc(ref, func(r rune) bool { return r < 'A' || r > 'Z' })]
		fmt.Fprintf(w, "col %s %s %d\n", letters, format(num(sum)), colErrs)
		start = end
	}
	return nil
}

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: spreadsheet sheet-path")
		os.Exit(2)
	}
	if err := run(os.Args[1]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
