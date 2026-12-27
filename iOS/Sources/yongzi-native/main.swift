// Copyright © 2026 Max
// Swift 引擎的命令行入口，用于在 Mac 上和 Python 引擎对比结果。
import Foundation
import YongziCore

var arguments = Array(CommandLine.arguments.dropFirst())
var mode = Mode.both
if arguments.count >= 2, arguments[0] == "--mode", let chosen = Mode(rawValue: arguments[1]) {
    mode = chosen
    arguments.removeFirst(2)
}
guard arguments.count == 2 else {
    print("用法：yongzi-native [--mode both|chinese|english] <字体包> <输出目录>")
    exit(2)
}

func peakMemory() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
        MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return Double(info.ledger_phys_footprint_peak) / 1_048_576
}

let started = Date()
do {
    let output = URL(fileURLWithPath: arguments[1])
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let pack = try Pack(URL(fileURLWithPath: arguments[0]))
    let result = try pack.convert(mode: mode, into: output, log: { print($0) })
    print(
        String(
            format: "中文 %d 个条目，数英 %d 个文件，用时 %.2f 秒，内存峰值 %.0f MB", result.chineseEntries,
            result.latinFiles,
            Date().timeIntervalSince(started), peakMemory()))
} catch {
    print("失败　\(error)")
    exit(1)
}
