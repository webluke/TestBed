// Task: chat-server - line-protocol chat rooms over TCP (JOIN / MSG / QUIT / SHUTDOWN).
//
// Approach: neither the Swift standard library nor Foundation has a TCP server API off Apple
// platforms, so the server uses the OS socket API through the same thin layer as the http task
// (Winsock / POSIX sockets). One Foundation Thread per connection (500 at the default size) reads
// lines from its own buffer and handles them in order. A client's socket is shared with the other
// threads behind an NSLock (the write lock), so a reply (OK, ERR, BYE) never interleaves with a
// broadcast line. Each room is an NSLock around its member list, held while a message is written
// to every member: all receivers see one room's messages in the same order, and a sender's
// messages in the order it sent them. Joining adds the member and writes its OK under the same
// room lock, so a member gets exactly the messages processed after its OK. Nothing is dropped: a
// slow reader makes the broadcasting thread wait in send(). Writes to a client that has gone
// away fail and are ignored.
//
// Lines are handled as bytes, so a message's text is passed through exactly as it arrived.
// TCP_NODELAY is set on every connection (chat lines are small and latency matters). SHUTDOWN
// answers BYE and ends the process, which closes every connection.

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

/// Turns off Nagle's algorithm on a connection.
func setNoDelay(_ s: Socket) {
    var one: Int32 = 1
    #if os(Windows)
    _ = withUnsafePointer(to: &one) {
        $0.withMemoryRebound(to: CChar.self, capacity: 4) { setsockopt(s, Int32(IPPROTO_TCP.rawValue), TCP_NODELAY, $0, 4) }
    }
    #else
    setsockopt(s, Int32(IPPROTO_TCP), TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
    #endif
}

// MARK: - Clients and rooms

/// One connection as seen by the other threads: its socket behind the write lock.
final class Client {
    let socket: Socket
    let writeLock = NSLock()

    init(_ socket: Socket) { self.socket = socket }

    func send(_ data: [UInt8]) {
        writeLock.lock()
        sendAll(socket, data)       // a client that has gone away is ignored
        writeLock.unlock()
    }
}

final class Room {
    let lock = NSLock()
    var members: [Client] = []
}

let roomsLock = NSLock()
var rooms: [[UInt8]: Room] = [:]

func room(named name: [UInt8]) -> Room {
    roomsLock.lock()
    defer { roomsLock.unlock() }
    if let r = rooms[name] { return r }
    let r = Room()
    rooms[name] = r
    return r
}

/// 1-32 characters of A-Z a-z 0-9 _ -
func validName(_ s: ArraySlice<UInt8>) -> Bool {
    (1...32).contains(s.count) && s.allSatisfy { c in
        (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 45
    }
}

let ok = Array("OK\n".utf8), err = Array("ERR\n".utf8), bye = Array("BYE\n".utf8)
let msgPrefix = Array("MSG ".utf8), joinPrefix = Array("JOIN ".utf8)
let quit = Array("QUIT".utf8), shutdownCommand = Array("SHUTDOWN".utf8)

// MARK: - One connection

/// Reads `\n`-terminated lines from a socket through a buffer.
struct LineReader {
    let socket: Socket
    var buffer = [UInt8](repeating: 0, count: 65536)
    var start = 0, end = 0

    init(_ socket: Socket) { self.socket = socket }

    /// The next line without its `\n` (and a `\r` before it); nil at end of stream or on an error.
    mutating func next() -> [UInt8]? {
        var line: [UInt8] = []
        while true {
            if start == end {
                let n = buffer.withUnsafeMutableBytes { receive(socket, $0) }
                if n <= 0 { return nil }     // a partial last line without `\n` is dropped
                start = 0
                end = n
            }
            if let nl = buffer[start..<end].firstIndex(of: 10) {
                line += buffer[start..<nl]
                start = nl + 1
                if line.last == 13 { line.removeLast() }
                return line
            }
            line += buffer[start..<end]
            start = end
        }
    }
}

/// Serves one connection until QUIT, SHUTDOWN or disconnect.
func serve(_ s: Socket) {
    setNoDelay(s)
    let me = Client(s)
    var reader = LineReader(s)
    var joined: (room: Room, prefix: [UInt8])? = nil     // prefix: "room name: "

    func leave() {
        guard let j = joined else { return }
        j.room.lock.lock()
        j.room.members.removeAll { $0 === me }
        j.room.lock.unlock()
        joined = nil
    }

    while let line = reader.next() {
        if line.starts(with: msgPrefix), let j = joined {
            let data = j.prefix + line[msgPrefix.count...] + [10]
            j.room.lock.lock()
            for member in j.room.members { member.send(data) }
            j.room.lock.unlock()
        } else if line.starts(with: joinPrefix), joined == nil {
            let parts = line[joinPrefix.count...].split(separator: 32, omittingEmptySubsequences: false)
            guard parts.count == 2, validName(parts[0]), validName(parts[1]) else {
                me.send(err)
                continue
            }
            let r = room(named: Array(parts[0]))
            r.lock.lock()
            r.members.append(me)
            me.send(ok)                 // under the room lock: before any message processed later
            r.lock.unlock()
            joined = (r, Array(parts[0]) + [32] + parts[1] + Array(": ".utf8))
        } else if line == quit {
            leave()
            me.send(bye)
            closeSocket(s)
            return
        } else if line == shutdownCommand {
            me.send(bye)
            closeSocket(s)
            exit(0)                     // closes every connection
        } else {
            me.send(err)
        }
    }
    leave()                             // disconnected without QUIT (or the connection failed)
    closeSocket(s)
}

// MARK: - Start-up

guard CommandLine.arguments.count >= 2, let port = UInt16(CommandLine.arguments[1]) else {
    FileHandle.standardError.write("usage: chat-server port\n".data(using: .utf8)!)
    exit(1)
}
startNetworking()
let server = listenOn(port: port)
while true {
    let client = accept(server, nil, nil)
    if client == invalidSocket { continue }
    Thread.detachNewThread { serve(client) }
}
