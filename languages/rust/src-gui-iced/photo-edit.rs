//! Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, the result shown
//! in an iced window (third-party variant gui-iced), one pixel read back, saved as PPM.
//!
//! Pixel maths (the same as the std row, no `unsafe`): brightness +20 and contrast x1.2 are one
//! 256-entry lookup table applied to every channel value of the whole image; the blur is separable
//! with exact intermediate sums (u16 row sums, u32 column sums, one rounding at the end). Both passes
//! cover the whole image; the crop is taken afterwards.
//!
//! GUI: the crop becomes an iced `image::Handle` (iced's in-memory RGBA image), shown with an
//! `image` widget (nearest-neighbour filtering) in a window titled "Photo" sized to the crop. iced
//! uploads the handle's pixels as a texture when it draws and keeps no readable copy of the
//! texture, so the centre pixel is read from the handle the widget was given. iced has no getter
//! for a window title: the title printed is the one the program hands iced. Read-back and output
//! happen when the second frame starts, after the first one has been presented
//! (`window::frames()`).

use iced::widget::image::{FilterMethod, Handle};
use iced::widget::{container, image};
use iced::{Element, Fill, Size, Subscription, Task, window};
use std::env;
use std::fs;
use std::io::{self, Write};
use std::time::Instant;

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

const TITLE: &str = "Photo";

#[derive(Debug, Clone)]
enum Message {
    Frame,
}

struct App {
    handle: Handle,
    report: Box<dyn Fn([u8; 3])>,
    frames: u32,
    close_at: Option<Instant>,
}

fn update(app: &mut App, Message::Frame: Message) -> Task<Message> {
    app.frames += 1;
    if app.frames == 2 {
        // The centre pixel of the image the widget shows.
        let Handle::Rgba { width, height, pixels, .. } = &app.handle else { unreachable!("an RGBA handle") };
        let at = ((height / 2 * width + width / 2) * 4) as usize;
        (app.report)([pixels[at], pixels[at + 1], pixels[at + 2]]);
        match env::var("BENCH_HOLD_MS").ok().and_then(|v| v.trim().parse().ok()) {
            // BENCH_HOLD_MS exists only for screenshots: keep the event loop running that long.
            Some(ms) => app.close_at = Some(Instant::now() + std::time::Duration::from_millis(ms)),
            None => return iced::exit(),
        }
    }
    if app.close_at.is_some_and(|t| Instant::now() >= t) {
        return iced::exit();
    }
    Task::none()
}

fn view(app: &App) -> Element<'_, Message> {
    container(image(app.handle.clone()).filter_method(FilterMethod::Nearest)).center(Fill).into()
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
    let mut rgba = Vec::with_capacity(cw * ch * 4);
    for p in cropped.chunks_exact(3) {
        rgba.extend_from_slice(&[p[0], p[1], p[2], 255]);
    }
    let handle = Handle::from_rgba(cw as u32, ch as u32, rgba);

    let out_path = args[2].clone();
    let report = Box::new(move |[r, g, b]: [u8; 3]| {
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
            "window={TITLE}\nwidth={cw}\nheight={ch}\nsum_r={}\nsum_g={}\nsum_b={}\ncenter={},{}:{r},{g},{b}\n",
            sums[0], sums[1], sums[2], cw / 2, ch / 2
        ));
    });

    let state = std::cell::Cell::new(Some((handle, report as Box<dyn Fn([u8; 3])>))); // boot runs once
    let boot = move || {
        let (handle, report) = state.take().expect("boot runs once");
        App { handle, report, frames: 0, close_at: None }
    };
    iced::application(boot, update, view)
        .title(TITLE)
        .window_size(Size::new(cw as f32, ch as f32))
        .subscription(|_: &App| -> Subscription<Message> { window::frames().map(|_| Message::Frame) })
        .run()
        .map_err(|e| e.to_string())
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if let Err(e) = run(&args) {
        eprintln!("photo-edit: {e}");
        std::process::exit(1);
    }
}
