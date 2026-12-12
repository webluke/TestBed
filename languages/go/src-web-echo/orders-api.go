// Task: orders-api - JSON REST service for orders with a status workflow and an append-only
// journal that is replayed on start-up, as an Echo app.
//
// Third-party variant web-echo: Echo v5 routes on a net/http Server: POST /orders, GET and PATCH
// /orders/:id, GET /customers/:id/orders; unknown paths (404) and other methods (Echo's 405) end
// in the HTTPErrorHandler, which answers the contract's 404 not_found. The store, the journal and
// the request checks are the stdlib row's code: bodies are read raw and decoded into
// map[string]json.RawMessage so each field's raw text can be checked ("integer" = no fraction or
// exponent, which binding into int64 cannot report as the contract's codes). One sync.Mutex
// guards ids, state and the journal; each journal line is one unbuffered File.Write, so it
// reaches the OS before the response (no fsync).
//
// Go notes: replies are marshalled first and sent with an explicit Content-Length, because
// net/http would switch a body over 2 KiB to chunked encoding (so c.JSON, which streams, is not
// used). encoding/json escapes <, > and & as \u003c etc.; the spec leaves string escaping free.
package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"strings"
	"sync"

	"github.com/labstack/echo/v5"
)

type orderLine struct {
	SKU string `json:"sku"`
	Qty int64  `json:"qty"`
}

type order struct {
	ID         int64       `json:"id"`
	CustomerID int64       `json:"customer_id"`
	Status     string      `json:"status"`
	Lines      []orderLine `json:"lines"`
	TotalQty   int64       `json:"total_qty"`
}

type journalEntry struct {
	Op     string `json:"op"`
	Order  *order `json:"order,omitempty"`
	ID     int64  `json:"id,omitempty"`
	Status string `json:"status,omitempty"`
}

var (
	skuRE       = regexp.MustCompile(`^[A-Z]{3}-[0-9]{4}$`)
	transitions = map[[2]string]bool{{"new", "paid"}: true, {"paid", "shipped"}: true, {"new", "cancelled"}: true}
	statuses    = map[string]bool{"new": true, "paid": true, "shipped": true, "cancelled": true}
)

type store struct {
	mu         sync.Mutex
	customers  map[int64]bool
	orders     map[int64]*order
	byCustomer map[int64][]int64 // order ids per customer, ascending
	nextID     int64
	journal    *os.File
}

func (s *store) applyCreate(o *order) {
	s.orders[o.ID] = o
	s.byCustomer[o.CustomerID] = append(s.byCustomer[o.CustomerID], o.ID)
	s.nextID = max(s.nextID, o.ID+1)
}

// replay rebuilds the state from the journal; a last line without "\n" is ignored.
func (s *store) replay(path string) error {
	data, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	} else if err != nil {
		return err
	}
	lines := bytes.Split(data, []byte("\n"))
	for _, line := range lines[:len(lines)-1] {
		var e journalEntry
		if err := json.Unmarshal(line, &e); err != nil {
			return fmt.Errorf("journal: %w", err)
		}
		if e.Op == "create" {
			s.applyCreate(e.Order)
		} else if o := s.orders[e.ID]; o != nil {
			o.Status = e.Status
		}
	}
	return nil
}

// writeJournal appends one line; the caller holds the lock.
func (s *store) writeJournal(e journalEntry) error {
	b, err := json.Marshal(e)
	if err != nil {
		return err
	}
	_, err = s.journal.Write(append(b, '\n'))
	return err
}

// jsonInt parses raw JSON text that must be an integer: digits with an optional minus sign,
// no fraction or exponent. Values beyond int64 saturate (they fail every range check anyway).
func jsonInt(raw json.RawMessage) (int64, bool) {
	text := string(bytes.TrimSpace(raw))
	digits := strings.TrimPrefix(text, "-")
	if digits == "" || strings.Trim(digits, "0123456789") != "" {
		return 0, false
	}
	n, err := strconv.ParseInt(text, 10, 64)
	if err != nil && !errors.Is(err, strconv.ErrRange) {
		return 0, false
	}
	return n, true
}

