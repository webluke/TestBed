// Task: chat-server - line-protocol chat rooms over TCP with many concurrent clients.
//
// Approach: the idiomatic Go design: one goroutine per connection reads lines (bufio.Reader),
// and one writer goroutine per connection drains that client's outbox. The outbox is an
// unbounded queue (a mutex-guarded slice plus a wake-up channel), so a slow reader never makes
// the server drop a message and never blocks the sender. A MSG is broadcast under its room's
// lock by appending one shared []byte to every member's outbox, so each receiver sees each
// sender's messages in send order, exactly once. JOIN adds the client to the room and queues
// its OK under the same lock, so every message queued after the OK is one the client may get,
// and none can arrive before it. The writer sends everything queued in one net.Buffers write
// (writev on Unix), which batches the fan-out without a timer.
//
// Go notes: goroutines are cheap (a few KB of stack each), so 1,000 of them for 500 clients is
// normal; the runtime multiplexes them over epoll/kqueue/IOCP itself. net.Listen uses the OS's
// maximum backlog (somaxconn on Linux, SOMAXCONN on Windows), which is at least 128.
// SHUTDOWN flushes its BYE, closes the listener and every connection, and returns from main
// (exit status 0).
package main

import (
	"bufio"
	"bytes"
	"errors"
	"fmt"
	"net"
	"os"
	"regexp"
	"sync"
)

const maxLine = 4096

var nameRE = regexp.MustCompile(`^[A-Za-z0-9_-]{1,32}$`)

type client struct {
	conn    net.Conn
	room    *room  // nil until JOIN
	roomKey string // the room's name
	name    string

	mu      sync.Mutex
	pending net.Buffers
	closing bool          // no more data will be queued; close after flushing
	wake    chan struct{} // capacity 1: "there is something to do"
	done    chan struct{} // closed when the writer has finished
}

type room struct {
	mu      sync.Mutex
	members map[*client]struct{}
}

type server struct {
	ln       net.Listener
	mu       sync.Mutex
	rooms    map[string]*room
	clients  map[*client]struct{}
	shutdown bool
}

// send queues one line for the client (ignored once the client is closing).
func (c *client) send(line []byte) {
	c.mu.Lock()
	if !c.closing {
		c.pending = append(c.pending, line)
	}
	c.mu.Unlock()
	select {
	case c.wake <- struct{}{}:
	default:
	}
}

// finish marks the outbox closed; the writer flushes what is queued and closes the connection.
func (c *client) finish() {
	c.mu.Lock()
	c.closing = true
	c.mu.Unlock()
	select {
	case c.wake <- struct{}{}:
	default:
	}
}

// writer drains the outbox until the client is finished. Write errors (the client went away)
// make it discard further data; they never affect other clients.
func (c *client) writer() {
	defer close(c.done)
	defer c.conn.Close()
	broken := false
	for range c.wake {
		c.mu.Lock()
		batch, closing := c.pending, c.closing
		c.pending = nil
		c.mu.Unlock()
		if !broken && len(batch) > 0 {
			if _, err := batch.WriteTo(c.conn); err != nil {
				broken = true
			}
		}
		if closing {
			return
		}
	}
}

func (s *server) getRoom(name string) *room {
	s.mu.Lock()
	defer s.mu.Unlock()
	r := s.rooms[name]
	if r == nil {
		r = &room{members: map[*client]struct{}{}}
		s.rooms[name] = r
	}
	return r
}

func (s *server) leave(c *client) {
	if r := c.room; r != nil {
		r.mu.Lock()
		delete(r.members, c)
		r.mu.Unlock()
		c.room = nil
	}
}

var (
	lineOK  = []byte("OK\n")
	lineBye = []byte("BYE\n")
	lineErr = []byte("ERR\n")
)

// serve reads one client's lines and acts on them.
func (s *server) serve(conn net.Conn) {
	c := &client{conn: conn, wake: make(chan struct{}, 1), done: make(chan struct{})}
	s.mu.Lock()
	if s.shutdown {
		s.mu.Unlock()
		conn.Close()
		return
	}
	s.clients[c] = struct{}{}
	s.mu.Unlock()
	go c.writer()
	defer func() {
		s.leave(c)
		c.finish()
		s.mu.Lock()
		delete(s.clients, c)
		s.mu.Unlock()
	}()

	rd := bufio.NewReaderSize(conn, maxLine+2)
	for {
		line, err := rd.ReadSlice('\n')
		if err != nil {
			return // EOF, a reset, or a line longer than the protocol allows
		}
		line = bytes.TrimSuffix(line[:len(line)-1], []byte("\r"))
		switch {
		case bytes.HasPrefix(line, []byte("MSG ")):
			if c.room == nil {
				c.send(lineErr)
				continue
			}
			text := line[4:]
			msg := make([]byte, 0, len(c.name)+len(text)+40)
			msg = append(msg, c.roomKey...)
			msg = append(msg, ' ')
			msg = append(msg, c.name...)
			msg = append(msg, ": "...)
			msg = append(msg, text...)
			msg = append(msg, '\n')
			r := c.room
			r.mu.Lock()
			for m := range r.members {
				m.send(msg)
			}
			r.mu.Unlock()
		case bytes.HasPrefix(line, []byte("JOIN ")):
			parts := bytes.Split(line, []byte(" "))
			if c.room != nil || len(parts) != 3 || !nameRE.Match(parts[1]) || !nameRE.Match(parts[2]) {
				c.send(lineErr)
				continue
			}
			c.name = string(parts[2])
			c.roomKey = string(parts[1])
			r := s.getRoom(c.roomKey)
			r.mu.Lock()
			r.members[c] = struct{}{}
			c.room = r
			c.send(lineOK) // under the room lock: no broadcast can slip in before the OK
			r.mu.Unlock()
		case string(line) == "QUIT":
			s.leave(c)
			c.send(lineBye)
			return
		case string(line) == "SHUTDOWN":
			s.leave(c)
			c.send(lineBye)
			c.finish()
			<-c.done // BYE is flushed and this connection closed
			s.stop()
			return
		default:
			c.send(lineErr)
		}
	}
}

// stop closes the listener and every connection; main then returns.
func (s *server) stop() {
	s.mu.Lock()
	s.shutdown = true
	others := make([]*client, 0, len(s.clients))
	for c := range s.clients {
		others = append(others, c)
	}
	s.mu.Unlock()
	s.ln.Close()
	for _, c := range others {
		c.conn.Close() // unblocks its reader; its writer exits through finish()
	}
}

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: chat-server port")
		os.Exit(2)
	}
	ln, err := net.Listen("tcp", "127.0.0.1:"+os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	s := &server{ln: ln, rooms: map[string]*room{}, clients: map[*client]struct{}{}}
	for {
		conn, err := ln.Accept()
		if err != nil {
			if errors.Is(err, net.ErrClosed) {
				return // SHUTDOWN
			}
			fmt.Fprintln(os.Stderr, err)
			continue
		}
		go s.serve(conn)
	}
}
