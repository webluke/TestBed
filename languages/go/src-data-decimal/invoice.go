// Task: invoice - a month-end invoice run with exact decimal money.
//
// Third-party variant data-decimal: the money is shopspring/decimal (arbitrary-precision
// decimal.Decimal) instead of int64 ten-thousandths and cents. Unit prices are parsed with
// decimal.NewFromString; a line's gross is qty x price, its discount gross x bp shifted four
// places left (exact) and rounded to 4 places, its amount (gross - discount) rounded to cents;
// the tax per class is taxable x rate shifted four places, rounded to cents. Decimal.Round
// rounds half away from zero, which is the spec's half-up because every value here is >= 0.
// Amounts print with StringFixed. File reading, the tier lookup and the invoice order are the
// stdlib row's code (src/invoice.go).
//
// Go notes: every Decimal operation allocates (a big.Int inside), which is the cost of using a
// decimal type where int64 is enough; the spec allows an exact decimal type if it gives the
// same bytes.
package main

import (
	"bufio"
	"fmt"
	"os"
	"slices"
	"strconv"
	"strings"

	"github.com/shopspring/decimal"
)

type customer struct{ name, region string }

type product struct {
	price decimal.Decimal
	class byte // 'S' or 'R'
}

type line struct {
	orderID, sku  string
	qty, bp       int64
	price, amount decimal.Decimal
	class         byte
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

func cents(d decimal.Decimal) string { return d.StringFixed(2) }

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
		p, err := decimal.NewFromString(f[2])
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
		gross := p.price.Mul(decimal.NewFromInt(qty))
		discount := gross.Mul(decimal.NewFromInt(bp)).Shift(-4).Round(4) // half-up to ten-thousandths
		amount := gross.Sub(discount).Round(2)                           // half-up to cents
		byCustomer[cid] = append(byCustomer[cid], line{orderID, sku, qty, bp, p.price, amount, p.class})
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

	var nInvoices, nLines int64
	gSub, gTax := decimal.Zero, decimal.Zero
	largestID, largestTotal := "", decimal.NewFromInt(-1)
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
		taxableS, taxableR := decimal.Zero, decimal.Zero
		for _, l := range byCustomer[cid] {
			b = append(b[:0], "LINE|"...)
			b = append(b, l.orderID...)
			b = append(b, '|')
			b = append(b, l.sku...)
			b = append(b, '|')
			b = strconv.AppendInt(b, l.qty, 10)
			b = append(b, '|')
			b = append(b, l.price.StringFixed(4)...)
			b = append(b, '|')
			b = strconv.AppendInt(b, l.bp, 10)
			b = append(b, '|')
			b = append(b, l.amount.StringFixed(2)...)
			b = append(b, '\n')
			w.Write(b)
			if l.class == 'S' {
				taxableS = taxableS.Add(l.amount)
			} else {
				taxableR = taxableR.Add(l.amount)
			}
		}
		nLines += int64(len(byCustomer[cid]))
		subtotal := taxableS.Add(taxableR)
		rateS, rateR := rates[c.region+"S"], rates[c.region+"R"]
		taxS := taxableS.Mul(decimal.NewFromInt(rateS)).Shift(-4).Round(2) // half-up to cents, per class
		taxR := taxableR.Mul(decimal.NewFromInt(rateR)).Shift(-4).Round(2)
		tax := taxS.Add(taxR)
		total := subtotal.Add(tax)
		fmt.Fprintf(w, "SUBTOTAL|%s\nTAX|S|%d|%s|%s\nTAX|R|%d|%s|%s\nTOTAL|%s\nEND\n",
			cents(subtotal), rateS, cents(taxableS), cents(taxS), rateR, cents(taxableR), cents(taxR), cents(total))
		gSub = gSub.Add(subtotal)
		gTax = gTax.Add(tax)
		if total.GreaterThan(largestTotal) { // ascending ids: the first (lowest) id wins ties
			largestID, largestTotal = cid, total
		}
	}
	fmt.Fprintf(w, "GRAND|%d|%d|%s|%s|%s\n", nInvoices, nLines, cents(gSub), cents(gTax), cents(gSub.Add(gTax)))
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
		cents(gSub), cents(gTax), cents(gSub.Add(gTax)), largestID, cents(largestTotal))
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
