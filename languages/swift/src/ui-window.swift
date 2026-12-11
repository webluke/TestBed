// Task: ui-window - open a window titled "Bench" with a label and a button, wait for the first
// paint, read the three texts back from the widgets and exit.
//
// Approach, per OS (one source file, selected with #if):
//   * macOS - AppKit (tier 2: the platform toolkit as the Swift SDK exposes it). An NSWindow with
//     an NSTextField label and an NSButton; `display()` draws the window synchronously, which is
//     the "painted once" signal. The texts are read back from `title` / `stringValue`.
//   * Windows - Win32 through the WinSDK module that ships with the Swift toolchain for Windows
//     (tier 3: the raw OS windowing API). A registered window class plus the predefined STATIC and
//     BUTTON controls; `UpdateWindow` returns after WM_PAINT has been handled (the window procedure
//     records it). The texts are read back with GetWindowTextW.
//   * Linux - Xlib (tier 3), imported through the small CX11 module map in languages/swift/x11
//     (Swift can only import C headers through a Clang module). Xlib has no widgets, so the label and
//     the button are child windows that carry their text as the window name (XStoreName) and draw
//     it with XDrawString on Expose; the first Expose of the top-level window is the paint signal
//     and the texts are read back with XFetchName.
//
// Swift notes: Win32 strings are UTF-16, so Swift Strings are converted with `utf16` + a NUL.
// The window procedure is a non-capturing Swift closure passed as a C function pointer.

#if os(Windows)
import WinSDK

/// A NUL-terminated UTF-16 copy of `s`, for the W APIs.
func wide(_ s: String) -> [WCHAR] { Array(s.utf16) + [0] }

/// BENCH_HOLD_MS exists only for screenshots: milliseconds to keep the window up after printing.
func holdMs() -> Int? { getenv("BENCH_HOLD_MS").flatMap { Int(String(cString: $0)) } }

func windowText(_ hwnd: HWND?) -> String {
    let length = GetWindowTextLengthW(hwnd)
    var buffer = [WCHAR](repeating: 0, count: Int(length) + 1)
    let copied = GetWindowTextW(hwnd, &buffer, Int32(buffer.count))
    return String(decoding: buffer[..<Int(copied)], as: UTF16.self)
}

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
let className = wide("BenchWindow")
var windowClass = WNDCLASSEXW()
windowClass.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
windowClass.lpfnWndProc = windowProc
windowClass.hInstance = instance
windowClass.hCursor = LoadCursorW(nil, UnsafePointer(bitPattern: 32512))      // IDC_ARROW
windowClass.hbrBackground = HBRUSH(bitPattern: Int(COLOR_BTNFACE + 1))
className.withUnsafeBufferPointer { windowClass.lpszClassName = $0.baseAddress }
guard RegisterClassExW(&windowClass) != 0 else { fatalError("RegisterClassExW failed") }

// Outer size for a 480x320 client area.
let style = DWORD(WS_OVERLAPPEDWINDOW)
var frame = RECT(left: 0, top: 0, right: 480, bottom: 320)
AdjustWindowRect(&frame, style, false)
let window = CreateWindowExW(0, className, wide("Bench"), style, CW_USEDEFAULT, CW_USEDEFAULT,
                             frame.right - frame.left, frame.bottom - frame.top, nil, nil, instance, nil)
let childStyle = DWORD(WS_CHILD | WS_VISIBLE)
let label = CreateWindowExW(0, wide("STATIC"), wide("Hello, World!"), childStyle,
                            40, 40, 200, 24, window, nil, instance, nil)
let button = CreateWindowExW(0, wide("BUTTON"), wide("Quit"), childStyle | DWORD(BS_PUSHBUTTON),
                             40, 90, 100, 30, window, nil, instance, nil)
guard window != nil, label != nil, button != nil else { fatalError("CreateWindowExW failed") }

ShowWindow(window, SW_SHOW)
UpdateWindow(window)                       // sends WM_PAINT and returns once it has been handled
var message = MSG()
while PeekMessageW(&message, nil, 0, 0, UINT(PM_REMOVE)) {    // let the child controls paint too
    TranslateMessage(&message)
    DispatchMessageW(&message)
}
guard paintCount > 0 else { fatalError("the window was not painted") }

print("window=\(windowText(window))")
print("label=\(windowText(label))")
print("button=\(windowText(button))")

