import Foundation
import Testing

@testable import Contracts
@testable import SQLiteKit

private let tokyo: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
    return calendar
}()
private let now = Date(timeIntervalSince1970: 1_798_245_000)

@Test(arguments: [
    ("claude-opus-5-6", "claude-opus-5-6"), ("claude-haiku-4-5-20251001", "claude-haiku-4-5"),
    ("us.anthropic.claude-opus-4-5-20251101-v1:0", "claude-opus-4-5"), ("claude-opus-4-5@20251101", "claude-opus-4-5"),
    ("claude-sonnet-4-6[1m]", "claude-sonnet-4-6"),
])
func canonicalModelIDs(raw: String, expected: String) { #expect(ModelID.canonical(raw) == expected) }

@Test func modelNames() {
    #expect(ModelID.displayName("claude-fable-5-2") == "Fable 5.2")
    #expect(ModelID.displayName("claude-opus-5") == "Opus 5")
    #expect(ModelID.displayName("mystery") == "mystery")
    #expect(ModelID.family("claude-sonnet-5-6") == .sonnet)
}

@Test(arguments: [
    ("gpt-6.3-astra", AIVendor.gpt, ModelFamily.astra, "GPT-6.3 Astra"),
    ("gpt-6.2-sol", .gpt, .sol, "GPT-6.2 Sol"), ("gpt-6.1-terra", .gpt, .gpt, "gpt-6.1-terra"),
    ("gemini-4-neon", .gemini, .neon, "Gemini 4 Neon"), ("gemini-helium", .gemini, .helium, "Gemini Helium"),
    ("gemini-4-antigravity", .gemini, .gemini, "gemini-4-antigravity"),
    ("antigravity:claude-opus-5-5", .gemini, .gemini, "Opus 5.5（Antigravity）"),
    ("deepseek-flash", .deepseek, .deepseek, "deepseek-flash"), ("ollama:qwen3:8b", .local, .local, "qwen3:8b"),
    ("claude-opus-5-6", .claude, .opus, "Opus 5.6"), ("sonnet", .claude, .sonnet, "Sonnet"),
])
func identifiesVendorAndFamily(id: String, vendor: AIVendor, family: ModelFamily, name: String) {
    #expect(ModelID.vendor(id) == vendor)
    #expect(ModelID.family(id) == family)
    #expect(ModelID.displayName(id) == name)
}

@Test func antigravityModelsDropEffortAndKeepSource() {
    #expect(ModelID.antigravity("gemini-4-neon-xhigh") == "gemini-4-neon")
    #expect(ModelID.antigravity("gemini-4-hydrogen-tiered-high") == "gemini-4-hydrogen")
    #expect(ModelID.antigravity("claude-opus-5-5-medium") == "antigravity:claude-opus-5-5")
    #expect(ModelID.official("antigravity:claude-opus-5-5") == "claude-opus-5-5")
}

@Test func familiesAreOrderedByVendor() {
    let vendors = ModelFamily.allCases.sorted { $0.order < $1.order }.map(\.vendor.order)
    #expect(vendors == vendors.sorted())
    #expect(AIVendor.allCases.allSatisfy { ModelFamily.whole($0).vendor == $0 })
}

private func window(_ id: String, _ family: ModelFamily? = nil) -> QuotaWindow {
    QuotaWindow(id: id, title: id, usedPercent: 0, resetsAt: nil, duration: QuotaWindow.weekDuration, family: family)
}

@Test func windowsCoverOnlyTheirOwnModels() {
    let models = [
        "claude-opus-5-6", "claude-fable-5-2", "gpt-6.3-astra", "gemini-4-neon", "antigravity:claude-opus-5-5",
    ]
    let covered = { (window: QuotaWindow) in models.filter(window.covers) }
    #expect(covered(window("week")) == Array(models[0...1]))
    #expect(covered(window("week:fable", .fable)) == [models[1]])
    #expect(covered(window("gpt:week")) == [models[2]])
    #expect(covered(window("gemini:session")) == [models[3]])
    #expect(covered(window("gemini-3p:week")) == [models[4]])
}

@Test func windowsKnowTheirVendor() {
    #expect(window("week:fable").vendor == .claude && !window("week:fable").isPrimary)
    #expect(["week", "gpt:week", "gemini:week"].allSatisfy { window($0).isPrimary })
    #expect(window("gemini-3p:week").vendor == .gemini && !window("gemini-3p:week").isPrimary)
    #expect(window("gemini-3p:week").pool == .geminiThirdParty)
}

@Test func earlyResetFinishesTheOldCycle() {
    let day: TimeInterval = 86_400
    let sample = { (offset: Double, percent: Double, reset: Double) in
        QuotaSample(
            windowID: "gpt:week", at: now.addingTimeInterval(offset * day), usedPercent: percent,
            resetsAt: now.addingTimeInterval(reset * day), source: .official)
    }
    let samples = [sample(-5, 40, -4), sample(-4, 42, -4), sample(-3, 10, 2), sample(-2, 98, 2), sample(-1, 0, 6)]
    let cycles = FinishedCycle.all(in: samples, now: now)
    #expect(cycles.map(\.percent) == [42, 98])
    // 第二个周期原本两天后才重置，实际在下一个周期的第一次读数前就结束了。
    #expect(cycles.map(\.resetsAt) == [now.addingTimeInterval(-4 * day), now.addingTimeInterval(-day)])
}

@Test func cacheSavingsSubtractWriteCost() {
    let rates = PriceRates(input: 4, output: 20, cacheWrite5m: 5, cacheWrite1h: 8, cacheRead: 0.2)
    let tokens = TokenCounts(input: 7, output: 9, cacheRead: 1_000_000, cacheWrite5m: 100_000, cacheWrite1h: 50_000)
    #expect(abs(rates.cacheSavings(tokens) - (3.8 - 0.1 - 0.2)) < 1e-9)
}

@Test func priceUsesLongPromptPerRequest() {
    let base = PriceRates(input: 0.1, output: 0.5, cacheWrite5m: 0.125, cacheWrite1h: 0.2, cacheRead: 0.01)
    let long = PriceRates(input: 0.5, output: 2.5, cacheWrite5m: 0.625, cacheWrite1h: 1, cacheRead: 0.05)
    let price = ModelPrice(base: base, longPrompt: long, longPromptThreshold: 100_000)
    let short = price.cost(ofRequest: TokenCounts(input: 100_000), isFast: false)
    let tall = price.cost(ofRequest: TokenCounts(input: 1, cacheRead: 100_000), isFast: false)
    #expect(abs(short - 0.01) < 1e-9)
    #expect(abs(tall - 0.005_000_5) < 1e-9)
}

@Test func bucketsAlignToLocalDay() {
    #expect(TimeBucket.day.start(of: now, calendar: tokyo) == Date(timeIntervalSince1970: 1_798_210_800))
    #expect(TimeBucket.sixHours.start(of: now, calendar: tokyo) == Date(timeIntervalSince1970: 1_798_232_400))
    #expect(TimeBucket.hour.start(of: now, calendar: tokyo) == Date(timeIntervalSince1970: 1_798_243_200))
}

@Test func rangeCoversSevenLocalDays() {
    let interval = UsageRange.last7Days.interval(now: now, earliest: nil, calendar: tokyo)
    #expect(interval.end == now)
    #expect(interval.start == Date(timeIntervalSince1970: 1_798_210_800 - 6 * 86_400))
}

@Test func databaseRoundTrip() throws {
    let path = NSTemporaryDirectory() + "sqlitekit-\(UUID().uuidString).db"
    defer { try? FileManager.default.removeItem(atPath: path) }
    let database = try Database(path: path)
    try database.execute("CREATE TABLE t (a TEXT, b REAL)")
    try database.transaction {
        try database.run("INSERT INTO t VALUES (?, ?)", [.text("额度"), .optional(nil as Double?)])
    }
    let rows = try database.query("SELECT a, b FROM t") { ($0.text(0), $0.optionalDouble(1)) }
    #expect(rows.count == 1 && rows[0].0 == "额度" && rows[0].1 == nil)
    #expect(throws: SQLiteError.self) {
        try database.transaction { try database.run("INSERT INTO missing VALUES (1)") }
    }
    try database.run("INSERT INTO t VALUES ('b', 1)")
}
