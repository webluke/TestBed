// Task: fileio - copy a file in 64 KiB chunks while computing its CRC-32 by hand.
//
// Approach: build the 256-entry CRC table, then loop: Read up to 65536 bytes, fold them into
// the CRC with the table-driven byte-at-a-time algorithm, Write them to the output.
//
// Go notes: hash/crc32 exists in the standard library but is deliberately not used (the task
// requires a hand-written CRC). os.File is unbuffered, so each Read/Write is one system call on
// a 64 KiB chunk, exactly as the spec describes.
package main

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"os"
)

// makeTable builds the lookup table for the reflected IEEE 802.3 polynomial 0xEDB88320.
func makeTable() *[256]uint32 {
	var table [256]uint32
	for n := range table {
		c := uint32(n)
		for range 8 {
			if c&1 != 0 {
				c = 0xEDB88320 ^ (c >> 1)
			} else {
				c >>= 1
			}
		}
		table[n] = c
	}
	return &table
}

func run(inPath, outPath string) (int64, uint32, error) {
	in, err := os.Open(inPath)
	if err != nil {
		return 0, 0, err
	}
	defer in.Close()
	out, err := os.Create(outPath)
	if err != nil {
		return 0, 0, err
	}

	table := makeTable()
	buf := make([]byte, 65536)
	crc := uint32(0xFFFFFFFF)
	var total int64
	for {
		n, rerr := in.Read(buf)
		if n > 0 {
			for _, b := range buf[:n] {
				crc = table[byte(crc)^b] ^ (crc >> 8)
			}
			if _, werr := out.Write(buf[:n]); werr != nil {
				out.Close()
				return 0, 0, werr
			}
			total += int64(n)
		}
		if errors.Is(rerr, io.EOF) {
			break
		}
		if rerr != nil {
			out.Close()
			return 0, 0, rerr
		}
	}
	// Close errors matter for a written file (they can report a failed flush to disk).
	if err := out.Close(); err != nil {
		return 0, 0, err
	}
	return total, crc ^ 0xFFFFFFFF, nil
}

func main() {
	total, crc, err := run(os.Args[1], os.Args[2])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	w := bufio.NewWriter(os.Stdout)
	defer w.Flush()
	fmt.Fprintf(w, "bytes=%d\ncrc32=%08x\n", total, crc)
}
