//! Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
//!
//! Approach: each formula is tokenised by hand and parsed by recursive descent (one function per
//! grammar rule) into a `Node` tree; refs are resolved to cell indices once all cells are known.
//! Cycles are decided statically: every formula's dependencies (refs and range cells, in all IF
//! branches) are collected, and Kahn's algorithm orders the formula cells with an explicit queue,
//! so the 10,000-cell chain needs no deep recursion. Cells the queue never reaches are on, or
//! downstream of, a cycle and become #CYCLE. Evaluating one formula is recursive over its own
//! (shallow) tree only.
//!
//! Values are `Result<f64, Error>`, so `?` gives the spec's "first error wins" propagation for
//! free. Numbers are printed like C's `%.10g`, built from Rust's `{:e}` formatting (std has no
//! `%g`): round to 10 significant digits, pick fixed or scientific by the exponent, strip zeros.
//!
//! Rust notes: std only, no `unsafe`. `str::parse::<f64>` is correctly rounded; `f64::powf` is
//! the maths library's pow.

use std::collections::{HashMap, VecDeque};
use std::env;
use std::fs;
use std::io::{self, BufWriter, Write};

#[derive(Clone, Copy, PartialEq, Debug)]
enum Error {
    Cycle,
    Div0,
    Num,
}

impl Error {
    fn name(self) -> &'static str {
        match self {
            Error::Cycle => "#CYCLE",
            Error::Div0 => "#DIV/0",
            Error::Num => "#NUM",
        }
    }
}

type Value = Result<f64, Error>;

#[derive(Clone, Copy, PartialEq, Debug)]
enum Op {
    Add,
    Sub,
    Mul,
    Div,
    Pow,
    Lt,
    Gt,
    Le,
    Ge,
    Eq,
    Ne,
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum Func {
    Sum,
    Avg,
    Min,
    Max,
    If,
    Round,
    Abs,
}

#[derive(Debug)]
enum Node {
    Num(f64),
    /// A cell reference: the cell's index, or None if it is not in the file (value 0).
    Ref(Option<usize>),
    /// A range as the indices of its defined cells, in row-major order.
    Range(Vec<usize>),
    Neg(Box<Node>),
    Bin(Op, Box<Node>, Box<Node>),
    Call(Func, Vec<Node>),
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum Token {
    Num(f64),
    Ref(u32, u32), // column, row
    Name(Func),
    Op(Op),
    LParen,
    RParen,
    Comma,
    Colon,
}

/// "AB" -> 28
fn col_index(letters: &[u8]) -> u32 {
    letters.iter().fold(0, |n, &c| n * 26 + u32::from(c - b'A' + 1))
}

/// Splits a ref like "AB12" into (column, row).
fn parse_ref(text: &[u8]) -> Option<(u32, u32)> {
    let split = text.iter().position(|c| !c.is_ascii_uppercase())?;
    let (letters, digits) = text.split_at(split);
    if letters.is_empty() || digits.is_empty() || !digits.iter().all(u8::is_ascii_digit) {
        return None;
    }
    Some((col_index(letters), std::str::from_utf8(digits).ok()?.parse().ok()?))
}

fn tokenize(text: &str) -> Result<Vec<Token>, String> {
    let s = text.as_bytes();
    let mut out = Vec::new();
    let mut i = 0;
    while i < s.len() {
        let c = s[i];
        let start = i;
        if c == b' ' {
            i += 1;
        } else if c.is_ascii_digit() {
            while i < s.len() && s[i].is_ascii_digit() {
                i += 1;
            }
            if i + 1 < s.len() && s[i] == b'.' && s[i + 1].is_ascii_digit() {
                i += 1;
                while i < s.len() && s[i].is_ascii_digit() {
                    i += 1;
                }
            }
            out.push(Token::Num(text[start..i].parse().map_err(|_| format!("bad number in {text}"))?));
        } else if c.is_ascii_uppercase() {
            while i < s.len() && s[i].is_ascii_uppercase() {
                i += 1;
            }
            let letters = &text[start..i];
            if i < s.len() && s[i].is_ascii_digit() {
                while i < s.len() && s[i].is_ascii_digit() {
                    i += 1;
                }
                let (col, row) = parse_ref(&s[start..i]).ok_or_else(|| format!("bad ref in {text}"))?;
                out.push(Token::Ref(col, row));
            } else {
                let f = match letters {
                    "SUM" => Func::Sum,
                    "AVG" => Func::Avg,
                    "MIN" => Func::Min,
                    "MAX" => Func::Max,
                    "IF" => Func::If,
                    "ROUND" => Func::Round,
                    "ABS" => Func::Abs,
                    _ => return Err(format!("unknown name {letters} in {text}")),
                };
                out.push(Token::Name(f));
            }
        } else {
            let two = if i + 1 < s.len() { &s[i..i + 2] } else { &s[i..i + 1] };
            let (tok, len) = match (c, two) {
                (_, b"<=") => (Token::Op(Op::Le), 2),
                (_, b">=") => (Token::Op(Op::Ge), 2),
                (_, b"<>") => (Token::Op(Op::Ne), 2),
                (b'<', _) => (Token::Op(Op::Lt), 1),
                (b'>', _) => (Token::Op(Op::Gt), 1),
                (b'=', _) => (Token::Op(Op::Eq), 1),
                (b'+', _) => (Token::Op(Op::Add), 1),
                (b'-', _) => (Token::Op(Op::Sub), 1),
                (b'*', _) => (Token::Op(Op::Mul), 1),
                (b'/', _) => (Token::Op(Op::Div), 1),
                (b'^', _) => (Token::Op(Op::Pow), 1),
                (b'(', _) => (Token::LParen, 1),
                (b')', _) => (Token::RParen, 1),
                (b',', _) => (Token::Comma, 1),
                (b':', _) => (Token::Colon, 1),
                _ => return Err(format!("unexpected character in {text}")),
            };
            out.push(tok);
            i += len;
        }
    }
    Ok(out)
}

/// Recursive-descent parser over the tokens of one formula; one method per grammar rule.
struct Parser<'a> {
    toks: Vec<Token>,
    i: usize,
    index: &'a HashMap<(u32, u32), usize>,
}

impl Parser<'_> {
    fn peek(&self) -> Option<Token> {
        self.toks.get(self.i).copied()
    }

