// Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
// form posts, 303 after a save, 422 with an error list).
//
// Approach: Go's first-party web stack: net/http serves the routes (one handler that splits
// the path itself, so matching is exact), html/template renders the two pages, encoding/json
// loads the customers file. The records live in memory behind a sync.RWMutex; a valid post
// replaces the customer's record under the write lock.
//
// Go notes: html/template escapes contextually: text in a cell or <textarea> and quoted
// attribute values are HTML-escaped ("'" becomes &#39;, "+" &#43;), which the spec allows.
// The form body is decoded by hand as the spec describes (pairs split on '&', key and value
// on the first '=', then url.QueryUnescape for '+' and %XX), because url.ParseQuery rejects a
// raw ';' in a pair instead of keeping it. A repeated key keeps its last value. Name length
// counts code points with utf8.RuneCountInString. net/http runs each connection on its own
// goroutine.
package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"html/template"
	"io"
	"net/http"
	"net/url"
	"os"
	"slices"
	"strconv"
	"strings"
	"sync"
	"unicode/utf8"
)

const pageSize = 50

type customer struct {
	ID          int64  `json:"id"`
	Name        string `json:"name"`
	Email       string `json:"email"`
	Phone       string `json:"phone"`
	CreditLimit int64  `json:"credit_limit"`
	Active      bool   `json:"active"`
	Notes       string `json:"notes"`
}

// formValues are the six editable values as text (credit limit) and a flag (active).
type formValues struct {
	Name, Email, Phone, CreditLimit, Notes string
	Active                                 bool
}

var messages = map[string]string{
	"name":         "Name must be 1 to 100 characters.",
	"email":        "Email must look like name@example.com.",
	"credit_limit": "Credit limit must be a whole number from 0 to 1000000.",
}

type errorItem struct{ Field, Message string }

var listTmpl = template.Must(template.New("list").Parse(`<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Customers</title></head><body>
<h1>Customers</h1>
<table data-page="{{.Page}}" data-pages="{{.Pages}}" data-total="{{.Total}}">
<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>
{{range .Rows}}<tr data-id="{{.ID}}"><td data-field="name">{{.Name}}</td><td data-field="email">{{.Email}}</td><td data-field="credit_limit">{{.CreditLimit}}</td><td data-field="active">{{if .Active}}yes{{else}}no{{end}}</td><td><a href="/customers/{{.ID}}/edit">Edit</a></td></tr>
{{end}}</table>
<p>{{if gt .Page 1}}<a href="/?page={{.Prev}}">Previous</a> {{end}}{{if lt .Page .Pages}}<a href="/?page={{.Next}}">Next</a>{{end}}</p>
</body></html>
`))

var editTmpl = template.Must(template.New("edit").Parse(`<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Edit customer {{.ID}}</title></head><body>
<h1>Customer {{.ID}}</h1>
{{if .Saved}}<p data-saved="1">Saved</p>
{{end}}{{if .Errors}}<ul data-errors="{{len .Errors}}">
{{range .Errors}}<li data-error="{{.Field}}">{{.Message}}</li>
{{end}}</ul>
{{end}}<form method="post" action="/customers/{{.ID}}">
<label>Name <input type="text" name="name" value="{{.V.Name}}"></label><br>
<label>Email <input type="text" name="email" value="{{.V.Email}}"></label><br>
<label>Phone <input type="text" name="phone" value="{{.V.Phone}}"></label><br>
<label>Credit limit <input type="text" name="credit_limit" value="{{.V.CreditLimit}}"></label><br>
<label><input type="checkbox" name="active" value="1"{{if .V.Active}} checked{{end}}> Active</label><br>
<label>Notes <textarea name="notes">{{.V.Notes}}</textarea></label><br>
<button type="submit">Save</button>
</form>
<p><a href="/">Back to the list</a></p>
</body></html>
`))

