// Task: orders-api - JSON REST service with a status workflow and an append-only journal, on
// Vapor 4 (SwiftNIO), third-party variant web-vapor.
//
// Approach: Vapor routes for POST /orders, GET and PATCH /orders/:id, GET /customers/:id/orders and
// GET /shutdown (bodies collected up to 1 MiB); everything else, including other methods on these
// paths, is a 404 {"error":"not_found"} from a small middleware that replaces Vapor's
// ErrorMiddleware and also refuses paths Vapor's router would normalise ("//", a trailing "/").
// The JSON stays the std row's hand-written parser: the contract needs "integer" to mean "no
// fraction and no exponent" on the number's text (2.0 and 2e0 are rejected), which Codable and
// JSONSerialization can't tell apart. Responses and journal lines are formatted by hand in the
// contract's field order; the query string is read by hand from Vapor's raw `url.query` (the last
// repeated key wins).
//
// One NSLock guards the orders, the id counter and the journal: a change takes the lock, applies
// the change and appends its journal line with FileHandle.write (unbuffered: it has reached the
// OS when the call returns; no fsync) before the lock is released and the response is sent.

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

// MARK: - JSON (hand-written, so that "integer" can be checked on the number's text)

/// A parsed JSON value; numbers keep their text, objects their member order.
indirect enum JSON {
    case null, bool(Bool), number(String), string(String), array([JSON]), object([(String, JSON)])

    static func parse(_ bytes: [UInt8]) -> JSON? {
        var p = JSONParser(s: bytes)
        p.ws()
        guard let v = p.value() else { return nil }
        p.ws()
        return p.i == bytes.count ? v : nil
    }

    /// The member `key` of an object (the last one if repeated).
    subscript(key: String) -> JSON? {
        guard case .object(let members) = self else { return nil }
        return members.last { $0.0 == key }?.1
    }

    /// An integer: a number without fraction or exponent (saturated to the Int range).
    var int: Int? {
        guard case .number(let t) = self, !t.contains(where: { $0 == "." || $0 == "e" || $0 == "E" }) else { return nil }
        return Int(t) ?? (t.hasPrefix("-") ? Int.min : Int.max)
    }

    var string: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    var isObject: Bool {
        if case .object = self { return true }
        return false
    }
}

struct JSONParser {
    let s: [UInt8]
    var i = 0

    mutating func ws() {
        while i < s.count && (s[i] == 32 || s[i] == 9 || s[i] == 10 || s[i] == 13) { i += 1 }
    }

    mutating func eat(_ c: UInt8) -> Bool {
        if i < s.count && s[i] == c { i += 1; return true }
        return false
    }

    mutating func value() -> JSON? {
        guard i < s.count else { return nil }
        switch s[i] {
        case UInt8(ascii: "{"):
            i += 1
            var members: [(String, JSON)] = []
            ws()
            if eat(UInt8(ascii: "}")) { return .object(members) }
            while true {
                ws()
                guard let key = string() else { return nil }
                ws()
                guard eat(UInt8(ascii: ":")) else { return nil }
                ws()
                guard let v = value() else { return nil }
                members.append((key, v))
                ws()
                if eat(UInt8(ascii: "}")) { return .object(members) }
                guard eat(UInt8(ascii: ",")) else { return nil }
            }
        case UInt8(ascii: "["):
            i += 1
            var items: [JSON] = []
            ws()
            if eat(UInt8(ascii: "]")) { return .array(items) }
            while true {
                ws()
                guard let v = value() else { return nil }
                items.append(v)
                ws()
                if eat(UInt8(ascii: "]")) { return .array(items) }
                guard eat(UInt8(ascii: ",")) else { return nil }
            }
        case UInt8(ascii: "\""):
            return string().map { .string($0) }
        case UInt8(ascii: "t"): return word("true", .bool(true))
        case UInt8(ascii: "f"): return word("false", .bool(false))
        case UInt8(ascii: "n"): return word("null", .null)
        default: return number()
        }
    }

    mutating func word(_ w: String, _ v: JSON) -> JSON? {
        let bytes = Array(w.utf8)
        guard s.count - i >= bytes.count, Array(s[i..<i + bytes.count]) == bytes else { return nil }
        i += bytes.count
        return v
    }

