// Task: biz-desktop - customer records desktop client: load the records over HTTP, show them in a
// list, edit one in a form, validate, save it back (customer A through the HTTP client API,
// customer B through a hand-written HTTP/1.1 exchange on a TCP socket).
//
// HTTP and JSON are the AppKit row's (../src/biz-desktop.swift): Foundation's URLSession for the
// list load and customer A (here with its async API, awaited on the main actor), POSIX sockets with
// `Connection: close` requests for customer B, JSONDecoder for the records, JSONSerialization for
// the edits file and a PUT body written by hand in the required field order.
//
// Toolkit: SwiftUI (macOS only; GUI tier 2). The app structure is ui-window.swift's here (a SwiftUI
// App with one `Window` scene, run unbundled with the regular activation policy, the window found
// by its scene id) plus ui-list.swift's NSTreatUnknownArgumentsAsOpen = NO. The window "Customers"
// (800x600 content) holds a `List` with a selection binding (lazy, backed by an NSTableView, as in
// ui-list) and a `Grid` form: a `Text` for the id, `TextField`s for name, email, phone and credit
// limit, a check-box `Toggle` for active, a `TextEditor` for the notes and a Save `Button`. The
// widgets are bound to an @Observable model, which is how SwiftUI sets a widget's value.
//
// Read-back: after every change the program waits (main-actor hops) until SwiftUI has pushed the
// model into the widgets, and every value is then read back from the widgets themselves, through
// the accessibility tree SwiftUI publishes (enabled with AXEnhancedUserInterface, as in ui-window):
// each form widget carries an accessibility identifier, and its accessibilityValue is what the
// widget shows (AXTextField / AXTextArea text, the AXCheckBox state, the AXStaticText of the id).
// List rows come from the backing NSTableView (`numberOfRows`, and each row's static text, as in
// ui-list). Validation and the saves use those read-back values. The scripted flow calls the save
// functions directly; the Save button runs the same save for the selected customer.
//
// Validation counts names in Unicode code points (`unicodeScalars.count`), not Swift Characters.

import AppKit
import SwiftUI

// MARK: - Records, values and validation (as in ../src/biz-desktop.swift)

struct Customer: Codable {
    var id: Int
    var name: String
    var email: String
    var phone: String
    var creditLimit: Int
    var active: Bool
    var notes: String

    enum CodingKeys: String, CodingKey {
        case id, name, email, phone, creditLimit = "credit_limit", active, notes
    }
}

struct CustomerFile: Codable { var customers: [Customer] }

/// The six editable values as the widgets hold them (credit limit as text).
struct Values {
    var name = "", email = "", phone = "", creditLimit = "", notes = ""
    var active = false

    /// The PUT body: the seven fields in the required order.
    func putBody(id: Int) -> [UInt8] {
        let json = "{\"id\":\(id),\"name\":\(jsonString(name)),\"email\":\(jsonString(email)),\"phone\":\(jsonString(phone)),"
            + "\"credit_limit\":\(Int(creditLimit)!),\"active\":\(active),\"notes\":\(jsonString(notes))}"
        return Array(json.utf8)
    }
}

/// A JSON string literal: escapes `"`, `\` and control characters, everything else raw UTF-8.
func jsonString(_ s: String) -> String {
    let hex = Array("0123456789abcdef".unicodeScalars)
    var out = "\""
    for u in s.unicodeScalars {
        switch u {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        case _ where u.value < 0x20:
            out += "\\u00"
            out.unicodeScalars.append(hex[Int(u.value >> 4)])
            out.unicodeScalars.append(hex[Int(u.value & 15)])
        default: out.unicodeScalars.append(u)
        }
    }
    return out + "\""
}

