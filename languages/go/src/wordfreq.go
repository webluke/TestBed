// Task: wordfreq - count lower-cased ASCII words in a text file and print the top 10.
//
// Approach: read the whole file with os.ReadFile, scan it byte by byte, lower-case letters in
// place, and count each maximal run of letters in a map[string]int. The distinct words are then
// sorted by count descending, word ascending.
//
// Go notes: counts[string(word)]++ converts the byte slice to a string key. The compiler avoids
// the allocation for the lookup, so only the first occurrence of each distinct word copies its
// bytes into a new string. Go strings compare byte-wise, as the spec requires.
package main

import (
	"bufio"
	"cmp"
	"fmt"
	"os"
	"slices"
)

func main() {
	data, err := os.ReadFile(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}

	counts := make(map[string]int)
	total := 0
	start := -1 // index where the current word began, or -1 between words
	for i, c := range data {
		switch {
		case 'a' <= c && c <= 'z':
		case 'A' <= c && c <= 'Z':
			data[i] = c + ('a' - 'A')
		default:
			if start >= 0 {
				counts[string(data[start:i])]++
				total++
				start = -1
			}
			continue
		}
		if start < 0 {
			start = i
		}
	}
	if start >= 0 { // a word that runs to the end of the file
		counts[string(data[start:])]++
		total++
	}

	type entry struct {
		word  string
		count int
	}
	entries := make([]entry, 0, len(counts))
	for w, c := range counts {
		entries = append(entries, entry{w, c})
	}
	slices.SortFunc(entries, func(a, b entry) int {
		if a.count != b.count {
			return cmp.Compare(b.count, a.count) // count descending
		}
		return cmp.Compare(a.word, b.word) // then word ascending
	})

	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	fmt.Fprintf(out, "total=%d\nunique=%d\n", total, len(counts))
	for _, e := range entries[:min(10, len(entries))] {
		fmt.Fprintf(out, "%s %d\n", e.word, e.count)
	}
}
