// Task: ui-window - open a window titled "Bench" with a label and a button, wait for the first
// paint, read the three texts back from the widgets and exit.
//
// Toolkit: SwiftUI (macOS only; GUI tier 2: Apple's declarative UI framework in the macOS SDK).
// The AppKit version of this task is ../src/ui-window.swift; this one has the same output.
//
// App structure: a real SwiftUI App with a single `Window` scene (macOS 13+), not an NSHostingView
// placed in a hand-made NSWindow. Built with plain `swiftc -parse-as-library` (needed for `@main`
// in a file that is not main.swift), it runs unbundled from the command line: no .app bundle and no
// Info.plist. SwiftUI's App lifecycle creates the NSApplication and the window itself. Unbundled, the
// process would start with the "prohibited" activation policy (no Dock icon, never active), so a
// small application delegate switches it to "regular" at launch, as the AppKit version does. The
// SwiftUI view never sees its NSWindow; the program finds it in NSApplication.windows by the
// identifier SwiftUI gives the scene's window (the scene id, "bench").
//
// Paint signal: `.onAppear` runs while SwiftUI builds the window's view graph, before anything is
// drawn. One main-queue hop later SwiftUI's update is finished, and `display()` +
// `displayIfNeeded()` on the window draws the whole hosting view synchronously, as in the AppKit
// version.
//
// Read-back: SwiftUI views are values, not objects, so there is no label or button object to ask.
// What SwiftUI does publish is an accessibility tree: one node per view (the Text as AXStaticText
// with the text as its value, the Button as AXButton with its title as its label). SwiftUI builds
// that tree only when an assistive client asks for it, which clients signal by setting
// AXEnhancedUserInterface on the application; the program sets it on itself after the paint and then
// walks the window's accessibility children. (That attribute has no NSAccessibility method, only the
// older attribute-based setter, which is deprecated; it is called by selector to avoid the warning.)
// The window title is read from the NSWindow that SwiftUI created (`title`, set from the scene's
// title).
//
// Why not NSHostingView in a hand-made NSWindow: the App/Window scene works reliably unbundled (it
// needs only the activation policy above, and for ui-list one AppKit default), and it is how SwiftUI
// apps are written, so the measured start-up includes SwiftUI's own app lifecycle.
//
// Swift notes: SwiftUI's accessibility nodes implement the NSAccessibility methods but do not
// declare the protocol, so they are queried by selector with key-value coding (`axAttribute`).

import AppKit
import SwiftUI

/// The value of an NSAccessibility method (e.g. "accessibilityRole") of an accessibility element,
/// or nil if the element does not implement it.
@MainActor
func axAttribute(_ element: Any, _ key: String) -> Any? {
    guard let object = element as? NSObject, object.responds(to: Selector(key)) else { return nil }
    return object.value(forKey: key)
}

/// The first element with accessibility role `role` in the tree below `element`, depth first.
@MainActor
func axFind(_ role: NSAccessibility.Role, in element: Any) -> Any? {
    for child in axAttribute(element, "accessibilityChildren") as? [Any] ?? [] {
        if axAttribute(child, "accessibilityRole") as? String == role.rawValue { return child }
        if let found = axFind(role, in: child) { return found }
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
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Hello, World!")
            Button("Quit") { NSApp.terminate(nil) }
        }
        .padding(40)
        .frame(width: 480, height: 320, alignment: .topLeading)
        .onAppear {
            DispatchQueue.main.async { report() }      // after SwiftUI's first update has finished
        }
    }

    func report() {
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "bench" })
        else { fatalError("the Bench window was not created") }
        window.display()                       // draws the whole view hierarchy now
        window.displayIfNeeded()

        // Ask SwiftUI for its accessibility tree, as an assistive client would.
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        let root = window.contentView as Any
        let label = axFind(.staticText, in: root).flatMap { axAttribute($0, "accessibilityValue") as? String }
        let button = axFind(.button, in: root).flatMap { axAttribute($0, "accessibilityLabel") as? String }

        print("window=\(window.title)")
        print("label=\(label ?? "")")
        print("button=\(button ?? "")")

        closeAfterHold(window)                 // closes the window and ends the App lifecycle (status 0)
    }
}

/// Gives the unbundled process the regular activation policy before the window opens.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }
}

@main
struct BenchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Window("Bench", id: "bench") { ContentView() }
            .windowResizability(.contentSize)  // the window's content area is the view's 480x320
    }
}
