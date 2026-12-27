// Copyright © 2026 Max
// 永字的 iOS 版：在手机上把旧版 PingFang 字体包转成 iOS 27 用的 PingFangUI.ttc。
import SwiftUI
import UniformTypeIdentifiers

@main
struct YongziApp: App {
    var body: some Scene {
        WindowGroup { Specimen() }
    }
}

@MainActor
final class Model: ObservableObject {
    enum Stage: Equatable {
        case empty, reading, ready, converting, done
        case failed(String)
    }

    @Published var stage = Stage.empty
    @Published var progress = 0.0
    @Published var weights: [String] = []
    @Published var weight = "regular"
    @Published var title = ""
    @Published var entries = 0
    @Published var result: URL?
    private var pack: Pack?
    private var scoped: URL?
    private var fonts: [String: Font] = [:]

    static let labels = [
        "ultralight": "极细", "thin": "纤细", "light": "细体", "regular": "常规", "medium": "中黑",
        "semibold": "中粗", "bold": "粗体", "heavy": "特粗",
    ]

    /// 样张用字体包自己的字形来画。
    func font(_ weight: String, size: CGFloat) -> Font {
        let key = "\(weight) \(size)"
        if let font = fonts[key] { return font }
        guard let pack, let font = pack.previewFont(weight, size: size) else {
            return .system(size: size)
        }
        fonts[key] = Font(font)
        return fonts[key]!
    }

    func open(_ url: URL) {
        // 从“文件”里选出来的地址要先申请访问权限，换下一个字体包时再归还。
        scoped?.stopAccessingSecurityScopedResource()
        scoped = url.startAccessingSecurityScopedResource() ? url : nil
        stage = .reading
        pack = nil
        fonts = [:]
        result = nil
        Task.detached(priority: .userInitiated) {
            do {
                let pack = try Pack(url)
                await MainActor.run {
                    self.pack = pack
                    self.title = pack.title
                    self.weights = pack.previewWeights
                    self.weight = self.weights.contains("regular") ? "regular" : self.weights[0]
                    self.stage = .ready
                }
            } catch {
                await MainActor.run { self.stage = .failed("\(error)") }
            }
        }
    }

    func convert() {
        guard let pack, stage == .ready else { return }
        stage = .converting
        progress = 0
        Task.detached(priority: .userInitiated) {
            do {
                // 结果放在应用的文稿目录，在“文件”里能直接看到，目录结构与 Mac 版相同。
                let documents = FileManager.default.urls(
                    for: .documentDirectory, in: .userDomainMask)[0]
                let folder = documents.appendingPathComponent(pack.title).appendingPathComponent(
                    "LanguageSupport")
                try FileManager.default.createDirectory(
                    at: folder, withIntermediateDirectories: true)
                let output = folder.appendingPathComponent("PingFangUI.ttc")
                let report = try pack.convert(to: output) { value in
                    Task { @MainActor in
                        withAnimation(.linear(duration: 0.25)) { self.progress = value }
                    }
                }
                await MainActor.run {
                    self.entries = report.entries
                    self.result = output
                    withAnimation(.easeOut(duration: 0.4)) {
                        self.progress = 1
                        self.stage = .done
                    }
                }
            } catch {
                await MainActor.run { self.stage = .failed("\(error)") }
            }
        }
    }

    /// 自动化测试用：-pack 指定文稿目录里的文件名，-convert YES 表示打开后直接转换，并把结果写成文本。
    func runLaunchArguments() {
        guard let name = UserDefaults.standard.string(forKey: "pack") else { return }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        open(documents.appendingPathComponent(name))
        guard UserDefaults.standard.bool(forKey: "convert") else { return }
        Task {
            while stage == .reading { try? await Task.sleep(nanoseconds: 50_000_000) }
            convert()
            while stage == .converting { try? await Task.sleep(nanoseconds: 50_000_000) }
            try? "\(stage) \(entries)".write(
                to: documents.appendingPathComponent("result.txt"), atomically: true,
                encoding: .utf8)
        }
    }
}

