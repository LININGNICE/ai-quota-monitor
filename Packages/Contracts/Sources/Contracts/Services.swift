import Foundation

/// 可以直接展示给用户的错误：发生了什么，以及怎么解决。
public struct UserFacingError: Error, Hashable, Sendable, LocalizedError {
    /// 发生了什么。
    public var title: String
    /// 怎么解决。
    public var suggestion: String

    /// 逐项创建。
    public init(title: String, suggestion: String) {
        self.title = title
        self.suggestion = suggestion
    }

    /// 连成一段的说明；标题带不带句号都只出现一个。
    public var message: String { title.hasSuffix("。") ? title + suggestion : "\(title)。\(suggestion)" }
    /// 系统错误描述。
    public var errorDescription: String? { message }
}

/// 本机用量数据的读取与查询。`models` 参数为 nil 时表示全部模型。
public protocol UsageRepository: Sendable {
    /// 增量读取对话记录；首次调用会建立完整索引。
    func refresh(onProgress: @escaping @Sendable (IngestProgress) -> Void) async throws -> IngestSummary
    /// 最早一条记录的时间。
    func earliestEvent() async throws -> Date?
    /// 按时间段和模型汇总；没有用量的时间段不返回。
    func points(in interval: DateInterval, bucket: TimeBucket, models: Set<String>?) async throws -> [UsagePoint]
    /// 合计。
    func totals(in interval: DateInterval, models: Set<String>?) async throws -> UsageTotals
    /// 各模型用量，按费用从高到低。
    func modelUsage(in interval: DateInterval) async throws -> [ModelUsage]
    /// 排行，按费用从高到低，最多 `limit` 行。
    func breakdown(
        _ dimension: BreakdownDimension, in interval: DateInterval, models: Set<String>?, limit: Int
    ) async throws -> [BreakdownRow]
    /// 一周内各小时的用量。
    func heat(in interval: DateInterval, models: Set<String>?) async throws -> [HeatCell]
    /// 各时间段、各模型的并行数量。
    func concurrency(in interval: DateInterval, bucket: TimeBucket) async throws -> [ConcurrencyPoint]
    /// 本机记录里保存过的官方额度读数，按时间升序；目前只有 Codex 的记录里有。
    func quotaReadings(windowID: String, in interval: DateInterval) async throws -> [QuotaSample]
    /// 把明细导出为 CSV，返回行数。
    func exportCSV(in interval: DateInterval, models: Set<String>?, to url: URL) async throws -> Int
}
