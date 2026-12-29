import AppKit
import Contracts
import Foundation
import Quota

/// 侧边栏页面。
enum Page: String, CaseIterable, Identifiable, Sendable {
    case overview, trends, models, running

    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: "总览"
        case .trends: "用量走势"
        case .models: "模型"
        case .running: "运行中"
        }
    }
    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.50percent"
        case .trends: "chart.bar.xaxis"
        case .models: "square.stack.3d.up"
        case .running: "bolt.horizontal.circle"
        }
    }
}

/// 一家额度的读取进度。
private struct QuotaFeed {
    var isFetching = false
    var failures = 0
    /// 上次读取之后有没有新的用量；没有就放慢读取。
    var hasNewUsage = true
    var fetchedAt: Date?
    var next = Date.distantPast
}

/// 应用的全部状态与数据调度。
@MainActor
final class AppModel: ObservableObject {
    private enum Interval {
        static let day: TimeInterval = 86_400
        static let historyDays = 30.0
        static let usageVisible = 20.0
        static let usageHidden = 120.0
        static let runningVisible = 4.0
        static let runningHidden = 20.0
        static let clockVisible = 10.0
        static let clockHidden = 60.0
        static let quotaPoll = 5.0
    }

    private static let breakdownLimit = 10

    @Published var overview = OverviewState()
    @Published var trends = TrendsState()
    @Published var models = ModelsState()
    @Published var running = RunningState()
    @Published var page: Page = .overview { didSet { if page != oldValue { reloadPage(quietly: true) } } }

    let settings: AppSettings
    let services: Services
    private let sentAlerts: SentAlerts
    private let paceTracker: PaceTracker
    private var loops: [Task<Void, Never>] = []
    private var pageTask: Task<Void, Never>?
    private var feeds: [AIVendor: QuotaFeed] = [:]
    private var isIndexing = false
    private var earliestEvent: Date?

    /// `defaults` 用来记住发过的提醒；nil 表示不记录，供命令行检查使用。
    init(services: Services, settings: AppSettings, defaults: UserDefaults? = .standard) {
        self.services = services
        self.settings = settings
        paceTracker = PaceTracker(usage: services.usage, catalog: services.catalog)
        sentAlerts = SentAlerts(defaults: defaults)
        models.catalog = services.catalog.models
        models.options = services.defaultModel.options
        models.defaultModel = try? services.defaultModel.current()
    }

    /// 是否有窗口正在显示；不显示时降低刷新频率。菜单栏图标自身的窗口不能成为焦点，不算在内。
    var isVisible: Bool {
        NSApp?.windows.contains { $0.isVisible && $0.canBecomeKey && $0.occlusionState.contains(.visible) } ?? false
    }

    /// 启动后台刷新。
    func start() {
        guard loops.isEmpty else { return }
        loops = [
            Task { await runQuotaLoop() },
            Task {
                await repeatForever(visible: Interval.usageVisible, hidden: Interval.usageHidden) {
                    await $0.refreshUsage()
                }
            },
            Task {
                await repeatForever(visible: Interval.runningVisible, hidden: Interval.runningHidden) {
                    await $0.refreshRunning()
                }
            },
            Task { await repeatForever(visible: Interval.clockVisible, hidden: Interval.clockHidden) { $0.tick() } },
        ]
    }

    private func repeatForever(visible: Double, hidden: Double, _ body: @MainActor (AppModel) async -> Void) async {
        while !Task.isCancelled {
            await body(self)
            try? await Task.sleep(for: .seconds(isVisible ? visible : hidden))
        }
    }

    private func tick() {
        let now = Date()
        overview.now = now
        trends.now = now
        models.now = now
        running.now = now
    }

    // MARK: - 额度