struct Specimen: SwiftUI.View {
    @StateObject private var model = Model()
    @State private var picking = false

    private var hasPack: Bool { [.ready, .converting, .done].contains(model.stage) }

    var body: some SwiftUI.View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("永字").font(.headline)
                Spacer()
                if hasPack && model.stage != .converting {
                    Button("换一个字体包") { picking = true }.font(.subheadline)
                }
            }
            Spacer(minLength: 24)
            hero
            if hasPack {
                weightRow.padding(.top, 28)
            }
            Spacer(minLength: 24)
            Text(caption)
                .font(.footnote)
                .foregroundStyle(isFailure ? Color.red : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
            action
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .tint(.primary)
        .fileImporter(
            isPresented: $picking,
            allowedContentTypes: [
                .zip, UTType("public.truetype-collection-font") ?? .font, .font, .data,
            ]
        ) { result in
            if case .success(let url) = result { model.open(url) }
        }
        .onAppear { model.runLaunchArguments() }
    }

    private var isFailure: Bool {
        if case .failed = model.stage { return true }
        return false
    }

    /// 两行大字。转换前是淡墨，转换时墨色从左到右填满。
    private var hero: some SwiftUI.View {
        let lines = VStack(alignment: .leading, spacing: 4) {
            Text("永和九年，").font(model.font(model.weight, size: 68))
            Text("岁在癸丑").font(model.font(model.weight, size: 68))
            Text("Aa Bb Cc 0123456789")
                .font(model.font(model.weight, size: 22))
                .padding(.top, 10)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        let ink = model.stage == .done ? 1 : model.stage == .converting ? model.progress : 0
        return ZStack(alignment: .leading) {
            lines.foregroundStyle(hasPack ? .secondary : .quaternary)
            lines.foregroundStyle(.primary)
                .mask(alignment: .leading) {
                    GeometryReader { area in Rectangle().frame(width: area.size.width * ink) }
                }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("样张")
    }

    private var weightRow: some SwiftUI.View {
        HStack(spacing: 0) {
            ForEach(model.weights, id: \.self) { weight in
                Button {
                    model.weight = weight
                } label: {
                    VStack(spacing: 6) {
                        Text("永").font(model.font(weight, size: 26))
                        Text(Model.labels[weight] ?? weight).font(.system(size: 10))
                        Rectangle().frame(width: 18, height: 2).opacity(
                            weight == model.weight ? 1 : 0)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(weight == model.weight ? .primary : .secondary)
                }
                .accessibilityLabel(Model.labels[weight] ?? weight)
            }
        }
    }

    private var caption: String {
        switch model.stage {
        case .empty:
            return
                "选一个旧版 PingFang 字体包，转成 iOS 27 用的 PingFangUI.ttc。支持 PingFang.ttc 和装着它的 ZIP，全部在本机完成。"
        case .reading: return "正在读取字体包"
        case .ready: return "\(model.title)，原包有 \(model.weights.count) 个简体字重。转换只重排条目和名称，字形原样保留。"
        case .converting: return "正在转换并逐项核对"
        case .done:
            return
                "已写出 \(model.entries) 个条目，原始字形和字符映射核对一致。文件在「文件」› 我的 iPhone › 永字 › \(model.title)。"
        case .failed(let reason): return reason
        }
    }

    @ViewBuilder private var action: some SwiftUI.View {
        switch model.stage {
        case .ready:
            Button("转换") { model.convert() }.buttonStyle(Ink())
        case .converting, .reading:
            Button("转换") {}.buttonStyle(Ink()).disabled(true)
        case .done:
            if let result = model.result {
                ShareLink(item: result) { Text("导出 PingFangUI.ttc") }.buttonStyle(Ink())
            }
        case .empty, .failed:
            Button("选择字体包") { picking = true }.buttonStyle(Ink())
        }
    }
}

/// 主按钮：一整条墨色。
struct Ink: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some SwiftUI.View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Color(.systemBackground))
            .background(Color.primary.opacity(!enabled ? 0.25 : configuration.isPressed ? 0.7 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