/// The rules shared with biz-web; returns the failing fields in order.
func validate(_ v: Values) -> [String] {
    var errors: [String] = []
    if !(1...100).contains(v.name.unicodeScalars.count) { errors.append("name") }
    let parts = v.email.unicodeScalars.split(separator: "@", omittingEmptySubsequences: false)
    let domain = parts.count == 2 ? Array(parts[1]) : []
    if parts.count != 2 || parts[0].isEmpty || domain.count < 3 || !domain[1..<domain.count - 1].contains(".") {
        errors.append("email")
    }
    let c = v.creditLimit.utf8
    if !((1...7).contains(c.count) && c.allSatisfy({ $0 >= 48 && $0 <= 57 }) && Int(v.creditLimit)! <= 1_000_000) {
        errors.append("credit_limit")
    }
    return errors
}

/// Output escaping: `\`, newline and tab as two characters each.
func esc(_ s: String) -> String {
    s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\t", with: "\\t")
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write("biz-desktop: \(message)\n".data(using: .utf8)!)
    exit(1)
}

// MARK: - HTTP

/// One request through URLSession (its async API): (status, body).
func fetch(_ request: URLRequest) async -> (Int, Data) {
    do {
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    } catch {
        fail("\(request.httpMethod ?? "GET") \(request.url!): \(error)")
    }
}

/// One hand-written HTTP/1.1 exchange on a new TCP connection (`Connection: close`).
func rawExchange(port: UInt16, _ method: String, _ path: String, body: [UInt8]? = nil) -> (Int, [UInt8]) {
    let s = socket(AF_INET, SOCK_STREAM, 0)
    guard s >= 0 else { fail("socket() failed") }
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
    let connected = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
    }
    guard connected == 0 else { fail("cannot connect to port \(port)") }
    var head = "\(method) \(path) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n"
    if let body { head += "Content-Type: application/json\r\nContent-Length: \(body.count)\r\n" }
    head += "Connection: close\r\n\r\n"
    let request = Array(head.utf8) + (body ?? [])
    var sent = 0
    while sent < request.count {
        let n = request[sent...].withUnsafeBytes { send(s, $0.baseAddress, $0.count, 0) }
        guard n > 0 else { fail("send failed") }
        sent += n
    }

    var data: [UInt8] = []
    var chunk = [UInt8](repeating: 0, count: 16384)
    while true {
        let n = chunk.withUnsafeMutableBytes { recv(s, $0.baseAddress, $0.count, 0) }
        if n <= 0 { break }
        data += chunk[0..<n]
    }
    close(s)
    guard let headEnd = data.firstRange(of: [13, 10, 13, 10])?.lowerBound else { fail("\(method) \(path): no response head") }
    let lines = String(decoding: data[..<headEnd], as: UTF8.self).split(separator: "\r\n")
    let statusParts = lines.first?.split(separator: " ") ?? []
    guard statusParts.count >= 2, let status = Int(statusParts[1]) else { fail("\(method) \(path): bad status line") }
    var length = data.count - headEnd - 4
    for line in lines.dropFirst() {
        let kv = line.split(separator: ":", maxSplits: 1)
        if kv.count == 2, kv[0].lowercased() == "content-length", let n = Int(kv[1].trimmingCharacters(in: .whitespaces)) {
            length = min(n, length)
        }
    }
    return (status, Array(data[(headEnd + 4)..<(headEnd + 4 + length)]))
}

// MARK: - Reading the widgets back (accessibility tree and the list's NSTableView)

/// The value of an NSAccessibility method (e.g. "accessibilityRole") of an accessibility element,
/// or nil if the element does not implement it.
@MainActor
func axAttribute(_ element: Any, _ key: String) -> Any? {
    guard let object = element as? NSObject, object.responds(to: Selector(key)) else { return nil }
    return object.value(forKey: key)
}

/// Every element below `element` that has an accessibility identifier, by identifier.
@MainActor
func axIdentified(in element: Any, into found: inout [String: Any]) {
    for child in axAttribute(element, "accessibilityChildren") as? [Any] ?? [] {
        if let id = axAttribute(child, "accessibilityIdentifier") as? String, !id.isEmpty, found[id] == nil { found[id] = child }
        axIdentified(in: child, into: &found)
    }
}

