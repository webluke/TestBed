// Task: biz-desktop - customer records desktop client: load the records over HTTP, show them in a
// list, edit one in a form, validate, save it back (customer A through the HTTP client API,
// customer B through a hand-written HTTP/1.1 exchange on a TCP socket).
//
// HTTP (third-party variant net-alamofire): Alamofire (`AF.request`, on URLSession underneath)
// for the list load and customer A, made synchronous with a DispatchSemaphore (the program has
// nothing else to do while it waits; the response handler runs on a global queue, because the main
// thread is the one waiting). Everything else is the std row's code, unchanged. Customer B goes over the OS socket API through the same thin layer as the http task
// (Winsock / POSIX sockets) with `Connection: close` requests, read until the server closes.
// JSON: JSONDecoder (Codable) for the records, JSONSerialization for the edits file; the PUT body
// is written by hand so that its fields are in the required order (JSONEncoder does not promise
// an order).
//
// GUI, per OS (one source file, selected with #if; same toolkits as ui-list):
//   * macOS - AppKit (tier 2): a view-based NSTableView with a data source in an NSScrollView for
//     the list, NSTextFields, an NSButton check box, an NSTextView for the notes and a Save
//     NSButton. Item texts are read back from the table's row views; a changed row is reloaded with
//     reloadData(forRowIndexes:columnIndexes:).
//   * Windows - Win32 through the WinSDK module (tier 3): LISTBOX, STATIC, single-line EDITs
//     (ES_AUTOHSCROLL), an auto check box, a multi-line EDIT (it uses "\r\n", converted both ways)
//     and a push button. A list box has no "set item text", so a changed item is deleted and
//     inserted again.
//   * Linux - not implemented: Xlib, the only toolkit-free option, has no list control or any
//     other widget (as in ui-list).
//
// Validation counts names in Unicode code points (`unicodeScalars.count`), not Swift Characters.

import Alamofire
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if os(Windows)
import WinSDK
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

// MARK: - Thin platform layer over the socket API (as in the http task)

#if os(Windows)
typealias Socket = SOCKET
let invalidSocket: Socket = ~SOCKET(0)

func startNetworking() {
    var wsa = WSADATA()
    precondition(WSAStartup(0x0202, &wsa) == 0, "WSAStartup failed")   // Winsock 2.2
}

func closeSocket(_ s: Socket) {
    shutdown(s, Int32(SD_SEND))
    closesocket(s)
}

func receive(_ s: Socket, _ buffer: UnsafeMutableRawBufferPointer) -> Int {
    Int(recv(s, buffer.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(buffer.count), 0))
}

func sendSome(_ s: Socket, _ buffer: UnsafeRawBufferPointer) -> Int {
    Int(send(s, buffer.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(buffer.count), 0))
}

func loopbackAddress(port: UInt16) -> sockaddr_in {
    var addr = sockaddr_in()
    addr.sin_family = ADDRESS_FAMILY(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr.S_un.S_addr = UInt32(0x7F00_0001).bigEndian       // 127.0.0.1
    return addr
}
#else
typealias Socket = Int32
let invalidSocket: Socket = -1

func startNetworking() {
    signal(SIGPIPE, SIG_IGN)     // a client hanging up early must not kill the server
}

func closeSocket(_ s: Socket) {
    shutdown(s, Int32(SHUT_WR))
    close(s)
}

func receive(_ s: Socket, _ buffer: UnsafeMutableRawBufferPointer) -> Int {
    recv(s, buffer.baseAddress, buffer.count, 0)
}

func sendSome(_ s: Socket, _ buffer: UnsafeRawBufferPointer) -> Int {
    send(s, buffer.baseAddress, buffer.count, 0)
}

func loopbackAddress(port: UInt16) -> sockaddr_in {
    var addr = sockaddr_in()
    #if canImport(Darwin)
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    #endif
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian            // 127.0.0.1
    return addr
}
#endif

#if canImport(Glibc) || canImport(Musl)
let streamType = Int32(SOCK_STREAM.rawValue)     // an enum on glibc/musl
#else
let streamType = Int32(SOCK_STREAM)
#endif

/// Creates a listening TCP socket bound to 127.0.0.1:port.
func listenOn(port: UInt16) -> Socket {
    let s = socket(AF_INET, streamType, 0)
    precondition(s != invalidSocket, "socket() failed")
    #if !os(Windows)
    var one: Int32 = 1           // allow quick restarts on the same port (POSIX semantics only)
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
    #endif
    var addr = loopbackAddress(port: port)
    let bound = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(s, $0, .init(MemoryLayout<sockaddr_in>.size))
        }
    }
    precondition(bound == 0, "bind() to port \(port) failed")
    precondition(listen(s, 128) == 0, "listen() failed")
    return s
}

