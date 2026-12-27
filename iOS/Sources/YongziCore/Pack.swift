// Copyright © 2026 Max
// 一套字体包：找出里面的旧版中文集合和 iOS 14 数英文件，转换后整套发布到目标目录。
import CoreText
import Foundation

public enum Mode: String, CaseIterable, Sendable {
    case both, chinese, english
}

public struct ConversionResult: Sendable {
    /// 结果所在的文件夹，重名时已经自动编号。
    public let folder: URL
    /// 中文集合写出的条目数，没有转换中文时为 0。
    public let chineseEntries: Int
    /// 整理的数英文件数。
    public let latinFiles: Int
}

public final class Pack {
    /// 字体包的名称，用来给结果的文件夹命名。
    public let title: String
    /// 原包里的 iOS 14 数英文件数。
    public var latinCount: Int { latin.count }
    public var hasChinese: Bool { chinese != nil }

    private let chinese: Chinese?
    private let latin: [String: URL]
    private let work: URL

    /// 打开 PingFang.ttc、压缩包，或解压后的文件夹。压缩包里用到的文件会解压到临时目录。
    /// progress 报告读取压缩包的进度，大的压缩包要读一会儿。
    public init(_ url: URL, progress: (Double) -> Void = { _ in }) throws {
        let manager = FileManager.default
        let work = manager.temporaryDirectory.appendingPathComponent("pack-\(UUID().uuidString)")
        self.work = work
        try manager.createDirectory(at: work, withIntermediateDirectories: true)
        title = Self.title(url)
        var chineseFile: URL?
        var latinFiles: [String: URL] = [:]
        var isFolder: ObjCBool = false
        do {
            guard manager.fileExists(atPath: url.path, isDirectory: &isFolder) else {
                throw ConvertError("无法读取 \(url.lastPathComponent)")
            }
            if isFolder.boolValue {
                // 解压后的文件夹直接读原位置的文件，不复制。
                let base = url.standardizedFileURL.pathComponents
                let files = manager.enumerator(
                    at: url, includingPropertiesForKeys: [.isRegularFileKey])
                while let file = files?.nextObject() as? URL {
                    guard
                        (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile)
                            == true
                    else {
                        continue
                    }
                    let parts =
                        [base.last ?? ""]
                        + file.standardizedFileURL.pathComponents.dropFirst(base.count)
                    switch Self.classify(parts) {
                    case .chinese:
                        guard chineseFile == nil else {
                            throw ConvertError("文件夹中有多个 PingFang.ttc，请单独选择其中一套")
                        }
                        chineseFile = file
                    case .latin(let name):
                        guard latinFiles[name] == nil else {
                            throw ConvertError("文件夹中存在多个 iOS 14 的 \(name)，请单独选择其中一套")
                        }
                        latinFiles[name] = file
                    case nil:
                        break
                    }
                }
            } else if url.pathExtension.lowercased() == "ttc" {
                chineseFile = url
            } else {
                let folder = work.appendingPathComponent("latin")
                try manager.createDirectory(at: folder, withIntermediateDirectories: true)
                try Archive.extract(url, progress: progress) { parts in
                    switch Self.classify(parts) {
                    case .chinese:
                        guard chineseFile == nil else {
                            throw ConvertError("压缩包中有多个 PingFang.ttc，请解压后单独选择")
                        }
                        chineseFile = work.appendingPathComponent("source.ttc")
                        return chineseFile
                    case .latin(let name):
                        guard latinFiles[name] == nil else {
                            throw ConvertError("包中存在多个 iOS 14 的 \(name)，请按套解压后选择")
                        }
                        latinFiles[name] = folder.appendingPathComponent(name)
                        return latinFiles[name]
                    case nil:
                        return nil
                    }
                }
            }
            guard chineseFile != nil || !latinFiles.isEmpty else {
                throw ConvertError("没有找到旧版 PingFang.ttc 或 iOS14 数英字体")
            }
            chinese = try chineseFile.map(Chinese.init)
            latin = latinFiles
        } catch {
            try? manager.removeItem(at: work)
            throw error
        }
    }

    deinit { try? FileManager.default.removeItem(at: work) }

