// Task: primes - Sieve of Eratosthenes up to N; print the count, sum and largest prime.
//
// Approach: a flat [Bool] of N + 1 flags. For every i with i*i <= N that is still prime, the
// multiples i*i, i*i+i, ... are cleared with a `stride` loop. A final pass collects the results.
//
// Swift notes: `Int` is 64-bit on every supported platform, so the sum (~1.2e13 for the default
// size) fits without overflow. Array indexing is bounds-checked even with -O (as shipped code
// is); the optimiser hoists most of those checks out of the stride loop.

let n = Int(CommandLine.arguments[1])!

var isPrime = [Bool](repeating: true, count: n + 1)
isPrime[0] = false
if n >= 1 { isPrime[1] = false }

var i = 2
while i * i <= n {
    if isPrime[i] {
        for multiple in stride(from: i * i, through: n, by: i) {
            isPrime[multiple] = false
        }
    }
    i += 1
}

var count = 0
var sum = 0
var last = 0
for (value, prime) in isPrime.enumerated() where prime {
    count += 1
    sum += value
    last = value
}

print("count=\(count)")
print("sum=\(sum)")
print("last=\(last)")
