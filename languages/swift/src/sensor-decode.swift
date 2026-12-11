// Task: sensor-decode - decode a binary stream of sensor packets with CRC checks and resync.
//
// Approach: Foundation's FileHandle reads the file in 65,536-byte chunks into a window buffer.
// The spec's scan rule runs over the window; whenever fewer than 13 bytes (the largest packet)
// are left in it and the file is not finished, the unread tail is moved to the front and the next
// chunk appended, so a packet that straddles a chunk boundary is decoded normally and memory
// stays at one chunk plus 12 bytes. "Bytes left" (truncated) is only decided once the file has
// ended. CRC-16/CCITT-FALSE is hand-written with a 256-entry table built at start-up. Statistics
// are Int (64-bit) sums, minimums and maximums; means are rounded half away from zero in integers.
//
// Swift notes: the scan loop reads the window through an UnsafeBufferPointer, so the hot loop has
// no bounds checks or copy-on-write traffic; payload fields are assembled with shifts.

import Foundation

#if !canImport(ObjectiveC)
/// Apple's Foundation returns autoreleased NSData from FileHandle reads, so each read is wrapped
/// in a pool there (else every chunk stays alive until exit); elsewhere there is no pool.
func autoreleasepool<T>(invoking body: () throws -> T) rethrows -> T { try body() }
#endif

let chunkSize = 65536
let sync: UInt8 = 0xA5
let maxPacket = 3 + 8 + 2
let payloadLen = [0, 2, 6, 8, 2]                     // by type 1..4

let crcTable: [UInt16] = (0..<256).map { i in
    var crc = UInt16(i) << 8
    for _ in 0..<8 { crc = crc & 0x8000 != 0 ? (crc << 1) ^ 0x1021 : crc << 1 }
    return crc
}

/// Minimum, maximum and sum of one payload field.
struct Field {
    var min = Int.max, max = Int.min, sum = 0

    mutating func add(_ v: Int) {
        if v < min { min = v }
        if v > max { max = v }
        sum += v
    }

    /// sum / count rounded half away from zero.
    func mean(_ count: Int) -> Int {
        let q = (2 * abs(sum) + count) / (2 * count)
        return sum < 0 ? -q : q
    }
}

/// v / 10^d with d decimals, by integer formatting: -5 (d = 2) -> "-0.05".
func fixed(_ v: Int, _ d: Int) -> String {
    var scale = 1
    for _ in 0..<d { scale *= 10 }
    let frac = String(abs(v) % scale)
    return (v < 0 ? "-" : "") + String(abs(v) / scale) + "." + String(repeating: "0", count: d - frac.count) + frac
}

guard CommandLine.arguments.count >= 2, let file = FileHandle(forReadingAtPath: CommandLine.arguments[1]) else {
    FileHandle.standardError.write("usage: sensor-decode input-path\n".data(using: .utf8)!)
    exit(1)
}

var counts = [Int](repeating: 0, count: 5)
var fields = [[Field]](repeating: [Field(), Field(), Field()], count: 5)
var packets = 0, badHeader = 0, badCRC = 0, truncated = 0, gaps = 0, skipped = 0, totalBytes = 0
var inGap = false

var buf: [UInt8] = []
buf.reserveCapacity(chunkSize + maxPacket)
var pos = 0
var eof = false

@inline(__always) func skipOne() {
    if !inGap { gaps += 1; inGap = true }
    skipped += 1
    pos += 1
}

while true {
    // Refill when a whole packet might not fit in what is left of the window.
    if !eof && buf.count - pos < maxPacket {
        buf.removeFirst(pos)
        pos = 0
        var chunk = autoreleasepool { file.readData(ofLength: chunkSize) }
        while chunk.count < chunkSize {               // a short read is not the end of the file
            let more = autoreleasepool { file.readData(ofLength: chunkSize - chunk.count) }
            if more.isEmpty { break }
            chunk.append(more)
        }
        totalBytes += chunk.count
        buf.append(contentsOf: chunk)
        eof = chunk.count < chunkSize
    }
    // Scan until the window needs a refill (or, at the end of the file, until it is empty).
    let limit = eof ? buf.count : buf.count - maxPacket + 1
    if pos >= buf.count { break }
    buf.withUnsafeBufferPointer { b in
        while pos < limit {
            if b[pos] != sync { skipOne(); continue }
            let left = b.count - pos                  // = bytes left in the stream once eof is set
            if left < 3 { truncated += 1; skipOne(); continue }
            let type = Int(b[pos + 1]), len = Int(b[pos + 2])
            if type < 1 || type > 4 || len != payloadLen[type] { badHeader += 1; skipOne(); continue }
            if left < 3 + len + 2 { truncated += 1; skipOne(); continue }
            var crc: UInt16 = 0xFFFF
            for i in pos + 1..<pos + 3 + len { crc = (crc << 8) ^ crcTable[Int(UInt8(truncatingIfNeeded: crc >> 8) ^ b[i])] }
            if crc != UInt16(b[pos + 3 + len]) << 8 | UInt16(b[pos + 4 + len]) { badCRC += 1; skipOne(); continue }

            let p = pos + 3
            func i16(_ o: Int) -> Int { Int(Int16(bitPattern: UInt16(b[p + o]) | UInt16(b[p + o + 1]) << 8)) }
            func i32(_ o: Int) -> Int {
                Int(Int32(bitPattern: UInt32(b[p + o]) | UInt32(b[p + o + 1]) << 8 | UInt32(b[p + o + 2]) << 16 | UInt32(b[p + o + 3]) << 24))
            }
            counts[type] += 1
            packets += 1
            switch type {
            case 1: fields[1][0].add(i16(0))
            case 2: fields[2][0].add(i16(0)); fields[2][1].add(i16(2)); fields[2][2].add(i16(4))
            case 3: fields[3][0].add(i32(0)); fields[3][1].add(i32(4))
            default: fields[4][0].add(Int(UInt16(b[p]) | UInt16(b[p + 1]) << 8))
            }
            inGap = false
            pos += 3 + len + 2
        }
    }
    if eof && pos >= buf.count { break }
}

var out = "bytes=\(totalBytes)\npackets=\(packets)\n"
let names = ["", "temperature", "accel", "gps", "battery"]
for type in 1...4 {
    let n = counts[type], f = fields[type]
    out += "\(names[type]) count=\(n)"
    if n > 0 {
        func triple(_ f: Field, _ conv: (Int) -> String) -> String { "\(conv(f.min))/\(conv(f.max))/\(conv(f.mean(n)))" }
        switch type {
        case 1: out += " min=\(fixed(f[0].min, 2)) max=\(fixed(f[0].max, 2)) mean=\(fixed(f[0].mean(n), 2))"
        case 2: out += " x=\(triple(f[0], String.init)) y=\(triple(f[1], String.init)) z=\(triple(f[2], String.init))"
        case 3: out += " lat=\(triple(f[0], { fixed($0, 7) })) lon=\(triple(f[1], { fixed($0, 7) }))"
        default: out += " min=\(f[0].min) max=\(f[0].max) mean=\(f[0].mean(n))"
        }
    }
    out += "\n"
}
out += "bad_header=\(badHeader)\nbad_crc=\(badCRC)\ntruncated=\(truncated)\ngaps=\(gaps)\nskipped_bytes=\(skipped)\n"
FileHandle.standardOutput.write(out.data(using: .utf8)!)
