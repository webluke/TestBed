//go:build windows

// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, shown in a
// window, one pixel read back from the window's bitmap, the result saved as PPM.
//
// Approach: the image maths is plain integer code over []byte slices: one pass for brightness,
// one for contrast, then the blur as two separable passes (a horizontal [1 4 6 4 1] sum into an
// []int32 buffer, then the vertical sum, rounded once at the end), each over the whole image
// with clamped edges; then the crop rectangle is copied out. The display is GUI tier 3, Win32:
// the cropped image is copied into a 32-bit top-down DIB section (gdi32 CreateDIBSection), and
// the window procedure BitBlts it to the window in WM_PAINT. The centre pixel is read back from
// the DIB section's own bits, which are the image object the window shows (the spec's "the DIB
// section's bits"), not from the screen.
//
// Go notes: as in ui-window, Go's standard library has no GUI toolkit, so user32.dll and
// gdi32.dll are called through the standard syscall package (NewLazyDLL, NewCallback) without
// cgo or golang.org/x/sys, and main locks itself to its OS thread because Win32 windows belong
// to the thread that created them. The DIB section's memory belongs to Windows; unsafe.Slice
// gives a Go view of it. Windows only, for the reasons given in ui-window.go.
package main

import (
	"bufio"
	"bytes"
	"fmt"
	"os"
	"runtime"
	"strconv"
	"syscall"
	"unsafe"
)

// ---- image maths ----

type image struct {
	w, h int
	pix  []byte // RGB, row-major
}

// readPPM parses a binary P6 file: magic, width, height, maxval, one whitespace byte, pixels.
func readPPM(path string) (*image, error) {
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
	return &image{w, h, data[pos : pos+w*h*3]}, nil
}

func brightness(img *image) {
	for i, v := range img.pix {
		img.pix[i] = byte(min(255, int(v)+20))
	}
}

