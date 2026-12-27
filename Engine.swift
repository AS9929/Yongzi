// Copyright © 2026 Max
// 运行转换引擎。引擎每行输出一个 JSON 事件，其他输出按日志处理。回调都在主线程。
import Foundation

struct EngineEvent: Decodable {
    struct Pack: Decodable {
        let name: String
        let path: String
    }

    var log: String?
    var progress: Double?
    var saved: String?
    var source: String?
    var failed: String?
    var reason: String?
    var packs: [Pack]?
    var weights: [String: String]?
    var english: String?
}

final class EngineTask {
    private let process = Process()
    private(set) var cancelled = false

    init(
        _ arguments: [String], event: @escaping (EngineEvent) -> Void,
        finish: @escaping (Bool) -> Void
    ) {
        let pipe = Pipe()
        process.executableURL = Bundle.main.resourceURL?.appendingPathComponent(
            "FontEngine/FontEngine")
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(
            ["CONVERTER_EVENTS": "1"]) { $1 }
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            DispatchQueue.main.async {
                event(EngineEvent(log: error.localizedDescription))
                finish(false)
            }
            return
        }
        // 后台持续排空管道，按换行分割，避免中文 UTF-8 在两个数据块之间被截断。
        DispatchQueue.global(qos: .userInitiated).async { [process] in
            var pending = Data()
            let decoder = JSONDecoder()
            while true {
                let chunk = pipe.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                pending.append(chunk)
                while let end = pending.firstIndex(of: 10) {
                    let line = Data(pending[..<end])
                    pending.removeSubrange(...end)
                    let parsed =
                        (try? decoder.decode(EngineEvent.self, from: line))
                        ?? EngineEvent(log: String(decoding: line, as: UTF8.self))
                    DispatchQueue.main.async { event(parsed) }
                }
            }
            process.waitUntilExit()
            let succeeded = process.terminationStatus == 0
            DispatchQueue.main.async { finish(succeeded) }
        }
    }

    /// 引擎收到终止信号后会结束子进程并删除未完成的文件。
    func cancel() {
        cancelled = true
        if process.isRunning {
            process.terminate()
        }
    }
}
