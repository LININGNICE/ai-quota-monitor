import Contracts
import Foundation

/// 汇总各解析任务的进度，限制回调频率。全部可变状态由锁保护。
final class ProgressReporter: @unchecked Sendable {
    private static let minimumInterval: TimeInterval = 0.1

    private let lock = NSLock()
    private let handler: @Sendable (IngestProgress) -> Void
    private var state: IngestProgress
    private var lastReport: TimeInterval = -.infinity

    init(filesTotal: Int, bytesTotal: Int64, handler: @escaping @Sendable (IngestProgress) -> Void) {
        state = IngestProgress(filesDone: 0, filesTotal: filesTotal, bytesDone: 0, bytesTotal: bytesTotal)
        self.handler = handler
    }

    func advance(bytes: Int64) {
        lock.withLock {
            state.bytesDone = min(state.bytesTotal, state.bytesDone + bytes)
            reportIfDue()
        }
    }

    func finishFile() {
        lock.withLock {
            state.filesDone += 1
            reportIfDue()
        }
    }

    /// 最后一次汇报，必定是 100%；与上一次间隔不足时先等待。
    func finish() {
        lock.withLock {
            let wait = lastReport + Self.minimumInterval - ProcessInfo.processInfo.systemUptime
            if wait > 0 { Thread.sleep(forTimeInterval: wait) }
            state.filesDone = state.filesTotal
            state.bytesDone = state.bytesTotal
            handler(state)
        }
    }

    private func reportIfDue() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastReport >= Self.minimumInterval, state.bytesDone < state.bytesTotal else { return }
        lastReport = now
        handler(state)
    }
}
