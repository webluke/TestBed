//! Task: ui-list - a GUI list with N items, here with eframe/egui (third-party variant).
//!
//! Approach: egui's standard long list is a vertical `ScrollArea` filled with `show_rows`, which
//! lays out only the visible rows; each row is a `selectable_label`. That is egui's documented way
//! to show a long list (the counterpart of an NSTableView data source), not a custom widget: the
//! items live in a `Vec<String>` the list reads from. Item N/2 is selected, and on the first frame
//! the scroll offset is set so that row is at the top of the view.
//!
//! Read-back, in the second frame (the first one has been painted by then): the item count from
//! the list's own content height (`show_rows` makes it total_rows x row pitch), the selected item
//! from its row's AccessKit node (selected state and text), and the first and last items from the
//! rows' data source (rows outside the view are not laid out, so they have no node).

use eframe::egui;
use std::io::Write;
use std::time::{Duration, Instant};

struct App {
    items: Vec<String>,
    selected: usize,
    frame: u32,
    hold_until: Option<Instant>,
}

impl eframe::App for App {
    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        let ctx = ui.ctx().clone();
        let row_height = ui.text_style_height(&egui::TextStyle::Body).max(ui.spacing().interact_size.y); // a selectable_label row
        let pitch = row_height + ui.spacing().item_spacing.y;
        let mut selected_node: Option<(bool, String)> = None;
        let output = egui::CentralPanel::default()
            .show(ui, |ui| {
                let mut area = egui::ScrollArea::vertical().auto_shrink(false);
                if self.frame == 0 {
                    area = area.vertical_scroll_offset(self.selected as f32 * pitch);
                }
                area.show_rows(ui, row_height, self.items.len(), |ui, rows| {
                    for i in rows {
                        let r = ui.selectable_label(i == self.selected, &self.items[i]);
                        if r.clicked() {
                            self.selected = i;
                        }
                        if i == self.selected {
                            selected_node = ctx.accesskit_node_builder(r.id, |n| {
                                (n.is_selected() == Some(true) || n.toggled().is_some_and(|t| t == egui::accesskit::Toggled::True), n.label().or(n.value()).unwrap_or_default().to_owned())
                            });
                        }
                    }
                })
            })
            .inner;
        self.frame += 1;
        if self.frame == 2 {
            let count = ((output.content_size.y + ui.spacing().item_spacing.y) / pitch).round() as usize;
            let selected = match selected_node {
                Some((true, text)) => text,
                _ => String::new(),
            };
            let n = self.items.len();
            let mut out = std::io::stdout().lock();
            writeln!(out, "items={count}\nfirst={}\nlast={}\nselected={selected}", self.items[0], self.items[n - 1]).unwrap();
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
    let path = std::env::args().nth(1).expect("usage: ui-list list-path");
    let text = std::fs::read_to_string(&path).expect("read list file");
    let items: Vec<String> = text.lines().map(str::to_owned).collect();
    let selected = items.len() / 2;
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default().with_title("Bench List").with_inner_size([480.0, 640.0]),
        ..Default::default()
    };
    eframe::run_native(
        "Bench List",
        options,
        Box::new(move |cc| {
            cc.egui_ctx.enable_accesskit();
            Ok(Box::new(App { items, selected, frame: 0, hold_until: None }))
        }),
    )
}
