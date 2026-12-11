// Task: json - parse a JSON document, aggregate the records, and write a filtered subset back as JSON.
//
// Approach: Foundation's JSONDecoder decodes the whole file into Codable structs that name only
// the fields the task needs (unknown keys such as "email" or "geo" are skipped by the decoder,
// which still validates them as JSON). The aggregates are computed with plain loops, a Set and a
// Dictionary; the selected records are re-encoded with JSONEncoder and written to the output path.
//
// Swift notes: Codable is the idiomatic way to read JSON in Swift and is part of Foundation on
// every platform (swift-corelibs-foundation on Windows and Linux). `notes` is declared `String?`,
// so `null` becomes nil. Swift Strings are sequences of grapheme clusters; the task asks for code
// points, which is `unicodeScalars.count` (a surrogate pair from `😀` is one scalar).
// City names are ordered by their UTF-8 bytes (= code point order) rather than with String's `<`,
// which compares canonically-equivalent forms and is not defined as code point order.

import Foundation

struct Address: Decodable {
    let city: String
}

struct Record: Decodable {
    let id: Int
    let name: String
    let active: Bool
    let score: Double
    let tags: [String]
    let address: Address
    let notes: String?
}

struct Document: Decodable {
    let records: [Record]
}

struct Picked: Encodable {
    let id: Int
    let name: String
    let city: String
    let score: Double
}

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    FileHandle.standardError.write("usage: json input-path output-path\n".data(using: .utf8)!)
    exit(1)
}

let input = try Data(contentsOf: URL(fileURLWithPath: arguments[1]))
let records = try JSONDecoder().decode(Document.self, from: input).records

var active = 0
var scoreSum = 0.0
var tags = Set<String>()
var noteCodePoints = 0
var cities: [String: Int] = [:]
for record in records {
    if record.active { active += 1 }
    scoreSum += record.score
    tags.formUnion(record.tags)
    if let notes = record.notes { noteCodePoints += notes.unicodeScalars.count }
    cities[record.address.city, default: 0] += 1
}

let topCities = cities.sorted { a, b in
    a.value != b.value ? a.value > b.value : a.key.utf8.lexicographicallyPrecedes(b.key.utf8)
}.prefix(5)

let picked = records
    .filter { $0.active && $0.score >= 90 }
    .sorted { a, b in a.score != b.score ? a.score > b.score : a.id < b.id }
    .map { Picked(id: $0.id, name: $0.name, city: $0.address.city, score: $0.score) }
try JSONEncoder().encode(picked).write(to: URL(fileURLWithPath: arguments[2]))

var out = """
records=\(records.count)
active=\(active)
score_sum=\(String(format: "%.2f", scoreSum))
unique_tags=\(tags.count)
note_codepoints=\(noteCodePoints)

"""
for (city, count) in topCities { out += "city=\(city) \(count)\n" }
FileHandle.standardOutput.write(out.data(using: .utf8)!)
