// Task: image - PPM (P6) -> grayscale -> 3x3 box blur (edges clamped) -> PGM (P5).
//
// Approach: the file is read into a [UInt8]; the header fields are parsed by hand. Grayscale
// values go into a flat [Int] indexed y*w+x. The blur is separable: a horizontal 3-tap sum per
// row (with clamped edges), then a vertical 3-tap sum of those, then integer division by 9. That
// is exactly the same as summing the 9 clamped neighbours directly, with a third of the work.
//
// Swift notes: Foundation is used for file reading/writing (FileManager / Data); everything else
// is the standard library. Integer `/` truncates, which equals floor division for these
// non-negative values.

import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(1)
}

/// Parses a binary PPM: "P6" <ws> width <ws> height <ws> maxval <one ws byte> RGB bytes.
func readPPM(_ path: String) -> (width: Int, height: Int, rgb: ArraySlice<UInt8>) {
    guard let data = FileManager.default.contents(atPath: path) else { fail("cannot read \(path)") }
    let bytes = [UInt8](data)
    func isSpace(_ b: UInt8) -> Bool { b == 32 || b == 9 || b == 10 || b == 13 }

    var fields: [String] = []
    var pos = 0
    while fields.count < 4 {
        while isSpace(bytes[pos]) { pos += 1 }
        let start = pos
        while !isSpace(bytes[pos]) { pos += 1 }
        fields.append(String(decoding: bytes[start..<pos], as: UTF8.self))
    }
    pos += 1                                  // the single whitespace byte after maxval
    guard fields[0] == "P6", let w = Int(fields[1]), let h = Int(fields[2]) else {
        fail("not a binary PPM: \(path)")
    }
    return (w, h, bytes[pos..<pos + w * h * 3])
}

let (w, h, rgb) = readPPM(CommandLine.arguments[1])
let base = rgb.startIndex

// Grayscale with integer math: g = (299R + 587G + 114B) / 1000.
var gray = [Int](repeating: 0, count: w * h)
for p in 0..<w * h {
    let r = Int(rgb[base + 3 * p]), g = Int(rgb[base + 3 * p + 1]), b = Int(rgb[base + 3 * p + 2])
    gray[p] = (299 * r + 587 * g + 114 * b) / 1000
}

// Horizontal pass: sum of left, centre and right neighbour, x clamped to 0...w-1.
var hsum = [Int](repeating: 0, count: w * h)
for y in 0..<h {
    let row = y * w
    for x in 0..<w {
        let left = gray[row + max(x - 1, 0)]
        let right = gray[row + min(x + 1, w - 1)]
        hsum[row + x] = left + gray[row + x] + right
    }
}

// Vertical pass: sum of the rows above, at and below (y clamped), divided by 9.
var out = [UInt8](repeating: 0, count: w * h)
for y in 0..<h {
    let up = max(y - 1, 0) * w, mid = y * w, down = min(y + 1, h - 1) * w
    for x in 0..<w {
        out[mid + x] = UInt8((hsum[up + x] + hsum[mid + x] + hsum[down + x]) / 9)
    }
}

var file = Data("P5\n\(w) \(h)\n255\n".utf8)
file.append(contentsOf: out)
guard FileManager.default.createFile(atPath: CommandLine.arguments[2], contents: file) else {
    fail("cannot write \(CommandLine.arguments[2])")
}

var sum = 0
var weighted = 0
for (i, value) in out.enumerated() {
    sum += Int(value)
    weighted += Int(value) * (i % 251 + 1)
}

print("width=\(w)")
print("height=\(h)")
print("sum=\(sum)")
print("weighted=\(weighted)")
