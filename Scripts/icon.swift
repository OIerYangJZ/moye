import AppKit

let output = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let representation = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: representation)
        let transform = NSAffineTransform(); transform.scale(by: CGFloat(pixels) / 1024); transform.concat()
        let background = NSBezierPath(roundedRect: NSRect(x: 60, y: 60, width: 904, height: 904), xRadius: 205, yRadius: 205)
        NSGradient(starting: NSColor(srgbRed: 0.20, green: 0.41, blue: 0.36, alpha: 1), ending: NSColor(srgbRed: 0.36, green: 0.59, blue: 0.50, alpha: 1))!.draw(in: background, angle: 70)
        let page = NSBezierPath(roundedRect: NSRect(x: 277, y: 232, width: 470, height: 565), xRadius: 35, yRadius: 35)
        NSColor(srgbRed: 0.97, green: 0.97, blue: 0.93, alpha: 1).setFill(); page.fill()
        NSColor(srgbRed: 0.25, green: 0.48, blue: 0.40, alpha: 1).setStroke()
        let m = NSBezierPath(); m.lineWidth = 34; m.lineCapStyle = .round; m.lineJoinStyle = .round
        m.move(to: NSPoint(x: 365, y: 483)); m.line(to: NSPoint(x: 365, y: 643)); m.line(to: NSPoint(x: 448, y: 555)); m.line(to: NSPoint(x: 531, y: 643)); m.line(to: NSPoint(x: 531, y: 483)); m.stroke()
        let arrow = NSBezierPath(); arrow.lineWidth = 25; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
        arrow.move(to: NSPoint(x: 634, y: 638)); arrow.line(to: NSPoint(x: 634, y: 493)); arrow.move(to: NSPoint(x: 589, y: 538)); arrow.line(to: NSPoint(x: 634, y: 493)); arrow.line(to: NSPoint(x: 679, y: 538)); arrow.stroke()
        let rule = NSBezierPath(); rule.lineWidth = 17; rule.lineCapStyle = .round
        NSColor(srgbRed: 0.69, green: 0.76, blue: 0.70, alpha: 1).setStroke()
        rule.move(to: NSPoint(x: 365, y: 390)); rule.line(to: NSPoint(x: 650, y: 390)); rule.stroke()
        rule.removeAllPoints(); rule.move(to: NSPoint(x: 365, y: 333)); rule.line(to: NSPoint(x: 555, y: 333)); rule.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try representation.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output).appendingPathComponent(filename))
    }
}
