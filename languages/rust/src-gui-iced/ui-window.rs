//! Task: ui-window - GUI start-up, here with iced (third-party variant gui-iced).
//!
//! Approach: `iced::application` opens a winit window titled "Bench" (480x320) and renders the
//! view with wgpu (tiny-skia as the software fallback). The view is a column with a text label
//! and a button. iced follows the Elm architecture: `view()` describes the widgets, iced lays them
//! out and keeps the widget tree between frames. The texts are read back from that tree with a
//! widget `Operation` (see readback.rs), iced's own way to query widget state. iced has no getter
//! for a window title: the title printed is the one the program hands iced, which iced sets on
//! the OS window.
//!
//! Painting: `window::frames()` delivers a message for every frame iced draws. The read-back is
//! started on the second one, when the first frame has been presented. Then the program prints
//! and calls `iced::exit()` (exit code 0).

mod readback;

use iced::advanced::widget::{Id, operate};
use iced::widget::{button, column, container, text};
use iced::{Center, Element, Fill, Size, Subscription, Task, window};
use readback::{Collect, Tree};
use std::io::Write;
use std::time::Instant;

const TITLE: &str = "Bench";
const LABEL: Id = Id::new("label");
const BUTTON: Id = Id::new("button");

#[derive(Debug, Clone)]
enum Message {
    Frame,
    Read(Tree),
    Quit,
}

#[derive(Default)]
struct App {
    frames: u32,
    close_at: Option<Instant>,
}

fn update(app: &mut App, message: Message) -> Task<Message> {
    match message {
        Message::Frame => {
            app.frames += 1;
            if app.frames == 2 {
                return operate(Collect::default()).map(Message::Read);
            }
            if app.close_at.is_some_and(|t| Instant::now() >= t) {
                return iced::exit();
            }
            Task::none()
        }
        Message::Read(tree) => {
            let mut out = std::io::stdout().lock();
            writeln!(out, "window={TITLE}\nlabel={}\nbutton={}", tree.text_in(&LABEL), tree.text_in(&BUTTON)).unwrap();
            out.flush().unwrap();
            match readback::hold() {
                Some(d) => {
                    app.close_at = Some(Instant::now() + d);
                    Task::none()
                }
                None => iced::exit(),
            }
        }
        Message::Quit => iced::exit(),
    }
}

fn view(_app: &App) -> Element<'_, Message> {
    container(
        column![
            container(text("Hello, World!")).id(LABEL),
            container(button("Quit").on_press(Message::Quit)).id(BUTTON),
        ]
        .spacing(12)
        .align_x(Center),
    )
    .center(Fill)
    .into()
}

fn main() -> iced::Result {
    iced::application(App::default, update, view)
        .title(TITLE)
        .window_size(Size::new(480.0, 320.0))
        .subscription(|_: &App| -> Subscription<Message> { window::frames().map(|_| Message::Frame) })
        .run()
}
