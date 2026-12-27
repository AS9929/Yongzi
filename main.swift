// Copyright © 2026 Max
// 主窗口只管理文件选择和进度，转换由独立进程完成。所有视图更新均在主线程执行。
import AppKit
import UniformTypeIdentifiers

final class Converter: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let root = Surface(frame: NSRect(x: 0, y: 0, width: 736, height: 618))
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 736, height: 618),
        styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
        backing: .buffered, defer: false)
    private let area = DropArea(frame: NSRect(x: 32, y: 106, width: 672, height: 144))
    private let settings = Surface(frame: NSRect(x: 32, y: 270, width: 672, height: 177))
    private let logPanel = NSPanel(
        contentRect: NSRect(x: 0, y: 0, width: 640, height: 340),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    private let logView = NSTextView()
    private lazy var about = AboutController()
    private let modes = ["both", "chinese", "english"]
    private let mode = NSSegmentedControl(
        labels: ["中英一起", "仅中文", "仅英文"], trackingMode: .selectOne, target: nil, action: nil)
    private let progress = NSProgressIndicator()
    private var inputs: [URL] = []
    private var output = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Desktop/字体/iOS27 转换结果")
    private var template =
        UserDefaults.standard.url(forKey: "ChineseTemplate")
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Application Support/local.fonts.PingFangConverter/PingFangUI.ttc")
    private var running = false
    private var controls: [NSButton] = []
    private lazy var selection = area.label(
        "拖入字体包或文件夹",
        NSRect(x: 100, y: 43, width: 408, height: 26), size: 18, weight: .semibold)
    private lazy var summary = area.label(
        "支持 RAR、ZIP 和旧版 PingFang.ttc",
        NSRect(x: 100, y: 78, width: 412, height: 22), color: .secondaryLabelColor)
    private lazy var templateName = settings.label(
        "", NSRect(x: 158, y: 79, width: 390, height: 23))
    private lazy var destination = settings.label(
        "", NSRect(x: 158, y: 139, width: 390, height: 23))
    private lazy var status = root.label(
        "等待选择文件", NSRect(x: 34, y: 470, width: 550, height: 24),
        weight: .medium)
    private lazy var start = button("开始转换", #selector(convert), root, 557, 545, 150)
    private lazy var chooseTemplate = button(
        "选择模板…", #selector(pickTemplate), settings, 552, 70, 106)

    private func button(
        _ title: String, _ action: Selector, _ parent: NSView, _ x: CGFloat,
        _ y: CGFloat, _ width: CGFloat
    ) -> NSButton {
        let control = NSButton(title: title, target: self, action: action)
        control.frame = NSRect(x: x, y: y, width: width, height: 38)
        parent.addSubview(control)
        return control
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = Product.title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.contentView = root
        configureMenu()
        let icon = NSImageView(frame: NSRect(x: 26, y: 32, width: 62, height: 62))
        icon.image = NSApp.applicationIconImage
        root.addSubview(icon)
        root.label(
            Product.title, NSRect(x: 98, y: 37, width: 405, height: 31),
            size: 23, weight: .bold)
        root.label(
            "iOS 27   ·   本机离线转换", NSRect(x: 99, y: 71, width: 350, height: 21),
            color: .secondaryLabelColor)
        let info = button("关于", #selector(showAbout), root, 612, 45, 94)
        info.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)
        info.imagePosition = .imageLeading
        info.isBordered = false

        area.dashed = true
        area.highlight(false)
        area.registerForDraggedTypes([.fileURL])
        area.accept = { [weak self] urls in self?.select(urls) }
        root.addSubview(area)
        area.symbol("tray.and.arrow.down", NSRect(x: 26, y: 42, width: 54, height: 54), size: 36)
        selection.toolTip = "可一次选择多个文件"
        summary.lineBreakMode = .byTruncatingTail
        let choose = button("选择文件…", #selector(pick), area, 522, 52, 126)
        choose.controlSize = .large

        settings.fill = .controlBackgroundColor
        settings.border = .separatorColor
        root.addSubview(settings)
        for (index, row) in [
            ("slider.horizontal.3", "转换模式"), ("doc.text", "中文模板"),
            ("folder", "保存位置"),
        ].enumerated() {
            let y = CGFloat(index * 59)
            settings.symbol(row.0, NSRect(x: 20, y: y + 17, width: 23, height: 23))
            settings.label(row.1, NSRect(x: 54, y: y + 20, width: 98, height: 22), weight: .medium)
            if index > 0 {
                settings.divider(at: y)
            }
        }
        mode.frame = NSRect(x: 154, y: 13, width: 330, height: 32)
        mode.selectedSegment = 0
        mode.target = self
        mode.action = #selector(refresh)
        settings.addSubview(mode)
        let change = button("更改位置…", #selector(changeFolder), settings, 552, 129, 106)
        controls = [choose, change]
        configureLog()
        progress.frame = NSRect(x: 34, y: 502, width: 668, height: 10)
        progress.style = .bar
        progress.isIndeterminate = false
        progress.doubleValue = 0
        root.addSubview(progress)
        let details = button("查看日志", #selector(showLog), root, 618, 460, 92)
        details.isBordered = false
        details.contentTintColor = .controlAccentColor
        root.label(
            "v\(Product.version)   ·   \(Product.copyright)",
            NSRect(x: 34, y: 556, width: 270, height: 21), size: 12,
            color: .secondaryLabelColor)
        let reveal = button("打开输出目录", #selector(openFolder), root, 398, 545, 151)
        reveal.controlSize = .large
        start.controlSize = .large
        start.keyEquivalent = "\r"
        refresh()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func configureMenu() {
        let menu = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "关于" + Product.title, action: #selector(showAbout),
            keyEquivalent: ""
        ).target = self
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "退出" + Product.title, action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = appMenu
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = menu
    }

    private func configureLog() {
        logPanel.title = "转换日志"
        logPanel.isReleasedWhenClosed = false
        let scroll = NSScrollView(frame: logPanel.contentView!.bounds)
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        logView.isEditable = false
        logView.isVerticallyResizable = true
        logView.autoresizingMask = [.width]
        logView.frame = scroll.contentView.bounds
        logView.textContainer?.widthTracksTextView = true
        logView.textContainerInset = NSSize(width: 12, height: 12)
        scroll.documentView = logView
        logPanel.contentView = scroll
        append("选择源文件后，此处将显示转换进度和校验结果。")
    }

    @objc private func showLog() {
        if !logPanel.isVisible {
            logPanel.center()
        }
        logPanel.makeKeyAndOrderFront(nil)
    }

    @objc private func showAbout() {
        about.show()
    }

    /// 在本机记住用户选择的模板位置，永不将文件写进应用包。
    @objc private func pickTemplate() {
        let panel = NSOpenPanel()
        panel.message = "选择自备的 232 项 CFF 格式 PingFangUI.ttc"
        panel.allowedContentTypes = [UTType(filenameExtension: "ttc") ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            template = url
            UserDefaults.standard.set(url, forKey: "ChineseTemplate")
            refresh()
        }
    }

    @objc private func refresh() {
        let chinese = modes[mode.selectedSegment] != "english"
        let available = FileManager.default.isReadableFile(atPath: template.path)
        chooseTemplate.isEnabled = !running && chinese
        templateName.stringValue = available ? template.lastPathComponent : "请选择 PingFangUI.ttc"
        templateName.toolTip = template.path
        templateName.textColor = chinese ? .labelColor : .disabledControlTextColor
        if !chinese {
            templateName.stringValue = "仅英文无需中文模板"
        }
        destination.stringValue = (output.path as NSString).abbreviatingWithTildeInPath
        destination.toolTip = output.path
        start.isEnabled = !running && !inputs.isEmpty && (!chinese || available)
        if !running {
            status.stringValue = inputs.isEmpty ? "等待选择文件" : "准备就绪"
            if chinese && !available {
                status.stringValue = "请先选择自备的中文模板"
            }
        }
    }

    private func select(_ urls: [URL]) {
        inputs = urls
        selection.stringValue = urls.count == 1 ? urls[0].lastPathComponent : "已选择 \(urls.count) 项"
        selection.toolTip = urls.map(\.path).joined(separator: "\n")
        summary.stringValue = "可重新拖入文件或点击右侧按钮更换"
        logView.string = ""
        append(urls.map(\.path).joined(separator: "\n"))
        progress.doubleValue = 0
        refresh()
    }

    @objc private func pick() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = ["rar", "zip", "ttc"].compactMap {
            UTType(filenameExtension: $0)
        }
        if panel.runModal() == .OK {
            select(panel.urls)
        }
    }

    @objc private func changeFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            output = url
            refresh()
        }
    }

    @objc private func openFolder() {
        do {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            NSWorkspace.shared.open(output)
        } catch {
            append(error.localizedDescription)
        }
    }

    private func append(_ line: String) {
        if running {
            status.stringValue = line
            status.toolTip = line
        }
        logView.textStorage?.append(
            NSAttributedString(
                string: line + "\n",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.textColor,
                ]))
        logView.scrollToEndOfDocument(nil)
    }

    private func busy(_ active: Bool, _ message: String) {
        running = active
        mode.isEnabled = !active
        area.enabled = !active
        for button in controls {
            button.isEnabled = !active
        }
        refresh()
        status.stringValue = message
        progress.isIndeterminate = active
        if active {
            progress.startAnimation(nil)
        } else {
            progress.stopAnimation(nil)
            progress.doubleValue = message == "转换完成" ? 100 : 0
        }
    }

    @objc private func convert() {
        guard !running, !inputs.isEmpty else { return }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = Bundle.main.resourceURL?.appendingPathComponent(
            "FontEngine/FontEngine")
        process.arguments =
            [
                "--output", output.path, "--mode", modes[mode.selectedSegment], "--template",
                template.path,
            ] + inputs.map(\.path)
        process.standardOutput = pipe
        process.standardError = pipe
        logView.string = ""
        busy(true, "正在转换，请稍候…")
        do {
            try process.run()
        } catch {
            append(error.localizedDescription)
            busy(false, "启动失败")
            return
        }
        // 后台持续排空管道，按换行分割，避免中文 UTF-8 在两个数据块之间被截断。
        DispatchQueue.global(qos: .userInitiated).async {
            var pending = Data()
            while true {
                let chunk = pipe.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                pending.append(chunk)
                while let end = pending.firstIndex(of: 10) {
                    let line = String(decoding: pending[..<end], as: UTF8.self)
                    pending.removeSubrange(...end)
                    DispatchQueue.main.async { self.append(line) }
                }
            }
            process.waitUntilExit()
            let rest = String(decoding: pending, as: UTF8.self)
            DispatchQueue.main.async {
                if !rest.isEmpty { self.append(rest) }
                self.busy(false, process.terminationStatus == 0 ? "转换完成" : "有项目未完成，请查看日志")
            }
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if running {
            status.stringValue = "转换中，请完成后再关闭"
        }
        if !running {
            logPanel.close()
        }
        return !running
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        return windowShouldClose(window) ? .terminateNow : .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

let application = NSApplication.shared
let converter = Converter()
application.setActivationPolicy(.regular)
application.delegate = converter
application.run()