    mutating func digits() -> Int {
        let start = i
        while i < s.count && s[i] >= 48 && s[i] <= 57 { i += 1 }
        return i - start
    }

    /// -?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?
    mutating func number() -> JSON? {
        let start = i
        _ = eat(UInt8(ascii: "-"))
        let intStart = i
        let n = digits()
        if n == 0 || (n > 1 && s[intStart] == 48) { return nil }
        if eat(UInt8(ascii: ".")) && digits() == 0 { return nil }
        if eat(UInt8(ascii: "e")) || eat(UInt8(ascii: "E")) {
            if !eat(UInt8(ascii: "+")) { _ = eat(UInt8(ascii: "-")) }
            if digits() == 0 { return nil }
        }
        return .number(String(decoding: s[start..<i], as: UTF8.self))
    }

    mutating func hex4() -> UInt32? {
        // Four hex digits; UInt32(_:radix:) alone would also take a sign ("+abc").
        guard s.count - i >= 4, s[i..<i + 4].allSatisfy({ hexValue($0) != nil }),
              let v = UInt32(String(decoding: s[i..<i + 4], as: UTF8.self), radix: 16) else { return nil }
        i += 4
        return v
    }

    mutating func string() -> String? {
        guard eat(UInt8(ascii: "\"")) else { return nil }
        var out: [UInt8] = []
        while i < s.count {
            let c = s[i]
            i += 1
            switch c {
            case UInt8(ascii: "\""):
                return String(bytes: out, encoding: .utf8)   // validates UTF-8 (String(validating:) is ambiguous next to NIO)
            case UInt8(ascii: "\\"):
                guard i < s.count else { return nil }
                let e = s[i]
                i += 1
                switch e {
                case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): out.append(e)
                case UInt8(ascii: "b"): out.append(8)
                case UInt8(ascii: "f"): out.append(12)
                case UInt8(ascii: "n"): out.append(10)
                case UInt8(ascii: "r"): out.append(13)
                case UInt8(ascii: "t"): out.append(9)
                case UInt8(ascii: "u"):
                    guard var cp = hex4() else { return nil }
                    if (0xD800..<0xDC00).contains(cp), s.count - i >= 2, s[i] == UInt8(ascii: "\\"), s[i + 1] == UInt8(ascii: "u") {
                        i += 2
                        guard let lo = hex4(), (0xDC00..<0xE000).contains(lo) else { return nil }
                        cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00)
                    }
                    guard let scalar = Unicode.Scalar(cp) else { return nil }   // a lone surrogate
                    out.append(contentsOf: Array(String(Character(scalar)).utf8))
                default: return nil
                }
            default:
                if c < 0x20 { return nil }               // a raw control character
                out.append(c)
            }
        }
        return nil
    }
}

/// `s` as a JSON string literal (escaping only what JSON requires).
func jsonString(_ s: String) -> String {
    var out = "\""
    for u in s.unicodeScalars {
        switch u {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        default:
            if u.value < 0x20 {
                let hex = String(u.value, radix: 16)
                out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            } else {
                out.unicodeScalars.append(u)
            }
        }
    }
    return out + "\""
}

// MARK: - Orders

enum Status: String {
    case new, paid, shipped, cancelled

    func canBecome(_ to: Status) -> Bool {
        switch (self, to) {
        case (.new, .paid), (.paid, .shipped), (.new, .cancelled): return true
        default: return false
        }
    }
}

struct Order {
    let id: Int
    let customerId: Int
    var status: Status
    let lines: [(sku: String, qty: Int)]

    var json: String {
        let items = lines.map { "{\"sku\":\(jsonString($0.sku)),\"qty\":\($0.qty)}" }.joined(separator: ",")
        let total = lines.reduce(0) { $0 + $1.qty }
        return "{\"id\":\(id),\"customer_id\":\(customerId),\"status\":\"\(status.rawValue)\",\"lines\":[\(items)],\"total_qty\":\(total)}"
    }

