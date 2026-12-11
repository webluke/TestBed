// Task: matmul - multiply two n x n matrices of LCG doubles with a naive triple loop.
//
// Approach: matrices are flat []float64 slices in row-major order (index i*n+j). The loop order
// is i-k-j: the innermost loop walks a row of B and a row of C sequentially, which is
// cache-friendly and lets the compiler drop bounds checks after re-slicing the rows.
//
// Go notes: the Go compiler does not auto-vectorise, so this is scalar floating-point code.
// It also never fuses a*b+c into an FMA on amd64 unless math.FMA is called explicitly.
package main

import (
	"bufio"
	"fmt"
	"os"
	"strconv"
)

// lcg is the Park-Miller "minimal standard" generator shared by all languages.
type lcg struct{ state int64 }

func (g *lcg) next() int64 {
	g.state = g.state * 48271 % 2147483647
	return g.state
}

// randomMatrix fills an n x n matrix in row-major order with next()/2147483647.
func randomMatrix(g *lcg, n int) []float64 {
	m := make([]float64, n*n)
	for i := range m {
		m[i] = float64(g.next()) / 2147483647.0
	}
	return m
}

func main() {
	n, err := strconv.Atoi(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, "usage: matmul n")
		os.Exit(1)
	}

	g := &lcg{state: 42}
	a := randomMatrix(g, n)
	b := randomMatrix(g, n) // same generator, continues where A stopped

	c := make([]float64, n*n)
	for i := 0; i < n; i++ {
		cRow := c[i*n : (i+1)*n]
		for k := 0; k < n; k++ {
			aik := a[i*n+k]
			bRow := b[k*n : (k+1)*n]
			for j, bkj := range bRow {
				cRow[j] += aik * bkj
			}
		}
	}

	trace, sum := 0.0, 0.0
	for i := 0; i < n; i++ {
		trace += c[i*n+i]
	}
	for _, v := range c {
		sum += v
	}

	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	fmt.Fprintf(out, "trace=%.6f\nsum=%.6f\n", trace, sum)
}
