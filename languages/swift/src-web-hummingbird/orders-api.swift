// Task: orders-api - JSON REST service with a status workflow and an append-only journal, on
// Hummingbird 2 (SwiftNIO), third-party variant web-hummingbird.
//
// Approach: Hummingbird routes for POST /orders, GET and PATCH /orders/:id,
// GET /customers/:id/orders and GET /shutdown (bodies collected up to 1 MiB), run in a
// ServiceLifecycle ServiceGroup; everything else, including other methods on these paths and
// HEAD, is a 404 {"error":"not_found"} from a small middleware that also refuses paths
// Hummingbird's router would normalise ("//", a trailing "/"), read from the raw request target.
// The JSON stays the std row's hand-written parser: the contract needs "integer" to mean "no
// fraction and no exponent" on the number's text (2.0 and 2e0 are rejected), which Codable and
// JSONSerialization can't tell apart. Responses and journal lines are formatted by hand in the
// contract's field order; the query string is read by hand from the raw target (the last
// repeated key wins).
//
// One NSLock guards the orders, the id counter and the journal: a change takes the lock, applies
// the change and appends its journal line with FileHandle.write (unbuffered: it has reached the
// OS when the call returns; no fsync) before the lock is released and the response is sent.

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
    reply(HTTPResponse.Status(code: Int(r.status.prefix(3))!), "application/json", r.body, location: r.location)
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

        let router = makeRouter { send(error("404 Not Found", "not_found")) }
        router.post("orders") { request, _ in send(create(try await bodyBytes(request))) }
        router.get("orders/:id") { _, context -> Response in
            store.lock.withLock {
                send(store.index(context.parameters.get("id").flatMap(decimal)).map { ("200 OK", store.orders[$0].json, nil) }
                     ?? error("404 Not Found", "not_found"))
            }
        }
        router.patch("orders/:id") { request, context in
            send(patch(context.parameters.get("id").flatMap(decimal), try await bodyBytes(request)))
        }
        router.get("customers/:id/orders") { request, context in
            send(list(context.parameters.get("id").flatMap(decimal), target(request).query))
        }
        addShutdown(router)
        try await serve(router, port: port)
    }
}
