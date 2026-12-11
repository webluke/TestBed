// Task: http - minimal HTTP/1.1 server on 127.0.0.1:<port> until GET /shutdown.
//
// Approach: neither the Swift standard library nor Foundation has an HTTP *server* (URLSession is
// client-only and Apple's Network framework is macOS/iOS-only), so this uses the operating
// system's BSD-style socket API directly: Winsock via `import WinSDK` on Windows, POSIX sockets
// via Glibc/Musl on Linux and Darwin on macOS. The few platform differences (socket handle type,
// close function, sockaddr layout, recv/send signatures) are wrapped in small helpers below.
//
// One thread serves connections one at a time: read until the end of the request head
// ("\r\n\r\n"), route on the path, send a response with Content-Length and `Connection: close`,
// then close the connection. That matches what the harness sends (Connection: close).

#if os(Windows)
import WinSDK
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

// MARK: - Thin platform layer over the socket API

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

/// Writes every byte, looping over partial sends.
func sendAll(_ s: Socket, _ bytes: [UInt8]) {
    bytes.withUnsafeBytes { buffer in
        var offset = 0
        while offset < buffer.count {
            let n = sendSome(s, UnsafeRawBufferPointer(rebasing: buffer[offset...]))
            if n <= 0 { return }
            offset += n
        }
    }
}

// MARK: - HTTP

/// Reads until the end of the request head and returns the request target ("/json?n=10"),
/// or nil if the client closed the connection without sending a request.
func readRequestTarget(_ s: Socket) -> String? {
    var request: [UInt8] = []
    var chunk = [UInt8](repeating: 0, count: 4096)
    let headEnd: [UInt8] = Array("\r\n\r\n".utf8)
    while request.count < 65536 {
        let n = chunk.withUnsafeMutableBytes { receive(s, $0) }
        if n <= 0 { break }
        request.append(contentsOf: chunk[0..<n])
        let searchFrom = max(0, request.count - n - 3)
        if request[searchFrom...].firstRange(of: headEnd) != nil { break }
    }
    // Request line: METHOD SP target SP version
    guard let lineEnd = request.firstIndex(of: 13) ?? request.firstIndex(of: 10) else { return nil }
    let parts = request[..<lineEnd].split(separator: 32)
    guard parts.count >= 2 else { return nil }
    return String(decoding: parts[1], as: UTF8.self)
}

/// The /json body: {"n":K,"sum":S,"items":[{"id":0,"sq":0},...]}
func jsonBody(_ n: Int) -> String {
    var items: [String] = []
    items.reserveCapacity(n)
    var sum = 0
    for i in 0..<n {
        sum += i * i
        items.append("{\"id\":\(i),\"sq\":\(i * i)}")
    }
    return "{\"n\":\(n),\"sum\":\(sum),\"items\":[\(items.joined(separator: ","))]}"
}

/// Returns the value of `name` in a query string such as "n=10&x=y".
func queryValue(_ query: Substring, _ name: String) -> Substring? {
    for pair in query.split(separator: "&") {
        let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        if kv.count == 2 && kv[0] == name { return kv[1] }
    }
    return nil
}

/// Routes a request target to (status, content type, body, whether to stop the server).
func route(_ target: String) -> (status: Int, type: String, body: String, stop: Bool) {
    let path = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
    let query = path.count > 1 ? path[1] : ""
    switch path[0] {
    case "/":
        return (200, "text/plain", "Hello, World!", false)
    case "/json":
        let n = queryValue(query, "n").flatMap { Int($0) } ?? 0
        return (200, "application/json", jsonBody(n), false)
    case "/shutdown":
        return (200, "text/plain", "bye", true)
    default:
        return (404, "text/plain", "Not Found", false)
    }
}

func respond(_ s: Socket, status: Int, type: String, body: String) {
    let reason = status == 200 ? "OK" : "Not Found"
    let bodyBytes = Array(body.utf8)
    let head = "HTTP/1.1 \(status) \(reason)\r\n"
        + "Content-Type: \(type)\r\n"
        + "Content-Length: \(bodyBytes.count)\r\n"
        + "Connection: close\r\n\r\n"
    sendAll(s, Array(head.utf8) + bodyBytes)
}

// MARK: - Main loop

startNetworking()
let server = listenOn(port: UInt16(CommandLine.arguments[1])!)
var running = true
while running {
    let client = accept(server, nil, nil)
    if client == invalidSocket { continue }
    if let target = readRequestTarget(client) {
        let reply = route(target)
        respond(client, status: reply.status, type: reply.type, body: reply.body)
        running = !reply.stop
    }
    closeSocket(client)
}
#if os(Windows)
closesocket(server)
WSACleanup()
#else
close(server)
#endif
