import Foundation

/// 后台任务的阶段。
public enum LoadPhase: Hashable, Sendable {
    case idle
    case loading
    case failed(UserFacingError)
}

/// 本机记录索引的阶段。
public enum IngestPhase: Hashable, Sendable {
    /// 还没开始。
    case idle
    /// 正在建立索引。
    case indexing(IngestProgress)
    /// 已就绪，附最近更新时间。
    case ready(Date)
    /// 失败。
    case failed(UserFacingError)
}

/// 「总览」页的数据。
public struct OverviewState: Sendable {
    /// 当前时间，界面上的倒计时都以它为准。
    public var now = Date()
    /// 各家的额度读数和读取情况。
    public var quotas: [AIVendor: VendorQuota] = [:]
    /// 各窗口的预测，键是窗口标识。
    public var forecasts: [String: QuotaForecast] = [:]
    /// 各窗口「重置前能不能用完」的测算，键是窗口标识；数据不足的窗口没有。
    public var paces: [String: QuotaPace] = [:]
    /// 各窗口最近 30 天的采样，键是窗口标识，按时间升序；含当前窗口的估算点。
    public var history: [String: [QuotaSample]] = [:]
    /// 索引阶段。
    public var ingest: IngestPhase = .idle
    /// 运行情况。
    public var running: RunningSnapshot?
    /// 今天的合计。
    public var today: UsageTotals?
    /// 昨天同一时刻为止的合计。
    public var yesterdaySameTime: UsageTotals?
    /// 今天各模型用量。
    public var todayByModel: [ModelUsage] = []

    /// 空状态。
    public init() {}

    /// 某一家的额度读数和读取情况；还没开始读时是空的。
    public func quota(_ vendor: AIVendor) -> VendorQuota { quotas[vendor] ?? VendorQuota() }
    /// 某一家的全部窗口。
    public func windows(_ vendor: AIVendor) -> [QuotaWindow] { quota(vendor).snapshot?.windows ?? [] }
    /// 某一家的付费套餐是否已经没了。没了以后只剩免费档，不测算、不提醒，也不参与菜单栏的比较。
    public func hasLapsedPlan(_ vendor: AIVendor) -> Bool { quota(vendor).snapshot?.lacksPaidPlan ?? false }
    /// 各家的全部窗口，按固定顺序。
    public var windows: [QuotaWindow] { AIVendor.withQuota.flatMap(windows) }
    /// 是否有任何一家正在读取。
    public var isLoadingQuota: Bool { quotas.values.contains { $0.phase == .loading } }
    /// 最近一次读到额度的时间。
    public var quotaTakenAt: Date? { quotas.values.compactMap { $0.snapshot?.takenAt }.max() }
}

/// 「总览」页的操作。
public struct OverviewActions {
    /// 立即刷新额度。
    public var refreshQuota: () -> Void
    /// 打开「运行中」页。
    public var openRunning: () -> Void
    /// 打开「用量走势」页。
    public var openTrends: () -> Void

    /// 逐项创建。
    public init(
        refreshQuota: @escaping () -> Void = {}, openRunning: @escaping () -> Void = {},
        openTrends: @escaping () -> Void = {}
    ) {
        self.refreshQuota = refreshQuota
        self.openRunning = openRunning
        self.openTrends = openTrends
    }
}

/// 「用量走势」页的筛选条件。
public struct TrendsQuery: Hashable, Sendable {
    /// 时间范围。
    public var range: UsageRange
    /// 只看某一家；nil 表示全部，图表按家汇总。
    public var vendor: AIVendor?
    /// 选中的模型；nil 表示全部。
    public var models: Set<String>?

    /// 逐项创建。
    public init(range: UsageRange = .last7Days, vendor: AIVendor? = nil, models: Set<String>? = nil) {
        self.range = range
        self.vendor = vendor
        self.models = models
    }
}

