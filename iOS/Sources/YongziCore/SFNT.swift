// Copyright © 2026 Max
// 读取单字体文件和字体集合的表目录，以及转换要用到的 name 和 cmap。
import Foundation

struct TableRecord {
    let tag: UInt32
    let checksum: UInt32
    let view: View
}

final class Face {
    let version: UInt32
    let tables: [UInt32: TableRecord]

    init(_ file: View, offset: Int) {
        version = UInt32(file.u32(offset))
        var found: [UInt32: TableRecord] = [:]
        for index in 0..<file.u16(offset + 4) {
            let entry = offset + 12 + index * 16
            let name = UInt32(file.u32(entry))
            found[name] = TableRecord(
                tag: name, checksum: UInt32(file.u32(entry + 4)),
                view: file.sub(file.u32(entry + 8), file.u32(entry + 12)))
        }
        tables = found
    }

    func table(_ name: String) -> View? { tables[tag(name)]?.view }

    /// 名称表中的 PostScript 名，取法与 fontTools 的 getDebugName 相同。
    var postScriptName: String? {
        guard let name = table("name") else { return nil }
        var fallback: String?
        var mac: String?
        for index in 0..<name.u16(2) {
            let record = 6 + index * 12
            guard name.u16(record + 6) == 6 else { continue }
            let platform = name.u16(record)
            let bytes = name.sub(name.u16(4) + name.u16(record + 10), name.u16(record + 8)).bytes
            let text =
                platform == 1
                ? String(bytes: bytes, encoding: .macOSRoman)
                : String(bytes: bytes, encoding: .utf16BigEndian)
            guard let text else { continue }
            fallback = text
            // 优先取 Windows 的英文名。Mac 的名称是旧格式，可能和 Windows 的不一致。
            let language = name.u16(record + 4)
            if platform == 3 && language == 0x409 { return text }
            if platform == 1 && language == 0 && mac == nil { mac = text }
        }
        return mac ?? fallback
    }

    /// 名称里最后一个连字符之后的部分，例如 regular。
    var style: String {
        let name = postScriptName ?? ""
        return
            (name.split(separator: "-", omittingEmptySubsequences: false).last.map(String.init)
            ?? name).lowercased()
    }

    /// 按 fontTools 的 getBestCmap 顺序选择子表，返回字符到字形编号的映射。
    func bestCmap() -> [UInt32: Int] {
        guard let cmap = table("cmap") else { return [:] }
        var subtables: [Int: Int] = [:]
        for index in 0..<cmap.u16(2) {
            let record = 4 + index * 8
            subtables[cmap.u16(record) << 16 | cmap.u16(record + 2)] = cmap.u32(record + 4)
        }
        let preferred = [(3, 10), (0, 6), (0, 4), (3, 1), (0, 3), (0, 2), (0, 1), (0, 0)]
        for (platform, encoding) in preferred {
            guard let offset = subtables[platform << 16 | encoding] else { continue }
            return decode(cmap.sub(offset))
        }
        return [:]
    }

    private func decode(_ table: View) -> [UInt32: Int] {
        var map: [UInt32: Int] = [:]
        switch table.u16(0) {
        case 0:
            for code in 0..<256 { map[UInt32(code)] = table.u8(6 + code) }
        case 4:
            let segments = table.u16(6) / 2
            let ends = 14
            let starts = ends + segments * 2 + 2
            let deltas = starts + segments * 2
            let ranges = deltas + segments * 2
            // 最后一段固定是 0xFFFF 的结束标记，fontTools 不读它。
            for index in 0..<max(segments - 1, 0) {
                let first = table.u16(starts + index * 2)
                let last = table.u16(ends + index * 2)
                let delta = table.u16(deltas + index * 2)
                let range = table.u16(ranges + index * 2)
                guard first <= last else { continue }
                for code in first...last {
                    var glyph = 0
                    if range == 0 {
                        glyph = (code + delta) & 0xFFFF
                    } else {
                        let raw = table.u16(ranges + index * 2 + range + (code - first) * 2)
                        glyph = raw == 0 ? 0 : (raw + delta) & 0xFFFF
                    }
                    map[UInt32(code)] = glyph
                }
            }
        case 6:
            let first = table.u16(6)
            for index in 0..<table.u16(8) { map[UInt32(first + index)] = table.u16(10 + index * 2) }
        case 12:
            for index in 0..<table.u32(12) {
                let group = 16 + index * 12
                let first = table.u32(group)
                let last = table.u32(group + 4)
                let glyph = table.u32(group + 8)
                guard first <= last, last - first < 0x20000 else { continue }
                for code in first...last { map[UInt32(code)] = glyph + code - first }
            }
        default:
            break
        }
        return map
    }
}

final class FontFile {
    let blob: Blob
    let faces: [Face]

    init(_ blob: Blob) throws {
        self.blob = blob
        let file = blob.view
        if file.u32(0) == Int(tag("ttcf")) {
            let count = file.u32(8)
            guard count > 0, count < 4096 else { throw ConvertError("字体文件已损坏，或不是受支持的格式") }
            faces = (0..<count).map { Face(file, offset: file.u32(12 + $0 * 4)) }
        } else {
            faces = [Face(file, offset: 0)]
        }
        if blob.overrun || faces.contains(where: { $0.tables.isEmpty }) {
            throw ConvertError("字体文件已损坏，或不是受支持的格式")
        }
    }

    convenience init(_ url: URL) throws {
        guard let blob = try? Blob(url) else { throw ConvertError("无法读取 \(url.lastPathComponent)") }
        try self.init(blob)
    }
}
