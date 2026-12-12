//! Task: orders-api - JSON REST service with a status workflow and an append-only journal, on
//! actix-web with serde_json (third-party variant).
//!
//! Approach: an actix-web `App` with the contract's resources; every other path, and every other
//! method on a known path (actix-web would say 405), goes to a 404 `{"error":"not_found"}` default
//! service. Request bodies are taken as raw `Bytes` (limit raised from 256 KiB to 2 MiB, axum's
//! default) and parsed with `serde_json::from_slice` into a `Value`, so the checks run in the
//! contract's order with the contract's error codes (the `Json` extractor would answer with its
//! own errors). "Integer" is `Number::is_i64`/`is_u64`: serde_json reads `2.0` and `2e0` as floats,
//! so they are rejected. Orders are written with `HttpResponse::json` of derived `Serialize`
//! structs, whose field order is the contract's.
//!
//! One std `Mutex` guards the orders, the id counter and the journal (no `.await` while it is
//! held), shared by the worker threads through `web::Data`: a change takes the lock, applies the
//! change, appends its journal line with one `write_all` on the unbuffered `std::fs::File` (so it
//! has reached the OS; no fsync) and releases the lock before the response is sent.
//! `GET /shutdown` answers "bye" and wakes a task that stops the server gracefully, so `main`
//! returns with exit code 0.

use actix_web::http::{StatusCode, header};
use actix_web::{App, HttpResponse, HttpServer, web};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::fs::{File, OpenOptions};
use std::io::{self, Write};
use std::sync::{Arc, Mutex};
use tokio::sync::Notify;

// ---------------------------------------------------------------- orders

#[derive(Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
enum Status {
    New,
    Paid,
    Shipped,
    Cancelled,
}

impl Status {
    fn can_become(self, to: Status) -> bool {
        matches!((self, to), (Status::New, Status::Paid) | (Status::Paid, Status::Shipped) | (Status::New, Status::Cancelled))
    }
}

#[derive(Clone, Serialize, Deserialize)]
struct Line {
    sku: String,
    qty: i64,
}

#[derive(Clone, Serialize, Deserialize)]
struct Order {
    id: i64,
    customer_id: i64,
    status: Status,
    lines: Vec<Line>,
    total_qty: i64,
}

/// One journal line; serde writes `{"op":"create","order":{...}}` / `{"op":"status","id":7,"status":"paid"}`.
#[derive(Serialize, Deserialize)]
#[serde(tag = "op", rename_all = "lowercase")]
enum Entry {
    Create { order: Order },
    Status { id: i64, status: Status },
}

#[derive(Serialize)]
struct CustomerOrders<'a> {
    customer_id: i64,
    orders: Vec<&'a Order>,
}

/// Everything the lock guards: orders by id (index id - 1), per-customer ids, the journal.
struct Store {
    orders: Vec<Order>,
    by_customer: HashMap<i64, Vec<usize>>, // customer id -> order indices, ascending
    journal: File,
}

impl Store {
    fn add(&mut self, order: Order) {
        self.by_customer.entry(order.customer_id).or_default().push(self.orders.len());
        self.orders.push(order);
    }

    fn get(&self, id: i64) -> Option<usize> {
        (id >= 1 && id as u64 <= self.orders.len() as u64).then(|| (id - 1) as usize)
    }

    fn append(&mut self, entry: &Entry) -> io::Result<()> {
        let mut line = serde_json::to_vec(entry)?;
        line.push(b'\n');
        self.journal.write_all(&line) // File is unbuffered: one write(2), no fsync
    }
}

struct Orders {
    customers: HashSet<i64>,
    store: Mutex<Store>,
    stop: Notify,
}

type Shared = web::Data<Orders>;

fn is_sku(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 8 && b[..3].iter().all(u8::is_ascii_uppercase) && b[3] == b'-' && b[4..].iter().all(u8::is_ascii_digit)
}

