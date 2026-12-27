// Copyright © 2026 Max
// 主界面：样张、待转换的字体包和转换按钮。
import SwiftUI
import YongziCore

struct SpecimenScreen: View {
    @EnvironmentObject private var model: Model
    @State private var picker = DocumentPicker()

    private var item: Item? { model.selected }
    private var loaded: Bool { item?.pack != nil }
    private var allDone: Bool {
        !model.items.isEmpty && model.ready.isEmpty && !model.running && !model.finished.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 12)
            hero
            if let item, item.weights.count > 1 { weightRow(item).padding(.top, 24) }
            Spacer(minLength: 16)
            if model.items.count > 1 { queue.padding(.bottom, 16) }
            if !model.items.isEmpty && !allDone {
                Picker("转换内容", selection: $model.mode) {
                    ForEach(Mode.allCases, id: \.self) { Text(Model.modeLabels[$0]!).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(model.running)
                .padding(.bottom, 14)
            }
            if let item, item.stage == .reading {
                ProgressView(value: item.progress).padding(.bottom, 10)
            }
            Text(caption)
                .font(.footnote)
                .foregroundStyle(failure == nil ? Color.secondary : Color.red)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
            action
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
        .navigationTitle("永字")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if !model.items.isEmpty {
                    Menu("添加") {
                        Button("选择字体包") { pick() }
                        Button("选择解压后的文件夹") { pick(folders: true) }
                    }
                    .disabled(model.running)
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink(value: Route.about) { Text("关于") }
                NavigationLink(value: Route.history) { Text("记录") }
            }
        }
    }

    private func pick(folders: Bool = false) {
        picker.present(folders: folders) { model.add($0) }
    }

    private var failure: String? {
        if case .failed(let reason) = item?.stage { return reason }
        return nil
    }

    /// 两行大字。转换前是淡墨，转换时墨色从左到右填满。
    private var hero: some View {
        let chinese = item?.pack?.hasChinese ?? true
        let size: CGFloat = model.items.count > 1 ? 54 : 68
        let lines = VStack(alignment: .leading, spacing: 4) {
            Text(chinese ? "永和九年，" : "Aa Bb Cc").font(
                model.font(item, weight: model.weight, size: size))
            Text(chinese ? "岁在癸丑" : "0123456789").font(
                model.font(item, weight: model.weight, size: size))
            Text(chinese ? "Aa Bb Cc 0123456789" : "The quick brown fox, 12:45")
                .font(model.font(item, weight: model.weight, size: 22))
                .padding(.top, 10)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        let ink = item?.stage == .done ? 1 : item?.stage == .converting ? item?.progress ?? 0 : 0
        return ZStack(alignment: .leading) {
            lines.foregroundStyle(loaded ? .secondary : .quaternary)
            lines.foregroundStyle(.primary)
                .mask(alignment: .leading) {
                    GeometryReader { area in Rectangle().frame(width: area.size.width * ink) }
                }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("样张")
    }

    private func weightRow(_ item: Item) -> some View {
        HStack(spacing: 0) {
            ForEach(item.weights, id: \.self) { weight in
                Button {
                    model.weight = weight
                } label: {
                    VStack(spacing: 6) {
                        Text("永").font(model.font(item, weight: weight, size: 26))
                        Text(Model.weightLabels[weight] ?? weight).font(.system(size: 10))
                        Rectangle().frame(width: 18, height: 2).opacity(
                            weight == model.weight ? 1 : 0)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(weight == model.weight ? .primary : .secondary)
                }
                .accessibilityLabel(Model.weightLabels[weight] ?? weight)
            }
        }
    }

    /// 一次选了多套时列在这里，点一行切换样张。
    private var queue: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(model.items) { entry in
                    HStack(spacing: 12) {
                        Rectangle().frame(width: 2, height: 30).opacity(
                            entry.id == item?.id ? 1 : 0)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.name).font(.subheadline).lineLimit(1)
                            Text(status(entry)).font(.caption)
                                .foregroundStyle(isFailed(entry) ? Color.red : Color.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if !model.running {
                            Button {
                                model.remove(entry.id)
                            } label: {
                                Image(systemName: "xmark").font(.caption).foregroundStyle(
                                    .secondary
                                )
                                .frame(width: 32, height: 32)
                            }
                            .accessibilityLabel("从列表移除 \(entry.name)")
                        }
                    }
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                    .onTapGesture { model.selection = entry.id }
                }
            }
        }
        .frame(maxHeight: 200)
    }

    private func isFailed(_ entry: Item) -> Bool {
        if case .failed = entry.stage { return true }
        return false
    }

    private func status(_ entry: Item) -> String {
        switch entry.stage {
        case .reading: return "正在读取 \(Int(entry.progress * 100))%"
        case .ready: return entry.contents
        case .converting: return "正在转换 \(Int(entry.progress * 100))%"
        case .done: return "已完成，\(model.record(entry.record)?.summary ?? "")"
        case .failed(let reason): return reason
        }
    }

    private var caption: String {
        guard let item else {
            return "选旧版字体包，转成 iOS 27 的字体文件。支持 RAR、ZIP 和 PingFang.ttc，可以一次选多套，全部在本机完成。"
        }
        if model.items.count > 1 {
            if model.running {
                return "正在转换，已完成 \(model.finished.count) 套，共 \(model.items.count) 套"
            }
            if allDone {
                let failed = model.items.filter(isFailed).count
                return failed == 0
                    ? "\(model.finished.count) 套全部完成，结果在「文件」› 我的 iPhone › 永字。"
                    : "完成 \(model.finished.count - failed) 套，\(failed) 套没有成功，原因见上面的列表。"
            }
            return "已选 \(model.items.count) 套，同名的结果会自动编号，不会互相覆盖。"
        }
        switch item.stage {
        case .reading:
            return "正在读取 \(item.url.lastPathComponent)，已完成 \(Int(item.progress * 100))%。大的压缩包要等一会儿。"
        case .ready: return "\(item.name)：\(item.contents)。转换只整理条目和文件结构，字形原样保留。"
        case .converting: return "正在转换并逐项核对"
        case .done:
            let record = model.record(item.record)
            return
                "\(record?.summary ?? "")，已核对。结果在「文件」› 我的 iPhone › 永字 › \(record?.title ?? item.name)。"
        case .failed(let reason): return reason
        }
    }

    @ViewBuilder private var action: some View {
        if model.items.isEmpty {
            Button("选择字体包") { pick() }.buttonStyle(Ink())
            Button("选择解压后的文件夹") { pick(folders: true) }
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 44)
        } else if allDone {
            HStack(spacing: 12) {
                if model.finished.count == 1, let id = model.finished[0].record,
                    model.record(id)?.failure == nil
                {
                    NavigationLink(value: Route.record(id)) { Text("查看结果") }.buttonStyle(Ink())
                } else {
                    NavigationLink(value: Route.history) { Text("查看记录") }.buttonStyle(Ink())
                }
                Button("清空") { model.clear() }
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 72, minHeight: 52)
            }
        } else if model.ready.isEmpty && !model.running
            && !model.items.contains(where: { $0.stage == .reading })
        {
            Button("重新选择") {
                model.clear()
                pick()
            }
            .buttonStyle(Ink())
        } else {
            let reading = model.items.contains { $0.stage == .reading }
            Button(reading ? "正在读取" : model.ready.count > 1 ? "转换 \(model.ready.count) 套" : "转换") {
                model.convert()
            }
            .buttonStyle(Ink())
            .disabled(model.running || model.ready.isEmpty || reading)
        }
    }
}
