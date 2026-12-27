// Copyright © 2026 Max
// 写出字体集合。原字体的表直接从映射的文件复制，多个条目共用的数据只写一份。
import Foundation

enum Collection {
    static func checksum(_ bytes: UnsafeBufferPointer<UInt8>) -> UInt32 {
        var sum: UInt32 = 0
        var index = 0
        while index + 4 <= bytes.count {
            sum &+=
                UInt32(bytes[index]) << 24 | UInt32(bytes[index + 1]) << 16
                | UInt32(bytes[index + 2]) << 8 | UInt32(bytes[index + 3])
            index += 4
        }
        var shift: UInt32 = 24
        while index < bytes.count {
            sum &+= UInt32(bytes[index]) << shift
            shift -= 8
            index += 1
        }
        return sum
    }

    private static func directory(_ out: inout Bytes, version: UInt32, count: Int) {
        var selector = 0
        while 1 << (selector + 1) <= count { selector += 1 }
        out.u32(Int(version))
        out.u16(count)
        out.u16(16 << selector)
        out.u16(selector)
        out.u16(count * 16 - 16 << selector)
    }

    /// 每个条目沿用原字体除 name 和 DSIG 以外的全部表，再配上新的 name 表。
    static func write(source: Blob, entries: [(face: Face, names: [UInt8])], to url: URL) throws {
        let skipped: Set<UInt32> = [tag("name"), tag("DSIG")]
        let nameTag = tag("name")
        let kept = entries.map { entry in
            (entry.face.tables.keys.filter { !skipped.contains($0) } + [nameTag]).sorted()
        }
        var header = Bytes()
        header.u32(Int(tag("ttcf")))
        header.u32(0x0001_0000)
        header.u32(entries.count)
        var position = 12 + 4 * entries.count
        for tags in kept {
            header.u32(position)
            position += 12 + 16 * tags.count
        }
        // 键是原文件里的位置，负数是第几个新建的 name 表。
        var placed: [Int: Int] = [:]
        var order: [Int] = []
        for (index, entry) in entries.enumerated() {
            directory(&header, version: entry.face.version, count: kept[index].count)
            for name in kept[index] {
                let record = name == nameTag ? nil : entry.face.tables[name]
                let key = record?.view.start ?? -(index + 1)
                let length = record?.view.count ?? entry.names.count
                if placed[key] == nil {
                    placed[key] = position
                    order.append(key)
                    position += (length + 3) & ~3
                }
                header.u32(Int(name))
                header.u32(Int(record?.checksum ?? entry.names.withUnsafeBufferPointer(checksum)))
                header.u32(placed[key]!)
                header.u32(length)
            }
        }
        guard position < 0xFFFF_FFFF else { throw ConvertError("转换结果超过 4 GB，无法保存") }

        var lengths: [Int: Int] = [:]
        for entry in entries {
            for record in entry.face.tables.values {
                lengths[record.view.start] = record.view.count
            }
        }
        FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let file = try? FileHandle(forWritingTo: url) else {
            throw ConvertError("无法写入 \(url.lastPathComponent)")
        }
        defer { try? file.close() }
        try file.write(contentsOf: Data(header.data))
        let padding = Data(count: 3)
        for key in order {
            let length: Int
            if key < 0 {
                let names = entries[-key - 1].names
                length = names.count
                try file.write(contentsOf: Data(names))
            } else {
                length = lengths[key]!
                // 不复制，直接把映射的内存交给系统写出。
                try file.write(
                    contentsOf: Data(
                        bytesNoCopy: UnsafeMutableRawPointer(mutating: source.base + key),
                        count: length, deallocator: .none))
            }
            if length & 3 != 0 { try file.write(contentsOf: padding.prefix(4 - length & 3)) }
        }
    }

    enum TableData {
        case view(View)
        case bytes([UInt8])

        var count: Int {
            switch self {
            case .view(let view): return view.count
            case .bytes(let bytes): return bytes.count
            }
        }
    }

    /// fontTools 保存 TrueType 字体时的表顺序：这些表在前，其余按名称排序。
    private static let leading = [
        "head", "hhea", "maxp", "OS/2", "hmtx", "LTSH", "VDMX", "hdmx", "DMAP", "cmap", "fpgm",
        "prep", "cvt ",
        "loca", "glyf", "kern", "name", "post", "gasp", "PCLT",
    ].map(tag)

    /// 写出单个字体文件，重新计算各表和整个文件的校验和。
    static func writeFont(version: UInt32, tables input: [UInt32: TableData], to url: URL) throws {
        var tables = input
        let headTag = tag("head")
        guard let original = tables[headTag], original.count >= 12 else {
            throw ConvertError("字体缺少 head 表")
        }
        var head: [UInt8]
        switch original {
        case .view(let view): head = view.bytes
        case .bytes(let bytes): head = bytes
        }
        head.replaceSubrange(8..<12, with: [0, 0, 0, 0])
        tables[headTag] = .bytes(head)

        let names = tables.keys.sorted()
        let order = leading.filter { tables[$0] != nil } + names.filter { !leading.contains($0) }
        var offsets: [UInt32: Int] = [:]
        var position = 12 + 16 * names.count
        for name in order {
            offsets[name] = position
            position += (tables[name]!.count + 3) & ~3
        }
        var sums: [UInt32: UInt32] = [:]
        for (name, data) in tables {
            switch data {
            case .view(let view): sums[name] = checksum(view.buffer)
            case .bytes(let bytes): sums[name] = bytes.withUnsafeBufferPointer(checksum)
            }
        }
        var header = Bytes()
        directory(&header, version: version, count: names.count)
        for name in names {
            header.u32(Int(name))
            header.u32(Int(sums[name]!))
            header.u32(offsets[name]!)
            header.u32(tables[name]!.count)
        }
        // 整个文件的校验和等于目录的校验和加上各表的校验和。
        let total = sums.values.reduce(header.data.withUnsafeBufferPointer(checksum)) { $0 &+ $1 }
        let adjustment = 0xB1B0_AFBA &- total
        head.replaceSubrange(
            8..<12, with: (0..<4).map { UInt8(truncatingIfNeeded: adjustment >> (24 - 8 * $0)) })
        tables[headTag] = .bytes(head)

        FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let file = try? FileHandle(forWritingTo: url) else {
            throw ConvertError("无法写入 \(url.lastPathComponent)")
        }
        defer { try? file.close() }
        try file.write(contentsOf: Data(header.data))
        let padding = Data(count: 3)
        for name in order {
            let length = tables[name]!.count
            switch tables[name]! {
            case .view(let view):
                try file.write(
                    contentsOf: Data(
                        bytesNoCopy: UnsafeMutableRawPointer(mutating: view.buffer.baseAddress!),
                        count: length,
                        deallocator: .none))
            case .bytes(let bytes):
                try file.write(contentsOf: Data(bytes))
            }
            if length & 3 != 0 { try file.write(contentsOf: padding.prefix(4 - length & 3)) }
        }
    }
}
