import AppKit

let dir = URL(fileURLWithPath: "Turnleaf.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
var bytes = Data()
func field(_ n: Int) -> Data {
    var x = UInt32(n).bigEndian
    return Data(bytes: &x, count: 4)
}
for (n, kind) in [
    (16, "icp4"), (32, "icp5"), (64, "icp6"), (128, "ic07"), (256, "ic08"), (512, "ic09"), (1024, "ic10"),
] {
    let b = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: b)
    let t = NSAffineTransform()
    t.scale(by: CGFloat(n) / 1024)
    t.concat()
    let bg = NSBezierPath(
        roundedRect: NSRect(x: 92, y: 92, width: 840, height: 840), xRadius: 192, yRadius: 192)
    NSGradient(
        starting: NSColor(srgbRed: 0.04, green: 0.18, blue: 0.60, alpha: 1),
        ending: NSColor(srgbRed: 0.08, green: 0.52, blue: 1.0, alpha: 1))!.draw(in: bg, angle: 50)
    for (points, color) in [
        ([NSPoint(x: 394, y: 685), NSPoint(x: 234, y: 517), NSPoint(x: 394, y: 349)], NSColor.white),
        ([NSPoint(x: 575, y: 718), NSPoint(x: 461, y: 305)], NSColor.white),
        ([NSPoint(x: 642, y: 685), NSPoint(x: 802, y: 517), NSPoint(x: 642, y: 349)], NSColor.white),
    ] {
        let p = NSBezierPath()
        p.lineWidth = 65
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        p.move(to: points[0])
        points.dropFirst().forEach { p.line(to: $0) }
        color.setStroke()
        p.stroke()
    }
    NSGraphicsContext.current = nil
    let data = b.representation(using: .png, properties: [:])!
    bytes += Data(kind.utf8) + field(data.count + 8) + data
}
try (Data("icns".utf8) + field(bytes.count + 8) + bytes).write(to: URL(fileURLWithPath: "Turnleaf.icns"))
