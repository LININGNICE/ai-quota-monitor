import Contracts
import Foundation
import SQLiteKit

/// 本机用量库：增量读取各家的本机记录，写入 SQLite 并提供查询。
public actor UsageStore: UsageRepository {
    let database: Database
    let sources: UsageSources
    let prices: any PriceBook
    let queries: UsageQueries
    /// 正在进行的增量读取；同一时间只允许一个。
    private var activeRefresh: Task<IngestSummary, Error>?

    /// 打开用量库。
    /// - Parameters:
    ///   - databaseURL: 数据库文件位置，父目录不存在时自动创建。
    ///   - sources: 各家记录的位置。
    ///   - prices: 价格来源，用于折算费用。
    public init(databaseURL: URL, sources: UsageSources, prices: any PriceBook) throws {
        let database = try UsageSchema.open(at: databaseURL)
        try CostBook.repriceIfNeeded(database, prices: prices)
        self.database = database
        queries = UsageQueries(database: database)
        self.sources = sources
        self.prices = prices
    }

    /// 增量读取各家的记录；首次调用会建立完整索引。
    /// - Parameter onProgress: 按字节汇报的进度回调。
    /// - Returns: 本次读取结果。
    public func refresh(onProgress: @escaping @Sendable (IngestProgress) -> Void) async throws -> IngestSummary {
        while let running = activeRefresh {
            _ = try? await running.value
        }
        let task = Task {
            defer { activeRefresh = nil }
            return try await ingest(onProgress: onProgress)
        }
        activeRefresh = task
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 最早一条记录的时间。
    /// - Returns: 没有记录时为 nil。
    public func earliestEvent() async throws -> Date? {
        try queries.earliest()
    }

    /// 按时间段和模型汇总。
    /// - Parameters:
    ///   - interval: 左闭右开的时间段。
    ///   - bucket: 统计粒度。
    ///   - models: 模型过滤，nil 表示全部。
    /// - Returns: 有用量的时间段。
    public func points(in interval: DateInterval, bucket: TimeBucket, models: Set<String>?) async throws -> [UsagePoint]
    {
        try queries.points(in: interval, bucket: bucket, models: models)
    }

    /// 合计。
    /// - Parameters:
    ///   - interval: 左闭右开的时间段。
    ///   - models: 模型过滤，nil 表示全部。
    /// - Returns: 合计值。
    public func totals(in interval: DateInterval, models: Set<String>?) async throws -> UsageTotals {
        try queries.totals(in: interval, models: models)
    }

    /// 各模型用量。
    /// - Parameter interval: 左闭右开的时间段。
    /// - Returns: 按费用从高到低。
    public func modelUsage(in interval: DateInterval) async throws -> [ModelUsage] {
        try queries.modelUsage(in: interval)
    }

    /// 排行。
    /// - Parameters:
    ///   - dimension: 维度。
    ///   - interval: 左闭右开的时间段。
    ///   - models: 模型过滤，nil 表示全部。
    ///   - limit: 最多行数。
    /// - Returns: 按费用从高到低。
    public func breakdown(
        _ dimension: BreakdownDimension, in interval: DateInterval, models: Set<String>?, limit: Int
    ) async throws -> [BreakdownRow] {
        try queries.breakdown(dimension, in: interval, models: models, limit: limit)
    }

    /// 一周内各小时的用量。
    /// - Parameters:
    ///   - interval: 左闭右开的时间段。
    ///   - models: 模型过滤，nil 表示全部。
    /// - Returns: 有用量的格子。
    public func heat(in interval: DateInterval, models: Set<String>?) async throws -> [HeatCell] {
        try queries.heat(in: interval, models: models)
    }

    /// 各时间段、各模型的并行数量。
    /// - Parameters:
    ///   - interval: 左闭右开的时间段。
    ///   - bucket: 统计粒度。
    /// - Returns: 有请求的时间段。
    public func concurrency(in interval: DateInterval, bucket: TimeBucket) async throws -> [ConcurrencyPoint] {
        try queries.concurrency(in: interval, bucket: bucket)
    }

    /// Codex 记录里保存过的官方额度读数。
    /// - Parameters:
    ///   - windowID: 额度窗口标识。
    ///   - interval: 左闭右开的时间段。
    /// - Returns: 按时间升序。
    public func quotaReadings(windowID: String, in interval: DateInterval) async throws -> [QuotaSample] {
        try queries.readings(windowID: windowID, in: interval)
    }

    /// 把明细导出为 CSV。
    /// - Parameters:
    ///   - interval: 左闭右开的时间段。
    ///   - models: 模型过滤，nil 表示全部。
    ///   - url: 目标文件。
    /// - Returns: 数据行数（不含表头）。
    public func exportCSV(in interval: DateInterval, models: Set<String>?, to url: URL) async throws -> Int {
        try CSVExporter(database: database).export(in: interval, models: models, to: url)
    }
}
