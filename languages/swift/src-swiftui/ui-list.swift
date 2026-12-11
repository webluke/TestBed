// Task: ui-list - put every line of a file into the toolkit's standard list control, select and
// scroll to the middle item, wait for the paint, read the control back and exit.
//
// Toolkit: SwiftUI (macOS only; GUI tier 2: Apple's declarative UI framework in the macOS SDK).
// The AppKit version of this task is ../src/ui-list.swift; this one has the same output. The app
// structure (a real SwiftUI App with one `Window` scene, run unbundled, regular activation policy
// set by a small delegate, window found by its scene id) is the same as in ui-window.swift here.
// One extra setting: AppKit treats unknown command-line arguments as files to open, and an app
// launched to open files does not open its initial window, so the list path argument would leave
// the program without a window. Registering NSTreatUnknownArgumentsAsOpen = NO turns that off (in
// the registration domain, which is never saved; SwiftUI does save the window frame under the scene
// id in the program's defaults domain, as it does for every Window scene).
//
// The list: SwiftUI's `List` over the line indices (each row identified by its index, which is also
// the selection value), with a selection binding. `List` is lazy: SwiftUI needs the row identities
// up front, but builds the view for a row (a `Text`) only when the list asks for it, i.e. when the
// row is about to be shown. (The `List(_: Range<Int>)` initialiser without `id:` is meant for
// literal ranges; with a computed range the compiler warns, so the identified form is used.) On macOS a `List` is
// backed by an AppKit NSTableView (an NSOutlineView subclass) that SwiftUI feeds as its data
// source, so this is the toolkit's standard way to show a long list, not a custom virtualised view.
// The selection starts at the middle row (the binding's initial value) and
// `ScrollViewReader.scrollTo(_:anchor:)` scrolls it to the centre.
//
// How the program knows the list is populated, scrolled and painted before it reports:
//   1. `.onAppear` runs while SwiftUI builds the window's view graph; one main-queue hop later that
//      first update is finished and the program calls `scrollTo` (calling it from inside onAppear
//      would re-enter the table while SwiftUI is still setting it up).
//   2. After another hop, `report` finds the NSTableView behind the list and checks that it reports
//      all N rows, has the middle row selected and has that row inside its visible rectangle. If
//      SwiftUI has not applied all of that yet, it waits one more main-queue turn and checks again
//      (in practice the first check passes).
//   3. `display()` + `displayIfNeeded()` on the window then draws it synchronously, as in the AppKit
//      version; only the rows in view exist at this point.
//
// Read-back: the item count and the selected row come from the backing table (`numberOfRows`,
// `selectedRow`), like the AppKit version. Row texts are SwiftUI `Text` views, which are values with
// no text property to ask; SwiftUI publishes them in its accessibility tree (AXStaticText, the text
// as the value), which it builds only after a client sets AXEnhancedUserInterface on the application
// (done here after the paint, see ui-window.swift). `view(atColumn:row:makeIfNecessary:)` returns the
// row's cell (SwiftUI builds rows 0 and N-1, which are scrolled out of view, on demand) and the
// text is the static text in the cell's accessibility children.
//
// Note: on macOS 26 SwiftUI's List itself logs "Application performed a reentrant operation in its
// NSTableView delegate" to stderr while it sets up the table; any List does, even with nothing else
// in the window. It is a SwiftUI message, not caused by this program.
//
// Swift notes: the file is read with Foundation and split on "\n" (a trailing "\r" is dropped).
// SwiftUI's accessibility nodes implement the NSAccessibility methods but do not declare the
// protocol, so they are queried by selector with key-value coding (`axAttribute`).

import AppKit
import SwiftUI

func readLines(_ path: String) -> [String] {
    guard let data = FileManager.default.contents(atPath: path) else {
        FileHandle.standardError.write("cannot read \(path)\n".data(using: .utf8)!)
        exit(1)
    }
    var lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
    if lines.last?.isEmpty == true { lines.removeLast() }
    return lines.map { $0.hasSuffix("\r") ? String($0.dropLast()) : String($0) }
}

/// The value of an NSAccessibility method (e.g. "accessibilityRole") of an accessibility element,
/// or nil if the element does not implement it.
@MainActor
func axAttribute(_ element: Any, _ key: String) -> Any? {
    guard let object = element as? NSObject, object.responds(to: Selector(key)) else { return nil }
    return object.value(forKey: key)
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

/// BENCH_HOLD_MS exists only for screenshots: after printing, keep the window up with the event
/// loop running for that many milliseconds (a run-loop timer), then close as usual.
@MainActor
func closeAfterHold(_ window: NSWindow) {
    guard let ms = ProcessInfo.processInfo.environment["BENCH_HOLD_MS"].flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }) else {
        window.close()
        NSApp.terminate(nil)                   // ends the App lifecycle; exits with status 0
        return
    }
    fflush(stdout)
    Timer.scheduledTimer(withTimeInterval: Double(ms) / 1000, repeats: false) { _ in
        MainActor.assumeIsolated {
            window.close()
            NSApp.terminate(nil)
        }
    }
}

struct ContentView: View {
    let lines: [String]
    @State private var selection: Int?

    init(lines: [String]) {
        self.lines = lines
        _selection = State(initialValue: lines.count / 2)
    }

    var body: some View {
        ScrollViewReader { proxy in
            List(lines.indices, id: \.self, selection: $selection) { index in
                Text(lines[index])
            }
            .onAppear {
                DispatchQueue.main.async {                 // after SwiftUI's first update
                    proxy.scrollTo(lines.count / 2, anchor: .center)
                    DispatchQueue.main.async { report(attempt: 1) }
                }
            }
        }
        .frame(width: 480, height: 640)
    }

    func report(attempt: Int) {
        let middle = lines.count / 2
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "list" }),
              let table = window.contentView.flatMap(findTable(in:))
        else { fatalError("the list window was not created") }
        let ready = table.numberOfRows == lines.count && table.selectedRow == middle
            && table.rows(in: table.visibleRect).contains(middle)
        if !ready {                                        // SwiftUI has not applied everything yet
            guard attempt < 100 else { fatalError("the list was not populated and scrolled") }
            DispatchQueue.main.async { report(attempt: attempt + 1) }
            return
        }
        window.display()                                   // draws the window (the rows in view) now
        window.displayIfNeeded()

        // Ask SwiftUI for its accessibility tree, as an assistive client would (see ui-window.swift).
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        func text(_ row: Int) -> String {
            table.view(atColumn: 0, row: row, makeIfNecessary: true).flatMap(axStaticText(in:)) ?? ""
        }
        let count = table.numberOfRows
        print("items=\(count)")
        print("first=\(text(0))")
        print("last=\(text(count - 1))")
        print("selected=\(text(table.selectedRow))")

        closeAfterHold(window)                             // closes the window and ends the App lifecycle (status 0)
    }
}

/// Gives the unbundled process the regular activation policy before the window opens.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }
}

@main
struct BenchListApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    let lines: [String]

    init() {
        // Keep AppKit from treating the list path as a document to open (see the header).
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
        guard CommandLine.arguments.count >= 2 else {
            FileHandle.standardError.write("usage: ui-list list-path\n".data(using: .utf8)!)
            exit(1)
        }
        lines = readLines(CommandLine.arguments[1])
    }

    var body: some Scene {
        Window("Bench List", id: "list") { ContentView(lines: lines) }
            .windowResizability(.contentSize)              // the window's content area is 480x640
    }
}
