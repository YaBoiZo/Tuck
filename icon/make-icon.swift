// Renders Tuck's app icon: a flat graphite tile with a menu bar strip whose
// items slide under a thin chevron. Usage: ./make-icon <outdir>
import AppKit

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    // macOS icon grid: 824pt tile inside 1024 canvas.
    let tile = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let path = NSBezierPath(roundedRect: tile, xRadius: 185 * s, yRadius: 185 * s)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.shadowBlurRadius = 24 * s
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor(srgbRed: 0.13, green: 0.13, blue: 0.145, alpha: 1).setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()
    // Hairline edge.
    NSColor.white.withAlphaComponent(0.08).setStroke()
    path.lineWidth = 3 * s
    path.stroke()

    let cy = tile.midY
    // Three menu bar items: the two on the left fade as they tuck away.
    let dot: CGFloat = 92 * s
    let xs: [CGFloat] = [470, 600, 730]
    let alphas: [CGFloat] = [0.22, 0.5, 1]
    for (x, a) in zip(xs, alphas) {
        NSColor.white.withAlphaComponent(a).setFill()
        NSBezierPath(roundedRect: NSRect(x: x * s - dot / 2, y: cy - dot / 2, width: dot, height: dot),
                     xRadius: 26 * s, yRadius: 26 * s).fill()
    }
    // The chevron they slide under.
    let c = NSBezierPath()
    c.move(to: NSPoint(x: 360 * s, y: cy + 120 * s))
    c.line(to: NSPoint(x: 270 * s, y: cy))
    c.line(to: NSPoint(x: 360 * s, y: cy - 120 * s))
    c.lineWidth = 34 * s
    c.lineCapStyle = .round
    c.lineJoinStyle = .round
    NSColor.white.setStroke()
    c.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let out = CommandLine.arguments[1]
let set = out + "/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! render(px).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(set)/icon_\(name).png"))
}
try! render(1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/AppIcon-1024.png"))
