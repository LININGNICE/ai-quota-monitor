import Contracts
import Fixtures
import Foundation
import Testing

@testable import ClaudeUsageMonitor

/// 固定返回示例数据的用量仓库。
actor FakeUsage: UsageRepository {
    private(set) var requestedModels: Set<String>?
    private let samplePoints: [UsagePoint]
    private let readings: [QuotaSample]

    init(points: [UsagePoint] = [], readings: [QuotaSample] = []) {
        samplePoints = points
        self.readings = readings
    }

    func refresh(onProgress: @escaping @Sendable (IngestProgress) -> Void) async throws -> IngestSummary {
        IngestSummary(filesRead: 1, eventsWritten: 1, duration: 0, vendors: [.claude])
    }
    func quotaReadings(windowID: String, in interval: DateInterval) async throws -> [QuotaSample] {
        readings.filter { $0.windowID == windowID && interval.contains($0.at) }
    }
    func earliestEvent() async throws -> Date? { Date(timeIntervalSince1970: 0) }
    func points(in interval: DateInterval, bucket: TimeBucket, models: Set<String>?) async throws -> [UsagePoint] {
        requestedModels = models
        return samplePoints.filter { interval.contains($0.start) }
    }
    func totals(in interval: DateInterval, models: Set<String>?) async throws -> UsageTotals {
        var totals = UsageTotals()
        totals.requests = 7
        return totals
    }
    func modelUsage(in interval: DateInterval) async throws -> [ModelUsage] {
        guard !samplePoints.isEmpty else { return Fixtures.models.usage }
        return Fixtures.modelUsage(samplePoints.filter { $0.start >= interval.start && $0.start < interval.end })
    }
    func breakdown(
        _ dimension: BreakdownDimension, in interval: DateInterval, models: Set<String>?, limit: Int
    ) async throws -> [BreakdownRow] { [] }
    func heat(in interval: DateInterval, models: Set<String>?) async throws -> [HeatCell] { [] }
    func concurrency(in interval: DateInterval, bucket: TimeBucket) async throws -> [ConcurrencyPoint] {
        ["claude-opus-5-6", "gpt-6.3-astra", "antigravity:claude-opus-5-6"].map {
            ConcurrencyPoint(start: interval.start, model: $0, agents: 1)
        }
    }
    func exportCSV(in interval: DateInterval, models: Set<String>?, to url: URL) async throws -> Int { 0 }
}

/// 存在内存里的额度历史。
actor FakeHistory: QuotaHistoryStore {
    private var byVendor: [AIVendor: [QuotaSnapshot]] = [:]
    var snapshots: [QuotaSnapshot] { AIVendor.withQuota.flatMap { byVendor[$0] ?? [] } }

    func append(_ snapshot: QuotaSnapshot, for vendor: AIVendor) async throws {
        byVendor[vendor, default: []].append(snapshot)
    }
    func latest(for vendor: AIVendor) async throws -> QuotaSnapshot? { byVendor[vendor]?.last }
    func samples(windowID: String, in interval: DateInterval) async throws -> [QuotaSample] {
        snapshots.flatMap { snapshot in
            snapshot.windows.filter { $0.id == windowID }.map {
                QuotaSample(
                    windowID: windowID, at: snapshot.takenAt, usedPercent: $0.usedPercent, resetsAt: $0.resetsAt,
                    source: .official)
            }
        }
    }
}

/// 返回预设结果的额度读取。
struct FakeProvider: QuotaProvider {
    let result: Result<QuotaSnapshot, UserFacingError>

    func fetch() async throws -> QuotaSnapshot { try result.get() }
}

/// 固定的运行情况。
struct FakeMonitor: RunningMonitor {
    func snapshot() async -> RunningSnapshot { Fixtures.running }
}

/// 存在内存里的默认模型设置。
final class FakeDefaultModel: DefaultModelStore, @unchecked Sendable {
    let options = Fixtures.models.options
    var value: String? = "sonnet"
    var failure: UserFacingError?

    func current() throws -> DefaultModelState { DefaultModelState(value: value, resolvedModelID: nil) }
    func setDefault(_ value: String?) throws {
        if let failure { throw failure }
        self.value = value
    }
}

/// 记录发出的提醒。
@MainActor
final class SpyNotifier: AlertSending {
    private(set) var alerts: [QuotaAlert] = []

    func send(_ alerts: [QuotaAlert]) { self.alerts += alerts }
}

/// 测试用的模型及其全部假服务。
@MainActor
final class Harness {
    let usage: FakeUsage
    let history = FakeHistory()
    let defaultModel = FakeDefaultModel()
    let notifier = SpyNotifier()
    static let missing = UserFacingError(title: "没有数据", suggestion: "重试")
    /// 各家下一次读取的结果；没有设定的读取失败。
    var quotas: [AIVendor: Result<QuotaSnapshot, UserFacingError>] = [:]
    private(set) var model: AppModel!
    private let suite = "AppTests-\(UUID().uuidString)"

    init(points: [UsagePoint] = [], readings: [QuotaSample] = []) throws {
        usage = FakeUsage(points: points, readings: readings)
        let defaults = try #require(UserDefaults(suiteName: suite))
        let services = Services(
            usage: usage, quotaHistory: history,
            makeQuotaProvider: { [unowned self] in FakeProvider(result: quotas[$0] ?? .failure(Self.missing)) },
            monitor: FakeMonitor(),
            defaultModel: defaultModel, catalog: Fixtures.catalog, notifier: notifier)
        model = AppModel(services: services, settings: AppSettings(), defaults: defaults)
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    /// 预设下一次读到的本周额度；`lapsed` 表示付费套餐已经没了。
    func setWeek(
        _ percent: Double, of vendor: AIVendor = .claude,
        resetAt: Date = Date(timeIntervalSinceReferenceDate: 900_000_000 + 48 * 3_600), lapsed: Bool? = nil
    ) {
        let window = QuotaWindow(
            id: vendor.primaryWindowID ?? "", title: "本周 · 全部模型", usedPercent: percent, resetsAt: resetAt,
            duration: QuotaWindow.weekDuration)
        quotas[vendor] = .success(QuotaSnapshot(takenAt: Date(), windows: [window], lacksPaidPlan: lapsed))
    }
}
