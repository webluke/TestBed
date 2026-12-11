// Task: http - minimal HTTP server using the standard library's net/http.
//
// Approach: one http.Server with a single handler that switches on the URL path. /json builds
// its body with strconv.Append* into a byte slice. /shutdown writes "bye", then a goroutine calls
// Server.Shutdown, which stops the listener and waits for in-flight responses (including the
// "bye" itself) to finish; main waits for that before returning, so the exit code is 0.
//
// Go notes: net/http serves every connection on its own goroutine, spread over all cores by
// the Go scheduler; this is the normal way to write a Go server, so it is left as is.
// Content-Type is set explicitly because net/http would otherwise sniff the body and append
// "; charset=utf-8". Setting Content-Length explicitly avoids chunked encoding.
package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"os"
	"strconv"
)

// jsonBody returns {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]} with no whitespace.
func jsonBody(n int) []byte {
	sum := 0
	for i := range n {
		sum += i * i
	}
	b := make([]byte, 0, 32+n*24)
	b = append(b, `{"n":`...)
	b = strconv.AppendInt(b, int64(n), 10)
	b = append(b, `,"sum":`...)
	b = strconv.AppendInt(b, int64(sum), 10)
	b = append(b, `,"items":[`...)
	for i := range n {
		if i > 0 {
			b = append(b, ',')
		}
		b = append(b, `{"id":`...)
		b = strconv.AppendInt(b, int64(i), 10)
		b = append(b, `,"sq":`...)
		b = strconv.AppendInt(b, int64(i*i), 10)
		b = append(b, '}')
	}
	return append(b, "]}"...)
}

func reply(w http.ResponseWriter, status int, contentType string, body []byte) {
	h := w.Header()
	h.Set("Content-Type", contentType)
	h.Set("Content-Length", strconv.Itoa(len(body)))
	w.WriteHeader(status)
	w.Write(body)
}

func main() {
	port, err := strconv.Atoi(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, "usage: http port")
		os.Exit(1)
	}

	srv := &http.Server{Addr: "127.0.0.1:" + strconv.Itoa(port)}
	stopped := make(chan struct{})

	srv.Handler = http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/":
			reply(w, http.StatusOK, "text/plain", []byte("Hello, World!"))
		case "/json":
			n, _ := strconv.Atoi(r.URL.Query().Get("n"))
			reply(w, http.StatusOK, "application/json", jsonBody(n))
		case "/shutdown":
			reply(w, http.StatusOK, "text/plain", []byte("bye"))
			// Shutdown waits for this handler to return, so it must run on another goroutine.
			go func() {
				srv.Shutdown(context.Background())
				close(stopped)
			}()
		default:
			reply(w, http.StatusNotFound, "text/plain", []byte("Not Found"))
		}
	})

	if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	<-stopped // ListenAndServe returns as soon as Shutdown starts; wait for it to finish
}
