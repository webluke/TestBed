#![allow(dead_code)] // shared by the four programs, each uses part of it
//! Widget read-back for the gui-iced variant.
//!
//! iced widgets are rebuilt by `view()` on every update, but the widget tree they lay out is kept
//! between frames, and iced's own way to reach into it from the program is a widget
//! `Operation` (the mechanism behind `focus`, `scroll_to` and friends). `Collect` is one such
//! operation: it walks the whole laid-out tree and records every text a widget reports (`Text`
//! widgets, button contents, check box labels), every text input's current text, and the
//! containers and scrollables around them, by widget id. The program then reads its values from
//! that record, so what it prints is what the widget tree held on screen.

use iced::advanced::widget::Id;
use iced::advanced::widget::operation::{Operation, Outcome, Scrollable, TextInput};
use iced::{Rectangle, Vector};
use std::cell::RefCell;

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Kind {
    Text,
    Input,
    Container,
    Scrollable,
}

/// One widget the operation visited.
#[derive(Clone, Debug)]
pub struct Seen {
    pub kind: Kind,
    pub id: Option<Id>,
    /// The ids of the containers and scrollables around this widget, outermost first.
    pub within: Vec<Id>,
    pub text: String,
    pub bounds: Rectangle,
    /// Scrollables only: the content bounds and the scroll translation.
    pub content: Rectangle,
    pub translation: Vector,
}

/// Everything the operation saw, in tree order.
#[derive(Clone, Debug, Default)]
pub struct Tree(pub Vec<Seen>);

impl Tree {
    /// The texts shown inside the container or scrollable with this id.
    pub fn texts_in<'a>(&'a self, id: &'a Id) -> impl Iterator<Item = &'a str> + 'a {
        self.0.iter().filter(move |s| s.kind == Kind::Text && s.within.contains(id)).map(|s| s.text.as_str())
    }

    /// The first text shown inside the container with this id ("" if none).
    pub fn text_in(&self, id: &Id) -> String {
        self.texts_in(id).next().unwrap_or_default().to_owned()
    }

    /// The current text of the text input with this id ("" if none).
    pub fn input(&self, id: &Id) -> String {
        self.find(Kind::Input, id).map(|s| s.text.clone()).unwrap_or_default()
    }

    pub fn find(&self, kind: Kind, id: &Id) -> Option<&Seen> {
        self.0.iter().find(|s| s.kind == kind && s.id.as_ref() == Some(id))
    }
}

/// The operation; run it with `iced::advanced::widget::operate(Collect::default())`.
#[derive(Default)]
pub struct Collect {
    stack: Vec<Id>,
    pending: Option<Id>,
    seen: RefCell<Vec<Seen>>,
}

impl Collect {
    fn push(&mut self, kind: Kind, id: Option<&Id>, text: &str, bounds: Rectangle, content: Rectangle, translation: Vector) {
        self.seen.get_mut().push(Seen { kind, id: id.cloned(), within: self.stack.clone(), text: text.to_owned(), bounds, content, translation });
    }
}

impl Operation<Tree> for Collect {
    fn traverse(&mut self, operate: &mut dyn FnMut(&mut dyn Operation<Tree>)) {
        // A container or scrollable reports itself, then asks for its children to be visited.
        let tag = self.pending.take();
        let pushed = tag.is_some();
        if let Some(id) = tag {
            self.stack.push(id);
        }
        operate(self);
        if pushed {
            self.stack.pop();
        }
    }

    fn container(&mut self, id: Option<&Id>, bounds: Rectangle) {
        if id.is_some() {
            self.push(Kind::Container, id, "", bounds, bounds, Vector::ZERO);
        }
        self.pending = id.cloned();
    }

    fn scrollable(&mut self, id: Option<&Id>, bounds: Rectangle, content_bounds: Rectangle, translation: Vector, _state: &mut dyn Scrollable) {
        self.push(Kind::Scrollable, id, "", bounds, content_bounds, translation);
        self.pending = id.cloned();
    }

    fn text_input(&mut self, id: Option<&Id>, bounds: Rectangle, state: &mut dyn TextInput) {
        self.push(Kind::Input, id, state.text(), bounds, bounds, Vector::ZERO);
    }

    fn text(&mut self, id: Option<&Id>, bounds: Rectangle, text: &str) {
        self.push(Kind::Text, id, text, bounds, bounds, Vector::ZERO);
    }

    fn finish(&self) -> Outcome<Tree> {
        Outcome::Some(Tree(self.seen.take()))
    }
}

/// Screenshots only (`bench shots`): BENCH_HOLD_MS keeps the window up that many milliseconds.
pub fn hold() -> Option<std::time::Duration> {
    std::env::var("BENCH_HOLD_MS").ok()?.trim().parse().ok().map(std::time::Duration::from_millis)
}
