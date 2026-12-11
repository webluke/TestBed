// Task: primes - Sieve of Eratosthenes up to N; print the count, sum and largest prime.
//
// Approach: one []bool of N+1 flags, the classic sieve that starts crossing out at i*i, then a
// single pass that counts, sums and remembers the last prime.
//
// Go notes: make() returns zeroed memory, so the slice stores "composite" (false = still prime)
// instead of "prime"; that avoids a separate pass to set every flag to true. bool is one byte.
// int is 64-bit on every platform the benchmark runs on, so the sum (~1.2e13) fits.
package main

import (
	"bufio"
	"fmt"
	"os"
	"strconv"
)

func main() {
	n, err := strconv.Atoi(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, "usage: primes N")
		os.Exit(1)
	}

	composite := make([]bool, n+1)
	for i := 2; i*i <= n; i++ {
		if !composite[i] {
			for j := i * i; j <= n; j += i {
				composite[j] = true
			}
		}
	}

	count, sum, last := 0, 0, 0
	for i := 2; i <= n; i++ {
		if !composite[i] {
			count++
			sum += i
			last = i
		}
	}

	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	fmt.Fprintf(out, "count=%d\nsum=%d\nlast=%d\n", count, sum, last)
}
