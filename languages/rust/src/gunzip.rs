//! Task: gunzip - decompress a gzip file, verify its trailer, and report name, size, lines and CRC.
//!
//! Approach: Rust's standard library has no compression at all (flate2/miniz_oxide are crates),
//! so this file parses the gzip header (RFC 1952) and implements inflate (RFC 1951) itself:
//! stored, fixed-Huffman and dynamic-Huffman blocks. The whole file is read into memory and
//! decompressed into a `Vec<u8>` sized from the trailer's ISIZE. The CRC-32 of the output is then
//! computed with the same hand-written table algorithm as the `fileio` task and compared with the
//! trailer, as is the size.
//!
//! Inflate design: a 64-bit bit buffer is refilled a byte at a time (deflate packs bits LSB
//! first). Each Huffman code is decoded with one lookup in a table indexed by the next `max_len`
//! input bits; codes are canonical (RFC 1951 3.2.2), so the table is filled with each code's
//! bit-reversed value and every suffix of it. Back-references copy within the output vector.
//!
//! Rust notes: all safe code; slice indexing is bounds-checked, which turns a corrupt stream into
//! an error or a panic rather than undefined behaviour.

use std::env;
use std::fs;
use std::io::{self, BufWriter, Write};

fn bad(what: &str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, what.to_string())
}

/// LSB-first bit reader over a byte slice.
struct Bits<'a> {
    data: &'a [u8],
    pos: usize,  // next byte to load into `buf`
    buf: u64,    // buffered bits, the next one in bit 0
    count: u32,  // number of valid bits in `buf`
}

impl<'a> Bits<'a> {
    fn new(data: &'a [u8], pos: usize) -> Self {
        Bits { data, pos, buf: 0, count: 0 }
    }

    /// Makes at least 57 bits available. Past the end of input it shifts in zero bytes; `check`
    /// reports reading beyond the real data.
    #[inline]
    fn refill(&mut self) {
        while self.count <= 56 {
            let byte = self.data.get(self.pos).copied().unwrap_or(0);
            self.buf |= (byte as u64) << self.count;
            self.pos += 1;
            self.count += 8;
        }
    }

    #[inline]
    fn peek(&mut self, n: u32) -> u32 {
        if self.count < n {
            self.refill();
        }
        (self.buf & ((1u64 << n) - 1)) as u32
    }

    #[inline]
    fn consume(&mut self, n: u32) {
        self.buf >>= n;
        self.count -= n;
    }

    #[inline]
    fn bits(&mut self, n: u32) -> u32 {
        let v = self.peek(n);
        self.consume(n);
        v
    }

    /// Byte offset of the next unread bit's byte (after `align`), giving back whole buffered bytes.
    fn align(&mut self) {
        self.consume(self.count % 8);
        self.pos -= (self.count / 8) as usize;
        self.buf = 0;
        self.count = 0;
    }

    fn check(&self) -> io::Result<()> {
        if self.pos - (self.count / 8) as usize > self.data.len() { Err(bad("unexpected end of deflate data")) } else { Ok(()) }
    }
}

/// A canonical Huffman decoding table: entry = symbol << 4 | code length.
struct Huffman {
    table: Vec<u16>,
    max_len: u32,
}

impl Huffman {
    fn new(lengths: &[u8]) -> io::Result<Huffman> {
        let max_len = lengths.iter().copied().max().unwrap_or(0) as u32;
        if max_len == 0 {
            return Ok(Huffman { table: vec![0; 1], max_len: 1 }); // no codes (e.g. no distances)
        }
        let mut count = [0u32; 16];
        for &l in lengths {
            count[l as usize] += 1;
        }
        count[0] = 0;
        // First canonical code of each length.
        let mut next = [0u32; 16];
        let mut code = 0u32;
        for len in 1..16 {
            code = (code + count[len - 1]) << 1;
            next[len] = code;
        }
        let mut table = vec![0u16; 1 << max_len];
        for (sym, &l) in lengths.iter().enumerate() {
            if l == 0 {
                continue;
            }
            let l = l as u32;
            let c = next[l as usize];
            next[l as usize] += 1;
            if c >= (1 << l) {
                return Err(bad("over-subscribed Huffman code"));
            }
            let rev = c.reverse_bits() >> (32 - l); // deflate sends codes MSB first
            let entry = ((sym as u16) << 4) | l as u16;
            let mut i = rev as usize;
            while i < table.len() {
                table[i] = entry;
                i += 1 << l;
            }
        }
        Ok(Huffman { table, max_len })
    }

