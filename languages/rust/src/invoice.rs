//! Task: invoice - a month-end invoice run with exact integer money.
//!
//! Approach: the five input files are simple CSV (no quoting, no embedded commas), so each one is
//! read whole and split on '\n' and ','. Customers, products and tax rates go into HashMaps keyed
//! by borrowed `&str` slices of the file buffers (no copies); the discount tiers are sorted by
//! threshold, largest first. Every order line is priced in file order: unit prices are parsed
//! straight into integer ten-thousandths ("1907.4015" -> 19074015, never through a float), the
//! discount is rounded half-up to ten-thousandths and the line amount half-up to cents, all in
//! i64. Accepted lines are grouped per customer; a BTreeMap keeps the customers in id (byte)
//! order, so the invoices come out numbered in the right order. Invoices are formatted into one
//! buffered writer and written to the output file; the summary goes to stdout.
//!
//! Rust notes: std only. Money is plain i64 (every value stays below 2^53, as the spec promises).

use std::collections::{BTreeMap, HashMap};
use std::env;
use std::fs;
use std::io::{self, BufWriter, Write};

/// The data rows of a CSV file (the header line is skipped), each split on ','.
fn rows(text: &str) -> impl Iterator<Item = Vec<&str>> {
    text.split('\n').skip(1).filter(|l| !l.is_empty()).map(|l| l.split(',').collect())
}

fn read(path: &str) -> io::Result<String> {
    fs::read_to_string(path).map_err(|e| io::Error::new(e.kind(), format!("{path}: {e}")))
}

fn bad(what: &str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, what.to_string())
}

/// "1907.4015" -> 19074015 (exactly four decimals, as the spec guarantees).
fn parse_price4(text: &str) -> io::Result<i64> {
    let (whole, frac) = text.split_once('.').ok_or_else(|| bad("price without decimals"))?;
    let whole: i64 = whole.parse().map_err(|_| bad("bad price"))?;
    let frac: i64 = frac.parse().map_err(|_| bad("bad price"))?;
    Ok(whole * 10000 + frac)
}

/// Formats an amount in cents as "<cents div 100>.<2 digits>".
struct Cents(i64);

impl std::fmt::Display for Cents {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}.{:02}", self.0 / 100, self.0 % 100)
    }
}

/// One accepted order line.
struct Line<'a> {
    order_id: &'a str,
    sku: &'a str,
    qty: i64,
    price4: i64,
    bp: i64,
    amount: i64,
    reduced: bool,
}