    fn take(&mut self, t: Token) -> bool {
        if self.peek() == Some(t) {
            self.i += 1;
            true
        } else {
            false
        }
    }

    fn expect(&mut self, t: Token) -> Result<(), String> {
        if self.take(t) { Ok(()) } else { Err(format!("expected {t:?}")) }
    }

    fn take_op(&mut self, ops: &[Op]) -> Option<Op> {
        match self.peek() {
            Some(Token::Op(op)) if ops.contains(&op) => {
                self.i += 1;
                Some(op)
            }
            _ => None,
        }
    }

    fn formula(&mut self) -> Result<Node, String> {
        let node = self.compare()?;
        if self.i != self.toks.len() {
            return Err("trailing tokens".into());
        }
        Ok(node)
    }

    fn compare(&mut self) -> Result<Node, String> {
        let a = self.additive()?;
        match self.take_op(&[Op::Lt, Op::Gt, Op::Le, Op::Ge, Op::Eq, Op::Ne]) {
            Some(op) => Ok(Node::Bin(op, Box::new(a), Box::new(self.additive()?))),
            None => Ok(a),
        }
    }

    fn additive(&mut self) -> Result<Node, String> {
        let mut a = self.term()?;
        while let Some(op) = self.take_op(&[Op::Add, Op::Sub]) {
            a = Node::Bin(op, Box::new(a), Box::new(self.term()?));
        }
        Ok(a)
    }

    fn term(&mut self) -> Result<Node, String> {
        let mut a = self.unary()?;
        while let Some(op) = self.take_op(&[Op::Mul, Op::Div]) {
            a = Node::Bin(op, Box::new(a), Box::new(self.unary()?));
        }
        Ok(a)
    }

    fn unary(&mut self) -> Result<Node, String> {
        if self.take_op(&[Op::Sub]).is_some() {
            return Ok(Node::Neg(Box::new(self.unary()?)));
        }
        self.power()
    }

    fn power(&mut self) -> Result<Node, String> {
        let base = self.primary()?;
        if self.take_op(&[Op::Pow]).is_some() {
            // right-associative, and the exponent may be negated: 2^-1
            return Ok(Node::Bin(Op::Pow, Box::new(base), Box::new(self.unary()?)));
        }
        Ok(base)
    }

    fn primary(&mut self) -> Result<Node, String> {
        let t = self.peek().ok_or("unexpected end of formula")?;
        self.i += 1;
        match t {
            Token::Num(v) => Ok(Node::Num(v)),
            Token::Ref(c, r) => Ok(Node::Ref(self.index.get(&(c, r)).copied())),
            Token::Name(f) => {
                self.expect(Token::LParen)?;
                let mut args = vec![self.argument()?];
                while self.take(Token::Comma) {
                    args.push(self.argument()?);
                }
                self.expect(Token::RParen)?;
                Ok(Node::Call(f, args))
            }
            Token::LParen => {
                let node = self.compare()?;
                self.expect(Token::RParen)?;
                Ok(node)
            }
            other => Err(format!("unexpected token {other:?}")),
        }
    }

