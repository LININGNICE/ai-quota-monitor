import AppKit
import Contracts
import DesignKit
import Fixtures
import Foundation

@testable import OverviewUI

// 用示例数据把页面渲染成图片：swift run OverviewUIPreview <输出目录>
NSApplication.shared.setActivationPolicy(.prohibited)
let directory = CommandLine.arguments.dropFirst().first ?? NSTemporaryDirectory()

@MainActor
func render(
    _ name: String, _ state: OverviewState, width: CGFloat = 1_000, height: CGFloat = 1_420,
    range: TrendRange = .cycle, vendor: AIVendor? = nil, selected: String? = nil, table: Bool = false,
    hover: Date? = nil
) throws {
    for dark in [false, true] {
        let page = OverviewPage(
            state: state, actions: .init(), catalog: Fixtures.catalog, range: range, vendor: vendor,
            selectedID: selected, showsTable: table, initialHover: hover)
        try Snapshot.write(
            page, size: CGSize(width: width, height: height), dark: dark,
            to: "\(directory)/\(name)-\(dark ? "dark" : "light").png")
    }
}

try MainActor.assumeIsolated {
    let normal = Fixtures.overview
    try render("overview", normal)
    try render("gpt", normal, vendor: .gpt)
    try render("gemini", normal, vendor: .gemini)
    try render("narrow", normal, width: 748, height: 1_640)
    try render("wide", normal, width: 1_180, selected: "session")
    try render("day", normal, range: .day, selected: "session", hover: Fixtures.now.addingTimeInterval(-30_000))
    try render("month", normal, width: 760, height: 1_380, range: .month, selected: "session")
    try render("sevendays", normal, range: .week, selected: "week", hover: Fixtures.now.addingTimeInterval(-3_600))
    try render("table", normal, table: true)

    let paces: [(name: String, speed: Double, record: Double?, limit: Double)] = [
        ("hard", 1.1, 1.4, 31), ("blocked", 1.1, 3.4, 12), ("ontime", 3.05, 3.4, 31), ("early", 5, 6, 31),
        ("idle", 0, 3.4, 31), ("unknown", 1.1, nil, 31), ("capped", 0.3, 0.9, 12), ("stuck", 4, 6, 12),
    ]
    for item in paces {
        var state = normal
        guard var pace = Fixtures.paces["week"] else { continue }
        pace.currentPerHour = item.speed
        pace.record = item.record.map {
            PaceRecord(percentPerHour: $0, start: Fixtures.now.addingTimeInterval(-58.5 * 3_600), duration: 8 * 3_600)
        }
        pace.limit?.percent = item.limit
        state.paces["week"] = pace
        try render("pace-\(item.name)", state, height: 640)
    }

    // 刚过重置时间，还没有读到新的额度。
    var justReset = normal
    justReset.now = Fixtures.now.addingTimeInterval(8 * 3_600)
    justReset.paces = [:]
    justReset.forecasts = [:]
    try render("pace-reset", justReset, width: 760, height: 760)

    // Gemini 的付费套餐没了，只剩免费档的每周额度。
    var lapsed = normal
    lapsed.quotas[.gemini]?.snapshot?.windows.removeAll { !$0.isPrimary }
    lapsed.quotas[.gemini]?.snapshot?.lacksPaidPlan = true
    lapsed.paces[QuotaWindow.Pool.gemini.windowID(QuotaWindow.weekID)] = nil
    lapsed.forecasts[QuotaWindow.Pool.gemini.windowID(QuotaWindow.weekID)] = nil
    try render("lapsed", lapsed, vendor: .gemini)

    var empty = OverviewState()
    empty.now = Fixtures.now
    try render("empty", empty, width: 760)

    var loading = empty
    loading.quotas = Dictionary(uniqueKeysWithValues: AIVendor.withQuota.map { ($0, VendorQuota(phase: .loading)) })
    try render("loading", loading)

    var failed = normal
    failed.quotas[.claude]?.phase = .failed(
        UserFacingError(title: "没能读取 Claude 额度", suggestion: "请确认已在终端里登录 Claude Code，然后重试。"))
    failed.quotas[.gpt] = VendorQuota(
        phase: .failed(UserFacingError(title: "没有找到 Codex", suggestion: "安装 Codex 并登录后会自动显示。")))
    failed.ingest = .indexing(IngestProgress(filesDone: 35, filesTotal: 100, bytesDone: 35, bytesTotal: 100))
    failed.running = RunningSnapshot(takenAt: Fixtures.now, agents: [])
    failed.today = UsageTotals()
    try render("error", failed, width: 748, height: 1_640)

    var extremes = normal
    var windows = Fixtures.quota.windows
    windows[0] = QuotaWindow(
        id: "session", title: "5 小时窗口", usedPercent: 0, resetsAt: nil, duration: QuotaWindow.sessionDuration)
    windows[1].usedPercent = 104
    var opus = windows[2]
    opus.id = "week:opus"
    opus.title = "本周 · Opus"
    opus.usedPercent = 12
    windows.append(opus)
    extremes.quotas[.claude] = VendorQuota(snapshot: QuotaSnapshot(takenAt: Fixtures.now, windows: windows))
    extremes.forecasts["session"] = nil
    extremes.paces = [:]
    extremes.ingest = .failed(UserFacingError(title: "读取本机记录失败", suggestion: "请检查磁盘权限。"))
    try render("extremes", extremes, width: 760, height: 1_640, selected: "session")
    try render("over", extremes, width: 760, height: 1_640)
}
