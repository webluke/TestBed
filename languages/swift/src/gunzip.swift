// Task: gunzip - decompress a single-member gzip file, verify the CRC-32/size trailer and report
// the original name, the size, the number of LF bytes and the CRC.
//
// Approach: Foundation has no gzip or deflate API on Windows and Linux (Apple's Compression
// framework and the system libz exist only as platform SDK libraries, not in Swift's standard
// library or swift-corelibs-foundation), so this file contains a hand-written inflate (RFC 1951)
// that works the same everywhere:
//   * a bit reader that keeps up to 64 bits in a UInt64 and refills a byte at a time;
//   * canonical Huffman codes decoded through a single lookup table indexed by the next
//     `maxLength` input bits (entry = symbol << 4 | code length), rebuilt per dynamic block;
//   * stored, fixed-Huffman and dynamic-Huffman blocks, with length/distance back-references
//     copied byte by byte (they may overlap the bytes being written).
// The gzip header (RFC 1952) is parsed by hand, including the optional FEXTRA, FNAME, FCOMMENT and
// FHCRC fields. The trailer is checked against a table-driven CRC-32 of the output (the same
// algorithm as the fileio task) and the output size mod 2^32.
//
// Swift notes: the input is a [UInt8]; the output is a [UInt8] whose capacity is reserved from the
// ISIZE trailer field, so appends do not reallocate. Bounds and overflow checks stay on (-O).

import Foundation

struct InflateError: Error, CustomStringConvertible {
    let description: String
}

/// A canonical Huffman code as a lookup table: index = next `bits` input bits (LSB first),
/// entry = symbol << 4 | code length (0 = no code with that prefix).
struct Huffman {
    let table: [UInt16]
    let bits: Int

    init(lengths: ArraySlice<UInt8>) throws {
        let maxLength = Int(lengths.max() ?? 0)
        bits = max(maxLength, 1)
        var countPerLength = [Int](repeating: 0, count: 16)
        for length in lengths where length > 0 { countPerLength[Int(length)] += 1 }
        var nextCode = [Int](repeating: 0, count: 16)
        var code = 0
        for length in 1..<16 {
            code = (code + countPerLength[length - 1]) << 1
            nextCode[length] = code
        }
        var table = [UInt16](repeating: 0, count: 1 << bits)
        for (symbol, length) in lengths.enumerated() where length > 0 {
            let len = Int(length)
            let code = nextCode[len]
            nextCode[len] += 1
            guard code < (1 << len) else { throw InflateError(description: "over-subscribed Huffman code") }
            var reversed = 0                                   // deflate sends codes MSB first
            for b in 0..<len where code & (1 << b) != 0 { reversed |= 1 << (len - 1 - b) }
            let entry = UInt16(symbol << 4 | len)
            for index in stride(from: reversed, to: table.count, by: 1 << len) { table[index] = entry }
        }
        self.table = table
    }
}

struct Inflater {
    let input: [UInt8]
    var pos: Int
    var bitBuffer: UInt64 = 0
    var bitCount = 0
    var output: [UInt8] = []

    static let lengthBase: [Int] = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
                                    35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    static let lengthExtra: [Int] = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
                                     3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    static let distanceBase: [Int] = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385,
                                      513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    static let distanceExtra: [Int] = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7,
                                       8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    static let codeLengthOrder = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    init(input: [UInt8], start: Int, expectedSize: Int) {
        self.input = input
        self.pos = start
        output.reserveCapacity(expectedSize)
    }

    /// Ensures at least `n` (<= 56) bits are buffered; past the end of the input, zero bits are supplied.
    @inline(__always) mutating func need(_ n: Int) {
        while bitCount < n {
            if pos < input.count { bitBuffer |= UInt64(input[pos]) << UInt64(bitCount) }
            pos += 1
            bitCount += 8
        }
    }

    @inline(__always) mutating func bits(_ n: Int) -> Int {
        need(n)
        let value = Int(bitBuffer & ((1 << UInt64(n)) - 1))
        bitBuffer >>= UInt64(n)
        bitCount -= n
        return value
    }

    @inline(__always) mutating func decode(_ code: Huffman) throws -> Int {
        need(code.bits)
        let entry = Int(code.table[Int(bitBuffer & ((1 << UInt64(code.bits)) - 1))])
        let length = entry & 15
        guard length > 0 else { throw InflateError(description: "invalid Huffman code") }
        bitBuffer >>= UInt64(length)
        bitCount -= length
        return entry >> 4
    }

    /// Drops the bits up to the next byte boundary and gives the whole buffered bytes back to the input.
    mutating func alignToByte() {
        bitCount -= bitCount % 8
        pos -= bitCount / 8
        bitBuffer = 0
        bitCount = 0
    }

    mutating func storedBlock() throws {
        alignToByte()
        guard pos + 4 <= input.count else { throw InflateError(description: "truncated stored block") }
        let length = Int(input[pos]) | Int(input[pos + 1]) << 8
        let complement = Int(input[pos + 2]) | Int(input[pos + 3]) << 8
        guard length == ~complement & 0xFFFF else { throw InflateError(description: "stored block length mismatch") }
        pos += 4
        guard pos + length <= input.count else { throw InflateError(description: "truncated stored block") }
        output.append(contentsOf: input[pos..<pos + length])
        pos += length
    }

