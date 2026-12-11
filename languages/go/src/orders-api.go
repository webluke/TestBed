// Task: orders-api - JSON REST service for orders with a status workflow and an append-only
// journal that is replayed on start-up.
//
// Approach: net/http serves the routes from one handler that splits the path itself (exact
// matching, 404 for everything else, including other methods). encoding/json does the JSON:
// request bodies are decoded into map[string]json.RawMessage first, so each field's *raw text*
// can be checked ("integer" = a JSON number without fraction or exponent, which a plain decode
// into int64 or float64 cannot tell apart), and responses are struct values whose field order
// is the struct's. One sync.Mutex guards the orders, the id counter and the journal: a change
// takes the lock, applies the change, writes its journal line, then releases the lock and
// answers, so ids are dense and the journal order is the order of the changes.
//
// Go notes: net/http runs every connection on its own goroutine (the normal Go server model).
// The journal is an *os.File opened for appending; File.Write is an unbuffered write system
// call, so each line reaches the OS before the response is sent (no fsync, as the spec says).
// encoding/json escapes <, > and & as < etc.; the spec leaves string escaping free.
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

func reply(w http.ResponseWriter, status int, contentType string, body []byte) {
	h := w.Header()
	h.Set("Content-Type", contentType)
	h.Set("Content-Length", strconv.Itoa(len(body)))
	w.WriteHeader(status)
	w.Write(body)
}

func replyJSON(w http.ResponseWriter, status int, v any) {
	b, err := json.Marshal(v)
	if err != nil {
		status, b = 500, []byte(`{"error":"internal"}`)
	}
	reply(w, status, "application/json", b)
}

func replyError(w http.ResponseWriter, status int, code string) {
	replyJSON(w, status, map[string]string{"error": code})
}

func (s *store) handle(w http.ResponseWriter, r *http.Request) {
	segs := strings.Split(r.URL.Path, "/")
	switch {
	case r.Method == "POST" && r.URL.Path == "/orders":
		body, _ := io.ReadAll(r.Body)
		o, status, code := s.checkOrder(body)
		if o == nil {
			replyError(w, status, code)
			return
		}
		s.mu.Lock()
		o.ID = s.nextID
		s.applyCreate(o)
		err := s.writeJournal(journalEntry{Op: "create", Order: o})
		b, _ := json.Marshal(o)
		s.mu.Unlock()
		if err != nil {
			replyError(w, 500, "journal")
			return
		}
		w.Header().Set("Location", "/orders/"+strconv.FormatInt(o.ID, 10))
		reply(w, 201, "application/json", b)

	case r.Method == "GET" && len(segs) == 3 && segs[1] == "orders":
		id, ok := pathID(segs[2])
		s.mu.Lock()
		o := s.orders[id]
		var b []byte
		if ok && o != nil {
			b, _ = json.Marshal(o)
		}
		s.mu.Unlock()
		if b == nil {
			replyError(w, 404, "not_found")
			return
		}
		reply(w, 200, "application/json", b)

	case r.Method == "GET" && len(segs) == 4 && segs[1] == "customers" && segs[3] == "orders":
		cid, ok := pathID(segs[2])
		if !ok || !s.customers[cid] {
			replyError(w, 404, "not_found")
			return
		}
		limit := 10
		if q := r.URL.Query(); q.Has("limit") {
			text := q["limit"][len(q["limit"])-1] // a repeated key keeps its last value
			n, err := strconv.Atoi(text)
			if text == "" || strings.Trim(text, "0123456789") != "" || err != nil || n < 1 || n > 100 {
				replyError(w, 400, "bad_request")
				return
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
		reply(w, 200, "application/json", b)

	case r.Method == "PATCH" && len(segs) == 3 && segs[1] == "orders":
		body, _ := io.ReadAll(r.Body)
		id, ok := pathID(segs[2])
		s.mu.Lock()
		o := s.orders[id]
		s.mu.Unlock()
		if !ok || o == nil {
			replyError(w, 404, "not_found")
			return
		}
		req, ok := jsonObject(body)
		status, okS := jsonString(req["status"])
		if !json.Valid(body) || !ok || !okS || !statuses[status] {
			replyError(w, 400, "bad_request")
			return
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
			replyError(w, 500, "journal")
		case b == nil:
			replyError(w, 409, "invalid_transition")
		default:
			reply(w, 200, "application/json", b)
		}

	default:
		replyError(w, 404, "not_found")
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
		s.handle(w, r)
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
