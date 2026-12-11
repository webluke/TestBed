//! Task: image - parse a binary PPM, convert to grayscale, 3x3 box blur, write a PGM.
//!
//! Third-party variant: the `image` crate (image-rs, only its `pnm` codec) decodes the P6 file into
//! an `RgbImage`. Its grayscale conversion (`to_luma8`) uses Rec. 709 weights and rounds, so the
//! spec's integer grayscale and the clamped 3x3 box blur stay hand-written on the crate's pixel
//! buffers (`RgbImage` in, `GrayImage` out). The PGM header is also written by hand: image-rs's PNM
//! encoder writes `P5\n<w> <h> 255\n` on one line, not the expected `P5\n<w> <h>\n255\n`.

use image::{GrayImage, ImageFormat, RgbImage};
use std::env;
use std::fs;
use std::io::{self, BufWriter, Write};

fn main() -> io::Result<()> {
    let args: Vec<String> = env::args().collect();
    assert!(args.len() >= 3, "usage: image input.ppm output.pgm");
    let data = fs::read(&args[1])?;
    let rgb: RgbImage = image::load_from_memory_with_format(&data, ImageFormat::Pnm)
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))?
        .into_rgb8();
    let (w, h) = (rgb.width() as usize, rgb.height() as usize);

    // Grayscale with integer (floor) division.
    let gray: Vec<u8> = rgb.pixels().map(|p| ((299 * p[0] as u32 + 587 * p[1] as u32 + 114 * p[2] as u32) / 1000) as u8).collect();

    // 3x3 box blur with edge clamping, into a GrayImage.
    let mut blurred = GrayImage::new(w as u32, h as u32);
    for y in 0..h {
        for x in 0..w {
            let mut sum = 0u32;
            for ny in [y.saturating_sub(1), y, (y + 1).min(h - 1)] {
                let row = &gray[ny * w..(ny + 1) * w];
                for nx in [x.saturating_sub(1), x, (x + 1).min(w - 1)] {
                    sum += row[nx] as u32;
                }
            }
            blurred.put_pixel(x as u32, y as u32, image::Luma([(sum / 9) as u8]));
        }
    }
    let px = blurred.as_raw();

    let mut pgm = format!("P5\n{w} {h}\n255\n").into_bytes();
    pgm.extend_from_slice(px);
    fs::write(&args[2], &pgm)?;

    let sum: u64 = px.iter().map(|&v| v as u64).sum();
    let weighted: u64 = px.iter().enumerate().map(|(i, &v)| v as u64 * (i as u64 % 251 + 1)).sum();

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "width={w}")?;
    writeln!(out, "height={h}")?;
    writeln!(out, "sum={sum}")?;
    writeln!(out, "weighted={weighted}")?;
    out.flush()
}
