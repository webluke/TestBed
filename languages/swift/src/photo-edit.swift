// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, the result shown
// in a window with the toolkit's image facility, one pixel read back from that image, saved as PPM.
//
// Pixel maths (standard library only): brightness +20 and contrast x1.2 are one 256-entry lookup
// table applied to every channel value of the whole image; the blur is separable with exact
// intermediate sums: a horizontal pass per row into UInt16 sums (at most 4080, edge pixels
// clamped) and a vertical pass over five rows of sums (row indices clamped), rounding only at the
// end: (sum + 128) >> 8. Both passes cover the whole image; the crop is taken afterwards. The hot
// loops run over unsafe buffer pointers (no bounds checks), as Swift code for image work does.
//
// GUI, per OS (one source file, selected with #if; same toolkits as ui-window):
//   * macOS - AppKit (tier 2): an NSBitmapImageRep in an NSImage shown by an NSImageView; the
//     centre pixel is read back with `getPixel(_:atX:y:)` from that bitmap rep.
//   * Windows - Win32 + GDI through the WinSDK module (tier 3): a 32-bit top-down DIB section
//     (CreateDIBSection) that the window procedure BitBlts in WM_PAINT; the centre pixel is read
//     from the DIB section's bits.
//   * Linux - Xlib through the CX11 module map (tier 3): an XImage (ZPixmap in the default visual)
//     filled through its put_pixel function and drawn with XPutImage on Expose; the centre pixel is
//     read through its get_pixel function (XPutPixel / XGetPixel are C macros over these, which
//     Swift does not import).
// The window title is read back from the window. Output is printed while the window is still up.

import Foundation

// MARK: - Image maths

/// Parses a binary P6 PPM with maxval 255: (width, height, offset of the RGB bytes).
func readPPM(_ data: [UInt8]) -> (Int, Int, Int)? {
    var fields: [Int] = []
    var pos = 0
    func isSpace(_ c: UInt8) -> Bool { c == 32 || (c >= 9 && c <= 13) }
    guard data.count > 2, data[0] == UInt8(ascii: "P"), data[1] == UInt8(ascii: "6") else { return nil }
    pos = 2
    while fields.count < 3 {
        while pos < data.count && isSpace(data[pos]) { pos += 1 }
        let start = pos
        while pos < data.count && !isSpace(data[pos]) { pos += 1 }
        guard let v = Int(String(decoding: data[start..<pos], as: UTF8.self)) else { return nil }
        fields.append(v)
    }
    pos += 1                                       // exactly one whitespace byte
    let (w, h) = (fields[0], fields[1])
    guard fields[2] == 255, data.count >= pos + w * h * 3 else { return nil }
    return (w, h, pos)
}

/// Brightness +20 then contrast x1.2 around 128, as one table over the 256 channel values.
func buildLUT() -> [UInt8] {
    (0..<256).map { v in
        let t = 6 * min(255, v + 20) - 128
        return t <= 0 ? 0 : UInt8(min(255, t / 5))
    }
}

/// 5x5 Gaussian blur ([1 4 6 4 1] outer product), clamped edges, exact sums.
func blur(_ w: Int, _ h: Int, _ px: [UInt8]) -> [UInt8] {
    let stride = w * 3
    var hsum = [UInt16](repeating: 0, count: h * stride)
    var out = [UInt8](repeating: 0, count: h * stride)
    px.withUnsafeBufferPointer { src in
        hsum.withUnsafeMutableBufferPointer { sums in
            for y in 0..<h {
                let row = y * stride
                for x in 0..<w {
                    let x0 = max(x - 2, 0) * 3, x1 = max(x - 1, 0) * 3, x2 = x * 3
                    let x3 = min(x + 1, w - 1) * 3, x4 = min(x + 2, w - 1) * 3
                    for c in 0..<3 {
                        let a = UInt16(src[row + x0 + c]), b = UInt16(src[row + x1 + c]), m = UInt16(src[row + x2 + c])
                        let d = UInt16(src[row + x3 + c]), e = UInt16(src[row + x4 + c])
                        sums[row + x2 + c] = a &+ 4 &* (b &+ d) &+ 6 &* m &+ e
                    }
                }
            }
        }
    }
    hsum.withUnsafeBufferPointer { sums in
        out.withUnsafeMutableBufferPointer { dst in
            for y in 0..<h {
                let r0 = max(y - 2, 0) * stride, r1 = max(y - 1, 0) * stride, r2 = y * stride
                let r3 = min(y + 1, h - 1) * stride, r4 = min(y + 2, h - 1) * stride
                for i in 0..<stride {
                    let s = UInt32(sums[r0 + i]) &+ 4 &* (UInt32(sums[r1 + i]) &+ UInt32(sums[r3 + i]))
                        &+ 6 &* UInt32(sums[r2 + i]) &+ UInt32(sums[r4 + i])
                    dst[r2 + i] = UInt8(truncatingIfNeeded: (s &+ 128) >> 8)
                }
            }
        }
    }
    return out
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write("photo-edit: \(message)\n".data(using: .utf8)!)
    exit(1)
}