    private enum Kind {
        case chinese
        case latin(String)
    }

    /// 只认 PingFang.ttc 和 iOS14 目录下明确列出的数英文件，忽略其他路径。
    private static func classify(_ parts: [String]) -> Kind? {
        guard let leaf = parts.last, !parts.contains("__MACOSX") else { return nil }
        if leaf.lowercased() == "pingfang.ttc" { return .chinese }
        if parts.count >= 3, parts[parts.count - 3].lowercased() == "ios14",
            Latin.destinations[leaf] != nil
        {
            return .latin(leaf)
        }
        return nil
    }

    /// 用字体包自身的名称命名结果，跳过包内固定的目录层级。
    private static func title(_ url: URL) -> String {
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder)
        var name =
            isFolder.boolValue
            ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
        if ["pingfang", "ios14"].contains(name.lowercased()) {
            var parent = url.deletingLastPathComponent()
            while ["LanguageSupport", "中文", "英文"].contains(parent.lastPathComponent) {
                parent = parent.deletingLastPathComponent()
            }
            name = parent.lastPathComponent
        }
        return ["", ".", "..", "/"].contains(name) ? "PingFang" : name
    }

    /// 原包里实际存在的简体字重，用于预览。没有中文时为空。
    public var previewWeights: [String] { chinese?.previewWeights ?? [] }

    /// 用原包里某个简体字重生成系统字体，供界面显示样张。
    public func previewFont(_ weight: String, size: CGFloat) -> CTFont? {
        chinese?.previewFont(weight, size: size)
    }

    /// 原包的数英主字体，只有数英的字体包用它显示样张。
    public func latinPreviewFont(size: CGFloat) -> CTFont? {
        guard let url = latin["SFUI.ttf"],
            let fonts = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL)
                as? [CTFontDescriptor],
            let font = fonts.first
        else { return nil }
        return CTFontCreateWithFontDescriptor(font, size, nil)
    }

    /// 中文和数英先写到临时目录，全套通过检查后再发布。重名时自动编号，不覆盖已有的结果。
    public func convert(
        mode: Mode, into destination: URL, log: (String) -> Void = { _ in },
        progress: (Double) -> Void = { _ in }
    ) throws -> ConversionResult {
        let manager = FileManager.default
        let temp = destination.appendingPathComponent(".convert-\(UUID().uuidString)")
        let ready = temp.appendingPathComponent("ready")
        try manager.createDirectory(at: ready, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: temp) }

        let source = mode == .english ? nil : chinese
        let share = source == nil ? 1 : 0.4
        var count = 0
        if mode != .chinese {
            count = try Latin.convert(latin, to: ready, log: log) { progress($0 * share) }
            if count == 0 {
                if mode == .english { throw ConvertError("没有找到 iOS14 目录下的配套数英字体，请选择原始压缩包") }
                log("未找到 iOS 14 数英套件，仅处理中文")
            }
        }
        var entries = 0
        if let source {
            let start = count > 0 ? share : 0
            let folder = ready.appendingPathComponent("LanguageSupport")
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            let report = try source.convert(to: folder.appendingPathComponent("PingFangUI.ttc")) {
                progress(start + $0 * (1 - start))
            }
            log("识别出 \(report.sources) 个源条目，已封装中文集合")
            log("中文完成，已核对 \(report.entries) 个条目的原始字形和字符映射")
            entries = report.entries
        } else if mode == .chinese || count == 0 {
            throw ConvertError("没有找到旧版 PingFang.ttc")
        } else if mode == .both {
            log("没有找到旧版 PingFang.ttc，仅处理数英")
        }
        for number in 1..<10000 {
            let output = destination.appendingPathComponent(
                number == 1 ? title : "\(title) (\(number))")
            if manager.fileExists(atPath: output.path) { continue }
            do {
                try manager.moveItem(at: ready, to: output)
            } catch CocoaError.fileWriteFileExists {
                continue
            }
            log("已保存　\(output.lastPathComponent)")
            return ConversionResult(folder: output, chineseEntries: entries, latinFiles: count)
        }
        throw ConvertError("同名文件夹过多")
    }
}
