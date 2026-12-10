// Draws the app icon: three overlapping waves on black, each lit at its
// crest and fading into the dark below, brighter toward the front.
// Run: swift icon/make-icon.swift  (writes icon/AppIcon.icns and icon/icon.png)

import AppKit

struct Peak { let c: Double; let w: Double; let h: Double }   // centre, width (0–1 across), height
struct Wave { let base: CGFloat; let peaks: [Peak] }

// Back to front.
let waves: [Wave] = [
    Wave(base: 590, peaks: [Peak(c: 0.30, w: 0.112, h: 154), Peak(c: 0.62, w: 0.104, h: 112), Peak(c: 0.85, w: 0.08, h: 56)]),
    Wave(base: 420, peaks: [Peak(c: 0.20, w: 0.088, h: 70), Peak(c: 0.50, w: 0.112, h: 196), Peak(c: 0.76, w: 0.096, h: 98)]),
    Wave(base: 250, peaks: [Peak(c: 0.36, w: 0.128, h: 182), Peak(c: 0.66, w: 0.096, h: 126)]),
]

func curve(_ w: Wave, _ left: CGFloat, _ right: CGFloat) -> [CGPoint] {
    stride(from: left, through: right, by: 2).map { x in
        let t = Double((x - left) / (right - left))
        let y = w.peaks.reduce(0.0) { $0 + $1.h * exp(-pow((t - $1.c) / $1.w, 2)) }
        return CGPoint(x: x, y: w.base + CGFloat(y))
    }
}

func draw(_ ctx: CGContext) {
    let gray = CGColorSpaceCreateDeviceGray()
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    ctx.addPath(CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil))
    ctx.clip()
    let bg = CGGradient(colorsSpace: gray, colors: [CGColor(gray: 0.06, alpha: 1), CGColor(gray: 0.02, alpha: 1)] as CFArray,
                        locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])

    for (k, w) in waves.enumerated() {
        let t = CGFloat(k) / CGFloat(waves.count - 1)
        let crest = 0.3 + (0.92 - 0.3) * t
        let pts = curve(w, 100, 924)
        let area = CGMutablePath()
        area.move(to: CGPoint(x: 100, y: 0))
        pts.forEach { area.addLine(to: $0) }
        area.addLine(to: CGPoint(x: 924, y: 0))
        area.closeSubpath()
        ctx.saveGState()
        ctx.addPath(area); ctx.clip()
        let top = w.base + CGFloat(w.peaks.map(\.h).max() ?? 0)
        let fade = CGGradient(colorsSpace: gray, colors: [CGColor(gray: crest, alpha: 1), CGColor(gray: 0.03, alpha: 1)] as CFArray,
                              locations: [0, 1])!
        ctx.drawLinearGradient(fade, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: w.base - 200),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }
}

func bitmap(_ px: Int) -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
}

let here = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let master = bitmap(1024)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: master)
draw(NSGraphicsContext.current!.cgContext)
NSGraphicsContext.restoreGraphicsState()
try! master.representation(using: .png, properties: [:])!.write(to: here.appendingPathComponent("icon.png"))

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.addRepresentation(master)
let names: [(Int, String)] = [(16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"), (128, "128x128"),
                              (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"), (512, "512x512"), (1024, "512x512@2x")]
for (px, name) in names {
    let rep = bitmap(px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent("icon_\(name).png"))
}

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", here.appendingPathComponent("AppIcon.icns").path]
try! p.run(); p.waitUntilExit()
print("wrote icon/AppIcon.icns and icon/icon.png")
