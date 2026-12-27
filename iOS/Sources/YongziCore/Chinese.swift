// Copyright © 2026 Max
// 把旧版 PingFang.ttc 按 iOS 27 的命名约定重建成 PingFangUI.ttc。
// 所有字形、字符映射和宽度都来自原字体，规则与 Mac 版的 Engine/collection.py 相同。
import CoreGraphics
import CoreText
import Foundation

/// 旧版 PingFang.ttc 里可用的子字体，以及按 iOS 27 的条目表重建集合的方法。
final class Chinese {
    static let weights = [
        "ultralight", "thin", "light", "regular", "medium", "semibold", "bold", "heavy",
    ]
    static let regions = ["SC", "TC", "HK", "MO"]
    static let styles = [
        "Regular", "Ultralight", "Thin", "Light", "Medium", "Semibold", "Bold", "Heavy", "Default",
    ]
    /// 144 个界面条目、24 个公开条目和 64 个内部条目，顺序固定。
    static let families = [
        (".PingFang UI Text", 9), (".PingFang UI Display", 9), (".PingFang UI Watch Text", 9),
        (".PingFang UI Watch Display", 9), ("PingFang", 6), (".PingFang", 8),
        (".PingFang Watch", 8),
    ]
    static let protected = ["glyf", "loca", "cmap", "hmtx", "maxp"]

    let file: FontFile
    /// 每个地区有哪些字重，指向原字体里的第几个条目。
    let available: [String: [String: Int]]

    init(_ url: URL) throws {
        file = try FontFile(url)
        var found: [String: [String: Int]] = [:]
        var valid: [Int: Bool] = [:]
        for (index, face) in file.faces.enumerated() {
            // 优先使用公开名称，忽略说明页和没有字符映射的条目。
            let name = face.postScriptName ?? ""
            let parts = name.drop { $0 == "." }.split(
                separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, parts[0].hasPrefix("PingFang") else { continue }
            let region = String(parts[0].dropFirst(8))
            let style = parts[1].lowercased()
            guard Self.regions.contains(region), Self.weights.contains(style),
                Self.protected.allSatisfy({ face.table($0) != nil })
            else { continue }
            let offset = face.table("cmap")!.start
            if valid[offset] == nil { valid[offset] = !face.bestCmap().isEmpty }
            guard valid[offset]! else { continue }
            if found[region]?[style] == nil || !name.hasPrefix(".") {
                found[region, default: [:]][style] = index
            }
        }
        if file.blob.overrun { throw ConvertError("字体文件已损坏，或不是受支持的格式") }
        guard !found.isEmpty else { throw ConvertError("未找到带字符映射的旧版 TrueType PingFang 子字体") }
        available = found
    }

    /// 缺少目标条目时指向原包里最接近的字重，不改动任何字形。
    func resolve(_ region: String, _ weight: String) -> Int {
        let order = region == "SC" ? Self.regions : [region, "TC", "HK", "SC", "MO"]
        let choices = order.lazy.compactMap { self.available[$0] }.first!
        let position = Self.weights.firstIndex(of: weight == "default" ? "regular" : weight)!
        let closest = choices.keys.min { a, b in
            let first = Self.weights.firstIndex(of: a)!
            let second = Self.weights.firstIndex(of: b)!
            return (abs(first - position), first) < (abs(second - position), second)
        }!
        return choices[closest]!
    }

    /// 原包里实际存在的简体字重，用于预览。
    var previewWeights: [String] {
        let region = Self.regions.first { available[$0] != nil }!
        return Self.weights.filter { available[region]![$0] != nil }
    }

    /// 用原包里某个简体字重生成系统字体，供界面显示样张。直接读映射的文件，不另占内存。
    func previewFont(_ weight: String, size: CGFloat) -> CTFont? {
        let index = resolve("SC", weight)
        if descriptors == nil {
            descriptors =
                CTFontManagerCreateFontDescriptorsFromData(file.blob.storage as CFData)
                as? [CTFontDescriptor] ?? []
        }
        if descriptors!.count == file.faces.count {
            return CTFontCreateWithFontDescriptor(descriptors![index], size, nil)
        }
        return nil
    }
    private var descriptors: [CTFontDescriptor]?

    /// 写出 output 并检查，返回用到的源条目数和写出的条目数。
    func convert(to output: URL, progress: (Double) -> Void) throws -> (sources: Int, entries: Int)
    {
        var plan: [(family: String, region: String, style: String, index: Int)] = []
        for (family, count) in Self.families {
            for region in Self.regions {
                for style in Self.styles.prefix(count) {
                    plan.append((family, region, style, resolve(region, style.lowercased())))
                }
            }
        }
        progress(0.1)
        let entries = plan.map { item in
            let face = file.faces[item.index]
            return (
                face: face,
                names: Names.build(
                    face.table("name") ?? Blob(Data()).view, family: item.family,
                    region: item.region,
                    style: item.style)
            )
        }
        if file.blob.overrun { throw ConvertError("字体文件已损坏，或不是受支持的格式") }
        try Collection.write(source: file.blob, entries: entries, to: output)
        progress(0.6)
        try verify(output, plan) { progress(0.6 + 0.4 * $0) }
        progress(1)
        return (Set(plan.map(\.index)).count, plan.count)
    }

    /// 重新读取写出的文件：名称正确，受保护的表与原字体逐字节相同，系统的字体引擎读得出每个字形。
    /// 文件由系统按需映射，检查不会把字体读进内存。
    private func verify(
        _ url: URL, _ plan: [(family: String, region: String, style: String, index: Int)],
        _ progress: (Double) -> Void
    ) throws {
        let result = try FontFile(url)
        guard result.faces.count == plan.count else { throw ConvertError("条目数校验失败") }
        var system: [String: CTFontDescriptor] = [:]
        for descriptor in CTFontManagerCreateFontDescriptorsFromURL(url as CFURL)
            as? [CTFontDescriptor] ?? []
        {
            if let name = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String
            {
                system[name] = descriptor
            }
        }
        var compared = Set<[Int]>()
        var rendered = Set<Int>()
        for (position, item) in plan.enumerated() {
            let face = result.faces[position]
            let source = file.faces[item.index]
            let expected =
                "\(item.family.replacingOccurrences(of: " ", with: ""))\(item.region)-\(item.style)"
            guard face.postScriptName == expected else {
                throw ConvertError("字体名称校验失败 \(expected)")
            }
            for name in Self.protected {
                guard let a = source.table(name), let b = face.table(name) else {
                    throw ConvertError("\(expected) 缺少 \(name)")
                }
                guard compared.insert([a.start, b.start]).inserted else { continue }
                guard a.count == b.count,
                    memcmp(a.buffer.baseAddress, b.buffer.baseAddress, a.count) == 0
                else {
                    throw ConvertError("\(expected) 的 \(name) 与源文件不一致")
                }
            }
            if rendered.insert(item.index).inserted {
                guard let descriptor = system[expected],
                    CTFontGetGlyphCount(CTFontCreateWithFontDescriptor(descriptor, 12, nil))
                        == source.table("maxp")!.u16(4)
                else { throw ConvertError("\(expected) 字形数校验失败") }
            }
            progress(Double(position + 1) / Double(plan.count))
        }
        if result.blob.overrun { throw ConvertError("转换结果校验失败") }
    }
}