fn main() -> io::Result<()> {
    let args: Vec<String> = env::args().collect();
    if args.len() < 7 {
        eprintln!("usage: invoice customers.csv products.csv orders.csv tax.csv discounts.csv output-path");
        std::process::exit(2);
    }
    let customers_text = read(&args[1])?;
    let products_text = read(&args[2])?;
    let orders_text = read(&args[3])?;
    let tax_text = read(&args[4])?;
    let discounts_text = read(&args[5])?;

    // customer id -> (name, region)
    let customers: HashMap<&str, (&str, &str)> = rows(&customers_text).map(|r| (r[0], (r[1], r[2]))).collect();
    // sku -> (price4, reduced tax class)
    let mut products: HashMap<&str, (i64, bool)> = HashMap::new();
    for r in rows(&products_text) {
        products.insert(r[0], (parse_price4(r[2])?, r[3] == "R"));
    }
    // (region, class) -> rate in basis points
    let mut rates: HashMap<(&str, &str), i64> = HashMap::new();
    for r in rows(&tax_text) {
        rates.insert((r[0], r[1]), r[2].parse().map_err(|_| bad("bad tax rate"))?);
    }
    // (min_qty, discount_bp), largest threshold first
    let mut tiers: Vec<(i64, i64)> = Vec::new();
    for r in rows(&discounts_text) {
        tiers.push((r[0].parse().map_err(|_| bad("bad tier"))?, r[1].parse().map_err(|_| bad("bad tier"))?));
    }
    tiers.sort_unstable_by(|a, b| b.cmp(a));
    let discount_bp = |qty: i64| tiers.iter().find(|&&(min, _)| qty >= min).map_or(0, |&(_, bp)| bp);

    // Price every order line in file order; group the accepted ones per customer (id order).
    let mut invoices: BTreeMap<&str, Vec<Line>> = BTreeMap::new();
    let mut rejected = 0u64;
    for line in orders_text.split('\n').skip(1).filter(|l| !l.is_empty()) {
        let mut f = line.split(',');
        let (Some(order_id), Some(_date), Some(cid), Some(sku), Some(qty)) = (f.next(), f.next(), f.next(), f.next(), f.next()) else {
            return Err(bad("short order line"));
        };
        let qty: i64 = qty.parse().map_err(|_| bad("bad quantity"))?;
        let product = products.get(sku);
        let (Some(&(price4, reduced)), true, true) = (product, customers.contains_key(cid), (1..=999).contains(&qty)) else {
            rejected += 1;
            continue;
        };
        let bp = discount_bp(qty);
        let gross4 = qty * price4;
        let discount4 = (gross4 * bp + 5000) / 10000; // half-up to ten-thousandths
        let amount = (gross4 - discount4 + 50) / 100; // half-up to cents
        invoices.entry(cid).or_default().push(Line { order_id, sku, qty, price4, bp, amount, reduced });
    }

    let mut out = BufWriter::with_capacity(1 << 16, fs::File::create(&args[6])?);
    let (mut n_lines, mut g_sub, mut g_tax) = (0usize, 0i64, 0i64);
    let mut largest: (&str, i64) = ("", -1);
    for (number, (cid, lines)) in invoices.iter().enumerate() {
        let (name, region) = customers[cid];
        writeln!(out, "INVOICE|{}|{cid}|{name}|{region}", number + 1)?;
        let (mut taxable_s, mut taxable_r) = (0i64, 0i64);
        for l in lines {
            writeln!(out, "LINE|{}|{}|{}|{}.{:04}|{}|{}", l.order_id, l.sku, l.qty, l.price4 / 10000, l.price4 % 10000, l.bp, Cents(l.amount))?;
            if l.reduced { taxable_r += l.amount } else { taxable_s += l.amount }
        }
        n_lines += lines.len();
        let subtotal = taxable_s + taxable_r;
        writeln!(out, "SUBTOTAL|{}", Cents(subtotal))?;
        let mut tax = 0;
        for (class, taxable) in [("S", taxable_s), ("R", taxable_r)] {
            let rate = *rates.get(&(region, class)).ok_or_else(|| bad("missing tax rate"))?;
            let t = (taxable * rate + 5000) / 10000; // half-up to cents, per class
            tax += t;
            writeln!(out, "TAX|{class}|{rate}|{}|{}", Cents(taxable), Cents(t))?;
        }
        let total = subtotal + tax;
        writeln!(out, "TOTAL|{}\nEND", Cents(total))?;
        g_sub += subtotal;
        g_tax += tax;
        if total > largest.1 {
            largest = (cid, total); // ascending ids: the first (lowest) one wins ties
        }
    }
    writeln!(out, "GRAND|{}|{n_lines}|{}|{}|{}", invoices.len(), Cents(g_sub), Cents(g_tax), Cents(g_sub + g_tax))?;
    out.flush()?;

    let mut so = BufWriter::new(io::stdout().lock());
    writeln!(so, "customers={}", customers.len())?;
    writeln!(so, "invoices={}", invoices.len())?;
    writeln!(so, "lines={n_lines}")?;
    writeln!(so, "rejected={rejected}")?;
    writeln!(so, "subtotal={}", Cents(g_sub))?;
    writeln!(so, "tax={}", Cents(g_tax))?;
    writeln!(so, "total={}", Cents(g_sub + g_tax))?;
    writeln!(so, "largest={}|{}", largest.0, Cents(largest.1))?;
    so.flush()
}
