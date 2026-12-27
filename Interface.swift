// Copyright © 2026 Max
// 通用界面组件与应用信息。版本、署名和版权均从应用包元数据读取。
import AppKit

enum Product {
    static let title = value("CFBundleDisplayName")
    static let developer = value("DeveloperName")
    static let copyright = value("NSHumanReadableCopyright")
    static let version = value("CFBundleShortVersionString")
    static let build = value("CFBundleVersion")

    private static func value(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
    }
}

/// 使用顶部作为布局原点。颜色在系统外观切换时重新解析。
class Surface: NSView {
    override var isFlipped: Bool { true }
    var fill: NSColor = .clear { didSet { needsDisplay = true } }
    var border: NSColor = .clear { didSet { needsDisplay = true } }
    var dashed = false
    var radius: CGFloat = 14

    override func draw(_ dirtyRect: NSRect) {
        let line = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius)
        fill.setFill()
        line.fill()
        if dashed {
            line.setLineDash([6, 4], count: 2, phase: 0)
        }
        border.setStroke()
        line.stroke()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    @discardableResult
    func label(
        _ title: String, _ rect: NSRect, size: CGFloat = 13,
        weight: NSFont.Weight = .regular, color: NSColor = .labelColor
    ) -> NSTextField {
        let field = NSTextField(labelWithString: title)
        field.frame = rect
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.lineBreakMode = .byTruncatingMiddle
        addSubview(field)
        return field
    }

    func symbol(_ name: String, _ rect: NSRect, size: CGFloat = 16) {
        let image = NSImageView(frame: rect)
        image.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        image.symbolConfiguration = .init(pointSize: size, weight: .medium)
        image.contentTintColor = .controlAccentColor
        addSubview(image)
    }

    func divider(at y: CGFloat) {
        let line = NSBox(frame: NSRect(x: 54, y: y, width: bounds.width - 72, height: 1))
        line.boxType = .separator
        addSubview(line)
    }
}

/// 只接收本地文件 URL。转换期间暂停拖入，防止改写当前批次。
final class DropArea: Surface {
    var accept: (([URL]) -> Void)?
    var enabled = true

    func highlight(_ active: Bool) {
        fill = NSColor.controlAccentColor.withAlphaComponent(active ? 0.15 : 0.055)
        border = NSColor.controlAccentColor.withAlphaComponent(active ? 0.95 : 0.45)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard enabled else { return [] }
        highlight(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        highlight(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        highlight(false)
        guard enabled,
            let urls = sender.draggingPasteboard.readObjects(
                forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
            ) as? [URL], !urls.isEmpty
        else { return false }
        accept?(urls)
        return true
    }
}

/// 关于窗口单独持有许可证视图，不影响后台转换和进度刷新。
final class AboutController: NSObject {
    private let panel = NSPanel(
        contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
        styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let tabs = NSSegmentedControl(
        labels: ["应用说明", "MIT 许可", "第三方组件"], trackingMode: .selectOne, target: nil, action: nil)
    private let body = NSTextView()

    override init() {
        super.init()
        panel.title = "关于" + Product.title
        panel.isReleasedWhenClosed = false
        let view = Surface(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
        panel.contentView = view
        let icon = NSImageView(frame: NSRect(x: 20, y: 14, width: 86, height: 86))
        icon.image = NSApp.applicationIconImage
        view.addSubview(icon)
        view.label(
            Product.title, NSRect(x: 118, y: 24, width: 340, height: 28), size: 21, weight: .bold)
        view.label(
            "版本 \(Product.version) (\(Product.build))    ·    开发者 \(Product.developer)",
            NSRect(x: 118, y: 58, width: 350, height: 22), color: .secondaryLabelColor)
        tabs.frame = NSRect(x: 20, y: 110, width: 460, height: 30)
        tabs.selectedSegment = 0
        tabs.target = self
        tabs.action = #selector(refresh)
        view.addSubview(tabs)
        let scroll = NSScrollView(frame: NSRect(x: 24, y: 154, width: 452, height: 190))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        body.isEditable = false
        body.drawsBackground = false
        body.frame = scroll.contentView.bounds
        body.autoresizingMask = [.width]
        body.textContainer?.widthTracksTextView = true
        body.isVerticallyResizable = true
        scroll.documentView = body
        view.addSubview(scroll)
        let footer = view.label(
            Product.copyright, NSRect(x: 20, y: 362, width: 460, height: 22),
            size: 12, color: .secondaryLabelColor)
        footer.alignment = .center
    }

    @objc private func refresh() {
        if tabs.selectedSegment == 0 {
            body.string = """
                将旧版中文集合和配套英文字体转换为适用于 iOS 27 的字体文件。应用仅在本机读写文件，不上传字体，也不修改设备系统。

                源码采用 MIT 许可。字体、模板和转换结果不在代码许可范围内，请确认你有权使用、修改和分发相关字体。

                本工具为独立项目，与 Apple 和 lara-f2 无隶属关系。设备兼容性需另行验证。
                """
        } else {
            let name = tabs.selectedSegment == 1 ? "LICENSE" : "ThirdParty"
            if let file = Bundle.main.url(forResource: name, withExtension: "txt"),
                let text = try? String(contentsOf: file, encoding: .utf8)
            {
                body.string = text
            } else {
                body.string = "无法读取许可文件，请检查应用包。"
            }
        }
        body.font = .systemFont(ofSize: 13)
        body.textColor = .labelColor
        body.scrollToBeginningOfDocument(nil)
    }

    func show() {
        tabs.selectedSegment = 0
        refresh()
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }
}
