// Task: http - minimal HTTP server, as a Gin app.
//
// Third-party variant web-gin: Gin's router (gin.New(), release mode, no logger) serving through
// a net/http Server, so /shutdown can call Server.Shutdown as the stdlib row does. Gin's
// defaults that would change the contract are off: no trailing-slash or fixed-path redirect, and
// an unknown path or method is the plain-text 404 from NoRoute (HandleMethodNotAllowed is off).
//
// Go notes: c.Data writes the body in one call, but net/http switches to chunked encoding for a
// body over its 2 KiB buffer unless Content-Length is set, so every reply sets it. The /json
// body is built with strconv.Append* as in the stdlib row; gin's JSON renderer would also work,
// but the byte sequence is fixed and building it is the same work in both rows.
package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"os"
	"strconv"

	"github.com/gin-gonic/gin"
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

func reply(c *gin.Context, status int, contentType string, body []byte) {
	c.Header("Content-Length", strconv.Itoa(len(body)))
	c.Data(status, contentType, body)
}

func main() {
	port, err := strconv.Atoi(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, "usage: http port")
		os.Exit(1)
	}
	gin.SetMode(gin.ReleaseMode)
	r := gin.New()
	r.RedirectTrailingSlash = false
	r.RedirectFixedPath = false

	srv := &http.Server{Addr: "127.0.0.1:" + strconv.Itoa(port), Handler: r}
	stopped := make(chan struct{})

	r.GET("/", func(c *gin.Context) { reply(c, http.StatusOK, "text/plain", []byte("Hello, World!")) })
	r.GET("/json", func(c *gin.Context) {
		n, _ := strconv.Atoi(c.Query("n"))
		reply(c, http.StatusOK, "application/json", jsonBody(n))
	})
	r.GET("/shutdown", func(c *gin.Context) {
		reply(c, http.StatusOK, "text/plain", []byte("bye"))
		// Shutdown waits for this handler to return, so it must run on another goroutine.
		go func() {
			srv.Shutdown(context.Background())
			close(stopped)
		}()
	})
	r.NoRoute(func(c *gin.Context) { reply(c, http.StatusNotFound, "text/plain", []byte("Not Found")) })

	if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	<-stopped // ListenAndServe returns as soon as Shutdown starts; wait for it to finish
}
