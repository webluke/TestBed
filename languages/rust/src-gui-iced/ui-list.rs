//! Task: ui-list - a GUI list with N items, here with iced (third-party variant gui-iced).
//!
//! Approach: iced has no virtualized list widget; its standard long list is a `scrollable`
//! around a `Column` with one row widget per item, and that is what this program builds: each row
//! is a text-styled `button` holding a `text` (iced's usual selectable row), all rows the same fixed
//! height. The items live in a `Vec<String>`; the selected row uses the primary button style and
//! sits in a container with the id "selected". iced lays out every row (no virtualization), so
//! the cost of N row widgets is part of the measurement.
//!
//! Item N/2 is selected at start. When the window has opened, a `scroll_to` widget operation
//! puts that row at the top of the view. After the scrolled list has been drawn and presented
//! (the second frame after the scroll), the program reads the list back from the widget tree
//! with a widget `Operation` (see readback.rs): the number of texts inside the scrollable, the
//! first and the last, and the text in the selected row, and it checks that the selected row lies
//! inside the scrollable's visible area.

mod readback;

use iced::advanced::widget::{Id, operate};
use iced::widget::operation::{AbsoluteOffset, scroll_to};
use iced::widget::{Column, button, container, scrollable, text};
use iced::{Element, Fill, Size, Subscription, Task, window};
use readback::{Collect, Kind, Tree};
use std::io::Write;
use std::time::Instant;

static LIST: Id = Id::new("list");
static SELECTED: Id = Id::new("selected");
const ROW: f32 = 24.0;

#[derive(Debug, Clone)]
enum Message {
    Opened,
    Frame,
    Select(usize),
    Read(Tree),
}

struct App {
    items: Vec<String>,
    selected: usize,
    frames_after_scroll: Option<u32>,
    close_at: Option<Instant>,
}

fn update(app: &mut App, message: Message) -> Task<Message> {
    match message {
        Message::Opened => {
            app.frames_after_scroll = Some(0);
            scroll_to(LIST.clone(), AbsoluteOffset { x: None, y: Some(app.selected as f32 * ROW) })
        }
        Message::Frame => {
            if let Some(n) = app.frames_after_scroll.as_mut() {
                *n += 1;
                if *n == 2 {
                    return operate(Collect::default()).map(Message::Read);
                }
            }
            if app.close_at.is_some_and(|t| Instant::now() >= t) {
                return iced::exit();
            }
            Task::none()
        }
        Message::Select(i) => {
            app.selected = i;
            Task::none()
        }
        Message::Read(tree) => {
            let texts: Vec<&str> = tree.texts_in(&LIST).collect();
            let selected = tree.text_in(&SELECTED);
            let (Some(list), Some(row)) = (tree.find(Kind::Scrollable, &LIST), tree.find(Kind::Container, &SELECTED)) else {
                eprintln!("ui-list: list or selected row not found in the widget tree");
                std::process::exit(1);
            };
            let top = row.bounds.y - list.content.y - list.translation.y;
            if top < 0.0 || top + row.bounds.height > list.bounds.height + 0.5 {
                eprintln!("ui-list: the selected row is not in view (top {top})");
                std::process::exit(1);
            }
            let mut out = std::io::stdout().lock();
            writeln!(
                out,
                "items={}\nfirst={}\nlast={}\nselected={selected}",
                texts.len(),
                texts.first().unwrap_or(&""),
                texts.last().unwrap_or(&"")
            )
            .unwrap();
            out.flush().unwrap();
            match readback::hold() {
                Some(d) => {
                    app.close_at = Some(Instant::now() + d);
                    Task::none()
                }
                None => iced::exit(),
            }
        }
    }
}

fn view(app: &App) -> Element<'_, Message> {
    let rows = app.items.iter().enumerate().map(|(i, item)| {
        let selected = i == app.selected;
        let row = button(text(item.as_str()))
            .width(Fill)
            .height(ROW)
            .padding([2, 6])
            .style(if selected { button::primary } else { button::text })
            .on_press(Message::Select(i));
        if selected { container(row).id(SELECTED.clone()).into() } else { row.into() }
    });
    scrollable(Column::with_children(rows)).id(LIST.clone()).width(Fill).height(Fill).into()
}

fn main() -> iced::Result {
    let path = std::env::args().nth(1).expect("usage: ui-list list-path");
    let text = std::fs::read_to_string(&path).expect("read list file");
    let items: Vec<String> = text.lines().map(str::to_owned).collect();
    let selected = items.len() / 2;
    let items = std::cell::Cell::new(Some(items)); // boot runs once; hand the list over without a copy
    let boot = move || App { items: items.take().unwrap_or_default(), selected, frames_after_scroll: None, close_at: None };
    iced::application(boot, update, view)
        .title("Bench List")
        .window_size(Size::new(480.0, 640.0))
        .subscription(|_: &App| -> Subscription<Message> {
            Subscription::batch([window::frames().map(|_| Message::Frame), window::open_events().map(|_| Message::Opened)])
        })
        .run()
}