/// Writes every byte, looping over partial sends; false if the peer has gone away.
@discardableResult
func sendAll(_ s: Socket, _ bytes: [UInt8]) -> Bool {
    bytes.withUnsafeBytes { buffer in
        var offset = 0
        while offset < buffer.count {
            let n = sendSome(s, UnsafeRawBufferPointer(rebasing: buffer[offset...]))
            if n <= 0 { return false }
            offset += n
        }
        return true
    }
}

// MARK: - Records, values and validation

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

    init() {}

    init(_ c: Customer) {
        (name, email, phone, creditLimit, active, notes) = (c.name, c.email, c.phone, String(c.creditLimit), c.active, c.notes)
    }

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

/// One request through Alamofire, waited for: (status, body).
func fetch(_ request: URLRequest) -> (Int, Data) {
    final class Result: @unchecked Sendable { var status = 0, body = Data(), error: Error? = nil }
    let result = Result()
    let done = DispatchSemaphore(value: 0)
    AF.request(request).response(queue: .global()) { response in
        result.status = response.response?.statusCode ?? 0
        result.body = response.data ?? Data()
        result.error = response.error
        done.signal()
    }
    done.wait()
    if let error = result.error { fail("\(request.httpMethod ?? "GET") \(request.url!): \(error)") }
    return (result.status, result.body)
}

/// One hand-written HTTP/1.1 exchange on a new TCP connection (`Connection: close`).
func rawExchange(port: UInt16, _ method: String, _ path: String, body: [UInt8]? = nil) -> (Int, [UInt8]) {
    let s = socket(AF_INET, streamType, 0)
    guard s != invalidSocket else { fail("socket() failed") }
    var addr = loopbackAddress(port: port)
    let connected = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, .init(MemoryLayout<sockaddr_in>.size)) }
    }
    guard connected == 0 else { fail("cannot connect to port \(port)") }
    var head = "\(method) \(path) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n"
    if let body { head += "Content-Type: application/json\r\nContent-Length: \(body.count)\r\n" }
    head += "Connection: close\r\n\r\n"
    sendAll(s, Array(head.utf8) + (body ?? []))

    var data: [UInt8] = []
    var chunk = [UInt8](repeating: 0, count: 16384)
    while true {
        let n = chunk.withUnsafeMutableBytes { receive(s, $0) }
        if n <= 0 { break }
        data += chunk[0..<n]
    }
    closeSocket(s)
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

/// BENCH_HOLD_MS exists only for screenshots: how long to keep the window up after printing.
let holdMs: Int? = ProcessInfo.processInfo.environment["BENCH_HOLD_MS"].flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }

// MARK: - Windows: Win32 controls

#if os(Windows)
func wide(_ s: String) -> [WCHAR] { Array(s.utf16) + [0] }

func windowText(_ hwnd: HWND?) -> String {
    let length = GetWindowTextLengthW(hwnd)
    var buffer = [WCHAR](repeating: 0, count: Int(length) + 1)
    let copied = GetWindowTextW(hwnd, &buffer, Int32(buffer.count))
    return String(decoding: buffer[..<Int(copied)], as: UTF16.self)
}

func setText(_ hwnd: HWND?, _ s: String) { SetWindowTextW(hwnd, wide(s)) }

@discardableResult
func send<M: BinaryInteger>(_ hwnd: HWND?, _ message: M, _ wParam: Int = 0, _ lParam: Int = 0) -> Int {
    Int(SendMessageW(hwnd, UINT(message), WPARAM(UInt(bitPattern: wParam)), LPARAM(lParam)))
}

