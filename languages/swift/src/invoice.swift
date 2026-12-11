// Task: invoice - a month-end invoice run with exact integer money.
//
// Approach: the five input files are simple CSV (no quoting, no embedded commas), so each one is
// read whole with Foundation and split into lines and fields on the bytes. Customers, products
// and tax rates go into Dictionaries keyed by String; the discount tiers are sorted by threshold,
// largest first. Every order line is priced in file order: unit prices are parsed straight into
// integer ten-thousandths ("1907.4015" -> 19074015, never through a Double), the discount is
// rounded half-up to ten-thousandths and the line amount half-up to cents, all in Int (64-bit).
// Accepted lines are grouped per customer; the customer ids are sorted (they are ASCII, so String
// order is byte order) and the invoices are numbered in that order. The invoice text is built in
// one [UInt8] buffer and written with one call; the summary goes to stdout.
//
// Swift notes: the hot loop works on [UInt8] slices; a field becomes a String only where it is a
// dictionary key or printed (short ids and SKUs fit Swift's inline small-string form).

import Foundation

func readFile(_ path: String) -> [UInt8] {
    guard let data = FileManager.default.contents(atPath: path) else {
        FileHandle.standardError.write("cannot read \(path)\n".data(using: .utf8)!)
        exit(1)
    }
    return [UInt8](data)
}

/// The fields of every data row (the header line is skipped), split on ','.
func rows(_ bytes: [UInt8]) -> [[String]] {
    var out: [[String]] = []
    var first = true
    for line in bytes.split(separator: UInt8(ascii: "\n")) {
        if first { first = false; continue }
        out.append(line.split(separator: UInt8(ascii: ","), omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) })
    }
    return out
}

/// Parses ASCII digits (with an optional leading '-') into an Int.
func parseInt<C: Collection>(_ digits: C) -> Int where C.Element == UInt8 {
    var n = 0, negative = false
    for d in digits {
        if d == UInt8(ascii: "-") { negative = true } else { n = n * 10 + Int(d &- 48) }
    }
    return negative ? -n : n
}

/// "1907.4015" -> 19074015 (exactly four decimals, as the spec guarantees).
func parsePrice4(_ text: String) -> Int {
    let parts = text.utf8.split(separator: UInt8(ascii: "."))
    return parseInt(parts[0]) * 10000 + parseInt(parts[1])
}

/// Appends an amount in cents as "<cents div 100>.<2 digits>".
func cents(_ c: Int) -> String {
    let frac = c % 100
    return "\(c / 100).\(frac < 10 ? "0" : "")\(frac)"
}

func price4(_ p: Int) -> String {
    let frac = String(p % 10000)
    return "\(p / 10000).\(String(repeating: "0", count: 4 - frac.count))\(frac)"
}

/// One accepted order line.
struct Line {
    let orderId: String
    let sku: String
    let qty: Int
    let price4: Int
    let bp: Int
    let amount: Int
    let reduced: Bool
}

let args = CommandLine.arguments
guard args.count >= 7 else {
    FileHandle.standardError.write("usage: invoice customers.csv products.csv orders.csv tax.csv discounts.csv output-path\n".data(using: .utf8)!)
    exit(2)
}

var customers: [String: (name: String, region: String)] = [:]
for r in rows(readFile(args[1])) { customers[r[0]] = (r[1], r[2]) }
var products: [String: (price4: Int, reduced: Bool)] = [:]
for r in rows(readFile(args[2])) { products[r[0]] = (parsePrice4(r[2]), r[3] == "R") }
var rates: [String: Int] = [:]                       // "<region>|<class>" -> basis points
for r in rows(readFile(args[4])) { rates[r[0] + "|" + r[1]] = parseInt(r[2].utf8) }
let tiers = rows(readFile(args[5])).map { (minQty: parseInt($0[0].utf8), bp: parseInt($0[1].utf8)) }
    .sorted { $0.minQty > $1.minQty }                // largest threshold first

func discountBp(_ qty: Int) -> Int {
    for t in tiers where qty >= t.minQty { return t.bp }
    return 0
}

// Price every order line in file order; group the accepted ones per customer.
var invoices: [String: [Line]] = [:]
var rejected = 0
let orders = readFile(args[3])
var firstLine = true
for line in orders.split(separator: UInt8(ascii: "\n")) {
    if firstLine { firstLine = false; continue }
    let f = line.split(separator: UInt8(ascii: ","), omittingEmptySubsequences: false)
    let cid = String(decoding: f[2], as: UTF8.self)
    let sku = String(decoding: f[3], as: UTF8.self)
    let qty = parseInt(f[4])
    guard customers[cid] != nil, let product = products[sku], (1...999).contains(qty) else {
        rejected += 1
        continue
    }
    let bp = discountBp(qty)
    let gross4 = qty * product.price4
    let discount4 = (gross4 * bp + 5000) / 10000     // half-up to ten-thousandths
    let amount = (gross4 - discount4 + 50) / 100     // half-up to cents
    invoices[cid, default: []].append(Line(orderId: String(decoding: f[0], as: UTF8.self), sku: sku, qty: qty,
                                           price4: product.price4, bp: bp, amount: amount, reduced: product.reduced))
}

var out: [UInt8] = []
out.reserveCapacity(orders.count * 2)
func emit(_ s: String) { out.append(contentsOf: s.utf8); out.append(10) }

var nLines = 0, gSub = 0, gTax = 0
var largest = (id: "", total: -1)
let ids = invoices.keys.sorted()                     // ASCII ids: String order == byte order
for (number, cid) in ids.enumerated() {
    let customer = customers[cid]!
    let lines = invoices[cid]!
    emit("INVOICE|\(number + 1)|\(cid)|\(customer.name)|\(customer.region)")
    var taxableS = 0, taxableR = 0
    for l in lines {
        emit("LINE|\(l.orderId)|\(l.sku)|\(l.qty)|\(price4(l.price4))|\(l.bp)|\(cents(l.amount))")
        if l.reduced { taxableR += l.amount } else { taxableS += l.amount }
    }
    nLines += lines.count
    let subtotal = taxableS + taxableR
    emit("SUBTOTAL|\(cents(subtotal))")
    var tax = 0
    for (cls, taxable) in [("S", taxableS), ("R", taxableR)] {
        let rate = rates[customer.region + "|" + cls]!
        let t = (taxable * rate + 5000) / 10000      // half-up to cents, per class
        tax += t
        emit("TAX|\(cls)|\(rate)|\(cents(taxable))|\(cents(t))")
    }
    let total = subtotal + tax
    emit("TOTAL|\(cents(total))")
    emit("END")
    gSub += subtotal
    gTax += tax
    if total > largest.total { largest = (cid, total) }    // ascending ids: the lowest wins ties
}
emit("GRAND|\(ids.count)|\(nLines)|\(cents(gSub))|\(cents(gTax))|\(cents(gSub + gTax))")
guard FileManager.default.createFile(atPath: args[6], contents: Data(out)) else {
    FileHandle.standardError.write("cannot write \(args[6])\n".data(using: .utf8)!)
    exit(1)
}

print("""
    customers=\(customers.count)
    invoices=\(ids.count)
    lines=\(nLines)
    rejected=\(rejected)
    subtotal=\(cents(gSub))
    tax=\(cents(gTax))
    total=\(cents(gSub + gTax))
    largest=\(largest.id)|\(cents(largest.total))
    """)
