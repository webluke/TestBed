//! Task: http - minimal HTTP/1.1 server on `std::net::TcpListener`.
//!
//! Approach: the standard library has TCP sockets but no HTTP, so the server is written by hand:
//! a single-threaded accept loop reads the request line and the header lines (which it ignores),
//! routes on the path, writes a complete response with Content-Length and `Connection: close`,
//! and closes the connection. `/shutdown` breaks out of the loop after replying, so main
//! returns normally with exit code 0.
//!
//! Rust notes: no `unsafe`, no threads. The headers are read to the blank line before replying
//! even though they are ignored: closing a socket that still has unread request bytes makes the
//! OS send a TCP reset, which can destroy the response before the client reads it. Errors on one
//! connection are reported to stderr and do not stop the server.

use std::env;
use std::fmt::Write as _;
use std::io::{self, BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};

/// Builds {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]} with no whitespace.
fn json_body(n: u64) -> String {
    let sum: u64 = (0..n).map(|i| i * i).sum();
    let mut body = String::with_capacity(32 + n as usize * 24);
    write!(body, "{{\"n\":{n},\"sum\":{sum},\"items\":[").unwrap();
    for i in 0..n {
        if i > 0 {
            body.push(',');
        }
        write!(body, "{{\"id\":{i},\"sq\":{}}}", i * i).unwrap();
    }
    body.push_str("]}");
    body
}

/// Returns (status line, content type, body, shutdown requested) for a request target.
fn route(target: &str) -> (&'static str, &'static str, String, bool) {
    let (path, query) = target.split_once('?').unwrap_or((target, ""));
    match path {
        "/" => ("200 OK", "text/plain", "Hello, World!".to_string(), false),
        "/json" => {
            let n = query
                .split('&')
                .find_map(|pair| pair.strip_prefix("n="))
                .and_then(|v| v.parse().ok())
                .unwrap_or(0);
            ("200 OK", "application/json", json_body(n), false)
        }
        "/shutdown" => ("200 OK", "text/plain", "bye".to_string(), true),
        _ => (
            "404 Not Found",
            "text/plain",
            "Not Found".to_string(),
            false,
        ),
    }
}

/// Serves one connection; returns true if the client asked the server to shut down.
fn handle(stream: TcpStream) -> io::Result<bool> {
    let mut reader = BufReader::new(&stream);
    let mut request_line = String::new();
    reader.read_line(&mut request_line)?;
    // Skip the headers up to the empty line (or end of stream).
    let mut line = String::new();
    loop {
        line.clear();
        if reader.read_line(&mut line)? == 0 || line == "\r\n" || line == "\n" {
            break;
        }
    }

    // Request line: METHOD SP TARGET SP VERSION
    let target = request_line.split_whitespace().nth(1).unwrap_or("/");
    let (status, content_type, body, shutdown) = route(target);

    let response = format!(
        "HTTP/1.1 {status}\r\nContent-Type: {content_type}\r\nContent-Length: {}\r\n\
         Connection: close\r\n\r\n{body}",
        body.len()
    );
    (&stream).write_all(response.as_bytes())?;
    Ok(shutdown)
}

fn main() -> io::Result<()> {
    let port: u16 = env::args()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .expect("usage: http port");
    let listener = TcpListener::bind(("127.0.0.1", port))?;

    for stream in listener.incoming() {
        match stream.and_then(handle) {
            Ok(true) => break,
            Ok(false) => {}
            Err(e) => eprintln!("connection error: {e}"),
        }
    }
    Ok(())
}
