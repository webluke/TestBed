//! Task: ui-window - GUI start-up, here with eframe/egui (third-party variant).
//!
//! Approach: `eframe::run_native` opens a winit window titled "Bench" (inner size 480x320) and
//! renders egui into it with wgpu. egui is an immediate-mode toolkit: the label and button exist
//! only while `ui()` lays them out, and keep no text of their own. What egui does keep per widget is
//! its AccessKit node, so AccessKit is switched on and the texts are read back from the label's and
//! the button's nodes (`Context::accesskit_node_builder`). The window title is read back from the
//! OS window (egui-winit copies `Window::title()` into the viewport info every frame).
//!
//! Painting: eframe paints a frame after `ui()` returns, so the read-back happens in the second
//! frame, which only starts once the first one has been presented. Then the program prints, sends
//! `ViewportCommand::Close`, and `run_native` returns (exit code 0).

use eframe::egui;
use std::io::Write;
use std::time::{Duration, Instant};

struct App {
    frame: u32,
    hold_until: Option<Instant>,
}

/// The accessible name egui recorded for a widget this pass (a Label node stores its text as the value).
fn node_label(ctx: &egui::Context, id: egui::Id) -> String {
    ctx.accesskit_node_builder(id, |n| n.label().or(n.value()).map(str::to_owned)).flatten().unwrap_or_default()
}

impl eframe::App for App {
    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        let ctx = ui.ctx().clone();
        let (label, button) = egui::CentralPanel::default()
            .show(ui, |ui| {
                let label = ui.label("Hello, World!");
                let button = ui.button("Quit");
                if button.clicked() {
                    ctx.send_viewport_cmd(egui::ViewportCommand::Close);
                }
                (label.id, button.id)
            })
            .inner;
        self.frame += 1;
        if self.frame == 2 {
            let title = ctx.input(|i| i.viewport().title.clone()).unwrap_or_default();
            let mut out = std::io::stdout().lock();
            writeln!(out, "window={title}\nlabel={}\nbutton={}", node_label(&ctx, label), node_label(&ctx, button)).unwrap();
            out.flush().unwrap();
            // BENCH_HOLD_MS exists only for screenshots: keep the event loop running that long.
            self.hold_until = std::env::var("BENCH_HOLD_MS").ok().and_then(|v| v.parse().ok()).map(|ms| Instant::now() + Duration::from_millis(ms));
        }
        if self.frame >= 2 && self.hold_until.is_none_or(|t| Instant::now() >= t) {
            ctx.send_viewport_cmd(egui::ViewportCommand::Close);
        } else {
            ctx.request_repaint_after(Duration::from_millis(15));
        }
    }
}

fn main() -> eframe::Result {
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default().with_title("Bench").with_inner_size([480.0, 320.0]),
        ..Default::default()
    };
    eframe::run_native(
        "Bench",
        options,
        Box::new(|cc| {
            cc.egui_ctx.enable_accesskit();
            Ok(Box::new(App { frame: 0, hold_until: None }))
        }),
    )
}
