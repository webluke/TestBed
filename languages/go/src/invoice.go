// Task: invoice - a month-end invoice run with exact integer money.
//
// Approach: the four small files (customers, products, tax rates, discount tiers) go into maps
// and a sorted tier slice; the orders file is streamed line by line with a bufio.Scanner. Every
// accepted line is priced in ten-thousandths (int64), its discount rounded half-up to 1/10000
// and its amount rounded half-up to cents, then appended to its customer's list. Invoices are
// written in ascending customer id order through a bufio.Writer.
//
// Go notes: the files are not quoted, so strings.Split on ',' is a correct parser (encoding/csv
// would also work but does more). Prices are split at the dot and parsed as two integers, never
// through a float. int64 holds every value with room to spare. Output lines are built with
// strconv.Append* into one reused byte slice instead of fmt.Fprintf, which is the usual way to
// write a hot formatting loop in Go.
package main

import (
	"bufio"
	"fmt"
	"os"
	"slices"
	"strconv"
	"strings"
)

type customer struct{ name, region string }

type product struct {
	price4 int64
	class  byte // 'S' or 'R'
}

type line struct {
	orderID, sku string
	qty, price4  int64
	bp, amount   int64
	class        byte
}

type tier struct{ minQty, bp int64 }

// readRows calls fn with the fields of every data row of a comma-separated file (header skipped).
func readRows(path string, fn func(f []string) error) error {
	file, err := os.Open(path)
	if err != nil {
		return err
	}
	defer file.Close()
	sc := bufio.NewScanner(bufio.NewReaderSize(file, 1<<16))
	first := true
	for sc.Scan() {
		if first {
			first = false
			continue
		}
		if err := fn(strings.Split(sc.Text(), ",")); err != nil {
			return err
		}
	}
	return sc.Err()
}

// parsePrice4 turns "1907.4015" into 19074015 (ten-thousandths) without floating point.
func parsePrice4(s string) (int64, error) {
	whole, frac, ok := strings.Cut(s, ".")
	if !ok || len(frac) != 4 {
		return 0, fmt.Errorf("bad price %q", s)
	}
	w, err := strconv.ParseInt(whole, 10, 64)
	if err != nil {
		return 0, err
	}
	f, err := strconv.ParseInt(frac, 10, 64)
	if err != nil {
		return 0, err
	}
	return w*10000 + f, nil
}

// appendFixed appends v/scale "." v%scale with the given number of fraction digits.
func appendFixed(b []byte, v, scale int64, digits int) []byte {
	b = strconv.AppendInt(b, v/scale, 10)
	b = append(b, '.')
	frac := strconv.FormatInt(v%scale, 10)
	for i := len(frac); i < digits; i++ {
		b = append(b, '0')
	}
	return append(b, frac...)
}

func appendCents(b []byte, c int64) []byte { return appendFixed(b, c, 100, 2) }

func cents(c int64) string { return string(appendCents(nil, c)) }

