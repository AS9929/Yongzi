// Copyright © 2026 Max
// 按 iOS 27 的目录整理原包里的数英文件。规则与 Mac 版的 Engine/latin.py 相同。
import CoreText
import Foundation

enum Latin {
    /// 核对过的 iOS 14 → 27 文件。只认明确列出的文件名，输出位置不由压缩包里的路径决定。
    static let families: [(folder: String, names: [String])] = [
        (
            "Core",
            [
                "SFUI.ttf", "SFUIItalic.ttf", "Avenir.ttc", "Helvetica.ttc", "HelveticaNeue.ttc",
                "HelveticaNeueExtras.ttc", "PhonepadTwo.ttf", "AppleSymbols.ttf",
            ]
        ),
        (
            "CoreUI",
            [
                "SFUISoft.ttc", "Keycaps.ttc", "KeycapsPad.ttc", "PhoneKeyCaps.ttf",
                "TrebuchetMS.ttf",
                "TrebuchetMSBold.ttf", "TrebuchetMSItalic.ttf", "TrebuchetMSBoldItalic.ttf",
            ]
        ),
        (
            "WebFonts",
            [
                "Arial.ttf", "ArialBold.ttf", "ArialItalic.ttf", "ArialBoldItalic.ttf",
                "ArialRoundedMTBold.ttf",
                "Verdana.ttf", "VerdanaBold.ttf", "VerdanaItalic.ttf", "VerdanaBoldItalic.ttf",
            ]
        ),
    ]
    static let destinations: [String: String] = Dictionary(
        uniqueKeysWithValues: families.flatMap { family in family.names.map { ($0, family.folder) }
        })
    /// 为兼容旧目录结构补的副本，内容与原位置的同名文件相同。
    private static let copies: [(folder: String, names: [String])] = [
        ("CoreUI", ["SFUI.ttf", "SFUIItalic.ttf"]),
        (
            "CoreAddition",
            families[2].names + ["Keycaps.ttc", "KeycapsPad.ttc", "PhoneKeyCaps.ttf"]
        ),
    ]

    private static func same(_ first: URL, _ second: URL) -> Bool {
        // 两个文件都按需映射，逐字节比较不占内存。
        guard let a = try? Blob(first), let b = try? Blob(second) else { return false }
        return a.count == b.count && memcmp(a.base, b.base, a.count) == 0
    }

    /// 主字体和圆体按新系统的结构整理，其他配套字体逐字节保留。返回值是需要告诉用户的改动。
    private static func convertFile(_ name: String, _ source: URL, _ result: URL) throws -> String?
    {
        guard
            let fonts = CTFontManagerCreateFontDescriptorsFromURL(source as CFURL)
                as? [CTFontDescriptor],
            !fonts.isEmpty
        else { throw ConvertError("系统无法读取这个字体") }
        for (index, font) in fonts.enumerated()
        where CTFontGetGlyphCount(CTFontCreateWithFontDescriptor(font, 12, nil)) == 0 {
            throw ConvertError("第 \(index + 1) 个字体为空")
        }
        if ["SFUI.ttf", "SFUIItalic.ttf"].contains(name), try SFUI.adapt(source, result) {
            return "已重建样式表，原包无轮廓变化，各字重保持原字形"
        }
        if name == "SFUISoft.ttc", try SFUI.reorderSoft(source, result) {
            return "已按 iOS 27 字重顺序重排圆体集合"
        }
        try FileManager.default.copyItem(at: source, to: result)
        guard same(source, result) else { throw ConvertError("与原始文件内容不一致") }
        return nil
    }

    /// 把 files 里的数英文件整理到 output，返回处理的文件数。
    static func convert(
        _ files: [String: URL], to output: URL, log: (String) -> Void, progress: (Double) -> Void
    ) throws -> Int {
        guard !files.isEmpty else { return 0 }
        log("正在转换 \(files.count) 个数英文件")
        let manager = FileManager.default
        for (done, name) in files.keys.sorted().enumerated() {
            progress(Double(done) / Double(files.count))
            let folder = output.appendingPathComponent(destinations[name]!)
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            do {
                if let change = try convertFile(
                    name, files[name]!, folder.appendingPathComponent(name))
                {
                    log("\(name) \(change)")
                }
            } catch {
                throw ConvertError("转换 \(name) 失败，\(error)")
            }
        }
        for (folder, names) in copies {
            for name in names {
                let source = output.appendingPathComponent(destinations[name]!)
                    .appendingPathComponent(name)
                guard manager.fileExists(atPath: source.path) else { continue }
                let target = output.appendingPathComponent(folder)
                try manager.createDirectory(at: target, withIntermediateDirectories: true)
                try manager.copyItem(at: source, to: target.appendingPathComponent(name))
            }
        }
        progress(1)
        log("数英完成，已校验 \(files.count) 个文件")
        return files.count
    }
}
