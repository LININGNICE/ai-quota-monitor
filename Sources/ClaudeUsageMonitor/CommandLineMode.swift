import AppKit
import Contracts
import DesignKit
import SwiftUI

/// 命令行检查模式，供验收使用。
enum CommandLineMode: Equatable {
    /// `--self-check [usage] [running] [quota] [pace]`：读取真实数据，把结果以 JSON 输出；不写明时检查全部。
    case selfCheck(Set<SelfCheck.Section>)
    /// `--render <目录>`：用真实数据把各页面渲染成图片。
    case render(String)

    init?(arguments: [String]) {
        if arguments.contains("--self-check") {
            let sections = Set(arguments.compactMap(SelfCheck.Section.init))
            self = .selfCheck(sections.isEmpty ? Set(SelfCheck.Section.allCases) : sections)
        } else if let index = arguments.firstIndex(of: "--render"), arguments.indices.contains(index + 1) {
            self = .render(arguments[index + 1])
        } else {
            return nil
        }
    }

    /// 执行后退出进程。
    @MainActor
    func run() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                let settings = AppSettings()
                var services = try Services.live(paths: .resolve(), settings: settings)
                services.notifier = SilentNotifier()
                switch self {
                case .selfCheck(let sections): try await SelfCheck(services: services).printReport(sections)
                case .render(let directory):
                    try await Self.render(services: services, settings: settings, to: directory)
                }
                exit(EXIT_SUCCESS)
            } catch {
                FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
                exit(EXIT_FAILURE)
            }
        }
        NSApplication.shared.run()
    }

    @MainActor
    private static func render(services: Services, settings: AppSettings, to directory: String) async throws {
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let model = AppModel(services: services, settings: settings, defaults: nil)
        await model.refreshRunning()
        await model.refreshUsage()
        await model.refreshQuota()
        await model.loadTrends()
        await model.loadModels()
        await model.loadConcurrency()
        for page in Page.allCases {
            for dark in [false, true] {
                try Snapshot.write(
                    PageContent(model: model, page: page).environment(\.money, settings.money),
                    size: CGSize(width: 980, height: 1_700), dark: dark,
                    to: "\(directory)/\(page.rawValue)-\(dark ? "dark" : "light").png")
            }
        }
        for dark in [false, true] {
            try Snapshot.write(
                MenuBarPanel(model: model, settings: settings).environment(\.money, settings.money)
                    .background(Palette.card),
                size: CGSize(width: 332, height: 760), dark: dark,
                to: "\(directory)/menubar-\(dark ? "dark" : "light").png")
        }
    }
}

/// 检查模式下不发通知。
@MainActor
struct SilentNotifier: AlertSending {
    func send(_ alerts: [QuotaAlert]) {}
}

/// 读取真实数据并输出 JSON 报告。
@MainActor
struct SelfCheck {
    private static let day: TimeInterval = 86_400

    /// 可以单独检查的部分。
    enum Section: String, CaseIterable {
        case usage, running, quota, pace
    }

    private struct Report: Encodable {
        var usage: UsageReport?
        var running: RunningReport?
        /// 键是哪一家。
        var quota: [String: QuotaReport]?
        var pace: PaceReport?
    }

    private struct UsageReport: Encodable {
        struct Period: Encodable {
            let start, end: Double
            let requests, sessions, unpricedRequests: Int
            let tokens: TokenCounts
            let costUSD, cacheSavingsUSD: Double

            init(_ interval: DateInterval, _ totals: UsageTotals) {
                (start, end) = (interval.start.timeIntervalSince1970, interval.end.timeIntervalSince1970)
                (requests, sessions) = (totals.requests, totals.sessions)
                unpricedRequests = totals.unpricedRequests
                (tokens, costUSD, cacheSavingsUSD) = (totals.tokens, totals.costUSD, totals.cacheSavingsUSD)
            }
        }

        let indexSeconds, refreshSeconds: Double
        var periods: [String: Period] = [:]
        /// 各家在各时间段的用量：时间段 → 家 → 用量。
        var vendors: [String: [String: Period]] = [:]
    }

