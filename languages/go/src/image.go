// Task: image - parse a binary PPM, convert to grayscale, 3x3 box blur, write a PGM.
//
// Approach: read the whole file, parse the P6 header by hand (magic, then three ASCII
// numbers separated by whitespace, then exactly one whitespace byte), convert each RGB pixel to
// gray with integer math, blur with a straightforward 9-sample loop whose neighbour coordinates
// are clamped to the image edges, and write the PGM with a single os.WriteFile.
//
// Go notes: image/* packages in the standard library cannot read PPM/PGM, so the parsing is
// manual. Pixels are kept in []byte slices; sums use int.
package main

import (
	"bufio"
	"errors"
	"fmt"
	"os"
	"strconv"
)

func isSpace(c byte) bool {
	return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\v' || c == '\f'
}

// header parses "P6 <width> <height> <maxval>" and returns the offset of the pixel data.
func header(data []byte) (width, height, offset int, err error) {
	if len(data) < 2 || data[0] != 'P' || data[1] != '6' {
		return 0, 0, 0, errors.New("not a binary PPM (P6) file")
	}
	pos := 2
	var fields [3]int
	for f := range fields {
		for pos < len(data) && isSpace(data[pos]) {
			pos++
		}
		start := pos
		for pos < len(data) && '0' <= data[pos] && data[pos] <= '9' {
			pos++
		}
		if fields[f], err = strconv.Atoi(string(data[start:pos])); err != nil {
			return 0, 0, 0, fmt.Errorf("bad PPM header: %w", err)
		}
	}
	if fields[2] != 255 {
		return 0, 0, 0, errors.New("only maxval 255 is supported")
	}
	pos++ // exactly one whitespace byte separates the header from the pixels
	width, height = fields[0], fields[1]
	if len(data)-pos < width*height*3 {
		return 0, 0, 0, errors.New("truncated PPM pixel data")
	}
	return width, height, pos, nil
}

func clamp(v, lo, hi int) int {
	return max(lo, min(v, hi))
}

func main() {
	data, err := os.ReadFile(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	w, h, offset, err := header(data)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}

	// Grayscale with integer (floor) division.
	rgb := data[offset : offset+w*h*3]
	gray := make([]byte, w*h)
	for i := range gray {
		r, g, b := int(rgb[3*i]), int(rgb[3*i+1]), int(rgb[3*i+2])
		gray[i] = byte((299*r + 587*g + 114*b) / 1000)
	}

	// 3x3 box blur with edge clamping.
	blurred := make([]byte, w*h)
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			sum := 0
			for dy := -1; dy <= 1; dy++ {
				row := clamp(y+dy, 0, h-1) * w
				for dx := -1; dx <= 1; dx++ {
					sum += int(gray[row+clamp(x+dx, 0, w-1)])
				}
			}
			blurred[y*w+x] = byte(sum / 9)
		}
	}

	pgm := fmt.Appendf(nil, "P5\n%d %d\n255\n", w, h)
	pgm = append(pgm, blurred...)
	if err := os.WriteFile(os.Args[2], pgm, 0o644); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}

	sum, weighted := 0, 0
	for i, v := range blurred {
		sum += int(v)
		weighted += int(v) * (i%251 + 1)
	}

	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	fmt.Fprintf(out, "width=%d\nheight=%d\nsum=%d\nweighted=%d\n", w, h, sum, weighted)
}