if let ms = holdMs() {                     // screenshots only: keep the message loop running
    fflush(nil)
    SetTimer(window, 1, UINT(ms), nil)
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

/// BENCH_HOLD_MS exists only for screenshots: milliseconds to keep the window up after printing.
func holdMs() -> Int? { getenv("BENCH_HOLD_MS").flatMap { Int(String(cString: $0)) } }

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)

    let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 480, height: 320),
                          styleMask: [.titled, .closable, .miniaturizable],
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.title = "Bench"
    let label = NSTextField(labelWithString: "Hello, World!")
    label.frame = NSRect(x: 40, y: 240, width: 300, height: 24)
    let button = NSButton(title: "Quit", target: app, action: #selector(NSApplication.terminate(_:)))
    button.frame = NSRect(x: 40, y: 180, width: 100, height: 32)
    window.contentView?.addSubview(label)
    window.contentView?.addSubview(button)

    window.makeKeyAndOrderFront(nil)
    window.display()                       // draws the whole view hierarchy now
    window.displayIfNeeded()

    print("window=\(window.title)")
    print("label=\(label.stringValue)")
    print("button=\(button.title)")

    if let ms = holdMs() {                 // screenshots only: keep the event loop running
        fflush(nil)
        let until = Date(timeIntervalSinceNow: Double(ms) / 1000)
        while let event = app.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) {
            app.sendEvent(event)
        }
    }
    window.close()
}

#elseif canImport(CX11)
import CX11
import Foundation

/// BENCH_HOLD_MS exists only for screenshots: milliseconds to keep the window up after printing.
func holdMs() -> Int? { getenv("BENCH_HOLD_MS").flatMap { Int(String(cString: $0)) } }

guard let display = XOpenDisplay(nil) else {
    FileHandle.standardError.write("cannot open the X display\n".data(using: .utf8)!)
    exit(1)
}
let screen = XDefaultScreen(display)
let black = XBlackPixel(display, screen), white = XWhitePixel(display, screen)
let root = XRootWindow(display, screen)
let window = XCreateSimpleWindow(display, root, 0, 0, 480, 320, 0, black, white)
XStoreName(display, window, "Bench")
// Xlib has no widgets: the label and the button are child windows named after their text.
let label = XCreateSimpleWindow(display, window, 40, 40, 200, 24, 0, black, white)
XStoreName(display, label, "Hello, World!")
let button = XCreateSimpleWindow(display, window, 40, 90, 100, 30, 1, black, white)
XStoreName(display, button, "Quit")
for w in [window, label, button] { XSelectInput(display, w, ExposureMask) }
XMapWindow(display, window)
XMapSubwindows(display, window)

func windowName(_ w: Window) -> String {
    var name: UnsafeMutablePointer<CChar>?
    guard XFetchName(display, w, &name) != 0, let name else { return "" }
    defer { XFree(name) }
    return String(cString: name)
}

let gc = XDefaultGC(display, screen)
var painted = false
var event = XEvent()
while !painted {
    XNextEvent(display, &event)
    guard event.type == Expose else { continue }
    let target = event.xexpose.window
    if target == label || target == button {           // draw the widget's text
        let text = Array(windowName(target).utf8CString)
        XDrawString(display, target, gc, 8, 18, text, Int32(text.count - 1))
    }
    if target == window { painted = true }
}
XFlush(display)

print("window=\(windowName(window))")
print("label=\(windowName(label))")
print("button=\(windowName(button))")

if let ms = holdMs() {                     // screenshots only: keep handling events (Xlib has no timers)
    fflush(nil)
    let until = Date(timeIntervalSinceNow: Double(ms) / 1000)
    while true {
        while XPending(display) > 0 {
            XNextEvent(display, &event)
            let target = event.xexpose.window
            if event.type == Expose && (target == label || target == button) {
                let text = Array(windowName(target).utf8CString)
                XDrawString(display, target, gc, 8, 18, text, Int32(text.count - 1))
            }
        }
        let left = until.timeIntervalSinceNow
        if left <= 0 { break }
        var fd = pollfd(fd: XConnectionNumber(display), events: Int16(POLLIN), revents: 0)
        poll(&fd, 1, Int32(left * 1000) + 1)
    }
}
XDestroyWindow(display, window)
XCloseDisplay(display)

#else
#error("ui-window needs AppKit (macOS), WinSDK (Windows) or Xlib (Linux)")
#endif
