// 绘制应用图标并写入资源目录，在仓库根目录运行 swift Scripts/make-icon.swift。
// 白底上一个「永」，左半只描边，右半填墨，对应转换前后。所有尺寸以实际像素输出。
import AppKit
import CoreText

// iOS 的图标由系统裁切圆角，画满整张。
func render(pixels: Int, solid: Bool, fullBleed: Bool) -> NSBitmapImageRep {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = graphics
    let context = graphics.cgContext
    let unit = CGFloat(pixels) / 1024
    context.scaleBy(x: unit, y: unit)

    let frame =
        fullBleed
        ? CGRect(x: 0, y: 0, width: 1024, height: 1024)
        : CGRect(x: 100, y: 100, width: 824, height: 824)
    let corner: CGFloat = fullBleed ? 0 : 185
    let tile = CGPath(roundedRect: frame, cornerWidth: corner, cornerHeight: corner, transform: nil)
    context.saveGState()
    if !fullBleed {
        context.setShadow(
            offset: CGSize(width: 0, height: -10 * unit), blur: 24 * unit,
            color: CGColor(gray: 0, alpha: 0.3))
    }
    context.addPath(tile)
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fillPath()
    context.restoreGState()
    context.addPath(tile)
    context.clip()
    let shade = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceGray(),
        colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 0.91, alpha: 1)] as CFArray,
        locations: nil)!
    context.drawLinearGradient(
        shade, start: CGPoint(x: 0, y: frame.maxY), end: CGPoint(x: 0, y: frame.minY), options: [])

    // 小尺寸下描边会糊成一片，改为整字填墨。
    // 系统界面字体本身没有汉字，取它为「永」回退到的中文字体。
    let base =
        NSFont.systemFont(ofSize: fullBleed ? 720 : 600, weight: solid ? .bold : .semibold)
        as CTFont
    let font = CTFontCreateForString(base, "永" as CFString, CFRange(location: 0, length: 1))
    var glyph = CGGlyph(0)
    var character = Array("永".utf16)
    CTFontGetGlyphsForCharacters(font, &character, &glyph, 1)
    let shape = CTFontCreatePathForGlyph(font, glyph, nil)!
    let box = shape.boundingBoxOfPath
    var center = CGAffineTransform(translationX: 512 - box.midX, y: 512 - box.midY)
    // 笔画互相重叠，先合并成单一轮廓，描边才不会露出内部的线。
    let path = shape.copy(using: &center)!.normalized(using: .winding)
    let ink = CGColor(gray: 0.08, alpha: 1)
    let split: CGFloat = solid ? 0 : 512
    context.saveGState()
    context.clip(to: CGRect(x: 0, y: 0, width: split, height: 1024))
    context.addPath(path)
    context.setStrokeColor(ink)
    context.setLineWidth(13)
    context.strokePath()
    context.restoreGState()
    context.clip(to: CGRect(x: split, y: 0, width: 1024 - split, height: 1024))
    context.addPath(path)
    context.setFillColor(ink)
    context.fillPath()

    NSGraphicsContext.current = nil
    return bitmap
}

let directory = URL(fileURLWithPath: "Yongzi/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let bitmap = render(pixels: size * scale, solid: size < 128, fullBleed: false)
        let suffix = scale == 1 ? "" : "@2x"
        let file = directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: file)
    }
}

let mobile = URL(fileURLWithPath: "iOS/App/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: mobile, withIntermediateDirectories: true)
try render(pixels: 1024, solid: false, fullBleed: true).representation(
    using: .png, properties: [:])!
    .write(to: mobile.appendingPathComponent("icon.png"))

// iOS 版「关于」页里显示的图标。
let mark = URL(fileURLWithPath: "iOS/App/Assets.xcassets/Mark.imageset")
try FileManager.default.createDirectory(at: mark, withIntermediateDirectories: true)
try render(pixels: 288, solid: false, fullBleed: true).representation(
    using: .png, properties: [:])!
    .write(to: mark.appendingPathComponent("mark.png"))
