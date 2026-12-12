// Task: biz-web - server-rendered customer records web app on Hummingbird 2 (SwiftNIO),
// third-party variant web-hummingbird.
//
// Approach: Hummingbird routes for GET /, GET /customers/:id/edit, POST /customers/:id (body
// collected up to 1 MiB) and GET /shutdown, run in a ServiceLifecycle ServiceGroup; everything
// else, including other methods on these paths and HEAD, is a 404 "Not Found" from a small
// middleware that also refuses paths Hummingbird's router would normalise ("//", a trailing "/"),
// read from the raw request target. Query strings and form bodies are decoded by hand from the raw
// target and the collected body, as in web-vapor (the last repeated key wins). The customers file
// is decoded with Foundation's JSONDecoder; pages are built with string interpolation and every
// text from the data goes through `escape`, as in the std row.
//
// Customers live in an array (ids are 1..N in file order) behind one NSLock; a save replaces the
// whole record. Names are counted in Unicode code points (`unicodeScalars.count`).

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

// MARK: - Customers and validation

struct Customer: Codable {
    var id: Int
    var name: String
    var email: String
    var phone: String
    var creditLimit: Int
    var active: Bool
    var notes: String

    enum CodingKeys: String, CodingKey {
        case id, name, email, phone, creditLimit = "credit_limit", active, notes
    }
}

struct CustomerFile: Codable { var customers: [Customer] }

/// The six editable values as a form holds them (credit limit as text).
struct Form {
    var name = "", email = "", phone = "", creditLimit = "", notes = ""
    var active = false

    init() {}

    init(_ c: Customer) {
        (name, email, phone, creditLimit, active, notes) = (c.name, c.email, c.phone, String(c.creditLimit), c.active, c.notes)
    }
}

/// The rules shared with biz-desktop; returns the failing fields in order.
func validate(_ f: Form) -> [String] {
    var errors: [String] = []
    if !(1...100).contains(f.name.unicodeScalars.count) { errors.append("name") }
    let parts = f.email.unicodeScalars.split(separator: "@", omittingEmptySubsequences: false)
    let domain = parts.count == 2 ? Array(parts[1]) : []
    if parts.count != 2 || parts[0].isEmpty || domain.count < 3 || !domain[1..<domain.count - 1].contains(".") {
        errors.append("email")
    }
    let c = f.creditLimit.utf8
    if !((1...7).contains(c.count) && c.allSatisfy({ $0 >= 48 && $0 <= 57 }) && Int(f.creditLimit)! <= 1_000_000) {
        errors.append("credit_limit")
    }
    return errors
}

let messages = [
    "name": "Name must be 1 to 100 characters.",
    "email": "Email must look like name@example.com.",
    "credit_limit": "Credit limit must be a whole number from 0 to 1000000.",
]

// MARK: - HTML

/// HTML-escapes text for element content and attribute values.
func escape(_ s: String) -> String {
    var out = ""
    out.reserveCapacity(s.utf8.count + 16)
    for u in s.unicodeScalars {
        switch u {
        case "&": out += "&amp;"
        case "<": out += "&lt;"
        case ">": out += "&gt;"
        case "\"": out += "&quot;"
        case "'": out += "&#x27;"
        default: out.unicodeScalars.append(u)
        }
    }
    return out
}

let pageSize = 50

func listPage(_ customers: ArraySlice<Customer>, page: Int, pages: Int, total: Int) -> String {
    var s = "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Customers</title></head><body>\n<h1>Customers</h1>\n"
        + "<table data-page=\"\(page)\" data-pages=\"\(pages)\" data-total=\"\(total)\">\n"
        + "<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n"
    for c in customers {
        s += "<tr data-id=\"\(c.id)\"><td data-field=\"name\">\(escape(c.name))</td><td data-field=\"email\">\(escape(c.email))</td>"
            + "<td data-field=\"credit_limit\">\(c.creditLimit)</td><td data-field=\"active\">\(c.active ? "yes" : "no")</td>"
            + "<td><a href=\"/customers/\(c.id)/edit\">Edit</a></td></tr>\n"
    }
    s += "</table>\n<p>"
    if page > 1 { s += "<a href=\"/?page=\(page - 1)\">Previous</a> " }
    if page < pages { s += "<a href=\"/?page=\(page + 1)\">Next</a>" }
    return s + "</p>\n</body></html>\n"
}

func editPage(_ id: Int, _ v: Form, saved: Bool = false, errors: [String] = []) -> String {
    var s = "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Edit customer \(id)</title></head><body>\n<h1>Customer \(id)</h1>\n"
    if saved { s += "<p data-saved=\"1\">Saved</p>\n" }
    if !errors.isEmpty {
        s += "<ul data-errors=\"\(errors.count)\">\n"
        for f in errors { s += "<li data-error=\"\(f)\">\(messages[f]!)</li>\n" }
        s += "</ul>\n"
    }
    s += "<form method=\"post\" action=\"/customers/\(id)\">\n"
        + "<label>Name <input type=\"text\" name=\"name\" value=\"\(escape(v.name))\"></label><br>\n"
        + "<label>Email <input type=\"text\" name=\"email\" value=\"\(escape(v.email))\"></label><br>\n"
        + "<label>Phone <input type=\"text\" name=\"phone\" value=\"\(escape(v.phone))\"></label><br>\n"
        + "<label>Credit limit <input type=\"text\" name=\"credit_limit\" value=\"\(escape(v.creditLimit))\"></label><br>\n"
        + "<label><input type=\"checkbox\" name=\"active\" value=\"1\"\(v.active ? " checked" : "")> Active</label><br>\n"
        + "<label>Notes <textarea name=\"notes\">\(escape(v.notes))</textarea></label><br>\n"
        + "<button type=\"submit\">Save</button>\n</form>\n<p><a href=\"/\">Back to the list</a></p>\n</body></html>\n"
    return s
}

