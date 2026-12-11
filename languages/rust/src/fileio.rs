//! Task: fileio - copy a file in 64 KiB chunks while computing its CRC-32 by hand.
//!
//! Approach: build the 256-entry CRC table, then loop: `read` up to 65536 bytes, fold them into
//! the CRC with the table-driven byte-at-a-time algorithm, `write_all` them to the output.
//!
//! Rust notes: the standard library has no CRC at all, so there is nothing to avoid. `File` is
//! unbuffered, so each read/write is one system call on a 64 KiB chunk, as the spec describes.
//! `read` may legally return fewer bytes than asked for; the loop handles any count.

use std::env;
use std::fs::File;
use std::io::{self, BufWriter, ErrorKind, Read, Write};

/// Builds the lookup table for the reflected IEEE 802.3 polynomial 0xEDB88320.
fn make_table() -> [u32; 256] {
    let mut table = [0u32; 256];
    for (n, entry) in table.iter_mut().enumerate() {
        let mut c = n as u32;
        for _ in 0..8 {
            c = if c & 1 != 0 {
                0xEDB8_8320 ^ (c >> 1)
            } else {
                c >> 1
            };
        }
        *entry = c;
    }
    table
}

fn main() -> io::Result<()> {
    let args: Vec<String> = env::args().collect();
    assert!(args.len() >= 3, "usage: fileio input-path output-path");
    let mut input = File::open(&args[1])?;
    let mut output = File::create(&args[2])?;

    let table = make_table();
    let mut buf = vec![0u8; 65536];
    let mut crc = 0xFFFF_FFFFu32;
    let mut total = 0u64;
    loop {
        let n = match input.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => n,
            Err(e) if e.kind() == ErrorKind::Interrupted => continue,
            Err(e) => return Err(e),
        };
        for &b in &buf[..n] {
            crc = table[((crc ^ b as u32) & 0xFF) as usize] ^ (crc >> 8);
        }
        output.write_all(&buf[..n])?;
        total += n as u64;
    }
    drop(output); // close the output file before reporting
    let crc = crc ^ 0xFFFF_FFFF;

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "bytes={total}")?;
    writeln!(out, "crc32={crc:08x}")?;
    out.flush()
}
