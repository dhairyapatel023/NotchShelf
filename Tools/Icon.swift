import AppKit

func paint() {
    let outer = NSBezierPath(roundedRect: NSRect(x: 92, y: 92, width: 840, height: 840),
                             xRadius: 190, yRadius: 190)
    let gradient = NSGradient(starting: NSColor(white: 0.22, alpha: 1),
                              ending: NSColor(white: 0.014, alpha: 1))!
    gradient.draw(in: outer, angle: -76)
    NSColor(white: 0.36, alpha: 1).setStroke()
    outer.lineWidth = 6
    outer.stroke()
    for index in 0...2 {
        let y = 356 + CGFloat(index * 137)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 512, y: y + 128))
        path.line(to: NSPoint(x: 777, y: y))
        path.line(to: NSPoint(x: 512, y: y - 128))
        path.line(to: NSPoint(x: 247, y: y))
        path.close()
        path.lineJoinStyle = .round
        NSColor(white: 0.04, alpha: 1).setStroke()
        path.lineWidth = 95
        path.stroke()
        let color = [NSColor(srgbRed: 0.97, green: 0.47, blue: 0.34, alpha: 1),
                     NSColor(srgbRed: 1, green: 0.69, blue: 0.53, alpha: 1),
                     NSColor(srgbRed: 1, green: 0.91, blue: 0.81, alpha: 1)][index]
        color.set()
        path.lineWidth = 44
        path.stroke()
        path.fill()
    }
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let factor = CGFloat(pixels) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: factor, y: factor)
        paint()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        let url = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name)
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }
}
