// Copyright © 2026 Max
// 待转换的字体包列表、转换过程和转换记录。
import SwiftUI
import YongziCore

struct Item: Identifiable {
    enum Stage: Equatable {
        case reading, ready, converting, done
        case failed(String)
    }

    let id = UUID()
    let url: URL
    let scoped: Bool
    var stage = Stage.reading
    var progress = 0.0
    var pack: Pack?
    var weights: [String] = []
    /// 转换完成后对应的记录。
    var record: UUID?

    var name: String { pack?.title ?? url.deletingPathExtension().lastPathComponent }

    var contents: String {
        guard let pack else { return "" }
        var parts: [String] = []
        if pack.hasChinese { parts.append("中文 \(weights.count) 个字重") }
        if pack.latinCount > 0 { parts.append("数英 \(pack.latinCount) 个文件") }
        return parts.joined(separator: "，")
    }
}

@MainActor
final class Model: ObservableObject {
    @Published var items: [Item] = []
    @Published var selection: UUID?
    @Published var mode = Mode.both
    @Published var weight = "regular"
    @Published var running = false
    @Published var history: [Record] = Results.load() {
        didSet { Results.save(history) }
    }
    private var fonts: [String: Font] = [:]

    init() {
        // 上次运行留下的临时文件：选取器复制进来的字体包和解压出来的字体。
        let temporary = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: temporary.path)) ?? []
        where name.hasSuffix("-Inbox") || name.hasPrefix("pack-") {
            try? FileManager.default.removeItem(at: temporary.appendingPathComponent(name))
        }
    }

    static let weightLabels = [
        "ultralight": "极细", "thin": "纤细", "light": "细体", "regular": "常规", "medium": "中黑",
        "semibold": "中粗", "bold": "粗体", "heavy": "特粗",
    ]
    static let modeLabels: [Mode: String] = [.both: "中文和数英", .chinese: "仅中文", .english: "仅数英"]

    var selected: Item? { items.first { $0.id == selection } ?? items.first }
    var ready: [Item] { items.filter { $0.stage == .ready } }
    var finished: [Item] { items.filter { $0.record != nil } }

    /// 样张用字体包自己的字形来画。只有数英的字体包用它的主字体。
    func font(_ item: Item?, weight: String, size: CGFloat) -> Font {
        guard let item, let pack = item.pack else { return .system(size: size) }
        let key = "\(item.id) \(weight) \(size)"
        if let font = fonts[key] { return font }
        let weight = item.weights.contains(weight) ? weight : item.weights.first ?? weight
        guard
            let font = pack.hasChinese
                ? pack.previewFont(weight, size: size) : pack.latinPreviewFont(size: size)
        else { return .system(size: size) }
        fonts[key] = Font(font)
        return fonts[key]!
    }

    func add(_ urls: [URL]) {
        for url in urls {
            // 从“文件”里选出来的地址要先申请访问权限，从列表移除时再归还。
            let item = Item(url: url, scoped: url.startAccessingSecurityScopedResource())
            items.append(item)
            if selection == nil || urls.count == 1 { selection = item.id }
            let id = item.id
            Task.detached(priority: .userInitiated) {
                var last = 0.0
                let outcome = Result {
                    try Pack(url) { value in
                        // 进度变化不到 1% 时不刷新界面。
                        guard value - last >= 0.01 else { return }
                        last = value
                        Task { @MainActor in self.update(id) { $0.progress = value } }
                    }
                }
                await MainActor.run { self.opened(id, outcome) }
            }
        }
    }

    private func opened(_ id: UUID, _ outcome: Result<Pack, Error>) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        switch outcome {
        case .success(let pack):
            items[index].pack = pack
            items[index].weights = pack.previewWeights
            items[index].stage = .ready
            items[index].progress = 0
            if selection == id, !items[index].weights.contains(weight) {
                weight =
                    items[index].weights.contains("regular")
                    ? "regular" : items[index].weights.first ?? "regular"
            }
        case .failure(let error):
            items[index].stage = .failed("\(error)")
        }
    }

    func remove(_ id: UUID) {
        guard !running, let index = items.firstIndex(where: { $0.id == id }) else { return }
        if items[index].scoped { items[index].url.stopAccessingSecurityScopedResource() }
        // 选取器把文件复制到了应用的临时目录，用完就删。
        if items[index].url.path.hasPrefix(FileManager.default.temporaryDirectory.path) {
            items[index].pack = nil
            try? FileManager.default.removeItem(at: items[index].url)
        }
        items.remove(at: index)
        fonts = fonts.filter { !$0.key.hasPrefix("\(id)") }
        if selection == id { selection = items.first?.id }
    }

    func clear() {
        items.map(\.id).forEach(remove)
    }

    private func update(_ id: UUID, _ change: (inout Item) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }

    /// 依次转换列表里读好的字体包。每一套单独成败，互不影响。
    func convert() {
        let jobs = ready.compactMap { item in
            item.pack.map { (item.id, $0, item.url.lastPathComponent) }
        }
        guard !running, !jobs.isEmpty else { return }
        running = true
        let mode = mode
        Task.detached(priority: .userInitiated) {
            for (id, pack, source) in jobs {
                await MainActor.run {
                    self.selection = id
                    self.update(id) { $0.stage = .converting }
                }
                var log: [String] = []
                var record = Record(title: pack.title, source: source, mode: mode.rawValue)
                do {
                    let result = try pack.convert(
                        mode: mode, into: Results.documents, log: { log.append($0) }
                    ) {
                        value in
                        Task { @MainActor in
                            withAnimation(.linear(duration: 0.2)) {
                                self.update(id) { $0.progress = value }
                            }
                        }
                    }
                    record.title = result.folder.lastPathComponent
                    record.chineseEntries = result.chineseEntries
                    record.latinFiles = result.latinFiles
                } catch {
                    record.failure = "\(error)"
                }
                record.log = log
                let finished = record
                await MainActor.run {
                    if finished.failure == nil { self.retire(finished.title) }
                    self.history.insert(finished, at: 0)
                    withAnimation(.easeOut(duration: 0.4)) {
                        self.update(id) {
                            $0.record = finished.id
                            $0.progress = 1
                            $0.stage = finished.failure.map { .failed($0) } ?? .done
                        }
                    }
                }
            }
            await MainActor.run { self.running = false }
        }
    }

    // MARK: 结果管理

    func record(_ id: UUID?) -> Record? { history.first { $0.id == id } }

    /// 一个名称要被新的结果使用时，仍然叫这个名称的旧记录说明它的文件夹早已不在。
    /// 把它们标记出来，以后删除这些记录时就不会误删新的结果。
    private func retire(_ title: String) {
        for index in history.indices
        where history[index].title == title && history[index].failure == nil {
            history[index].gone = true
        }
    }

    /// 删除记录，结果文件夹一并删除。
    func delete(_ record: Record) {
        if Results.exists(record) {
            try? FileManager.default.removeItem(at: Results.folder(record))
        }
        history.removeAll { $0.id == record.id }
    }

    func deleteAll() {
        history.forEach(delete)
    }

    func rename(_ record: Record, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard name != record.title, Results.problem(with: name, renaming: record) == nil,
            let index = history.firstIndex(where: { $0.id == record.id })
        else { return }
        do {
            try FileManager.default.moveItem(
                at: Results.folder(record), to: Results.documents.appendingPathComponent(name))
            retire(name)
            history[index].title = name
        } catch {}
    }

    /// 自动化测试用：-packs 是文稿目录里用逗号分开的文件名，-mode 指定模式，-convert YES 表示读完直接转换，
    /// -rename "旧名|新名" 和 -delete 名称 用来检查结果管理。
    func runLaunchArguments() {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "reset") { history = [] }
        if let chosen = defaults.string(forKey: "mode").flatMap(Mode.init(rawValue:)) {
            mode = chosen
        }
        if let change = defaults.string(forKey: "rename")?.split(separator: "|").map(String.init),
            change.count == 2,
            let record = history.first(where: { $0.title == change[0] })
        {
            rename(record, to: change[1])
        }
        if let title = defaults.string(forKey: "delete"),
            let record = history.first(where: { $0.title == title })
        {
            delete(record)
        }
        guard let names = defaults.string(forKey: "packs") else { return }
        add(
            names.split(separator: ",").map { Results.documents.appendingPathComponent(String($0)) }
        )
        guard defaults.bool(forKey: "convert") else { return }
        Task {
            while items.contains(where: { $0.stage == .reading }) {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            convert()
            while running { try? await Task.sleep(nanoseconds: 50_000_000) }
            let lines = history.map { "\($0.title)|\($0.summary)" }.joined(separator: "\n")
            try? lines.write(
                to: Results.documents.appendingPathComponent("result.txt"), atomically: true,
                encoding: .utf8)
        }
    }
}