    /// `ref ":" ref | compare`; a range becomes the list of its defined cells, row-major.
    fn argument(&mut self) -> Result<Node, String> {
        if let (Some(Token::Ref(c1, r1)), Some(Token::Colon), Some(Token::Ref(c2, r2))) =
            (self.peek(), self.toks.get(self.i + 1).copied(), self.toks.get(self.i + 2).copied())
        {
            self.i += 3;
            let mut cells = Vec::new();
            for r in r1.min(r2)..=r1.max(r2) {
                for c in c1.min(c2)..=c1.max(c2) {
                    if let Some(&j) = self.index.get(&(c, r)) {
                        cells.push(j);
                    }
                }
            }
            return Ok(Node::Range(cells));
        }
        self.compare()
    }
}

/// Adds the cells a formula mentions (refs and ranges, in every branch) to `into`.
fn collect(node: &Node, into: &mut Vec<usize>) {
    match node {
        Node::Num(_) | Node::Ref(None) => {}
        Node::Ref(Some(j)) => into.push(*j),
        Node::Range(cells) => into.extend_from_slice(cells),
        Node::Neg(x) => collect(x, into),
        Node::Bin(_, a, b) => {
            collect(a, into);
            collect(b, into);
        }
        Node::Call(_, args) => args.iter().for_each(|a| collect(a, into)),
    }
}

fn finite(r: f64) -> Value {
    if r.is_finite() { Ok(r) } else { Err(Error::Num) }
}

/// 10^k for k = 0..15, each an exact double.
const POW10: [f64; 16] = [1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15];

/// Evaluates a formula tree; `values[j]` holds every cell the formula depends on.
fn eval(node: &Node, values: &[Option<Value>]) -> Value {
    match node {
        Node::Num(v) => Ok(*v),
        Node::Ref(None) => Ok(0.0),
        Node::Ref(Some(j)) => values[*j].expect("dependency evaluated first"),
        Node::Range(_) => unreachable!("a range only appears as a function argument"),
        Node::Neg(x) => Ok(-eval(x, values)?),
        Node::Bin(op, a, b) => {
            let a = eval(a, values)?;
            let b = eval(b, values)?;
            let truth = |t: bool| Ok(if t { 1.0 } else { 0.0 });
            match op {
                Op::Add => finite(a + b),
                Op::Sub => finite(a - b),
                Op::Mul => finite(a * b),
                Op::Div => {
                    if b == 0.0 { Err(Error::Div0) } else { finite(a / b) }
                }
                Op::Pow => finite(a.powf(b)),
                Op::Lt => truth(a < b),
                Op::Gt => truth(a > b),
                Op::Le => truth(a <= b),
                Op::Ge => truth(a >= b),
                Op::Eq => truth(a == b),
                Op::Ne => truth(a != b),
            }
        }
        Node::Call(f, args) => call(*f, args, values),
    }
}

fn call(f: Func, args: &[Node], values: &[Option<Value>]) -> Value {
    match f {
        Func::If => {
            let c = eval(&args[0], values)?;
            eval(&args[if c != 0.0 { 1 } else { 2 }], values)
        }
        Func::Abs => Ok(eval(&args[0], values)?.abs()),
        Func::Round => {
            let x = eval(&args[0], values)?;
            let k = eval(&args[1], values)?.trunc();
            if k.abs() > 15.0 {
                return Err(Error::Num);
            }
            let m = POW10[k.abs() as usize];
            let r = if k >= 0.0 { finite((x.abs() * m + 0.5).floor())? / m } else { finite((x.abs() / m + 0.5).floor())? * m };
            Ok(if x < 0.0 { -r } else { r })
        }
        Func::Sum | Func::Avg | Func::Min | Func::Max => {
            // The values argument by argument, left to right; the first error is the result.
            let mut vals = Vec::new();
            for a in args {
                match a {
                    Node::Range(cells) => {
                        for &j in cells {
                            vals.push(values[j].expect("dependency evaluated first")?);
                        }
                    }
                    _ => vals.push(eval(a, values)?),
                }
            }
            match f {
                Func::Sum | Func::Avg => {
                    let mut s = 0.0;
                    for v in &vals {
                        s += v;
                    }
                    if f == Func::Avg {
                        if vals.is_empty() {
                            return Err(Error::Div0);
                        }
                        s /= vals.len() as f64;
                    }
                    finite(s)
                }
                Func::Min => Ok(vals.iter().copied().reduce(f64::min).unwrap_or(0.0)),
                _ => Ok(vals.iter().copied().reduce(f64::max).unwrap_or(0.0)),
            }
        }
    }
}