    #[inline]
    fn decode(&self, bits: &mut Bits) -> io::Result<usize> {
        let entry = self.table[bits.peek(self.max_len) as usize];
        let len = (entry & 15) as u32;
        if len == 0 {
            return Err(bad("invalid Huffman code"));
        }
        bits.consume(len);
        Ok((entry >> 4) as usize)
    }
}

const LEN_BASE: [u16; 29] = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258];
const LEN_EXTRA: [u8; 29] = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0];
const DIST_BASE: [u16; 30] = [
    1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
];
const DIST_EXTRA: [u8; 30] = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13];
/// Order in which code-length code lengths are sent in a dynamic block header.
const CL_ORDER: [usize; 19] = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];

fn fixed_tables() -> io::Result<(Huffman, Huffman)> {
    let mut lengths = [0u8; 288];
    lengths[..144].fill(8);
    lengths[144..256].fill(9);
    lengths[256..280].fill(7);
    lengths[280..].fill(8);
    Ok((Huffman::new(&lengths)?, Huffman::new(&[5u8; 30])?))
}

fn dynamic_tables(bits: &mut Bits) -> io::Result<(Huffman, Huffman)> {
    let hlit = bits.bits(5) as usize + 257;
    let hdist = bits.bits(5) as usize + 1;
    let hclen = bits.bits(4) as usize + 4;
    let mut cl_lengths = [0u8; 19];
    for &i in &CL_ORDER[..hclen] {
        cl_lengths[i] = bits.bits(3) as u8;
    }
    let cl = Huffman::new(&cl_lengths)?;
    let mut lengths = vec![0u8; hlit + hdist];
    let mut i = 0;
    while i < lengths.len() {
        let sym = cl.decode(bits)?;
        let (value, repeat) = match sym {
            0..=15 => (sym as u8, 1),
            16 => {
                let prev = *lengths[..i].last().ok_or_else(|| bad("repeat with no previous length"))?;
                (prev, 3 + bits.bits(2) as usize)
            }
            17 => (0, 3 + bits.bits(3) as usize),
            _ => (0, 11 + bits.bits(7) as usize),
        };
        if i + repeat > lengths.len() {
            return Err(bad("code lengths overflow"));
        }
        lengths[i..i + repeat].fill(value);
        i += repeat;
    }
    if lengths[256] == 0 {
        return Err(bad("no end-of-block code"));
    }
    Ok((Huffman::new(&lengths[..hlit])?, Huffman::new(&lengths[hlit..])?))
}

/// Decodes one Huffman-coded block into `out`.
fn inflate_block(bits: &mut Bits, out: &mut Vec<u8>, lit: &Huffman, dist: &Huffman) -> io::Result<()> {
    loop {
        let sym = lit.decode(bits)?;
        if sym < 256 {
            out.push(sym as u8);
            continue;
        }
        if sym == 256 {
            return Ok(());
        }
        let li = sym - 257;
        if li >= 29 {
            return Err(bad("bad length symbol"));
        }
        let len = LEN_BASE[li] as usize + bits.bits(LEN_EXTRA[li] as u32) as usize;
        let di = dist.decode(bits)?;
        if di >= 30 {
            return Err(bad("bad distance symbol"));
        }
        let d = DIST_BASE[di] as usize + bits.bits(DIST_EXTRA[di] as u32) as usize;
        if d > out.len() {
            return Err(bad("distance too far back"));
        }
        let start = out.len() - d;
        if d >= len {
            out.extend_from_within(start..start + len);
        } else {
            for k in 0..len {
                out.push(out[start + k]); // overlapping copy repeats the last d bytes
            }
        }
    }
}

