// 用系统字体绘制应用图标，所有尺寸以实际像素输出。
import AppKit

let directory = URL(fileURLWithPath: "build/Font.iconset")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        let unit = CGFloat(pixels) / 1024
        context.cgContext.scaleBy(x: unit, y: unit)
        let tile = NSBezierPath(
            roundedRect: NSRect(x: 92, y: 92, width: 840, height: 840),
            xRadius: 186, yRadius: 186)
        let gradient = NSGradient(
            starting: NSColor(red: 0.12, green: 0.24, blue: 0.55, alpha: 1),
            ending: NSColor(red: 0.14, green: 0.61, blue: 0.94, alpha: 1))
        gradient?.draw(in: tile, angle: 65)
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 620, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let text = NSAttributedString(string: "字", attributes: style)
        let bounds = text.size()
        text.draw(at: NSPoint(x: (1024 - bounds.width) / 2, y: (1024 - bounds.height) / 2))
        NSGraphicsContext.current = nil
        let suffix = scale == 1 ? "" : "@2x"
        let file = directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: file)
    }
}
