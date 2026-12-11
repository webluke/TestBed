// Task: biz-web - server-rendered customer records web app: a paged HTML table, an edit form,
// urlencoded form posts with validation, 303 after a save, 422 with the error list.
//
// Approach: neither the Swift standard library nor Foundation has an HTTP server (URLSession is
// client-only, Network.framework is Apple-only), so the server uses the OS socket API through the
// same thin layer as the http task (Winsock / POSIX sockets) and hand-written HTTP/1.1: one
// Foundation Thread per connection reads the request line, the headers (only Content-Length is
// used) and the body, routes on the exact path and writes one response with Content-Length and
// `Connection: close`. The customers file is decoded with Foundation's JSONDecoder into Codable
// structs. Pages are built with string interpolation; every text from the data goes through
// `escape` (& < > " '). Form bodies and query strings are decoded as browsers encode them (pairs
// on '&', key and value on the first '=', '+' is a space, %XX a byte, then UTF-8; the last
// repeated key wins).
//
// Customers live in an array (ids are 1..N in file order) behind one NSLock; a save replaces the
// whole record, so a page always shows either the old or the new version. Names are counted in
// Unicode code points (`unicodeScalars.count`), not Swift Characters (grapheme clusters).

import Foundation
#if os(Windows)
import WinSDK
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

// MARK: - Thin platform layer over the socket API (as in the http task)

#if os(Windows)
typealias Socket = SOCKET
let invalidSocket: Socket = ~SOCKET(0)

func startNetworking() {
    var wsa = WSADATA()
    precondition(WSAStartup(0x0202, &wsa) == 0, "WSAStartup failed")   // Winsock 2.2
}

func closeSocket(_ s: Socket) {
    shutdown(s, Int32(SD_SEND))
    closesocket(s)
}

func receive(_ s: Socket, _ buffer: UnsafeMutableRawBufferPointer) -> Int {
    Int(recv(s, buffer.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(buffer.count), 0))
}

func sendSome(_ s: Socket, _ buffer: UnsafeRawBufferPointer) -> Int {
    Int(send(s, buffer.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(buffer.count), 0))
}

func loopbackAddress(port: UInt16) -> sockaddr_in {
    var addr = sockaddr_in()
    addr.sin_family = ADDRESS_FAMILY(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr.S_un.S_addr = UInt32(0x7F00_0001).bigEndian       // 127.0.0.1
    return addr
}
#else
typealias Socket = Int32
let invalidSocket: Socket = -1

func startNetworking() {
    signal(SIGPIPE, SIG_IGN)     // a client hanging up early must not kill the server
}

func closeSocket(_ s: Socket) {
    shutdown(s, Int32(SHUT_WR))
    close(s)
}

func receive(_ s: Socket, _ buffer: UnsafeMutableRawBufferPointer) -> Int {
    recv(s, buffer.baseAddress, buffer.count, 0)
}

func sendSome(_ s: Socket, _ buffer: UnsafeRawBufferPointer) -> Int {
    send(s, buffer.baseAddress, buffer.count, 0)
}

func loopbackAddress(port: UInt16) -> sockaddr_in {
    var addr = sockaddr_in()
    #if canImport(Darwin)
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    #endif
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian            // 127.0.0.1
    return addr
}
#endif

#if canImport(Glibc) || canImport(Musl)
let streamType = Int32(SOCK_STREAM.rawValue)     // an enum on glibc/musl
#else
let streamType = Int32(SOCK_STREAM)
#endif

/// Creates a listening TCP socket bound to 127.0.0.1:port.
func listenOn(port: UInt16) -> Socket {
    let s = socket(AF_INET, streamType, 0)
    precondition(s != invalidSocket, "socket() failed")
    #if !os(Windows)
    var one: Int32 = 1           // allow quick restarts on the same port (POSIX semantics only)
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
    #endif
    var addr = loopbackAddress(port: port)
    let bound = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(s, $0, .init(MemoryLayout<sockaddr_in>.size))
        }
    }
    precondition(bound == 0, "bind() to port \(port) failed")
    precondition(listen(s, 128) == 0, "listen() failed")
    return s
}

/// Writes every byte, looping over partial sends; false if the peer has gone away.
@discardableResult
func sendAll(_ s: Socket, _ bytes: [UInt8]) -> Bool {
    bytes.withUnsafeBytes { buffer in
        var offset = 0
        while offset < buffer.count {
            let n = sendSome(s, UnsafeRawBufferPointer(rebasing: buffer[offset...]))
            if n <= 0 { return false }
            offset += n
        }
        return true
    }
}

// MARK: - HTTP/1.1 requests and responses (hand-written: Foundation has no HTTP server)

struct Request {
    var method = "", path = "", query = ""
    var body: [UInt8] = []
}

