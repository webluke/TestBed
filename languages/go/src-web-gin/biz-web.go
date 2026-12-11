// Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
// form posts, 303 after a save, 422 with an error list), as a Gin app.
//
// Third-party variant web-gin: Gin routes (gin.New(), release mode, no logger) on a net/http
// Server; path parameters come from Gin's router, query and form values from Gin's context
// (c.GetQueryArray, c.PostFormArray: a repeated key keeps its last value, as the contract says).
// The pages are the stdlib row's html/template templates and the records the same RWMutex-guarded
// map. Gin's trailing-slash and fixed-path redirects are off; an unknown path or method is the
// plain-text 404 from NoRoute (HandleMethodNotAllowed is off).
//
// Go notes: pages are rendered into a buffer and sent with an explicit Content-Length, because
// net/http would switch a body over 2 KiB to chunked encoding (so c.HTML, which streams, is not
// used). Gin parses the form with url.ParseQuery, which drops a pair containing a raw ';';
// browsers and the driver percent-encode ';', so that does not occur. Name length counts code
// points with utf8.RuneCountInString.
package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"html/template"
	"net/http"
	"os"
	"slices"
	"strconv"
	"strings"
	"sync"
	"unicode/utf8"

	"github.com/gin-gonic/gin"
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

// last returns the last of a repeated key's values ("" if absent).
func last(vs []string) string {
	if len(vs) == 0 {
		return ""
	}
	return vs[len(vs)-1]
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

func reply(c *gin.Context, status int, contentType string, body []byte) {
	c.Header("Content-Length", strconv.Itoa(len(body)))
	c.Data(status, contentType, body)
}

func notFound(c *gin.Context) { reply(c, 404, "text/plain", []byte("Not Found")) }

func render(c *gin.Context, status int, t *template.Template, data any) {
	var buf bytes.Buffer
	if err := t.Execute(&buf, data); err != nil {
		reply(c, 500, "text/plain", []byte(err.Error()))
		return
	}
	reply(c, status, "text/html; charset=utf-8", buf.Bytes())
}

func (a *app) renderEdit(c *gin.Context, status int, id int64, v formValues, saved bool, errs []string) {
	items := make([]errorItem, len(errs))
	for i, f := range errs {
		items[i] = errorItem{f, messages[f]}
	}
	render(c, status, editTmpl, struct {
		ID     int64
		V      formValues
		Saved  bool
		Errors []errorItem
	}{id, v, saved, items})
}

func (a *app) list(c *gin.Context) {
	pages := (len(a.ids) + pageSize - 1) / pageSize
	page := 1
	if vs, ok := c.GetQueryArray("page"); ok {
		text := last(vs)
		n, err := strconv.Atoi(text)
		if text == "" || strings.Trim(text, "0123456789") != "" || err != nil {
			notFound(c)
			return
		}
		page = n
	}
	if page < 1 || page > pages {
		notFound(c)
		return
	}
	a.mu.RLock()
	ids := a.ids[(page-1)*pageSize : min(page*pageSize, len(a.ids))]
	rows := make([]customer, len(ids))
	for i, id := range ids {
		rows[i] = a.customers[id]
	}
	a.mu.RUnlock()
	render(c, 200, listTmpl, struct {
		Page, Pages, Total, Prev, Next int
		Rows                           []customer
	}{page, pages, len(a.ids), page - 1, page + 1, rows})
}

func (a *app) edit(c *gin.Context) {
	id, ok := a.customerID(c.Param("id"))
	if !ok {
		notFound(c)
		return
	}
	a.mu.RLock()
	cu := a.customers[id]
	a.mu.RUnlock()
	v := formValues{cu.Name, cu.Email, cu.Phone, strconv.FormatInt(cu.CreditLimit, 10), cu.Notes, cu.Active}
	a.renderEdit(c, 200, id, v, last(c.QueryArray("saved")) == "1", nil)
}

func (a *app) save(c *gin.Context) {
	id, ok := a.customerID(c.Param("id"))
	if !ok {
		notFound(c)
		return
	}
	form := func(key string) string { return last(c.PostFormArray(key)) }
	_, active := c.GetPostFormArray("active")
	v := formValues{form("name"), form("email"), form("phone"), form("credit_limit"), form("notes"), active}
	if errs := validate(v); errs != nil {
		a.renderEdit(c, 422, id, v, false, errs)
		return
	}
	limit, _ := strconv.ParseInt(v.CreditLimit, 10, 64)
	a.mu.Lock()
	a.customers[id] = customer{id, v.Name, v.Email, v.Phone, limit, v.Active, v.Notes}
	a.mu.Unlock()
	c.Header("Location", fmt.Sprintf("/customers/%d/edit?saved=1", id))
	c.Header("Content-Length", "0")
	c.Status(303)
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

	gin.SetMode(gin.ReleaseMode)
	r := gin.New()
	r.RedirectTrailingSlash = false
	r.RedirectFixedPath = false
	srv := &http.Server{Addr: "127.0.0.1:" + port, Handler: r}
	stopped := make(chan struct{})
	r.GET("/", a.list)
	r.GET("/customers/:id/edit", a.edit)
	r.POST("/customers/:id", a.save)
	r.GET("/shutdown", func(c *gin.Context) {
		reply(c, 200, "text/plain", []byte("bye"))
		// Shutdown waits for this handler to return, so it must run on another goroutine.
		go func() {
			srv.Shutdown(context.Background())
			close(stopped)
		}()
	})
	r.NoRoute(notFound)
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
