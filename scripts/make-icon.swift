import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let variants = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]
for (points, scale) in variants {
    let pixels = points * scale
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(pixels) / 512, y: CGFloat(pixels) / 512)
    let shape = NSBezierPath(roundedRect: NSRect(x: 24, y: 24, width: 464, height: 464), xRadius: 105, yRadius: 105)
    NSGradient(starting: NSColor(calibratedRed: 0.25, green: 0.48, blue: 0.40, alpha: 1),
        ending: NSColor(calibratedRed: 0.13, green: 0.29, blue: 0.25, alpha: 1))!.draw(in: shape, angle: -90)
    for row in 0..<3 {
        for column in 0..<3 {
            let rect = NSRect(x: 112 + column * 102, y: 112 + row * 102, width: 84, height: 84)
            (row == 1 && column == 1 ? NSColor(calibratedRed: 0.98, green: 0.79, blue: 0.40, alpha: 1) : NSColor.white.withAlphaComponent(0.9)).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 20, yRadius: 20).fill()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    let suffix = scale == 2 ? "@2x" : ""
    try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
}