    private struct RunningReport: Encodable {
        let sessions, subagents: Int
        let status: [String: Int]
        let busyByModel: [String: Int]
    }

    private struct QuotaReport: Encodable {
        var takenAt: Date?
        var windows: [QuotaWindow] = []
        var error: String?
    }

    private struct PaceReport: Encodable {
        struct Window: Encodable {
            let pace: QuotaPace
            let verdict: QuotaPace.Verdict
            let neededPerHour, projectedPercent: Double
            let bestPercent: Double?
            let exhaustsAt: Date?
            /// 额度卡片、走势图和提醒用的预测，应当与测算一致。
            let forecast: QuotaForecast?
            let pastCycles: [FinishedCycle]
        }

        /// 各家读到额度的时间。
        let readAt: [String: Date]
        let windows: [String: Window]
    }

    let services: Services

    func printReport(_ sections: Set<Section>) async throws {
        var report = Report()
        if sections.contains(.usage) { report.usage = try await usage() }
        if sections.contains(.running) { report.running = await running() }
        if sections.contains(.quota) { report.quota = await quota() }
        if sections.contains(.pace) { report.pace = await pace() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        print(String(decoding: try encoder.encode(report), as: UTF8.self))
    }

    private func usage() async throws -> UsageReport {
        let index = try await services.usage.refresh { _ in }
        let refresh = try await services.usage.refresh { _ in }
        var report = UsageReport(indexSeconds: index.duration, refreshSeconds: refresh.duration)
        let now = Date()
        for (name, days) in [("24h", 1.0), ("7d", 7.0)] {
            let interval = DateInterval(start: now.addingTimeInterval(-days * Self.day), end: now)
            report.periods[name] = .init(interval, try await services.usage.totals(in: interval, models: nil))
            let models = try await services.usage.modelUsage(in: interval).map(\.model)
            for (vendor, used) in Dictionary(grouping: models, by: ModelID.vendor) {
                let totals = try await services.usage.totals(in: interval, models: Set(used))
                report.vendors[name, default: [:]][vendor.rawValue] = .init(interval, totals)
            }
        }
        return report
    }

    private func running() async -> RunningReport {
        let snapshot = await services.monitor.snapshot()
        return RunningReport(
            sessions: snapshot.agents.filter(\.isMain).count, subagents: snapshot.agents.filter { !$0.isMain }.count,
            status: Dictionary(grouping: snapshot.agents, by: \.status.rawValue).mapValues(\.count),
            busyByModel: snapshot.busyByModel)
    }

    private func pace() async -> PaceReport {
        let model = AppModel(services: services, settings: AppSettings(), defaults: nil)
        await model.refreshUsage()
        await model.refreshQuota()
        let overview = model.overview
        let windows = overview.paces.mapValues { pace in
            PaceReport.Window(
                pace: pace, verdict: pace.verdict, neededPerHour: pace.neededPerHour,
                projectedPercent: pace.projectedPercent, bestPercent: pace.bestPercent, exhaustsAt: pace.exhaustsAt,
                forecast: overview.forecasts[pace.windowID],
                pastCycles: FinishedCycle.all(in: overview.history[pace.windowID] ?? [], now: pace.measuredAt))
        }
        let readAt = overview.quotas.compactMap { vendor, quota in quota.snapshot.map { (vendor.rawValue, $0.takenAt) }
        }
        return PaceReport(readAt: Dictionary(uniqueKeysWithValues: readAt), windows: windows)
    }

    /// 同时读取三家；一家失败只影响它自己。
    private func quota() async -> [String: QuotaReport] {
        await withTaskGroup(of: (String, QuotaReport).self) { group in
            for vendor in AIVendor.withQuota {
                let provider = services.makeQuotaProvider(vendor)
                group.addTask {
                    do {
                        let snapshot = try await provider.fetch()
                        return (vendor.rawValue, QuotaReport(takenAt: snapshot.takenAt, windows: snapshot.windows))
                    } catch {
                        return (vendor.rawValue, QuotaReport(error: error.localizedDescription))
                    }
                }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }
}
