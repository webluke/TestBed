//! Task: hello - print one line and exit.
//!
//! Approach: `println!` locks stdout, writes the line and flushes (stdout is line-buffered).
//!
//! Rust notes: the binary links the Rust standard library statically and the C runtime
//! (MSVC CRT / glibc / libSystem) dynamically, so it has no runtime to start beyond the C one.

fn main() {
    println!("Hello, World!");
}
