//! Task: http - minimal HTTP server, here on axum + tokio (third-party variant).
//!
//! Approach: an axum `Router` with three routes and a 404 fallback, served by `axum::serve` on a
//! tokio multi-threaded runtime (hyper underneath). `/json` reads `n` with the `Query` extractor
//! and answers with `Json` of a derived `Serialize` struct; serde_json writes it compactly in field
//! order, which is the exact body the task asks for. `/shutdown` answers "bye" and wakes the
//! graceful-shutdown future, so `main` returns (exit code 0) once that connection has closed.
//! hyper honours the harness's `Connection: close`, so each request still gets its own connection.

use axum::extract::{Query, State};
use axum::http::{StatusCode, header};
use axum::response::IntoResponse;
use axum::routing::get;
use axum::{Json, Router};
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

const TEXT: [(header::HeaderName, &str); 1] = [(header::CONTENT_TYPE, "text/plain")];

async fn hello() -> impl IntoResponse {
    (TEXT, "Hello, World!")
}

async fn json(Query(q): Query<HashMap<String, String>>) -> Json<Squares> {
    let n: u64 = q.get("n").and_then(|v| v.parse().ok()).unwrap_or(0);
    let items: Vec<Item> = (0..n).map(|i| Item { id: i, sq: i * i }).collect();
    Json(Squares { n, sum: items.iter().map(|it| it.sq).sum(), items })
}

async fn shutdown(State(stop): State<Arc<Notify>>) -> impl IntoResponse {
    stop.notify_one();
    (TEXT, "bye")
}

async fn not_found() -> impl IntoResponse {
    (StatusCode::NOT_FOUND, TEXT, "Not Found")
}

#[tokio::main]
async fn main() -> std::io::Result<()> {
    let port: u16 = std::env::args().nth(1).and_then(|s| s.parse().ok()).expect("usage: http port");
    let stop = Arc::new(Notify::new());
    let app = Router::new()
        .route("/", get(hello))
        .route("/json", get(json))
        .route("/shutdown", get(shutdown))
        .fallback(not_found)
        .with_state(Arc::clone(&stop));
    let listener = tokio::net::TcpListener::bind(("127.0.0.1", port)).await?;
    axum::serve(listener, app).with_graceful_shutdown(async move { stop.notified().await }).await
}
