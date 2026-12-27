// Copyright © 2026 Max
// 转换记录：每次转换留一条，成功的指向「文件」里的结果文件夹，失败的记下原因。
import Foundation
import YongziCore

struct Record: Codable, Identifiable, Equatable {
    var id = UUID()
    /// 结果文件夹的名称，在应用的文稿目录下。失败的记录里是字体包的名称。
    var title: String
    /// 选进来的文件或文件夹的名称。
    var source: String
    var date = Date()
    var mode: String
    var chineseEntries = 0
    var latinFiles = 0
    var log: [String] = []
    var failure: String?
    /// 结果文件夹已经不在，而且它的名称后来被别的结果用了。这条记录不再指向任何文件。
    var gone: Bool?

    var summary: String {
        if let failure { return failure }
        var parts: [String] = []
        if chineseEntries > 0 { parts.append("中文 \(chineseEntries) 个条目") }
        if latinFiles > 0 { parts.append("数英 \(latinFiles) 个文件") }
        return parts.joined(separator: "，")
    }
}

struct ResultFile: Identifiable {
    let url: URL
    let folder: String
    let name: String
    let size: Int
    var id: URL { url }
}

enum Results {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private static var store: URL {
        let folder = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("history.json")
    }

    static func load() -> [Record] {
        guard let data = try? Data(contentsOf: store) else { return [] }
        return (try? JSONDecoder().decode([Record].self, from: data)) ?? []
    }

    static func save(_ records: [Record]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: store, options: .atomic)
    }

    static func folder(_ record: Record) -> URL { documents.appendingPathComponent(record.title) }

    /// 结果可能已经在「文件」里被移走或删除。
    static func exists(_ record: Record) -> Bool {
        record.failure == nil && record.gone != true && !record.title.isEmpty
            && FileManager.default.fileExists(atPath: folder(record).path)
    }

    static func files(_ record: Record) -> [ResultFile] {
        let root = folder(record)
        let base = root.standardizedFileURL.pathComponents.count
        var found: [ResultFile] = []
        let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
        while let file = walker?.nextObject() as? URL {
            guard
                let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                values.isRegularFile == true
            else { continue }
            let parts = file.standardizedFileURL.pathComponents.dropFirst(base)
            found.append(
                ResultFile(
                    url: file, folder: parts.dropLast().joined(separator: "/"),
                    name: file.lastPathComponent,
                    size: values.fileSize ?? 0))
        }
        return found.sorted { ($0.folder, $0.name) < ($1.folder, $1.name) }
    }

    static func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    /// 改名的检查结果：nil 表示可以用，否则是不能用的原因。
    static func problem(with name: String, renaming record: Record) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "名称不能为空" }
        if trimmed.contains("/") || trimmed.contains(":") || trimmed.hasPrefix(".") {
            return "名称不能包含 / 和 :，也不能以 . 开头"
        }
        if trimmed != record.title,
            FileManager.default.fileExists(atPath: documents.appendingPathComponent(trimmed).path)
        {
            return "已经有一个叫「\(trimmed)」的结果"
        }
        return nil
    }
}
