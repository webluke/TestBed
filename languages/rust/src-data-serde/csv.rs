//! Task: csv - parse an RFC 4180 file and aggregate revenue per category and customer.
//!
//! Third-party variant: the `csv` crate (BurntSushi's csv-core state machine) reads the file
//! through a buffered reader; one `StringRecord` is reused for every row, so a row allocates
//! nothing. Quoted fields, doubled quotes and embedded line breaks are handled by the crate; the
//! default terminator accepts CRLF. Money stays in integer cents as in the std row: "642.68" is
//! split at the dot and parsed as two integers, never as a float.

use std::collections::HashMap;
use std::env;
use std::io::{self, BufWriter, Write};

#[derive(Default)]
struct Totals {
    rows: u64,
    quantity: i64,
    revenue: i64,
}

fn bad(what: &str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, what.to_string())
}

/// "642.68" -> 64268 (exactly two decimals, as the spec guarantees).
fn cents(text: &str) -> io::Result<i64> {
    let (whole, frac) = text.split_once('.').ok_or_else(|| bad("bad price"))?;
    let whole: i64 = whole.parse().map_err(|_| bad("bad price"))?;
    let frac: i64 = frac.parse().map_err(|_| bad("bad price"))?;
    Ok(whole * 100 + frac)
}

fn money(c: i64) -> String {
    format!("{}.{:02}", c / 100, c % 100)
}

fn main() -> io::Result<()> {
    let path = env::args().nth(1).expect("usage: csv input-path");
    let mut reader = csv::ReaderBuilder::new().has_headers(true).from_path(path)?;
    let header = reader.headers()?.clone();
    let col = |name: &str| header.iter().position(|h| h == name).ok_or_else(|| bad("missing column"));
    let (ci, qi, pi, ui, mi) = (col("category")?, col("quantity")?, col("unit_price")?, col("customer")?, col("comment")?);

    let mut rows = 0u64;
    let mut multiline = 0u64;
    let mut by_cat: HashMap<String, Totals> = HashMap::new();
    let mut by_customer: HashMap<String, i64> = HashMap::new();
    let mut rec = csv::StringRecord::new();
    while reader.read_record(&mut rec)? {
        rows += 1;
        if rec[mi].contains(['\n', '\r']) {
            multiline += 1;
        }
        let qty: i64 = rec[qi].parse().map_err(|_| bad("bad quantity"))?;
        let revenue = qty * cents(&rec[pi])?;

        let cat = &rec[ci];
        if !by_cat.contains_key(cat) {
            by_cat.insert(cat.to_owned(), Totals::default());
        }
        let t = by_cat.get_mut(cat).unwrap();
        t.rows += 1;
        t.quantity += qty;
        t.revenue += revenue;

        let customer = &rec[ui];
        match by_customer.get_mut(customer) {
            Some(total) => *total += revenue,
            None => {
                by_customer.insert(customer.to_owned(), revenue);
            }
        }
    }

    let mut out = BufWriter::new(io::stdout().lock());
    writeln!(out, "rows={rows}")?;
    writeln!(out, "multiline={multiline}")?;
    let mut cats: Vec<(&String, &Totals)> = by_cat.iter().collect();
    cats.sort_unstable_by(|a, b| a.0.cmp(b.0));
    for (name, t) in cats {
        writeln!(out, "{}|{}|{}|{}", name, t.rows, t.quantity, money(t.revenue))?;
    }
    let (best, best_rev) = by_customer
        .iter()
        .min_by(|a, b| b.1.cmp(a.1).then(a.0.cmp(b.0)))
        .ok_or_else(|| bad("no rows"))?;
    writeln!(out, "top_customer={}|{}", best, money(*best_rev))?;
    out.flush()
}