/// C's `%.10g`, with "0" for both zeros.
fn fmt_g10(v: f64) -> String {
    if v == 0.0 {
        return "0".into();
    }
    let sci = format!("{v:.9e}"); // d.ddddddddde<X>, rounded to 10 significant digits
    let (mantissa, exp) = sci.split_once('e').unwrap();
    let exp: i32 = exp.parse().unwrap();
    let strip = |s: &str| -> String {
        if s.contains('.') { s.trim_end_matches('0').trim_end_matches('.').to_string() } else { s.to_string() }
    };
    if (-4..10).contains(&exp) {
        strip(&format!("{v:.prec$}", prec = (9 - exp) as usize))
    } else {
        format!("{}e{}{:02}", strip(mantissa), if exp < 0 { '-' } else { '+' }, exp.abs())
    }
}

fn fmt_value(v: Value) -> String {
    match v {
        Ok(x) => fmt_g10(x),
        Err(e) => e.name().to_string(),
    }
}

fn main() -> Result<(), String> {
    let path = env::args().nth(1).ok_or("usage: spreadsheet sheet-path")?;
    let text = fs::read_to_string(&path).map_err(|e| format!("{path}: {e}"))?;

    // Pass 1: refs and raw contents, and the (column, row) -> index map.
    let mut refs: Vec<&str> = Vec::new();
    let mut keys: Vec<(u32, u32)> = Vec::new();
    let mut raw: Vec<&str> = Vec::new();
    let mut index: HashMap<(u32, u32), usize> = HashMap::new();
    for line in text.split('\n').filter(|l| !l.is_empty()) {
        let (r, content) = line.split_once('=').ok_or_else(|| format!("bad line {line}"))?;
        let key = parse_ref(r.as_bytes()).ok_or_else(|| format!("bad ref {r}"))?;
        index.insert(key, refs.len());
        refs.push(r);
        keys.push(key);
        raw.push(content);
    }
    let n = refs.len();

    // Pass 2: numbers, formula trees and dependencies.
    let mut values: Vec<Option<Value>> = vec![None; n];
    let mut ast: Vec<Option<Node>> = Vec::with_capacity(n);
    let mut deps: Vec<Vec<usize>> = vec![Vec::new(); n];
    let mut formulas = 0;
    for (i, content) in raw.iter().enumerate() {
        if let Some(f) = content.strip_prefix('=') {
            formulas += 1;
            let mut p = Parser { toks: tokenize(f)?, i: 0, index: &index };
            let node = p.formula().map_err(|e| format!("{}: {e}", refs[i]))?;
            collect(&node, &mut deps[i]);
            deps[i].sort_unstable();
            deps[i].dedup();
            ast.push(Some(node));
        } else {
            values[i] = Some(Ok(content.parse::<f64>().map_err(|_| format!("bad number {content}"))?));
            ast.push(None);
        }
    }

    // Kahn's algorithm over the formula cells (number cells are ready from the start).
    let mut waiting = vec![0usize; n];
    let mut users: Vec<Vec<usize>> = vec![Vec::new(); n];
    for i in 0..n {
        if ast[i].is_some() {
            for &j in &deps[i] {
                if ast[j].is_some() {
                    waiting[i] += 1;
                    users[j].push(i);
                }
            }
        }
    }
    let mut ready: VecDeque<usize> = (0..n).filter(|&i| ast[i].is_some() && waiting[i] == 0).collect();
    while let Some(i) = ready.pop_front() {
        values[i] = Some(eval(ast[i].as_ref().unwrap(), &values));
        for &u in &users[i] {
            waiting[u] -= 1;
            if waiting[u] == 0 {
                ready.push_back(u);
            }
        }
    }
    let mut cycles = 0;
    let values: Vec<Value> = values
        .into_iter()
        .map(|v| v.unwrap_or_else(|| {
            cycles += 1;
            Err(Error::Cycle)
        }))
        .collect();

    let errors = values.iter().filter(|v| v.is_err()).count();
    let mut out = BufWriter::new(io::stdout().lock());
    let w = |e: io::Error| e.to_string();
    writeln!(out, "cells={n}\nformulas={formulas}\nerrors={errors}\ncycles={cycles}").map_err(w)?;
    for i in (0..n).step_by(97) {
        writeln!(out, "cell {} {}", refs[i], fmt_value(values[i])).map_err(w)?;
    }
    // Column sums: per column in column order, the cells in ascending row order.
    let mut order: Vec<usize> = (0..n).collect();
    order.sort_unstable_by_key(|&i| keys[i]);
    let mut k = 0;
    while k < n {
        let col = keys[order[k]].0;
        let (mut sum, mut errs) = (0.0f64, 0);
        let first = order[k];
        while k < n && keys[order[k]].0 == col {
            match values[order[k]] {
                Ok(v) => sum += v,
                Err(_) => errs += 1,
            }
            k += 1;
        }
        let letters = refs[first].trim_end_matches(|c: char| c.is_ascii_digit());
        writeln!(out, "col {letters} {} {errs}", fmt_g10(sum)).map_err(w)?;
    }
    out.flush().map_err(w)
}
