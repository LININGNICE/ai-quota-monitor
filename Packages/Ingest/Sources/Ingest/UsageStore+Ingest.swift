import Contracts
import Foundation

extension UsageStore {
    /// 同时解析的最大文件数。
    private static let maxParallelFiles = 6
    /// 留给界面与写入的核心数。
    private static let reservedCores = 2

    /// 找出有变化的文件，并行解析后逐个提交。
    func ingest(onProgress: @escaping @Sendable (IngestProgress) -> Void) async throws -> IngestSummary {
        let started = Date()
        let writer = UsageWriter(database: database, prices: prices)
        let jobs = FileJob.plan(
            files: sources.files(), known: try writer.fileStates())
        let progress = ProgressReporter(
            filesTotal: jobs.count, bytesTotal: jobs.reduce(0) { $0 + $1.pendingBytes }, handler: onProgress)
        let spareCores = ProcessInfo.processInfo.activeProcessorCount - Self.reservedCores
        let width = max(1, min(Self.maxParallelFiles, spareCores))
        var filesRead = 0
        var written: [AIVendor: Int] = [:]

        try await withThrowingTaskGroup(of: FileResult?.self) { group in
            var remaining = jobs.makeIterator()
            func startNext() {
                guard let job = remaining.next() else { return }
                group.addTask { try LogReader.read(job, progress: progress) }
            }
            for _ in 0..<width { startNext() }
            while let result = try await group.next() {
                if let result {
                    written.merge(try writer.commit(result), uniquingKeysWith: +)
                    queries.cache.clear()
                    filesRead += 1
                }
                progress.finishFile()
                startNext()
            }
        }
        let eventsWritten = written.values.reduce(0, +)
        if eventsWritten > 0 {
            try CostBook.saveSignature(database, prices: prices)
        }
        progress.finish()
        return IngestSummary(
            filesRead: filesRead, eventsWritten: eventsWritten, duration: Date().timeIntervalSince(started),
            vendors: Set(written.keys))
    }
}
