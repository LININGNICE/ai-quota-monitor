import Contracts
import Foundation
import Testing

@testable import Quota

private let now = Date(timeIntervalSince1970: 1_798_294_000)

private func reply(_ output: String, status: Int32 = 0, error: String = "") -> CLIResult {
    CLIResult(status: status, output: output, errorOutput: error)
}

private func codex(_ primary: String, secondary: String = "null") -> CLIResult {
    let limits = #"{"limitId":"codex","primary":\#(primary),"secondary":\#(secondary),"planType":"pro"}"#
    let lines = [
        #"{"id":1,"result":{"userAgent":"x"}}"#, #"{"method":"account/updated","params":{"planType":"pro"}}"#,
        #"{"id":2,"result":{"rateLimits":\#(limits)}}"#,
    ]
    return reply(lines.joined(separator: "\n") + "\n")
}

private func error(_ body: () throws -> [QuotaWindow]) -> UserFacingError? {
    do {
        _ = try body()
        return nil
    } catch {
        return error as? UserFacingError
    }
}

@Test func readsCodexWindows() throws {
    let week = #"{"usedPercent":34,"windowDurationMins":10080,"resetsAt":1798868831}"#
    let short = #"{"usedPercent":7.5,"windowDurationMins":300,"resetsAt":1798300000}"#
    let windows = try CodexReply.windows(from: codex(week, secondary: short), now: now)
    #expect(windows.map(\.id) == ["gpt:session", "gpt:week"])
    #expect(windows.map(\.usedPercent) == [7.5, 34])
    #expect(windows.last?.resetsAt == Date(timeIntervalSince1970: 1_798_868_831))
    #expect(windows.last?.isPrimary == true)
}

@Test func codexKeepsUnknownWindowLengths() throws {
    let month = #"{"usedPercent":3,"windowDurationMins":43200,"resetsAt":1800000000}"#
    let window = try #require(try CodexReply.windows(from: codex(month), now: now).first)
    #expect(window.id == "gpt:43200m" && window.title == "30 天 · 全部模型" && window.duration == 30 * 86_400)
}

@Test func unusedWindowHasNoResetTime() throws {
    let resets = Int(now.timeIntervalSince1970) + 10_080 * 60
    let unused = #"{"usedPercent":0,"windowDurationMins":10080,"resetsAt":\#(resets)}"#
    #expect(try CodexReply.windows(from: codex(unused), now: now).first?.resetsAt == nil)
    let started = #"{"usedPercent":0,"windowDurationMins":10080,"resetsAt":\#(resets - 3_600)}"#
    #expect(try CodexReply.windows(from: codex(started), now: now).first?.resetsAt != nil)
}

@Test func explainsCodexFailures() {
    let login = #"{"error":{"code":-32600,"message":"codex account authentication required"},"id":2}"#
    #expect(error { try CodexReply.windows(from: reply(login), now: now) } == QuotaError.gpt.notLoggedIn)
    #expect(error { try CodexReply.windows(from: reply("", status: 1), now: now) } == QuotaError.gpt.failed)
    #expect(error { try CodexReply.windows(from: codex("null"), now: now) } == QuotaError.gpt.unreadable)
}