/// Handles the messages waiting in the queue (paints included).
func pumpMessages() {
    var message = MSG()
    while PeekMessageW(&message, nil, 0, 0, UINT(PM_REMOVE)) {
        TranslateMessage(&message)
        DispatchMessageW(&message)
    }
}

/// Set by the window procedure (a C function pointer, so it cannot capture).
enum Paint { static var painted = false }

let windowProc: WNDPROC = { hwnd, message, wParam, lParam in
    if message == UINT(WM_PAINT) { Paint.painted = true }
    return DefWindowProcW(hwnd, message, wParam, lParam)
}

final class UI {
    let instance = GetModuleHandleW(nil)
    let className = wide("BenchCustomers")
    var window: HWND? = nil
    var list: HWND? = nil, idLabel: HWND? = nil, name: HWND? = nil, email: HWND? = nil, phone: HWND? = nil
    var credit: HWND? = nil, notes: HWND? = nil, active: HWND? = nil

    /// Creates the "Customers" window (800x600 client area) with the list and the form.
    init(items: [String]) {
        var windowClass = WNDCLASSEXW()
        windowClass.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
        windowClass.lpfnWndProc = windowProc
        windowClass.hInstance = instance
        windowClass.hCursor = LoadCursorW(nil, UnsafePointer(bitPattern: 32512))      // IDC_ARROW
        windowClass.hbrBackground = HBRUSH(bitPattern: Int(COLOR_WINDOW + 1))
        className.withUnsafeBufferPointer { windowClass.lpszClassName = $0.baseAddress }
        guard RegisterClassExW(&windowClass) != 0 else { fail("RegisterClassExW failed") }

        let style = DWORD(WS_OVERLAPPEDWINDOW)
        var frame = RECT(left: 0, top: 0, right: 800, bottom: 600)
        AdjustWindowRect(&frame, style, false)
        window = CreateWindowExW(0, className, wide("Customers"), style, CW_USEDEFAULT, CW_USEDEFAULT,
                                 frame.right - frame.left, frame.bottom - frame.top, nil, nil, instance, nil)
        guard window != nil else { fail("CreateWindowExW failed") }
        func child<S: BinaryInteger>(_ cls: String, _ text: String, _ style: S, _ x: Int32, _ y: Int32, _ w: Int32, _ h: Int32) -> HWND? {
            let hwnd = CreateWindowExW(0, wide(cls), wide(text), DWORD(WS_CHILD | WS_VISIBLE) | DWORD(truncatingIfNeeded: style),
                                       x, y, w, h, window, nil, instance, nil)
            if hwnd == nil { fail("CreateWindowExW(\(cls)) failed") }
            return hwnd
        }
        list = child("LISTBOX", "", WS_BORDER | WS_VSCROLL | LBS_NOTIFY | LBS_NOINTEGRALHEIGHT, 10, 10, 300, 580)
        for (i, label) in ["Id", "Name", "Email", "Phone", "Credit limit", "Notes"].enumerated() {
            _ = child("STATIC", label, 0, 330, 14 + Int32(i) * 36, 100, 20)
        }
        let edit = WS_BORDER | WS_TABSTOP | ES_AUTOHSCROLL
        idLabel = child("STATIC", "", 0, 440, 14, 200, 20)
        name = child("EDIT", "", edit, 440, 46, 340, 24)
        email = child("EDIT", "", edit, 440, 82, 340, 24)
        phone = child("EDIT", "", edit, 440, 118, 340, 24)
        credit = child("EDIT", "", edit, 440, 154, 340, 24)
        notes = child("EDIT", "", WS_BORDER | WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN, 440, 190, 340, 200)
        active = child("BUTTON", "Active", WS_TABSTOP | BS_AUTOCHECKBOX, 440, 400, 200, 24)
        _ = child("BUTTON", "Save", WS_TABSTOP | BS_PUSHBUTTON, 440, 440, 100, 32)

        // Bulk load: no redraw until the end.
        let total = items.reduce(0) { $0 + $1.utf16.count + 1 }
        send(list, WM_SETREDRAW, 0)
        send(list, LB_INITSTORAGE, items.count, total * MemoryLayout<WCHAR>.size)
        for item in items {
            wide(item).withUnsafeBufferPointer { _ = send(list, LB_ADDSTRING, 0, Int(bitPattern: $0.baseAddress)) }
        }
        send(list, WM_SETREDRAW, 1)
    }