func run(args []string) error {
	customersPath, productsPath, ordersPath, taxPath, discountsPath, outPath :=
		args[0], args[1], args[2], args[3], args[4], args[5]

	customers := map[string]customer{}
	if err := readRows(customersPath, func(f []string) error {
		customers[f[0]] = customer{f[1], f[2]}
		return nil
	}); err != nil {
		return err
	}
	products := map[string]product{}
	if err := readRows(productsPath, func(f []string) error {
		p, err := parsePrice4(f[2])
		products[f[0]] = product{p, f[3][0]}
		return err
	}); err != nil {
		return err
	}
	rates := map[string]int64{} // key: region + class, e.g. "DES"
	if err := readRows(taxPath, func(f []string) error {
		bp, err := strconv.ParseInt(f[2], 10, 64)
		rates[f[0]+f[1]] = bp
		return err
	}); err != nil {
		return err
	}
	var tiers []tier
	if err := readRows(discountsPath, func(f []string) error {
		q, err1 := strconv.ParseInt(f[0], 10, 64)
		bp, err2 := strconv.ParseInt(f[1], 10, 64)
		tiers = append(tiers, tier{q, bp})
		if err1 != nil {
			return err1
		}
		return err2
	}); err != nil {
		return err
	}
	// Largest threshold first, so the first tier with minQty <= qty is the one that applies.
	slices.SortFunc(tiers, func(a, b tier) int { return int(b.minQty - a.minQty) })
	discountBp := func(qty int64) int64 {
		for _, t := range tiers {
			if qty >= t.minQty {
				return t.bp
			}
		}
		return 0
	}

	byCustomer := map[string][]line{}
	var rejected int64
	if err := readRows(ordersPath, func(f []string) error {
		orderID, cid, sku := f[0], f[2], f[3]
		qty, err := strconv.ParseInt(f[4], 10, 64)
		if err != nil {
			return err
		}
		p, okP := products[sku]
		if _, okC := customers[cid]; !okC || !okP || qty < 1 || qty > 999 {
			rejected++
			return nil
		}
		bp := discountBp(qty)
		gross4 := qty * p.price4
		discount4 := (gross4*bp + 5000) / 10000 // half-up to ten-thousandths
		amount := (gross4 - discount4 + 50) / 100
		byCustomer[cid] = append(byCustomer[cid], line{orderID, sku, qty, p.price4, bp, amount, p.class})
		return nil
	}); err != nil {
		return err
	}

	out, err := os.Create(outPath)
	if err != nil {
		return err
	}
	w := bufio.NewWriterSize(out, 1<<16)

	ids := make([]string, 0, len(byCustomer))
	for id := range byCustomer {
		ids = append(ids, id)
	}
	slices.Sort(ids) // byte order; ids are fixed-width

	var nInvoices, nLines, gSub, gTax int64
	largestID, largestTotal := "", int64(-1)
	b := make([]byte, 0, 256)
	for _, cid := range ids {
		c := customers[cid]
		nInvoices++
		b = append(b[:0], "INVOICE|"...)
		b = strconv.AppendInt(b, nInvoices, 10)
		b = append(b, '|')
		b = append(b, cid...)
		b = append(b, '|')
		b = append(b, c.name...)
		b = append(b, '|')
		b = append(b, c.region...)
		b = append(b, '\n')
		w.Write(b)
		var taxableS, taxableR int64
		for _, l := range byCustomer[cid] {
			b = append(b[:0], "LINE|"...)
			b = append(b, l.orderID...)
			b = append(b, '|')
			b = append(b, l.sku...)
			b = append(b, '|')
			b = strconv.AppendInt(b, l.qty, 10)
			b = append(b, '|')
			b = appendFixed(b, l.price4, 10000, 4)
			b = append(b, '|')
			b = strconv.AppendInt(b, l.bp, 10)
			b = append(b, '|')
			b = appendCents(b, l.amount)
			b = append(b, '\n')
			w.Write(b)
			if l.class == 'S' {
				taxableS += l.amount
			} else {
				taxableR += l.amount
			}
		}
		nLines += int64(len(byCustomer[cid]))
		subtotal := taxableS + taxableR
		rateS, rateR := rates[c.region+"S"], rates[c.region+"R"]
		taxS := (taxableS*rateS + 5000) / 10000 // half-up to cents, per class
		taxR := (taxableR*rateR + 5000) / 10000
		tax := taxS + taxR
		total := subtotal + tax
		fmt.Fprintf(w, "SUBTOTAL|%s\nTAX|S|%d|%s|%s\nTAX|R|%d|%s|%s\nTOTAL|%s\nEND\n",
			cents(subtotal), rateS, cents(taxableS), cents(taxS), rateR, cents(taxableR), cents(taxR), cents(total))
		gSub += subtotal
		gTax += tax
		if total > largestTotal { // ascending ids: the first (lowest) id wins ties
			largestID, largestTotal = cid, total
		}
	}
	fmt.Fprintf(w, "GRAND|%d|%d|%s|%s|%s\n", nInvoices, nLines, cents(gSub), cents(gTax), cents(gSub+gTax))
	if err := w.Flush(); err != nil {
		return err
	}
	if err := out.Close(); err != nil {
		return err
	}

	so := bufio.NewWriter(os.Stdout)
	defer so.Flush()
	fmt.Fprintf(so, "customers=%d\ninvoices=%d\nlines=%d\nrejected=%d\n", len(customers), nInvoices, nLines, rejected)
	fmt.Fprintf(so, "subtotal=%s\ntax=%s\ntotal=%s\nlargest=%s|%s\n",
		cents(gSub), cents(gTax), cents(gSub+gTax), largestID, cents(largestTotal))
	return nil
}

func main() {
	if len(os.Args) < 7 {
		fmt.Fprintln(os.Stderr, "usage: invoice customers.csv products.csv orders.csv tax.csv discounts.csv output-path")
		os.Exit(2)
	}
	if err := run(os.Args[1:7]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
