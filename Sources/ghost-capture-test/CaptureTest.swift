import AppKit
import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

// ghost-capture-test
// Run while `GhostTerminal --marker` is on screen. It reads the window IDs and marker rects that the
// app writes to ~/Library/Caches/GhostTerminal/marker.json, captures the screen through every public
// capture path, and checks whether the Ghost marker (magenta/cyan) and the unprotected control marker
// (yellow/blue) appear in each image.

struct MarkerInfo: Decodable {
    let ghostWindowID: UInt32
    let controlWindowID: UInt32
    let ghostMarkerRect: [Double]
    let controlMarkerRect: [Double]
    let displayID: UInt32
    let displayFrame: [Double]
    let ghostSharingType: Int
    var ghostRect: CGRect { CGRect(x: ghostMarkerRect[0], y: ghostMarkerRect[1], width: ghostMarkerRect[2], height: ghostMarkerRect[3]) }
    var controlRect: CGRect { CGRect(x: controlMarkerRect[0], y: controlMarkerRect[1], width: controlMarkerRect[2], height: controlMarkerRect[3]) }
    var display: CGRect { CGRect(x: displayFrame[0], y: displayFrame[1], width: displayFrame[2], height: displayFrame[3]) }
}

typealias RGB = (Int, Int, Int)
let ghostColors: [RGB] = [(255, 0, 255), (0, 255, 255)]
let controlColors: [RGB] = [(255, 255, 0), (0, 0, 255)]

// MARK: Pixel analysis

/// Fraction of pixels in `region` (image pixel coords) that match one of `colors`.
func markerFraction(_ image: CGImage, region: CGRect?, colors: [RGB]) -> Double {
    var img = image
    if let region {
        let r = region.integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !r.isEmpty, let c = image.cropping(to: r) else { return 0 }
        img = c
    }
    let w = img.width, h = img.height
    guard w > 0, h > 0 else { return 0 }
    var buf = [UInt8](repeating: 0, count: w * h * 4)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    var hits = 0
    let tol = 60
    for i in stride(from: 0, to: buf.count, by: 4) {
        let p = (Int(buf[i]), Int(buf[i + 1]), Int(buf[i + 2]))
        for c in colors where abs(p.0 - c.0) <= tol && abs(p.1 - c.1) <= tol && abs(p.2 - c.2) <= tol {
            hits += 1
            break
        }
    }
    return Double(hits) / Double(w * h)
}

func savePNG(_ image: CGImage, _ url: URL) {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

func loadImage(_ url: URL) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

let ciContext = CIContext()
func cgImage(from pixelBuffer: CVPixelBuffer) -> CGImage? {
    let ci = CIImage(cvPixelBuffer: pixelBuffer)
    return ciContext.createCGImage(ci, from: ci.extent)
}

// MARK: Result model

enum Kind { case display, ghostWindow, controlWindow }

struct Result {
    let method: String
    var ghost: Double? = nil
    var control: Double? = nil
    var note: String = ""
    var verdict: String {
        if ghost == nil && control == nil { return "N/A" }
        let ctlSeen = (control ?? 0) > 0.25
        let ghostSeen = (ghost ?? 0) > 0.25
        let ghostClean = (ghost ?? 0) < 0.02
        if control != nil && !ctlSeen { return "INVALID (control not seen)" }
        if ghost == nil { return ctlSeen ? "control OK" : "INVALID" }
        if ghostClean { return "HIDDEN ✅" }
        if ghostSeen { return "CAPTURED ❌" }
        return "PARTIAL ⚠️"
    }
}

var results: [Result] = []
var outDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("capture-out")

func record(_ name: String, _ image: CGImage?, kind: Kind, info: MarkerInfo, error: String? = nil) {
    guard let image else {
        results.append(Result(method: name, note: error ?? "no image"))
        return
    }
    let file = name.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
    savePNG(image, outDir.appendingPathComponent("\(file).png"))
    var r = Result(method: name)
    switch kind {
    case .display:
        let scale = Double(image.width) / info.display.width
        func px(_ rect: CGRect) -> CGRect {
            CGRect(x: (rect.minX - info.display.minX) * scale, y: (rect.minY - info.display.minY) * scale,
                   width: rect.width * scale, height: rect.height * scale).insetBy(dx: 4, dy: 4)
        }
        r.ghost = markerFraction(image, region: px(info.ghostRect), colors: ghostColors)
        r.control = markerFraction(image, region: px(info.controlRect), colors: controlColors)
    case .ghostWindow:
        // Whole image is the window; the marker is roughly the top 100pt of it.
        r.ghost = markerFraction(image, region: nil, colors: ghostColors) * 5
        r.note = "window image \(image.width)x\(image.height)"
    case .controlWindow:
        r.control = markerFraction(image, region: nil, colors: controlColors)
    }
    if let error { r.note = error }
    results.append(r)
}

// MARK: Capture paths

func captureScreencaptureCLI(info: MarkerInfo) {
    let file = outDir.appendingPathComponent("_screencapture-raw.png")
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-C", "-D", "1", file.path]
    try? p.run(); p.waitUntilExit()
    record("screencapture -x (display)", loadImage(file), kind: .display, info: info,
           error: p.terminationStatus == 0 ? nil : "exit \(p.terminationStatus)")

    for (name, id, kind) in [("screencapture -l (ghost window)", info.ghostWindowID, Kind.ghostWindow),
                             ("screencapture -l (control window)", info.controlWindowID, Kind.controlWindow)] {
        let f = outDir.appendingPathComponent("_sc-\(id).png")
        try? FileManager.default.removeItem(at: f)
        let q = Process()
        q.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        q.arguments = ["-x", "-o", "-l", String(id), f.path]
        try? q.run(); q.waitUntilExit()
        record(name, loadImage(f), kind: kind, info: info, error: q.terminationStatus == 0 ? nil : "exit \(q.terminationStatus)")
    }
}

// CoreGraphics capture functions are public C APIs that Swift marks unavailable on macOS 15+ SDKs,
// so they are looked up at runtime. They still ship in CoreGraphics.
let cg = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW)
typealias WLCreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
typealias DisplayCreateImage = @convention(c) (UInt32) -> Unmanaged<CGImage>?

