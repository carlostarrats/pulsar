// Draws the app icon: stacked waveform lines, white on black.
// Run: swift icon/make-icon.swift  (writes icon/AppIcon.icns)

import AppKit

let size = 1024
let here = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()

var seed: UInt64 = 0x5eed_1234
func rand() -> Double {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return Double(seed >> 11) / Double(1 << 53)
}

func draw(_ ctx: CGContext) {
    let s = CGFloat(size)
    // Rounded square on a transparent canvas, macOS icon proportions.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.addPath(shape)
    ctx.setFillColor(CGColor(gray: 0.04, alpha: 1))
    ctx.fillPath()
    ctx.addPath(shape)
    ctx.clip()

    let lines = 18
    let left: CGFloat = 230, right: CGFloat = 794
    let top: CGFloat = 700, bottom: CGFloat = 250
    let gap = (top - bottom) / CGFloat(lines - 1)

    // Back (top) line first; each nearer line covers what's behind it.
    for k in 0..<lines {
        let base = top - CGFloat(k) * gap
        let bumps = (0..<4).map { _ in (c: 0.5 + (rand() - 0.5) * 0.35, w: 0.025 + rand() * 0.05, h: 0.4 + rand() * 0.9) }
        let path = CGMutablePath()
        var pts: [CGPoint] = []
        var x = left
        while x <= right {
            let t = Double((x - left) / (right - left))
            // Quiet at the edges, busy in the middle.
            let env = exp(-pow((t - 0.5) / 0.17, 2))
            var y = 0.0
            for b in bumps { y += b.h * exp(-pow((t - b.c) / b.w, 2)) }
            y = y * env * 52 + (rand() - 0.5) * 2.5 * (0.3 + env)
            pts.append(CGPoint(x: x, y: base + CGFloat(max(y, 0))))
            x += 4
        }
        path.move(to: CGPoint(x: left, y: base - gap * 2))
        pts.forEach { path.addLine(to: $0) }
        path.addLine(to: CGPoint(x: right, y: base - gap * 2))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.setFillColor(CGColor(gray: 0.04, alpha: 1))
        ctx.fillPath()

        let line = CGMutablePath()
        line.addLines(between: pts)
        ctx.addPath(line)
        ctx.setStrokeColor(CGColor(gray: 0.96, alpha: 1))
        ctx.setLineWidth(5.5)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.strokePath()
    }
    _ = s
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
draw(NSGraphicsContext.current!.cgContext)
NSGraphicsContext.restoreGraphicsState()

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let master = NSImage(size: NSSize(width: size, height: size))
master.addRepresentation(rep)
for px in [16, 32, 64, 128, 256, 512, 1024] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                             bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    NSGraphicsContext.current!.imageInterpolation = .high
    master.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    let png = r.representation(using: .png, properties: [:])!
    let names: [(Int, String)] = [(16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"),
                                  (128, "128x128"), (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"),
                                  (512, "512x512"), (1024, "512x512@2x")]
    for (p, n) in names where p == px { try! png.write(to: iconset.appendingPathComponent("icon_\(n).png")) }
}
try! rep.representation(using: .png, properties: [:])!.write(to: here.appendingPathComponent("icon.png"))

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", here.appendingPathComponent("AppIcon.icns").path]
try! p.run(); p.waitUntilExit()
print("wrote icon/AppIcon.icns and icon/icon.png")
