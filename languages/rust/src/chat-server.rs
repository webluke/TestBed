//! Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
//!
//! Approach: `std::net::TcpListener` with one thread per connection (500 at the default size).
//! Each connection's thread reads lines with a BufReader and handles them in order. A client's
//! socket is shared with the other threads behind a Mutex (the write lock), so a reply (OK, ERR,
//! BYE) never interleaves with a broadcast line. Each room is a Mutex around its member list,
//! held while a message is written to every member: all receivers see one room's messages in the
//! same order, and a sender's messages in the order it sent them. Joining adds the member and
//! writes its OK under the same room lock, so a member gets exactly the messages processed after
//! its OK. Nothing is dropped: a slow reader makes the broadcasting thread wait in `write_all`.
//! Writes to a client that has gone away fail and are ignored.
//!
//! Rust notes: std only, no `unsafe`. TCP_NODELAY is set on every connection (chat lines are
//! small and latency matters; Go and most chat servers do the same). SHUTDOWN answers BYE and
//! ends the process, which closes every connection.

use std::collections::HashMap;
use std::env;
use std::io::{self, BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;

/// One connection as seen by the other threads: an id and its socket behind the write lock.
struct Client {
    id: u64,
    out: Mutex<TcpStream>,
}

impl Client {
    fn send(&self, data: &[u8]) {
        let _ = self.out.lock().unwrap().write_all(data); // a client that has gone away is ignored
    }
}

type Room = Mutex<Vec<Arc<Client>>>;

#[derive(Default)]
struct Server {
    rooms: Mutex<HashMap<String, Arc<Room>>>,
}

impl Server {
    fn room(&self, name: &str) -> Arc<Room> {
        Arc::clone(self.rooms.lock().unwrap().entry(name.to_string()).or_default())
    }
}

/// 1-32 characters of A-Z a-z 0-9 _ -
fn valid_name(s: &str) -> bool {
    (1..=32).contains(&s.len()) && s.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-')
}

/// Serves one connection until QUIT, SHUTDOWN or disconnect.
fn serve(server: &Server, stream: TcpStream, id: u64) -> io::Result<()> {
    stream.set_nodelay(true)?;
    let me = Arc::new(Client { id, out: Mutex::new(stream.try_clone()?) });
    let mut reader = BufReader::new(stream);
    let mut joined: Option<(Arc<Room>, String, String)> = None; // room, room name, my name
    let mut raw = Vec::with_capacity(256);
    loop {
        raw.clear();
        if !matches!(reader.read_until(b'\n', &mut raw), Ok(n) if n > 0) {
            break; // disconnected without QUIT (or the connection failed)
        }
        let mut line: &[u8] = raw.strip_suffix(b"\n").unwrap_or(&raw);
        line = line.strip_suffix(b"\r").unwrap_or(line);
        let line = String::from_utf8_lossy(line);

        if let (Some(text), Some((room, room_name, name))) = (line.strip_prefix("MSG "), &joined) {
            let data = format!("{room_name} {name}: {text}\n");
            for member in room.lock().unwrap().iter() {
                member.send(data.as_bytes());
            }
        } else if let (Some(args), None) = (line.strip_prefix("JOIN "), &joined) {
            let parts: Vec<&str> = args.split(' ').collect();
            if parts.len() != 2 || !valid_name(parts[0]) || !valid_name(parts[1]) {
                me.send(b"ERR\n");
                continue;
            }
            let room = server.room(parts[0]);
            {
                let mut members = room.lock().unwrap();
                members.push(Arc::clone(&me));
                me.send(b"OK\n"); // under the room lock: before any message processed later
            }
            joined = Some((room, parts[0].to_string(), parts[1].to_string()));
        } else if line == "QUIT" {
            leave(&me, joined.take());
            me.send(b"BYE\n");
            return Ok(()); // dropping the streams closes the connection
        } else if line == "SHUTDOWN" {
            me.send(b"BYE\n");
            let _ = me.out.lock().unwrap().shutdown(std::net::Shutdown::Write);
            std::process::exit(0); // closes every connection
        } else {
            me.send(b"ERR\n");
        }
    }
    leave(&me, joined);
    Ok(())
}

fn leave(me: &Client, joined: Option<(Arc<Room>, String, String)>) {
    if let Some((room, _, _)) = joined {
        room.lock().unwrap().retain(|c| c.id != me.id);
    }
}

fn main() -> io::Result<()> {
    let port: u16 = env::args().nth(1).and_then(|s| s.parse().ok()).expect("usage: chat-server port");
    let listener = TcpListener::bind(("127.0.0.1", port))?;
    let server = Arc::new(Server::default());
    let next_id = AtomicU64::new(1);
    for stream in listener.incoming() {
        let Ok(stream) = stream else { continue };
        let server = Arc::clone(&server);
        let id = next_id.fetch_add(1, Ordering::Relaxed);
        thread::spawn(move || {
            if let Err(e) = serve(&server, stream, id) {
                eprintln!("connection error: {e}");
            }
        });
    }
    Ok(())
}
