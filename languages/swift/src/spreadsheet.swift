// Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
//
// Approach: each formula is tokenised by hand over its UTF-8 bytes and parsed by recursive descent
// (one method per grammar rule) into an indirect enum `Node`; refs are resolved to cell indices
// while parsing (all cells are read first). Cycles are decided statically: every formula's
// dependencies (refs and range cells, in all IF branches) are collected, and Kahn's algorithm
// orders the formula cells with an explicit queue, so the 10,000-cell chain needs no deep
// recursion. Cells the queue never reaches are on, or downstream of, a cycle: #CYCLE. Evaluating
// one formula is recursive over its own (shallow) tree only.
//
// Values are `Result<Double, CellError>`; `try` + `.get()` give the spec's "first error wins"
// propagation. Numbers are printed like C's `%.10g` with Foundation's String(format:), with "0"
// for both zeros; Double(String) is the correctly rounded decimal conversion.

import Foundation

enum CellError: Error {
    case cycle, div0, num

    var name: String {
        switch self {
        case .cycle: return "#CYCLE"
        case .div0: return "#DIV/0"
        case .num: return "#NUM"
        }
    }
}

typealias Value = Result<Double, CellError>

enum Op { case add, sub, mul, div, pow, lt, gt, le, ge, eq, ne }
enum Fn: String { case SUM, AVG, MIN, MAX, IF, ROUND, ABS }

indirect enum Node {
    case num(Double)
    case ref(Int?)                  // the cell's index, or nil if it is not in the file (value 0)
    case range([Int])               // the indices of the range's defined cells, row-major
    case neg(Node)
    case bin(Op, Node, Node)
    case call(Fn, [Node])
}

enum Token: Equatable {
    case num(Double), ref(Int, Int), name(Fn), op(Op), lparen, rparen, comma, colon
}

struct CellKey: Hashable { let col: Int, row: Int }

func colIndex<C: Collection>(_ letters: C) -> Int where C.Element == UInt8 {
    letters.reduce(0) { $0 * 26 + Int($1) - 64 }
}

func isUpper(_ c: UInt8) -> Bool { c >= 65 && c <= 90 }
func isDigit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }

/// Splits a ref like "AB12" into (column, row).
func parseRef(_ s: ArraySlice<UInt8>) -> CellKey? {
    guard let split = s.firstIndex(where: { !isUpper($0) }), split > s.startIndex, split < s.endIndex,
          s[split...].allSatisfy(isDigit) else { return nil }
    return CellKey(col: colIndex(s[..<split]), row: s[split...].reduce(0) { $0 * 10 + Int($1) - 48 })
}

struct ParseError: Error { let message: String }

func tokenize(_ s: ArraySlice<UInt8>) throws -> [Token] {
    var out: [Token] = []
    var i = s.startIndex
    while i < s.endIndex {
        let c = s[i], start = i
        if c == 32 {
            i += 1
        } else if isDigit(c) {
            while i < s.endIndex && isDigit(s[i]) { i += 1 }
            if i + 1 < s.endIndex && s[i] == 46 && isDigit(s[i + 1]) {
                i += 1
                while i < s.endIndex && isDigit(s[i]) { i += 1 }
            }
            out.append(.num(Double(String(decoding: s[start..<i], as: UTF8.self))!))
        } else if isUpper(c) {
            while i < s.endIndex && isUpper(s[i]) { i += 1 }
            if i < s.endIndex && isDigit(s[i]) {
                while i < s.endIndex && isDigit(s[i]) { i += 1 }
                let key = parseRef(s[start..<i])!
                out.append(.ref(key.col, key.row))
            } else {
                guard let f = Fn(rawValue: String(decoding: s[start..<i], as: UTF8.self)) else {
                    throw ParseError(message: "unknown function")
                }
                out.append(.name(f))
            }
        } else {
            let next: UInt8 = i + 1 < s.endIndex ? s[i + 1] : 0
            var len = 1
            switch (c, next) {
            case (60, 61): out.append(.op(.le)); len = 2        // <=
            case (62, 61): out.append(.op(.ge)); len = 2        // >=
            case (60, 62): out.append(.op(.ne)); len = 2        // <>
            case (60, _): out.append(.op(.lt))
            case (62, _): out.append(.op(.gt))
            case (61, _): out.append(.op(.eq))
            case (43, _): out.append(.op(.add))
            case (45, _): out.append(.op(.sub))
            case (42, _): out.append(.op(.mul))
            case (47, _): out.append(.op(.div))
            case (94, _): out.append(.op(.pow))
            case (40, _): out.append(.lparen)
            case (41, _): out.append(.rparen)
            case (44, _): out.append(.comma)
            case (58, _): out.append(.colon)
            default: throw ParseError(message: "unexpected character")
            }
            i += len
        }
    }
    return out
}

/// Recursive-descent parser over the tokens of one formula.
struct Parser {
    let toks: [Token]
    var i = 0
    let index: [CellKey: Int]

