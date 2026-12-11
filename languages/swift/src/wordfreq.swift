// Task: wordfreq - count lower-cased ASCII words in a text file and print the 10 most frequent.
//
// Approach: read the whole file into a byte array, lower-case ASCII letters in place, then scan
// for maximal runs of a-z. Each run becomes a String key in a Dictionary<String, Int>. The
// entries are sorted by (count descending, word ascending) and the first 10 are printed.
//
// Swift notes: working on [UInt8] avoids Swift's Unicode-aware Character iteration, which would
// be far slower and is unnecessary for ASCII input. Strings of up to 15 UTF-8 bytes are stored
// inline (no heap allocation), which covers almost every word. String `<` compares Unicode scalar
// values, which for ASCII is the same as byte order. Foundation is used only to read the file.

import Foundation

guard let data = FileManager.default.contents(atPath: CommandLine.arguments[1]) else {
    FileHandle.standardError.write("cannot read \(CommandLine.arguments[1])\n".data(using: .utf8)!)
    exit(1)
}
var text = [UInt8](data)

// ASCII lower-casing: 'A'...'Z' -> 'a'...'z'; every other byte is left alone.
for index in text.indices where text[index] >= 65 && text[index] <= 90 {
    text[index] += 32
}

var counts: [String: Int] = [:]
var total = 0
var start = -1                       // start of the current word, or -1 when between words
for index in 0...text.count {
    let isLetter = index < text.count && text[index] >= 97 && text[index] <= 122
    if isLetter {
        if start < 0 { start = index }
    } else if start >= 0 {
        let word = String(decoding: text[start..<index], as: UTF8.self)
        counts[word, default: 0] += 1
        total += 1
        start = -1
    }
}

let top = counts.sorted { lhs, rhs in
    lhs.value != rhs.value ? lhs.value > rhs.value : lhs.key < rhs.key
}.prefix(10)

print("total=\(total)")
print("unique=\(counts.count)")
for (word, count) in top {
    print("\(word) \(count)")
}
