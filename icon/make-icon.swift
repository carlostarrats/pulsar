// Draws the app icon: three strands twisting around a centre line like a
// helix, flat at the edges and swelling unevenly in the middle like a phrase
// of speech. Each strand has its own flat tone; where they cross, the nearer
// strand passes over the other with a small dark gap.
// Run: swift icon/make-icon.swift  (writes icon/AppIcon.icns and icon/icon.png)

import AppKit

let strands = 3
let cycles = 3.0                       // twists across the icon
let amplitude: CGFloat = 250           // tallest swell, at 1024px
let lineWidth: CGFloat = 36
let tones: [CGFloat] = [0.97, 0.93, 0.68]   // one flat shade per strand
let background = CGColor(gray: 0.05, alpha: 1)

/// How big the twist is across the icon (0…1): a big swell, then a smaller one.
func envelope(_ t: Double) -> Double {
    0.95 * exp(-pow((t - 0.42) / 0.16, 2)) + 0.55 * exp(-pow((t - 0.72) / 0.10, 2))
}

func draw(_ ctx: CGContext) {
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    ctx.addPath(CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil))
    ctx.clip()
    ctx.setFillColor(background); ctx.fill(tile)

    // Each strand is drawn once as an unbroken line. Then the stretches on
    // the near side of the twist (cos of the phase ≥ 0) are drawn again on
    // top with a dark gap around them. Any two strands cross with one near
    // and one far, so this gives clean over/under crossings, and every join
    // sits on the strand's own unbroken line, so there are no seams.
    var full: [[CGPoint]] = []
    var near: [(pts: [CGPoint], strand: Int)] = []
    for s in 0..<strands {
        let offset = Double(s) * 2 * .pi / Double(strands)
        var line: [CGPoint] = [], run: [CGPoint] = []
        for t in stride(from: 0.0, through: 1.0, by: 0.0005) {
            let e = envelope(t)
            let phase = 2 * .pi * cycles * t + offset
            let p = CGPoint(x: 100 + CGFloat(t) * 824, y: 512 + amplitude * CGFloat(e * sin(phase)))
            line.append(p)
            if cos(phase) >= 0 && e > 0.04 { run.append(p) }
            else if !run.isEmpty { near.append((run, s)); run = [] }
        }
        if !run.isEmpty { near.append((run, s)) }
        full.append(line)
    }

    func path(_ pts: ArraySlice<CGPoint>) -> CGPath { let p = CGMutablePath(); p.addLines(between: Array(pts)); return p }
    ctx.setLineJoin(.round); ctx.setLineCap(.butt)
    for (s, line) in full.enumerated().reversed() {
        ctx.addPath(path(line[...])); ctx.setStrokeColor(CGColor(gray: tones[s], alpha: 1))
        ctx.setLineWidth(lineWidth); ctx.strokePath()
    }
    for (pts, s) in near {
        // The dark gap stops short of the run's ends, where the strand turns
        // back and isn't crossing anything, so it doesn't notch its own curve.
        var gap = pts[...], cut: CGFloat = 0
        while gap.count > 2, cut < lineWidth { cut += hypot(gap[gap.startIndex + 1].x - gap.first!.x, gap[gap.startIndex + 1].y - gap.first!.y); gap = gap.dropFirst() }
        cut = 0
        while gap.count > 2, cut < lineWidth { cut += hypot(gap[gap.endIndex - 2].x - gap.last!.x, gap[gap.endIndex - 2].y - gap.last!.y); gap = gap.dropLast() }
        if gap.count > 2 {
            ctx.addPath(path(gap)); ctx.setStrokeColor(background); ctx.setLineWidth(lineWidth + 24); ctx.strokePath()
        }
        ctx.addPath(path(pts[...])); ctx.setStrokeColor(CGColor(gray: tones[s], alpha: 1))
        ctx.setLineWidth(lineWidth); ctx.strokePath()
    }
    // Where the twist is too small to see, the strands lie on top of each
    // other; finish those stretches as one plain line in the first tone.
    let quiet = stride(from: 0.0, through: 1.0, by: 0.0005).filter { envelope($0) >= 0.02 }
    let ends = CGMutablePath()
    ends.move(to: CGPoint(x: 60, y: 512)); ends.addLine(to: CGPoint(x: 100 + CGFloat(quiet.first!) * 824, y: 512))
    ends.move(to: CGPoint(x: 100 + CGFloat(quiet.last!) * 824, y: 512)); ends.addLine(to: CGPoint(x: 964, y: 512))
    ctx.addPath(ends); ctx.setStrokeColor(CGColor(gray: tones[0], alpha: 1)); ctx.setLineWidth(lineWidth); ctx.strokePath()
}

func bitmap(_ px: Int) -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
}

let here = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
// Draw at 4× and scale down, for clean edges where strands meet.
let big = bitmap(4096)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: big)
NSGraphicsContext.current!.cgContext.scaleBy(x: 4, y: 4)
draw(NSGraphicsContext.current!.cgContext)
NSGraphicsContext.restoreGraphicsState()
let bigImage = NSImage(size: NSSize(width: 4096, height: 4096)); bigImage.addRepresentation(big)
let master = bitmap(1024)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: master)
NSGraphicsContext.current!.imageInterpolation = .high
bigImage.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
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
