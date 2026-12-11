// Task: fileio - copy a binary file in 64 KiB chunks while computing a table-driven CRC-32.
//
// Approach: Foundation's FileHandle reads up to 65536 bytes at a time; each chunk is fed through
// a hand-written, table-driven CRC-32 (IEEE 802.3 polynomial 0xEDB88320) and written to the
// output handle. No library CRC is used, as the task requires.
//
// Swift notes: `Data.withUnsafeBytes` gives a raw byte view of each chunk so the CRC loop runs
// over plain UInt8 values instead of going through Data's index abstraction. The output file is
// created (or truncated) with FileManager.createFile because FileHandle(forWritingAtPath:) only
// opens existing files.

import Foundation

/// The 256-entry lookup table for the reflected CRC-32 polynomial.
func makeCrcTable() -> [UInt32] {
    (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1
        }
        return c
    }
}

let chunkSize = 65536
let inputPath = CommandLine.arguments[1]
let outputPath = CommandLine.arguments[2]

guard let input = FileHandle(forReadingAtPath: inputPath),
      FileManager.default.createFile(atPath: outputPath, contents: nil),
      let output = FileHandle(forWritingAtPath: outputPath) else {
    FileHandle.standardError.write("cannot open \(inputPath) or \(outputPath)\n".data(using: .utf8)!)
    exit(1)
}

let table = makeCrcTable()
var crc: UInt32 = 0xFFFF_FFFF
var total = 0

while let chunk = try input.read(upToCount: chunkSize), !chunk.isEmpty {
    chunk.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
        for byte in bytes {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
    }
    try output.write(contentsOf: chunk)
    total += chunk.count
}
try input.close()
try output.close()
crc ^= 0xFFFF_FFFF

let hex = String(crc, radix: 16)
print("bytes=\(total)")
print("crc32=\(String(repeating: "0", count: 8 - hex.count))\(hex)")