/// The value of the first static text in the accessibility tree below `element`, depth first.
@MainActor
func axStaticText(in element: Any) -> String? {
    for child in axAttribute(element, "accessibilityChildren") as? [Any] ?? [] {
        if axAttribute(child, "accessibilityRole") as? String == NSAccessibility.Role.staticText.rawValue {
            return axAttribute(child, "accessibilityValue") as? String
        }
        if let text = axStaticText(in: child) { return text }
    }
    return nil
}

/// The NSTableView that backs the SwiftUI List, found in the window's view hierarchy.
@MainActor
func findTable(in view: NSView) -> NSTableView? {
    if let table = view as? NSTableView { return table }
    for subview in view.subviews {
        if let table = findTable(in: subview) { return table }
    }
    return nil
}

/// One main-actor hop: lets the run loop turn once, so SwiftUI applies pending model changes.
@MainActor
func hop() async {
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
        DispatchQueue.main.async { done.resume() }
    }
}

// MARK: - The window

@MainActor @Observable
final class FormModel {
    var rows: [String] = []
    var selection: Int?
    var idText = ""
    var name = ""
    var email = ""
    var phone = ""
    var creditLimit = ""
    var notes = ""
    var active = false
    @ObservationIgnored var save: () -> Void = {}
}

struct ContentView: View {
    @Bindable var model: FormModel
    let onShown: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollViewReader { proxy in
                List(model.rows.indices, id: \.self, selection: $model.selection) { index in
                    Text(model.rows[index])
                }
                .onChange(of: model.selection) { _, row in
                    if let row { proxy.scrollTo(row) }
                }
            }
            .frame(width: 300)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Id")
                    Text(model.idText).accessibilityIdentifier("form.id")
                }
                GridRow {
                    Text("Name")
                    TextField("", text: $model.name).accessibilityIdentifier("form.name")
                }
                GridRow {
                    Text("Email")
                    TextField("", text: $model.email).accessibilityIdentifier("form.email")
                }
                GridRow {
                    Text("Phone")
                    TextField("", text: $model.phone).accessibilityIdentifier("form.phone")
                }
                GridRow {
                    Text("Credit limit")
                    TextField("", text: $model.creditLimit).accessibilityIdentifier("form.credit_limit")
                }
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Toggle("Active", isOn: $model.active).toggleStyle(.checkbox).accessibilityIdentifier("form.active")
                }
                GridRow(alignment: .top) {
                    Text("Notes")
                    TextEditor(text: $model.notes).frame(height: 200).accessibilityIdentifier("form.notes")
                }
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Button("Save") { model.save() }
                }
            }
            .padding(16)
        }
        .frame(width: 800, height: 600, alignment: .topLeading)
        .onAppear {
            DispatchQueue.main.async { onShown() }     // after SwiftUI's first update has finished
        }
    }
}

/// The program: the scripted flow, run once the window is shown.
@MainActor
final class Script {
    let model = FormModel()
    let port: UInt16
    let editA: [String: Any], editB: [String: Any]
    let a: Int, b: Int
    var customers: [Customer] = []
    var window: NSWindow!
    var table: NSTableView!
    var base: String { "http://127.0.0.1:\(port)" }

    init() {
        let args = CommandLine.arguments
        guard args.count >= 3, let port = UInt16(args[1]) else { fail("usage: biz-desktop port edits-path") }
        guard let editsData = FileManager.default.contents(atPath: args[2]),
              let edits = (try? JSONSerialization.jsonObject(with: editsData)) as? [String: Any],
              let editA = edits["a"] as? [String: Any], let editB = edits["b"] as? [String: Any],
              let a = editA["id"] as? Int, let b = editB["id"] as? Int else { fail("cannot read the edits file \(args[2])") }
        (self.port, self.editA, self.editB, self.a, self.b) = (port, editA, editB, a, b)

        // 1. Load the customers (HTTP client API) before the window opens, as the other rows do.
        let done = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable { var result: (Int, Data) = (0, Data()) }
        let box = Box()
        let url = URL(string: "http://127.0.0.1:\(port)/customers")!
        Task.detached {
            box.result = await fetch(URLRequest(url: url))
            done.signal()
        }
        done.wait()
        guard box.result.0 == 200, let customers = try? JSONDecoder().decode(CustomerFile.self, from: box.result.1).customers else {
            fail("GET /customers: status \(box.result.0) or not the customers JSON")
        }
        self.customers = customers
        model.rows = customers.map { "\($0.id) \($0.name)" }
        model.save = { [unowned self] in
            guard let row = self.model.selection else { return }
            let v = self.read()
            if validate(v).isEmpty { Task { _ = await self.saveWithURLSession(row + 1, v) } }
        }
    }

