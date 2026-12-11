// Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
//
// Approach: compress/gzip parses the header (Header.Name is the FNAME field, and FEXTRA,
// FCOMMENT and FHCRC are handled too) and inflates the stream. The output is read in 256 KiB
// chunks and only counted (bytes, '\n'), never kept.
//
// Go notes: gzip.Reader checks the CRC-32 and size trailer itself and returns
// gzip.ErrChecksum at the end of the stream if they don't match, so no CRC is computed here.
// The reader does not expose the trailer values, so the CRC to print is read from the last 8
// bytes of the file after a successful, verified decode (Multistream(false): one member only).
package main

import (
	"bufio"
	"bytes"
	"compress/gzip"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"os"
)

func run(path string) error {
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()
	zr, err := gzip.NewReader(bufio.NewReaderSize(f, 1<<16))
	if err != nil {
		return err
	}
	zr.Multistream(false)

	var size, lines int64
	buf := make([]byte, 256<<10)
	for {
		n, err := zr.Read(buf)
		size += int64(n)
		lines += int64(bytes.Count(buf[:n], []byte{'\n'}))
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			return err // includes gzip.ErrChecksum on a CRC or size mismatch
		}
	}

	// The decoder has verified the trailer; read its CRC-32 for printing.
	info, err := f.Stat()
	if err != nil {
		return err
	}
	var trailer [8]byte
	if _, err := f.ReadAt(trailer[:], info.Size()-8); err != nil {
		return err
	}
	crc := binary.LittleEndian.Uint32(trailer[:4])

	w := bufio.NewWriter(os.Stdout)
	defer w.Flush()
	fmt.Fprintf(w, "name=%s\nbytes=%d\nlines=%d\ncrc32=%08x\n", zr.Name, size, lines, crc)
	return nil
}

func main() {
	if err := run(os.Args[1]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
