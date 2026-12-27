// Copyright © 2026 Max
// 从 ZIP 里取出 PingFang.ttc。只读中央目录和需要的那一个文件，忽略压缩包里的其他路径。
import Compression
import Foundation

enum Zip {
    private static func le16(_ view: View, _ offset: Int) -> Int {
        view.u8(offset) | view.u8(offset + 1) << 8
    }

    private static func le32(_ view: View, _ offset: Int) -> Int {
        le16(view, offset) | le16(view, offset + 2) << 16
    }

    static func extractChineseCollection(_ url: URL) throws -> Blob {
        guard let blob = try? Blob(url) else { throw ConvertError("无法读取 \(url.lastPathComponent)") }
        let file = blob.view
        var end = file.count - 22
        while end >= 0, le32(file, end) != 0x0605_4B50 { end -= 1 }
        guard end >= 0 else { throw ConvertError("压缩包已损坏，或不是 ZIP 格式") }
        var cursor = le32(file, end + 16)
        var matches: [(method: Int, packed: Int, size: Int, header: Int)] = []
        let wanted = Array("pingfang.ttc".utf8)
        for _ in 0..<le16(file, end + 10) {
            guard le32(file, cursor) == 0x0201_4B50 else { break }
            let nameLength = le16(file, cursor + 28)
            let name = file.sub(cursor + 46, nameLength).bytes
            // 文件名可能是 GBK 编码，只比较最后一段的 ASCII 字节。
            let leaf = name.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false)
                .last
            let lower = (leaf ?? []).map { $0 >= 65 && $0 <= 90 ? $0 + 32 : $0 }
            if lower == wanted, !String(decoding: name, as: UTF8.self).contains("__MACOSX") {
                matches.append(
                    (
                        le16(file, cursor + 10), le32(file, cursor + 20), le32(file, cursor + 24),
                        le32(file, cursor + 42)
                    ))
            }
            cursor += 46 + nameLength + le16(file, cursor + 30) + le16(file, cursor + 32)
        }
        guard !matches.isEmpty else { throw ConvertError("没有找到旧版 PingFang.ttc") }
        guard matches.count == 1 else { throw ConvertError("压缩包中有多个 PingFang.ttc，请解压后单独选择") }
        let entry = matches[0]
        guard entry.size != 0xFFFF_FFFF, entry.packed != 0xFFFF_FFFF,
            le32(file, entry.header) == 0x0403_4B50
        else { throw ConvertError("暂不支持这种 ZIP 格式") }
        let start =
            entry.header + 30 + le16(file, entry.header + 26) + le16(file, entry.header + 28)
        let packed = file.sub(start, entry.packed)
        if blob.overrun { throw ConvertError("压缩包已损坏，或不是 ZIP 格式") }
        switch entry.method {
        case 0:
            return Blob(Data(buffer: packed.buffer))
        case 8:
            var output = Data(count: entry.size)
            let written = output.withUnsafeMutableBytes { target in
                compression_decode_buffer(
                    target.bindMemory(to: UInt8.self).baseAddress!, entry.size,
                    packed.buffer.baseAddress!, packed.count, nil, COMPRESSION_ZLIB)
            }
            guard written == entry.size else { throw ConvertError("压缩包已损坏，无法解压 PingFang.ttc") }
            return Blob(output)
        default:
            throw ConvertError("暂不支持这种 ZIP 压缩方式")
        }
    }
}