/// A decimal integer path segment or query value (ASCII digits only), saturated.
fn path_id(s: &str) -> Option<i64> {
    if s.is_empty() || !s.bytes().all(|c| c.is_ascii_digit()) {
        return None;
    }
    Some(s.bytes().fold(0i64, |n, c| n.saturating_mul(10).saturating_add(i64::from(c - b'0'))))
}

/// A JSON integer: a number without fraction or exponent (u64 beyond i64 saturates).
fn as_int(v: &Value) -> Option<i64> {
    match v {
        Value::Number(n) => n.as_i64().or_else(|| n.as_u64().map(|_| i64::MAX)),
        _ => None,
    }
}

fn error(status: StatusCode, code: &str) -> HttpResponse {
    HttpResponse::build(status).json(serde_json::json!({ "error": code }))
}

fn not_found() -> HttpResponse {
    error(StatusCode::NOT_FOUND, "not_found")
}

fn server_error(e: io::Error) -> HttpResponse {
    eprintln!("journal write failed: {e}");
    HttpResponse::InternalServerError().finish()
}

async fn fallback() -> HttpResponse {
    not_found()
}

/// POST /orders: validation in the contract's order, then the change under the lock.
async fn create(app: Shared, body: web::Bytes) -> HttpResponse {
    let bad = || error(StatusCode::BAD_REQUEST, "bad_request");
    let Ok(req) = serde_json::from_slice::<Value>(&body) else { return bad() };
    let (Some(customer_id), Some(Value::Array(items))) = (req.get("customer_id").and_then(as_int), req.get("lines")) else {
        return bad(); // also covers a non-object document: get() is None
    };
    let mut lines = Vec::with_capacity(items.len());
    for item in items {
        let (true, Some(Value::String(sku)), Some(qty)) = (item.is_object(), item.get("sku"), item.get("qty").and_then(as_int)) else {
            return bad();
        };
        lines.push(Line { sku: sku.clone(), qty });
    }
    if !app.customers.contains(&customer_id) {
        return error(StatusCode::UNPROCESSABLE_ENTITY, "unknown_customer");
    }
    if lines.is_empty() || lines.len() > 50 {
        return error(StatusCode::UNPROCESSABLE_ENTITY, "invalid_lines");
    }
    for l in &lines {
        if !is_sku(&l.sku) {
            return error(StatusCode::UNPROCESSABLE_ENTITY, "invalid_sku");
        }
        if !(1..=999).contains(&l.qty) {
            return error(StatusCode::UNPROCESSABLE_ENTITY, "invalid_qty");
        }
    }
    let total_qty = lines.iter().map(|l| l.qty).sum();
    let mut st = app.store.lock().unwrap();
    let order = Order { id: st.orders.len() as i64 + 1, customer_id, status: Status::New, lines, total_qty };
    let entry = Entry::Create { order };
    if let Err(e) = st.append(&entry) {
        return server_error(e);
    }
    let Entry::Create { order } = entry else { unreachable!() };
    st.add(order.clone());
    drop(st);
    HttpResponse::Created().insert_header((header::LOCATION, format!("/orders/{}", order.id))).json(order)
}

/// GET /orders/<id>
async fn read(app: Shared, id: web::Path<String>) -> HttpResponse {
    let st = app.store.lock().unwrap();
    match path_id(&id).and_then(|id| st.get(id)) {
        Some(k) => HttpResponse::Ok().json(&st.orders[k]),
        None => not_found(),
    }
}

/// PATCH /orders/<id>
async fn patch(app: Shared, id: web::Path<String>, body: web::Bytes) -> HttpResponse {
    let mut st = app.store.lock().unwrap();
    let Some(k) = path_id(&id).and_then(|id| st.get(id)) else { return not_found() };
    let to = serde_json::from_slice::<Value>(&body).ok().and_then(|v| v.get("status").cloned()).and_then(|s| serde_json::from_value::<Status>(s).ok());
    let Some(to) = to else { return error(StatusCode::BAD_REQUEST, "bad_request") };
    if !st.orders[k].status.can_become(to) {
        return error(StatusCode::CONFLICT, "invalid_transition");
    }
    st.orders[k].status = to;
    if let Err(e) = st.append(&Entry::Status { id: k as i64 + 1, status: to }) {
        return server_error(e);
    }
    HttpResponse::Ok().json(&st.orders[k])
}