/// Reads the request line, the headers (only Content-Length is used) and the body.
func readRequest(_ s: Socket) -> Request? {
    var data: [UInt8] = []
    var chunk = [UInt8](repeating: 0, count: 8192)
    var headEnd: Int? = nil
    let crlfcrlf: [UInt8] = [13, 10, 13, 10]
    while headEnd == nil {
        let n = chunk.withUnsafeMutableBytes { receive(s, $0) }
        if n <= 0 { return nil }
        let from = max(0, data.count - 3)
        data.append(contentsOf: chunk[0..<n])
        headEnd = data[from...].firstRange(of: crlfcrlf)?.lowerBound
    }
    let head = String(decoding: data[..<headEnd!], as: UTF8.self)
    var lines = head.split(separator: "\r\n", omittingEmptySubsequences: false)
    let requestLine = lines.removeFirst().split(separator: " ")
    guard requestLine.count >= 2 else { return nil }
    var req = Request()
    req.method = String(requestLine[0])
    let target = requestLine[1]
    if let q = target.firstIndex(of: "?") {
        req.path = String(target[..<q])
        req.query = String(target[target.index(after: q)...])
    } else {
        req.path = String(target)
    }
    var length = 0
    for line in lines {
        guard let colon = line.firstIndex(of: ":") else { continue }
        if line[..<colon].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" {
            length = Int(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)) ?? 0
        }
    }
    req.body = Array(data[(headEnd! + 4)...])
    while req.body.count < length {
        let n = chunk.withUnsafeMutableBytes { receive(s, $0) }
        if n <= 0 { return nil }
        req.body.append(contentsOf: chunk[0..<n])
    }
    return req
}

/// Writes one response with Content-Length and `Connection: close`.
func respond(_ s: Socket, _ status: String, type: String?, body: [UInt8], headers: String = "") {
    var head = "HTTP/1.1 \(status)\r\n"
    if let type { head += "Content-Type: \(type)\r\n" }
    head += headers + "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
    sendAll(s, Array(head.utf8) + body)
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
var customers: [Customer] = []       // only touched under `lock` once the server runs
var total = 0                         // the number of customers (fixed after loading)

func notFound(_ s: Socket) { respond(s, "404 Not Found", type: "text/plain", body: Array("Not Found".utf8)) }
func html(_ s: Socket, _ status: String, _ page: String) { respond(s, status, type: "text/html; charset=utf-8", body: Array(page.utf8)) }

/// The index of an existing customer named by a path segment.
func find<S: StringProtocol>(_ seg: S) -> Int? {
    guard let id = decimal(seg), id >= 1, id <= total else { return nil }
    return id - 1
}

func handle(_ s: Socket) {
    defer { closeSocket(s) }
    guard let req = readRequest(s) else { return }
    let segs = req.path.split(separator: "/", omittingEmptySubsequences: false)
    switch (req.method, segs.count) {
    case ("GET", 2) where req.path == "/shutdown":
        respond(s, "200 OK", type: "text/plain", body: Array("bye".utf8))
        closeSocket(s)
        exit(0)
    case ("GET", 2) where req.path == "/":
        let pages = (total + pageSize - 1) / pageSize
        guard let page = decimal(parsePairs(req.query)["page"] ?? "1"), (1...pages).contains(page) else { return notFound(s) }
        lock.lock()
        let slice = customers[(page - 1) * pageSize..<min(page * pageSize, total)]
        lock.unlock()
        html(s, "200 OK", listPage(slice, page: page, pages: pages, total: total))
    case ("GET", 4) where segs[1] == "customers" && segs[3] == "edit":
        guard let k = find(segs[2]) else { return notFound(s) }
        lock.lock()
        let c = customers[k]
        lock.unlock()
        html(s, "200 OK", editPage(c.id, Form(c), saved: parsePairs(req.query)["saved"] == "1"))
    case ("POST", 3) where segs[1] == "customers":
        guard let k = find(segs[2]) else { return notFound(s) }
        let form = parsePairs(String(decoding: req.body, as: UTF8.self))
        var v = Form()
        v.name = form["name"] ?? ""
        v.email = form["email"] ?? ""
        v.phone = form["phone"] ?? ""
        v.creditLimit = form["credit_limit"] ?? ""
        v.notes = form["notes"] ?? ""
        v.active = form["active"] != nil
        let errors = validate(v)
        if !errors.isEmpty { return html(s, "422 Unprocessable Entity", editPage(k + 1, v, errors: errors)) }
        let record = Customer(id: k + 1, name: v.name, email: v.email, phone: v.phone, creditLimit: Int(v.creditLimit)!,
                              active: v.active, notes: v.notes)
        lock.lock()
        customers[k] = record
        lock.unlock()
        respond(s, "303 See Other", type: nil, body: [], headers: "Location: /customers/\(k + 1)/edit?saved=1\r\n")
    default:
        notFound(s)       // unknown path or method (its body was read)
    }
}

// MARK: - Start-up

let args = CommandLine.arguments
guard args.count >= 3, let port = UInt16(args[1]), let data = FileManager.default.contents(atPath: args[2]),
      let file = try? JSONDecoder().decode(CustomerFile.self, from: data) else {
    FileHandle.standardError.write("usage: biz-web port customers-path\n".data(using: .utf8)!)
    exit(1)
}
customers = file.customers
total = customers.count
precondition(customers.indices.allSatisfy { customers[$0].id == $0 + 1 }, "ids are not 1..N in file order")

startNetworking()
let server = listenOn(port: port)
while true {
    let client = accept(server, nil, nil)
    if client == invalidSocket { continue }
    Thread.detachNewThread { handle(client) }
}