    func peek(_ k: Int = 0) -> Token? { i + k < toks.count ? toks[i + k] : nil }

    mutating func take(_ t: Token) -> Bool {
        if peek() == t { i += 1; return true }
        return false
    }

    mutating func expect(_ t: Token) throws {
        if !take(t) { throw ParseError(message: "expected \(t)") }
    }

    mutating func takeOp(_ ops: [Op]) -> Op? {
        if case .op(let op)? = peek(), ops.contains(op) { i += 1; return op }
        return nil
    }

    mutating func formula() throws -> Node {
        let node = try compare()
        if i != toks.count { throw ParseError(message: "trailing tokens") }
        return node
    }

    mutating func compare() throws -> Node {
        let a = try additive()
        if let op = takeOp([.lt, .gt, .le, .ge, .eq, .ne]) { return .bin(op, a, try additive()) }
        return a
    }

    mutating func additive() throws -> Node {
        var a = try term()
        while let op = takeOp([.add, .sub]) { a = .bin(op, a, try term()) }
        return a
    }

    mutating func term() throws -> Node {
        var a = try unary()
        while let op = takeOp([.mul, .div]) { a = .bin(op, a, try unary()) }
        return a
    }

    mutating func unary() throws -> Node {
        if takeOp([.sub]) != nil { return .neg(try unary()) }
        return try power()
    }

    mutating func power() throws -> Node {
        let base = try primary()
        if takeOp([.pow]) != nil { return .bin(.pow, base, try unary()) }   // right-assoc, 2^-1
        return base
    }

    mutating func primary() throws -> Node {
        guard let t = peek() else { throw ParseError(message: "unexpected end") }
        i += 1
        switch t {
        case .num(let v): return .num(v)
        case .ref(let c, let r): return .ref(index[CellKey(col: c, row: r)])
        case .name(let f):
            try expect(.lparen)
            var args = [try argument()]
            while take(.comma) { args.append(try argument()) }
            try expect(.rparen)
            return .call(f, args)
        case .lparen:
            let node = try compare()
            try expect(.rparen)
            return node
        default:
            throw ParseError(message: "unexpected token \(t)")
        }
    }

    /// `ref ":" ref | compare`; a range becomes the list of its defined cells, row-major.
    mutating func argument() throws -> Node {
        if case .ref(let c1, let r1)? = peek(), peek(1) == .colon, case .ref(let c2, let r2)? = peek(2) {
            i += 3
            var cells: [Int] = []
            for r in min(r1, r2)...max(r1, r2) {
                for c in min(c1, c2)...max(c1, c2) {
                    if let j = index[CellKey(col: c, row: r)] { cells.append(j) }
                }
            }
            return .range(cells)
        }
        return try compare()
    }
}

/// Adds the cells a formula mentions (refs and ranges, in every branch) to `into`.
func collect(_ node: Node, _ into: inout [Int]) {
    switch node {
    case .num, .ref(nil): break
    case .ref(let j?): into.append(j)
    case .range(let cells): into.append(contentsOf: cells)
    case .neg(let x): collect(x, &into)
    case .bin(_, let a, let b): collect(a, &into); collect(b, &into)
    case .call(_, let args): for a in args { collect(a, &into) }
    }
}

func finite(_ r: Double) throws -> Double {
    if !r.isFinite { throw CellError.num }
    return r
}

/// 10^k for k = 0..15, each an exact double.
let pow10: [Double] = [1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15]

/// Evaluates a formula tree; `values` holds every cell the formula depends on.
func eval(_ node: Node, _ values: [Value?]) throws -> Double {
    switch node {
    case .num(let v): return v
    case .ref(nil): return 0
    case .ref(let j?): return try values[j]!.get()
    case .range: fatalError("a range only appears as a function argument")
    case .neg(let x): return -(try eval(x, values))
    case .bin(let op, let x, let y):
        let a = try eval(x, values)
        let b = try eval(y, values)
        switch op {
        case .add: return try finite(a + b)
        case .sub: return try finite(a - b)
        case .mul: return try finite(a * b)
        case .div:
            if b == 0 { throw CellError.div0 }
            return try finite(a / b)
        case .pow: return try finite(Foundation.pow(a, b))
        case .lt: return a < b ? 1 : 0
        case .gt: return a > b ? 1 : 0
        case .le: return a <= b ? 1 : 0
        case .ge: return a >= b ? 1 : 0
        case .eq: return a == b ? 1 : 0
        case .ne: return a != b ? 1 : 0
        }
    case .call(let f, let args):
        return try call(f, args, values)
    }
}

