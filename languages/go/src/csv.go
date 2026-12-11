// Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
//
// Approach: encoding/csv reads one record at a time (it handles quoted fields, doubled quotes,
// and line breaks inside quotes). Money is kept in integer cents: "642.68" is split at the dot
// and parsed as two integers, never as a float.
//
// Go notes: the csv.Reader turns CRLF inside a quoted field into LF, so "contains a line break"
// only needs to look for '\n'. ReuseRecord lets the reader reuse its []string between rows;
// the strings themselves are fresh, so they are safe to keep as map keys.
package main

import (
	"bufio"
	"cmp"
	"encoding/csv"
	"errors"
	"fmt"
	"io"
	"os"
	"slices"
	"strconv"
	"strings"
)

// cents parses a price with exactly two decimals ("642.68") as integer cents.
func cents(price string) (int64, error) {
	whole, frac, ok := strings.Cut(price, ".")
	if !ok || len(frac) != 2 {
		return 0, fmt.Errorf("bad price %q", price)
	}
	w, err := strconv.ParseInt(whole, 10, 64)
	if err != nil {
		return 0, err
	}
	f, err := strconv.ParseInt(frac, 10, 64)
	if err != nil {
		return 0, err
	}
	return w*100 + f, nil
}

func money(c int64) string { return fmt.Sprintf("%d.%02d", c/100, c%100) }

type totals struct{ rows, quantity, revenue int64 }

func run(path string) error {
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()
	reader := csv.NewReader(bufio.NewReaderSize(f, 1<<16))
	reader.ReuseRecord = true

	header, err := reader.Read()
	if err != nil {
		return err
	}
	col := map[string]int{}
	for i, name := range header {
		col[name] = i
	}
	ci, qi, pi, ui, mi := col["category"], col["quantity"], col["unit_price"], col["customer"], col["comment"]

	var rows, multiline int64
	byCat := map[string]*totals{}
	byCustomer := map[string]int64{}
	for {
		rec, err := reader.Read()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			return err
		}
		rows++
		if strings.ContainsAny(rec[mi], "\r\n") {
			multiline++
		}
		qty, err := strconv.ParseInt(rec[qi], 10, 64)
		if err != nil {
			return err
		}
		price, err := cents(rec[pi])
		if err != nil {
			return err
		}
		revenue := qty * price
		t := byCat[rec[ci]]
		if t == nil {
			t = &totals{}
			byCat[rec[ci]] = t
		}
		t.rows++
		t.quantity += qty
		t.revenue += revenue
		byCustomer[rec[ui]] += revenue
	}

	w := bufio.NewWriter(os.Stdout)
	defer w.Flush()
	fmt.Fprintf(w, "rows=%d\nmultiline=%d\n", rows, multiline)
	cats := make([]string, 0, len(byCat))
	for c := range byCat {
		cats = append(cats, c)
	}
	slices.Sort(cats) // Go strings compare by bytes
	for _, c := range cats {
		t := byCat[c]
		fmt.Fprintf(w, "%s|%d|%d|%s\n", c, t.rows, t.quantity, money(t.revenue))
	}
	bestName, bestRev := "", int64(-1)
	for name, rev := range byCustomer {
		if rev > bestRev || (rev == bestRev && cmp.Less(name, bestName)) {
			bestName, bestRev = name, rev
		}
	}
	fmt.Fprintf(w, "top_customer=%s|%s\n", bestName, money(bestRev))
	return nil
}

func main() {
	if err := run(os.Args[1]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