/// 「用量走势」页的数据。
public struct TrendsState: Sendable {
    /// 当前时间。
    public var now = Date()
    /// 当前筛选条件。
    public var query = TrendsQuery()
    /// 图表和排行按哪种度量显示。
    public var metric: UsageMetric = .cost
    /// 该范围内出现过的模型，已按固定顺序排列，供筛选。
    public var availableModels: [ModelInfo] = []
    /// 实际时间段。
    public var interval = DateInterval(start: Date(), duration: 0)
    /// 图表粒度。
    public var bucket: TimeBucket = .hour
    /// 图表数据。
    public var points: [UsagePoint] = []
    /// 合计。
    public var totals = UsageTotals()
    /// 上一个同长时间段的合计；没有则为 nil。
    public var previousTotals: UsageTotals?
    /// 各维度排行。
    public var breakdowns: [BreakdownDimension: [BreakdownRow]] = [:]
    /// 热力图。
    public var heat: [HeatCell] = []
    /// 是否正在加载；加载时保留旧数据。
    public var isLoading = false
    /// 索引阶段。
    public var ingest: IngestPhase = .idle

    /// 空状态。
    public init() {}
}

/// 「用量走势」页的操作。
public struct TrendsActions {
    /// 修改筛选条件。
    public var setQuery: (TrendsQuery) -> Void
    /// 切换度量。
    public var setMetric: (UsageMetric) -> Void
    /// 导出当前筛选范围的明细。
    public var exportCSV: () -> Void
    /// 在访达中显示项目目录。
    public var revealProject: (String) -> Void

    /// 逐项创建。
    public init(
        setQuery: @escaping (TrendsQuery) -> Void = { _ in },
        setMetric: @escaping (UsageMetric) -> Void = { _ in }, exportCSV: @escaping () -> Void = {},
        revealProject: @escaping (String) -> Void = { _ in }
    ) {
        self.setQuery = setQuery
        self.setMetric = setMetric
        self.exportCSV = exportCSV
        self.revealProject = revealProject
    }
}

/// 「模型」页的数据。
public struct ModelsState: Sendable {
    /// 当前时间。
    public var now = Date()
    /// 时间范围。
    public var range: UsageRange = .last7Days
    /// 该范围内各模型用量，按费用从高到低。
    public var usage: [ModelUsage] = []
    /// 全部已知模型。
    public var catalog: [ModelInfo] = []
    /// 各模型正在工作的数量。
    public var busyByModel: [String: Int] = [:]
    /// 正在工作、但还不知道用哪个模型的数量。
    public var unidentifiedBusy = 0
    /// 当前默认模型；读取失败为 nil。
    public var defaultModel: DefaultModelState?
    /// 可选的默认模型。
    public var options: [DefaultModelOption] = []
    /// 切换默认模型的阶段。
    public var switchPhase: LoadPhase = .idle
    /// 是否正在加载。
    public var isLoading = false

    /// 空状态。
    public init() {}
}

/// 「模型」页的操作。
public struct ModelsActions {
    /// 修改时间范围。
    public var setRange: (UsageRange) -> Void
    /// 修改 Claude Code 默认模型；nil 表示跟随官方默认。
    public var setDefaultModel: (String?) -> Void

    /// 逐项创建。
    public init(
        setRange: @escaping (UsageRange) -> Void = { _ in }, setDefaultModel: @escaping (String?) -> Void = { _ in }
    ) {
        self.setRange = setRange
        self.setDefaultModel = setDefaultModel
    }
}

/// 「运行中」页的数据。
public struct RunningState: Sendable {
    /// 当前时间。
    public var now = Date()
    /// 当前运行情况。
    public var snapshot: RunningSnapshot?
    /// 最近 24 小时的并行走势。
    public var concurrency: [ConcurrencyPoint] = []
    /// 并行走势的时间段。
    public var interval = DateInterval(start: Date(), duration: 0)
    /// 并行走势的粒度。
    public var bucket: TimeBucket = .tenMinutes

    /// 空状态。
    public init() {}
}

/// 「运行中」页的操作。
public struct RunningActions {
    /// 在访达中显示项目目录。
    public var revealProject: (String) -> Void
    /// 立即刷新。
    public var refresh: () -> Void

    /// 逐项创建。
    public init(revealProject: @escaping (String) -> Void = { _ in }, refresh: @escaping () -> Void = {}) {
        self.revealProject = revealProject
        self.refresh = refresh
    }
}
