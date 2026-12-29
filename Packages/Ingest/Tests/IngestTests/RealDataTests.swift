import Contracts
import Darwin
import Foundation
import Testing

@testable import Ingest

private let realDataEnabled = ProcessInfo.processInfo.environment["CUM_REAL_DATA"] == "1"

private func peakMegabytes() -> Int {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return usage.ru_maxrss >> 20
}

private func timed<T>(_ label: String, _ body: () async throws -> T) async rethrows -> T {
    let start = Date()
    let result = try await body()
    print(String(format: "REAL %@ %.3f s", label, Date().timeIntervalSince(start)))
    return result
}

@Test(.enabled(if: realDataEnabled)) func indexesRealData() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    let home = FileManager.default.homeDirectoryForCurrentUser
    let sources = UsageSources(claudeProjects: home.appending(path: ".claude/projects"), home: home)
    let store = try UsageStore(databaseURL: box.databaseURL, sources: sources, prices: TestPrices())
    let first = try await timed("first-index") {
        async let summary = store.refresh { _ in }
        try await Task.sleep(for: .seconds(3))
        _ = try await timed("query-during-index") { try await store.totals(in: everything, models: nil) }
        return try await summary
    }
    print("REAL files=\(first.filesRead) events=\(first.eventsWritten) peakMB=\(peakMegabytes())")
    // 其他会话一直在写入，这里的耗时包含读取它们新追加的部分。
    let second = try await timed("second-refresh") { try await store.refresh { _ in } }
    let third = try await timed("third-refresh") { try await store.refresh { _ in } }
    print("REAL changed files second=\(second.filesRead) third=\(third.filesRead)")

    var morning = Calendar.current.dateComponents([.year, .month, .day], from: Date())
    morning.hour = 9
    morning.minute = 55
    let reference = Calendar.current.date(from: morning) ?? Date()
    for (label, end) in [("now", Date()), ("at-0955", reference)] {
        for days in [1, 7, 30] {
            let range = DateInterval(start: end.addingTimeInterval(Double(-days) * 86_400), end: end)
            let totals = try await timed("totals-\(days)d") { try await store.totals(in: range, models: nil) }
            print("REAL \(label) \(days)d requests=\(totals.requests) sessions=\(totals.sessions)")
        }
    }
    let month = DateInterval(start: Date().addingTimeInterval(-30 * 86_400), end: Date())
    _ = try await timed("points-30d") { try await store.points(in: month, bucket: .day, models: nil) }
    _ = try await timed("sessions-30d") {
        try await store.breakdown(.session, in: month, models: nil, limit: 20)
    }
    _ = try await timed("heat-30d") { try await store.heat(in: month, models: nil) }
    for usage in try await store.modelUsage(in: month) {
        let tokens = usage.totals.tokens
        print(
            "REAL \(usage.model) \(usage.totals.requests) in=\(tokens.input) read=\(tokens.cacheRead) out=\(tokens.output)"
        )
    }
    let readings = try await store.quotaReadings(windowID: "gpt:week", in: month)
    print("REAL gpt readings=\(readings.count) cycles=\(Set(readings.map(\.resetsAt)).count)")
    _ = try await timed("concurrency-30d") { try await store.concurrency(in: month, bucket: .hour) }
}