func contrast(img *image) {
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
func blur(img *image) *image {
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
	res := &image{w, h, make([]byte, w*h*3)}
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

func crop(img *image, x, y, w, h int) *image {
	res := &image{w, h, make([]byte, 0, w*h*3)}
	for row := y; row < y+h; row++ {
		start := (row*img.w + x) * 3
		res.pix = append(res.pix, img.pix[start:start+w*3]...)
	}
	return res
}

// ---- Win32 ----

var (
	user32               = syscall.NewLazyDLL("user32.dll")
	gdi32                = syscall.NewLazyDLL("gdi32.dll")
	kernel32             = syscall.NewLazyDLL("kernel32.dll")
	procRegisterClassExW = user32.NewProc("RegisterClassExW")
	procCreateWindowExW  = user32.NewProc("CreateWindowExW")
	procDefWindowProcW   = user32.NewProc("DefWindowProcW")
	procShowWindow       = user32.NewProc("ShowWindow")
	procUpdateWindow     = user32.NewProc("UpdateWindow")
	procGetWindowTextW   = user32.NewProc("GetWindowTextW")
	procGetWindowTextLen = user32.NewProc("GetWindowTextLengthW")
	procDestroyWindow    = user32.NewProc("DestroyWindow")
	procPeekMessageW     = user32.NewProc("PeekMessageW")
	procTranslateMessage = user32.NewProc("TranslateMessage")
	procDispatchMessageW = user32.NewProc("DispatchMessageW")
	procGetMessageW      = user32.NewProc("GetMessageW")
	procSetTimer         = user32.NewProc("SetTimer")
	procLoadCursorW      = user32.NewProc("LoadCursorW")
	procAdjustWindowRect = user32.NewProc("AdjustWindowRect")
	procBeginPaint       = user32.NewProc("BeginPaint")
	procEndPaint         = user32.NewProc("EndPaint")
	procCreateDIBSection = gdi32.NewProc("CreateDIBSection")
	procCreateCompatDC   = gdi32.NewProc("CreateCompatibleDC")
	procSelectObject     = gdi32.NewProc("SelectObject")
	procBitBlt           = gdi32.NewProc("BitBlt")
	procDeleteDC         = gdi32.NewProc("DeleteDC")
	procDeleteObject     = gdi32.NewProc("DeleteObject")
	procGetModuleHandleW = kernel32.NewProc("GetModuleHandleW")
)

const (
	wsOverlappedWindow = 0x00CF0000
	cwUseDefault       = -0x80000000 // CW_USEDEFAULT, (int)0x80000000
	swShow             = 5
	wmPaint            = 0x000F
	pmRemove           = 0x0001
	wmTimer            = 0x0113
	idcArrow           = 32512
	srcCopy            = 0x00CC0020
	biRGB              = 0
	dibRGBColors       = 0
)

type wndClassEx struct {
	size       uint32
	style      uint32
	wndProc    uintptr
	clsExtra   int32
	wndExtra   int32
	instance   uintptr
	icon       uintptr
	cursor     uintptr
	background uintptr
	menuName   *uint16
	className  *uint16
	iconSm     uintptr
}

type rect struct{ left, top, right, bottom int32 }

type msg struct {
	hwnd    uintptr
	message uint32
	wParam  uintptr
	lParam  uintptr
	time    uint32
	pt      struct{ x, y int32 }
	private uint32
}

type paintStruct struct {
	hdc         uintptr
	erase       int32
	paint       rect
	restore     int32
	incUpdate   int32
	rgbReserved [32]byte
}

type bitmapInfoHeader struct {
	size          uint32
	width, height int32
	planes        uint16
	bitCount      uint16
	compression   uint32
	sizeImage     uint32
	xPelsPerMeter int32
	yPelsPerMeter int32
	clrUsed       uint32
	clrImportant  uint32
}

// State the window procedure needs: the DIB section and its size.
var (
	dib        uintptr
	dibW, dibH int32
	painted    bool
)

func wndProc(hwnd uintptr, message uint32, wParam, lParam uintptr) uintptr {
	if message == wmPaint {
		var ps paintStruct
		hdc, _, _ := procBeginPaint.Call(hwnd, uintptr(unsafe.Pointer(&ps)))
		mem, _, _ := procCreateCompatDC.Call(hdc)
		old, _, _ := procSelectObject.Call(mem, dib)
		procBitBlt.Call(hdc, 0, 0, uintptr(dibW), uintptr(dibH), mem, 0, 0, srcCopy)
		procSelectObject.Call(mem, old)
		procDeleteDC.Call(mem)
		procEndPaint.Call(hwnd, uintptr(unsafe.Pointer(&ps)))
		painted = true
		return 0
	}
	r, _, _ := procDefWindowProcW.Call(hwnd, uintptr(message), wParam, lParam)
	return r
}

func utf16(s string) *uint16 {
	p, err := syscall.UTF16PtrFromString(s)
	if err != nil {
		panic(err)
	}
	return p
}

func windowText(hwnd uintptr) string {
	n, _, _ := procGetWindowTextLen.Call(hwnd)
	buf := make([]uint16, n+1)
	procGetWindowTextW.Call(hwnd, uintptr(unsafe.Pointer(&buf[0])), uintptr(len(buf)))
	return syscall.UTF16ToString(buf)
}

func pumpMessages() {
	var m msg
	for {
		r, _, _ := procPeekMessageW.Call(uintptr(unsafe.Pointer(&m)), 0, 0, 0, pmRemove)
		if r == 0 {
			return
		}
		procTranslateMessage.Call(uintptr(unsafe.Pointer(&m)))
		procDispatchMessageW.Call(uintptr(unsafe.Pointer(&m)))
	}
}

// newDIB creates a 32-bit top-down DIB section holding img (bytes B, G, R, unused per pixel)
// and returns its handle and a Go view of its bits.
func newDIB(img *image) (uintptr, []byte, error) {
	bi := bitmapInfoHeader{width: int32(img.w), height: -int32(img.h), planes: 1, bitCount: 32, compression: biRGB}
	bi.size = uint32(unsafe.Sizeof(bi))
	var bits unsafe.Pointer
	h, _, err := procCreateDIBSection.Call(0, uintptr(unsafe.Pointer(&bi)), dibRGBColors, uintptr(unsafe.Pointer(&bits)), 0, 0)
	if h == 0 || bits == nil {
		return 0, nil, fmt.Errorf("CreateDIBSection failed: %v", err)
	}
	view := unsafe.Slice((*byte)(bits), img.w*img.h*4)
	for i := range img.w * img.h {
		view[i*4] = img.pix[i*3+2]
		view[i*4+1] = img.pix[i*3+1]
		view[i*4+2] = img.pix[i*3]
		view[i*4+3] = 0
	}
	return h, view, nil
}

// show opens the "Photo" window with img at 1:1, waits for the first paint and returns the
// window title and the centre pixel read from the DIB section; close destroys the window.
func show(img *image) (title string, center [3]byte, close func(), err error) {
	instance, _, _ := procGetModuleHandleW.Call(0)
	cursor, _, _ := procLoadCursorW.Call(0, idcArrow)
	className := "BenchPhoto"
	wc := wndClassEx{wndProc: syscall.NewCallback(wndProc), instance: instance, cursor: cursor, className: utf16(className)}
	wc.size = uint32(unsafe.Sizeof(wc))
	if atom, _, e := procRegisterClassExW.Call(uintptr(unsafe.Pointer(&wc))); atom == 0 {
		return "", center, nil, fmt.Errorf("RegisterClassExW failed: %v", e)
	}
	var bits []byte
	if dib, bits, err = newDIB(img); err != nil {
		return "", center, nil, err
	}
	dibW, dibH = int32(img.w), int32(img.h)

	r := rect{0, 0, dibW, dibH} // outer size for a w x h client area
	procAdjustWindowRect.Call(uintptr(unsafe.Pointer(&r)), wsOverlappedWindow, 0)
	cw := cwUseDefault
	hwnd, _, e := procCreateWindowExW.Call(0, uintptr(unsafe.Pointer(utf16(className))), uintptr(unsafe.Pointer(utf16("Photo"))),
		wsOverlappedWindow, uintptr(cw), uintptr(cw), uintptr(r.right-r.left), uintptr(r.bottom-r.top), 0, 0, instance, 0)
	if hwnd == 0 {
		return "", center, nil, fmt.Errorf("CreateWindowExW failed: %v", e)
	}
	procShowWindow.Call(hwnd, swShow)
	procUpdateWindow.Call(hwnd) // sends WM_PAINT straight to wndProc
	pumpMessages()
	if !painted {
		return "", center, nil, fmt.Errorf("window was not painted")
	}

	p := ((img.h/2)*img.w + img.w/2) * 4 // B, G, R in the DIB
	center = [3]byte{bits[p+2], bits[p+1], bits[p]}
	close = func() {
		holdForScreenshot() // deferred: runs after stdout is flushed
		procDestroyWindow.Call(hwnd)
		pumpMessages()
		procDeleteObject.Call(dib)
	}
	return windowText(hwnd), center, close, nil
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

	title, center, closeWindow, err := show(out)
	if err != nil {
		return err
	}
	defer closeWindow()

	var file bytes.Buffer
	fmt.Fprintf(&file, "P6\n%d %d\n255\n", out.w, out.h)
	file.Write(out.pix)
	if err := os.WriteFile(args[1], file.Bytes(), 0o644); err != nil {
		return err
	}
	var sums [3]int64
	for i, v := range out.pix {
		sums[i%3] += int64(v)
	}
	w := bufio.NewWriter(os.Stdout)
	defer w.Flush()
	fmt.Fprintf(w, "window=%s\nwidth=%d\nheight=%d\nsum_r=%d\nsum_g=%d\nsum_b=%d\ncenter=%d,%d:%d,%d,%d\n",
		title, out.w, out.h, sums[0], sums[1], sums[2], out.w/2, out.h/2, center[0], center[1], center[2])
	return nil
}

// holdForScreenshot exists only for screenshots (bench shots): with BENCH_HOLD_MS set, the window
// stays up that long with the message loop running; our thread timer's WM_TIMER ends the loop
// (other components may run thread timers of their own on this thread).
func holdForScreenshot() {
	ms, err := strconv.Atoi(os.Getenv("BENCH_HOLD_MS"))
	if err != nil {
		return
	}
	id, _, _ := procSetTimer.Call(0, 0, uintptr(ms), 0)
	var m msg
	for {
		r, _, _ := procGetMessageW.Call(uintptr(unsafe.Pointer(&m)), 0, 0, 0)
		if int32(r) <= 0 || (m.message == wmTimer && m.hwnd == 0 && m.wParam == id) {
			return
		}
		procTranslateMessage.Call(uintptr(unsafe.Pointer(&m)))
		procDispatchMessageW.Call(uintptr(unsafe.Pointer(&m)))
	}
}

func main() {
	runtime.LockOSThread()
	if len(os.Args) < 7 {
		fmt.Fprintln(os.Stderr, "usage: photo-edit input.ppm output.ppm x y w h")
		os.Exit(2)
	}
	if err := run(os.Args[1:7]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
