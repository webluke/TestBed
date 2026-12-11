//go:build windows

// Task: biz-desktop - customer records desktop client: load customers from the records server,
// show them in a list and an edit form, validate and save two edits, read the widgets back.
//
// GUI: tier 3, Win32 through the standard syscall package, as in ui-window and ui-list: a
// LISTBOX (bulk-filled with LB_INITSTORAGE + LB_ADDSTRING while WM_SETREDRAW is off), a STATIC
// label for the id, four single-line EDIT controls, an auto check box (BUTTON with
// BS_AUTOCHECKBOX), a multi-line EDIT for the notes and a Save push button. Values are put into
// the widgets with SetWindowTextW / BM_SETCHECK and read back with GetWindowTextW / BM_GETCHECK;
// the multi-line edit uses "\r\n", so "\n" is converted on the way in and back on the way out.
// The save step is the function the Save button would run, called directly (as a test driver
// would), so no input events are synthesised.
//
// HTTP: customer A uses net/http's Client (the standard HTTP client API) for GET /customers and
// the PUT; customer B is loaded and saved with hand-written HTTP/1.1 requests over net.Dial TCP
// connections. JSON: encoding/json; the PUT body is a struct, so its field order is fixed. Its
// strings may come out with <-style escapes for <, > and &, which the wire contract allows.
// The client's Transport has Proxy: nil, so proxy settings never apply to the local server.
//
// Go notes: main locks itself to its OS thread because Win32 windows belong to the thread that
// created them; strings cross the API as NUL-terminated UTF-16. Windows only: on Linux and macOS
// Go reaches Xlib or AppKit only through cgo, which needs a C compiler.
package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/textproto"
	"os"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"unicode/utf8"
	"unsafe"
)

// ---- data and validation ----

type customer struct {
	ID          int64  `json:"id"`
	Name        string `json:"name"`
	Email       string `json:"email"`
	Phone       string `json:"phone"`
	CreditLimit int64  `json:"credit_limit"`
	Active      bool   `json:"active"`
	Notes       string `json:"notes"`
}

// formValues are the six editable values as the widgets hold them.
type formValues struct {
	Name, Email, Phone, CreditLimit, Notes string
	Active                                 bool
}

func valuesOf(c customer) formValues {
	return formValues{c.Name, c.Email, c.Phone, strconv.FormatInt(c.CreditLimit, 10), c.Notes, c.Active}
}

// validate applies the shared biz-desktop/biz-web rules; it returns the failing fields in order.
func validate(v formValues) []string {
	var errs []string
	if n := utf8.RuneCountInString(v.Name); n < 1 || n > 100 {
		errs = append(errs, "name")
	}
	at := strings.IndexByte(v.Email, '@')
	domain := v.Email[at+1:]
	if strings.Count(v.Email, "@") != 1 || at < 1 || len(domain) < 3 || !strings.Contains(domain[1:len(domain)-1], ".") {
		errs = append(errs, "email")
	}
	c := v.CreditLimit
	if n, err := strconv.Atoi(c); len(c) < 1 || len(c) > 7 || strings.Trim(c, "0123456789") != "" || err != nil || n > 1000000 {
		errs = append(errs, "credit_limit")
	}
	return errs
}

// putBody is the PUT body: the seven fields in contract order, credit_limit as a JSON integer.
func putBody(id int64, v formValues) []byte {
	limit, _ := strconv.ParseInt(v.CreditLimit, 10, 64)
	b, _ := json.Marshal(customer{id, v.Name, v.Email, v.Phone, limit, v.Active, v.Notes})
	return b
}

// ---- HTTP: the client API (customer A) ----

var client = &http.Client{Transport: &http.Transport{Proxy: nil}}

func apiGetCustomers(base string) ([]customer, error) {
	resp, err := client.Get(base + "/customers")
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return nil, fmt.Errorf("GET /customers: status %d", resp.StatusCode)
	}
	var file struct {
		Customers []customer `json:"customers"`
	}
	err = json.NewDecoder(resp.Body).Decode(&file)
	return file.Customers, err
}