    mutating func huffmanBlock(literals: Huffman, distances: Huffman) throws {
        while true {
            let symbol = try decode(literals)
            if symbol < 256 {
                output.append(UInt8(symbol))
            } else if symbol == 256 {
                return
            } else {
                let index = symbol - 257
                guard index < 29 else { throw InflateError(description: "invalid length symbol") }
                let length = Inflater.lengthBase[index] + bits(Inflater.lengthExtra[index])
                let distanceSymbol = try decode(distances)
                guard distanceSymbol < 30 else { throw InflateError(description: "invalid distance symbol") }
                let distance = Inflater.distanceBase[distanceSymbol] + bits(Inflater.distanceExtra[distanceSymbol])
                guard distance <= output.count else { throw InflateError(description: "distance too far back") }
                var from = output.count - distance
                for _ in 0..<length {                         // may overlap the bytes being written
                    output.append(output[from])
                    from += 1
                }
            }
        }
    }

    static let fixedLiterals: Huffman = {
        var lengths = [UInt8](repeating: 8, count: 288)
        for i in 144..<256 { lengths[i] = 9 }
        for i in 256..<280 { lengths[i] = 7 }
        return try! Huffman(lengths: lengths[...])
    }()
    static let fixedDistances = try! Huffman(lengths: [UInt8](repeating: 5, count: 30)[...])

    mutating func dynamicTables() throws -> (Huffman, Huffman) {
        let literalCount = bits(5) + 257
        let distanceCount = bits(5) + 1
        let codeLengthCount = bits(4) + 4
        var codeLengthLengths = [UInt8](repeating: 0, count: 19)
        for i in 0..<codeLengthCount { codeLengthLengths[Inflater.codeLengthOrder[i]] = UInt8(bits(3)) }
        let codeLengths = try Huffman(lengths: codeLengthLengths[...])

        var lengths: [UInt8] = []
        lengths.reserveCapacity(literalCount + distanceCount)
        while lengths.count < literalCount + distanceCount {
            let symbol = try decode(codeLengths)
            switch symbol {
            case 0..<16:
                lengths.append(UInt8(symbol))
            case 16:
                guard let previous = lengths.last else { throw InflateError(description: "repeat with no previous length") }
                lengths.append(contentsOf: repeatElement(previous, count: 3 + bits(2)))
            case 17:
                lengths.append(contentsOf: repeatElement(0, count: 3 + bits(3)))
            default:
                lengths.append(contentsOf: repeatElement(0, count: 11 + bits(7)))
            }
        }
        guard lengths.count == literalCount + distanceCount else { throw InflateError(description: "too many code lengths") }
        return (try Huffman(lengths: lengths[..<literalCount]), try Huffman(lengths: lengths[literalCount...]))
    }

    /// Inflates blocks until the final one; afterwards `pos` points at the first byte after the deflate data.
    mutating func run() throws {
        var final = false
        while !final {
            final = bits(1) == 1
            switch bits(2) {
            case 0: try storedBlock()
            case 1: try huffmanBlock(literals: Inflater.fixedLiterals, distances: Inflater.fixedDistances)
            case 2:
                let (literals, distances) = try dynamicTables()
                try huffmanBlock(literals: literals, distances: distances)
            default: throw InflateError(description: "invalid block type")
            }
            guard pos <= input.count + 8 else { throw InflateError(description: "unexpected end of data") }
        }
        alignToByte()
    }
}

func crc32(_ bytes: [UInt8]) -> UInt32 {
    let table: [UInt32] = (0..<256).map { n in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }
    var crc: UInt32 = 0xFFFF_FFFF
    for byte in bytes { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
    return crc ^ 0xFFFF_FFFF
}

func littleEndian32(_ bytes: [UInt8], _ at: Int) -> UInt32 {
    UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write("gunzip: \(message)\n".data(using: .utf8)!)
    exit(1)
}

guard CommandLine.arguments.count >= 2 else { fail("usage: gunzip input-path") }
let data = [UInt8](try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
guard data.count >= 18, data[0] == 0x1F, data[1] == 0x8B, data[2] == 8 else { fail("not a gzip/deflate file") }

// Header (RFC 1952): magic, method, flags, mtime(4), xfl, os, then the optional fields.
let flags = data[3]
var pos = 10
if flags & 0x04 != 0 { pos += 2 + (Int(data[pos]) | Int(data[pos + 1]) << 8) }          // FEXTRA
var name = ""
if flags & 0x08 != 0 {                                                                      // FNAME (ISO 8859-1)
    guard let end = data[pos...].firstIndex(of: 0) else { fail("unterminated file name") }
    name = String(data[pos..<end].map { Character(Unicode.Scalar($0)) })
    pos = end + 1
}
if flags & 0x10 != 0 {                                                                      // FCOMMENT
    guard let end = data[pos...].firstIndex(of: 0) else { fail("unterminated comment") }
    pos = end + 1
}
if flags & 0x02 != 0 { pos += 2 }                                                           // FHCRC

let expectedSize = littleEndian32(data, data.count - 4)
var inflater = Inflater(input: data, start: pos, expectedSize: Int(expectedSize))
do {
    try inflater.run()
} catch {
    fail("\(error)")
}
guard inflater.pos + 8 <= data.count else { fail("missing gzip trailer") }
let output = inflater.output
let wantCrc = littleEndian32(data, inflater.pos)
let wantSize = littleEndian32(data, inflater.pos + 4)
let crc = crc32(output)
guard crc == wantCrc, UInt32(truncatingIfNeeded: output.count) == wantSize else { fail("gzip trailer mismatch") }

let lines = output.reduce(0) { $1 == 0x0A ? $0 + 1 : $0 }
let hex = String(wantCrc, radix: 16)
print("name=\(name)")
print("bytes=\(output.count)")
print("lines=\(lines)")
print("crc32=\(String(repeating: "0", count: 8 - hex.count))\(hex)")
