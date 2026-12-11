//go:build windows

// Task: ui-list - fill the standard Win32 LISTBOX with every line of a file, select and show the
// middle item, wait for the paint, read the control back and exit.
//
// Approach (GUI tier 3, Win32): like ui-window, user32.dll is called through the standard
// library's syscall package (NewLazyDLL + NewCallback; no cgo, no golang.org/x/sys). The items
// are added the normal Win32 way for a bulk load: LB_INITSTORAGE to pre-allocate, WM_SETREDRAW
// off, LB_ADDSTRING in a loop, WM_SETREDRAW on. LB_SETCURSEL selects index N/2 and scrolls it into
// view. After ShowWindow + UpdateWindow (and RedrawWindow with RDW_UPDATENOW|RDW_ALLCHILDREN for
// the list itself) the count, texts and selection are read back with LB_GETCOUNT,
// LB_GETTEXTLEN/LB_GETTEXT and LB_GETCURSEL.
//
// Go notes: every SendMessageW is a syscall through the Go runtime's system-call path, which costs
// more than a direct C call; that overhead is part of what this measures. The main goroutine is
// locked to its OS thread because Win32 windows belong to their creating thread. Windows only, for
// the same reason as ui-window (Linux/macOS would need cgo and a C compiler).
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

var (
	user32               = syscall.NewLazyDLL("user32.dll")
	kernel32             = syscall.NewLazyDLL("kernel32.dll")
	procRegisterClassExW = user32.NewProc("RegisterClassExW")
	procCreateWindowExW  = user32.NewProc("CreateWindowExW")
	procDefWindowProcW   = user32.NewProc("DefWindowProcW")
	procShowWindow       = user32.NewProc("ShowWindow")
	procUpdateWindow     = user32.NewProc("UpdateWindow")
	procRedrawWindow     = user32.NewProc("RedrawWindow")
	procSendMessageW     = user32.NewProc("SendMessageW")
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
	wsVScroll          = 0x00200000
	wsBorder           = 0x00800000
	lbsNotify          = 0x0001
	lbsNoIntegralHgt   = 0x0100
	cwUseDefault       = -0x80000000 // CW_USEDEFAULT, (int)0x80000000
	swShow             = 5
	wmPaint            = 0x000F
	wmSetRedraw        = 0x000B
	lbAddString        = 0x0180
	lbSetCurSel        = 0x0186
	lbGetCurSel        = 0x0188
	lbGetText          = 0x0189
	lbGetTextLen       = 0x018A
	lbGetCount         = 0x018B
	lbInitStorage      = 0x01A8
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

var painted bool // set when the main window handles WM_PAINT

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

func send(hwnd uintptr, message uint32, wParam, lParam uintptr) uintptr {
	r, _, _ := procSendMessageW.Call(hwnd, uintptr(message), wParam, lParam)
	return r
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

// itemText reads item i back from the list box (LB_GETTEXTLEN + LB_GETTEXT).
func itemText(list uintptr, i int) string {
	n := send(list, lbGetTextLen, uintptr(i), 0)
	buf := make([]uint16, n+1)
	send(list, lbGetText, uintptr(i), uintptr(unsafe.Pointer(&buf[0])))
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
	data, err := os.ReadFile(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	data = bytes.ReplaceAll(data, []byte("\r\n"), []byte("\n"))
	lines := bytes.Split(bytes.TrimSuffix(data, []byte("\n")), []byte("\n"))

	instance, _, _ := procGetModuleHandleW.Call(0)
	cursor, _, _ := procLoadCursorW.Call(0, idcArrow)
	className := "BenchListWindow"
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

	r := rect{0, 0, 480, 640}
	procAdjustWindowRect.Call(uintptr(unsafe.Pointer(&r)), wsOverlappedWindow, 0)
	hwnd := createWindow(className, "Bench List", wsOverlappedWindow, cwUseDefault, cwUseDefault,
		r.right-r.left, r.bottom-r.top, 0, instance)
	list := createWindow("LISTBOX", "", wsChild|wsVisible|wsVScroll|wsBorder|lbsNotify|lbsNoIntegralHgt,
		0, 0, 480, 640, hwnd, instance)

	// Bulk load: pre-allocate, turn redraw off, add every line, turn redraw back on.
	send(list, lbInitStorage, uintptr(len(lines)), uintptr(len(data)*2))
	send(list, wmSetRedraw, 0, 0)
	for _, line := range lines {
		send(list, lbAddString, 0, uintptr(unsafe.Pointer(utf16(string(line)))))
	}
	send(list, wmSetRedraw, 1, 0)
	mid := len(lines) / 2
	send(list, lbSetCurSel, uintptr(mid), 0) // selects and scrolls the item into view

	procShowWindow.Call(hwnd, swShow)
	procUpdateWindow.Call(hwnd)
	procRedrawWindow.Call(hwnd, 0, 0, rdwInvalidate|rdwUpdateNow|rdwAllChildren)
	pumpMessages()
	if !painted {
		fmt.Fprintln(os.Stderr, "window was not painted")
		os.Exit(1)
	}

	count := int(send(list, lbGetCount, 0, 0))
	selected := int(send(list, lbGetCurSel, 0, 0))
	w := bufio.NewWriter(os.Stdout)
	fmt.Fprintf(w, "items=%d\nfirst=%s\nlast=%s\nselected=%s\n",
		count, itemText(list, 0), itemText(list, count-1), itemText(list, selected))
	w.Flush()
	holdForScreenshot()

	procDestroyWindow.Call(hwnd)
	pumpMessages()
}