    func start() {
        Task { await run() }
    }

    // MARK: widgets

    /// The form widgets, found by their accessibility identifiers.
    func widgets() -> [String: Any] {
        var found: [String: Any] = [:]
        axIdentified(in: window.contentView as Any, into: &found)
        return found
    }

    func value(_ widgets: [String: Any], _ id: String) -> Any? {
        widgets[id].flatMap { axAttribute($0, "accessibilityValue") }
    }

    static let formIds = ["form.id", "form.name", "form.email", "form.phone", "form.credit_limit", "form.active", "form.notes"]

    /// The id label and the six values, read back from the widgets.
    func readAll() -> (String, Values) {
        let w = widgets()
        func text(_ id: String) -> String { value(w, id) as? String ?? "" }
        var v = Values()
        v.name = text("form.name")
        v.email = text("form.email")
        v.phone = text("form.phone")
        v.creditLimit = text("form.credit_limit")
        v.notes = text("form.notes")
        let state = value(w, "form.active")
        v.active = (state as? NSNumber)?.boolValue ?? ((state as? String) == "1")
        let id = text("form.id").isEmpty ? (w["form.id"].flatMap { axAttribute($0, "accessibilityLabel") } as? String ?? "") : text("form.id")
        return (id, v)
    }

    func read() -> Values { readAll().1 }

    /// Waits (main-actor hops) until the widgets show what the model holds.
    func settle() async {
        for _ in 0..<1000 {
            await hop()
            let w = widgets()
            // (An empty Text has no accessibility element, so the id label is missing until it has an id.)
            if Script.formIds.contains(where: { w[$0] == nil && !($0 == "form.id" && model.idText.isEmpty) }) { continue }
            let (id, v) = readAll()
            let m = model
            if id == m.idText && v.name == m.name && v.email == m.email && v.phone == m.phone
                && v.creditLimit == m.creditLimit && v.notes == m.notes && v.active == m.active
                && table.numberOfRows == m.rows.count && table.selectedRow == (m.selection ?? -1) {
                return
            }
        }
        var dump = ""                                      // diagnostics: the accessibility tree as found
        func walk(_ e: Any, _ depth: Int) {
            dump += String(repeating: "  ", count: depth) + "\(axAttribute(e, "accessibilityRole") ?? "-") id=\(axAttribute(e, "accessibilityIdentifier") ?? "-") value=\(axAttribute(e, "accessibilityValue") ?? "-") label=\(axAttribute(e, "accessibilityLabel") ?? "-") \(type(of: e))\n"
            if depth < 12 { for c in axAttribute(e, "accessibilityChildren") as? [Any] ?? [] { walk(c, depth + 1) } }
        }
        walk(window.contentView as Any, 0)
        FileHandle.standardError.write(dump.data(using: .utf8)!)
        fail("the widgets did not show the form values")
    }

    func item(_ row: Int) -> String {
        table.view(atColumn: 0, row: row, makeIfNecessary: true).flatMap(axStaticText(in:)) ?? ""
    }

    func fill(_ id: Int, _ c: Customer) {
        model.selection = id - 1
        model.idText = String(id)
        (model.name, model.email, model.phone, model.creditLimit, model.active, model.notes) =
            (c.name, c.email, c.phone, String(c.creditLimit), c.active, c.notes)
    }

    func set(_ fields: Any?) {
        guard let fields = fields as? [String: Any] else { fail("an edit is not an object") }
        for (key, value) in fields {
            if key == "active" {
                guard let on = value as? Bool else { fail("active is not a boolean") }
                model.active = on
                continue
            }
            guard let s = value as? String else { fail("\(key) is not a string") }
            switch key {
            case "name": model.name = s
            case "email": model.email = s
            case "phone": model.phone = s
            case "credit_limit": model.creditLimit = s
            case "notes": model.notes = s
            default: fail("unknown field \(key)")
            }
        }
    }

