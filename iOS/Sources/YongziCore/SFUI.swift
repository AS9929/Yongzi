// Copyright © 2026 Max
// 按 iOS 27 的样式顺序整理旧版 SFUI，只使用输入文件本身的数据。规则与 Mac 版的 Engine/sfui.py 相同。
import Foundation

enum SFUI {
    static let weights = [
        "Ultralight", "Thin", "Light", "Regular", "Medium", "Semibold", "Bold", "Heavy", "Black",
    ]
    /// 圆体集合在 iOS 27 里的 41 个条目顺序。
    static let softNames = weights.flatMap { weight in
        (weight == "Black" ? [""] : ["", "G1", "G2", "G3", "G4"]).map { ".SFUISoft-\(weight)\($0)" }
    }

    /// 只调整完整的 41 款集合的索引，不改动任何字体表。不符合条件时返回 false，由调用方原样复制。
    static func reorderSoft(_ source: URL, _ result: URL) throws -> Bool {
        guard let blob = try? Blob(source) else {
            throw ConvertError("无法读取 \(source.lastPathComponent)")
        }
        let view = blob.view
        guard view.count >= 12 + 4 * softNames.count, view.u32(0) == Int(tag("ttcf")),
            view.u32(4) == 0x0001_0000,
            view.u32(8) == softNames.count
        else { return false }
        let names = try FontFile(blob).faces.map { $0.postScriptName ?? "" }
        guard Set(names) == Set(softNames), names != softNames else { return false }
        var offsets: [String: Int] = [:]
        for (index, name) in names.enumerated() { offsets[name] = view.u32(12 + index * 4) }
        var index = Bytes()
        for name in softNames { index.u32(offsets[name]!) }
        try FileManager.default.copyItem(at: source, to: result)
        let file = try FileHandle(forWritingTo: result)
        try file.seek(toOffset: 12)
        try file.write(contentsOf: Data(index.data))
        try file.close()
        guard try FontFile(result).faces.map({ $0.postScriptName ?? "" }) == softNames else {
            throw ConvertError("圆体字重顺序校验失败")
        }
        return true
    }

    /// 处理旧版只有 fvar 的 TrueType 数英字体：样式按 iOS 27 的顺序排列，补上缺少的变化表。
    /// 原包只有一套轮廓，补的表里没有任何增量，各字重保持原形。已有变化数据或静态字体返回 false。
    static func adapt(_ source: URL, _ result: URL) throws -> Bool {
        let file = try FontFile(source)
        guard file.faces.count == 1, file.blob.view.u32(0) != Int(tag("ttcf")) else { return false }
        let face = file.faces[0]
        guard face.table("glyf") != nil, let fvar = face.table("fvar"),
            let maxp = face.table("maxp")
        else {
            return false
        }
        if ["gvar", "avar", "HVAR", "MVAR", "cvar", "DSIG"].contains(where: {
            face.table($0) != nil
        }) {
            return false
        }
        let axisCount = fvar.u16(8)
        let axisSize = fvar.u16(10)
        let instanceCount = fvar.u16(12)
        let instanceSize = fvar.u16(14)
        let axesStart = fvar.u16(4)
        guard axisSize >= 20, instanceSize >= 4 + 4 * axisCount else { return false }
        let axes = (0..<axisCount).map { fvar.sub(axesStart + $0 * axisSize, 20) }
        let tags = axes.map { UInt32($0.u32(0)) }
        guard let weight = tags.firstIndex(of: tag("wght")) else { return false }
        let width = tags.firstIndex(of: tag("wdth"))
        let grade = tags.firstIndex(of: tag("GRAD"))

        struct Instance {
            let name: Int, flags: Int, coordinates: [Int], postScript: Int
        }
        let instancesStart = axesStart + axisCount * axisSize
        var instances = (0..<instanceCount).map { index -> Instance in
            let record = fvar.sub(instancesStart + index * instanceSize, instanceSize)
            return Instance(
                name: record.u16(0), flags: record.u16(2),
                coordinates: (0..<axisCount).map { record.i32(4 + $0 * 4) },
                postScript: instanceSize >= 6 + 4 * axisCount
                    ? record.u16(4 + 4 * axisCount) : 0xFFFF)
        }
        if file.blob.overrun { throw ConvertError("字体文件已损坏，或不是受支持的格式") }

        // 先列出默认等级的各宽度，再列出 G1–G4。坐标是定点数，直接比较整数，顺序与比较小数相同。
        func key(_ item: Instance) -> [Int] {
            let itemWidth = width.map { item.coordinates[$0] } ?? 0
            let itemGrade = grade.map { item.coordinates[$0] } ?? 0
            return [
                grade.map { itemGrade != axes[$0].i32(8) ? 1 : 0 } ?? 0,
                width.map { itemWidth != axes[$0].i32(8) ? 1 : 0 } ?? 0,
                itemWidth, item.coordinates[weight], itemGrade,
            ]
        }
        instances = instances.enumerated().sorted { a, b in
            let first = key(a.element)
            let second = key(b.element)
            return first == second ? a.offset < b.offset : first.lexicographicallyPrecedes(second)
        }.map(\.element)
        let primary = instances.filter { key($0)[0] == 0 && key($0)[1] == 0 }

        var newFvar = Bytes()
        let withPostScript = instances.contains { $0.postScript != 0xFFFF }
        newFvar.u32(0x0001_0000)
        newFvar.u16(16)
        newFvar.u16(2)
        newFvar.u16(axisCount)
        newFvar.u16(20)
        newFvar.u16(instances.count)
        newFvar.u16(4 + 4 * axisCount + (withPostScript ? 2 : 0))
        for axis in axes { newFvar.append(axis) }
        for item in instances {
            newFvar.u16(item.name)
            newFvar.u16(item.flags)
            for coordinate in item.coordinates { newFvar.u32(coordinate) }
            if withPostScript { newFvar.u16(item.postScript) }
        }

        let glyphs = maxp.u16(4)
        var tables: [UInt32: Collection.TableData] = [:]
        for (name, record) in face.tables { tables[name] = .view(record.view) }
        tables[tag("fvar")] = .bytes(newFvar.data)
        if face.table("STAT") == nil {
            tables[tag("STAT")] = .bytes(
                stat(
                    axes: axes.map { (UInt32($0.u32(0)), $0.u16(18)) }, weight: weight,
                    values: primary.map { ($0.coordinates[weight], $0.name) }))
        }
        tables[tag("gvar")] = .bytes(gvar(axisCount: axisCount, glyphs: glyphs))
        tables[tag("avar")] = .bytes(avar(axisCount: axisCount))
        tables[tag("HVAR")] = .bytes(hvar(axisCount: axisCount, glyphs: glyphs))
        try Collection.writeFont(version: face.version, tables: tables, to: result)

        let output = try FontFile(result).faces[0]
        for name in Chinese.protected {
            guard let a = face.table(name), let b = output.table(name), a.count == b.count,
                memcmp(a.buffer.baseAddress, b.buffer.baseAddress, a.count) == 0
            else { throw ConvertError("数英原始数据发生变化（\(name)）") }
        }
        guard output.table("gvar")?.u16(12) == glyphs else { throw ConvertError("数英字形数量不一致") }
        return true
    }

