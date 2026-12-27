// Copyright © 2026 Max
// 关于页和许可页，内容与 Mac 版的「关于永字」一致。
import SwiftUI

struct AboutScreen: View {
    private static let source = URL(string: "https://github.com/AS9929/Yongzi")!

    private var version: String {
        let short = info("CFBundleShortVersionString")
        let build = info("CFBundleVersion")
        return "版本 \(short)（\(build)）"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Image("Mark")
                    .resizable()
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12))
                    )
                    .accessibilityHidden(true)
                Text("永字").font(.title2.weight(.semibold)).padding(.top, 16)
                Text(version).font(.footnote).foregroundStyle(.secondary).padding(.top, 4)

                VStack(alignment: .leading, spacing: 12) {
                    Text("把旧版中文集合和配套的数英字体转换成 iOS 27 的字体文件。只使用原包字形，不补字、不上传、不修改设备。")
                    Text("字体和转换结果不在源码的 MIT 许可范围内，请确认你有权使用它们。本工具与 Apple 和 lara-f2 无隶属关系。")
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 28)

                VStack(spacing: 0) {
                    Divider()
                    row("开发者") { Text(info("DeveloperName")).foregroundStyle(.secondary) }
                    Divider()
                    Link(destination: Self.source) {
                        row("源代码") { Text("GitHub").foregroundStyle(.secondary) }
                    }
                    Divider()
                    NavigationLink(value: Route.license) {
                        row("许可") {
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Divider()
                }
                .padding(.top, 28)

                Text("© 2026 \(info("DeveloperName"))")
                    .font(.caption).foregroundStyle(.tertiary).padding(.top, 20)
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack {
            Text(title).foregroundStyle(Color.primary)
            Spacer()
            trailing()
        }
        .font(.body)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private func info(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
    }
}

struct LicenseScreen: View {
    /// 许可文件按 80 列折行，在手机上会断成长短不齐的行，这里把每段接回一行再由系统折行。
    private var text: String {
        guard let url = Bundle.main.url(forResource: "LICENSE", withExtension: "txt"),
            let raw = try? String(contentsOf: url, encoding: .utf8)
        else { return "无法读取许可文件，请检查应用包。" }
        return raw.components(separatedBy: "\n\n")
            .map { $0.split(whereSeparator: \.isNewline).joined(separator: " ") }
            .joined(separator: "\n\n")
    }

    var body: some View {
        ScrollView {
            Text(text)
                .font(.footnote)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
        }
        .navigationTitle("许可")
        .navigationBarTitleDisplayMode(.inline)
    }
}