/// BENCH_HOLD_MS exists only for screenshots: how long to keep the window up after printing.
let holdMs: Int? = ProcessInfo.processInfo.environment["BENCH_HOLD_MS"].flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }

let args = CommandLine.arguments
guard args.count >= 7, let cx = Int(args[3]), let cy = Int(args[4]), let cw = Int(args[5]), let ch = Int(args[6]) else {
    fail("usage: photo-edit input.ppm output.ppm x y w h")
}
guard let input = FileManager.default.contents(atPath: args[1]) else { fail("cannot read \(args[1])") }
let data = [UInt8](input)
guard let (imageW, imageH, offset) = readPPM(data) else { fail("not a P6 PPM with maxval 255") }

let lut = buildLUT()
let adjusted = data[offset..<offset + imageW * imageH * 3].map { lut[Int($0)] }     // steps 2 and 3
let blurred = blur(imageW, imageH, adjusted)                                       // step 4, whole image
var cropped: [UInt8] = []                                                          // step 5
cropped.reserveCapacity(cw * ch * 3)
for y in cy..<cy + ch {
    cropped += blurred[(y * imageW + cx) * 3..<(y * imageW + cx + cw) * 3]
}

/// Writes output.ppm and prints the report; `center` was read back from the toolkit's image.
func report(title: String, center: (Int, Int, Int)) {
    let header = Array("P6\n\(cw) \(ch)\n255\n".utf8)
    guard FileManager.default.createFile(atPath: args[2], contents: Data(header + cropped)) else { fail("cannot write \(args[2])") }
    var sums = [0, 0, 0]
    cropped.withUnsafeBufferPointer { p in
        for i in Swift.stride(from: 0, to: p.count, by: 3) {
            sums[0] += Int(p[i]); sums[1] += Int(p[i + 1]); sums[2] += Int(p[i + 2])
        }
    }
    let text = "window=\(title)\nwidth=\(cw)\nheight=\(ch)\nsum_r=\(sums[0])\nsum_g=\(sums[1])\nsum_b=\(sums[2])\n"
        + "center=\(cw / 2),\(ch / 2):\(center.0),\(center.1),\(center.2)\n"
    FileHandle.standardOutput.write(text.data(using: .utf8)!)       // unbuffered: flushed now
}

// MARK: - Windows: Win32 + GDI DIB section

#if os(Windows)
import WinSDK

func wide(_ s: String) -> [WCHAR] { Array(s.utf16) + [0] }

/// What the window procedure (a C function pointer, so it cannot capture) paints.
enum Paint {
    static var bitmap: HBITMAP? = nil
    static var size: (Int32, Int32) = (0, 0)
    static var painted = false
}

let windowProc: WNDPROC = { hwnd, message, wParam, lParam in
    guard message == UINT(WM_PAINT) else { return DefWindowProcW(hwnd, message, wParam, lParam) }
    var ps = PAINTSTRUCT()
    let dc = BeginPaint(hwnd, &ps)
    let memory = CreateCompatibleDC(dc)
    let old = SelectObject(memory, Paint.bitmap)
    BitBlt(dc, 0, 0, Paint.size.0, Paint.size.1, memory, 0, 0, DWORD(SRCCOPY))
    SelectObject(memory, old)
    DeleteDC(memory)
    EndPaint(hwnd, &ps)
    Paint.painted = true
    return 0
}

