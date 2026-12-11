//! Task: json - parse a JSON document, aggregate it, and write a filtered subset back as JSON.
//!
//! Third-party variant: serde + serde_json. The document is deserialised straight into typed
//! structs with `#[derive(Deserialize)]` (unknown fields are skipped, so any valid JSON with
//! this shape is accepted), and the output array is written with `serde_json::to_writer` from a
//! `#[derive(Serialize)]` struct. Everything else (the aggregation) is the same as the std row.
//!
//! Rust notes: strings are owned `String`s because escaped text can't be borrowed from the
//! input. A Rust `String` is UTF-8, so a note's code-point count is `chars().count()`.

use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::env;
use std::fs::{self, File};
use std::io::{self, BufWriter, Write};

#[derive(Deserialize)]
struct Doc {
    records: Vec<Record>,
}

#[derive(Deserialize)]
struct Record {
    id: u64,
    name: String,
    active: bool,
    score: f64,
    tags: Vec<String>,
    address: Address,
    notes: Option<String>,
}

#[derive(Deserialize)]
struct Address {
    city: String,
}

#[derive(Serialize)]
struct Picked<'a> {
    id: u64,
    name: &'a str,
    city: &'a str,
    score: f64,
}

fn main() -> io::Result<()> {
    let args: Vec<String> = env::args().collect();
    assert!(args.len() >= 3, "usage: json input-path output-path");
    let bytes = fs::read(&args[1])?;
    let doc: Doc = serde_json::from_slice(&bytes)?;
    drop(bytes);
    let records = &doc.records;

    let mut active = 0usize;
    let mut score_sum = 0.0f64;
    let mut tags: HashSet<&str> = HashSet::new();
    let mut note_cp = 0usize;
    let mut cities: HashMap<&str, usize> = HashMap::new();
    let mut picked: Vec<Picked> = Vec::new();
    for r in records {
        let city = r.address.city.as_str();
        score_sum += r.score;
        if r.active {
            active += 1;
            if r.score >= 90.0 {
                picked.push(Picked { id: r.id, name: &r.name, city, score: r.score });
            }
        }
        tags.extend(r.tags.iter().map(String::as_str));
        if let Some(note) = &r.notes {
            note_cp += note.chars().count();
        }
        *cities.entry(city).or_insert(0) += 1;
    }

    let mut top: Vec<(&str, usize)> = cities.into_iter().collect();
    top.sort_unstable_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(b.0)));
    top.truncate(5);

    picked.sort_by(|a, b| b.score.total_cmp(&a.score).then(a.id.cmp(&b.id)));
    let mut file = BufWriter::new(File::create(&args[2])?);
    serde_json::to_writer(&mut file, &picked)?;
    file.flush()?;

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "records={}", records.len())?;
    writeln!(out, "active={active}")?;
    writeln!(out, "score_sum={score_sum:.2}")?;
    writeln!(out, "unique_tags={}", tags.len())?;
    writeln!(out, "note_codepoints={note_cp}")?;
    for (name, count) in top {
        writeln!(out, "city={name} {count}")?;
    }
    out.flush()
}