    private func runQuotaLoop() async {
        for vendor in AIVendor.withQuota {
            overview.quotas[vendor] = VendorQuota(snapshot: try? await services.quotaHistory.latest(for: vendor))
        }
        await rebuildHistory()
        while !Task.isCancelled {
            // 各家互不等待：一家读得慢或读不到，不影响其他家。
            for vendor in AIVendor.withQuota where Date() >= feed(vendor).next {
                Task { await refreshQuota(vendor) }
            }
            try? await Task.sleep(for: .seconds(Interval.quotaPoll))
        }
    }

    private func feed(_ vendor: AIVendor) -> QuotaFeed { feeds[vendor] ?? QuotaFeed() }

    /// 同时读取各家的额度。
    func refreshQuota() async {
        await withTaskGroup(of: Void.self) { group in
            for vendor in AIVendor.withQuota {
                group.addTask { await self.refreshQuota(vendor) }
            }
        }
    }

    /// 读取一家的额度；正在读取时忽略。失败时保留上一次的读数。
    func refreshQuota(_ vendor: AIVendor) async {
        guard !feed(vendor).isFetching else { return }
        feeds[vendor, default: QuotaFeed()].isFetching = true
        overview.quotas[vendor, default: VendorQuota()].phase = .loading
        defer { feeds[vendor]?.isFetching = false }
        do {
            let snapshot = try await services.makeQuotaProvider(vendor).fetch()
            let previous = overview.quota(vendor).snapshot
            try await services.quotaHistory.append(snapshot, for: vendor)
            overview.quotas[vendor] = VendorQuota(snapshot: snapshot)
            feeds[vendor]?.failures = 0
            await rebuildHistory(vendor)
            sendAlerts(previous: previous, current: snapshot)
        } catch {
            feeds[vendor]?.failures += 1
            let failure = Self.describe(error, title: "没能读取 \(vendor.title) 额度")
            overview.quotas[vendor, default: VendorQuota()].phase = .failed(failure)
        }
        feeds[vendor]?.fetchedAt = Date()
        feeds[vendor]?.hasNewUsage = false
        scheduleNextQuota(vendor)
    }

    /// 重新计算各家下次读取的时间，设置里的间隔改变后也会调用。
    func scheduleNextQuota() { AIVendor.withQuota.forEach(scheduleNextQuota) }

    private func scheduleNextQuota(_ vendor: AIVendor) {
        let feed = feed(vendor)
        let isWorking = vendor == .claude && !(overview.running?.busy.isEmpty ?? true)
        feeds[vendor, default: QuotaFeed()].next = RefreshSchedule.next(
            after: feed.fetchedAt ?? Date(), interval: Double(settings.quotaIntervalMinutes) * 60,
            failures: feed.failures, isIdle: !feed.hasNewUsage && !isWorking, windows: overview.windows(vendor))
    }

    private func rebuildHistory() async {
        for vendor in AIVendor.withQuota { await rebuildHistory(vendor) }
    }

    private func rebuildHistory(_ vendor: AIVendor) async {
        guard let quota = overview.quota(vendor).snapshot else { return }
        let composer = HistoryComposer(usage: services.usage)
        let now = Date()
        let interval = DateInterval(start: now.addingTimeInterval(-Interval.historyDays * Interval.day), end: now)
        var official: [String: [QuotaSample]] = [:]
        for window in quota.windows {
            let own = (try? await services.quotaHistory.samples(windowID: window.id, in: interval)) ?? []
            let logged = (try? await services.usage.quotaReadings(windowID: window.id, in: interval)) ?? []
            official[window.id] = HistoryComposer.merge(own, logged)
        }
        if earliestEvent != nil { await paceTracker.calibrate(quota, history: official) }
        var history: [String: [QuotaSample]] = [:]
        for window in quota.windows {
            let readings = official[window.id] ?? []
            let current = await composer.compose(window: window, official: readings, takenAt: quota.takenAt)
            let past = earliestEvent == nil ? [] : await paceTracker.pastCycles(window, readings: readings, now: now)
            history[window.id] = past.isEmpty ? current : (past + current).sorted { $0.at < $1.at }
        }
        // 等待期间可能又读到了新的额度，那一次会自己更新。
        guard overview.quota(vendor).snapshot == quota else { return }
        overview.history.merge(history) { _, new in new }
        await updatePaces(vendor)
    }