    /// Shows the window and waits until it has been painted.
    func show() {
        ShowWindow(window, SW_SHOW)
        UpdateWindow(window)
        RedrawWindow(window, nil, nil, UINT(RDW_INVALIDATE | RDW_UPDATENOW | RDW_ALLCHILDREN))
        pumpMessages()
        guard Paint.painted else { fail("the window was not painted") }
    }

    func select(_ index: Int) { send(list, LB_SETCURSEL, index) }
    func setIdLabel(_ s: String) { setText(idLabel, s) }
    func setName(_ s: String) { setText(name, s) }
    func setEmail(_ s: String) { setText(email, s) }
    func setPhone(_ s: String) { setText(phone, s) }
    func setCredit(_ s: String) { setText(credit, s) }
    func setActive(_ on: Bool) { send(active, BM_SETCHECK, on ? 1 : 0) }
    /// The multi-line edit uses "\r\n" line breaks.
    func setNotes(_ s: String) { setText(notes, s.replacingOccurrences(of: "\n", with: "\r\n")) }

    /// The six values, read back from the widgets.
    func read() -> Values {
        var v = Values()
        v.name = windowText(name)
        v.email = windowText(email)
        v.phone = windowText(phone)
        v.creditLimit = windowText(credit)
        v.active = send(active, BM_GETCHECK) == 1
        v.notes = windowText(notes).replacingOccurrences(of: "\r\n", with: "\n")
        return v
    }

    /// Replaces the text of list item `i` (a list box has no "set text": delete + insert).
    func setItem(_ i: Int, _ s: String) {
        send(list, LB_DELETESTRING, i)
        wide(s).withUnsafeBufferPointer { _ = send(list, LB_INSERTSTRING, i, Int(bitPattern: $0.baseAddress)) }
        send(list, LB_SETCURSEL, i)
    }

    func item(_ i: Int) -> String {
        let length = max(send(list, LB_GETTEXTLEN, i), 0)
        var buffer = [WCHAR](repeating: 0, count: length + 1)
        let copied = buffer.withUnsafeMutableBufferPointer { send(list, LB_GETTEXT, i, Int(bitPattern: $0.baseAddress)) }
        return String(decoding: buffer[..<max(copied, 0)], as: UTF16.self)
    }

    var count: Int { send(list, LB_GETCOUNT) }
    var title: String { windowText(window) }
    var idText: String { windowText(idLabel) }
    func settle() { pumpMessages() }

    /// Screenshots only: keeps the window up with the message loop running for `ms`.
    func hold(_ ms: Int) {
        SetTimer(window, 1, UINT(ms), nil)
        var message = MSG()
        while GetMessageW(&message, nil, 0, 0) && !(message.message == UINT(WM_TIMER) && message.hwnd == window) {
            TranslateMessage(&message)
            DispatchMessageW(&message)
        }
        KillTimer(window, 1)
    }

    func close() {
        DestroyWindow(window)                // also destroys the child controls
        pumpMessages()
        UnregisterClassW(className, instance)
    }
}

// MARK: - macOS: AppKit

#elseif canImport(AppKit)
import AppKit

