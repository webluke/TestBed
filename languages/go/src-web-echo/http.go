// Task: http - minimal HTTP server, as an Echo app.
//
// Third-party variant web-echo: Echo v5's router serving through a net/http Server, so /shutdown
// can call Server.Shutdown as the stdlib row does. Echo's router matches paths exactly (no
// trailing-slash middleware is added). Unknown paths (404) and a wrong method (Echo's 405) both
// end in the HTTPErrorHandler, which answers the contract's plain-text 404.
//
// Go notes: c.Blob writes the body in one call, but net/http switches to chunked encoding for a
// body over its 2 KiB buffer unless Content-Length is set, so every reply sets it. The /json
// body is built with strconv.Append* as in the stdlib row; Echo's c.JSON would also work, but
// the byte sequence is fixed and building it is the same work in both rows.
package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"os"
	"strconv"

	"github.com/labstack/echo/v5"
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

func reply(c *echo.Context, status int, contentType string, body []byte) error {
	c.Response().Header().Set("Content-Length", strconv.Itoa(len(body)))
	return c.Blob(status, contentType, body)
}

func main() {
	port, err := strconv.Atoi(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, "usage: http port")
		os.Exit(1)
	}
	r := echo.NewWithConfig(echo.Config{
		// 404 (no route) and 405 (wrong method) both become the contract's 404.
		HTTPErrorHandler: func(c *echo.Context, _ error) { reply(c, http.StatusNotFound, "text/plain", []byte("Not Found")) },
	})

	srv := &http.Server{Addr: "127.0.0.1:" + strconv.Itoa(port), Handler: r}
	stopped := make(chan struct{})

	r.GET("/", func(c *echo.Context) error { return reply(c, http.StatusOK, "text/plain", []byte("Hello, World!")) })
	r.GET("/json", func(c *echo.Context) error {
		n, _ := strconv.Atoi(c.QueryParam("n"))
		return reply(c, http.StatusOK, "application/json", jsonBody(n))
	})
	r.GET("/shutdown", func(c *echo.Context) error {
		// Shutdown waits for this handler to return, so it must run on another goroutine.
		go func() {
			srv.Shutdown(context.Background())
			close(stopped)
		}()
		return reply(c, http.StatusOK, "text/plain", []byte("bye"))
	})

	if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	<-stopped // ListenAndServe returns as soon as Shutdown starts; wait for it to finish
}
