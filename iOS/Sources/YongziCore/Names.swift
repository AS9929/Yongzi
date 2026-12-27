// Copyright © 2026 Max
// 重建 name 表里的身份记录。作者、版权、许可和版本说明沿用原字体。
// 记录的排序和字符串的存放方式与 fontTools 相同，两个引擎的结果可以逐字节对比。
import Foundation

enum Names {
    private static let identity: Set<Int> = [1, 2, 3, 4, 6, 16, 17, 18, 21, 22, 25]

    static func build(_ source: View, family: String, region: String, style: String) -> [UInt8] {
        typealias Record = (platform: Int, encoding: Int, language: Int, name: Int, bytes: [UInt8])
        var records: [Record] = []
        let strings = source.u16(4)
        for index in 0..<source.u16(2) {
            let record = 6 + index * 12
            let name = source.u16(record + 6)
            if identity.contains(name) { continue }
            records.append(
                (
                    source.u16(record), source.u16(record + 2), source.u16(record + 4), name,
                    source.sub(strings + source.u16(record + 10), source.u16(record + 8)).bytes
                ))
        }
        let display = "\(family) \(region)"
        let postScript = "\(display.replacingOccurrences(of: " ", with: ""))-\(style)"
        let group = region == "MO" ? "TC" : region
        let typographic = "\(family.hasPrefix(".") ? "." : "")PingFang \(group)"
        let values = [
            (1, display), (2, style), (3, postScript), (4, "\(display) \(style)"), (6, postScript),
            (16, typographic), (17, style),
        ]
        for (platform, encoding, language) in [(0, 4, 0), (3, 1, 0x409)] {
            for (name, text) in values {
                let bytes = text.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
                records.append((platform, encoding, language, name, bytes))
            }
        }
        records.sort { a, b in
            if a.platform != b.platform { return a.platform < b.platform }
            if a.encoding != b.encoding { return a.encoding < b.encoding }
            if a.language != b.language { return a.language < b.language }
            if a.name != b.name { return a.name < b.name }
            return a.bytes.lexicographicallyPrecedes(b.bytes)
        }
        var table = Bytes()
        table.u16(0)
        table.u16(records.count)
        table.u16(6 + records.count * 12)
        var pool: [UInt8] = []
        var placed: [[UInt8]: Int] = [:]
        for record in records {
            // 内容相同的字符串只存一份。
            let offset = placed[record.bytes] ?? pool.count
            if placed[record.bytes] == nil {
                placed[record.bytes] = offset
                pool += record.bytes
            }
            table.u16(record.platform)
            table.u16(record.encoding)
            table.u16(record.language)
            table.u16(record.name)
            table.u16(record.bytes.count)
            table.u16(offset)
        }
        table.append(pool)
        return table.data
    }
}