func apiPut(base string, id int64, body []byte) (int, error) {
	req, err := http.NewRequest("PUT", fmt.Sprintf("%s/customers/%d", base, id), bytes.NewReader(body))
	if err != nil {
		return 0, err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		return 0, err
	}
	defer resp.Body.Close()
	io.Copy(io.Discard, resp.Body)
	return resp.StatusCode, nil
}

// ---- HTTP: hand-written over a raw TCP socket (customer B) ----

// rawRequest sends one HTTP/1.1 request with "Connection: close" on a new TCP connection and
// returns the status code and body (Content-Length bytes, or everything until the server closes).
func rawRequest(addr, method, path string, body []byte) (int, []byte, error) {
	conn, err := net.Dial("tcp", addr)
	if err != nil {
		return 0, nil, err
	}
	defer conn.Close()
	var req bytes.Buffer
	fmt.Fprintf(&req, "%s %s HTTP/1.1\r\nHost: %s\r\n", method, path, addr)
	if body != nil {
		fmt.Fprintf(&req, "Content-Type: application/json\r\nContent-Length: %d\r\n", len(body))
	}
	req.WriteString("Connection: close\r\n\r\n")
	req.Write(body)
	if _, err := conn.Write(req.Bytes()); err != nil {
		return 0, nil, err
	}

	rd := bufio.NewReader(conn)
	statusLine, err := rd.ReadString('\n')
	if err != nil {
		return 0, nil, err
	}
	parts := strings.Fields(statusLine) // "HTTP/1.1 200 OK"
	if len(parts) < 2 {
		return 0, nil, fmt.Errorf("bad status line %q", statusLine)
	}
	status, err := strconv.Atoi(parts[1])
	if err != nil {
		return 0, nil, err
	}
	length := -1
	for {
		line, err := rd.ReadString('\n')
		if err != nil {
			return 0, nil, err
		}
		line = strings.TrimRight(line, "\r\n")
		if line == "" {
			break
		}
		name, value, _ := strings.Cut(line, ":")
		if textproto.CanonicalMIMEHeaderKey(strings.TrimSpace(name)) == "Content-Length" {
			if length, err = strconv.Atoi(strings.TrimSpace(value)); err != nil {
				return 0, nil, err
			}
		}
	}
	var respBody []byte
	if length >= 0 {
		respBody = make([]byte, length)
		_, err = io.ReadFull(rd, respBody)
	} else {
		respBody, err = io.ReadAll(rd)
	}
	return status, respBody, err
}

// ---- Win32 ----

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
	procSetWindowTextW   = user32.NewProc("SetWindowTextW")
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
	wsBorder           = 0x00800000
	wsVScroll          = 0x00200000
	wsTabStop          = 0x00010000
	esMultiline        = 0x0004
	esAutoVScroll      = 0x0040
	esAutoHScroll      = 0x0080
	esWantReturn       = 0x1000
	bsPushButton       = 0x0000
	bsAutoCheckBox     = 0x0003
	lbsNotify          = 0x0001
	cwUseDefault       = -0x80000000 // CW_USEDEFAULT, (int)0x80000000
	swShow             = 5
	wmPaint            = 0x000F
	wmSetRedraw        = 0x000B
	pmRemove           = 0x0001
	wmTimer            = 0x0113
	rdwInvalidate      = 0x0001
	rdwAllChildren     = 0x0080
	rdwUpdateNow       = 0x0100
	idcArrow           = 32512
	colorWindow        = 5
	bmGetCheck         = 0x00F0
	bmSetCheck         = 0x00F1
	lbAddString        = 0x0180
	lbInsertString     = 0x0181
	lbDeleteString     = 0x0182
	lbSetCurSel        = 0x0186
	lbGetText          = 0x0189
	lbGetTextLen       = 0x018A
	lbGetCount         = 0x018B
	lbInitStorage      = 0x01A8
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
		panic(err) // the data contains no NUL characters
	}
	return p
}

func send(hwnd uintptr, message uint32, wParam, lParam uintptr) uintptr {
	r, _, _ := procSendMessageW.Call(hwnd, uintptr(message), wParam, lParam)
	return r
}