    private func updatePaces() async {
        for vendor in AIVendor.withQuota { await updatePaces(vendor) }
    }

    /// 按最近的用量重新测算速度，并更新预测。本机记录还没读完时，只能按官方读数粗略预测。
    private func updatePaces(_ vendor: AIVendor) async {
        guard let quota = overview.quota(vendor).snapshot else { return }
        guard !overview.hasLapsedPlan(vendor) else { return clearPaces(quota) }
        let now = Date()
        let paces = earliestEvent == nil ? [:] : await paceTracker.paces(quota, now: now)
        guard overview.quota(vendor).snapshot == quota else { return }
        var state = overview
        for window in quota.windows {
            state.paces[window.id] = paces[window.id]
            state.forecasts[window.id] = QuotaForecaster.forecast(
                window: window, samples: state.history[window.id] ?? [], now: now,
                currentPerHour: paces[window.id]?.expectedPerHour)
        }
        overview = state
    }

    /// 付费套餐没了的一家不测算：免费档能不能用完没有意义，套餐还在时的结果也不能留着。
    private func clearPaces(_ quota: QuotaSnapshot) {
        var state = overview
        for window in quota.windows {
            state.paces[window.id] = nil
            state.forecasts[window.id] = nil
        }
        overview = state
    }

    private func sendAlerts(previous: QuotaSnapshot?, current: QuotaSnapshot) {
        guard settings.alertsEnabled, current.lacksPaidPlan != true else { return }
        let engine = QuotaAlertEngine(
            thresholds: Array(settings.thresholds), notifiesForecast: settings.alertsForecast,
            notifiesReset: settings.alertsReset, notifiesLeftover: settings.alertsLeftover)
        // 本机记录还没读完时预测不准，先不据此提醒，下次读取时再判断。
        let forecasts = earliestEvent == nil ? [:] : overview.forecasts
        let alerts = engine.alerts(
            previous: previous, current: current, forecasts: forecasts, paces: overview.paces, sent: sentAlerts.ids)
        sentAlerts.add(alerts.map(\.id))
        // 第一次读取时用户正看着窗口，已经超过的阈值只记下，不再打扰。
        if previous != nil { services.notifier.send(alerts) }
    }

    // MARK: - 用量

    /// 读取新增的对话记录；首次会建立完整索引。
    func refreshUsage() async {
        guard !isIndexing else { return }
        isIndexing = true
        defer { isIndexing = false }
        let isFirst = earliestEvent == nil
        do {
            let summary = try await services.usage.refresh { [weak self] progress in
                guard isFirst else { return }
                Task { @MainActor in self?.report(progress) }
            }
            earliestEvent = try await services.usage.earliestEvent()
            setIngest(.ready(Date()))
            guard summary.eventsWritten > 0 || isFirst else { return await updatePaces() }
            summary.vendors.forEach(noteNewUsage)
            await loadToday()
            guard isFirst else {
                await updatePaces()
                return reloadPage(quietly: true)
            }
            await rebuildHistory()
            await preloadPages()
        } catch {
            setIngest(.failed(Self.describe(error, title: "没能读取本机记录")))
        }
    }

    /// 有了新用量，闲置时放慢的读取恢复正常间隔。
    private func noteNewUsage(_ vendor: AIVendor) {
        guard let feed = feeds[vendor], !feed.hasNewUsage else { return }
        feeds[vendor]?.hasNewUsage = true
        if feed.failures == 0, !feed.isFetching { scheduleNextQuota(vendor) }
    }

    private func report(_ progress: IngestProgress) {
        if isIndexing, earliestEvent == nil { setIngest(.indexing(progress)) }
    }

    private func setIngest(_ phase: IngestPhase) {
        overview.ingest = phase
        trends.ingest = phase
    }

