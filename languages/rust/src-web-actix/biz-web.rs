//! Task: biz-web - server-rendered customer records web app on actix-web (third-party variant).
//!
//! Approach: an actix-web `App` with exact resources (`/`, `/customers/{id}/edit`,
//! `/customers/{id}`, `/shutdown`); a 404 `text/plain` default service answers unknown paths, and
//! each resource's default service answers other methods with the same 404 (actix-web would say
//! 405). The query string and the urlencoded form body come through actix-web's `Query` and `Form`
//! extractors into a HashMap (serde_urlencoded: '+' is a space, %XX a byte, then UTF-8; a repeated
//! key keeps its last value); the form limit is raised from 16 KiB to 2 MiB, axum's default. The
//! customers file is parsed once with serde_json into derived structs. Pages are built with
//! `format!`/`push_str` exactly as in the std row; every text from the data goes through `escape`.
//!
//! Customers live in a Vec (ids are 1..N in file order) behind one std `RwLock` (no `.await` while
//! it is held), shared by the worker threads through `web::Data`; a save replaces the whole record
//! under the write lock. `/shutdown` answers "bye" and wakes a task that stops the server
//! gracefully, so `main` returns and the process exits with 0.

use actix_web::http::header;
use actix_web::{App, HttpResponse, HttpServer, web};
use serde::Deserialize;
use std::collections::HashMap;
use std::sync::{Arc, RwLock};
use tokio::sync::Notify;

// ---------------------------------------------------------------- customers and validation

#[derive(Clone, Deserialize)]
struct Customer {
    id: i64,
    name: String,
    email: String,
    phone: String,
    credit_limit: i64,
    active: bool,
    notes: String,
}

#[derive(Deserialize)]
struct CustomersFile {
    customers: Vec<Customer>,
}

/// The six editable values as a form holds them (credit limit as text).
struct Form {
    name: String,
    email: String,
    phone: String,
    credit_limit: String,
    active: bool,
    notes: String,
}

impl From<&Customer> for Form {
    fn from(c: &Customer) -> Form {
        Form {
            name: c.name.clone(),
            email: c.email.clone(),
            phone: c.phone.clone(),
            credit_limit: c.credit_limit.to_string(),
            active: c.active,
            notes: c.notes.clone(),
        }
    }
}

/// The rules shared with biz-desktop; returns the failing fields in order.
fn validate(f: &Form) -> Vec<&'static str> {
    let mut errors = Vec::new();
    let n = f.name.chars().count();
    if !(1..=100).contains(&n) {
        errors.push("name");
    }
    let ok_email = match f.email.split_once('@') {
        Some((local, domain)) if !local.is_empty() && !domain.contains('@') => {
            let mut inner = domain.chars();
            inner.next();
            inner.next_back();
            inner.as_str().contains('.')
        }
        _ => false,
    };
    if !ok_email {
        errors.push("email");
    }
    let c = &f.credit_limit;
    if !((1..=7).contains(&c.len()) && c.bytes().all(|b| b.is_ascii_digit()) && c.parse::<u32>().is_ok_and(|v| v <= 1_000_000)) {
        errors.push("credit_limit");
    }
    errors
}

fn message(field: &str) -> &'static str {
    match field {
        "name" => "Name must be 1 to 100 characters.",
        "email" => "Email must look like name@example.com.",
        _ => "Credit limit must be a whole number from 0 to 1000000.",
    }
}

// ---------------------------------------------------------------- HTML

/// HTML-escapes text for element content and attribute values.
fn escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 16);
    for c in s.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#x27;"),
            c => out.push(c),
        }
    }
    out
}

const PAGE_SIZE: usize = 50;

fn list_page(customers: &[Customer], page: usize, pages: usize) -> String {
    let mut s = format!(
        "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customers</title></head><body>\n<h1>Customers</h1>\n\
         <table data-page=\"{page}\" data-pages=\"{pages}\" data-total=\"{}\">\n\
         <tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n",
        customers.len()
    );
    let end = (page * PAGE_SIZE).min(customers.len());
    for c in &customers[(page - 1) * PAGE_SIZE..end] {
        s.push_str(&format!(
            "<tr data-id=\"{id}\"><td data-field=\"name\">{}</td><td data-field=\"email\">{}</td>\
             <td data-field=\"credit_limit\">{}</td><td data-field=\"active\">{}</td>\
             <td><a href=\"/customers/{id}/edit\">Edit</a></td></tr>\n",
            escape(&c.name),
            escape(&c.email),
            c.credit_limit,
            if c.active { "yes" } else { "no" },
            id = c.id
        ));
    }
    s.push_str("</table>\n<p>");
    if page > 1 {
        s.push_str(&format!("<a href=\"/?page={}\">Previous</a> ", page - 1));
    }
    if page < pages {
        s.push_str(&format!("<a href=\"/?page={}\">Next</a>", page + 1));
    }
    s.push_str("</p>\n</body></html>\n");
    s
}

