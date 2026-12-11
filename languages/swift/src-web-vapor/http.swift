// Task: http - minimal HTTP server, here on Vapor 4 (SwiftNIO), third-party variant web-vapor.
//
// Approach: three Vapor routes ("/", "/json", "/shutdown") on a Vapor Application bound to
// 127.0.0.1:<port>; everything else is a 404 "Not Found" from a small middleware that replaces
// Vapor's JSON ErrorMiddleware. `n` comes from Vapor's query decoder; the /json body is built by
// string interpolation in the exact byte layout. Vapor (SwiftNIO) runs one event loop per core and
// honours the harness's `Connection: close`, so each request still gets its own connection.
// `/shutdown` answers "bye" and stops the application, so main returns with exit code 0.

import Foundation
import Vapor

// MARK: - Vapor set-up shared by the three web-vapor programs

/// A response with an exact Content-Type (Vapor adds Content-Length).
func reply(_ status: HTTPResponseStatus, _ type: String?, _ body: String, headers extra: [(String, String)] = []) -> Response {
    var h = HTTPHeaders()
    if let type { h.add(name: .contentType, value: type) }
    for (k, v) in extra { h.add(name: k, value: v) }
    return Response(status: status, headers: h, body: .init(string: body))
}

/// Replaces Vapor's ErrorMiddleware: an unmatched route (Vapor throws Abort(.notFound), also for a
/// known path with another method) or any other error becomes the task's own 404. A path that
/// Vapor's router would normalise ("//", a trailing "/", an empty segment) is refused first, so
/// matching is exact.
struct NotFoundMiddleware: AsyncMiddleware {
    let notFound: @Sendable () -> Response
    func respond(to req: Request, chainingTo next: AsyncResponder) async throws -> Response {
        // Foundation's URL parsing reads a target starting with "//" as an (empty) authority with an
        // empty path, which the router would then match as "/".
        let path = req.url.path
        if req.url.host != nil || !path.hasPrefix("/") || (path != "/" && (path.hasSuffix("/") || path.contains("//"))) {
            return notFound()
        }
        do { return try await next.respond(to: req) } catch { return notFound() }
    }
}

/// A Vapor application on 127.0.0.1:<port> with logging at warning level (no per-request logs).
/// Vapor's own command line is bypassed (the task's arguments are not Vapor commands).
func makeApp(port: Int, notFound: @escaping @Sendable () -> Response) async throws -> Application {
    LoggingSystem.bootstrap { label in
        var handler = StreamLogHandler.standardError(label: label)
        handler.logLevel = .warning
        return handler
    }
    let app = try await Application.make(Environment(name: "production", arguments: ["vapor", "serve"]))
    app.http.server.configuration.hostname = "127.0.0.1"
    app.http.server.configuration.port = port
    app.middleware = Middlewares()
    app.middleware.use(NotFoundMiddleware(notFound: notFound))
    return app
}

/// GET /shutdown: answer "bye" and stop the server; Vapor finishes the in-flight response before
/// it closes, `execute()` returns and the program exits with status 0.
func addShutdown(_ app: Application) {
    app.get("shutdown") { req -> Response in
        req.application.running?.stop()
        return reply(.ok, "text/plain", "bye")
    }
}

/// Runs the server until /shutdown.
func serve(_ app: Application) async throws {
    try await app.execute()
    try await app.asyncShutdown()
}

/// The collected request body as bytes.
func bodyBytes(_ req: Request) -> [UInt8] {
    req.body.data.map { Array($0.readableBytesView) } ?? []
}

/// {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]} with no whitespace.
func jsonBody(_ n: Int) -> String {
    var sum = 0
    var body = ""
    body.reserveCapacity(32 + n * 24)
    for i in 0..<n {
        sum += i * i
        body += i > 0 ? ",{\"id\":\(i),\"sq\":\(i * i)}" : "{\"id\":\(i),\"sq\":\(i * i)}"
    }
    return "{\"n\":\(n),\"sum\":\(sum),\"items\":[\(body)]}"
}

@main
enum Main {
    static func main() async throws {
        guard CommandLine.arguments.count >= 2, let port = Int(CommandLine.arguments[1]) else {
            FileHandle.standardError.write("usage: http port\n".data(using: .utf8)!)
            exit(2)
        }
        let app = try await makeApp(port: port) { reply(.notFound, "text/plain", "Not Found") }
        app.get { _ in reply(.ok, "text/plain", "Hello, World!") }
        app.get("json") { req -> Response in
            let n = (try? req.query.get(Int.self, at: "n")) ?? 0
            return reply(.ok, "application/json", jsonBody(n))
        }
        addShutdown(app)
        try await serve(app)
    }
}