/// GET /customers/<id>/orders?limit=N
async fn list(app: Shared, id: web::Path<String>, q: web::Query<HashMap<String, String>>) -> HttpResponse {
    let Some(cid) = path_id(&id).filter(|c| app.customers.contains(c)) else { return not_found() };
    let Some(limit) = path_id(q.get("limit").map_or("10", String::as_str)).filter(|n| (1..=100).contains(n)) else {
        return error(StatusCode::BAD_REQUEST, "bad_request");
    };
    let st = app.store.lock().unwrap();
    let orders = st.by_customer.get(&cid).map_or_else(Vec::new, |ids| ids.iter().rev().take(limit as usize).map(|&k| &st.orders[k]).collect());
    HttpResponse::Ok().json(CustomerOrders { customer_id: cid, orders })
}

async fn shutdown(app: Shared) -> HttpResponse {
    app.stop.notify_one();
    HttpResponse::Ok().content_type("text/plain").body("bye")
}

/// Replays the journal: every complete line, in order (a last line without '\n' is ignored).
fn replay(path: &str, st: &mut Store) -> Result<(), String> {
    let data = match std::fs::read(path) {
        Ok(d) => d,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(()),
        Err(e) => return Err(e.to_string()),
    };
    let mut lines: Vec<&[u8]> = data.split(|&c| c == b'\n').collect();
    lines.pop(); // the part after the last '\n'
    for line in lines {
        let bad = || format!("bad journal line: {}", String::from_utf8_lossy(line));
        match serde_json::from_slice::<Entry>(line).map_err(|_| bad())? {
            Entry::Create { order } => {
                if order.id != st.orders.len() as i64 + 1 {
                    return Err(bad());
                }
                st.add(order);
            }
            Entry::Status { id, status } => {
                let k = st.get(id).ok_or_else(bad)?;
                st.orders[k].status = status;
            }
        }
    }
    Ok(())
}

#[derive(Deserialize)]
struct CustomerId {
    id: i64,
}

#[derive(Deserialize)]
struct CustomersFile {
    customers: Vec<CustomerId>,
}

#[actix_web::main]
async fn main() -> Result<(), String> {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 4 {
        return Err("usage: orders-api port customers-path journal-path".into());
    }
    let port: u16 = args[1].parse().map_err(|_| "bad port")?;
    let text = std::fs::read(&args[2]).map_err(|e| format!("{}: {e}", args[2]))?;
    let file: CustomersFile = serde_json::from_slice(&text).map_err(|e| e.to_string())?;
    let customers: HashSet<i64> = file.customers.iter().map(|c| c.id).collect();

    let journal = OpenOptions::new().create(true).append(true).open(&args[3]).map_err(|e| e.to_string())?;
    let mut store = Store { orders: Vec::new(), by_customer: HashMap::new(), journal };
    replay(&args[3], &mut store)?;
    let app = web::Data::from(Arc::new(Orders { customers, store: Mutex::new(store), stop: Notify::new() }));

    let data = app.clone();
    let server = HttpServer::new(move || {
        let resource = |path: &str| web::resource(path).default_service(web::to(fallback));
        App::new()
            .app_data(data.clone())
            .app_data(web::PayloadConfig::new(2 << 20))
            .service(resource("/orders").route(web::post().to(create)))
            .service(resource("/orders/{id}").route(web::get().to(read)).route(web::patch().to(patch)))
            .service(resource("/customers/{id}/orders").route(web::get().to(list)))
            .service(resource("/shutdown").route(web::get().to(shutdown)))
            .default_service(web::to(fallback))
    })
    .bind(("127.0.0.1", port))
    .map_err(|e| e.to_string())?
    .run();
    let handle = server.handle();
    actix_web::rt::spawn(async move {
        app.stop.notified().await;
        handle.stop(true).await;
    });
    server.await.map_err(|e| e.to_string())
}