@MainActor
final class UI: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    var items: [String]
    let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 800, height: 600),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    let table = NSTableView()
    let idLabel = NSTextField(labelWithString: "")
    let name = NSTextField(string: ""), email = NSTextField(string: ""), phone = NSTextField(string: "")
    let credit = NSTextField(string: "")
    let active = NSButton(checkboxWithTitle: "Active", target: nil, action: nil)
    let notes = NSTextView(frame: NSRect(x: 0, y: 0, width: 340, height: 200))

    /// Creates the "Customers" window (800x600 content) with the list and the form.
    init(items: [String]) {
        self.items = items
        super.init()
        window.isReleasedWhenClosed = false
        window.title = "Customers"
        let content = window.contentView!
        /// A frame given from the top-left, as the layout is written.
        func frame(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: x, y: 600 - y - h, width: w, height: h) }

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        column.width = 280
        table.addTableColumn(column)
        table.headerView = nil
        table.dataSource = self
        table.delegate = self
        let listScroll = NSScrollView(frame: frame(10, 10, 300, 580))
        listScroll.hasVerticalScroller = true
        listScroll.documentView = table
        content.addSubview(listScroll)

        for (i, label) in ["Id", "Name", "Email", "Phone", "Credit limit", "Notes"].enumerated() {
            let l = NSTextField(labelWithString: label)
            l.frame = frame(330, 14 + CGFloat(i) * 36, 100, 20)
            content.addSubview(l)
        }
        idLabel.frame = frame(440, 14, 200, 20)
        name.frame = frame(440, 46, 340, 24)
        email.frame = frame(440, 82, 340, 24)
        phone.frame = frame(440, 118, 340, 24)
        credit.frame = frame(440, 154, 340, 24)
        let notesScroll = NSScrollView(frame: frame(440, 190, 340, 200))
        notesScroll.hasVerticalScroller = true
        notesScroll.borderType = .bezelBorder
        notesScroll.documentView = notes
        active.frame = frame(440, 400, 200, 24)
        let save = NSButton(title: "Save", target: nil, action: nil)
        save.frame = frame(440, 440, 100, 32)
        for v in [idLabel, name, email, phone, credit, notesScroll, active, save] as [NSView] { content.addSubview(v) }
        table.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("item")
        let field = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField ?? NSTextField(labelWithString: "")
        field.identifier = identifier
        field.stringValue = items[row]
        return field
    }

    /// Shows the window and waits until it has been painted.
    func show() {
        NSApplication.shared.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        window.display()
    }

    func select(_ index: Int) {
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        table.scrollRowToVisible(index)
    }
    func setIdLabel(_ s: String) { idLabel.stringValue = s }
    func setName(_ s: String) { name.stringValue = s }
    func setEmail(_ s: String) { email.stringValue = s }
    func setPhone(_ s: String) { phone.stringValue = s }
    func setCredit(_ s: String) { credit.stringValue = s }
    func setActive(_ on: Bool) { active.state = on ? .on : .off }
    func setNotes(_ s: String) { notes.string = s }

    /// The six values, read back from the widgets.
    func read() -> Values {
        var v = Values()
        v.name = name.stringValue
        v.email = email.stringValue
        v.phone = phone.stringValue
        v.creditLimit = credit.stringValue
        v.active = active.state == .on
        v.notes = notes.string
        return v
    }

    func setItem(_ i: Int, _ s: String) {
        items[i] = s
        table.reloadData(forRowIndexes: IndexSet(integer: i), columnIndexes: IndexSet(integer: 0))
    }

    /// The text of row `i` as the table shows it (the row's view is made if it is scrolled away).
    func item(_ i: Int) -> String {
        (table.view(atColumn: 0, row: i, makeIfNecessary: true) as? NSTextField)?.stringValue ?? ""
    }

    var count: Int { table.numberOfRows }
    var title: String { window.title }
    var idText: String { idLabel.stringValue }
    func settle() { window.displayIfNeeded() }

    /// Screenshots only: keeps the window up with the event loop running for `ms`.
    func hold(_ ms: Int) {
        let app = NSApplication.shared
        let until = Date(timeIntervalSinceNow: Double(ms) / 1000)
        while let event = app.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) {
            app.sendEvent(event)
        }
    }

    func close() { window.close() }
}
#endif

// MARK: - The program

