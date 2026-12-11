// Task: biz-web - server-rendered customer records web app on Vapor 4 (SwiftNIO), third-party
// variant web-vapor.
//
// Approach: Vapor routes for GET /, GET /customers/:id/edit, POST /customers/:id (body collected up
// to 1 MiB) and GET /shutdown; everything else, including other methods on these paths, is a 404
// "Not Found" from a small middleware that replaces Vapor's JSON ErrorMiddleware and also refuses
// paths Vapor's router would normalise ("//", a trailing "/"). Query strings and form bodies are
// decoded by hand from Vapor's raw `url.query` and collected body: Vapor's URLEncodedFormDecoder
// keeps every value of a repeated key (the task wants the last one to win) and reads `[` in keys
// as nesting. The customers file is decoded with Foundation's JSONDecoder; pages are built with
// string interpolation and every text from the data goes through `escape`, as in the std row.
//
// Customers live in an array (ids are 1..N in file order) behind one NSLock; a save replaces the
// whole record. Names are counted in Unicode code points (`unicodeScalars.count`).
//
// Not claimed (lang.json task_status): Vapor reads the request target with URI(path:), which turns
// "GET //" into "GET /" before routing, so the contract's 404 for that path can't be produced.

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
func html(_ status: HTTPResponseStatus, _ page: String) -> Response { reply(status, "text/html; charset=utf-8", page) }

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

        let app = try await makeApp(port: port) { notFound() }
        app.get { req -> Response in
            let pages = (total + pageSize - 1) / pageSize
            guard let page = decimal(parsePairs(req.url.query ?? "")["page"] ?? "1"), (1...pages).contains(page) else { return notFound() }
            lock.lock()
            let slice = customers[(page - 1) * pageSize..<min(page * pageSize, total)]
            lock.unlock()
            return html(.ok, listPage(slice, page: page, pages: pages, total: total))
        }
        app.get("customers", ":id", "edit") { req -> Response in
            guard let k = find(req.parameters.get("id")) else { return notFound() }
            lock.lock()
            let c = customers[k]
            lock.unlock()
            return html(.ok, editPage(c.id, Form(c), saved: parsePairs(req.url.query ?? "")["saved"] == "1"))
        }
        app.on(.POST, "customers", ":id", body: .collect(maxSize: "1mb")) { req -> Response in
            guard let k = find(req.parameters.get("id")) else { return notFound() }
            let form = parsePairs(String(decoding: bodyBytes(req), as: UTF8.self))
            var v = Form()
            v.name = form["name"] ?? ""
            v.email = form["email"] ?? ""
            v.phone = form["phone"] ?? ""
            v.creditLimit = form["credit_limit"] ?? ""
            v.notes = form["notes"] ?? ""
            v.active = form["active"] != nil
            let errors = validate(v)
            if !errors.isEmpty { return html(.unprocessableEntity, editPage(k + 1, v, errors: errors)) }
            let record = Customer(id: k + 1, name: v.name, email: v.email, phone: v.phone, creditLimit: Int(v.creditLimit)!,
                                  active: v.active, notes: v.notes)
            lock.lock()
            customers[k] = record
            lock.unlock()
            return reply(.seeOther, nil, "", headers: [("Location", "/customers/\(k + 1)/edit?saved=1")])
        }
        addShutdown(app)
        try await serve(app)
    }
}
