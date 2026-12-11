// Task: csv - parse an RFC 4180 CSV file and aggregate rows, quantity and revenue per category
// and revenue per customer.
//
// Approach: neither the Swift standard library nor Foundation has a CSV reader, so this file has
// a small RFC 4180 parser: a byte-level state machine over the whole file that handles quoted
// fields, doubled quotes ("" -> ") and CR/LF line breaks inside quotes. Records end at an unquoted
// CRLF (a bare LF is accepted too). Each record is handed to the aggregation as an array of
// String fields. Money stays in integer cents: "642.68" -> 64268, never a Double.
//
// Swift notes: the file is read into a [UInt8] and scanned through an UnsafeBufferPointer so the
// hot loop works on plain bytes; fields are decoded as UTF-8 only once they are complete.
// Category names and the customer tie-break are ordered by UTF-8 bytes, as the spec asks.

import Foundation

/// A minimal RFC 4180 reader that calls `onRecord` with the fields of every record.
func parseCSV(_ bytes: UnsafeBufferPointer<UInt8>, onRecord: ([String]) -> Void) {
    let quote = UInt8(ascii: "\""), comma = UInt8(ascii: ","), cr = UInt8(ascii: "\r"), lf = UInt8(ascii: "\n")
    var fields: [String] = []
    var field: [UInt8] = []
    var inQuotes = false
    var recordStarted = false
    var i = 0
    let n = bytes.count

    func endField() {
        fields.append(String(decoding: field, as: UTF8.self))
        field.removeAll(keepingCapacity: true)
    }

    while i < n {
        let c = bytes[i]
        if inQuotes {
            if c == quote {
                if i + 1 < n && bytes[i + 1] == quote {     // doubled quote inside a quoted field
                    field.append(quote)
                    i += 1
                } else {
                    inQuotes = false
                }
            } else {
                field.append(c)
            }
        } else if c == quote {
            inQuotes = true
            recordStarted = true
        } else if c == comma {
            endField()
            recordStarted = true
        } else if c == cr || c == lf {
            if c == cr && i + 1 < n && bytes[i + 1] == lf { i += 1 }
            if recordStarted || !field.isEmpty || !fields.isEmpty {
                endField()
                onRecord(fields)
                fields.removeAll(keepingCapacity: true)
            }
            recordStarted = false
        } else {
            field.append(c)
            recordStarted = true
        }
        i += 1
    }
    if recordStarted || !field.isEmpty || !fields.isEmpty {   // last record without a final CRLF
        endField()
        onRecord(fields)
    }
}

/// "642.68" -> 64268. The spec guarantees exactly two decimals.
func cents(_ price: String) -> Int {
    let parts = price.split(separator: ".", omittingEmptySubsequences: false)
    return Int(parts[0])! * 100 + (parts.count > 1 ? Int(parts[1])! : 0)
}

func money(_ cents: Int) -> String {
    let fraction = cents % 100
    return "\(cents / 100).\(fraction < 10 ? "0" : "")\(fraction)"
}

guard CommandLine.arguments.count >= 2 else {
    FileHandle.standardError.write("usage: csv input-path\n".data(using: .utf8)!)
    exit(1)
}
let data = [UInt8](try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))

struct Totals { var rows = 0, quantity = 0, revenue = 0 }

var rows = 0
var multiline = 0
var byCategory: [String: Totals] = [:]
var byCustomer: [String: Int] = [:]
var column: [String: Int] = [:]

data.withUnsafeBufferPointer { buffer in
    var ci = 0, qi = 0, pi = 0, ui = 0, mi = 0
    parseCSV(buffer) { record in
        if column.isEmpty {                                   // the header record
            for (index, name) in record.enumerated() { column[name] = index }
            (ci, qi, pi, ui, mi) = (column["category"]!, column["quantity"]!, column["unit_price"]!,
                                    column["customer"]!, column["comment"]!)
            return
        }
        rows += 1
        if record[mi].utf8.contains(where: { $0 == 0x0A || $0 == 0x0D }) { multiline += 1 }
        let quantity = Int(record[qi])!
        let revenue = quantity * cents(record[pi])
        byCategory[record[ci], default: Totals()].rows += 1
        byCategory[record[ci], default: Totals()].quantity += quantity
        byCategory[record[ci], default: Totals()].revenue += revenue
        byCustomer[record[ui], default: 0] += revenue
    }
}

var out = "rows=\(rows)\nmultiline=\(multiline)\n"
for (category, t) in byCategory.sorted(by: { $0.key.utf8.lexicographicallyPrecedes($1.key.utf8) }) {
    out += "\(category)|\(t.rows)|\(t.quantity)|\(money(t.revenue))\n"
}
let best = byCustomer.min { a, b in
    a.value != b.value ? a.value > b.value : a.key.utf8.lexicographicallyPrecedes(b.key.utf8)
}!
out += "top_customer=\(best.key)|\(money(best.value))\n"
FileHandle.standardOutput.write(out.data(using: .utf8)!)
