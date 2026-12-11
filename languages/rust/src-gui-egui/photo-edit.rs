//! Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, the result shown
//! in an eframe/egui window (third-party variant), one pixel read back, saved as PPM.
//!
//! Pixel maths (the same as the std row, no `unsafe`): brightness +20 and contrast x1.2 are one
//! 256-entry lookup table applied to every channel value of the whole image; the blur is separable
//! with exact intermediate sums (u16 row sums, u32 column sums, one rounding at the end). Both passes
//! cover the whole image; the crop is taken afterwards.
//!
//! GUI: the crop becomes an `egui::ColorImage` (egui's image type), uploaded once as a texture and
//! shown with an `Image` widget at one image pixel per screen pixel in a window titled "Photo". egui
//! keeps no CPU-side copy of an uploaded texture and the GPU texture can't be read back, so the
//! centre pixel is read from that `ColorImage` (the image object the texture was made from). The
//! window title is read back from the OS window. Read-back and output happen in the second frame,
//! after the first one has been painted.

use eframe::egui;
use std::env;
use std::fs;
use std::io::{self, Write};
use std::time::{Duration, Instant};

// ---------------------------------------------------------------- image maths

/// Parses a binary P6 PPM with maxval 255: (width, height, RGB bytes).
fn read_ppm(data: &[u8]) -> Result<(usize, usize, &[u8]), String> {
    let mut fields = Vec::new();
    let mut pos = 0;
    while fields.len() < 4 {
        while pos < data.len() && data[pos].is_ascii_whitespace() {
            pos += 1;
        }
        let start = pos;
        while pos < data.len() && !data[pos].is_ascii_whitespace() {
            pos += 1;
        }
        fields.push(std::str::from_utf8(&data[start..pos]).map_err(|e| e.to_string())?);
    }
    if fields[0] != "P6" || fields[3] != "255" {
        return Err("not a P6 PPM with maxval 255".into());
    }
    let (w, h): (usize, usize) = (fields[1].parse().map_err(|_| "bad width")?, fields[2].parse().map_err(|_| "bad height")?);
    pos += 1; // exactly one whitespace byte
    let px = data.get(pos..pos + w * h * 3).ok_or("truncated pixel data")?;
    Ok((w, h, px))
}

/// Brightness +20 (clamped), then contrast x1.2 around 128, as one table.
fn build_lut() -> [u8; 256] {
    let mut lut = [0u8; 256];
    for (v, slot) in lut.iter_mut().enumerate() {
        let b = (v as i32 + 20).min(255);
        let t = 6 * b - 128;
        *slot = if t <= 0 { 0 } else { (t / 5).min(255) as u8 };
    }
    lut
}

/// 5x5 Gaussian ([1 4 6 4 1] x [1 4 6 4 1], sum 256) with edge clamping, per channel.
fn blur(w: usize, h: usize, px: &[u8]) -> Vec<u8> {
    let stride = w * 3;
    let mut hsum = vec![0u16; h * stride];
    for y in 0..h {
        let row = &px[y * stride..(y + 1) * stride];
        let out = &mut hsum[y * stride..(y + 1) * stride];
        for x in 0..w {
            let xs = [x.saturating_sub(2), x.saturating_sub(1), x, (x + 1).min(w - 1), (x + 2).min(w - 1)];
            for c in 0..3 {
                let v = |i: usize| u16::from(row[xs[i] * 3 + c]);
                out[x * 3 + c] = v(0) + 4 * (v(1) + v(3)) + 6 * v(2) + v(4);
            }
        }
    }
    let mut out = vec![0u8; h * stride];
    for y in 0..h {
        let r = |dy: isize| {
            let yy = (y as isize + dy).clamp(0, h as isize - 1) as usize;
            &hsum[yy * stride..(yy + 1) * stride]
        };
        let (r0, r1, r2, r3, r4) = (r(-2), r(-1), r(0), r(1), r(2));
        for (i, o) in out[y * stride..(y + 1) * stride].iter_mut().enumerate() {
            let s = u32::from(r0[i]) + 4 * (u32::from(r1[i]) + u32::from(r3[i])) + 6 * u32::from(r2[i]) + u32::from(r4[i]);
            *o = ((s + 128) >> 8) as u8;
        }
    }
    out
}