    private func loadToday() async {
        let now = Date()
        let today = UsageRange.today.interval(now: now, earliest: nil)
        let yesterday = Self.shifted(today, days: 1)
        overview.today = try? await services.usage.totals(in: today, models: nil)
        overview.todayByModel = (try? await services.usage.modelUsage(in: today)) ?? []
        overview.yesterdaySameTime =
            hasData(before: yesterday)
            ? try? await services.usage.totals(in: yesterday, models: nil) : nil
    }

    private func hasData(before interval: DateInterval) -> Bool { earliestEvent.map { $0 < interval.end } ?? false }

    /// 把时间段整体前移若干天，按日历计算，夏令时切换也正确。
    static func shifted(_ interval: DateInterval, days: Int, calendar: Calendar = .current) -> DateInterval {
        let start = calendar.date(byAdding: .day, value: -days, to: interval.start) ?? interval.start
        let end = calendar.date(byAdding: .day, value: -days, to: interval.end) ?? interval.end
        return DateInterval(start: start, end: max(start, end))
    }

    // MARK: - 页面数据

    /// 重新加载当前页面；旧的加载会被取消。`quietly` 用于后台刷新，不显示加载状态。
    func reloadPage(quietly: Bool = false) {
        pageTask?.cancel()
        pageTask = Task {
            switch page {
            case .overview: break
            case .trends: await loadTrends(quietly: quietly)
            case .models: await loadModels(quietly: quietly)
            case .running: await loadConcurrency()
            }
        }
    }

    /// 首次读完记录后把各页都准备好，切过去时不用等。
    private func preloadPages() async {
        await loadTrends()
        await loadModels()
        await loadConcurrency()
    }

    /// 修改「用量走势」的筛选条件。
    func setTrendsQuery(_ query: TrendsQuery) {
        trends.query = query
        reloadPage()
    }

    /// 切换「用量走势」的度量；数据已经都有，不用重新加载。
    func setTrendsMetric(_ metric: UsageMetric) { trends.metric = metric }

    /// 修改「模型」页的时间范围。
    func setModelsRange(_ range: UsageRange) {
        models.range = range
        reloadPage()
    }

    func loadTrends(quietly: Bool = false) async {
        let (query, now) = (trends.query, Date())
        let interval = query.range.interval(now: now, earliest: earliestEvent)
        if !quietly { trends.isLoading = true }
        do {
            let usage = services.usage
            let models = try await selectedModels(query, in: interval)
            async let points = usage.points(in: interval, bucket: query.range.bucket, models: models)
            async let totals = usage.totals(in: interval, models: models)
            async let used = usage.modelUsage(in: interval)
            async let heat = usage.heat(in: interval, models: models)
            let previous = try await previousTotals(of: interval, query: query)
            let breakdowns = try await loadBreakdowns(in: interval, models: models)
            let loaded = (points: try await points, totals: try await totals, heat: try await heat)
            let available = sorted(try await used.map(\.model))
            guard !Task.isCancelled else { return }
            var state = trends
            (state.points, state.totals, state.heat) = loaded
            (state.availableModels, state.previousTotals, state.breakdowns) = (available, previous, breakdowns)
            (state.interval, state.bucket, state.now, state.isLoading) = (interval, query.range.bucket, now, false)
            trends = state
        } catch {
            guard !Task.isCancelled else { return }
            trends.isLoading = false
        }
    }

    /// 筛选条件对应的模型；只选了一家时，是这一家在这段时间用过的全部模型。nil 表示不筛选。
    private func selectedModels(_ query: TrendsQuery, in interval: DateInterval) async throws -> Set<String>? {
        guard query.models == nil, let vendor = query.vendor else { return query.models }
        let used = try await services.usage.modelUsage(in: interval).map(\.model)
        return Set(used.filter { ModelID.vendor($0) == vendor })
    }

