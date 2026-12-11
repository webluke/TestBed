// Task: log-analyzer - web access log statistics (combined log format + response time).
//
// Approach: every line is matched against the spec's expression with the Swift standard library's
// own regular expression engine (`Regex`, from _StringProcessing, which ships with the standard
// library since Swift 5.7), compiled once from the pattern string and applied with
// `wholeMatch(of:)`, so the whole line must match. Lines that don't match, or whose month is not
// one of the twelve names, are malformed. The file is streamed: Foundation's FileHandle reads
// 1 MiB chunks and the lines are cut out of a rolling byte buffer.
//
// Aggregates: distinct client IPs in a Set, requests per hour in a Dictionary keyed by the
// "YYYY-MM-DDTHH" text (sorted at the end), and per URL an [Int] of response times, sorted at the
// end for the nearest-rank p95. Percentages are rounded half-up in integer arithmetic.
//
// Swift notes: the pattern uses `.asciiOnlyCharacterClasses()` so \d, \S match ASCII only, as in the spec.
// Output names are sorted by their UTF-8 bytes (the data is ASCII, so this is String order too).

import Foundation

#if !canImport(ObjectiveC)
/// Apple's Foundation returns autoreleased NSData from FileHandle reads, so each read is wrapped
/// in a pool there (else every chunk stays alive until exit); elsewhere there is no pool.
func autoreleasepool<T>(invoking body: () throws -> T) rethrows -> T { try body() }
#endif

let pattern = #"(\d{1,3}(?:\.\d{1,3}){3}) - (\S+) \[(\d{2})/([A-Z][a-z]{2})/(\d{4}):(\d{2}):(\d{2}):(\d{2}) ([+-]\d{4})\] "#
    + #""([A-Z]+) (\S+) (HTTP/\d\.\d)" ([1-5]\d\d) (\d+|-) "([^"]*)" "([^"]*)" (\d+)"#
let lineRegex = try! Regex(pattern).asciiOnlyCharacterClasses()
let months = ["Jan": "01", "Feb": "02", "Mar": "03", "Apr": "04", "May": "05", "Jun": "06",
              "Jul": "07", "Aug": "08", "Sep": "09", "Oct": "10", "Nov": "11", "Dec": "12"]
let minP95Requests = 20

/// count/total in percent, two decimals, rounded half-up in integers.
func pct(_ count: Int, _ total: Int) -> String {
    let h = total == 0 ? 0 : (count * 20000 + total) / (2 * total)
    return "\(h / 100).\(h % 100 < 10 ? "0" : "")\(h % 100)"
}

var lines = 0, malformed = 0, totalBytes = 0
var ips = Set<String>()
var statusClass = [Int](repeating: 0, count: 6)
var hours: [String: Int] = [:]
var times: [String: [Int]] = [:]

func analyze(_ line: String) {
    lines += 1
    guard let m = line.wholeMatch(of: lineRegex),
          let ip = m.output[1].substring, let dd = m.output[3].substring, let mon = m.output[4].substring,
          let month = months[String(mon)], let yyyy = m.output[5].substring, let hh = m.output[6].substring,
          let target = m.output[11].substring, let status = m.output[13].substring,
          let size = m.output[14].substring, let micros = m.output[17].substring.flatMap({ Int($0) })
    else {
        malformed += 1
        return
    }
    ips.insert(String(ip))
    statusClass[Int(status.utf8.first! - 48)] += 1
    if size != "-" { totalBytes += Int(size) ?? 0 }
    hours["\(yyyy)-\(month)-\(dd)T\(hh)", default: 0] += 1
    let url = target.firstIndex(of: "?").map { target[..<$0] } ?? target
    times[String(url), default: []].append(micros)
}

guard CommandLine.arguments.count >= 2, let file = FileHandle(forReadingAtPath: CommandLine.arguments[1]) else {
    FileHandle.standardError.write("usage: log-analyzer log-path\n".data(using: .utf8)!)
    exit(1)
}
var pending: [UInt8] = []
while true {
    let chunk = autoreleasepool { file.readData(ofLength: 1 << 20) }
    if chunk.isEmpty { break }
    pending.append(contentsOf: chunk)
    var start = 0
    while let nl = pending[start...].firstIndex(of: 10) {
        analyze(String(decoding: pending[start..<nl], as: UTF8.self))
        start = nl + 1
    }
    pending.removeFirst(start)
}
if !pending.isEmpty { analyze(String(decoding: pending, as: UTF8.self)) }

let requests = lines - malformed
var out = """
    lines=\(lines)
    requests=\(requests)
    malformed=\(malformed)
    unique_ips=\(ips.count)
    bytes=\(totalBytes)

    """
for c in 1...5 { out += "status \(c)xx \(statusClass[c]) \(pct(statusClass[c], requests))\n" }
for key in hours.keys.sorted() { out += "hour \(key) \(hours[key]!)\n" }

func byteOrder(_ a: String, _ b: String) -> Bool { a.utf8.lexicographicallyPrecedes(b.utf8) }
let byCount = times.sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : byteOrder($0.key, $1.key) }
for (rank, entry) in byCount.prefix(10).enumerated() { out += "top_count \(rank + 1) \(entry.value.count) \(entry.key)\n" }
// Nearest-rank p95 for URLs with enough requests: the value at 1-based rank ceil(0.95 n).
var p95: [(p: Int, n: Int, url: String)] = []
for (url, ts) in times where ts.count >= minP95Requests {
    let sorted = ts.sorted()
    p95.append((sorted[(95 * ts.count + 99) / 100 - 1], ts.count, url))
}
p95.sort { $0.p != $1.p ? $0.p > $1.p : byteOrder($0.url, $1.url) }
for (rank, e) in p95.prefix(10).enumerated() { out += "top_p95 \(rank + 1) \(e.p) \(e.n) \(e.url)\n" }
FileHandle.standardOutput.write(out.data(using: .utf8)!)
