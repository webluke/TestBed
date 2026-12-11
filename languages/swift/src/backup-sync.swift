// Task: backup-sync - hash a source and a destination tree with SHA-256, print a sync plan
// (COPY / DELETE / SAME per path, sorted by UTF-8 bytes) and copy new and changed files.
//
// Approach: each tree is listed with Foundation's FileManager.contentsOfDirectory(atPath:) and an
// explicit stack of folders (as in fswalk: the enumerator is much slower on Windows); the file
// type comes from attributesOfItem. Relative paths are joined with "/" on every OS. Each file is
// read whole (the largest is under 1 MB) and hashed. Paths are sorted by their UTF-8 bytes (Swift's
// String `<` compares canonical equivalence, not bytes). COPY files are written by content only,
// with createDirectory(withIntermediateDirectories:) for their folders on Windows. On Apple
// platforms and Linux the copies are written with POSIX mkdir/open/write instead. On Apple
// platforms Foundation's path APIs pass every path through fileSystemRepresentation, which
// decomposes it (NFD), so `ñandú.JPG` would be created under a different name (APFS keeps names
// as given); the spec wants the names written back unchanged. On Linux, createFile(atPath:contents:)
// is an atomic write (temporary file + rename) that waited on the disk for every file: 3.9-5.5 s
// instead of 0.36 s for the default tree's 1,199 copies on WSL, with identical output. The task
// asks only for the content, like a plain write in every other language.
//
// Swift notes: neither the standard library nor Foundation has SHA-256 off Apple platforms
// (CryptoKit is Apple-only, swift-crypto is a package), so FIPS 180-4 SHA-256 is written by hand
// below, one implementation for every OS.

import Foundation

/// SHA-256 round constants.
let k256: [UInt32] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
]

@inline(__always) func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }

/// Compresses the 64-byte block at `offset` into the state.
func compress(_ h: inout [UInt32], _ block: UnsafeRawBufferPointer, _ w: inout [UInt32]) {
    for t in 0..<16 {
        w[t] = UInt32(block[t * 4]) << 24 | UInt32(block[t * 4 + 1]) << 16 | UInt32(block[t * 4 + 2]) << 8 | UInt32(block[t * 4 + 3])
    }
    for t in 16..<64 {
        let s0 = rotr(w[t - 15], 7) ^ rotr(w[t - 15], 18) ^ (w[t - 15] >> 3)
        let s1 = rotr(w[t - 2], 17) ^ rotr(w[t - 2], 19) ^ (w[t - 2] >> 10)
        w[t] = w[t - 16] &+ s0 &+ w[t - 7] &+ s1
    }
    var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
    for t in 0..<64 {
        let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
        let ch = (e & f) ^ (~e & g)
        let t1 = hh &+ s1 &+ ch &+ k256[t] &+ w[t]
        let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
        let maj = (a & b) ^ (a & c) ^ (b & c)
        let t2 = s0 &+ maj
        hh = g; g = f; f = e; e = d &+ t1
        d = c; c = b; b = a; a = t1 &+ t2
    }
    h[0] &+= a; h[1] &+= b; h[2] &+= c; h[3] &+= d
    h[4] &+= e; h[5] &+= f; h[6] &+= g; h[7] &+= hh
}

let hexDigits = Array("0123456789abcdef".utf8)

/// SHA-256 of `data` as 64 lower-case hex digits.
func sha256Hex(_ data: Data) -> String {
    var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
    var w = [UInt32](repeating: 0, count: 64)
    let full = data.count / 64 * 64
    data.withUnsafeBytes { buf in
        var off = 0
        while off < full {
            compress(&h, UnsafeRawBufferPointer(rebasing: buf[off..<off + 64]), &w)
            off += 64
        }
    }
    // Padding: 0x80, zeros, then the bit length as a 64-bit big-endian number.
    var tail = [UInt8](data[data.startIndex + full..<data.endIndex])
    tail.append(0x80)
    while tail.count % 64 != 56 { tail.append(0) }
    let bits = UInt64(data.count) * 8
    for s in stride(from: 56, through: 0, by: -8) { tail.append(UInt8(truncatingIfNeeded: bits >> UInt64(s))) }
    tail.withUnsafeBytes { buf in
        for off in stride(from: 0, to: buf.count, by: 64) {
            compress(&h, UnsafeRawBufferPointer(rebasing: buf[off..<off + 64]), &w)
        }
    }
    var hex = [UInt8]()
    hex.reserveCapacity(64)
    for x in h {
        for s in stride(from: 28, through: 0, by: -4) { hex.append(hexDigits[Int((x >> UInt32(s)) & 15)]) }
    }
    return String(decoding: hex, as: UTF8.self)
}

