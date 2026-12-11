//! Task: sensor-decode - decode a binary stream of sensor packets with CRC checks and resync.
//!
//! Approach: the file is read in 65,536-byte chunks into a window buffer. The spec's scan rule
//! runs over the window; whenever fewer than 13 bytes (the largest packet) are left in it and the
//! file is not finished, the unread tail is moved to the front and the next chunk appended, so a
//! packet that straddles a chunk boundary is decoded normally and memory stays at one chunk plus
//! 12 bytes. "Bytes left" (truncated) is only decided once the file has ended. Runs of bytes
//! without a sync byte are skipped in one step with `iter().position`. CRC-16/CCITT-FALSE is
//! hand-written with a 256-entry table built at start-up. Statistics are i64 sums, minimums and
//! maximums; means are rounded half away from zero in integers.
//!
//! Rust notes: std only, no `unsafe`. Payload fields are decoded with `i16::from_le_bytes` &co.

use std::env;
use std::fs::File;
use std::io::{self, BufWriter, Read, Write};

const CHUNK: usize = 65536;
const SYNC: u8 = 0xA5;
const MAX_PACKET: usize = 3 + 8 + 2;
const PAYLOAD_LEN: [usize; 5] = [0, 2, 6, 8, 2]; // by type 1..4

fn crc_table() -> [u16; 256] {
    let mut table = [0u16; 256];
    for (i, slot) in table.iter_mut().enumerate() {
        let mut crc = (i as u16) << 8;
        for _ in 0..8 {
            crc = if crc & 0x8000 != 0 { (crc << 1) ^ 0x1021 } else { crc << 1 };
        }
        *slot = crc;
    }
    table
}

/// CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, no reflection, no final XOR).
fn crc16(table: &[u16; 256], data: &[u8]) -> u16 {
    data.iter().fold(0xFFFF, |crc, &b| (crc << 8) ^ table[usize::from((crc >> 8) as u8 ^ b)])
}

/// Minimum, maximum and sum of one payload field.
#[derive(Clone, Copy)]
struct Field {
    min: i64,
    max: i64,
    sum: i64,
}

impl Default for Field {
    fn default() -> Self {
        Field { min: i64::MAX, max: i64::MIN, sum: 0 }
    }
}

impl Field {
    fn add(&mut self, v: i64) {
        self.min = self.min.min(v);
        self.max = self.max.max(v);
        self.sum += v;
    }

    /// sum / count rounded half away from zero.
    fn mean(&self, count: i64) -> i64 {
        let q = (2 * self.sum.abs() + count) / (2 * count);
        if self.sum < 0 { -q } else { q }
    }
}

/// v / 10^d with d decimals, by integer formatting: -5 (d = 2) -> "-0.05".
fn fixed(v: i64, d: u32) -> String {
    let scale = 10i64.pow(d);
    let sign = if v < 0 { "-" } else { "" };
    format!("{sign}{}.{:0width$}", v.abs() / scale, v.abs() % scale, width = d as usize)
}

#[derive(Default)]
struct Stats {
    counts: [i64; 5],
    fields: [[Field; 3]; 5], // up to three fields per type
    packets: i64,
    bad_header: i64,
    bad_crc: i64,
    truncated: i64,
    gaps: i64,
    skipped: i64,
    bytes: i64,
}

impl Stats {
    fn record(&mut self, typ: usize, p: &[u8]) {
        self.counts[typ] += 1;
        self.packets += 1;
        let i16_at = |o: usize| i64::from(i16::from_le_bytes([p[o], p[o + 1]]));
        let f = &mut self.fields[typ];
        match typ {
            1 => f[0].add(i16_at(0)),
            2 => {
                f[0].add(i16_at(0));
                f[1].add(i16_at(2));
                f[2].add(i16_at(4));
            }
            3 => {
                f[0].add(i64::from(i32::from_le_bytes([p[0], p[1], p[2], p[3]])));
                f[1].add(i64::from(i32::from_le_bytes([p[4], p[5], p[6], p[7]])));
            }
            _ => f[0].add(i64::from(u16::from_le_bytes([p[0], p[1]]))),
        }
    }
}

