// swift Icon.swift /absolute/path/Rally.iconset
import AppKit

guard CommandLine.arguments.count == 2 else { fatalError("Expected an output .iconset directory") }
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

func icon(_ pixels: Int) -> NSBitmapImageRep {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = graphics
    let context = graphics.cgContext
    let ratio = CGFloat(pixels) / 1024
    context.scaleBy(x: ratio, y: ratio)
    context.setShouldAntialias(true)
    func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
        NSColor(srgbRed: r/255, green: g/255, blue: b/255, alpha: 1)
    }
    let panel = NSBezierPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                             xRadius: 189, yRadius: 189)
    NSGradient(starting: rgb(8, 19, 37), ending: rgb(24, 57, 80))!.draw(in: panel, angle: 72)
    panel.lineWidth = 7
    rgb(48, 89, 113).setStroke()
    panel.stroke()

    let cyan = rgb(64, 213, 246)
    let lime = rgb(194, 248, 76)
    if pixels >= 64 {
        let grid = NSBezierPath()
        for i in -3...3 {
            let v = 512 + CGFloat(i) * 93
            grid.move(to: CGPoint(x: v, y: 216))
            grid.line(to: CGPoint(x: v, y: 808))
            grid.move(to: CGPoint(x: 216, y: v))
            grid.line(to: CGPoint(x: 808, y: v))
        }
        grid.lineWidth = 4
        cyan.withAlphaComponent(0.12).setStroke()
        grid.stroke()
    }
    let scan = NSBezierPath()
    scan.move(to: CGPoint(x: 211, y: 479))
    for point in [CGPoint(x: 310, y: 479), CGPoint(x: 402, y: 682),
                  CGPoint(x: 514, y: 320), CGPoint(x: 587, y: 479),
                  CGPoint(x: 657, y: 479), CGPoint(x: 734, y: 648)] {
        scan.line(to: point)
    }
    scan.lineCapStyle = .round
    scan.lineJoinStyle = .round
    scan.lineWidth = pixels < 64 ? 70 : 55
    cyan.setStroke()
    scan.stroke()
    let ball = NSBezierPath(ovalIn: CGRect(x: 627, y: 541, width: 214, height: 214))
    ball.lineWidth = 24
    rgb(19, 46, 65).setStroke()
    ball.stroke()
    NSGradient(starting: lime, ending: rgb(239, 255, 159))!.draw(in: ball, angle: 100)
    graphics.flushGraphics()
    return bitmap
}

for size in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let file = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        let image = icon(size * scale)
        let payload = image.representation(using: .png, properties: [:])!
        let decoded = NSBitmapImageRep(data: payload)!
        precondition(decoded.pixelsWide == size * scale && decoded.pixelsHigh == size * scale)
        precondition(decoded.colorAt(x: 0, y: 0)!.alphaComponent == 0)
        precondition(decoded.colorAt(x: size * scale / 2, y: size * scale / 2)!.alphaComponent == 1)
        try payload.write(to: directory.appendingPathComponent(file), options: .atomic)
    }
}
