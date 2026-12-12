// Task: http - minimal HTTP server, here on Hummingbird 2 (SwiftNIO), third-party variant
// web-hummingbird.
//
// Approach: three Hummingbird routes ("/", "/json", "/shutdown") on an Application bound to
// 127.0.0.1:<port>, run in a ServiceLifecycle ServiceGroup; everything else is a 404 "Not Found"
// from a small middleware that also refuses HEAD and paths the router would normalise. `n` is read
// from the raw query string; the /json body is built by string interpolation in the exact byte
// layout. Hummingbird (SwiftNIO) runs one event loop per core and honours the harness's
// `Connection: close`, so each request still gets its own connection. `/shutdown` answers "bye"
// and triggers the group's graceful shutdown, so main returns with exit code 0.

import Foundation
import HTTPTypes
import Hummingbird
import Logging
import ServiceLifecycle

// MARK: - Hummingbird set-up shared by the three web-hummingbird programs

/// A response with an exact Content-Type; the body is one ByteBuffer, so Hummingbird sends its
/// Content-Length.
func reply(_ status: HTTPResponse.Status, _ type: String?, _ body: String, location: String? = nil) -> Response {
    var h = HTTPFields()
    if let type { h[.contentType] = type }
    if let location { h[.location] = location }
    return Response(status: status, headers: h, body: .init(byteBuffer: ByteBuffer(string: body)))
}

/// The raw request target's path and query (Hummingbird's router splits the path into segments
/// and drops empty ones, so "//" and a trailing "/" would match).
func target(_ request: Request) -> (path: Substring, query: String) {
    let raw = request.head.path ?? ""
    let parts = raw.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
    return (parts[0], parts.count > 1 ? String(parts[1]) : "")
}

/// Runs first: refuses HEAD (Hummingbird answers it with the GET route) and any path the router
/// would normalise ("//", a trailing "/", an empty segment), and turns every error from the router
/// (no route: 404, another method on a known path) or a handler into the task's own 404.
struct ExactPaths<Context: RequestContext>: RouterMiddleware {
    let notFound: @Sendable () -> Response
    func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        let path = target(request).path
        if request.method == .head || !path.hasPrefix("/") || (path != "/" && (path.hasSuffix("/") || path.contains("//"))) {
            return notFound()
        }
        do { return try await next(request, context) } catch { return notFound() }
    }
}

func makeRouter(notFound: @escaping @Sendable () -> Response) -> Router<BasicRequestContext> {
    let router = Router()
    router.add(middleware: ExactPaths(notFound: notFound))
    return router
}

/// The service group that runs the application, so /shutdown can stop it.
final class Stopper: @unchecked Sendable {
    var group: ServiceGroup?
}
let stopper = Stopper()

/// GET /shutdown: answer "bye" and trigger a graceful shutdown; Hummingbird finishes the in-flight
/// response before it closes, the group's run() returns and the program exits with status 0.
func addShutdown(_ router: Router<BasicRequestContext>) {
    router.get("shutdown") { _, _ -> Response in
        Task { await stopper.group?.triggerGracefulShutdown() }
        return reply(.ok, "text/plain", "bye")
    }
}

/// Runs the application on 127.0.0.1:<port> until /shutdown, logging at warning level (no
/// per-request logs) and with no signal handling of its own.
func serve(_ router: Router<BasicRequestContext>, port: Int) async throws {
    var logger = Logger(label: "bench")
    logger.logLevel = .warning
    let app = Application(router: router, configuration: .init(address: .hostname("127.0.0.1", port: port)), logger: logger)
    let group = ServiceGroup(configuration: .init(services: [app], logger: logger))
    stopper.group = group
    try await group.run()
}

/// The collected request body as bytes (up to 1 MiB).
func bodyBytes(_ request: Request) async throws -> [UInt8] {
    Array(try await request.body.collect(upTo: 1 << 20).readableBytesView)
}

// MARK: - The task

/// The last value of `key` in a query string (no percent-decoding: `n` is digits).
func queryValue(_ query: String, _ key: String) -> Substring? {
    var found: Substring?
    for pair in query.split(separator: "&") {
        let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        if kv[0] == key { found = kv.count > 1 ? kv[1] : "" }
    }
    return found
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
        let router = makeRouter { reply(.notFound, "text/plain", "Not Found") }
        router.get("/") { _, _ in reply(.ok, "text/plain", "Hello, World!") }
        router.get("json") { request, _ -> Response in
            let n = queryValue(target(request).query, "n").flatMap { Int($0) } ?? 0
            return reply(.ok, "application/json", jsonBody(max(n, 0)))
        }
        addShutdown(router)
        try await serve(router, port: port)
    }
}