    /// Reads an order back from its JSON (journal replay).
    init?(_ v: JSON) {
        guard let id = v["id"]?.int, let customerId = v["customer_id"]?.int,
              let status = v["status"]?.string.flatMap(Status.init(rawValue:)),
              case .array(let items)? = v["lines"] else { return nil }
        var lines: [(String, Int)] = []
        for item in items {
            guard let sku = item["sku"]?.string, let qty = item["qty"]?.int else { return nil }
            lines.append((sku, qty))
        }
        self.init(id: id, customerId: customerId, status: status, lines: lines)
    }

    init(id: Int, customerId: Int, status: Status, lines: [(sku: String, qty: Int)]) {
        self.id = id
        self.customerId = customerId
        self.status = status
        self.lines = lines
    }
}

/// Everything the lock guards: orders by id (index id - 1), per-customer ids and the journal.
final class Store {
    let lock = NSLock()
    var orders: [Order] = []
    var byCustomer: [Int: [Int]] = [:]       // customer id -> order indices, ascending
    var journal: FileHandle?

    func add(_ order: Order) {
        byCustomer[order.customerId, default: []].append(orders.count)
        orders.append(order)
    }

    func index(_ id: Int?) -> Int? {
        guard let id, id >= 1, id <= orders.count else { return nil }
        return id - 1
    }

    func append(_ line: String) {
        journal!.write((line + "\n").data(using: .utf8)!)
    }
}

let store = Store()
nonisolated(unsafe) var customerIds = Set<Int>()

func isSku(_ s: String) -> Bool {
    let b = Array(s.utf8)
    return b.count == 8 && b[0..<3].allSatisfy { $0 >= 65 && $0 <= 90 } && b[3] == 45 && b[4...].allSatisfy { $0 >= 48 && $0 <= 57 }
}

/// A decimal integer path segment (ASCII digits only), saturated.
func decimal<S: StringProtocol>(_ s: S) -> Int? {
    guard !s.isEmpty, s.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
    return s.utf8.reduce(0) { $0 > Int.max / 10 ? Int.max : $0 * 10 + Int($1 - 48) }
}

/// The value of one ASCII hex digit.
func hexValue(_ c: UInt8) -> UInt8? {
    switch c {
    case 48...57: return c - 48
    case 65...70: return c - 55
    case 97...102: return c - 87
    default: return nil
    }
}

/// Percent-decoding of a query component ('+' is a space).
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

/// The value of `key` in a query string (the last one if repeated).
func queryValue(_ query: String, _ key: String) -> String? {
    var found: String? = nil
    for pair in query.split(separator: "&") {
        let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        if urlDecode(kv[0]) == key { found = kv.count > 1 ? urlDecode(kv[1]) : "" }
    }
    return found
}

typealias Reply = (status: String, body: String, location: String?)

func error(_ status: String, _ code: String) -> Reply { (status, "{\"error\":\"\(code)\"}", nil) }

/// POST /orders: validation in the contract's order, then the change under the lock.
func create(_ body: [UInt8]) -> Reply {
    guard let req = JSON.parse(body), req.isObject, let customerId = req["customer_id"]?.int,
          case .array(let items)? = req["lines"] else { return error("400 Bad Request", "bad_request") }
    var lines: [(sku: String, qty: Int)] = []
    for item in items {
        guard item.isObject, let sku = item["sku"]?.string, let qty = item["qty"]?.int else {
            return error("400 Bad Request", "bad_request")
        }
        lines.append((sku, qty))
    }
    guard customerIds.contains(customerId) else { return error("422 Unprocessable Entity", "unknown_customer") }
    guard (1...50).contains(lines.count) else { return error("422 Unprocessable Entity", "invalid_lines") }
    for line in lines {
        if !isSku(line.sku) { return error("422 Unprocessable Entity", "invalid_sku") }
        if !(1...999).contains(line.qty) { return error("422 Unprocessable Entity", "invalid_qty") }
    }
    store.lock.lock()
    defer { store.lock.unlock() }
    let order = Order(id: store.orders.count + 1, customerId: customerId, status: .new, lines: lines)
    let text = order.json
    store.append("{\"op\":\"create\",\"order\":\(text)}")
    store.add(order)
    return ("201 Created", text, "/orders/\(order.id)")
}

