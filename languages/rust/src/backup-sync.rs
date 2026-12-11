//! Task: backup-sync - hash a source and a destination tree with SHA-256, print a sync plan
//! (COPY / DELETE / SAME per path, sorted by UTF-8 bytes) and copy new and changed files.
//!
//! Approach: each tree is listed with `std::fs::read_dir` and an explicit stack of folders;
//! relative paths are joined with '/' on every OS. Each file is read whole (the largest is under
//! 1 MB) and hashed. The two path -> hash maps are BTreeMaps keyed by `String`, whose order is the
//! UTF-8 byte order the spec asks for, so the plan is a merge of the two sorted maps. COPY files
//! are copied by content only (read + write, `fs::create_dir_all` for their folders).
//!
//! Rust notes: std has no SHA-256 (it is in the `sha2` crate), so FIPS 180-4 SHA-256 is written by
//! hand below (block compression over big-endian words, the standard padding). File names are
//! converted with `OsStr::to_str`: the names are valid Unicode, so nothing is lost.

use std::collections::BTreeMap;
use std::env;
use std::fs;
use std::io::{self, BufWriter, Write};
use std::path::{Path, PathBuf};

/// SHA-256 round constants (first 32 bits of the fractional parts of the cube roots of the
/// first 64 primes).
const K: [u32; 64] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

/// Compresses one 64-byte block into the state.
fn compress(h: &mut [u32; 8], block: &[u8]) {
    let mut w = [0u32; 64];
    for (t, word) in block.chunks_exact(4).enumerate() {
        w[t] = u32::from_be_bytes([word[0], word[1], word[2], word[3]]);
    }
    for t in 16..64 {
        let s0 = w[t - 15].rotate_right(7) ^ w[t - 15].rotate_right(18) ^ (w[t - 15] >> 3);
        let s1 = w[t - 2].rotate_right(17) ^ w[t - 2].rotate_right(19) ^ (w[t - 2] >> 10);
        w[t] = w[t - 16].wrapping_add(s0).wrapping_add(w[t - 7]).wrapping_add(s1);
    }
    let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut hh] = *h;
    for t in 0..64 {
        let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
        let ch = (e & f) ^ (!e & g);
        let t1 = hh.wrapping_add(s1).wrapping_add(ch).wrapping_add(K[t]).wrapping_add(w[t]);
        let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
        let maj = (a & b) ^ (a & c) ^ (b & c);
        let t2 = s0.wrapping_add(maj);
        hh = g;
        g = f;
        f = e;
        e = d.wrapping_add(t1);
        d = c;
        c = b;
        b = a;
        a = t1.wrapping_add(t2);
    }
    for (x, y) in h.iter_mut().zip([a, b, c, d, e, f, g, hh]) {
        *x = x.wrapping_add(y);
    }
}

/// SHA-256 of `data` as 64 lower-case hex digits.
fn sha256_hex(data: &[u8]) -> String {
    let mut h: [u32; 8] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
    let mut blocks = data.chunks_exact(64);
    for block in &mut blocks {
        compress(&mut h, block);
    }
    // Padding: 0x80, zeros, then the bit length as a 64-bit big-endian number.
    let rest = blocks.remainder();
    let mut tail = [0u8; 128];
    tail[..rest.len()].copy_from_slice(rest);
    tail[rest.len()] = 0x80;
    let len = if rest.len() < 56 { 64 } else { 128 };
    tail[len - 8..len].copy_from_slice(&((data.len() as u64) * 8).to_be_bytes());
    for block in tail[..len].chunks_exact(64) {
        compress(&mut h, block);
    }
    h.iter().map(|x| format!("{x:08x}")).collect()
}

/// Relative path ("/"-separated) -> SHA-256 hex of every regular file under `root`.
fn scan(root: &Path) -> io::Result<BTreeMap<String, String>> {
    let mut out = BTreeMap::new();
    let mut stack: Vec<(PathBuf, String)> = vec![(root.to_path_buf(), String::new())];
    while let Some((dir, rel)) = stack.pop() {
        for entry in fs::read_dir(&dir)? {
            let entry = entry?;
            let name = entry.file_name();
            let name = name.to_str().ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData, "file name is not Unicode"))?;
            let rel_path = if rel.is_empty() { name.to_string() } else { format!("{rel}/{name}") };
            let kind = entry.file_type()?;
            if kind.is_dir() {
                stack.push((entry.path(), rel_path));
            } else if kind.is_file() {
                out.insert(rel_path, sha256_hex(&fs::read(entry.path())?));
            }
        }
    }
    Ok(out)
}

/// `root` joined with a "/"-separated relative path.
fn native(root: &Path, rel: &str) -> PathBuf {
    rel.split('/').fold(root.to_path_buf(), |p, part| p.join(part))
}

fn main() -> io::Result<()> {
    let args: Vec<String> = env::args().collect();
    if args.len() < 4 {
        eprintln!("usage: backup-sync source-dir destination-dir output-dir");
        std::process::exit(2);
    }
    let (src_root, dst_root, out_root) = (Path::new(&args[1]), Path::new(&args[2]), Path::new(&args[3]));
    let src = scan(src_root)?;
    let dst = scan(dst_root)?;
    fs::create_dir_all(out_root)?; // exists even if nothing is copied

    let (mut copy, mut delete, mut same, mut copied_bytes) = (0, 0, 0, 0u64);
    let mut plan = String::new();
    let mut a = src.iter().peekable();
    let mut b = dst.iter().peekable();
    // Merge the two sorted maps: every path in either tree, in UTF-8 byte order.
    loop {
        let (op, rel, hash) = match (a.peek().copied(), b.peek().copied()) {
            (None, None) => break,
            (Some((rs, hs)), Some((rd, hd))) if rs == rd => {
                let op = if hs == hd { "SAME" } else { "COPY" };
                b.next();
                a.next();
                (op, rs, hs)
            }
            (Some((rs, hs)), Some((rd, _))) if rs < rd => {
                a.next();
                ("COPY", rs, hs)
            }
            (Some((rs, hs)), None) => {
                a.next();
                ("COPY", rs, hs)
            }
            (_, Some((rd, hd))) => {
                b.next();
                ("DELETE", rd, hd)
            }
        };
        match op {
            "SAME" => same += 1,
            "DELETE" => delete += 1,
            _ => {
                copy += 1;
                let data = fs::read(native(src_root, rel))?;
                let target = native(out_root, rel);
                if let Some(parent) = target.parent() {
                    fs::create_dir_all(parent)?;
                }
                fs::write(&target, &data)?;
                copied_bytes += data.len() as u64;
            }
        }
        plan.push_str(op);
        plan.push('\t');
        plan.push_str(rel);
        plan.push('\t');
        plan.push_str(hash);
        plan.push('\n');
    }

    let mut out = BufWriter::new(io::stdout().lock());
    write!(out, "src_files={}\ndst_files={}\ncopy={copy}\ndelete={delete}\nsame={same}\ncopied_bytes={copied_bytes}\n{plan}", src.len(), dst.len())?;
    out.flush()
}
