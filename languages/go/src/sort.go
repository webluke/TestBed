// Task: sort - generate N LCG values into a slice, sort it, print min/max/median/checksum.
//
// Approach: append() into a slice (Go's growable array), slices.Sort from the standard library,
// then one pass for the checksum.
//
// Go notes: the slice is created with capacity N up front (make with a cap), which is what a Go
// developer does when the final length is known; append then never reallocates. slices.Sort
// (Go 1.21+) is a generic pattern-defeating quicksort, so no interface calls per comparison.
package main

import (
	"bufio"
	"fmt"
	"os"
	"slices"
	"strconv"
)

// lcg is the Park-Miller "minimal standard" generator shared by all languages.
type lcg struct{ state int64 }

func (g *lcg) next() int64 {
	g.state = g.state * 48271 % 2147483647
	return g.state
}

func main() {
	n, err := strconv.Atoi(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, "usage: sort N")
		os.Exit(1)
	}

	g := &lcg{state: 12345}
	values := make([]int64, 0, n)
	for i := 0; i < n; i++ {
		values = append(values, g.next())
	}

	slices.Sort(values)

	var checksum int64
	for i, v := range values {
		checksum += (v % 1000) * int64(i%1000)
	}

	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	fmt.Fprintf(out, "min=%d\nmax=%d\nmedian=%d\nchecksum=%d\n",
		values[0], values[n-1], values[n/2], checksum)
}
