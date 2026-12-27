// Copyright © 2026 Max
// 转换记录和单个结果的管理：查看文件、导出、改名、删除。
import SwiftUI

struct HistoryScreen: View {
    @EnvironmentObject private var model: Model
    @State private var deleting: Record?
    @State private var deletingAll = false

    var body: some View {
        Group {
            if model.history.isEmpty {
                VStack(spacing: 8) {
                    Text("还没有转换记录").font(.headline)
                    Text("转换过的字体包会列在这里，可以再次导出、改名或删除。")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(40)
            } else {
                List {
                    ForEach(model.history) { record in
                        NavigationLink(value: Route.record(record.id)) { row(record) }
                            .swipeActions {
                                Button("删除") { deleting = record }.tint(.red)
                            }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("记录")
        .toolbar {
            if !model.history.isEmpty {
                Button("全部删除") { deletingAll = true }
            }
        }
        .confirmationDialog(
            "删除「\(deleting?.title ?? "")」？",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button("删除记录和结果文件", role: .destructive) { deleting.map(model.delete) }
        } message: {
            Text("「文件」里的结果文件夹会一并删除，不能恢复。")
        }
        .confirmationDialog(
            "删除全部 \(model.history.count) 条记录？", isPresented: $deletingAll, titleVisibility: .visible
        ) {
            Button("删除全部记录和结果文件", role: .destructive) { model.deleteAll() }
        } message: {
            Text("「文件」里的结果文件夹会一并删除，不能恢复。")
        }
    }

    private func row(_ record: Record) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.title).font(.body)
            Text(detail(record))
                .font(.footnote)
                .foregroundStyle(record.failure == nil ? Color.secondary : Color.red)
                .lineLimit(2)
            Text(record.date.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }

    private func detail(_ record: Record) -> String {
        if record.failure != nil { return "没有成功：\(record.summary)" }
        return Results.exists(record) ? record.summary : "\(record.summary)（结果已不在「文件」里）"
    }
}

struct RecordScreen: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let id: UUID
    @State private var deleting = false
    @State private var renaming = false
    @State private var name = ""

    var body: some View {
        if let record = model.record(id) {
            content(record)
        } else {
            Text("这条记录已经删除").foregroundStyle(.secondary)
        }
    }

    private func content(_ record: Record) -> some View {
        let files = Results.exists(record) ? Results.files(record) : []
        let folders = Dictionary(grouping: files, by: \.folder)
        return List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(record.failure == nil ? record.summary : "没有成功：\(record.summary)")
                        .foregroundStyle(record.failure == nil ? Color.primary : Color.red)
                    Text(
                        "来自 \(record.source)，\(record.date.formatted(date: .long, time: .shortened))"
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                    if record.failure == nil && files.isEmpty {
                        Text("结果已不在「文件」里，可能被移走或删除了。").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            if !files.isEmpty {
                Section {
                    ShareLink(item: Results.folder(record)) { Text("导出整套") }
                    Button("在「文件」中显示") {
                        var path = URLComponents()
                        path.scheme = "shareddocuments"
                        path.path = Results.folder(record).path
                        if let url = path.url { openURL(url) }
                    }
                    Button("改名") {
                        name = record.title
                        renaming = true
                    }
                } footer: {
                    Text("共 \(files.count) 个文件，\(Results.size(files.reduce(0) { $0 + $1.size }))")
                }
                ForEach(folders.keys.sorted(), id: \.self) { folder in
                    Section(folder) {
                        ForEach(folders[folder]!) { file in
                            ShareLink(item: file.url) {
                                HStack {
                                    Text(file.name).foregroundStyle(.primary)
                                    Spacer()
                                    Text(Results.size(file.size)).foregroundStyle(.secondary)
                                }
                                .font(.subheadline)
                            }
                        }
                    }
                }
            }
            if !record.log.isEmpty {
                Section("转换日志") {
                    Text(record.log.joined(separator: "\n")).font(.footnote).foregroundStyle(
                        .secondary)
                }
            }
            Section {
                Button(files.isEmpty ? "删除记录" : "删除记录和结果文件", role: .destructive) { deleting = true }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(record.title)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "删除「\(record.title)」？", isPresented: $deleting, titleVisibility: .visible
        ) {
            Button(files.isEmpty ? "删除记录" : "删除记录和结果文件", role: .destructive) {
                model.delete(record)
                dismiss()
            }
        } message: {
            Text(files.isEmpty ? "只删除这条记录。" : "「文件」里的结果文件夹会一并删除，不能恢复。")
        }
        .alert("改名", isPresented: $renaming) {
            TextField("名称", text: $name)
            Button("取消", role: .cancel) {}
            Button("改名") { model.rename(record, to: name) }
                .disabled(Results.problem(with: name, renaming: record) != nil)
        } message: {
            Text(Results.problem(with: name, renaming: record) ?? "「文件」里的文件夹会跟着改名。")
        }
    }
}
