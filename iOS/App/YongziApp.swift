// Copyright © 2026 Max
// 永字的 iOS 版：在手机上把旧版字体包转成 iOS 27 的字体文件。
import SwiftUI

@main
struct YongziApp: App {
    @StateObject private var model = Model()
    @State private var path: [Route] = []

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $path) {
                SpecimenScreen()
                    .navigationDestination(for: Route.self) { route in
                        switch route {
                        case .history: HistoryScreen()
                        case .about: AboutScreen()
                        case .license: LicenseScreen()
                        case .record(let id): RecordScreen(id: id)
                        }
                    }
            }
            .tint(.primary)
            .environmentObject(model)
            .onAppear {
                model.runLaunchArguments()
                // 自动化测试用：-screen 指定启动后直接打开的界面。
                switch UserDefaults.standard.string(forKey: "screen") {
                case "history": path = [.history]
                case "about": path = [.about]
                case "license": path = [.about, .license]
                case "record": path = model.history.first.map { [.history, .record($0.id)] } ?? []
                default: break
                }
            }
        }
    }
}

enum Route: Hashable {
    case history
    case about
    case license
    case record(UUID)
}

/// 主按钮：一整条墨色。
struct Ink: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Color(.systemBackground))
            .background(Color.primary.opacity(!enabled ? 0.25 : configuration.isPressed ? 0.7 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
