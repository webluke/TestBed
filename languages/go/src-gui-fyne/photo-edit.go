// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a
// window, one pixel read back from the displayed image, the result saved as PPM.
//
// Third-party variant gui-fyne: the display is Fyne 2 (OpenGL through GLFW, cgo). The image maths
// is the stdlib row's code (src/photo-edit.go), unchanged: integer passes over []byte, the blur
// as two separable passes with exact sums, then the crop. The cropped pixels are copied into an
// image.NRGBA shown by a canvas.Image at its original size with pixel scaling, and the centre
// pixel is read back from that canvas.Image's image (the object the window shows), not from the
// screen. First paint as in ui-window.go: a transparent canvas.Raster whose generator the GL
// painter calls while painting the window.
package main

import (
	"bufio"
	"bytes"
	"fmt"
	"image"
	"image/color"
	"os"
	"strconv"
	"sync"
	"time"

	"fyne.io/fyne/v2"
	"fyne.io/fyne/v2/app"
	"fyne.io/fyne/v2/canvas"
	"fyne.io/fyne/v2/container"
)

// firstPaint returns a transparent raster to stack over the content; then runs once, after the
// first frame that painted it.
func firstPaint(then func()) fyne.CanvasObject {
	var once sync.Once
	return canvas.NewRaster(func(w, h int) image.Image {
		once.Do(func() { go fyne.Do(then) })
		return image.NewNRGBA(image.Rect(0, 0, 1, 1))
	})
}

// finish quits the app, or, for screenshots only (bench shots), keeps the window up with Fyne's
// loop running for BENCH_HOLD_MS first.
func finish(a fyne.App) {
	if ms, err := strconv.Atoi(os.Getenv("BENCH_HOLD_MS")); err == nil {
		time.AfterFunc(time.Duration(ms)*time.Millisecond, func() { fyne.Do(a.Quit) })
		return
	}
	a.Quit()
}

// ---- image maths ----

type picture struct {
	w, h int
	pix  []byte // RGB, row-major
}

// readPPM parses a binary P6 file: magic, width, height, maxval, one whitespace byte, pixels.
func readPPM(path string) (*picture, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	pos := 0
	next := func() string { // next whitespace-separated header token
		for pos < len(data) && (data[pos] == ' ' || data[pos] == '\n' || data[pos] == '\r' || data[pos] == '\t') {
			pos++
		}
		start := pos
		for pos < len(data) && !(data[pos] == ' ' || data[pos] == '\n' || data[pos] == '\r' || data[pos] == '\t') {
			pos++
		}
		return string(data[start:pos])
	}
	if next() != "P6" {
		return nil, fmt.Errorf("%s: not a P6 file", path)
	}
	w, err1 := strconv.Atoi(next())
	h, err2 := strconv.Atoi(next())
	maxval, err3 := strconv.Atoi(next())
	if err1 != nil || err2 != nil || err3 != nil || maxval != 255 {
		return nil, fmt.Errorf("%s: bad header", path)
	}
	pos++ // exactly one whitespace byte before the pixels
	if len(data)-pos < w*h*3 {
		return nil, fmt.Errorf("%s: truncated", path)
	}
	return &picture{w, h, data[pos : pos+w*h*3]}, nil
}

func brightness(img *picture) {
	for i, v := range img.pix {
		img.pix[i] = byte(min(255, int(v)+20))
	}
}

func contrast(img *picture) {
	for i, v := range img.pix {
		t := 6*int(v) - 128
		if t <= 0 {
			img.pix[i] = 0
		} else {
			img.pix[i] = byte(min(255, t/5))
		}
	}
}