let fm = FileManager.default

/// Writes one copied file, creating its folders; the path's own UTF-8 bytes are used as the name.
func writeCopy(_ target: String, _ data: Data) -> Bool {
    #if !os(Windows)
    for i in target.indices where target[i] == "/" && i > target.startIndex {
        mkdir(String(target[..<i]), 0o755)                         // every parent folder; EEXIST is fine
    }
    let fd = open(target, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    return data.withUnsafeBytes { buffer in
        var offset = 0
        while offset < buffer.count {
            let n = write(fd, buffer.baseAddress! + offset, buffer.count - offset)
            if n <= 0 { return false }
            offset += n
        }
        return true
    }
    #else
    if let slash = target.lastIndex(of: "/") {
        try? fm.createDirectory(atPath: String(target[..<slash]), withIntermediateDirectories: true)
    }
    return fm.createFile(atPath: target, contents: data)
    #endif
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write("backup-sync: \(message)\n".data(using: .utf8)!)
    exit(1)
}

/// Relative path ("/"-separated) -> SHA-256 hex of every regular file under `root`.
func scan(_ root: String) -> [String: String] {
    var out: [String: String] = [:]
    var stack: [String] = [""]                       // relative folder paths
    while let rel = stack.popLast() {
        let dir = rel.isEmpty ? root : root + "/" + rel
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { fail("cannot list \(dir)") }
        for name in names {
            let relPath = rel.isEmpty ? name : rel + "/" + name
            let full = dir + "/" + name
            let type = (try? fm.attributesOfItem(atPath: full))?[.type] as? FileAttributeType
            if type == .typeDirectory {
                stack.append(relPath)
            } else if type == .typeRegular {
                guard let data = fm.contents(atPath: full) else { fail("cannot read \(full)") }
                out[relPath] = sha256Hex(data)
            }
        }
    }
    return out
}

let args = CommandLine.arguments
guard args.count >= 4 else { fail("usage: backup-sync source-dir destination-dir output-dir") }
let (srcRoot, dstRoot, outRoot) = (args[1], args[2], args[3])
let src = scan(srcRoot)
let dst = scan(dstRoot)
try? fm.createDirectory(atPath: outRoot, withIntermediateDirectories: true)   // even if nothing is copied

var copy = 0, delete = 0, same = 0, copiedBytes = 0
var plan = ""
let paths = Set(src.keys).union(dst.keys).sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
for rel in paths {
    if let s = src[rel] {
        if dst[rel] == s {
            plan += "SAME\t\(rel)\t\(s)\n"
            same += 1
        } else {
            plan += "COPY\t\(rel)\t\(s)\n"
            copy += 1
            guard let data = fm.contents(atPath: srcRoot + "/" + rel) else { fail("cannot read \(rel)") }
            let target = outRoot + "/" + rel
            guard writeCopy(target, data) else { fail("cannot write \(target)") }
            copiedBytes += data.count
        }
    } else {
        plan += "DELETE\t\(rel)\t\(dst[rel]!)\n"
        delete += 1
    }
}
let summary = "src_files=\(src.count)\ndst_files=\(dst.count)\ncopy=\(copy)\ndelete=\(delete)\nsame=\(same)\ncopied_bytes=\(copiedBytes)\n"
FileHandle.standardOutput.write((summary + plan).data(using: .utf8)!)