/// Inflates a raw deflate stream starting at `pos`; returns the position after its last byte.
fn inflate(data: &[u8], pos: usize, out: &mut Vec<u8>) -> io::Result<usize> {
    let mut bits = Bits::new(data, pos);
    let fixed = fixed_tables()?;
    loop {
        let last = bits.bits(1) == 1;
        match bits.bits(2) {
            0 => {
                bits.align();
                let p = bits.pos;
                let header = data.get(p..p + 4).ok_or_else(|| bad("truncated stored block"))?;
                let len = u16::from_le_bytes([header[0], header[1]]);
                let nlen = u16::from_le_bytes([header[2], header[3]]);
                if len != !nlen {
                    return Err(bad("stored block length mismatch"));
                }
                let body = data.get(p + 4..p + 4 + len as usize).ok_or_else(|| bad("truncated stored block"))?;
                out.extend_from_slice(body);
                bits.pos = p + 4 + len as usize;
            }
            1 => inflate_block(&mut bits, out, &fixed.0, &fixed.1)?,
            2 => {
                let (lit, dist) = dynamic_tables(&mut bits)?;
                inflate_block(&mut bits, out, &lit, &dist)?;
            }
            _ => return Err(bad("invalid block type")),
        }
        bits.check()?;
        if last {
            bits.align();
            return Ok(bits.pos);
        }
    }
}

fn crc32(data: &[u8]) -> u32 {
    let mut table = [0u32; 256];
    for (n, entry) in table.iter_mut().enumerate() {
        let mut c = n as u32;
        for _ in 0..8 {
            c = if c & 1 != 0 { 0xEDB8_8320 ^ (c >> 1) } else { c >> 1 };
        }
        *entry = c;
    }
    let mut crc = 0xFFFF_FFFFu32;
    for &b in data {
        crc = table[((crc ^ b as u32) & 0xFF) as usize] ^ (crc >> 8);
    }
    crc ^ 0xFFFF_FFFF
}

const FHCRC: u8 = 2;
const FEXTRA: u8 = 4;
const FNAME: u8 = 8;
const FCOMMENT: u8 = 16;

/// Returns the zero-terminated string at `pos` and the position after its terminator.
fn cstring(data: &[u8], pos: usize) -> io::Result<(&[u8], usize)> {
    let n = data[pos..].iter().position(|&b| b == 0).ok_or_else(|| bad("unterminated header string"))?;
    Ok((&data[pos..pos + n], pos + n + 1))
}

fn main() -> io::Result<()> {
    let path = env::args().nth(1).expect("usage: gunzip input-path");
    let data = fs::read(path)?;
    if data.len() < 18 || data[..3] != [0x1f, 0x8b, 8] {
        return Err(bad("not a gzip/deflate file"));
    }
    let flags = data[3];
    let mut pos = 10;
    if flags & FEXTRA != 0 {
        let xlen = u16::from_le_bytes([data[pos], data[pos + 1]]) as usize;
        pos += 2 + xlen;
    }
    let mut name: &[u8] = b"";
    if flags & FNAME != 0 {
        (name, pos) = cstring(&data, pos)?;
    }
    if flags & FCOMMENT != 0 {
        (_, pos) = cstring(&data, pos)?;
    }
    if flags & FHCRC != 0 {
        pos += 2;
    }

    let n = data.len();
    let want_size = u32::from_le_bytes(data[n - 4..].try_into().unwrap());
    let mut out = Vec::with_capacity(want_size as usize);
    let end = inflate(&data, pos, &mut out)?;
    let trailer = data.get(end..end + 8).ok_or_else(|| bad("missing gzip trailer"))?;
    let want_crc = u32::from_le_bytes(trailer[..4].try_into().unwrap());
    let want_size = u32::from_le_bytes(trailer[4..].try_into().unwrap());
    if crc32(&out) != want_crc || out.len() as u32 != want_size {
        return Err(bad("gzip trailer mismatch"));
    }
    let lines = out.iter().filter(|&&b| b == b'\n').count();

    // FNAME is ISO 8859-1: each byte is the code point of the same value.
    let name: String = name.iter().map(|&b| b as char).collect();
    let mut stdout = BufWriter::new(io::stdout().lock());
    writeln!(stdout, "name={name}\nbytes={}\nlines={lines}\ncrc32={want_crc:08x}", out.len())?;
    stdout.flush()
}