/// Reads until `buf` is full or the file ends; returns the number of bytes read.
fn read_chunk(file: &mut File, buf: &mut [u8]) -> io::Result<usize> {
    let mut n = 0;
    while n < buf.len() {
        match file.read(&mut buf[n..]) {
            Ok(0) => break,
            Ok(k) => n += k,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
            Err(e) => return Err(e),
        }
    }
    Ok(n)
}

fn main() -> io::Result<()> {
    let path = env::args().nth(1).expect("usage: sensor-decode input-path");
    let mut file = File::open(&path)?;
    let table = crc_table();
    let mut s = Stats::default();

    let mut buf: Vec<u8> = Vec::with_capacity(CHUNK + MAX_PACKET);
    let mut chunk = vec![0u8; CHUNK];
    let (mut pos, mut eof, mut in_gap) = (0usize, false, false);
    loop {
        // Refill when a whole packet might not fit in what is left of the window.
        if !eof && buf.len() - pos < MAX_PACKET {
            buf.drain(..pos);
            pos = 0;
            let n = read_chunk(&mut file, &mut chunk)?;
            s.bytes += n as i64;
            buf.extend_from_slice(&chunk[..n]);
            eof = n < CHUNK;
        }
        if pos >= buf.len() {
            break; // end of file and everything scanned
        }
        if buf[pos] != SYNC {
            // Skip the run of non-sync bytes (up to the refill point, so the window stays full).
            let limit = if eof { buf.len() } else { buf.len() - MAX_PACKET + 1 };
            let next = buf[pos..limit].iter().position(|&b| b == SYNC).map_or(limit, |k| pos + k).max(pos + 1);
            if !in_gap {
                s.gaps += 1;
                in_gap = true;
            }
            s.skipped += (next - pos) as i64;
            pos = next;
            continue;
        }
        // A candidate packet: the first failing check decides, then one byte is skipped.
        let left = buf.len() - pos; // = bytes left in the stream once eof is set
        let ok = if left < 3 {
            s.truncated += 1;
            false
        } else {
            let (typ, len) = (usize::from(buf[pos + 1]), usize::from(buf[pos + 2]));
            if !(1..=4).contains(&typ) || len != PAYLOAD_LEN[typ] {
                s.bad_header += 1;
                false
            } else if left < 3 + len + 2 {
                s.truncated += 1;
                false
            } else if crc16(&table, &buf[pos + 1..pos + 3 + len]) != u16::from_be_bytes([buf[pos + 3 + len], buf[pos + 4 + len]]) {
                s.bad_crc += 1;
                false
            } else {
                s.record(typ, &buf[pos + 3..pos + 3 + len]);
                in_gap = false;
                pos += 3 + len + 2;
                true
            }
        };
        if !ok {
            if !in_gap {
                s.gaps += 1;
                in_gap = true;
            }
            s.skipped += 1;
            pos += 1;
        }
    }

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "bytes={}\npackets={}", s.bytes, s.packets)?;
    let names = ["", "temperature", "accel", "gps", "battery"];
    for typ in 1..=4 {
        let (n, f) = (s.counts[typ], &s.fields[typ]);
        write!(out, "{} count={n}", names[typ])?;
        if n > 0 {
            let triple = |f: &Field, conv: &dyn Fn(i64) -> String| format!("{}/{}/{}", conv(f.min), conv(f.max), conv(f.mean(n)));
            match typ {
                1 => write!(out, " min={} max={} mean={}", fixed(f[0].min, 2), fixed(f[0].max, 2), fixed(f[0].mean(n), 2))?,
                2 => {
                    let plain = |v: i64| v.to_string();
                    write!(out, " x={} y={} z={}", triple(&f[0], &plain), triple(&f[1], &plain), triple(&f[2], &plain))?
                }
                3 => {
                    let deg = |v: i64| fixed(v, 7);
                    write!(out, " lat={} lon={}", triple(&f[0], &deg), triple(&f[1], &deg))?
                }
                _ => write!(out, " min={} max={} mean={}", f[0].min, f[0].max, f[0].mean(n))?,
            }
        }
        writeln!(out)?;
    }
    writeln!(out, "bad_header={}\nbad_crc={}\ntruncated={}\ngaps={}\nskipped_bytes={}", s.bad_header, s.bad_crc, s.truncated, s.gaps, s.skipped)?;
    out.flush()
}