func setText(hwnd uintptr, s string) {
	procSetWindowTextW.Call(hwnd, uintptr(unsafe.Pointer(utf16(s))))
}

func getText(hwnd uintptr) string {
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

// window holds the handles of the main window and its controls.
type window struct {
	instance, hwnd, list, idLabel     uintptr
	name, email, phone, credit, notes uintptr
	active, save                      uintptr
}

func (w *window) child(class, text string, style uint32, x, y, cx, cy int32) uintptr {
	h, _, err := procCreateWindowExW.Call(0, uintptr(unsafe.Pointer(utf16(class))), uintptr(unsafe.Pointer(utf16(text))),
		uintptr(style|wsChild|wsVisible), uintptr(x), uintptr(y), uintptr(cx), uintptr(cy), w.hwnd, 0, w.instance, 0)
	if h == 0 {
		panic(fmt.Sprintf("CreateWindowExW %s failed: %v", class, err))
	}
	return h
}

// newWindow creates the "Customers" window (800x600 client area) with the list and the form.
func newWindow() (*window, error) {
	w := &window{}
	w.instance, _, _ = procGetModuleHandleW.Call(0)
	cursor, _, _ := procLoadCursorW.Call(0, idcArrow)
	className := "BenchCustomers"
	wc := wndClassEx{wndProc: syscall.NewCallback(wndProc), instance: w.instance, cursor: cursor,
		background: colorWindow + 1, className: utf16(className)}
	wc.size = uint32(unsafe.Sizeof(wc))
	if atom, _, err := procRegisterClassExW.Call(uintptr(unsafe.Pointer(&wc))); atom == 0 {
		return nil, fmt.Errorf("RegisterClassExW failed: %v", err)
	}
	r := rect{0, 0, 800, 600}
	procAdjustWindowRect.Call(uintptr(unsafe.Pointer(&r)), wsOverlappedWindow, 0)
	cw := cwUseDefault
	hwnd, _, err := procCreateWindowExW.Call(0, uintptr(unsafe.Pointer(utf16(className))), uintptr(unsafe.Pointer(utf16("Customers"))),
		wsOverlappedWindow, uintptr(cw), uintptr(cw), uintptr(r.right-r.left), uintptr(r.bottom-r.top), 0, 0, w.instance, 0)
	if hwnd == 0 {
		return nil, fmt.Errorf("CreateWindowExW failed: %v", err)
	}
	w.hwnd = hwnd
	w.list = w.child("LISTBOX", "", wsBorder|wsVScroll|lbsNotify, 10, 10, 300, 580)
	labels := []string{"Id", "Name", "Email", "Phone", "Credit limit", "Notes"}
	for i, l := range labels {
		w.child("STATIC", l, 0, 330, 14+int32(i)*36, 100, 20)
	}
	w.idLabel = w.child("STATIC", "", 0, 440, 14, 200, 20)
	edit := uint32(wsBorder | wsTabStop | esAutoHScroll)
	w.name = w.child("EDIT", "", edit, 440, 46, 340, 24)
	w.email = w.child("EDIT", "", edit, 440, 82, 340, 24)
	w.phone = w.child("EDIT", "", edit, 440, 118, 340, 24)
	w.credit = w.child("EDIT", "", edit, 440, 154, 340, 24)
	w.notes = w.child("EDIT", "", wsBorder|wsTabStop|wsVScroll|esMultiline|esAutoVScroll|esWantReturn, 440, 190, 340, 200)
	w.active = w.child("BUTTON", "Active", wsTabStop|bsAutoCheckBox, 440, 400, 200, 24)
	w.save = w.child("BUTTON", "Save", wsTabStop|bsPushButton, 440, 440, 100, 32)
	return w, nil
}

// fillList adds one item per customer, the bulk-load way (no redraw until the end).
func (w *window) fillList(items []string) {
	total := 0
	for _, s := range items {
		total += len(s) + 1
	}
	send(w.list, wmSetRedraw, 0, 0)
	send(w.list, lbInitStorage, uintptr(len(items)), uintptr(total*2))
	for _, s := range items {
		send(w.list, lbAddString, 0, uintptr(unsafe.Pointer(utf16(s))))
	}
	send(w.list, wmSetRedraw, 1, 0)
}

func (w *window) itemText(i int) string {
	n := send(w.list, lbGetTextLen, uintptr(i), 0)
	buf := make([]uint16, n+1)
	send(w.list, lbGetText, uintptr(i), uintptr(unsafe.Pointer(&buf[0])))
	return syscall.UTF16ToString(buf)
}

// setItemText replaces the text of list item i (a list box has no "set text": delete + insert).
func (w *window) setItemText(i int, s string) {
	send(w.list, lbDeleteString, uintptr(i), 0)
	send(w.list, lbInsertString, uintptr(i), uintptr(unsafe.Pointer(utf16(s))))
	send(w.list, lbSetCurSel, uintptr(i), 0)
}

func (w *window) setActive(on bool) {
	var v uintptr
	if on {
		v = 1 // BST_CHECKED
	}
	send(w.active, bmSetCheck, v, 0)
}

// setNotes puts text into the multi-line edit, which uses "\r\n" line breaks.
func (w *window) setNotes(s string) { setText(w.notes, strings.ReplaceAll(s, "\n", "\r\n")) }

// setField sets one editable value, given as JSON from the edits file, into its widget.
func (w *window) setField(field string, raw json.RawMessage) error {
	if field == "active" {
		var on bool
		if err := json.Unmarshal(raw, &on); err != nil {
			return err
		}
		w.setActive(on)
		return nil
	}
	var s string
	if err := json.Unmarshal(raw, &s); err != nil {
		return err
	}
	switch field {
	case "name":
		setText(w.name, s)
	case "email":
		setText(w.email, s)
	case "phone":
		setText(w.phone, s)
	case "credit_limit":
		setText(w.credit, s)
	case "notes":
		w.setNotes(s)
	default:
		return fmt.Errorf("unknown field %q", field)
	}
	return nil
}

func (w *window) setFields(fields map[string]json.RawMessage) error {
	for f, raw := range fields { // each field has its own widget, so the order does not matter
		if err := w.setField(f, raw); err != nil {
			return err
		}
	}
	return nil
}

// fill selects item id-1 and fills the form from a record.
func (w *window) fill(c customer) {
	send(w.list, lbSetCurSel, uintptr(c.ID-1), 0)
	setText(w.idLabel, strconv.FormatInt(c.ID, 10))
	v := valuesOf(c)
	setText(w.name, v.Name)
	setText(w.email, v.Email)
	setText(w.phone, v.Phone)
	setText(w.credit, v.CreditLimit)
	w.setActive(v.Active)
	w.setNotes(v.Notes)
}

// read takes the six values back from the widgets.
func (w *window) read() formValues {
	return formValues{
		Name: getText(w.name), Email: getText(w.email), Phone: getText(w.phone),
		CreditLimit: getText(w.credit),
		Notes:       strings.ReplaceAll(getText(w.notes), "\r\n", "\n"),
		Active:      send(w.active, bmGetCheck, 0, 0) == 1,
	}
}

// ---- the program ----

type edits struct {
	A struct {
		ID      int64                      `json:"id"`
		Invalid map[string]json.RawMessage `json:"invalid"`
		Valid   map[string]json.RawMessage `json:"valid"`
	} `json:"a"`
	B struct {
		ID    int64                      `json:"id"`
		Valid map[string]json.RawMessage `json:"valid"`
	} `json:"b"`
}

// esc escapes a printed value: backslash, newline and tab become two characters each.
var esc = strings.NewReplacer(`\`, `\\`, "\n", `\n`, "\t", `\t`).Replace

func run(port, editsPath string) error {
	data, err := os.ReadFile(editsPath)
	if err != nil {
		return err
	}
	var ed edits
	if err := json.Unmarshal(data, &ed); err != nil {
		return err
	}
	addr := "127.0.0.1:" + port
	base := "http://" + addr

	// 1. Load with the HTTP client API.
	customers, err := apiGetCustomers(base)
	if err != nil {
		return err
	}

	// 2. The window.
	w, err := newWindow()
	if err != nil {
		return err
	}
	defer func() {
		holdForScreenshot()            // runs after out.Flush (deferred later)
		procDestroyWindow.Call(w.hwnd) // also destroys the child controls
		pumpMessages()
	}()
	items := make([]string, len(customers))
	for i, c := range customers {
		items[i] = fmt.Sprintf("%d %s", c.ID, c.Name)
	}
	w.fillList(items)
	procShowWindow.Call(w.hwnd, swShow)
	procUpdateWindow.Call(w.hwnd)
	procRedrawWindow.Call(w.hwnd, 0, 0, rdwInvalidate|rdwUpdateNow|rdwAllChildren)
	pumpMessages()
	if !painted {
		return errors.New("window was not painted")
	}

	// 3. Customer A over the HTTP client API.
	a := ed.A.ID
	w.fill(customers[a-1])
	if err := w.setFields(ed.A.Invalid); err != nil {
		return err
	}
	aErrors := validate(w.read())
	if len(aErrors) == 0 {
		return errors.New("customer A: the invalid edit passed validation")
	}
	if err := w.setFields(ed.A.Valid); err != nil {
		return err
	}
	va := w.read()
	if errs := validate(va); errs != nil {
		return fmt.Errorf("customer A: valid edit rejected: %v", errs)
	}
	aStatus, err := apiPut(base, a, putBody(a, va))
	if err != nil {
		return err
	}
	w.setItemText(int(a-1), fmt.Sprintf("%d %s", a, va.Name))

	// 4. Customer B over hand-written HTTP/1.1 on raw sockets.
	b := ed.B.ID
	send(w.list, lbSetCurSel, uintptr(b-1), 0)
	status, body, err := rawRequest(addr, "GET", fmt.Sprintf("/customers/%d", b), nil)
	if err != nil {
		return err
	}
	if status != 200 {
		return fmt.Errorf("GET /customers/%d: status %d", b, status)
	}
	var cb customer
	if err := json.Unmarshal(body, &cb); err != nil {
		return err
	}
	w.fill(cb)
	if err := w.setFields(ed.B.Valid); err != nil {
		return err
	}
	vb := w.read()
	if errs := validate(vb); errs != nil {
		return fmt.Errorf("customer B: valid edit rejected: %v", errs)
	}
	bStatus, _, err := rawRequest(addr, "PUT", fmt.Sprintf("/customers/%d", b), putBody(b, vb))
	if err != nil {
		return err
	}
	w.setItemText(int(b-1), fmt.Sprintf("%d %s", b, vb.Name))
	pumpMessages()

	// 5. Read everything back from the widgets.
	form := w.read()
	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	fmt.Fprintf(out, "window=%s\n", esc(getText(w.hwnd)))
	fmt.Fprintf(out, "customers=%d\n", send(w.list, lbGetCount, 0, 0))
	fmt.Fprintf(out, "a.id=%d\na.errors=%s\na.status=%d\n", a, strings.Join(aErrors, ","), aStatus)
	fmt.Fprintf(out, "b.id=%d\nb.status=%d\n", b, bStatus)
	fmt.Fprintf(out, "list.a=%s\nlist.b=%s\n", esc(w.itemText(int(a-1))), esc(w.itemText(int(b-1))))
	fmt.Fprintf(out, "form.id=%s\n", esc(getText(w.idLabel)))
	fmt.Fprintf(out, "form.name=%s\nform.email=%s\nform.phone=%s\nform.credit_limit=%s\nform.active=%t\nform.notes=%s\n",
		esc(form.Name), esc(form.Email), esc(form.Phone), esc(form.CreditLimit), form.Active, esc(form.Notes))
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
	if len(os.Args) < 3 {
		fmt.Fprintln(os.Stderr, "usage: biz-desktop port edits-path")
		os.Exit(2)
	}
	if err := run(os.Args[1], os.Args[2]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