    /// 样式属性表：每个轴一条记录，字重轴列出默认宽度和等级下的各个字重。
    private static func stat(
        axes: [(tag: UInt32, name: Int)], weight: Int, values: [(value: Int, name: Int)]
    )
        -> [UInt8]
    {
        var table = Bytes()
        let valueOffsets = 20 + 8 * axes.count
        table.u16(1)
        table.u16(1)
        table.u16(8)
        table.u16(axes.count)
        table.u32(20)
        table.u16(values.count)
        table.u32(values.isEmpty ? 0 : valueOffsets)
        table.u16(2)
        for (index, axis) in axes.enumerated() {
            table.u32(Int(axis.tag))
            table.u16(axis.name)
            table.u16(index)
        }
        for index in values.indices { table.u16(2 * values.count + 12 * index) }
        for item in values {
            table.u16(1)
            table.u16(weight)
            table.u16(0)
            table.u16(item.name)
            table.u32(item.value)
        }
        return table.data
    }

    /// 每个字形都没有轮廓增量。
    private static func gvar(axisCount: Int, glyphs: Int) -> [UInt8] {
        var table = Bytes()
        let data = 20 + 2 * (glyphs + 1)
        table.u16(1)
        table.u16(0)
        table.u16(axisCount)
        table.u16(0)
        table.u32(data)
        table.u16(glyphs)
        table.u16(0)
        table.u32(data)
        for _ in 0...glyphs { table.u16(0) }
        return table.data
    }

    /// 每个轴都是不改变坐标的直线映射。
    private static func avar(axisCount: Int) -> [UInt8] {
        var table = Bytes()
        table.u16(1)
        table.u16(0)
        table.u16(0)
        table.u16(axisCount)
        for _ in 0..<axisCount {
            table.u16(3)
            for value in [0xC000, 0xC000, 0, 0, 0x4000, 0x4000] { table.u16(value) }
        }
        return table.data
    }

    /// 不定义任何变化区域，所有轴上的字宽保持原值。
    private static func hvar(axisCount: Int, glyphs: Int) -> [UInt8] {
        var table = Bytes()
        table.u32(0x0001_0000)
        table.u32(20)
        table.u32(0)
        table.u32(0)
        table.u32(0)
        table.u16(1)
        table.u32(12)
        table.u16(1)
        table.u32(16)
        table.u16(axisCount)
        table.u16(0)
        table.u16(glyphs)
        table.u16(0)
        table.u16(0)
        return table.data
    }
}
