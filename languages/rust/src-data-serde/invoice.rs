//! Task: invoice - a month-end invoice run with exact decimal money.
//!
//! Third-party variant: the five files are read with the `csv` crate (one reused `StringRecord`
//! for the large orders file) and all money is `rust_decimal::Decimal` (96-bit exact base-10).
//! Unit prices are parsed from their text ("1907.4015", scale 4), and every rounding step of the
//! spec is `round_dp_with_strategy(.., MidpointAwayFromZero)`: half-up, since all amounts here are
//! non-negative. Amounts are printed with `{:.2}` / `{:.4}`. The structure is the std row's:
//! HashMaps for customers, products and tax rates, tiers sorted largest threshold first, a
//! BTreeMap so invoices come out in customer-id order.

use rust_decimal::{Decimal, RoundingStrategy};
use std::collections::{BTreeMap, HashMap};
use std::env;
use std::fs;
use std::io::{self, BufWriter, Write};

const HALF_UP: RoundingStrategy = RoundingStrategy::MidpointAwayFromZero;

fn bad(what: &str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, what.to_string())
}

fn reader(path: &str) -> io::Result<csv::Reader<fs::File>> {
    csv::ReaderBuilder::new().has_headers(true).from_path(path).map_err(|e| io::Error::new(io::ErrorKind::Other, format!("{path}: {e}")))
}

/// All data rows of a small file as owned string records.
fn records(path: &str) -> io::Result<Vec<csv::StringRecord>> {
    reader(path)?.records().collect::<Result<_, _>>().map_err(io::Error::from)
}

fn dec(text: &str) -> io::Result<Decimal> {
    text.parse().map_err(|_| bad("bad number"))
}

/// One accepted order line.
struct Line {
    order_id: String,
    sku: String,
    qty: i64,
    price: Decimal,
    bp: i64,
    amount: Decimal,
    reduced: bool,
}

fn main() -> io::Result<()> {
    let args: Vec<String> = env::args().collect();
    if args.len() < 7 {
        eprintln!("usage: invoice customers.csv products.csv orders.csv tax.csv discounts.csv output-path");
        std::process::exit(2);
    }
    let customer_rows = records(&args[1])?;
    let product_rows = records(&args[2])?;
    let tax_rows = records(&args[4])?;
    let discount_rows = records(&args[5])?;

    // customer id -> (name, region)
    let customers: HashMap<&str, (&str, &str)> = customer_rows.iter().map(|r| (&r[0], (&r[1], &r[2]))).collect();
    // sku -> (unit price, reduced tax class)
    let mut products: HashMap<&str, (Decimal, bool)> = HashMap::new();
    for r in &product_rows {
        products.insert(&r[0], (dec(&r[2])?, &r[3] == "R"));
    }
    // (region, class) -> rate in basis points
    let mut rates: HashMap<(&str, &str), i64> = HashMap::new();
    for r in &tax_rows {
        rates.insert((&r[0], &r[1]), r[2].parse().map_err(|_| bad("bad tax rate"))?);
    }
    // (min_qty, discount_bp), largest threshold first
    let mut tiers: Vec<(i64, i64)> = Vec::new();
    for r in &discount_rows {
        tiers.push((r[0].parse().map_err(|_| bad("bad tier"))?, r[1].parse().map_err(|_| bad("bad tier"))?));
    }
    tiers.sort_unstable_by(|a, b| b.cmp(a));
    let discount_bp = |qty: i64| tiers.iter().find(|&&(min, _)| qty >= min).map_or(0, |&(_, bp)| bp);
    let ten_thousand = Decimal::from(10000);

    // Price every order line in file order; group the accepted ones per customer (id order).
    let mut invoices: BTreeMap<String, Vec<Line>> = BTreeMap::new();
    let mut rejected = 0u64;
    let mut orders = reader(&args[3])?;
    let mut rec = csv::StringRecord::new();
    while orders.read_record(&mut rec)? {
        let (order_id, cid, sku) = (&rec[0], &rec[2], &rec[3]);
        let qty: i64 = rec[4].parse().map_err(|_| bad("bad quantity"))?;
        let (Some(&(price, reduced)), true, true) = (products.get(sku), customers.contains_key(cid), (1..=999).contains(&qty)) else {
            rejected += 1;
            continue;
        };
        let bp = discount_bp(qty);
        let gross = Decimal::from(qty) * price;
        let discount = (gross * Decimal::from(bp) / ten_thousand).round_dp_with_strategy(4, HALF_UP);
        let amount = (gross - discount).round_dp_with_strategy(2, HALF_UP);
        let line = Line { order_id: order_id.to_owned(), sku: sku.to_owned(), qty, price, bp, amount, reduced };
        match invoices.get_mut(cid) {
            Some(v) => v.push(line),
            None => {
                invoices.insert(cid.to_owned(), vec![line]);
            }
        }
    }

    let mut out = BufWriter::with_capacity(1 << 16, fs::File::create(&args[6])?);
    let (mut n_lines, mut g_sub, mut g_tax) = (0usize, Decimal::ZERO, Decimal::ZERO);
    let mut largest: (&str, Option<Decimal>) = ("", None);
    for (number, (cid, lines)) in invoices.iter().enumerate() {
        let (name, region) = customers[cid.as_str()];
        writeln!(out, "INVOICE|{}|{cid}|{name}|{region}", number + 1)?;
        let (mut taxable_s, mut taxable_r) = (Decimal::ZERO, Decimal::ZERO);
        for l in lines {
            writeln!(out, "LINE|{}|{}|{}|{:.4}|{}|{:.2}", l.order_id, l.sku, l.qty, l.price, l.bp, l.amount)?;
            if l.reduced { taxable_r += l.amount } else { taxable_s += l.amount }
        }
        n_lines += lines.len();
        let subtotal = taxable_s + taxable_r;
        writeln!(out, "SUBTOTAL|{subtotal:.2}")?;
        let mut tax = Decimal::ZERO;
        for (class, taxable) in [("S", taxable_s), ("R", taxable_r)] {
            let rate = *rates.get(&(region, class)).ok_or_else(|| bad("missing tax rate"))?;
            let t = (taxable * Decimal::from(rate) / ten_thousand).round_dp_with_strategy(2, HALF_UP);
            tax += t;
            writeln!(out, "TAX|{class}|{rate}|{taxable:.2}|{t:.2}")?;
        }
        let total = subtotal + tax;
        writeln!(out, "TOTAL|{total:.2}\nEND")?;
        g_sub += subtotal;
        g_tax += tax;
        if largest.1.is_none_or(|best| total > best) {
            largest = (cid, Some(total)); // ascending ids: the first (lowest) one wins ties
        }
    }
    let g_total = g_sub + g_tax;
    writeln!(out, "GRAND|{}|{n_lines}|{g_sub:.2}|{g_tax:.2}|{g_total:.2}", invoices.len())?;
    out.flush()?;

    let mut so = BufWriter::new(io::stdout().lock());
    writeln!(so, "customers={}", customers.len())?;
    writeln!(so, "invoices={}", invoices.len())?;
    writeln!(so, "lines={n_lines}")?;
    writeln!(so, "rejected={rejected}")?;
    writeln!(so, "subtotal={g_sub:.2}")?;
    writeln!(so, "tax={g_tax:.2}")?;
    writeln!(so, "total={g_total:.2}")?;
    writeln!(so, "largest={}|{:.2}", largest.0, largest.1.unwrap_or(Decimal::ZERO))?;
    so.flush()
}
