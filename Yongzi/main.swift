// Copyright © 2026 Max
// 主窗口上半部是字体样张，下半部是转换设置。转换由独立进程完成，界面只在主线程更新。
import AppKit
import UniformTypeIdentifiers

private func label(
    _ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular,
    color: NSColor = .labelColor
) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.font = .systemFont(ofSize: size, weight: weight)
    field.textColor = color
    field.lineBreakMode = .byTruncatingMiddle
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return field
}

final class Converter: NSObject, NSApplicationDelegate, NSWindowDelegate {
    enum Stage { case empty, reading, ready, converting, done }

    static let title =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "永字"
    private static let weightNames = [
        ("ultralight", "极细"), ("thin", "纤细"), ("light", "细体"), ("regular", "常规"),
        ("medium", "中黑"), ("semibold", "中粗"), ("bold", "粗体"), ("heavy", "特粗"),
    ]
    private static let modes = ["both", "chinese", "english"]

    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 720, height: 610),
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
        backing: .buffered, defer: false)
    private let root = DropView()
    private let paper = Paper()
    private let specimen = SpecimenView()
    private let packName = label("", weight: .semibold)
    private let packMenu = NSPopUpButton()
    private let compare = NSSegmentedControl(
        labels: ["原字体", "转换结果"], trackingMode: .selectOne, target: nil, action: nil)
    private let header = NSStackView()
    private let invitation = NSStackView()
    private let weights = NSStackView()
    private let status = label("", color: .secondaryLabelColor)
    private let mode = NSPopUpButton()
    private let templateField = label("")
    private let outputField = label("")
    private lazy var change = button("更换…", #selector(pick))
    private lazy var logLink = button("查看日志", #selector(showLog))
    private lazy var templateButton = button("选择…", #selector(pickTemplate))
    private lazy var outputButton = button("更改…", #selector(changeFolder))
    private lazy var revealButton = button("在访达中显示", #selector(reveal))
    private lazy var cancelButton = button("取消", #selector(cancel))
    private lazy var convertButton = button("转换", #selector(convert))
    private lazy var log = textPanel("转换日志")
    private lazy var licenses = textPanel("开源许可")

    private(set) var stage = Stage.empty
    private(set) var progress = 0.0
    private var inputs: [URL] = []
    private var packs: [EngineEvent.Pack] = []
    private var chosen = 0
    private var weight = "regular"
    private var originals: [String: Faces] = [:]
    private var converted: [String: Faces] = [:]
    private var saved: [String: URL] = [:]
    private var unreadable: [String: String] = [:]
    private var failures: [String] = []
    private var finished = 0
    private var message = ""
    private var problem = false
    private var hovering = false
    private var task: EngineTask?
    private var templateTask: EngineTask?
    private var templateProblem: String?
    private var previewTask: EngineTask?
    private var previewToken = 0
    private var scratchCount = 0
    private let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(
        "Yongzi-\(ProcessInfo.processInfo.processIdentifier)")
    private var output =
        UserDefaults.standard.url(forKey: "OutputFolder")
        ?? FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Desktop/字体/iOS27 转换结果")
    // 改名前的版本把模板位置记在旧的应用标识下，沿用它，不必重新选择。
    private var template =
        UserDefaults.standard.url(forKey: "ChineseTemplate")
        ?? UserDefaults(suiteName: "local.fonts.PingFangConverter")?.url(forKey: "ChineseTemplate")
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Application Support/local.fonts.Yongzi/PingFangUI.ttc")

    private func button(_ title: String, _ action: Selector) -> NSButton {
        NSButton(title: title, target: self, action: action)
    }

    // MARK: 界面

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = Self.title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 640, height: 560)
        window.contentView = root
        configureMenu()
        buildSpecimen()
        buildForm()
        root.registerForDraggedTypes([.fileURL])
        root.accept = { [weak self] urls in self?.open(urls) }
        root.hover = { [weak self] active in
            self?.hovering = active
            self?.refresh()
        }
        refresh()
        checkTemplate()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func pin(_ view: NSView, in parent: NSView, _ constraints: [NSLayoutConstraint]) {
        view.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(view)
        NSLayoutConstraint.activate(constraints)
    }

    private func buildSpecimen() {
        let inset = SpecimenView.inset
        pin(
            paper, in: root,
            [
                paper.topAnchor.constraint(equalTo: root.topAnchor),
                paper.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                paper.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            ])

        packMenu.isBordered = false
        packMenu.font = .systemFont(ofSize: 13, weight: .semibold)
        packMenu.target = self
        packMenu.action = #selector(choosePack)
        packMenu.setAccessibilityLabel("字体包")
        compare.target = self
        compare.action = #selector(showFaces)
        compare.setAccessibilityLabel("预览内容")
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        header.setViews([packName, packMenu, gap, compare, change], in: .leading)
        header.spacing = 10
        pin(
            header, in: paper,
            [
                header.topAnchor.constraint(equalTo: paper.topAnchor, constant: 40),
                header.leadingAnchor.constraint(equalTo: paper.leadingAnchor, constant: inset),
                header.trailingAnchor.constraint(equalTo: paper.trailingAnchor, constant: -inset),
                header.heightAnchor.constraint(equalToConstant: 28),
            ])

        logLink.isBordered = false
        logLink.contentTintColor = .controlAccentColor
        logLink.setContentHuggingPriority(.required, for: .horizontal)
        status.lineBreakMode = .byWordWrapping
        status.maximumNumberOfLines = 3
        let footer = NSStackView(views: [status, logLink])
        footer.alignment = .firstBaseline
        footer.spacing = 12
        pin(
            footer, in: paper,
            [
                footer.leadingAnchor.constraint(equalTo: paper.leadingAnchor, constant: inset),
                footer.trailingAnchor.constraint(equalTo: paper.trailingAnchor, constant: -inset),
                footer.bottomAnchor.constraint(equalTo: paper.bottomAnchor, constant: -18),
            ])

        for (key, name) in Self.weightNames {
            weights.addArrangedSubview(
                WeightButton(key: key, name: name, target: self, action: #selector(chooseWeight)))
        }
        weights.spacing = 2
        weights.setAccessibilityLabel("字重")
        pin(
            weights, in: paper,
            [
                weights.leadingAnchor.constraint(
                    equalTo: paper.leadingAnchor, constant: inset - 14),
                weights.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -14),
            ])

        specimen.setAccessibilityElement(true)
        specimen.setAccessibilityRole(.image)
        pin(
            specimen, in: paper,
            [
                specimen.topAnchor.constraint(equalTo: header.bottomAnchor),
                specimen.leadingAnchor.constraint(equalTo: paper.leadingAnchor),
                specimen.trailingAnchor.constraint(equalTo: paper.trailingAnchor),
                specimen.bottomAnchor.constraint(equalTo: weights.topAnchor),
            ])

        let choose = button("选择文件…", #selector(pick))
        choose.controlSize = .large
        let hint = label("RAR、ZIP、PingFang.ttc，或装着它们的文件夹", color: .secondaryLabelColor)
        invitation.orientation = .vertical
        invitation.alignment = .leading
        invitation.spacing = 6
        let title = label("拖入旧版字体包", size: 26, weight: .semibold)
        invitation.setViews([title, hint, choose], in: .top)
        invitation.setCustomSpacing(18, after: hint)
        pin(
            invitation, in: paper,
            [
                invitation.centerYAnchor.constraint(equalTo: specimen.centerYAnchor),
                invitation.leadingAnchor.constraint(equalTo: paper.leadingAnchor, constant: 268),
            ])
    }

    private func buildForm() {
        let rule = NSBox()
        rule.boxType = .separator
        let form = NSView()
        pin(
            rule, in: root,
            [
                rule.topAnchor.constraint(equalTo: paper.bottomAnchor),
                rule.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                rule.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            ])
        pin(
            form, in: root,
            [
                form.topAnchor.constraint(equalTo: rule.bottomAnchor),
                form.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                form.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                form.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            ])

        mode.addItems(withTitles: ["中文和数英", "仅中文", "仅数英"])
        mode.toolTip = "数英包括数字、英文字母和常用标点"
        mode.target = self
        mode.action = #selector(refresh)
        let names = ["转换", "模板", "存到"].map { label($0, color: .secondaryLabelColor) }
        mode.setAccessibilityLabel("转换")
        let grid = NSGridView(views: [
            [names[0], mode],
            [names[1], templateField, templateButton],
            [names[2], outputField, outputButton],
        ])
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 12
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .fill
        grid.cell(for: mode)?.xPlacement = .leading
        for field in [templateField, outputField] {
            field.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        pin(
            grid, in: form,
            [
                grid.topAnchor.constraint(equalTo: form.topAnchor, constant: 20),
                grid.leadingAnchor.constraint(equalTo: form.leadingAnchor, constant: 32),
                grid.trailingAnchor.constraint(equalTo: form.trailingAnchor, constant: -32),
            ])

        convertButton.keyEquivalent = "\r"
        cancelButton.keyEquivalent = "\u{1b}"
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let actions = NSStackView(views: [revealButton, gap, cancelButton, convertButton])
        for control in [revealButton, cancelButton, convertButton] {
            control.controlSize = .large
        }
        convertButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 96).isActive = true
        pin(
            actions, in: form,
            [
                actions.topAnchor.constraint(equalTo: grid.bottomAnchor, constant: 18),
                actions.leadingAnchor.constraint(equalTo: form.leadingAnchor, constant: 32),
                actions.trailingAnchor.constraint(equalTo: form.trailingAnchor, constant: -32),
                actions.bottomAnchor.constraint(equalTo: form.bottomAnchor, constant: -20),
            ])
    }

    private func configureMenu() {
        let menu = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let submenu = NSMenu(title: title)
            items.forEach(submenu.addItem)
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = submenu
        }
        func item(_ title: String, _ action: Selector, _ key: String = "", mine: Bool = true)
            -> NSMenuItem
        {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            entry.target = mine ? self : nil
            return entry
        }
        add(
            "",
            [
                item("关于" + Self.title, #selector(showAbout)), .separator(),
                item("退出" + Self.title, #selector(NSApplication.terminate(_:)), "q", mine: false),
            ])
        add("文件", [item("打开…", #selector(pick), "o")])
        add(
            "编辑",
            [
                item("复制", #selector(NSText.copy(_:)), "c", mine: false),
                item("全选", #selector(NSText.selectAll(_:)), "a", mine: false),
            ])
        add(
            "窗口",
            [
                item("最小化", #selector(NSWindow.performMiniaturize(_:)), "m", mine: false),
                item("转换日志", #selector(showLog), "l"),
            ])
        add("帮助", [item("开源许可", #selector(showLicenses))])
        NSApp.mainMenu = menu
    }

    private func textPanel(_ title: String) -> (panel: NSPanel, text: NSTextView) {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 360),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = title
        panel.isReleasedWhenClosed = false
        let scroll = NSTextView.scrollableTextView()
        let text = scroll.documentView as! NSTextView
        text.isEditable = false
        text.font = .systemFont(ofSize: 13)
        text.textColor = .labelColor
        text.textContainerInset = NSSize(width: 12, height: 12)
        panel.contentView = scroll
        panel.center()
        return (panel, text)
    }

    // MARK: 状态

    private var current: String? { packs.indices.contains(chosen) ? packs[chosen].path : nil }
    private var wantsResult: Bool { compare.selectedSegment == 1 }

    @objc private func refresh() {
        let busy = stage == .converting
        let faces = current.flatMap { wantsResult ? converted[$0] ?? originals[$0] : originals[$0] }
        var lines: [SpecimenView.Line] = []
        if let font = faces?.weights[weight] {
            lines.append(.init(text: "永和九年，岁在癸丑", font: font, size: 76))
        }
        if let font = faces?.english {
            lines.append(
                .init(text: "Aa Bb Gg Rr 0123456789", font: font, size: lines.isEmpty ? 60 : 38))
        }
        // 没有可预览的字体时，用系统字体画一个空心的「永」，拖入文件时填实。
        let blank = lines.isEmpty
        specimen.lines = blank ? [.init(text: "永", font: nil, size: 190)] : lines
        specimen.setInk(blank ? (hovering ? 1 : 0) : busy ? progress : 1, animated: true)
        specimen.setAccessibilityLabel(
            blank ? "尚未载入字体" : "字体预览 " + lines.map(\.text).joined(separator: " "))
        paper.highlighted = hovering
        root.enabled = !busy

        invitation.isHidden = stage != .empty
        header.isHidden = packs.isEmpty
        packName.stringValue = current.map { _ in packs[chosen].name } ?? ""
        packName.isHidden = packs.count > 1
        packMenu.isHidden = packs.count < 2
        packMenu.isEnabled = !busy
        compare.isHidden = busy || current.flatMap { saved[$0] } == nil
        change.isEnabled = !busy
        weights.isHidden = faces?.weights.isEmpty ?? true
        for case let control as WeightButton in weights.arrangedSubviews {
            control.face = faces?.weights[control.key]
            control.chosen = control.key == weight
        }

        let chinese = mode.indexOfSelectedItem != 2
        let hasTemplate = FileManager.default.isReadableFile(atPath: template.path)
        let usable = hasTemplate && templateProblem == nil
        templateField.stringValue =
            !chinese ? "仅数英无需中文模板" : hasTemplate ? template.lastPathComponent : "未选择"
        templateField.textColor = chinese && hasTemplate ? .labelColor : .secondaryLabelColor
        templateField.toolTip = chinese ? template.path : nil
        templateButton.isEnabled = chinese && !busy
        outputField.stringValue = (output.path as NSString).abbreviatingWithTildeInPath
        outputField.toolTip = output.path
        outputButton.isEnabled = !busy
        mode.isEnabled = !busy
        let loaded = stage == .ready || stage == .done
        convertButton.isHidden = busy
        convertButton.isEnabled = loaded && (!chinese || usable)
        cancelButton.isHidden = !busy
        revealButton.isHidden = busy || saved.isEmpty

        var text = message
        switch stage {
        case .empty, .done: break
        case .reading: text = "正在读取字体…"
        case .converting:
            let place =
                packs.count > 1 ? "第 \(min(finished + 1, packs.count)) 套，共 \(packs.count) 套　" : ""
            text = "正在转换　\(place)\(Int(progress * 100))%"
        case .ready:
            if chinese && !hasTemplate {
                text = "转换中文需要自备的 232 项 CFF 格式 PingFangUI.ttc，请先选择模板。"
            } else if chinese, let templateProblem {
                text = "这个模板不能用，\(templateProblem)。请换一个，或改为仅数英。"
            } else if let reason = current.flatMap({ unreadable[$0] }) {
                text = reason
            } else if text.isEmpty, let faces {
                let english = faces.english == nil ? "没有配套数英" : "含配套数英"
                text = faces.weights.isEmpty ? "只有数英" : "中文 \(faces.outlines) 个字重，\(english)"
            }
        }
        status.stringValue = text
        status.textColor = problem ? .labelColor : .secondaryLabelColor
        logLink.isHidden = !problem
    }

    private func append(_ line: String) {
        log.text.textStorage?.append(
            NSAttributedString(
                string: line + "\n",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor,
                ]))
        log.text.scrollToEndOfDocument(nil)
    }

    // MARK: 预览

    func open(_ urls: [URL]) {
        guard stage != .converting, !urls.isEmpty else { return }
        inputs = urls
        packs = []
        chosen = 0
        originals = [:]
        unreadable = [:]
        converted = [:]
        saved = [:]
        message = ""
        problem = false
        compare.selectedSegment = 0
        log.text.string = ""
        stage = .reading
        load(["--preview", folder()] + urls.map(\.path), result: false, key: nil)
        refresh()
    }

    private func folder() -> String {
        scratchCount += 1
        let url = scratch.appendingPathComponent(String(scratchCount))
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url.path
    }

    /// 让引擎把字体拆成单个文件再载入。key 为空时同时取得字体包列表。
    private func load(_ arguments: [String], result: Bool, key: String?) {
        previewToken += 1
        let token = previewToken
        var key = key
        var reason: String?
        previewTask?.cancel()
        previewTask = EngineTask(
            arguments,
            event: { [weak self] event in
                guard let self, token == self.previewToken else { return }
                if let list = event.packs, key == nil {
                    self.packs = list
                    key = list.first?.path
                    self.packMenu.removeAllItems()
                    // 字体包可能重名，不能用按标题去重的 addItems。
                    for pack in list {
                        self.packMenu.menu?.addItem(
                            withTitle: pack.name, action: nil, keyEquivalent: "")
                    }
                }
                if let files = event.weights, let key {
                    var fonts: [String: CTFont] = [:]
                    var faces = Faces()
                    for (name, path) in files {
                        fonts[path] = fonts[path] ?? loadFont(path)
                        faces.weights[name] = fonts[path]
                    }
                    faces.outlines = fonts.count
                    faces.english = loadFont(event.english)
                    if result {
                        self.converted[key] = faces
                    } else {
                        self.originals[key] = faces
                    }
                }
                if let line = event.log { self.append(line) }
                reason = event.reason ?? reason
            },
            finish: { [weak self] _ in
                guard let self, token == self.previewToken else { return }
                self.previewTask = nil
                // 读不出来的字体包记下原因，之后切换到它时不再重复读取。
                if let key, let reason, !result {
                    self.unreadable[key] = reason
                    self.originals[key] = Faces()
                }
                if self.stage == .reading {
                    self.stage = self.packs.isEmpty ? .empty : .ready
                    self.message = self.packs.isEmpty ? reason ?? "" : ""
                }
                self.refresh()
            })
    }

    @objc private func choosePack() {
        chosen = packMenu.indexOfSelectedItem
        if stage == .ready { message = "" }
        showFaces()
    }

    @objc private func showFaces() {
        guard let key = current else { return }
        if wantsResult, let result = saved[key] {
            if converted[key] == nil {
                load(["--preview-result", folder(), result.path], result: true, key: key)
            }
        } else if originals[key] == nil {
            load(["--preview", folder(), key], result: false, key: key)
        }
        refresh()
    }

    @objc private func chooseWeight(_ sender: WeightButton) {
        weight = sender.key
        refresh()
    }

    // MARK: 转换

    @objc func convert() {
        guard stage == .ready || stage == .done else { return }
        stage = .converting
        progress = 0
        finished = 0
        failures = []
        saved = [:]
        converted = [:]
        message = ""
        problem = false
        compare.selectedSegment = 0
        log.text.string = ""
        specimen.setInk(0, animated: false)
        task = EngineTask(
            [
                "--output", output.path, "--mode", Self.modes[mode.indexOfSelectedItem],
                "--template", template.path,
            ] + inputs.map(\.path),
            event: { [weak self] event in
                guard let self, self.stage == .converting else { return }
                if let line = event.log { self.append(line) }
                if let value = event.progress { self.progress = value }
                if let path = event.saved, let source = event.source {
                    self.saved[source] = URL(fileURLWithPath: path)
                    self.finished += 1
                }
                if let name = event.failed {
                    self.failures.append("\(name)没有转换：\(event.reason ?? "原因见日志")")
                    self.finished += 1
                }
                self.refresh()
            },
            finish: { [weak self] succeeded in self?.conclude(succeeded) })
        refresh()
    }

    private func conclude(_ succeeded: Bool) {
        let cancelled = task?.cancelled ?? false
        task = nil
        stage = saved.isEmpty ? .ready : .done
        let place = saved.count == 1 ? saved.values.first! : output
        let done =
            (saved.count > 1 ? "已转换 \(saved.count) 套" : "已转换") + "，存到 "
            + (place.path as NSString).abbreviatingWithTildeInPath
        if cancelled {
            message = saved.isEmpty ? "已取消，没有留下未完成的文件" : "已取消。此前" + done
        } else if succeeded {
            message = done
        } else {
            problem = true
            let reasons = failures.isEmpty ? "转换没有完成，原因见日志" : failures.joined(separator: "\n")
            message = saved.isEmpty ? reasons : done + "\n" + reasons
        }
        // 当前预览的字体包没有转换成功时，换到第一套成功的。
        if current.flatMap({ saved[$0] }) == nil,
            let index = packs.firstIndex(where: { saved[$0.path] != nil })
        {
            chosen = index
            packMenu.selectItem(at: index)
        }
        if let key = current, saved[key] != nil {
            compare.selectedSegment = 1
        }
        showFaces()
    }

    @objc func cancel() {
        task?.cancel()
    }

    // MARK: 文件

    @objc private func pick() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = ["rar", "zip", "ttc"].compactMap {
            UTType(filenameExtension: $0)
        }
        if panel.runModal() == .OK {
            open(panel.urls)
        }
    }

    /// 只记住模板的位置，不复制文件，也不写进应用包。
    @objc private func pickTemplate() {
        let panel = NSOpenPanel()
        panel.message = "选择自备的 232 项 CFF 格式 PingFangUI.ttc"
        panel.allowedContentTypes = [UTType(filenameExtension: "ttc") ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            template = url
            UserDefaults.standard.set(url, forKey: "ChineseTemplate")
            checkTemplate()
        }
    }

    /// 选好模板就让引擎检查，不合要求的当场说明，不必等到转换失败。
    private func checkTemplate() {
        templateTask?.cancel()
        templateProblem = nil
        refresh()
        guard FileManager.default.isReadableFile(atPath: template.path) else { return }
        let path = template.path
        var reason: String?
        templateTask = EngineTask(
            ["--check-template", "--template", path],
            event: { reason = $0.reason ?? reason },
            finish: { [weak self] succeeded in
                guard let self, self.template.path == path else { return }
                self.templateProblem = succeeded ? nil : reason ?? "无法读取"
                self.refresh()
            })
    }

    @objc private func changeFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            output = url
            UserDefaults.standard.set(url, forKey: "OutputFolder")
            refresh()
        }
    }

    @objc private func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting(Array(saved.values))
    }

    @objc private func showLog() {
        log.panel.makeKeyAndOrderFront(nil)
    }

    @objc private func showLicenses() {
        let texts = ["LICENSE", "ThirdParty"].compactMap { name in
            Bundle.main.url(forResource: name, withExtension: "txt").flatMap {
                try? String(contentsOf: $0, encoding: .utf8)
            }
        }
        licenses.text.string = texts.isEmpty ? "无法读取许可文件，请检查应用包。" : texts.joined(separator: "\n\n")
        licenses.panel.makeKeyAndOrderFront(nil)
    }

    @objc private func showAbout() {
        let developer = Bundle.main.object(forInfoDictionaryKey: "DeveloperName") as? String ?? ""
        let credits = NSAttributedString(
            string: """
                开发者 \(developer)

                把旧版中文集合和配套的数英字体转换成 iOS 27 的字体文件。只在本机读写，不上传字体，也不修改设备。

                字体、模板和转换结果不在源码的 MIT 许可范围内，请确认你有权使用它们。本工具与 Apple 和 lara-f2 无隶属关系。
                """,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor,
            ])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    // MARK: 退出

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// 退出时取消转换。引擎自行清理未完成的文件，已保存的结果保留。
    func applicationWillTerminate(_ notification: Notification) {
        task?.cancel()
        previewTask?.cancel()
        templateTask?.cancel()
        try? FileManager.default.removeItem(at: scratch)
    }
}

let application = NSApplication.shared
let converter = Converter()
application.setActivationPolicy(.regular)
application.delegate = converter
application.run()
