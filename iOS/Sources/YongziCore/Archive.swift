// Copyright © 2026 Max
// 用系统自带的 libarchive 读 ZIP、RAR 和 7z。压缩包只顺序读一遍，
// 选中的文件边解压边写到磁盘，不把整个文件放进内存。
import CArchive
import Foundation

enum Archive {
    /// choose 看到每个文件的路径，返回它要写到哪里，返回 nil 表示跳过。
    /// progress 收到 0 到 1 之间的进度，按已经读过的压缩包字节数估算。
    static func extract(
        _ url: URL, progress: (Double) -> Void = { _ in }, choose: ([String]) throws -> URL?
    ) throws {
        let total = Double((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        func report(_ archive: OpaquePointer) {
            if total > 0 { progress(min(Double(archive_filter_bytes(archive, -1)) / total, 1)) }
        }
        guard let archive = archive_read_new() else { throw ConvertError("无法读取压缩包") }
        defer { archive_read_free(archive) }
        archive_read_support_filter_all(archive)
        archive_read_support_format_all(archive)
        guard archive_read_open_filename(archive, url.path, 1 << 16) == 0 else {
            throw ConvertError("\(url.lastPathComponent) 已损坏，或不是受支持的压缩格式")
        }
        let size = 1 << 20
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buffer.deallocate() }
        var entry: OpaquePointer?
        while true {
            let status = archive_read_next_header(archive, &entry)
            if status == 1 { break }
            report(archive)
            // -10 和 -20 是可以继续的警告，更小的值表示压缩包读不下去了。
            guard status >= -20, let entry else { throw ConvertError(failure(archive, url)) }
            guard archive_entry_filetype(entry) == S_IFREG else { continue }
            // RAR 的文件名是 Unicode，旧 ZIP 的可能是 GBK。取不到 UTF-8 时按原始字节读，
            // 需要比较的目录名和文件名都是 ASCII，不受影响。
            let raw = archive_entry_pathname_utf8(entry) ?? archive_entry_pathname(entry)
            guard let raw else { continue }
            let path = String(
                decoding: UnsafeBufferPointer(start: raw, count: strlen(raw)).map(UInt8.init),
                as: UTF8.self)
            let parts = path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).map(String.init)
            guard let target = try choose(parts) else { continue }
            if archive_entry_is_encrypted(entry) == 1 { throw ConvertError("压缩包有密码，请先解压再选择") }
            guard let file = fopen(target.path, "wb") else { throw ConvertError("无法写入临时文件") }
            defer { fclose(file) }
            while true {
                let count = archive_read_data(archive, buffer, size)
                if count == 0 { break }
                guard count > 0 else { throw ConvertError(failure(archive, url)) }
                guard fwrite(buffer, 1, count, file) == count else {
                    throw ConvertError("存储空间不足，无法解压")
                }
            }
        }
    }

    private static func failure(_ archive: OpaquePointer, _ url: URL) -> String {
        let detail = archive_error_string(archive).map { String(cString: $0) } ?? ""
        if detail.lowercased().contains("encrypt") || detail.lowercased().contains("passphrase") {
            return "压缩包有密码，请先解压再选择"
        }
        return "\(url.lastPathComponent) 已损坏，无法解压"
    }
}
