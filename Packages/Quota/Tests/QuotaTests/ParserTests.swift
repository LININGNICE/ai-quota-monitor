import Contracts
import Foundation
import Testing

@testable import Quota

private func tokyo(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
    let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
    return calendar.date(from: parts) ?? .distantPast
}

private let now = tokyo(2026, 12, 26, 9, 55)

private let sample = """
    You are currently using your subscription to power your Claude Code usage

    Current session: 7% used · 4h 35m of 5h · resets Dec 26 at 10:20am (Asia/Tokyo)
    Current week (all models): 77% used · day 7 of 7 · resets Dec 26 at 5pm (Asia/Tokyo)
    Current week (Fable): 10% used · resets Dec 26 at 5pm (Asia/Tokyo)

    What's contributing to your usage?
    Approximate · sessions on this machine only · shares overlap

    Last 24h · 6111 requests · 14 sessions
      70%  Review sessions active over many hours · whole sessions with requests in 8 or more separate hours
    Current week (Bogus): 99% used
    """

@Test func parsesRealOutput() throws {
    let windows = try QuotaTextParser.parse(sample, now: now)
    #expect(windows.map(\.id) == ["session", "week", "week:fable"])
    #expect(windows.map(\.title) == ["5 小时窗口", "本周 · 全部模型", "本周 · Fable"])
    #expect(windows.map(\.usedPercent) == [7, 77, 10])
    #expect(windows.map(\.resetsAt) == [tokyo(2026, 12, 26, 10, 20), tokyo(2026, 12, 26, 17), tokyo(2026, 12, 26, 17)])
    #expect(windows[2].family == .fable)
    #expect(windows[1].family == nil)
}

@Test(arguments: [
    ("resets 10:20am (Asia/Tokyo)", tokyo(2026, 12, 26, 10, 20)),
    ("resets 5am (Asia/Tokyo)", tokyo(2026, 12, 27, 5)),
    ("resets Dec 26, 5pm (Asia/Tokyo)", tokyo(2026, 12, 26, 17)),
    ("resets Jan 2 at 9am (Asia/Tokyo)", tokyo(2027, 1, 2, 9)),
    ("resets Jan 2, 2028 at 9am (Asia/Tokyo)", tokyo(2028, 1, 2, 9)),
    ("resets December 26 at 12am (Asia/Tokyo)", tokyo(2026, 12, 26, 0)),
    ("resets Dec 26 at 12pm (Asia/Tokyo)", tokyo(2026, 12, 26, 12)),
])
func parsesResetTimes(text: String, expected: Date) throws {
    let windows = try QuotaTextParser.parse("Current session: 1% used · \(text)", now: now)
    #expect(windows.first?.resetsAt == expected)
}

@Test func readsPreviousYearAfterNewYear() {
    let date = ResetTimeParser.parse("resets Dec 31 at 11pm (Asia/Tokyo)", now: tokyo(2027, 1, 1, 0, 30))
    #expect(date == tokyo(2026, 12, 31, 23))
}

@Test func usesLocalZoneAndHandlesMissingReset() throws {
    #expect(ResetTimeParser.parse("resets Dec 26 at 5pm", now: localTime(9)) == localTime(17))
    let text = "Current session: 123.5% used\nCurrent week (Mystery Model): 0.5% used · resets soon"
    let windows = try QuotaTextParser.parse(text, now: now)
    #expect(windows.map(\.usedPercent) == [123.5, 0.5])
    #expect(windows.allSatisfy { $0.resetsAt == nil })
    #expect(windows[1].id == "week:mystery model")
    #expect(windows[1].title == "本周 · Mystery Model")
    #expect(windows[1].family == .other)
}

@Test(arguments: ["", "garbage 50% used", "What's contributing\nCurrent session: 1% used", "Current session: x% used"])
func rejectsGarbage(text: String) {
    #expect(throws: UserFacingError.self) { try QuotaTextParser.parse(text, now: now) }
}
