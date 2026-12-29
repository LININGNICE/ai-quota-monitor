import Contracts
import Foundation
import Testing

@testable import Runtime

/// 对本机真实目录只读运行；只打印数量、模型、状态、类型和耗时。
@Test(.enabled(if: ProcessInfo.processInfo.environment["CUM_REAL_DATA"] == "1"))
func realDataSnapshot() async {
    let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
    let monitor = ClaudeRunningMonitor(claudeDirectory: directory)
    let clock = ContinuousClock()
    var snapshot = RunningSnapshot(takenAt: Date(), agents: [])
    for round in 1...4 {
        let elapsed = await clock.measure { snapshot = await monitor.snapshot() }
        print("real round \(round): \(elapsed)")
    }
    print("main=\(snapshot.agents.filter(\.isMain).count) sub=\(snapshot.agents.filter { !$0.isMain }.count)")
    let groups = Dictionary(grouping: snapshot.agents) {
        "\($0.agentType ?? "main") \($0.status.rawValue) \($0.model ?? "nil")"
    }
    for (key, value) in groups.sorted(by: { $0.key < $1.key }) {
        print("\(value.count) x \(key)")
    }
}