let instance = GetModuleHandleW(nil)
let className = wide("BenchPhoto")
var windowClass = WNDCLASSEXW()
windowClass.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
windowClass.lpfnWndProc = windowProc
windowClass.hInstance = instance
windowClass.hCursor = LoadCursorW(nil, UnsafePointer(bitPattern: 32512))      // IDC_ARROW
windowClass.hbrBackground = HBRUSH(bitPattern: Int(COLOR_WINDOW + 1))
className.withUnsafeBufferPointer { windowClass.lpszClassName = $0.baseAddress }
guard RegisterClassExW(&windowClass) != 0 else { fail("RegisterClassExW failed") }

// The DIB section: 32-bit BGRX, top-down (negative height).
var info = BITMAPINFO()
info.bmiHeader.biSize = DWORD(MemoryLayout<BITMAPINFOHEADER>.size)
info.bmiHeader.biWidth = LONG(cw)
info.bmiHeader.biHeight = -LONG(ch)
info.bmiHeader.biPlanes = 1
info.bmiHeader.biBitCount = 32
info.bmiHeader.biCompression = DWORD(BI_RGB)
var bits: UnsafeMutableRawPointer? = nil
Paint.bitmap = CreateDIBSection(nil, &info, UINT(DIB_RGB_COLORS), &bits, nil, 0)
Paint.size = (Int32(cw), Int32(ch))
guard Paint.bitmap != nil, let bits else { fail("CreateDIBSection failed") }
let pixels = bits.bindMemory(to: UInt8.self, capacity: cw * ch * 4)
for i in 0..<cw * ch {
    pixels[i * 4] = cropped[i * 3 + 2]
    pixels[i * 4 + 1] = cropped[i * 3 + 1]
    pixels[i * 4 + 2] = cropped[i * 3]
    pixels[i * 4 + 3] = 0
}

let style = DWORD(WS_OVERLAPPEDWINDOW)
var frame = RECT(left: 0, top: 0, right: LONG(cw), bottom: LONG(ch))
AdjustWindowRect(&frame, style, false)
let window = CreateWindowExW(0, className, wide("Photo"), style, CW_USEDEFAULT, CW_USEDEFAULT,
                             frame.right - frame.left, frame.bottom - frame.top, nil, nil, instance, nil)
guard window != nil else { fail("CreateWindowExW failed") }
ShowWindow(window, SW_SHOW)
UpdateWindow(window)                       // sends WM_PAINT and returns once it has been handled
var message = MSG()
while PeekMessageW(&message, nil, 0, 0, UINT(PM_REMOVE)) {
    TranslateMessage(&message)
    DispatchMessageW(&message)
}
guard Paint.painted else { fail("the window was not painted") }

var titleBuffer = [WCHAR](repeating: 0, count: 256)
let titleLength = GetWindowTextW(window, &titleBuffer, 256)
let centre = (ch / 2 * cw + cw / 2) * 4                  // read back from the DIB section's bits
report(title: String(decoding: titleBuffer[..<Int(titleLength)], as: UTF16.self),
       center: (Int(pixels[centre + 2]), Int(pixels[centre + 1]), Int(pixels[centre])))

if let holdMs {                            // screenshots only: keep the message loop running
    SetTimer(window, 1, UINT(holdMs), nil)
    while GetMessageW(&message, nil, 0, 0) && !(message.message == UINT(WM_TIMER) && message.hwnd == window) {
        TranslateMessage(&message)
        DispatchMessageW(&message)
    }
    KillTimer(window, 1)
}
DestroyWindow(window)
DeleteObject(Paint.bitmap)
UnregisterClassW(className, instance)

// MARK: - macOS: AppKit NSBitmapImageRep in an NSImageView

