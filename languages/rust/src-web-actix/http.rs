//! Task: http - minimal HTTP server, here on actix-web (third-party variant).
//!
//! Approach: an actix-web `App` with three resources, each answering only GET; every other path,
//! and another method on a known path (actix-web would say 405), goes to a 404 default service.
//! `HttpServer` runs one `App` per worker thread (one per CPU, its default), each worker a
//! single-threaded tokio runtime. `/json` reads `n` with the `Query` extractor and answers with
//! `HttpResponse::json` of a derived `Serialize` struct; serde_json writes it compactly in field
//! order, which is the exact body the task asks for. `/shutdown` answers "bye" and wakes a task
//! that calls the server handle's graceful `stop`, so `main` returns (exit code 0) once that
//! connection has closed. actix-web honours the harness's `Connection: close`.

use actix_web::{App, HttpResponse, HttpServer, web};
use serde::Serialize;
use std::collections::HashMap;
use std::sync::Arc;
use tokio::sync::Notify;

#[derive(Serialize)]
struct Item {
    id: u64,
    sq: u64,
}

#[derive(Serialize)]
struct Squares {
    n: u64,
    sum: u64,
    items: Vec<Item>,
}

fn text(body: &'static str) -> HttpResponse {
    HttpResponse::Ok().content_type("text/plain").body(body)
}

async fn hello() -> HttpResponse {
    text("Hello, World!")
}

async fn json(q: web::Query<HashMap<String, String>>) -> HttpResponse {
    let n: u64 = q.get("n").and_then(|v| v.parse().ok()).unwrap_or(0);
    let items: Vec<Item> = (0..n).map(|i| Item { id: i, sq: i * i }).collect();
    HttpResponse::Ok().json(Squares { n, sum: items.iter().map(|it| it.sq).sum(), items })
}

async fn shutdown(stop: web::Data<Notify>) -> HttpResponse {
    stop.notify_one();
    text("bye")
}

async fn not_found() -> HttpResponse {
    HttpResponse::NotFound().content_type("text/plain").body("Not Found")
}

/// A path that answers GET only; another method gets the 404.
fn get(path: &str, route: actix_web::Route) -> actix_web::Resource {
    web::resource(path).route(route).default_service(web::to(not_found))
}

#[actix_web::main]
async fn main() -> std::io::Result<()> {
    let port: u16 = std::env::args().nth(1).and_then(|s| s.parse().ok()).expect("usage: http port");
    let stop = web::Data::from(Arc::new(Notify::new()));
    let data = stop.clone();
    let server = HttpServer::new(move || {
        App::new()
            .app_data(data.clone())
            .service(get("/", web::get().to(hello)))
            .service(get("/json", web::get().to(json)))
            .service(get("/shutdown", web::get().to(shutdown)))
            .default_service(web::to(not_found))
    })
    .bind(("127.0.0.1", port))?
    .run();
    let handle = server.handle();
    actix_web::rt::spawn(async move {
        stop.notified().await;
        handle.stop(true).await;
    });
    server.await
}
