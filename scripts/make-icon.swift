// 生成应用图标：深色底、额度环和一条上升的走势线。
// 用法：swift scripts/make-icon.swift Resources/AppIcon.icns
import AppKit

let canvas: CGFloat = 1_024
let sizes = [16, 32, 128, 256, 512]
let center = CGPoint(x: 512, y: 496)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha)
}

func arc(from start: CGFloat, to end: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    path.appendArc(withCenter: center, radius: 272, startAngle: start, endAngle: end, clockwise: true)
    path.lineWidth = 66
    path.lineCapStyle = .round
    return path
}

func drawIcon() {
    let base = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: color(0x3A3170), ending: color(0x17132F))?.draw(in: base, angle: -90)

    // 额度环：缺口朝下，已用部分从绿渐变到橙。
    let (start, end, used): (CGFloat, CGFloat, CGFloat) = (222, -42, 0.74)
    color(0xFFFFFF, 0.14).setStroke()
    arc(from: start, to: end).stroke()
    let steps = 120
    let (green, amber) = (color(0x2FD07F), color(0xFFB224))
    let sweep = (start - end) * used
    for step in 0..<steps {
        let from = start - sweep * CGFloat(step) / CGFloat(steps)
        let to = start - sweep * CGFloat(step + 1) / CGFloat(steps)
        let blended = green.blended(withFraction: CGFloat(step) / CGFloat(steps - 1), of: amber) ?? amber
        blended.setStroke()
        let segment = arc(from: from, to: to - 0.4)
        segment.lineCapStyle = step == 0 || step == steps - 1 ? .round : .butt
        segment.stroke()
    }

    // 走势线。
    let points = [(372, 414), (452, 474), (522, 438), (644, 566)].map { CGPoint(x: $0.0, y: $0.1) }
    let line = NSBezierPath()
    line.move(to: points[0])
    points.dropFirst().forEach(line.line)
    line.lineWidth = 42
    line.lineCapStyle = .round
    line.lineJoinStyle = .round
    NSColor.white.setStroke()
    line.stroke()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: points[3].x - 40, y: points[3].y - 40, width: 80, height: 80)).fill()
}

func png(pixels: Int) -> Data? {
    guard
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: bitmap)
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(pixels) / canvas, y: CGFloat(pixels) / canvas)
    drawIcon()
    return bitmap.representation(using: .png, properties: [:])
}

guard CommandLine.arguments.count == 2 else { fatalError("缺少输出路径") }
let output = URL(filePath: CommandLine.arguments[1])
let iconset = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for size in sizes {
    try png(pixels: size)?.write(to: iconset.appending(path: "icon_\(size)x\(size).png"))
    try png(pixels: size * 2)?.write(to: iconset.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(filePath: "/usr/bin/iconutil")
tool.arguments = ["--convert", "icns", "--output", output.path, iconset.path]
try tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