/// Prints the report and flushes stdout (the harness waits for it).
fn emit(text: &str) {
    let mut out = io::stdout().lock();
    out.write_all(text.as_bytes()).and_then(|_| out.flush()).expect("write stdout");
}

// ---------------------------------------------------------------- GUI

struct App {
    image: egui::ColorImage,
    texture: Option<egui::TextureHandle>,
    report: Box<dyn Fn(&str, [u8; 3])>,
    frame: u32,
    hold_until: Option<Instant>,
}

impl eframe::App for App {
    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        let ctx = ui.ctx().clone();
        let image = &self.image;
        let texture = self.texture.get_or_insert_with(|| ctx.load_texture("photo", image.clone(), egui::TextureOptions::NEAREST));
        let size = egui::vec2(image.resolution()[0] as f32, image.resolution()[1] as f32) / ctx.pixels_per_point();
        egui::CentralPanel::default().frame(egui::Frame::NONE).show(ui, |ui| {
            ui.add(egui::Image::new((texture.id(), size)));
        });
        self.frame += 1;
        if self.frame == 2 {
            let title = ctx.input(|i| i.viewport().title.clone()).unwrap_or_default();
            let [w, h] = self.image.resolution();
            let [r, g, b, _] = self.image[(w / 2, h / 2)].to_array();
            (self.report)(&title, [r, g, b]);
            // BENCH_HOLD_MS exists only for screenshots: keep the event loop running that long.
            self.hold_until = env::var("BENCH_HOLD_MS").ok().and_then(|v| v.trim().parse().ok()).map(|ms| Instant::now() + Duration::from_millis(ms));
        }
        if self.frame >= 2 && self.hold_until.is_none_or(|t| Instant::now() >= t) {
            ctx.send_viewport_cmd(egui::ViewportCommand::Close);
        } else {
            ctx.request_repaint_after(Duration::from_millis(15));
        }
    }
}

fn run(args: &[String]) -> Result<(), String> {
    if args.len() < 7 {
        return Err("usage: photo-edit input.ppm output.ppm x y w h".into());
    }
    let num = |s: &str| s.parse::<usize>().map_err(|_| format!("bad number {s}"));
    let (cx, cy, cw, ch) = (num(&args[3])?, num(&args[4])?, num(&args[5])?, num(&args[6])?);
    let data = fs::read(&args[1]).map_err(|e| format!("{}: {e}", args[1]))?;
    let (w, h, px) = read_ppm(&data)?;

    let lut = build_lut();
    let adjusted: Vec<u8> = px.iter().map(|&v| lut[usize::from(v)]).collect(); // steps 2 and 3
    let blurred = blur(w, h, &adjusted); // step 4, whole image
    let mut cropped = Vec::with_capacity(cw * ch * 3); // step 5
    for y in cy..cy + ch {
        cropped.extend_from_slice(&blurred[(y * w + cx) * 3..(y * w + cx + cw) * 3]);
    }
    let image = egui::ColorImage::from_rgb([cw, ch], &cropped);

    let out_path = args[2].clone();
    let report = Box::new(move |title: &str, [r, g, b]: [u8; 3]| {
        let mut ppm = format!("P6\n{cw} {ch}\n255\n").into_bytes();
        ppm.extend_from_slice(&cropped);
        if let Err(e) = fs::write(&out_path, &ppm) {
            eprintln!("photo-edit: {out_path}: {e}");
            std::process::exit(1);
        }
        let mut sums = [0u64; 3];
        for p in cropped.chunks_exact(3) {
            for c in 0..3 {
                sums[c] += u64::from(p[c]);
            }
        }
        emit(&format!(
            "window={title}\nwidth={cw}\nheight={ch}\nsum_r={}\nsum_g={}\nsum_b={}\ncenter={},{}:{r},{g},{b}\n",
            sums[0], sums[1], sums[2], cw / 2, ch / 2
        ));
    });

    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default().with_title("Photo").with_inner_size([cw as f32, ch as f32]),
        ..Default::default()
    };
    eframe::run_native(
        "Photo",
        options,
        Box::new(move |_cc| Ok(Box::new(App { image, texture: None, report, frame: 0, hold_until: None }))),
    )
    .map_err(|e| e.to_string())
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if let Err(e) = run(&args) {
        eprintln!("photo-edit: {e}");
        std::process::exit(1);
    }
}