#elseif canImport(AppKit)
import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)

    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: cw, pixelsHigh: ch, bitsPerSample: 8,
                                     samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: cw * 3, bitsPerPixel: 24), let target = rep.bitmapData else {
        fail("cannot create the bitmap")
    }
    cropped.withUnsafeBufferPointer { target.update(from: $0.baseAddress!, count: $0.count) }
    let image = NSImage(size: NSSize(width: cw, height: ch))
    image.addRepresentation(rep)

    let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: cw, height: ch),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.title = "Photo"
    let view = NSImageView(frame: NSRect(x: 0, y: 0, width: cw, height: ch))
    view.imageScaling = .scaleNone
    view.image = image
    window.contentView = view
    window.makeKeyAndOrderFront(nil)
    window.display()                       // draws the whole view hierarchy now

    // Read back from the bitmap rep the image view shows.
    let shown = view.image!.representations.first as! NSBitmapImageRep
    var p = [Int](repeating: 0, count: 3)
    shown.getPixel(&p, atX: cw / 2, y: ch / 2)
    report(title: window.title, center: (p[0], p[1], p[2]))

    if let holdMs {                        // screenshots only: keep the event loop running
        let until = Date(timeIntervalSinceNow: Double(holdMs) / 1000)
        while let event = app.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) {
            app.sendEvent(event)
        }
    }
    window.close()
}

// MARK: - Linux: Xlib XImage

#elseif canImport(CX11)
import CX11

guard let display = XOpenDisplay(nil) else { fail("cannot open the X display") }
let screen = XDefaultScreen(display)
let visual = XDefaultVisual(display, screen)!
let depth = XDefaultDepth(display, screen)
let window = XCreateSimpleWindow(display, XRootWindow(display, screen), 0, 0, UInt32(cw), UInt32(ch), 0,
                                 XBlackPixel(display, screen), XWhitePixel(display, screen))
XStoreName(display, window, "Photo")
XSelectInput(display, window, ExposureMask)

// The XImage owns a malloc'd buffer (XDestroyImage frees it); pixels go through its functions.
guard let buffer = malloc(cw * ch * 4),
      let image = XCreateImage(display, visual, UInt32(depth), ZPixmap, 0, buffer.assumingMemoryBound(to: CChar.self),
                               UInt32(cw), UInt32(ch), 32, 0) else { fail("XCreateImage failed") }
func shift(_ mask: UInt) -> UInt { UInt(mask.trailingZeroBitCount) }
let masks = (visual.pointee.red_mask, visual.pointee.green_mask, visual.pointee.blue_mask)
let putPixel = image.pointee.f.put_pixel!, getPixel = image.pointee.f.get_pixel!
for y in 0..<ch {
    for x in 0..<cw {
        let i = (y * cw + x) * 3
        let v = (UInt(cropped[i]) << shift(masks.0)) & masks.0 | (UInt(cropped[i + 1]) << shift(masks.1)) & masks.1
            | (UInt(cropped[i + 2]) << shift(masks.2)) & masks.2
        _ = putPixel(image, Int32(x), Int32(y), v)
    }
}

let gc = XDefaultGC(display, screen)
XMapWindow(display, window)
var event = XEvent()
repeat {
    XNextEvent(display, &event)
} while event.type != Expose
XPutImage(display, window, gc, image, 0, 0, 0, 0, UInt32(cw), UInt32(ch))
XSync(display, 0)

var name: UnsafeMutablePointer<CChar>? = nil
XFetchName(display, window, &name)
let title = name.map { String(cString: $0) } ?? ""
if let name { XFree(name) }
let v = getPixel(image, Int32(cw / 2), Int32(ch / 2))             // read back from the XImage
let channel = { (mask: UInt) in Int((v & mask) >> shift(mask)) }
report(title: title, center: (channel(masks.0), channel(masks.1), channel(masks.2)))

if let holdMs {                            // screenshots only: keep handling events (Xlib has no timers)
    let until = Date(timeIntervalSinceNow: Double(holdMs) / 1000)
    while true {
        while XPending(display) > 0 {
            XNextEvent(display, &event)
            if event.type == Expose { XPutImage(display, window, gc, image, 0, 0, 0, 0, UInt32(cw), UInt32(ch)) }
        }
        let left = until.timeIntervalSinceNow
        if left <= 0 { break }
        var fd = pollfd(fd: XConnectionNumber(display), events: Int16(POLLIN), revents: 0)
        poll(&fd, 1, Int32(left * 1000) + 1)
    }
}
_ = image.pointee.f.destroy_image!(image)
XDestroyWindow(display, window)
XCloseDisplay(display)

#else
#error("photo-edit needs AppKit (macOS), WinSDK (Windows) or Xlib (Linux)")
#endif