func captureCoreGraphics(info: MarkerInfo) {
    if let sym = dlsym(cg, "CGDisplayCreateImage") {
        let f = unsafeBitCast(sym, to: DisplayCreateImage.self)
        record("CGDisplayCreateImage", f(info.displayID)?.takeRetainedValue(), kind: .display, info: info)
    } else { results.append(Result(method: "CGDisplayCreateImage", note: "symbol missing")) }

    guard let sym = dlsym(cg, "CGWindowListCreateImage") else {
        results.append(Result(method: "CGWindowListCreateImage", note: "symbol missing")); return
    }
    let f = unsafeBitCast(sym, to: WLCreateImage.self)
    let onScreen = CGWindowListOption.optionOnScreenOnly.rawValue
    let including = CGWindowListOption.optionIncludingWindow.rawValue
    let ignoreFraming = CGWindowImageOption.boundsIgnoreFraming.rawValue
    record("CGWindowListCreateImage (display)", f(info.display, onScreen, 0, 0)?.takeRetainedValue(), kind: .display, info: info)
    record("CGWindowListCreateImage (ghost window)", f(.null, including, info.ghostWindowID, ignoreFraming)?.takeRetainedValue(), kind: .ghostWindow, info: info)
    record("CGWindowListCreateImage (control window)", f(.null, including, info.controlWindowID, ignoreFraming)?.takeRetainedValue(), kind: .controlWindow, info: info)
}

final class OneFrame: NSObject, SCStreamOutput, AVCaptureVideoDataOutputSampleBufferDelegate {
    var cont: CheckedContinuation<CGImage?, Never>?
    var frames = 0
    func finish(_ img: CGImage?) {
        guard let c = cont else { return }
        cont = nil
        c.resume(returning: img)
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = atts.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        frames += 1
        if frames >= 3 { finish(cgImage(from: pb)) }
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        frames += 1
        if frames >= 5, let pb = CMSampleBufferGetImageBuffer(sb) { finish(cgImage(from: pb)) }
    }
}

func streamFrame(filter: SCContentFilter) async throws -> CGImage? {
    let cfg = SCStreamConfiguration()
    cfg.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
    cfg.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
    cfg.showsCursor = false
    cfg.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    let grabber = OneFrame()
    let stream = SCStream(filter: filter, configuration: cfg, delegate: nil)
    try stream.addStreamOutput(grabber, type: .screen, sampleHandlerQueue: DispatchQueue(label: "sck"))
    let img: CGImage? = await withCheckedContinuation { c in
        grabber.cont = c
        Task {
            do { try await stream.startCapture() } catch { grabber.finish(nil) }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            grabber.finish(nil)
        }
    }
    try? await stream.stopCapture()
    return img
}

func screenshot(filter: SCContentFilter) async throws -> CGImage {
    let cfg = SCStreamConfiguration()
    cfg.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
    cfg.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
    cfg.showsCursor = false
    return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
}