func call(_ f: Fn, _ args: [Node], _ values: [Value?]) throws -> Double {
    switch f {
    case .IF:
        let c = try eval(args[0], values)
        return try eval(args[c != 0 ? 1 : 2], values)
    case .ABS:
        return abs(try eval(args[0], values))
    case .ROUND:
        let x = try eval(args[0], values)
        let k = (try eval(args[1], values)).rounded(.towardZero)
        if abs(k) > 15 { throw CellError.num }
        let m = pow10[Int(abs(k))]
        let r = k >= 0 ? (try finite((abs(x) * m + 0.5).rounded(.down))) / m : (try finite((abs(x) / m + 0.5).rounded(.down))) * m
        return x < 0 ? -r : r
    case .SUM, .AVG, .MIN, .MAX:
        // The values argument by argument, left to right; the first error is the result.
        var vals: [Double] = []
        for a in args {
            if case .range(let cells) = a {
                for j in cells { vals.append(try values[j]!.get()) }
            } else {
                vals.append(try eval(a, values))
            }
        }
        switch f {
        case .SUM, .AVG:
            var s = 0.0
            for v in vals { s += v }
            if f == .AVG {
                if vals.isEmpty { throw CellError.div0 }
                s /= Double(vals.count)
            }
            return try finite(s)
        case .MIN: return vals.min() ?? 0
        default: return vals.max() ?? 0
        }
    }
}

/// C's `%.10g`, with "0" for both zeros.
func format(_ v: Double) -> String {
    v == 0 ? "0" : String(format: "%.10g", v)
}

func formatValue(_ v: Value) -> String {
    switch v {
    case .success(let x): return format(x)
    case .failure(let e): return e.name
    }
}

guard CommandLine.arguments.count >= 2, let data = FileManager.default.contents(atPath: CommandLine.arguments[1]) else {
    FileHandle.standardError.write("usage: spreadsheet sheet-path\n".data(using: .utf8)!)
    exit(1)
}
let bytes = [UInt8](data)

// Pass 1: refs, raw contents and the (column, row) -> index map.
var refs: [String] = []
var keys: [CellKey] = []
var raw: [ArraySlice<UInt8>] = []
var index: [CellKey: Int] = [:]
for line in bytes.split(separator: 10) {
    let eq = line.firstIndex(of: 61)!                 // the first '=' ends the ref
    let key = parseRef(line[..<eq])!
    index[key] = refs.count
    refs.append(String(decoding: line[..<eq], as: UTF8.self))
    keys.append(key)
    raw.append(line[(eq + 1)...])
}
let n = refs.count

// Pass 2: numbers, formula trees and dependencies.
var values = [Value?](repeating: nil, count: n)
var ast = [Node?](repeating: nil, count: n)
var deps = [[Int]](repeating: [], count: n)
var formulas = 0
for i in 0..<n {
    let content = raw[i]
    if content.first == 61 {
        formulas += 1
        do {
            var p = Parser(toks: try tokenize(content.dropFirst()), index: index)
            let node = try p.formula()
            collect(node, &deps[i])
            deps[i] = Array(Set(deps[i]))
            ast[i] = node
        } catch {
            FileHandle.standardError.write("\(refs[i]): \(error)\n".data(using: .utf8)!)
            exit(1)
        }
    } else {
        values[i] = .success(Double(String(decoding: content, as: UTF8.self))!)
    }
}

// Kahn's algorithm over the formula cells (number cells are ready from the start).
var waiting = [Int](repeating: 0, count: n)
var users = [[Int]](repeating: [], count: n)
for i in 0..<n where ast[i] != nil {
    for j in deps[i] where ast[j] != nil {
        waiting[i] += 1
        users[j].append(i)
    }
}
var queue = (0..<n).filter { ast[$0] != nil && waiting[$0] == 0 }
var head = 0
while head < queue.count {
    let i = queue[head]
    head += 1
    do { values[i] = .success(try eval(ast[i]!, values)) } catch { values[i] = .failure(error as! CellError) }
    for u in users[i] {
        waiting[u] -= 1
        if waiting[u] == 0 { queue.append(u) }
    }
}
var cycles = 0
let final: [Value] = values.map { v in
    if let v { return v }
    cycles += 1
    return .failure(.cycle)
}

var errors = 0
for v in final { if case .failure = v { errors += 1 } }
var out = "cells=\(n)\nformulas=\(formulas)\nerrors=\(errors)\ncycles=\(cycles)\n"
for i in stride(from: 0, to: n, by: 97) { out += "cell \(refs[i]) \(formatValue(final[i]))\n" }
// Column sums: per column in column order, the cells in ascending row order.
let order = (0..<n).sorted { keys[$0].col != keys[$1].col ? keys[$0].col < keys[$1].col : keys[$0].row < keys[$1].row }
var k = 0
while k < n {
    let col = keys[order[k]].col, first = order[k]
    var sum = 0.0, errs = 0
    while k < n && keys[order[k]].col == col {
        switch final[order[k]] {
        case .success(let v): sum += v
        case .failure: errs += 1
        }
        k += 1
    }
    let letters = refs[first].prefix { $0.isLetter }
    out += "col \(letters) \(format(sum)) \(errs)\n"
}
FileHandle.standardOutput.write(out.data(using: .utf8)!)
