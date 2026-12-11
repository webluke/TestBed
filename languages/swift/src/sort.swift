// Task: sort - generate N LCG integers into an Array, sort with the standard library, print stats.
//
// Approach: values are appended one by one to a growable [Int] (Swift's standard dynamic array),
// then sorted in place with `sort()`, the standard library's sort (a stable, Timsort-style
// merge sort since Swift 5). Int is 64-bit, so the checksum cannot overflow.

/// Park-Miller "minimal standard" LCG shared by all languages (see tasks/README.md).
struct Lcg {
    var state: Int

    mutating func next() -> Int {
        state = state * 48271 % 2147483647
        return state
    }
}

let n = Int(CommandLine.arguments[1])!
var rng = Lcg(state: 12345)

var values: [Int] = []
for _ in 0..<n {
    values.append(rng.next())
}
values.sort()

var checksum = 0
for (index, value) in values.enumerated() {
    checksum += (value % 1000) * (index % 1000)
}

print("min=\(values[0])")
print("max=\(values[n - 1])")
print("median=\(values[n / 2])")
print("checksum=\(checksum)")