// jsonObject decodes raw JSON that must be an object into its fields.
func jsonObject(raw []byte) (map[string]json.RawMessage, bool) {
	raw = bytes.TrimSpace(raw)
	if len(raw) == 0 || raw[0] != '{' {
		return nil, false
	}
	var m map[string]json.RawMessage
	return m, json.Unmarshal(raw, &m) == nil
}

// jsonString decodes raw JSON that must be a string.
func jsonString(raw json.RawMessage) (string, bool) {
	var s string
	raw = bytes.TrimSpace(raw)
	if len(raw) == 0 || raw[0] != '"' || json.Unmarshal(raw, &s) != nil {
		return "", false
	}
	return s, true
}

// checkOrder validates a POST /orders body; it returns the order or an HTTP status + error code.
func (s *store) checkOrder(body []byte) (*order, int, string) {
	if !json.Valid(body) {
		return nil, 400, "bad_request"
	}
	req, ok := jsonObject(body)
	if !ok {
		return nil, 400, "bad_request"
	}
	cid, ok := jsonInt(req["customer_id"])
	if !ok {
		return nil, 400, "bad_request"
	}
	var rawLines []json.RawMessage
	if l := bytes.TrimSpace(req["lines"]); len(l) == 0 || l[0] != '[' || json.Unmarshal(l, &rawLines) != nil {
		return nil, 400, "bad_request"
	}
	lines := make([]orderLine, 0, len(rawLines))
	for _, rl := range rawLines {
		fields, ok := jsonObject(rl)
		if !ok {
			return nil, 400, "bad_request"
		}
		sku, ok1 := jsonString(fields["sku"])
		qty, ok2 := jsonInt(fields["qty"])
		if !ok1 || !ok2 {
			return nil, 400, "bad_request"
		}
		lines = append(lines, orderLine{sku, qty})
	}
	if !s.customers[cid] {
		return nil, 422, "unknown_customer"
	}
	if len(lines) < 1 || len(lines) > 50 {
		return nil, 422, "invalid_lines"
	}
	var total int64
	for _, l := range lines {
		if !skuRE.MatchString(l.SKU) {
			return nil, 422, "invalid_sku"
		}
		if l.Qty < 1 || l.Qty > 999 {
			return nil, 422, "invalid_qty"
		}
		total += l.Qty
	}
	return &order{CustomerID: cid, Status: "new", Lines: lines, TotalQty: total}, 0, ""
}

// pathID parses a decimal id from a path segment; anything else is not found.
func pathID(seg string) (int64, bool) {
	if seg == "" || strings.Trim(seg, "0123456789") != "" {
		return 0, false
	}
	n, err := strconv.ParseInt(seg, 10, 64)
	return n, err == nil
}

func reply(c *echo.Context, status int, contentType string, body []byte) error {
	c.Response().Header().Set("Content-Length", strconv.Itoa(len(body)))
	return c.Blob(status, contentType, body)
}

func replyJSON(c *echo.Context, status int, v any) error {
	b, err := json.Marshal(v)
	if err != nil {
		status, b = 500, []byte(`{"error":"internal"}`)
	}
	return reply(c, status, "application/json", b)
}

func replyError(c *echo.Context, status int, code string) error {
	return replyJSON(c, status, map[string]string{"error": code})
}

func (s *store) create(c *echo.Context) error {
	body, _ := io.ReadAll(c.Request().Body)
	o, status, code := s.checkOrder(body)
	if o == nil {
		return replyError(c, status, code)
	}
	s.mu.Lock()
	o.ID = s.nextID
	s.applyCreate(o)
	err := s.writeJournal(journalEntry{Op: "create", Order: o})
	b, _ := json.Marshal(o)
	s.mu.Unlock()
	if err != nil {
		return replyError(c, 500, "journal")
	}
	c.Response().Header().Set("Location", "/orders/"+strconv.FormatInt(o.ID, 10))
	return reply(c, 201, "application/json", b)
}

func (s *store) read(c *echo.Context) error {
	id, ok := pathID(c.Param("id"))
	s.mu.Lock()
	o := s.orders[id]
	var b []byte
	if ok && o != nil {
		b, _ = json.Marshal(o)
	}
	s.mu.Unlock()
	if b == nil {
		return replyError(c, 404, "not_found")
	}
	return reply(c, 200, "application/json", b)
}

