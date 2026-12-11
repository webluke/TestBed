// Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices; print trace and sum.
//
// Approach: matrices are flat [Double] arrays in row-major order (index = row * n + col), which
// keeps each matrix in one contiguous allocation. The loop order is i-k-j so the innermost loop
// walks rows of B and C sequentially (cache friendly); the arithmetic is the plain triple loop.
//
// Swift notes: `String(format:)` comes from Foundation (swift-corelibs-foundation on Windows and
// Linux), the standard way to get C-style "%.6f" formatting in Swift.

import Foundation

/// Park-Miller "minimal standard" LCG shared by all languages (see tasks/README.md).
struct Lcg {
    var state: Int

    mutating func next() -> Int {
        state = state * 48271 % 2147483647
        return state
    }
}

let n = Int(CommandLine.arguments[1])!
var rng = Lcg(state: 42)

// A first, then B, both from the same generator.
let a = (0..<n * n).map { _ in Double(rng.next()) / 2147483647.0 }
let b = (0..<n * n).map { _ in Double(rng.next()) / 2147483647.0 }

var c = [Double](repeating: 0.0, count: n * n)
for i in 0..<n {
    for k in 0..<n {
        let aik = a[i * n + k]
        for j in 0..<n {
            c[i * n + j] += aik * b[k * n + j]
        }
    }
}

var trace = 0.0
for i in 0..<n { trace += c[i * n + i] }
let sum = c.reduce(0.0, +)

print(String(format: "trace=%.6f", trace))
print(String(format: "sum=%.6f", sum))