    func saveWithURLSession(_ id: Int, _ v: Values) async -> Int {
        var put = URLRequest(url: URL(string: "\(base)/customers/\(id)")!)
        put.httpMethod = "PUT"
        put.setValue("application/json", forHTTPHeaderField: "Content-Type")
        put.httpBody = Data(v.putBody(id: id))
        return await fetch(put).0
    }

    // MARK: the scripted flow

    func run() async {
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "customers" }),
              let table = window.contentView.flatMap(findTable(in:))
        else { fail("the Customers window was not created") }
        (self.window, self.table) = (window, table)
        window.display()                                   // first paint, as in ui-window
        window.displayIfNeeded()
        // Ask SwiftUI for its accessibility tree, as an assistive client would (see ui-window.swift).
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        await settle()

        // 3. Customer A (HTTP client API).
        guard (1...customers.count).contains(a), (1...customers.count).contains(b) else { fail("edit ids out of range") }
        fill(a, customers[a - 1])
        set(editA["invalid"])
        await settle()
        let aErrors = validate(read())
        if aErrors.isEmpty { fail("customer A: the invalid edit passed validation") }
        set(editA["valid"])
        await settle()
        let va = read()
        if !validate(va).isEmpty { fail("customer A: the valid edit was rejected") }
        let aStatus = await saveWithURLSession(a, va)
        model.rows[a - 1] = "\(a) \(va.name)"

        // 4. Customer B (raw socket).
        model.selection = b - 1
        let (getStatus, record) = rawExchange(port: port, "GET", "/customers/\(b)")
        guard getStatus == 200, let customerB = try? JSONDecoder().decode(Customer.self, from: Data(record)) else {
            fail("GET /customers/\(b): status \(getStatus) or not a record")
        }
        fill(b, customerB)
        set(editB["valid"])
        await settle()
        let vb = read()
        if !validate(vb).isEmpty { fail("customer B: the valid edit was rejected") }
        let (bStatus, _) = rawExchange(port: port, "PUT", "/customers/\(b)", body: vb.putBody(id: b))
        model.rows[b - 1] = "\(b) \(vb.name)"
        await settle()
        window.displayIfNeeded()

        // 5. Read everything back from the widgets.
        let (idText, form) = readAll()
        let out = """
            window=\(esc(window.title))
            customers=\(table.numberOfRows)
            a.id=\(a)
            a.errors=\(aErrors.joined(separator: ","))
            a.status=\(aStatus)
            b.id=\(b)
            b.status=\(bStatus)
            list.a=\(esc(item(a - 1)))
            list.b=\(esc(item(b - 1)))
            form.id=\(esc(idText))
            form.name=\(esc(form.name))
            form.email=\(esc(form.email))
            form.phone=\(esc(form.phone))
            form.credit_limit=\(esc(form.creditLimit))
            form.active=\(form.active)
            form.notes=\(esc(form.notes))

            """
        FileHandle.standardOutput.write(out.data(using: .utf8)!)      // unbuffered: flushed now

        // 6. Close; BENCH_HOLD_MS (screenshots only) keeps the window up that long first.
        if let ms = ProcessInfo.processInfo.environment["BENCH_HOLD_MS"].flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }) {
            try? await Task.sleep(for: .milliseconds(ms))
        }
        window.close()
        NSApp.terminate(nil)                               // ends the App lifecycle; exits with status 0
    }
}

/// Gives the unbundled process the regular activation policy before the window opens.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }
}

@main
struct CustomersApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    let script: Script

    init() {
        // Keep AppKit from treating the arguments as documents to open (see ui-list.swift).
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
        script = Script()
    }

    var body: some Scene {
        Window("Customers", id: "customers") {
            ContentView(model: script.model) { script.start() }
        }
        .windowResizability(.contentSize)                  // the window's content area is 800x600
    }
}
