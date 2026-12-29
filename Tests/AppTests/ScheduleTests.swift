import Contracts
import Foundation
import Testing

@testable import ClaudeUsageMonitor

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let minute: TimeInterval = 60
private let hour: TimeInterval = 3_600

private func window(resetsIn seconds: TimeInterval, used: Double = 40) -> QuotaWindow {
    QuotaWindow(
        id: QuotaWindow.sessionID, title: "5 小时窗口", usedPercent: used, resetsAt: now.addingTimeInterval(seconds),
        duration: QuotaWindow.sessionDuration)
}

private func official(_ secondsAgo: TimeInterval, _ percent: Double, of window: QuotaWindow) -> QuotaSample {
    QuotaSample(
        windowID: window.id, at: now.addingTimeInterval(-secondsAgo), usedPercent: percent, resetsAt: window.resetsAt,
        source: .official)
}

private func wait(
    interval: TimeInterval = 5 * minute, failures: Int = 0, isIdle: Bool = false, windows: [QuotaWindow] = []
) -> TimeInterval {
    RefreshSchedule.next(after: now, interval: interval, failures: failures, isIdle: isIdle, windows: windows)
        .timeIntervalSince(now)
}

@Test func refreshSlowsDownWhenIdleAndSpeedsUpForReset() {
    #expect(wait() == 5 * minute)
    #expect(wait(isIdle: true) == 30 * minute)
    #expect(wait(isIdle: true, windows: [window(resetsIn: 2 * minute)]) == 2 * minute + 20)
    #expect(wait(windows: [window(resetsIn: -hour)]) == 5 * minute)
}

@Test func refreshBacksOffAfterFailures() {
    #expect(wait(failures: 1) == 5 * minute)
    #expect(wait(failures: 2) == 10 * minute)
    #expect(wait(failures: 9) == 30 * minute)
}

@Test func estimateOnlyFillsTimeBeforeFirstReading() async {
    let window = window(resetsIn: hour)
    let readings = [official(hour, 30, of: window), official(0, 40, of: window)]
    let points = [3.5, 2.5, 0.5].map {
        UsagePoint(
            start: now.addingTimeInterval(-$0 * hour), model: "claude-opus-5-6", tokens: .zero, costUSD: 1, requests: 1)
    }
    let samples = await HistoryComposer(usage: FakeUsage(points: points))
        .compose(window: window, official: readings, takenAt: now)
    let estimated = samples.filter { $0.source == .estimated }
    #expect(samples.filter { $0.source == .official } == readings)
    #expect(!estimated.isEmpty)
    #expect(estimated.allSatisfy { $0.at <= readings[0].at && $0.usedPercent <= 30 })
    #expect(samples.map(\.at) == samples.map(\.at).sorted())
}

@Test func skipsEstimateWhenReadingsCoverThePeriod() async {
    let window = window(resetsIn: hour)
    let readings = [official(4 * hour - minute, 1, of: window), official(0, 40, of: window)]
    let samples = await HistoryComposer(usage: FakeUsage()).compose(window: window, official: readings, takenAt: now)
    #expect(samples == readings)
}

@MainActor
@Test func shiftsByCalendarDayAcrossDaylightSaving() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9)))
    let shifted = AppModel.shifted(
        DateInterval(start: start, duration: 10 * hour), days: 1, calendar: calendar)
    #expect(
        calendar.dateComponents([.month, .day, .hour], from: shifted.start) == DateComponents(month: 3, day: 8, hour: 0)
    )
    #expect(calendar.component(.hour, from: shifted.end) == 10)
    #expect(shifted.duration == 9 * hour)
}

@MainActor
@Test func remembersLimitedNumberOfSentAlerts() throws {
    let suite = "AppTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let sent = SentAlerts(defaults: defaults)
    sent.add((0..<250).map(String.init))
    #expect(sent.ids.count == 200)
    #expect(sent.ids.contains("249"))
    #expect(!sent.ids.contains("0"))
}

@Test func mergedReadingsNeverFallWithinAPeriod() {
    let window = window(resetsIn: hour)
    let own = [official(600, 20, of: window), official(0, 25, of: window)]
    let logged = [official(300, 19, of: window)]
    #expect(HistoryComposer.merge(own, logged).map(\.usedPercent) == [20, 20, 25])
    #expect(HistoryComposer.merge(own, []) == own)
}

@Test func estimateIgnoresOtherVendors() async {
    let window = window(resetsIn: hour)
    let points = [("claude-opus-5-6", 3.5), ("gpt-6.3-astra", 2.5)].map {
        UsagePoint(
            start: now.addingTimeInterval(-$0.1 * hour), model: $0.0, tokens: .zero, costUSD: 1, requests: 1)
    }
    let samples = await HistoryComposer(usage: FakeUsage(points: points))
        .compose(window: window, official: [], takenAt: now)
    // 只有 Claude 的那一笔算进来，之后不再增长。
    #expect(Set(samples.map { $0.usedPercent.rounded() }).subtracting([0]) == [40])
}

@MainActor
@Test func moneyFollowsTheCurrency() {
    let settings = AppSettings()
    let saved = (settings.currency, settings.cnyPerUSD)
    defer { (settings.currency, settings.cnyPerUSD) = saved }
    (settings.currency, settings.cnyPerUSD) = (.cny, 7)
    #expect(settings.money.text(100) == "¥700")
    settings.cnyPerUSD = 0
    #expect(settings.money.text(100) == "¥666")
    settings.currency = .usd
    #expect(settings.money.text(100) == "$100")
}

@Test func pathsFollowEnvironment() {
    let paths = AppPaths.resolve(environment: ["CLAUDE_CONFIG_DIR": "/c", "CUM_DATA_DIR": "/d"])
    #expect(paths.projects.path == "/c/projects")
    #expect(paths.claudeConfigFile.path == "/c/.claude.json")
    #expect(paths.usageDatabase.path == "/d/usage.sqlite")
    #expect(AppPaths.resolve(environment: [:]).settings.path.hasSuffix("/.claude/settings.json"))
}

@Test func parsesCheckArguments() {
    #expect(CommandLineMode(arguments: ["app"]) == nil)
    #expect(CommandLineMode(arguments: ["app", "--render"]) == nil)
    #expect(CommandLineMode(arguments: ["app", "--render", "/tmp/x"]) == .render("/tmp/x"))
    #expect(CommandLineMode(arguments: ["app", "--self-check", "quota"]) == .selfCheck([.quota]))
    #expect(CommandLineMode(arguments: ["app", "--self-check"]) == .selfCheck(Set(SelfCheck.Section.allCases)))
}
