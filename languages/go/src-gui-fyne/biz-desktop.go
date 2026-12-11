// Task: biz-desktop - customer records desktop client: load customers from the records server,
// show them in a list and an edit form, validate and save two edits, read the widgets back.
//
// Third-party variant gui-fyne: the GUI is Fyne 2 (OpenGL through GLFW, cgo): a widget.List (the
// standard, virtual list: rows come from Length/CreateItem/UpdateItem callbacks over a slice of
// item texts), and a form of a Label (id), four Entry fields, a Check, a multi-line Entry
// (notes) and a Save Button, side by side in an HSplit. Values go into the widgets with SetText /
// SetChecked and are read back from Entry.Text / Check.Checked; a list item's text is read back
// through the list's own row callbacks. The steps run on Fyne's main goroutine (fyne.Do), after
// the first paint (a transparent canvas.Raster whose generator the GL painter calls while
// painting), so the requests block the UI loop as the stdlib rows' do.
//
// Everything that is not GUI is the stdlib row's code (src/biz-desktop.go): net/http's Client
// (Proxy: nil) for GET /customers and customer A's PUT, hand-written HTTP/1.1 over net.Dial for
// customer B, encoding/json with the PUT body as a struct in contract field order.
package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"image"
	"io"
	"net"
	"net/http"
	"net/textproto"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"fyne.io/fyne/v2"
	"fyne.io/fyne/v2/app"
	"fyne.io/fyne/v2/canvas"
	"fyne.io/fyne/v2/container"
	"fyne.io/fyne/v2/widget"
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

// ---- Fyne ----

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

// window holds the Fyne window and its widgets.
type window struct {
	win                        fyne.Window
	items                      []string
	list                       *widget.List
	idLabel                    *widget.Label
	name, email, phone, credit *widget.Entry
	active                     *widget.Check
	notes                      *widget.Entry
}

// newWindow creates the "Customers" window (800x600) with the list and the form.
func newWindow(a fyne.App, items []string) *window {
	w := &window{win: a.NewWindow("Customers"), items: items}
	w.list = widget.NewList(
		func() int { return len(w.items) },
		func() fyne.CanvasObject { return widget.NewLabel("0000 template") },
		func(i widget.ListItemID, o fyne.CanvasObject) { o.(*widget.Label).SetText(w.items[i]) })
	w.idLabel = widget.NewLabel("")
	w.name, w.email, w.phone, w.credit = widget.NewEntry(), widget.NewEntry(), widget.NewEntry(), widget.NewEntry()
	w.active = widget.NewCheck("Active", nil)
	w.notes = widget.NewMultiLineEntry()
	form := widget.NewForm(
		widget.NewFormItem("Id", w.idLabel),
		widget.NewFormItem("Name", w.name),
		widget.NewFormItem("Email", w.email),
		widget.NewFormItem("Phone", w.phone),
		widget.NewFormItem("Credit limit", w.credit),
		widget.NewFormItem("", w.active),
		widget.NewFormItem("Notes", w.notes))
	split := container.NewHSplit(w.list, container.NewVBox(form, widget.NewButton("Save", nil)))
	w.win.SetContent(split)
	w.win.Resize(fyne.NewSize(800, 600))
	return w
}

// itemText reads a list item's text through the list's own row callbacks.
func (w *window) itemText(i int) string {
	row := w.list.CreateItem()
	w.list.UpdateItem(i, row)
	return row.(*widget.Label).Text
}

func (w *window) setItemText(i int, s string) {
	w.items[i] = s
	w.list.RefreshItem(i)
}

func (w *window) select_(id int64) {
	w.list.Select(int(id - 1))
	w.list.ScrollTo(int(id - 1))
}

func (w *window) setField(field string, raw json.RawMessage) error {
	if field == "active" {
		var on bool
		if err := json.Unmarshal(raw, &on); err != nil {
			return err
		}
		w.active.SetChecked(on)
		return nil
	}
	var s string
	if err := json.Unmarshal(raw, &s); err != nil {
		return err
	}
	switch field {
	case "name":
		w.name.SetText(s)
	case "email":
		w.email.SetText(s)
	case "phone":
		w.phone.SetText(s)
	case "credit_limit":
		w.credit.SetText(s)
	case "notes":
		w.notes.SetText(s)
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
	w.select_(c.ID)
	w.idLabel.SetText(strconv.FormatInt(c.ID, 10))
	v := valuesOf(c)
	w.name.SetText(v.Name)
	w.email.SetText(v.Email)
	w.phone.SetText(v.Phone)
	w.credit.SetText(v.CreditLimit)
	w.active.SetChecked(v.Active)
	w.notes.SetText(v.Notes)
}

// read takes the six values back from the widgets.
func (w *window) read() formValues {
	return formValues{Name: w.name.Text, Email: w.email.Text, Phone: w.phone.Text,
		CreditLimit: w.credit.Text, Notes: w.notes.Text, Active: w.active.Checked}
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

// steps does 3.-5. of the task once the window has been painted.
func steps(w *window, customers []customer, ed edits, addr, base string) error {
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
	w.select_(b)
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

	// 5. Read everything back from the widgets.
	form := w.read()
	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	fmt.Fprintf(out, "window=%s\n", esc(w.win.Title()))
	fmt.Fprintf(out, "customers=%d\n", w.list.Length())
	fmt.Fprintf(out, "a.id=%d\na.errors=%s\na.status=%d\n", a, strings.Join(aErrors, ","), aStatus)
	fmt.Fprintf(out, "b.id=%d\nb.status=%d\n", b, bStatus)
	fmt.Fprintf(out, "list.a=%s\nlist.b=%s\n", esc(w.itemText(int(a-1))), esc(w.itemText(int(b-1))))
	fmt.Fprintf(out, "form.id=%s\n", esc(w.idLabel.Text))
	fmt.Fprintf(out, "form.name=%s\nform.email=%s\nform.phone=%s\nform.credit_limit=%s\nform.active=%t\nform.notes=%s\n",
		esc(form.Name), esc(form.Email), esc(form.Phone), esc(form.CreditLimit), form.Active, esc(form.Notes))
	return nil
}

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

	// 2. The window; the rest runs after its first paint.
	a := app.New()
	items := make([]string, len(customers))
	for i, c := range customers {
		items[i] = fmt.Sprintf("%d %s", c.ID, c.Name)
	}
	w := newWindow(a, items)
	var stepsErr error
	w.win.SetContent(container.NewStack(w.win.Content(), firstPaint(func() {
		if stepsErr = steps(w, customers, ed, addr, base); stepsErr != nil {
			a.Quit()
			return
		}
		finish(a)
	})))
	w.win.Show()
	a.Run()
	return stepsErr
}

func main() {
	if len(os.Args) < 3 {
		fmt.Fprintln(os.Stderr, "usage: biz-desktop port edits-path")
		os.Exit(2)
	}
	if err := run(os.Args[1], os.Args[2]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