#if os(Windows) || canImport(AppKit)
@MainActor
func runApp() {
    let args = CommandLine.arguments
    guard args.count >= 3, let port = UInt16(args[1]) else { fail("usage: biz-desktop port edits-path") }
    guard let editsData = FileManager.default.contents(atPath: args[2]),
          let edits = (try? JSONSerialization.jsonObject(with: editsData)) as? [String: Any],
          let editA = edits["a"] as? [String: Any], let editB = edits["b"] as? [String: Any],
          let a = editA["id"] as? Int, let b = editB["id"] as? Int else { fail("cannot read the edits file \(args[2])") }
    startNetworking()
    let base = "http://127.0.0.1:\(port)"

    // 1. Load the customers (HTTP client API).
    let (status, body) = fetch(URLRequest(url: URL(string: "\(base)/customers")!))
    guard status == 200, let customers = try? JSONDecoder().decode(CustomerFile.self, from: body).customers else {
        fail("GET /customers: status \(status) or not the customers JSON")
    }

    // 2. The window.
    let ui = UI(items: customers.map { "\($0.id) \($0.name)" })
    ui.show()

    func fill(_ id: Int, _ v: Values) {
        ui.select(id - 1)
        ui.setIdLabel(String(id))
        ui.setName(v.name)
        ui.setEmail(v.email)
        ui.setPhone(v.phone)
        ui.setCredit(v.creditLimit)
        ui.setActive(v.active)
        ui.setNotes(v.notes)
    }
    func set(_ fields: Any?) {
        guard let fields = fields as? [String: Any] else { fail("an edit is not an object") }
        for (key, value) in fields {
            if key == "active" {
                guard let on = value as? Bool else { fail("active is not a boolean") }
                ui.setActive(on)
                continue
            }
            guard let s = value as? String else { fail("\(key) is not a string") }
            switch key {
            case "name": ui.setName(s)
            case "email": ui.setEmail(s)
            case "phone": ui.setPhone(s)
            case "credit_limit": ui.setCredit(s)
            case "notes": ui.setNotes(s)
            default: fail("unknown field \(key)")
            }
        }
    }

    // 3. Customer A (HTTP client API).
    guard (1...customers.count).contains(a) else { fail("customer A was not loaded") }
    fill(a, Values(customers[a - 1]))
    set(editA["invalid"])
    let aErrors = validate(ui.read())
    if aErrors.isEmpty { fail("customer A: the invalid edit passed validation") }
    set(editA["valid"])
    let va = ui.read()
    if !validate(va).isEmpty { fail("customer A: the valid edit was rejected") }
    var put = URLRequest(url: URL(string: "\(base)/customers/\(a)")!)
    put.httpMethod = "PUT"
    put.setValue("application/json", forHTTPHeaderField: "Content-Type")
    put.httpBody = Data(va.putBody(id: a))
    let (aStatus, _) = fetch(put)
    ui.setItem(a - 1, "\(a) \(va.name)")

    // 4. Customer B (raw socket).
    ui.select(b - 1)
    let (getStatus, record) = rawExchange(port: port, "GET", "/customers/\(b)")
    guard getStatus == 200, let customerB = try? JSONDecoder().decode(Customer.self, from: Data(record)) else {
        fail("GET /customers/\(b): status \(getStatus) or not a record")
    }
    fill(b, Values(customerB))
    set(editB["valid"])
    let vb = ui.read()
    if !validate(vb).isEmpty { fail("customer B: the valid edit was rejected") }
    let (bStatus, _) = rawExchange(port: port, "PUT", "/customers/\(b)", body: vb.putBody(id: b))
    ui.setItem(b - 1, "\(b) \(vb.name)")
    ui.settle()

    // 5. Read everything back from the widgets.
    let form = ui.read()
    let out = """
        window=\(esc(ui.title))
        customers=\(ui.count)
        a.id=\(a)
        a.errors=\(aErrors.joined(separator: ","))
        a.status=\(aStatus)
        b.id=\(b)
        b.status=\(bStatus)
        list.a=\(esc(ui.item(a - 1)))
        list.b=\(esc(ui.item(b - 1)))
        form.id=\(esc(ui.idText))
        form.name=\(esc(form.name))
        form.email=\(esc(form.email))
        form.phone=\(esc(form.phone))
        form.credit_limit=\(esc(form.creditLimit))
        form.active=\(form.active)
        form.notes=\(esc(form.notes))

        """
    FileHandle.standardOutput.write(out.data(using: .utf8)!)      // unbuffered: flushed now

    if let holdMs { ui.hold(holdMs) }      // screenshots only (BENCH_HOLD_MS)
    ui.close()
}

MainActor.assumeIsolated { runApp() }

#else
fail("no standard list control on this platform (Xlib has no widgets)")
#endif