func captureScreenCaptureKit(info: MarkerInfo) async -> (ghostListed: Bool?, controlListed: Bool?) {
    let content: SCShareableContent
    do {
        content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    } catch {
        results.append(Result(method: "ScreenCaptureKit (all)", note: "SCShareableContent failed: \(error.localizedDescription)"))
        return (nil, nil)
    }
    let ghostWin = content.windows.first { $0.windowID == info.ghostWindowID }
    let controlWin = content.windows.first { $0.windowID == info.controlWindowID }
    guard let display = content.displays.first(where: { $0.displayID == info.displayID }) ?? content.displays.first else {
        results.append(Result(method: "ScreenCaptureKit (all)", note: "no display")); return (ghostWin != nil, controlWin != nil)
    }
    let displayFilter = SCContentFilter(display: display, excludingWindows: [])

    do { record("SCScreenshotManager (display)", try await screenshot(filter: displayFilter), kind: .display, info: info) }
    catch { results.append(Result(method: "SCScreenshotManager (display)", note: error.localizedDescription)) }

    do { record("SCStream (display)", try await streamFrame(filter: displayFilter), kind: .display, info: info) }
    catch { results.append(Result(method: "SCStream (display)", note: error.localizedDescription)) }

    if let w = controlWin {
        do { record("SCStream (control window filter)", try await streamFrame(filter: SCContentFilter(desktopIndependentWindow: w)), kind: .controlWindow, info: info) }
        catch { results.append(Result(method: "SCStream (control window filter)", note: error.localizedDescription)) }
    }
    if let w = ghostWin {
        do { record("SCStream (ghost window filter)", try await streamFrame(filter: SCContentFilter(desktopIndependentWindow: w)), kind: .ghostWindow, info: info) }
        catch { results.append(Result(method: "SCStream (ghost window filter)", note: error.localizedDescription)) }
        do { record("SCScreenshotManager (ghost window filter)", try await screenshot(filter: SCContentFilter(desktopIndependentWindow: w)), kind: .ghostWindow, info: info) }
        catch { results.append(Result(method: "SCScreenshotManager (ghost window filter)", note: error.localizedDescription)) }
    } else {
        results.append(Result(method: "SCStream (ghost window filter)", note: "ghost window not offered by SCShareableContent"))
    }
    return (ghostWin != nil, controlWin != nil)
}

func captureAVFoundation(info: MarkerInfo) async {
    guard let input = AVCaptureScreenInput(displayID: info.displayID) else {
        results.append(Result(method: "AVCaptureScreenInput", note: "init failed")); return
    }
    input.capturesCursor = false
    let session = AVCaptureSession()
    let output = AVCaptureVideoDataOutput()
    output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    let grabber = OneFrame()
    output.setSampleBufferDelegate(grabber, queue: DispatchQueue(label: "av"))
    guard session.canAddInput(input), session.canAddOutput(output) else {
        results.append(Result(method: "AVCaptureScreenInput", note: "session config failed")); return
    }
    session.addInput(input); session.addOutput(output)
    let img: CGImage? = await withCheckedContinuation { c in
        grabber.cont = c
        session.startRunning()
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { grabber.finish(nil) }
    }
    session.stopRunning()
    record("AVCaptureScreenInput (display)", img, kind: .display, info: info, error: img == nil ? "no frame in 5s" : nil)
}

// MARK: Main

@main
struct CaptureTest {
    static func main() async {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--out"), i + 1 < args.count { outDir = URL(fileURLWithPath: args[i + 1]) }
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let infoURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/GhostTerminal/marker.json")
        guard let data = try? Data(contentsOf: infoURL), let info = try? JSONDecoder().decode(MarkerInfo.self, from: data) else {
            print("No marker info at \(infoURL.path). Start the app first: GhostTerminal --marker")
            exit(2)
        }

        let permitted = CGPreflightScreenCaptureAccess()
        print("Screen Recording permission for this process: \(permitted ? "granted" : "NOT granted")")
        if !permitted {
            _ = CGRequestScreenCaptureAccess()
            print("macOS should now ask you to allow Screen Recording for the app running this tool. Allow it, then re-run.")
        }
        print("Ghost window \(info.ghostWindowID) sharingType=\(info.ghostSharingType) (0 = none); control window \(info.controlWindowID)\n")

        captureScreencaptureCLI(info: info)
        captureCoreGraphics(info: info)
        let listed = await captureScreenCaptureKit(info: info)
        await captureAVFoundation(info: info)

        let os = ProcessInfo.processInfo.operatingSystemVersionString
        var md = "| Method | Ghost marker | Control marker | Result | Note |\n|---|---|---|---|---|\n"
        func pct(_ d: Double?) -> String { d.map { String(format: "%.1f%%", min($0, 1) * 100) } ?? "–" }
        for r in results {
            md += "| \(r.method) | \(pct(r.ghost)) | \(pct(r.control)) | \(r.verdict) | \(r.note) |\n"
        }
        md += "\nGhost window listed by SCShareableContent (what share pickers use): \(listed.ghostListed.map { $0 ? "YES ❌" : "no ✅" } ?? "unknown")\n"
        md += "Control window listed: \(listed.controlListed.map { $0 ? "yes" : "NO (test invalid)" } ?? "unknown")\n"
        md += "\nmacOS \(os), \(Date())\n"
        print(md)
        try? md.write(to: outDir.appendingPathComponent("results.md"), atomically: true, encoding: .utf8)
        print("Images and results.md saved in \(outDir.path)")
    }
}