func (s *store) customerOrders(c *echo.Context) error {
	cid, ok := pathID(c.Param("id"))
	if !ok || !s.customers[cid] {
		return replyError(c, 404, "not_found")
	}
	limit := 10
	if vs, ok := c.QueryParams()["limit"]; ok {
		text := vs[len(vs)-1] // a repeated key keeps its last value
		n, err := strconv.Atoi(text)
		if text == "" || strings.Trim(text, "0123456789") != "" || err != nil || n < 1 || n > 100 {
			return replyError(c, 400, "bad_request")
		}
		limit = n
	}
	s.mu.Lock()
	ids := s.byCustomer[cid]
	list := make([]*order, 0, min(limit, len(ids)))
	for i := len(ids) - 1; i >= 0 && len(list) < limit; i-- { // highest id first
		list = append(list, s.orders[ids[i]])
	}
	b, _ := json.Marshal(struct {
		CustomerID int64    `json:"customer_id"`
		Orders     []*order `json:"orders"`
	}{cid, list})
	s.mu.Unlock()
	return reply(c, 200, "application/json", b)
}

func (s *store) change(c *echo.Context) error {
	body, _ := io.ReadAll(c.Request().Body)
	id, ok := pathID(c.Param("id"))
	s.mu.Lock()
	o := s.orders[id]
	s.mu.Unlock()
	if !ok || o == nil {
		return replyError(c, 404, "not_found")
	}
	req, ok := jsonObject(body)
	status, okS := jsonString(req["status"])
	if !json.Valid(body) || !ok || !okS || !statuses[status] {
		return replyError(c, 400, "bad_request")
	}
	s.mu.Lock()
	var b []byte
	var err error
	if transitions[[2]string{o.Status, status}] {
		o.Status = status
		err = s.writeJournal(journalEntry{Op: "status", ID: id, Status: status})
		b, _ = json.Marshal(o)
	}
	s.mu.Unlock()
	switch {
	case err != nil:
		return replyError(c, 500, "journal")
	case b == nil:
		return replyError(c, 409, "invalid_transition")
	default:
		return reply(c, 200, "application/json", b)
	}
}

func run(port, customersPath, journalPath string) error {
	data, err := os.ReadFile(customersPath)
	if err != nil {
		return err
	}
	var file struct {
		Customers []struct {
			ID int64 `json:"id"`
		} `json:"customers"`
	}
	if err := json.Unmarshal(data, &file); err != nil {
		return err
	}
	s := &store{customers: map[int64]bool{}, orders: map[int64]*order{}, byCustomer: map[int64][]int64{}, nextID: 1}
	for _, c := range file.Customers {
		s.customers[c.ID] = true
	}
	if err := s.replay(journalPath); err != nil {
		return err
	}
	if s.journal, err = os.OpenFile(journalPath, os.O_WRONLY|os.O_CREATE|os.O_APPEND, 0o644); err != nil {
		return err
	}
	defer s.journal.Close()

	r := echo.NewWithConfig(echo.Config{
		// 404 (no route) and 405 (wrong method) both become the contract's 404 not_found.
		HTTPErrorHandler: func(c *echo.Context, _ error) { replyError(c, 404, "not_found") },
	})
	srv := &http.Server{Addr: "127.0.0.1:" + port, Handler: r}
	stopped := make(chan struct{})
	r.POST("/orders", s.create)
	r.GET("/orders/:id", s.read)
	r.PATCH("/orders/:id", s.change)
	r.GET("/customers/:id/orders", s.customerOrders)
	r.GET("/shutdown", func(c *echo.Context) error {
		// Shutdown waits for this handler to return, so it must run on another goroutine.
		go func() {
			srv.Shutdown(context.Background())
			close(stopped)
		}()
		return reply(c, 200, "text/plain", []byte("bye"))
	})
	if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	<-stopped // ListenAndServe returns as soon as Shutdown starts; wait for it to finish
	return nil
}

func main() {
	if len(os.Args) < 4 {
		fmt.Fprintln(os.Stderr, "usage: orders-api port customers-path journal-path")
		os.Exit(2)
	}
	if err := run(os.Args[1], os.Args[2], os.Args[3]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