// MARK: - Forms and routing

/// The value of one ASCII hex digit.
func hexValue(_ c: UInt8) -> UInt8? {
    switch c {
    case 48...57: return c - 48
    case 65...70: return c - 55
    case 97...102: return c - 87
    default: return nil
    }
}

/// Percent-decoding as browsers encode forms: '+' is a space, %XX a byte, then UTF-8.
func urlDecode<S: StringProtocol>(_ s: S) -> String {
    let b = Array(s.utf8)
    var out: [UInt8] = []
    var i = 0
    while i < b.count {
        if b[i] == UInt8(ascii: "+") {
            out.append(32)
        } else if b[i] == UInt8(ascii: "%"), i + 2 < b.count, let hi = hexValue(b[i + 1]), let lo = hexValue(b[i + 2]) {
            out.append(hi << 4 | lo)
            i += 2
        } else {
            out.append(b[i])
        }
        i += 1
    }
    return String(decoding: out, as: UTF8.self)
}

/// Decodes `k=v&k=v...` into a dictionary; a repeated key keeps its last value.
func parsePairs(_ text: String) -> [String: String] {
    var out: [String: String] = [:]
    for pair in text.split(separator: "&") {
        let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        out[urlDecode(kv[0])] = kv.count > 1 ? urlDecode(kv[1]) : ""
    }
    return out
}

/// A decimal integer (ASCII digits only), saturated; nil for anything else.
func decimal<S: StringProtocol>(_ s: S) -> Int? {
    guard !s.isEmpty, s.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
    return s.utf8.reduce(0) { $0 > Int.max / 10 ? Int.max : $0 * 10 + Int($1 - 48) }
}

let lock = NSLock()
nonisolated(unsafe) var customers: [Customer] = []   // only touched under `lock` once the server runs
nonisolated(unsafe) var total = 0                    // the number of customers (fixed after loading)

func notFound() -> Response { reply(.notFound, "text/plain", "Not Found") }
func html(_ status: HTTPResponse.Status, _ page: String) -> Response { reply(status, "text/html; charset=utf-8", page) }

/// The index of an existing customer named by a path parameter.
func find(_ seg: String?) -> Int? {
    guard let seg, let id = decimal(seg), id >= 1, id <= total else { return nil }
    return id - 1
}

@main
enum Main {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count >= 3, let port = Int(args[1]), let data = FileManager.default.contents(atPath: args[2]),
              let file = try? JSONDecoder().decode(CustomerFile.self, from: data) else {
            FileHandle.standardError.write("usage: biz-web port customers-path\n".data(using: .utf8)!)
            exit(1)
        }
        customers = file.customers
        total = customers.count
        precondition(customers.indices.allSatisfy { customers[$0].id == $0 + 1 }, "ids are not 1..N in file order")

        let router = makeRouter { notFound() }
        router.get("/") { request, _ -> Response in
            let pages = (total + pageSize - 1) / pageSize
            guard let page = decimal(parsePairs(target(request).query)["page"] ?? "1"), (1...pages).contains(page) else { return notFound() }
            let slice = lock.withLock { customers[(page - 1) * pageSize..<min(page * pageSize, total)] }
            return html(.ok, listPage(slice, page: page, pages: pages, total: total))
        }
        router.get("customers/:id/edit") { request, context -> Response in
            guard let k = find(context.parameters.get("id")) else { return notFound() }
            let c = lock.withLock { customers[k] }
            return html(.ok, editPage(c.id, Form(c), saved: parsePairs(target(request).query)["saved"] == "1"))
        }
        router.post("customers/:id") { request, context -> Response in
            guard let k = find(context.parameters.get("id")) else { return notFound() }
            let form = parsePairs(String(decoding: try await bodyBytes(request), as: UTF8.self))
            var v = Form()
            v.name = form["name"] ?? ""
            v.email = form["email"] ?? ""
            v.phone = form["phone"] ?? ""
            v.creditLimit = form["credit_limit"] ?? ""
            v.notes = form["notes"] ?? ""
            v.active = form["active"] != nil
            let errors = validate(v)
            if !errors.isEmpty { return html(.unprocessableContent, editPage(k + 1, v, errors: errors)) }
            let record = Customer(id: k + 1, name: v.name, email: v.email, phone: v.phone, creditLimit: Int(v.creditLimit)!,
                                  active: v.active, notes: v.notes)
            lock.withLock { customers[k] = record }
            return reply(.seeOther, nil, "", location: "/customers/\(k + 1)/edit?saved=1")
        }
        addShutdown(router)
        try await serve(router, port: port)
    }
}