/// PATCH /orders/<id>
func patch(_ id: Int?, _ body: [UInt8]) -> Reply {
    store.lock.lock()
    defer { store.lock.unlock() }
    guard let k = store.index(id) else { return error("404 Not Found", "not_found") }
    guard let to = JSON.parse(body)?["status"]?.string.flatMap(Status.init(rawValue:)) else {
        return error("400 Bad Request", "bad_request")
    }
    guard store.orders[k].status.canBecome(to) else { return error("409 Conflict", "invalid_transition") }
    store.orders[k].status = to
    store.append("{\"op\":\"status\",\"id\":\(k + 1),\"status\":\"\(to.rawValue)\"}")
    return ("200 OK", store.orders[k].json, nil)
}

/// GET /customers/<id>/orders?limit=N
func list(_ id: Int?, _ query: String) -> Reply {
    guard let cid = id, customerIds.contains(cid) else { return error("404 Not Found", "not_found") }
    guard let limit = decimal(queryValue(query, "limit") ?? "10"), (1...100).contains(limit) else {
        return error("400 Bad Request", "bad_request")
    }
    store.lock.lock()
    defer { store.lock.unlock() }
    let ids = (store.byCustomer[cid] ?? []).reversed().prefix(limit)
    return ("200 OK", "{\"customer_id\":\(cid),\"orders\":[\(ids.map { store.orders[$0].json }.joined(separator: ","))]}", nil)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write("orders-api: \(message)\n".data(using: .utf8)!)
    exit(1)
}

/// A JSON reply in the contract's shape.
func send(_ r: Reply) -> Response {
    let status = HTTPResponseStatus(statusCode: Int(r.status.prefix(3))!)
    return reply(status, "application/json", r.body, headers: r.location.map { [("Location", $0)] } ?? [])
}

// MARK: - Start-up

@main
enum Main {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count >= 4, let port = Int(args[1]) else { fail("usage: orders-api port customers-path journal-path") }
        guard let customersData = FileManager.default.contents(atPath: args[2]),
              case .array(let customerList)? = JSON.parse([UInt8](customersData))?["customers"] else { fail("cannot read \(args[2])") }
        customerIds = Set(customerList.compactMap { $0["id"]?.int })

        // Replay the journal: every complete line, in order (a last line without "\n" is ignored).
        let journalPath = args[3]
        if let data = FileManager.default.contents(atPath: journalPath) {
            var lines = [UInt8](data).split(separator: 10, omittingEmptySubsequences: false)
            lines.removeLast()
            for line in lines {
                guard let entry = JSON.parse(Array(line)) else { fail("bad journal line") }
                switch entry["op"]?.string {
                case "create"?:
                    guard let order = entry["order"].flatMap(Order.init), order.id == store.orders.count + 1 else { fail("bad journal line") }
                    store.add(order)
                case "status"?:
                    guard let k = store.index(entry["id"]?.int), let to = entry["status"]?.string.flatMap(Status.init(rawValue:)) else {
                        fail("bad journal line")
                    }
                    store.orders[k].status = to
                default:
                    fail("bad journal line")
                }
            }
        } else {
            FileManager.default.createFile(atPath: journalPath, contents: nil)
        }
        guard let journal = FileHandle(forWritingAtPath: journalPath) else { fail("cannot open \(journalPath)") }
        journal.seekToEndOfFile()
        store.journal = journal

        let app = try await makeApp(port: port) { send(error("404 Not Found", "not_found")) }
        app.on(.POST, "orders", body: .collect(maxSize: "1mb")) { req in send(create(bodyBytes(req))) }
        app.get("orders", ":id") { req -> Response in
            store.lock.lock()
            defer { store.lock.unlock() }
            return send(store.index(req.parameters.get("id").flatMap(decimal)).map { ("200 OK", store.orders[$0].json, nil) }
                        ?? error("404 Not Found", "not_found"))
        }
        app.on(.PATCH, "orders", ":id", body: .collect(maxSize: "1mb")) { req in
            send(patch(req.parameters.get("id").flatMap(decimal), bodyBytes(req)))
        }
        app.get("customers", ":id", "orders") { req in send(list(req.parameters.get("id").flatMap(decimal), req.url.query ?? "")) }
        addShutdown(app)
        try await serve(app)
    }
}
