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

    /// 把集合里的一个条目拆成独立的字体数据，用于显示样张和让系统的字体引擎检查。
    static func single(_ face: Face) -> Data {
        var out = Bytes()
        let names = face.tables.keys.sorted()
        directory(&out, version: face.version, count: names.count)
        var position = 12 + 16 * names.count
        for name in names {
            let record = face.tables[name]!
            out.u32(Int(name))
            out.u32(Int(record.checksum))
            out.u32(position)
            out.u32(record.view.count)
            position += (record.view.count + 3) & ~3
        }
        out.data.reserveCapacity(position)
        for name in names {
            out.append(face.tables[name]!.view)
            while out.data.count & 3 != 0 { out.u8(0) }
        }
        return Data(out.data)
    }
}
