// Task: log-analyzer - web access log analysis (combined log format + response time).
//
// Approach: the log is streamed with a bufio.Scanner and every line is matched against one
// anchored expression from the standard regexp package (the spec's regex, unchanged: RE2 syntax
// covers it). Lines that don't match, or whose month name is not a real month, are malformed.
// Counters are plain ints and maps; the response times are kept per URL in []int64 slices,
// which the exact nearest-rank p95 needs.
//
// Go notes: regexp is RE2 (linear-time automata, no backtracking), so it is predictable but
// slower than a backtracking engine on simple patterns; it is still the standard library's
// engine, which the spec asks for. FindSubmatchIndex on the scanner's []byte avoids allocating
// a string per field: only the IP and URL become strings, and only the first time a new one
// is seen as a map key (m[string(b)] lookups do not allocate).
package main

import (
	"bufio"
	"cmp"
	"fmt"
	"os"
	"regexp"
	"slices"
)

var lineRE = regexp.MustCompile(`^(\d{1,3}(?:\.\d{1,3}){3}) - (\S+) \[(\d{2})/([A-Z][a-z]{2})/(\d{4}):(\d{2}):(\d{2}):(\d{2}) ([+-]\d{4})\] "([A-Z]+) (\S+) (HTTP/\d\.\d)" ([1-5]\d\d) (\d+|-) "([^"]*)" "([^"]*)" (\d+)$`)

var months = map[string]string{
	"Jan": "01", "Feb": "02", "Mar": "03", "Apr": "04", "May": "05", "Jun": "06",
	"Jul": "07", "Aug": "08", "Sep": "09", "Oct": "10", "Nov": "11", "Dec": "12",
}

const minP95Requests = 20

// pct is count/total as a percentage with two decimals, rounded half-up in integers.
func pct(count, total int64) string {
	if total == 0 {
		return "0.00"
	}
	h := (count*20000 + total) / (2 * total)
	return fmt.Sprintf("%d.%02d", h/100, h%100)
}

// atoi parses ASCII digits the regex has already validated.
func atoi(b []byte) int64 {
	var n int64
	for _, c := range b {
		n = n*10 + int64(c-'0')
	}
	return n
}

func run(path string) error {
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()

	var lines, malformed, totalBytes int64
	var statusClass [6]int64
	ips := map[string]struct{}{}
	hours := map[string]int64{}
	times := map[string][]int64{}
	key := make([]byte, 0, 16)

	sc := bufio.NewScanner(bufio.NewReaderSize(f, 1<<16))
	for sc.Scan() {
		line := sc.Bytes()
		lines++
		m := lineRE.FindSubmatchIndex(line)
		if m == nil {
			malformed++
			continue
		}
		group := func(i int) []byte { return line[m[2*i]:m[2*i+1]] }
		mon, ok := months[string(group(4))]
		if !ok {
			malformed++
			continue
		}
		ip := group(1)
		if _, seen := ips[string(ip)]; !seen {
			ips[string(ip)] = struct{}{}
		}
		statusClass[group(13)[0]-'0']++
		if size := group(14); size[0] != '-' {
			totalBytes += atoi(size)
		}
		key = append(key[:0], group(5)...) // YYYY-MM-DDTHH
		key = append(key, '-')
		key = append(key, mon...)
		key = append(key, '-')
		key = append(key, group(3)...)
		key = append(key, 'T')
		key = append(key, group(6)...)
		hours[string(key)]++

		target := group(11)
		for i, c := range target {
			if c == '?' {
				target = target[:i]
				break
			}
		}
		times[string(target)] = append(times[string(target)], atoi(group(17)))
	}
	if err := sc.Err(); err != nil {
		return err
	}

	requests := lines - malformed
	w := bufio.NewWriter(os.Stdout)
	defer w.Flush()
	fmt.Fprintf(w, "lines=%d\nrequests=%d\nmalformed=%d\nunique_ips=%d\nbytes=%d\n",
		lines, requests, malformed, len(ips), totalBytes)
	for c := 1; c <= 5; c++ {
		fmt.Fprintf(w, "status %dxx %d %s\n", c, statusClass[c], pct(statusClass[c], requests))
	}
	hourKeys := make([]string, 0, len(hours))
	for k := range hours {
		hourKeys = append(hourKeys, k)
	}
	slices.Sort(hourKeys)
	for _, k := range hourKeys {
		fmt.Fprintf(w, "hour %s %d\n", k, hours[k])
	}

	type urlStat struct {
		url    string
		n, p95 int64
		hasP95 bool
	}
	stats := make([]urlStat, 0, len(times))
	for url, ts := range times {
		s := urlStat{url: url, n: int64(len(ts))}
		if len(ts) >= minP95Requests {
			slices.Sort(ts)
			s.p95, s.hasP95 = ts[(95*len(ts)+99)/100-1], true // nearest rank: ceil(0.95 n)
		}
		stats = append(stats, s)
	}
	slices.SortFunc(stats, func(a, b urlStat) int {
		return cmp.Or(cmp.Compare(b.n, a.n), cmp.Compare(a.url, b.url))
	})
	for i, s := range stats[:min(10, len(stats))] {
		fmt.Fprintf(w, "top_count %d %d %s\n", i+1, s.n, s.url)
	}
	p95 := slices.DeleteFunc(stats, func(s urlStat) bool { return !s.hasP95 })
	slices.SortFunc(p95, func(a, b urlStat) int {
		return cmp.Or(cmp.Compare(b.p95, a.p95), cmp.Compare(a.url, b.url))
	})
	for i, s := range p95[:min(10, len(p95))] {
		fmt.Fprintf(w, "top_p95 %d %d %d %s\n", i+1, s.p95, s.n, s.url)
	}
	return nil
}

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: log-analyzer log-path")
		os.Exit(2)
	}
	if err := run(os.Args[1]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
