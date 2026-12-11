// Task: ui-list - put every line of a file into the toolkit's standard list control, select and
// scroll to the middle item, wait for the paint, read the control back and exit.
//
// Approach, per OS (one source file, selected with #if; same toolkits as ui-window):
//   * macOS - AppKit NSTableView (tier 2) inside an NSScrollView, fed by an NSTableViewDataSource,
//     which is AppKit's standard way to show a long list (rows are asked for on demand). It is a
//     view-based table: the delegate makes an NSTextField for each row that is shown. The texts
//     are read back through the table: `view(atColumn:row:makeIfNecessary:)` returns the row's
//     text field (made on demand for rows that are scrolled out of view), `numberOfRows` and
//     `selectedRow` come from the control.
//   * Windows - the Win32 LISTBOX control through the WinSDK module (tier 3). Items are added
//     with LB_ADDSTRING in a loop after LB_INITSTORAGE, with WM_SETREDRAW off; LB_SETCURSEL selects
//     and scrolls. Read back with LB_GETCOUNT / LB_GETTEXT / LB_GETCURSEL.
//   * Linux - Xlib (tier 3) has no list control at all, so the task is not implemented there
//     (writing one would be a custom widget, which the task rules out).
//
// Swift notes: the file is read with Foundation and split on "\n" (a trailing "\r" is dropped).

import Foundation

func readLines(_ path: String) -> [String] {
    guard let data = FileManager.default.contents(atPath: path) else {
        FileHandle.standardError.write("cannot read \(path)\n".data(using: .utf8)!)
        exit(1)
    }
    var lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
    if lines.last?.isEmpty == true { lines.removeLast() }
    return lines.map { $0.hasSuffix("\r") ? String($0.dropLast()) : String($0) }
}

guard CommandLine.arguments.count >= 2 else {
    FileHandle.standardError.write("usage: ui-list list-path\n".data(using: .utf8)!)
    exit(1)
}
let items = readLines(CommandLine.arguments[1])

/// BENCH_HOLD_MS exists only for screenshots: milliseconds to keep the window up after printing.
let holdMs = ProcessInfo.processInfo.environment["BENCH_HOLD_MS"].flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }

#if os(Windows)
import WinSDK

func wide(_ s: String) -> [WCHAR] { Array(s.utf16) + [0] }

var paintCount = 0

let windowProc: WNDPROC = { hwnd, message, wParam, lParam in
    if message == UINT(WM_PAINT) {
        var ps = PAINTSTRUCT()
        BeginPaint(hwnd, &ps)
        EndPaint(hwnd, &ps)
        paintCount += 1
        return 0
    }
    return DefWindowProcW(hwnd, message, wParam, lParam)
}

let instance = GetModuleHandleW(nil)
let className = wide("BenchList")
var windowClass = WNDCLASSEXW()
windowClass.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
windowClass.lpfnWndProc = windowProc
windowClass.hInstance = instance
windowClass.hCursor = LoadCursorW(nil, UnsafePointer(bitPattern: 32512))      // IDC_ARROW
windowClass.hbrBackground = HBRUSH(bitPattern: Int(COLOR_BTNFACE + 1))
className.withUnsafeBufferPointer { windowClass.lpszClassName = $0.baseAddress }
guard RegisterClassExW(&windowClass) != 0 else { fatalError("RegisterClassExW failed") }

let style = DWORD(WS_OVERLAPPEDWINDOW)
var frame = RECT(left: 0, top: 0, right: 480, bottom: 640)
AdjustWindowRect(&frame, style, false)
let window = CreateWindowExW(0, className, wide("Bench List"), style, CW_USEDEFAULT, CW_USEDEFAULT,
                             frame.right - frame.left, frame.bottom - frame.top, nil, nil, instance, nil)
let listStyle = DWORD(WS_CHILD | WS_VISIBLE | WS_VSCROLL | WS_BORDER) | DWORD(LBS_NOTIFY | LBS_NOINTEGRALHEIGHT)
let list = CreateWindowExW(0, wide("LISTBOX"), nil, listStyle, 0, 0, 480, 640, window, nil, instance, nil)
guard window != nil, list != nil else { fatalError("CreateWindowExW failed") }

