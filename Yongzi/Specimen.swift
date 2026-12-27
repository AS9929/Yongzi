// Copyright © 2026 Max
// 字体样张。直接用字体包里的轮廓绘制，未转换的部分只描边，已转换的部分填墨。
import AppKit
import CoreText

/// 一套字体的预览文件。多个字重可能共用同一套轮廓。
struct Faces {
    var weights: [String: CTFont] = [:]
    var english: CTFont?
    var outlines = 0
}

/// 从单字体文件直接创建字体，不经名称查找，避免被系统里的同名苹方替换。
func loadFont(_ path: String?) -> CTFont? {
    guard let path, let provider = CGDataProvider(url: URL(fileURLWithPath: path) as CFURL),
        let font = CGFont(provider)
    else { return nil }
    return CTFontCreateWithGraphicsFont(font, 12, nil, nil)
}

/// 返回以基线左端为原点的文字轮廓。字体缺字时由系统字体补上。
func outline(_ text: String, _ font: CTFont?, _ size: CGFloat) -> (
    path: CGPath, ascent: CGFloat, descent: CGFloat, width: CGFloat
) {
    let sized =
        font.map { CTFontCreateCopyWithAttributes($0, size, nil, nil) }
        ?? NSFont.systemFont(ofSize: size) as CTFont
    let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: text, attributes: [.font: sized]))
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
        let attributes = CTRunGetAttributes(run) as NSDictionary
        guard let value = attributes[kCTFontAttributeName] else { continue }
        let face = value as! CTFont
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(), &glyphs)
        CTRunGetPositions(run, CFRange(), &positions)
        for (glyph, position) in zip(glyphs, positions) {
            var shift = CGAffineTransform(translationX: position.x, y: position.y)
            if let shape = CTFontCreatePathForGlyph(face, glyph, &shift) {
                path.addPath(shape)
            }
        }
    }
    return (path, ascent, descent, width)
}

final class SpecimenView: NSView {
    struct Line {
        let text: String
        let font: CTFont?
        let size: CGFloat
    }

    static let inset: CGFloat = 32
    var lines: [Line] = [] {
        didSet {
            layout = nil
            needsDisplay = true
        }
    }
    private var layout: (size: CGSize, block: CGPath, width: CGFloat)?
    private var ink: CGFloat = 0
    private var target: CGFloat = 0
    private var timer: Timer?

    /// 填墨比例从左到右推进。系统开启「减弱动态效果」时直接到位。
    func setInk(_ value: CGFloat, animated: Bool) {
        target = value
        if !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            timer?.invalidate()
            timer = nil
            ink = value
            needsDisplay = true
            return
        }
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) {
            [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            let rest = self.target - self.ink
            if abs(rest) < 0.002 {
                self.ink = self.target
                timer.invalidate()
                self.timer = nil
            } else {
                self.ink += rest * 0.16
            }
            self.needsDisplay = true
        }
    }

    /// 排好的轮廓在文字和窗口尺寸不变时复用，填墨动画只需重画。
    private func arrange() -> (size: CGSize, block: CGPath, width: CGFloat) {
        if let layout, layout.size == bounds.size { return layout }
        let room = bounds.width - Self.inset * 2
        let gap: CGFloat = 14
        // 过宽的行整体缩小，保持各行原有的字号比例。
        var shapes = lines.map { outline($0.text, $0.font, $0.size) }
        let scale = min(1, room / max(1, shapes.map(\.width).max() ?? 1))
        shapes = shapes.map { ($0.path, $0.ascent * scale, $0.descent * scale, $0.width * scale) }
        let height =
            shapes.reduce(0) { $0 + $1.ascent + $1.descent } + gap * CGFloat(shapes.count - 1)
        var top = bounds.midY + height / 2
        let block = CGMutablePath()
        for shape in shapes {
            let place = CGAffineTransform(translationX: Self.inset, y: top - shape.ascent)
                .scaledBy(x: scale, y: scale)
            block.addPath(shape.path, transform: place)
            top -= shape.ascent + shape.descent + gap
        }
        // 笔画互相重叠的字体先合并轮廓，描边才不会露出内部的线。
        // 合并轮廓需要 macOS 13，更早的系统直接描边。
        var merged: CGPath = block
        if #available(macOS 13.0, *) {
            merged = block.normalized(using: .winding)
        }
        let result = (bounds.size, merged, shapes.map(\.width).max() ?? 0)
        layout = result
        return result
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, !lines.isEmpty else { return }
        let (_, block, width) = arrange()
        let edge = Self.inset + width * ink
        if ink < 1 {
            context.saveGState()
            context.clip(to: CGRect(x: edge, y: 0, width: bounds.width, height: bounds.height))
            context.addPath(block)
            context.setStrokeColor(NSColor.tertiaryLabelColor.cgColor)
            context.setLineWidth(1)
            context.strokePath()
            context.restoreGState()
        }
        if ink > 0 {
            context.clip(to: CGRect(x: 0, y: 0, width: edge, height: bounds.height))
            context.addPath(block)
            context.setFillColor(NSColor.labelColor.cgColor)
            context.fillPath()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// 字重选择。每个按钮用对应字重的轮廓画一个「永」，相同的轮廓说明系统会共用同一个字重。
final class WeightButton: NSButton {
    let key: String
    var face: CTFont? { didSet { needsDisplay = true } }
    var chosen = false {
        didSet {
            needsDisplay = true
            setAccessibilityValue(chosen ? "已选中" : "")
        }
    }

    init(key: String, name: String, target: AnyObject, action: Selector) {
        self.key = key
        super.init(frame: .zero)
        title = name
        self.target = target
        self.action = action
        isBordered = false
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 58).isActive = true
        heightAnchor.constraint(equalToConstant: 68).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let glyph = outline("永", face, 30)
        context.saveGState()
        context.translateBy(x: (bounds.width - glyph.width) / 2, y: 34)
        context.scaleBy(x: 1, y: -1)
        context.addPath(glyph.path)
        context.setFillColor((chosen ? NSColor.labelColor : .secondaryLabelColor).cgColor)
        context.fillPath()
        context.restoreGState()
        let label = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: chosen ? .semibold : .regular),
                .foregroundColor: chosen ? NSColor.labelColor : .secondaryLabelColor,
            ])
        label.draw(at: NSPoint(x: (bounds.width - label.size().width) / 2, y: 44))
        if chosen {
            NSColor.labelColor.setFill()
            NSRect(x: bounds.midX - 9, y: 63, width: 18, height: 2).fill()
        }
    }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// 样张底色。拖入文件时略微着色。
final class Paper: NSView {
    var highlighted = false { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        if highlighted {
            NSColor.controlAccentColor.withAlphaComponent(0.09).setFill()
            bounds.fill(using: .sourceOver)
        }
    }
}

/// 整个窗口都接收拖入的本地文件。转换期间暂停，防止改写当前批次。
final class DropView: NSView {
    var accept: (([URL]) -> Void)?
    var hover: ((Bool) -> Void)?
    var enabled = true

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard enabled else { return [] }
        hover?(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        hover?(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        hover?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard enabled,
            let urls = sender.draggingPasteboard.readObjects(
                forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
            ) as? [URL], !urls.isEmpty
        else { return false }
        accept?(urls)
        return true
    }
}