@Test func codexStopsAsSoonAsItAnswers() async throws {
    let url = try temporaryDirectory().appending(path: "codex")
    // 真实的 app-server 回答之后不会自己退出。
    let answer = codex(#"{"usedPercent":5,"windowDurationMins":10080,"resetsAt":1798868831}"#).output
    try script(
        "read a; read b; read c\ncase \"$a\" in *initialize*) ;; *) exit 9;; esac\necho '\(answer)'\nsleep 30", at: url)
    let start = Date()
    let snapshot = try await CodexQuotaProvider(executable: url).fetch()
    #expect(snapshot.windows.map(\.usedPercent) == [5])
    #expect(Date().timeIntervalSince(start) < 10)
}

@Test func codexSurvivesEarlyExit() async throws {
    let url = try temporaryDirectory().appending(path: "codex")
    try script("exec <&-\nexit 3", at: url)
    await #expect(throws: QuotaError.gpt.failed) { try await CodexQuotaProvider(executable: url).fetch() }
    await #expect(throws: QuotaError.gpt.notFound) { try await CodexQuotaProvider(executable: nil).fetch() }
}

private let antigravity = """
    {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[
    {"name":"Gemini Models","buckets":[
    {"id":"gemini-weekly","window":"weekly","remaining_fraction":0.375,"reset_time":"2026-12-30T12:06:10Z"},
    {"id":"gemini-5h","window":"5h","remaining_fraction":1}]},
    {"name":"Claude and GPT models","buckets":[
    {"id":"3p-weekly","window":"weekly","remaining_fraction":0.98,"reset_time":"2027-01-01T08:31:11Z"},
    {"id":"future-bucket","window":"daily","remaining_fraction":0.5}]}]}}}
    """

@Test func readsAntigravityWindows() throws {
    let snapshot = try AntigravityReply.snapshot(from: reply(antigravity), now: now)
    let windows = snapshot.windows
    #expect(snapshot.lacksPaidPlan == false)
    #expect(windows.map(\.id) == ["gemini:session", "gemini:week", "gemini-3p:week"])
    #expect(windows.map { $0.usedPercent.rounded() } == [0, 63, 2])
    #expect(windows[0].resetsAt == nil)
    #expect(windows[1].resetsAt == ISO8601DateFormatter().date(from: "2026-12-30T12:06:10Z"))
}

@Test func tellsWhenGeminiPlanHasLapsed() throws {
    let lacksPaidPlan = { (buckets: [String]) in
        let groups = #"{"command":{"data":{"groups":[{"buckets":[\#(buckets.joined(separator: ","))]}]}}}"#
        return try AntigravityReply.snapshot(from: reply(groups), now: now).lacksPaidPlan
    }
    let week = #"{"id":"gemini-weekly","remaining_fraction":1}"#
    let other = #"{"id":"3p-weekly","remaining_fraction":1}"#
    #expect(try lacksPaidPlan([week]) == true)
    // 5 小时额度在，只是没有给剩余比例，不算到期。
    #expect(try lacksPaidPlan([week, #"{"id":"gemini-5h"}"#]) == false)
    #expect(try lacksPaidPlan([other]) == false)
}

@Test func readsSnapshotsSavedBeforePlansWereTracked() throws {
    let saved = #"{"takenAt":800000000,"windows":[]}"#
    #expect(try JSONDecoder().decode(QuotaSnapshot.self, from: Data(saved.utf8)).lacksPaidPlan == nil)
}

@Test func explainsAntigravityFailures() {
    let login = "Error: Please sign in to view account usage."
    let failure = { (result: CLIResult) in
        error { try AntigravityReply.snapshot(from: result, now: now).windows }
    }
    #expect(failure(reply(login, status: 1)) == QuotaError.gemini.notLoggedIn)
    #expect(failure(reply("", status: 1, error: "boom")) == QuotaError.gemini.failed)
    #expect(failure(reply("{}")) == QuotaError.gemini.unreadable)
}

@Test func antigravityLeavesNoLogFile() async throws {
    let url = try temporaryDirectory().appending(path: "agy")
    let check = #"[ "$*" = "--log-file /dev/null usage --json" ] || exit 9"#
    try script("\(check)\ncat <<'END'\n\(antigravity)\nEND", at: url)
    #expect(try await AntigravityQuotaProvider(executable: url).fetch().windows.count == 3)
}

@Test func locatesOtherTools() throws {
    let home = try temporaryDirectory()
    let applications = home.appending(path: "Applications")
    let find = { (vendor: AIVendor, custom: URL?) in
        CLILocator.locate(vendor, custom: custom, home: home, applications: applications, systemFolders: [])
    }
    #expect(find(.gpt, nil) == nil && find(.gemini, nil) == nil && find(.deepseek, nil) == nil)
    let standalone = home.appending(path: ".local/bin/codex")
    try script("", at: standalone)
    #expect(find(.gpt, nil)?.path == standalone.path)
    let bundled = applications.appending(path: "ChatGPT.app/Contents/Resources/codex-cli/bin/codex")
    try script("", at: bundled)
    #expect(find(.gpt, nil)?.path == bundled.path)
    #expect(find(.gpt, standalone)?.path == standalone.path)
}

@Test func keepsVendorsApart() async throws {
    let store = try QuotaHistoryDatabase(databaseURL: temporaryDirectory().appending(path: "quota.db"))
    let claude = QuotaSnapshot(takenAt: localTime(11), windows: [window("week", used: 5, resets: localTime(17))])
    let gpt = QuotaSnapshot(takenAt: localTime(12), windows: [window("gpt:week", used: 9, resets: localTime(18))])
    try await store.append(claude, for: .claude)
    try await store.append(gpt, for: .gpt)
    #expect(try await store.latest(for: .claude) == claude)
    #expect(try await store.latest(for: .gpt) == gpt)
    #expect(try await store.latest(for: .gemini) == nil)
}

@Test func limitsStayWithinOnePool() {
    let reset = localTime(17)
    let target = window("gemini:week", used: 50, resets: reset)
    let others = [
        window("session", used: 99, resets: reset), window("gpt:week", used: 99, resets: reset),
        window("gemini-3p:week", used: 99, resets: reset),
    ]
    let costs = ["gemini:week": 1.0, "session": 1, "gpt:week": 1, "gemini-3p:week": 1, "gemini:session": 1]
    let limit = { (windows: [QuotaWindow]) in
        PacePlanner.limit(for: target, windows: windows, costPerPercent: costs, now: localTime(11))
    }
    #expect(limit(others) == nil)
    let own = QuotaWindow(
        id: "gemini:session", title: "", usedPercent: 60, resetsAt: reset, duration: QuotaWindow.sessionDuration)
    #expect(limit(others + [own])?.percent == 40)
}

@Test func alertsNameTheVendor() throws {
    let engine = QuotaAlertEngine(thresholds: [75], notifiesForecast: false, notifiesReset: false)
    let titles = try ["week", "gpt:week", "gemini:session", "gemini-3p:week"].map { id in
        let duration = id.hasSuffix("session") ? QuotaWindow.sessionDuration : QuotaWindow.weekDuration
        let window = QuotaWindow(id: id, title: "", usedPercent: 80, resetsAt: localTime(17), duration: duration)
        let alerts = engine.alerts(
            previous: nil, current: QuotaSnapshot(takenAt: localTime(12), windows: [window]), forecasts: [:], sent: [])
        return try #require(alerts.first).title
    }
    #expect(
        titles == [
            "Claude 本周额度已用 80%", "GPT 本周额度已用 80%", "Gemini 5 小时额度已用 80%",
            "Antigravity 里 Claude 和 GPT 的本周额度已用 80%",
        ])
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CUM_REAL_DATA"] == "1"), arguments: [AIVendor.gpt, .gemini])
func readsRealVendorQuota(vendor: AIVendor) async throws {
    let executable = CLILocator.locate(vendor, custom: nil)
    let provider: any QuotaProvider =
        vendor == .gpt ? CodexQuotaProvider(executable: executable) : AntigravityQuotaProvider(executable: executable)
    let start = Date()
    let snapshot = try await provider.fetch()
    print("REAL \(vendor.title) \(Date().timeIntervalSince(start)) s")
    for window in snapshot.windows {
        print("REAL \(window.id) \(window.usedPercent)% resets \(window.resetsAt?.description ?? "-")")
    }
    #expect(!snapshot.windows.isEmpty)
}