// blur applies the 5x5 kernel [1 4 6 4 1] x [1 4 6 4 1] / 256 with clamped edges.
func blur(img *picture) *picture {
	w, h := img.w, img.h
	k := [5]int32{1, 4, 6, 4, 1}
	clamp := func(v, hi int) int { return max(0, min(hi, v)) }
	horiz := make([]int32, w*h*3) // horizontal sums, at most 16*255 = 4080
	for y := range h {
		row := img.pix[y*w*3 : (y+1)*w*3]
		out := horiz[y*w*3 : (y+1)*w*3]
		for x := range w {
			var r, g, b int32
			for d := -2; d <= 2; d++ {
				p := clamp(x+d, w-1) * 3
				kw := k[d+2]
				r += kw * int32(row[p])
				g += kw * int32(row[p+1])
				b += kw * int32(row[p+2])
			}
			out[x*3], out[x*3+1], out[x*3+2] = r, g, b
		}
	}
	res := &picture{w, h, make([]byte, w*h*3)}
	stride := w * 3
	for y := range h {
		var rows [5][]int32
		for d := -2; d <= 2; d++ {
			yy := clamp(y+d, h-1)
			rows[d+2] = horiz[yy*stride : (yy+1)*stride]
		}
		out := res.pix[y*stride : (y+1)*stride]
		for i := range stride {
			sum := rows[0][i] + 4*rows[1][i] + 6*rows[2][i] + 4*rows[3][i] + rows[4][i]
			out[i] = byte((sum + 128) / 256)
		}
	}
	return res
}

func crop(img *picture, x, y, w, h int) *picture {
	res := &picture{w, h, make([]byte, 0, w*h*3)}
	for row := y; row < y+h; row++ {
		start := (row*img.w + x) * 3
		res.pix = append(res.pix, img.pix[start:start+w*3]...)
	}
	return res
}

func run(args []string) error {
	var rc [4]int
	for i := range rc {
		n, err := strconv.Atoi(args[2+i])
		if err != nil {
			return err
		}
		rc[i] = n
	}
	img, err := readPPM(args[0])
	if err != nil {
		return err
	}
	brightness(img)
	contrast(img)
	out := crop(blur(img), rc[0], rc[1], rc[2], rc[3])

	shown := image.NewNRGBA(image.Rect(0, 0, out.w, out.h))
	for i := range out.w * out.h {
		copy(shown.Pix[i*4:], out.pix[i*3:i*3+3])
		shown.Pix[i*4+3] = 255
	}
	a := app.New()
	w := a.NewWindow("Photo")
	w.SetPadded(false)
	picture := canvas.NewImageFromImage(shown)
	picture.FillMode = canvas.ImageFillOriginal
	picture.ScaleMode = canvas.ImageScalePixels

	var runErr error
	w.SetContent(container.NewStack(picture, firstPaint(func() {
		defer finish(a)
		c := color.NRGBAModel.Convert(picture.Image.At(out.w/2, out.h/2)).(color.NRGBA) // from the shown image
		var file bytes.Buffer
		fmt.Fprintf(&file, "P6\n%d %d\n255\n", out.w, out.h)
		file.Write(out.pix)
		if runErr = os.WriteFile(args[1], file.Bytes(), 0o644); runErr != nil {
			return
		}
		var sums [3]int64
		for i, v := range out.pix {
			sums[i%3] += int64(v)
		}
		bw := bufio.NewWriter(os.Stdout)
		fmt.Fprintf(bw, "window=%s\nwidth=%d\nheight=%d\nsum_r=%d\nsum_g=%d\nsum_b=%d\ncenter=%d,%d:%d,%d,%d\n",
			w.Title(), out.w, out.h, sums[0], sums[1], sums[2], out.w/2, out.h/2, c.R, c.G, c.B)
		bw.Flush()
	})))
	w.Resize(fyne.NewSize(float32(out.w), float32(out.h)))
	w.Show()
	a.Run()
	return runErr
}

func main() {
	if len(os.Args) < 7 {
		fmt.Fprintln(os.Stderr, "usage: photo-edit input.ppm output.ppm x y w h")
		os.Exit(2)
	}
	if err := run(os.Args[1:7]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
