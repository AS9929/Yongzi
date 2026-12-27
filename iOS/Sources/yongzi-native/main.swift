// Copyright © 2026 Max
// Swift 引擎的命令行入口，用于在 Mac 上和 Python 引擎对比结果。
import Foundation
import YongziCore

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    print("用法：yongzi-native <PingFang.ttc 或 ZIP> <输出 PingFangUI.ttc>")
    exit(2)
}
let started = Date()
do {
    let pack = try Pack(URL(fileURLWithPath: arguments[1]))
    let report = try pack.convert(to: URL(fileURLWithPath: arguments[2]))
    print(
        String(
            format: "%@：%d 个源条目，写出 %d 个条目，用时 %.2f 秒", pack.title, report.sources, report.entries,
            Date().timeIntervalSince(started)))
} catch {
    print("失败　\(error)")
    exit(1)
}
