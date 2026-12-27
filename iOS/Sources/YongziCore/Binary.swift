// Copyright © 2026 Max
// 读写大端字节。读取越界时返回 0 并记下标记，由调用方在解析后统一报错，避免损坏的字体让应用崩溃。
import Foundation

public struct ConvertError: Error, CustomStringConvertible {
    public let description: String
    public init(_ message: String) { description = message }
}

/// 整个文件以内存映射方式打开，60 MB 的模板不会占用同样多的内存。
final class Blob {
    let storage: NSData
    let base: UnsafePointer<UInt8>
    let count: Int
    var overrun = false

    init(_ url: URL) throws {
        storage = try NSData(contentsOf: url, options: .alwaysMapped)
        base = storage.bytes.assumingMemoryBound(to: UInt8.self)
        count = storage.length
    }

    init(_ data: Data) {
        storage = data as NSData
        base = storage.bytes.assumingMemoryBound(to: UInt8.self)
        count = storage.length
    }

    var view: View { View(blob: self, start: 0, count: count) }
}

struct View {
    let blob: Blob
    let start: Int
    let count: Int

    @inline(__always) func u8(_ offset: Int) -> Int {
        guard offset >= 0, offset < count else {
            blob.overrun = true
            return 0
        }
        return Int(blob.base[start + offset])
    }

    @inline(__always) func u16(_ offset: Int) -> Int { (u8(offset) << 8) | u8(offset + 1) }
    @inline(__always) func i16(_ offset: Int) -> Int { Int(Int16(truncatingIfNeeded: u16(offset))) }
    @inline(__always) func i8(_ offset: Int) -> Int { Int(Int8(truncatingIfNeeded: u8(offset))) }
    @inline(__always) func u32(_ offset: Int) -> Int { (u16(offset) << 16) | u16(offset + 2) }
    @inline(__always) func i32(_ offset: Int) -> Int { Int(Int32(truncatingIfNeeded: u32(offset))) }

    func sub(_ offset: Int, _ length: Int? = nil) -> View {
        let from = min(max(offset, 0), count)
        let size = min(max(length ?? (count - from), 0), count - from)
        if offset < 0 || offset > count || (length ?? 0) > count - from { blob.overrun = true }
        return View(blob: blob, start: start + from, count: size)
    }

    var bytes: [UInt8] { Array(UnsafeBufferPointer(start: blob.base + start, count: count)) }
    var buffer: UnsafeBufferPointer<UInt8> {
        UnsafeBufferPointer(start: blob.base + start, count: count)
    }
}

struct Bytes {
    var data: [UInt8] = []
    mutating func u8(_ value: Int) { data.append(UInt8(truncatingIfNeeded: value)) }
    mutating func u16(_ value: Int) {
        u8(value >> 8)
        u8(value)
    }
    mutating func u32(_ value: Int) {
        u16(value >> 16)
        u16(value)
    }
    mutating func append(_ view: View) { data.append(contentsOf: view.buffer) }
    mutating func append(_ other: [UInt8]) { data.append(contentsOf: other) }
}

func tag(_ name: String) -> UInt32 {
    name.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
}

/// 与 fontTools 的 otRound 相同，.5 向上取整。
@inline(__always) func otRound(_ value: Double) -> Int { Int((value + 0.5).rounded(.down)) }
/// 与 Python 的 round 相同，.5 取偶数。
@inline(__always) func pyRound(_ value: Double) -> Int { Int(value.rounded(.toNearestOrEven)) }