    private func loadBreakdowns(
        in interval: DateInterval, models: Set<String>?
    ) async throws -> [BreakdownDimension: [BreakdownRow]] {
        var result: [BreakdownDimension: [BreakdownRow]] = [:]
        for dimension in BreakdownDimension.allCases {
            result[dimension] = try await services.usage.breakdown(
                dimension, in: interval, models: models, limit: Self.breakdownLimit)
        }
        return result
    }

    private func previousTotals(of interval: DateInterval, query: TrendsQuery) async throws -> UsageTotals? {
        guard let days = Self.length(of: query.range) else { return nil }
        let previous = Self.shifted(interval, days: days)
        guard let earliestEvent, earliestEvent <= previous.start else { return nil }
        let models = try await selectedModels(query, in: previous)
        return try await services.usage.totals(in: previous, models: models)
    }

    private static func length(of range: UsageRange) -> Int? {
        switch range {
        case .today, .last24Hours: 1
        case .last7Days: 7
        case .last30Days: 30
        case .all: nil
        }
    }

    private func sorted(_ ids: [String]) -> [ModelInfo] {
        ids.map(services.catalog.info).sorted {
            ($0.family.order, $0.generation, $0.id) < ($1.family.order, $1.generation, $1.id)
        }
    }

    func loadModels(quietly: Bool = false) async {
        let interval = models.range.interval(now: Date(), earliest: earliestEvent)
        if !quietly { models.isLoading = true }
        reloadDefaultModel()
        let usage = try? await services.usage.modelUsage(in: interval)
        guard !Task.isCancelled else { return }
        models.usage = usage ?? models.usage
        models.isLoading = false
    }

    func loadConcurrency() async {
        let interval = UsageRange.last24Hours.interval(now: Date(), earliest: nil)
        let points = try? await services.usage.concurrency(in: interval, bucket: .tenMinutes)
        guard !Task.isCancelled, let points else { return }
        // 这一页只看 Claude Code，其他几家的用量不算在内。
        let own = points.filter { ModelID.vendor($0.model) == .claude }
        (running.interval, running.bucket, running.concurrency) = (interval, .tenMinutes, own)
    }

    // MARK: - 运行情况与操作

    /// 读取正在运行的会话；没有变化时不触发界面刷新。
    func refreshRunning() async {
        let snapshot = await services.monitor.snapshot()
        guard snapshot.agents != overview.running?.agents else { return }
        overview.running = snapshot
        running.snapshot = snapshot
        (models.busyByModel, models.unidentifiedBusy) = (snapshot.busyByModel, snapshot.unidentified)
    }

    /// 重新读取默认模型；用户可能在别处改过。
    func reloadDefaultModel() { models.defaultModel = try? services.defaultModel.current() }

    /// 修改 Claude Code 默认模型。
    func setDefaultModel(_ value: String?) {
        models.switchPhase = .loading
        do {
            try services.defaultModel.setDefault(value)
            models.defaultModel = try services.defaultModel.current()
            models.switchPhase = .idle
        } catch {
            models.switchPhase = .failed(Self.describe(error, title: "没能修改默认模型"))
        }
    }

    /// 在访达中显示项目目录；目录已不存在时打开最近的上级目录。
    func revealProject(_ path: String) {
        var url = URL(filePath: path)
        while !FileManager.default.fileExists(atPath: url.path), url.path != "/" { url.deleteLastPathComponent() }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// 选择位置并导出当前筛选范围的明细。
    func exportCSV() {
        let panel = NSSavePanel()
        let query = trends.query
        panel.nameFieldStringValue = "\(query.vendor?.title ?? "AI ")用量-\(query.range.title).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let interval = trends.interval
        Task {
            do {
                let models = try await selectedModels(query, in: interval)
                _ = try await services.usage.exportCSV(in: interval, models: models, to: url)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                NSAlert(error: Self.describe(error, title: "没能导出文件")).runModal()
            }
        }
    }

    static func describe(_ error: any Error, title: String) -> UserFacingError {
        error as? UserFacingError ?? UserFacingError(title: title, suggestion: error.localizedDescription)
    }
}
