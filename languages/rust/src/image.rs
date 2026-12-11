//! Task: image - parse a binary PPM, convert to grayscale, 3x3 box blur, write a PGM.
//!
//! Approach: read the whole file, parse the P6 header by hand (magic, then three ASCII numbers
//! separated by whitespace, then exactly one whitespace byte), convert each RGB pixel to gray
//! with integer math, blur with a straightforward 9-sample loop whose neighbour coordinates are
//! clamped to the image edges, and write the PGM header plus pixels.
//!
//! Rust notes: the standard library has no image support, so parsing is manual. `chunks_exact(3)`
//! walks the RGB triples; `usize::clamp` handles the edges. Malformed input becomes an
//! `io::Error` of kind InvalidData and the program exits non-zero.

use std::env;
use std::fs;
use std::io::{self, BufWriter, Error, ErrorKind, Write};

/// Parses "P6 <width> <height> <maxval>" and returns (width, height, pixel data offset).
fn parse_header(data: &[u8]) -> io::Result<(usize, usize, usize)> {
    let bad = |msg: &str| Error::new(ErrorKind::InvalidData, msg.to_string());
    if !data.starts_with(b"P6") {
        return Err(bad("not a binary PPM (P6) file"));
    }
    let mut pos = 2;
    let mut fields = [0usize; 3];
    for field in &mut fields {
        while pos < data.len() && data[pos].is_ascii_whitespace() {
            pos += 1;
        }
        let start = pos;
        while pos < data.len() && data[pos].is_ascii_digit() {
            pos += 1;
        }
        *field = std::str::from_utf8(&data[start..pos])
            .ok()
            .and_then(|s| s.parse().ok())
            .ok_or_else(|| bad("bad PPM header"))?;
    }
    let [width, height, maxval] = fields;
    if maxval != 255 {
        return Err(bad("only maxval 255 is supported"));
    }
    pos += 1; // exactly one whitespace byte separates the header from the pixels
    if data.len().saturating_sub(pos) < width * height * 3 {
        return Err(bad("truncated PPM pixel data"));
    }
    Ok((width, height, pos))
}

fn main() -> io::Result<()> {
    let args: Vec<String> = env::args().collect();
    assert!(args.len() >= 3, "usage: image input.ppm output.pgm");
    let data = fs::read(&args[1])?;
    let (w, h, offset) = parse_header(&data)?;

    // Grayscale with integer (floor) division.
    let gray: Vec<u8> = data[offset..offset + w * h * 3]
        .chunks_exact(3)
        .map(|p| ((299 * p[0] as u32 + 587 * p[1] as u32 + 114 * p[2] as u32) / 1000) as u8)
        .collect();

    // 3x3 box blur with edge clamping.
    let mut blurred = vec![0u8; w * h];
    for y in 0..h {
        for x in 0..w {
            let mut sum = 0u32;
            for ny in [y.saturating_sub(1), y, (y + 1).min(h - 1)] {
                let row = &gray[ny * w..(ny + 1) * w];
                for nx in [x.saturating_sub(1), x, (x + 1).min(w - 1)] {
                    sum += row[nx] as u32;
                }
            }
            blurred[y * w + x] = (sum / 9) as u8;
        }
    }

    let mut pgm = format!("P5\n{w} {h}\n255\n").into_bytes();
    pgm.extend_from_slice(&blurred);
    fs::write(&args[2], &pgm)?;

    let sum: u64 = blurred.iter().map(|&v| v as u64).sum();
    let weighted: u64 = blurred
        .iter()
        .enumerate()
        .map(|(i, &v)| v as u64 * (i as u64 % 251 + 1))
        .sum();

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "width={w}")?;
    writeln!(out, "height={h}")?;
    writeln!(out, "sum={sum}")?;
    writeln!(out, "weighted={weighted}")?;
    out.flush()
}
