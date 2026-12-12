// Task: photo-edit - brightness, contrast, 5x5 Gaussian blur and crop on a PPM, the result shown
// in a window with the toolkit's image facility, one pixel read back from that image, saved as PPM.
//
// Pixel maths: the AppKit row's (../src/photo-edit.swift), standard library only: one 256-entry
// lookup table for brightness +20 and contrast x1.2 over the whole image, a separable blur with
// exact UInt16/UInt32 sums and clamped edges rounded once with (sum + 128) >> 8, then the crop.
//
// Toolkit: SwiftUI (macOS only; GUI tier 2). The app structure is ui-window.swift's here (a SwiftUI
// App with one `Window` scene, run unbundled with the regular activation policy, the window found
// by its scene id) plus ui-list.swift's NSTreatUnknownArgumentsAsOpen = NO, because the program's
// arguments are file paths. The cropped image goes into an NSBitmapImageRep (RGB, 8 bits per
// sample) in an NSImage, shown 1:1 by a SwiftUI `Image(nsImage:)` (no interpolation, framed to the
// image size, so the window's content area is the image). SwiftUI's Image is a value with no pixels
// to ask, so the centre pixel is read back from the NSBitmapImageRep of the NSImage it shows, with
// `getPixel(_:atX:y:)`. Paint signal as in ui-window: one main-queue hop after `.onAppear`, then
// `display()` + `displayIfNeeded()` draw the window synchronously; the title is read from the
// NSWindow SwiftUI created.

import AppKit
import SwiftUI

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

/// The edited, cropped image and where to save it.
struct Photo {
    let width: Int, height: Int
    let pixels: [UInt8]                            // RGB, row-major
    let outputPath: String

    /// Steps 1-5: parse, brightness + contrast, blur (whole image), crop.
    init(arguments args: [String]) {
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
        (width, height, pixels, outputPath) = (cw, ch, cropped, args[2])
    }

    /// The image as an NSImage with one NSBitmapImageRep (RGB, 8 bits per sample).
    func makeImage() -> NSImage {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                         samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: width * 3, bitsPerPixel: 24), let target = rep.bitmapData else {
            fail("cannot create the bitmap")
        }
        pixels.withUnsafeBufferPointer { target.update(from: $0.baseAddress!, count: $0.count) }
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return image
    }

    /// Steps 8 and 9: writes output.ppm and prints the report; `center` was read back from the shown image.
    func report(title: String, center: (Int, Int, Int)) {
        let header = Array("P6\n\(width) \(height)\n255\n".utf8)
        guard FileManager.default.createFile(atPath: outputPath, contents: Data(header + pixels)) else { fail("cannot write \(outputPath)") }
        var sums = [0, 0, 0]
        pixels.withUnsafeBufferPointer { p in
            for i in Swift.stride(from: 0, to: p.count, by: 3) {
                sums[0] += Int(p[i]); sums[1] += Int(p[i + 1]); sums[2] += Int(p[i + 2])
            }
        }
        let text = "window=\(title)\nwidth=\(width)\nheight=\(height)\nsum_r=\(sums[0])\nsum_g=\(sums[1])\nsum_b=\(sums[2])\n"
            + "center=\(width / 2),\(height / 2):\(center.0),\(center.1),\(center.2)\n"
        FileHandle.standardOutput.write(text.data(using: .utf8)!)       // unbuffered: flushed now
    }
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
    Timer.scheduledTimer(withTimeInterval: Double(ms) / 1000, repeats: false) { _ in
        MainActor.assumeIsolated {
            window.close()
            NSApp.terminate(nil)
        }
    }
}

struct ContentView: View {
    let photo: Photo
    let image: NSImage

    var body: some View {
        Image(nsImage: image)
            .interpolation(.none)
            .frame(width: CGFloat(photo.width), height: CGFloat(photo.height))
            .onAppear {
                DispatchQueue.main.async { show() }    // after SwiftUI's first update has finished
            }
    }

    func show() {
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "photo" })
        else { fatalError("the Photo window was not created") }
        window.display()                       // draws the whole view hierarchy now
        window.displayIfNeeded()

        // 7. Read the centre pixel back from the bitmap rep of the image the view shows.
        let shown = image.representations.first as! NSBitmapImageRep
        var p = [Int](repeating: 0, count: 3)
        shown.getPixel(&p, atX: photo.width / 2, y: photo.height / 2)
        photo.report(title: window.title, center: (p[0], p[1], p[2]))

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
struct PhotoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    let photo: Photo
    let image: NSImage

    init() {
        // Keep AppKit from treating the file arguments as documents to open (see ui-list.swift).
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
        photo = Photo(arguments: CommandLine.arguments)
        image = photo.makeImage()
    }

    var body: some Scene {
        Window("Photo", id: "photo") { ContentView(photo: photo, image: image) }
            .windowResizability(.contentSize)  // the window's content area is the image
    }
}
