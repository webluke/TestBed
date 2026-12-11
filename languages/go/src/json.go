// Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
//
// Approach: encoding/json decodes the whole file into typed structs (unknown fields such as
// email, zip, geo and joined are skipped by the decoder but still fully parsed, so any valid
// JSON is accepted), then plain loops aggregate and a sort picks the output rows, which
// json.Marshal writes back.
//
// Go notes: Go strings are UTF-8 byte strings, so the code-point count of a note is
// utf8.RuneCountInString, not len. The decoder joins 😀 surrogate pairs into one rune.
// `notes` is a *string so that JSON null (nil) and "" stay distinct. Comparing Go strings
// compares bytes, which is the code-point order the spec asks for.
package main

import (
	"bufio"
	"cmp"
	"encoding/json"
	"fmt"
	"os"
	"slices"
	"unicode/utf8"
)

type record struct {
	ID      int64    `json:"id"`
	Name    string   `json:"name"`
	Active  bool     `json:"active"`
	Score   float64  `json:"score"`
	Tags    []string `json:"tags"`
	Notes   *string  `json:"notes"`
	Address struct {
		City string `json:"city"`
	} `json:"address"`
}

type document struct {
	Records []record `json:"records"`
}

type picked struct {
	ID    int64   `json:"id"`
	Name  string  `json:"name"`
	City  string  `json:"city"`
	Score float64 `json:"score"`
}

func run(src, dst string) error {
	data, err := os.ReadFile(src)
	if err != nil {
		return err
	}
	var doc document
	if err := json.Unmarshal(data, &doc); err != nil {
		return err
	}
	records := doc.Records

	active, noteCP := 0, 0
	scoreSum := 0.0
	tags := map[string]struct{}{}
	cities := map[string]int{}
	var out []picked
	for i := range records {
		r := &records[i]
		if r.Active {
			active++
			if r.Score >= 90 {
				out = append(out, picked{r.ID, r.Name, r.Address.City, r.Score})
			}
		}
		scoreSum += r.Score
		for _, t := range r.Tags {
			tags[t] = struct{}{}
		}
		if r.Notes != nil {
			noteCP += utf8.RuneCountInString(*r.Notes)
		}
		cities[r.Address.City]++
	}

	type cityCount struct {
		name  string
		count int
	}
	top := make([]cityCount, 0, len(cities))
	for name, n := range cities {
		top = append(top, cityCount{name, n})
	}
	slices.SortFunc(top, func(a, b cityCount) int {
		return cmp.Or(cmp.Compare(b.count, a.count), cmp.Compare(a.name, b.name))
	})
	top = top[:min(5, len(top))]

	slices.SortFunc(out, func(a, b picked) int {
		return cmp.Or(cmp.Compare(b.Score, a.Score), cmp.Compare(a.ID, b.ID))
	})
	if out == nil {
		out = []picked{} // write [] rather than null
	}
	encoded, err := json.Marshal(out)
	if err != nil {
		return err
	}
	if err := os.WriteFile(dst, encoded, 0o644); err != nil {
		return err
	}

	w := bufio.NewWriter(os.Stdout)
	defer w.Flush()
	fmt.Fprintf(w, "records=%d\nactive=%d\nscore_sum=%.2f\nunique_tags=%d\nnote_codepoints=%d\n",
		len(records), active, scoreSum, len(tags), noteCP)
	for _, c := range top {
		fmt.Fprintf(w, "city=%s %d\n", c.name, c.count)
	}
	return nil
}

func main() {
	if err := run(os.Args[1], os.Args[2]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