type app struct {
	mu        sync.RWMutex
	customers map[int64]customer
	ids       []int64 // ascending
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

// parseForm decodes an application/x-www-form-urlencoded body as browsers encode it.
func parseForm(body string) map[string]string {
	form := map[string]string{}
	for pair := range strings.SplitSeq(body, "&") {
		if pair == "" {
			continue
		}
		k, v, _ := strings.Cut(pair, "=")
		if dk, err := url.QueryUnescape(k); err == nil {
			k = dk
		}
		if dv, err := url.QueryUnescape(v); err == nil {
			v = dv
		}
		form[k] = v
	}
	return form
}

// lastValue returns the last value of a query key ("" if absent), like a dict built from the pairs.
func lastValue(q url.Values, key string) string {
	if vs := q[key]; len(vs) > 0 {
		return vs[len(vs)-1]
	}
	return ""
}

// customerID parses a decimal path segment and checks that the customer exists.
func (a *app) customerID(seg string) (int64, bool) {
	if seg == "" || strings.Trim(seg, "0123456789") != "" {
		return 0, false
	}
	id, err := strconv.ParseInt(seg, 10, 64)
	if err != nil {
		return 0, false
	}
	a.mu.RLock()
	_, ok := a.customers[id]
	a.mu.RUnlock()
	return id, ok
}

func reply(w http.ResponseWriter, status int, contentType string, body []byte) {
	h := w.Header()
	if contentType != "" {
		h.Set("Content-Type", contentType)
	}
	h.Set("Content-Length", strconv.Itoa(len(body)))
	w.WriteHeader(status)
	w.Write(body)
}

func notFound(w http.ResponseWriter) { reply(w, 404, "text/plain", []byte("Not Found")) }

func render(w http.ResponseWriter, status int, t *template.Template, data any) {
	var buf bytes.Buffer
	if err := t.Execute(&buf, data); err != nil {
		reply(w, 500, "text/plain", []byte(err.Error()))
		return
	}
	reply(w, status, "text/html; charset=utf-8", buf.Bytes())
}

func (a *app) renderEdit(w http.ResponseWriter, status int, id int64, v formValues, saved bool, errs []string) {
	items := make([]errorItem, len(errs))
	for i, f := range errs {
		items[i] = errorItem{f, messages[f]}
	}
	render(w, status, editTmpl, struct {
		ID     int64
		V      formValues
		Saved  bool
		Errors []errorItem
	}{id, v, saved, items})
}

func (a *app) handle(w http.ResponseWriter, r *http.Request) {
	path := r.URL.Path
	segs := strings.Split(path, "/")
	switch {
	case r.Method == "GET" && path == "/":
		pages := (len(a.ids) + pageSize - 1) / pageSize
		page := 1
		if q := r.URL.Query(); q.Has("page") {
			text := lastValue(q, "page")
			n, err := strconv.Atoi(text)
			if text == "" || strings.Trim(text, "0123456789") != "" || err != nil {
				notFound(w)
				return
			}
			page = n
		}
		if page < 1 || page > pages {
			notFound(w)
			return
		}
		a.mu.RLock()
		ids := a.ids[(page-1)*pageSize : min(page*pageSize, len(a.ids))]
		rows := make([]customer, len(ids))
		for i, id := range ids {
			rows[i] = a.customers[id]
		}
		a.mu.RUnlock()
		render(w, 200, listTmpl, struct {
			Page, Pages, Total, Prev, Next int
			Rows                           []customer
		}{page, pages, len(a.ids), page - 1, page + 1, rows})

	case r.Method == "GET" && len(segs) == 4 && segs[1] == "customers" && segs[3] == "edit":
		id, ok := a.customerID(segs[2])
		if !ok {
			notFound(w)
			return
		}
		a.mu.RLock()
		c := a.customers[id]
		a.mu.RUnlock()
		v := formValues{c.Name, c.Email, c.Phone, strconv.FormatInt(c.CreditLimit, 10), c.Notes, c.Active}
		a.renderEdit(w, 200, id, v, lastValue(r.URL.Query(), "saved") == "1", nil)

	case r.Method == "POST" && len(segs) == 3 && segs[1] == "customers":
		body, _ := io.ReadAll(r.Body)
		id, ok := a.customerID(segs[2])
		if !ok {
			notFound(w)
			return
		}
		form := parseForm(string(body))
		_, active := form["active"]
		v := formValues{form["name"], form["email"], form["phone"], form["credit_limit"], form["notes"], active}
		if errs := validate(v); errs != nil {
			a.renderEdit(w, 422, id, v, false, errs)
			return
		}
		limit, _ := strconv.ParseInt(v.CreditLimit, 10, 64)
		a.mu.Lock()
		a.customers[id] = customer{id, v.Name, v.Email, v.Phone, limit, v.Active, v.Notes}
		a.mu.Unlock()
		w.Header().Set("Location", fmt.Sprintf("/customers/%d/edit?saved=1", id))
		reply(w, 303, "", nil)

	default:
		notFound(w)
	}
}

func run(port, customersPath string) error {
	data, err := os.ReadFile(customersPath)
	if err != nil {
		return err
	}
	var file struct {
		Customers []customer `json:"customers"`
	}
	if err := json.Unmarshal(data, &file); err != nil {
		return err
	}
	a := &app{customers: map[int64]customer{}}
	for _, c := range file.Customers {
		a.customers[c.ID] = c
		a.ids = append(a.ids, c.ID)
	}
	slices.Sort(a.ids)

	srv := &http.Server{Addr: "127.0.0.1:" + port}
	stopped := make(chan struct{})
	srv.Handler = http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == "GET" && r.URL.Path == "/shutdown" {
			reply(w, 200, "text/plain", []byte("bye"))
			// Shutdown waits for this handler to return, so it must run on another goroutine.
			go func() {
				srv.Shutdown(context.Background())
				close(stopped)
			}()
			return
		}
		a.handle(w, r)
	})
	if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	<-stopped // ListenAndServe returns as soon as Shutdown starts; wait for it to finish
	return nil
}

func main() {
	if len(os.Args) < 3 {
		fmt.Fprintln(os.Stderr, "usage: biz-web port customers-path")
		os.Exit(2)
	}
	if err := run(os.Args[1], os.Args[2]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