// Bulk insert: reserve storage, switch redrawing off, add the strings, switch it back on.
let totalChars = items.reduce(0) { $0 + $1.utf16.count + 1 }
SendMessageW(list, UINT(LB_INITSTORAGE), WPARAM(items.count), LPARAM(totalChars * MemoryLayout<WCHAR>.size))
SendMessageW(list, UINT(WM_SETREDRAW), 0, 0)
for item in items {
    wide(item).withUnsafeBufferPointer { text in
        _ = SendMessageW(list, UINT(LB_ADDSTRING), 0, LPARAM(Int(bitPattern: text.baseAddress)))
    }
}
SendMessageW(list, UINT(WM_SETREDRAW), 1, 0)
SendMessageW(list, UINT(LB_SETCURSEL), WPARAM(items.count / 2), 0)     // selects and scrolls into view

ShowWindow(window, SW_SHOW)
UpdateWindow(window)
var message = MSG()
while PeekMessageW(&message, nil, 0, 0, UINT(PM_REMOVE)) {
    TranslateMessage(&message)
    DispatchMessageW(&message)
}
guard paintCount > 0 else { fatalError("the window was not painted") }

func itemText(_ index: Int) -> String {
    let length = Int(SendMessageW(list, UINT(LB_GETTEXTLEN), WPARAM(index), 0))
    guard length >= 0 else { return "" }
    var buffer = [WCHAR](repeating: 0, count: length + 1)
    let copied = buffer.withUnsafeMutableBufferPointer { text in
        Int(SendMessageW(list, UINT(LB_GETTEXT), WPARAM(index), LPARAM(Int(bitPattern: text.baseAddress))))
    }
    return String(decoding: buffer[..<max(copied, 0)], as: UTF16.self)
}

let count = Int(SendMessageW(list, UINT(LB_GETCOUNT), 0, 0))
let selected = Int(SendMessageW(list, UINT(LB_GETCURSEL), 0, 0))
print("items=\(count)")
print("first=\(itemText(0))")
print("last=\(itemText(count - 1))")
print("selected=\(itemText(selected))")

if let holdMs {                            // screenshots only: keep the message loop running
    fflush(nil)
    SetTimer(window, 1, UINT(holdMs), nil)
    while GetMessageW(&message, nil, 0, 0) && !(message.message == UINT(WM_TIMER) && message.hwnd == window) {
        TranslateMessage(&message)
        DispatchMessageW(&message)
    }
    KillTimer(window, 1)
}
DestroyWindow(window)
UnregisterClassW(className, instance)

#elseif canImport(AppKit)
import AppKit

/// Serves the lines to the table on demand: AppKit's standard model for long lists.
final class LinesDataSource: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let lines: [String]
    init(lines: [String]) { self.lines = lines }

    func numberOfRows(in tableView: NSTableView) -> Int { lines.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("line")
        let field = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField
            ?? NSTextField(labelWithString: "")
        field.identifier = identifier                    // lets the table reuse the field for other rows
        field.stringValue = lines[row]
        return field
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)

    let window = NSWindow(contentRect: NSRect(x: 200, y: 100, width: 480, height: 640),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.title = "Bench List"

    let table = NSTableView()
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("line"))
    column.width = 440
    table.addTableColumn(column)
    table.headerView = nil
    let source = LinesDataSource(lines: items)
    table.dataSource = source
    table.delegate = source
    let scroll = NSScrollView(frame: window.contentView!.bounds)
    scroll.autoresizingMask = [.width, .height]
    scroll.hasVerticalScroller = true
    scroll.documentView = table
    window.contentView!.addSubview(scroll)

    table.reloadData()
    let middle = items.count / 2
    table.selectRowIndexes(IndexSet(integer: middle), byExtendingSelection: false)
    table.scrollRowToVisible(middle)

    window.makeKeyAndOrderFront(nil)
    window.display()
    window.displayIfNeeded()

    func text(_ row: Int) -> String {
        (table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTextField)?.stringValue ?? ""
    }
    let count = table.numberOfRows
    print("items=\(count)")
    print("first=\(text(0))")
    print("last=\(text(count - 1))")
    print("selected=\(text(table.selectedRow))")

    if let holdMs {                        // screenshots only: keep the event loop running
        fflush(nil)
        let until = Date(timeIntervalSinceNow: Double(holdMs) / 1000)
        while let event = app.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) {
            app.sendEvent(event)
        }
    }
    window.close()
    withExtendedLifetime(source) {}
}

#else
FileHandle.standardError.write("ui-list: no standard list control on this platform\n".data(using: .utf8)!)
exit(1)
#endif
