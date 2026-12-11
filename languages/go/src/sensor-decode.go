// Task: sensor-decode - decode a binary stream of sensor packets with CRC checks and resync.
//
// Approach: the file is read in 65,536-byte chunks into a window buffer; the scan rule of the
// spec runs over the window, and whenever fewer than 13 bytes (the largest packet) are left
// before the end of the window and the file is not finished, the unread tail is moved to the
// front and the next chunk is appended. So packets that straddle a chunk boundary are decoded
// normally, and memory stays at one chunk plus 12 bytes. "Bytes left" checks (truncated) only
// count once the file has ended. CRC-16/CCITT-FALSE uses a 256-entry table built at start-up.
//
// Go notes: io.ReadFull fills each chunk (os.File.Read may return short reads). Little-endian
// payload fields are assembled by hand with shifts (encoding/binary would also do). Statistics
// are int64 sums, mins and maxes; the means are rounded half away from zero in integers.
package main

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"os"
	"strconv"
	"strings"
)

const (
	chunkSize = 65536
	sync      = 0xA5
	maxPacket = 3 + 8 + 2
)

var payloadLen = [5]int{0, 2, 6, 8, 2} // by type 1..4

var crcTable [256]uint16

func init() {
	for i := range 256 {
		crc := uint16(i) << 8
		for range 8 {
			if crc&0x8000 != 0 {
				crc = crc<<1 ^ 0x1021
			} else {
				crc <<= 1
			}
		}
		crcTable[i] = crc
	}
}

// crc16 is CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, no reflection, no final XOR).
func crc16(data []byte) uint16 {
	crc := uint16(0xFFFF)
	for _, b := range data {
		crc = crc<<8 ^ crcTable[byte(crc>>8)^b]
	}
	return crc
}

// field collects min, max and sum of one payload field.
type field struct{ min, max, sum int64 }

func (f *field) add(v int64, first bool) {
	if first {
		f.min, f.max = v, v
	} else {
		f.min, f.max = min(f.min, v), max(f.max, v)
	}
	f.sum += v
}

// mean rounds sum/count half away from zero.
func (f *field) mean(count int64) int64 {
	abs := max(f.sum, -f.sum)
	q := (2*abs + count) / (2 * count)
	if f.sum < 0 {
		return -q
	}
	return q
}

// fixed prints v / 10^d with d decimals using integer formatting only.
func fixed(v int64, d int) string {
	sign := ""
	if v < 0 {
		sign, v = "-", -v
	}
	scale := int64(1)
	for range d {
		scale *= 10
	}
	frac := strconv.FormatInt(v%scale, 10)
	return sign + strconv.FormatInt(v/scale, 10) + "." + strings.Repeat("0", d-len(frac)) + frac
}

func i16(b []byte) int64 { return int64(int16(uint16(b[0]) | uint16(b[1])<<8)) }
func u16(b []byte) int64 { return int64(uint16(b[0]) | uint16(b[1])<<8) }
func i32(b []byte) int64 {
	return int64(int32(uint32(b[0]) | uint32(b[1])<<8 | uint32(b[2])<<16 | uint32(b[3])<<24))
}

type stats struct {
	counts                            [5]int64
	fields                            [5][3]field // up to three fields per type
	badHeader, badCRC, truncated, gap int64
	skipped, packets, bytes           int64
}

// record adds the fields of a valid packet.
func (s *stats) record(typ int, p []byte) {
	first := s.counts[typ] == 0
	s.counts[typ]++
	f := &s.fields[typ]
	switch typ {
	case 1:
		f[0].add(i16(p), first)
	case 2:
		f[0].add(i16(p[0:]), first)
		f[1].add(i16(p[2:]), first)
		f[2].add(i16(p[4:]), first)
	case 3:
		f[0].add(i32(p[0:]), first)
		f[1].add(i32(p[4:]), first)
	case 4:
		f[0].add(u16(p), first)
	}
}

func run(path string) error {
	file, err := os.Open(path)
	if err != nil {
		return err
	}
	defer file.Close()

	var s stats
	buf := make([]byte, 0, chunkSize+maxPacket)
	chunk := make([]byte, chunkSize)
	pos, eof, inGap := 0, false, false
	skip := func() {
		if !inGap {
			s.gap++
			inGap = true
		}
		s.skipped++
		pos++
	}
	for {
		// Refill when a full packet might not fit in what is left of the window.
		if !eof && len(buf)-pos < maxPacket {
			buf = append(buf[:0], buf[pos:]...)
			pos = 0
			n, err := io.ReadFull(file, chunk)
			s.bytes += int64(n)
			buf = append(buf, chunk[:n]...)
			if errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF) {
				eof = true
			} else if err != nil {
				return err
			}
		}
		if pos >= len(buf) {
			break // eof and everything scanned
		}
		if buf[pos] != sync {
			skip()
			continue
		}
		left := len(buf) - pos // = bytes left in the stream once eof is set
		if left < 3 {
			s.truncated++
			skip()
			continue
		}
		typ, l := int(buf[pos+1]), int(buf[pos+2])
		if typ < 1 || typ > 4 || l != payloadLen[typ] {
			s.badHeader++
			skip()
			continue
		}
		if left < 3+l+2 {
			s.truncated++
			skip()
			continue
		}
		want := uint16(buf[pos+3+l])<<8 | uint16(buf[pos+4+l])
		if crc16(buf[pos+1:pos+3+l]) != want {
			s.badCRC++
			skip()
			continue
		}
		s.record(typ, buf[pos+3:pos+3+l])
		s.packets++
		inGap = false
		pos += 3 + l + 2
	}

	w := bufio.NewWriter(os.Stdout)
	defer w.Flush()
	fmt.Fprintf(w, "bytes=%d\npackets=%d\n", s.bytes, s.packets)
	triple := func(f *field, n int64, format func(int64) string) string {
		return format(f.min) + "/" + format(f.max) + "/" + format(f.mean(n))
	}
	plain := func(v int64) string { return strconv.FormatInt(v, 10) }
	names := [5]string{"", "temperature", "accel", "gps", "battery"}
	for typ := 1; typ <= 4; typ++ {
		n, f := s.counts[typ], &s.fields[typ]
		fmt.Fprintf(w, "%s count=%d", names[typ], n)
		if n > 0 {
			switch typ {
			case 1:
				temp := func(v int64) string { return fixed(v, 2) }
				fmt.Fprintf(w, " min=%s max=%s mean=%s", temp(f[0].min), temp(f[0].max), temp(f[0].mean(n)))
			case 2:
				fmt.Fprintf(w, " x=%s y=%s z=%s", triple(&f[0], n, plain), triple(&f[1], n, plain), triple(&f[2], n, plain))
			case 3:
				deg := func(v int64) string { return fixed(v, 7) }
				fmt.Fprintf(w, " lat=%s lon=%s", triple(&f[0], n, deg), triple(&f[1], n, deg))
			case 4:
				fmt.Fprintf(w, " min=%d max=%d mean=%d", f[0].min, f[0].max, f[0].mean(n))
			}
		}
		w.WriteByte('\n')
	}
	fmt.Fprintf(w, "bad_header=%d\nbad_crc=%d\ntruncated=%d\ngaps=%d\nskipped_bytes=%d\n",
		s.badHeader, s.badCRC, s.truncated, s.gap, s.skipped)
	return nil
}

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: sensor-decode input-path")
		os.Exit(2)
	}
	if err := run(os.Args[1]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
