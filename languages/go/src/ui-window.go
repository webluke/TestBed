//go:build windows

// Task: ui-window - open a window with a label and a button, wait for the first paint, read the
// widgets back and exit.
//
// Approach (GUI tier 3, Win32): Go has no GUI toolkit in its standard library, so this calls the
// Windows API directly. The standard library's syscall package loads user32.dll at run time
// (syscall.NewLazyDLL) and syscall.NewCallback turns a Go function into the window procedure,
// so no C compiler (cgo) and no third-party package (golang.org/x/sys) is needed. The label is a
// STATIC control and the button a BUTTON control. After ShowWindow, UpdateWindow sends WM_PAINT
// straight to the window procedure; RedrawWindow(RDW_UPDATENOW|RDW_ALLCHILDREN) does the same for
// the two child controls. GetWindowTextW then reads the three texts back from the controls.
//
// Go notes: Win32 windows belong to the thread that created them, and the Go scheduler may move a
// goroutine between OS threads, so main locks itself to its thread first. Strings cross the API
// as NUL-terminated UTF-16 (syscall.UTF16PtrFromString / syscall.UTF16ToString). Windows only:
// on Linux and macOS, Go reaches Xlib or AppKit only through cgo, which needs a C compiler, and
// the syscall DLL loader used here does not exist there.
package main

import (
	"bufio"
	"fmt"
	"os"
	"runtime"
	"strconv"
	"syscall"
	"unsafe"
)

var (
	user32               = syscall.NewLazyDLL("user32.dll")
	kernel32             = syscall.NewLazyDLL("kernel32.dll")
	procRegisterClassExW = user32.NewProc("RegisterClassExW")
	procCreateWindowExW  = user32.NewProc("CreateWindowExW")
	procDefWindowProcW   = user32.NewProc("DefWindowProcW")
	procShowWindow       = user32.NewProc("ShowWindow")
	procUpdateWindow     = user32.NewProc("UpdateWindow")
	procRedrawWindow     = user32.NewProc("RedrawWindow")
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
	procGetModuleHandleW = kernel32.NewProc("GetModuleHandleW")
)

const (
	wsOverlappedWindow = 0x00CF0000
	wsChild            = 0x40000000
	wsVisible          = 0x10000000
	bsPushButton       = 0x00000000
	cwUseDefault       = -0x80000000 // CW_USEDEFAULT, (int)0x80000000
	swShow             = 5
	wmPaint            = 0x000F
	pmRemove           = 0x0001
	wmTimer            = 0x0113
	rdwInvalidate      = 0x0001
	rdwAllChildren     = 0x0080
	rdwUpdateNow       = 0x0100
	idcArrow           = 32512
	colorWindow        = 5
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

var painted bool // set by the window procedure when the main window handles WM_PAINT

func wndProc(hwnd uintptr, message uint32, wParam, lParam uintptr) uintptr {
	if message == wmPaint {
		painted = true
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

func createWindow(class, text string, style uint32, x, y, w, h int32, parent, instance uintptr) uintptr {
	hwnd, _, err := procCreateWindowExW.Call(0, uintptr(unsafe.Pointer(utf16(class))), uintptr(unsafe.Pointer(utf16(text))),
		uintptr(style), uintptr(x), uintptr(y), uintptr(w), uintptr(h), parent, 0, instance, 0)
	if hwnd == 0 {
		fmt.Fprintln(os.Stderr, "CreateWindowExW", class, "failed:", err)
		os.Exit(1)
	}
	return hwnd
}

// windowText reads a window's or control's text back with GetWindowTextW.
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
	instance, _, _ := procGetModuleHandleW.Call(0)
	cursor, _, _ := procLoadCursorW.Call(0, idcArrow)
	className := "BenchWindow"
	wc := wndClassEx{
		wndProc:    syscall.NewCallback(wndProc),
		instance:   instance,
		cursor:     cursor,
		background: colorWindow + 1,
		className:  utf16(className),
	}
	wc.size = uint32(unsafe.Sizeof(wc))
	if atom, _, err := procRegisterClassExW.Call(uintptr(unsafe.Pointer(&wc))); atom == 0 {
		fmt.Fprintln(os.Stderr, "RegisterClassExW failed:", err)
		os.Exit(1)
	}

	// Outer size for a 480x320 client area.
	r := rect{0, 0, 480, 320}
	procAdjustWindowRect.Call(uintptr(unsafe.Pointer(&r)), wsOverlappedWindow, 0)
	hwnd := createWindow(className, "Bench", wsOverlappedWindow, cwUseDefault, cwUseDefault,
		r.right-r.left, r.bottom-r.top, 0, instance)
	label := createWindow("STATIC", "Hello, World!", wsChild|wsVisible, 20, 40, 440, 24, hwnd, instance)
	button := createWindow("BUTTON", "Quit", wsChild|wsVisible|bsPushButton, 190, 100, 100, 32, hwnd, instance)

	procShowWindow.Call(hwnd, swShow)
	procUpdateWindow.Call(hwnd) // WM_PAINT for the frame window, handled before this returns
	procRedrawWindow.Call(hwnd, 0, 0, rdwInvalidate|rdwUpdateNow|rdwAllChildren)
	pumpMessages()
	if !painted {
		fmt.Fprintln(os.Stderr, "window was not painted")
		os.Exit(1)
	}

	w := bufio.NewWriter(os.Stdout)
	fmt.Fprintf(w, "window=%s\nlabel=%s\nbutton=%s\n", windowText(hwnd), windowText(label), windowText(button))
	w.Flush()
	holdForScreenshot()

	procDestroyWindow.Call(hwnd) // also destroys the child controls
	pumpMessages()
}