fn edit_page(id: i64, v: &Form, saved: bool, errors: &[&str]) -> String {
    let mut s = format!("<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Edit customer {id}</title></head><body>\n<h1>Customer {id}</h1>\n");
    if saved {
        s.push_str("<p data-saved=\"1\">Saved</p>\n");
    }
    if !errors.is_empty() {
        s.push_str(&format!("<ul data-errors=\"{}\">\n", errors.len()));
        for f in errors {
            s.push_str(&format!("<li data-error=\"{f}\">{}</li>\n", message(f)));
        }
        s.push_str("</ul>\n");
    }
    s.push_str(&format!(
        "<form method=\"post\" action=\"/customers/{id}\">\n\
         <label>Name <input type=\"text\" name=\"name\" value=\"{}\"></label><br>\n\
         <label>Email <input type=\"text\" name=\"email\" value=\"{}\"></label><br>\n\
         <label>Phone <input type=\"text\" name=\"phone\" value=\"{}\"></label><br>\n\
         <label>Credit limit <input type=\"text\" name=\"credit_limit\" value=\"{}\"></label><br>\n\
         <label><input type=\"checkbox\" name=\"active\" value=\"1\"{}> Active</label><br>\n\
         <label>Notes <textarea name=\"notes\">{}</textarea></label><br>\n\
         <button type=\"submit\">Save</button>\n</form>\n<p><a href=\"/\">Back to the list</a></p>\n</body></html>\n",
        escape(&v.name),
        escape(&v.email),
        escape(&v.phone),
        escape(&v.credit_limit),
        if v.active { " checked" } else { "" },
        escape(&v.notes)
    ));
    s
}

// ---------------------------------------------------------------- HTTP

/// A decimal integer (ASCII digits only), saturated; None for anything else.
fn decimal(s: &str) -> Option<usize> {
    if s.is_empty() || !s.bytes().all(|c| c.is_ascii_digit()) {
        return None;
    }
    Some(s.bytes().fold(0usize, |n, c| n.saturating_mul(10).saturating_add(usize::from(c - b'0'))))
}

struct Records {
    customers: RwLock<Vec<Customer>>,
    stop: Notify,
}

type Shared = web::Data<Records>;
type Pairs = HashMap<String, String>;

/// The customer index for a path segment, if it names an existing customer.
fn find(app: &Records, seg: &str) -> Option<usize> {
    let id = decimal(seg)?;
    (1..=app.customers.read().unwrap().len()).contains(&id).then(|| id - 1)
}

fn html(status: actix_web::http::StatusCode, page: String) -> HttpResponse {
    HttpResponse::build(status).content_type("text/html; charset=utf-8").body(page)
}

async fn not_found() -> HttpResponse {
    HttpResponse::NotFound().content_type("text/plain").body("Not Found")
}

async fn list(app: Shared, q: web::Query<Pairs>) -> HttpResponse {
    let customers = app.customers.read().unwrap();
    let pages = customers.len().div_ceil(PAGE_SIZE);
    match decimal(q.get("page").map_or("1", String::as_str)) {
        Some(p) if (1..=pages).contains(&p) => html(actix_web::http::StatusCode::OK, list_page(&customers, p, pages)),
        _ => not_found().await,
    }
}

async fn edit(app: Shared, id: web::Path<String>, q: web::Query<Pairs>) -> HttpResponse {
    let Some(k) = find(&app, &id) else { return not_found().await };
    let saved = q.get("saved").is_some_and(|v| v == "1");
    let c = app.customers.read().unwrap()[k].clone();
    html(actix_web::http::StatusCode::OK, edit_page(c.id, &Form::from(&c), saved, &[]))
}

async fn save(app: Shared, id: web::Path<String>, form: web::Form<Pairs>) -> HttpResponse {
    let Some(k) = find(&app, &id) else { return not_found().await };
    let mut form = form.into_inner();
    let mut take = |key: &str| form.remove(key).unwrap_or_default();
    let v = Form {
        name: take("name"),
        email: take("email"),
        phone: take("phone"),
        credit_limit: take("credit_limit"),
        notes: take("notes"),
        active: form.contains_key("active"),
    };
    let id = k as i64 + 1;
    let errors = validate(&v);
    if !errors.is_empty() {
        return html(actix_web::http::StatusCode::UNPROCESSABLE_ENTITY, edit_page(id, &v, false, &errors));
    }
    let record = Customer {
        id,
        credit_limit: v.credit_limit.parse().unwrap(),
        name: v.name,
        email: v.email,
        phone: v.phone,
        active: v.active,
        notes: v.notes,
    };
    app.customers.write().unwrap()[k] = record;
    HttpResponse::SeeOther().insert_header((header::LOCATION, format!("/customers/{id}/edit?saved=1"))).finish()
}

async fn shutdown(app: Shared) -> HttpResponse {
    app.stop.notify_one();
    HttpResponse::Ok().content_type("text/plain").body("bye")
}

/// A path with one route; another method gets the 404.
fn resource(path: &str, route: actix_web::Route) -> actix_web::Resource {
    web::resource(path).route(route).default_service(web::to(not_found))
}

#[actix_web::main]
async fn main() -> Result<(), String> {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 3 {
        return Err("usage: biz-web port customers-path".into());
    }
    let port: u16 = args[1].parse().map_err(|_| "bad port")?;
    let text = std::fs::read(&args[2]).map_err(|e| format!("{}: {e}", args[2]))?;
    let file: CustomersFile = serde_json::from_slice(&text).map_err(|e| e.to_string())?;
    if file.customers.iter().enumerate().any(|(i, c)| c.id != i as i64 + 1) {
        return Err("ids are not 1..N in file order".into());
    }
    let app = web::Data::from(Arc::new(Records { customers: RwLock::new(file.customers), stop: Notify::new() }));

    let data = app.clone();
    let server = HttpServer::new(move || {
        App::new()
            .app_data(data.clone())
            .app_data(web::FormConfig::default().limit(2 << 20))
            .service(resource("/", web::get().to(list)))
            .service(resource("/customers/{id}/edit", web::get().to(edit)))
            .service(resource("/customers/{id}", web::post().to(save)))
            .service(resource("/shutdown", web::get().to(shutdown)))
            .default_service(web::to(not_found))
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
