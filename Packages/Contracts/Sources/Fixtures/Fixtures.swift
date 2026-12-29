import Contracts
import Foundation

/// 界面开发与测试用的固定示例数据，全部是虚构内容。
public enum Fixtures {
    /// 示例中的当前时间：2026-12-26 09:30（UTC+9）。
    public static let now = Date(timeIntervalSince1970: 1_798_245_000)
    private static let hour: TimeInterval = 3_600
    private static let sessionReset = now.addingTimeInterval(50 * 60)
    private static let weekReset = now.addingTimeInterval(7.5 * hour)

    /// 示例模型目录。
    public static let catalog: any ModelCatalog = SampleCatalog()

    /// 示例额度。
    public static let quota = QuotaSnapshot(
        takenAt: now.addingTimeInterval(-70),
        windows: [
            QuotaWindow(
                id: "session", title: "5 小时窗口", usedPercent: 38, resetsAt: sessionReset,
                duration: QuotaWindow.sessionDuration),
            QuotaWindow(
                id: "week", title: "本周 · 全部模型", usedPercent: 77, resetsAt: weekReset,
                duration: QuotaWindow.weekDuration),
            QuotaWindow(
                id: "week:fable", title: "本周 · Fable", usedPercent: 94, resetsAt: weekReset,
                duration: QuotaWindow.weekDuration, family: .fable),
        ])

    private static let gptReset = now.addingTimeInterval(4.2 * 24 * hour)
    private static let geminiReset = now.addingTimeInterval(1.5 * 24 * hour)
    private static let gptWeek = QuotaWindow.Pool.gpt.windowID(QuotaWindow.weekID)
    private static let geminiWeek = QuotaWindow.Pool.gemini.windowID(QuotaWindow.weekID)

    /// 三家的示例额度：GPT 现在没有在用，Gemini 会提前用完。
    public static let quotas: [AIVendor: VendorQuota] = [
        .claude: VendorQuota(snapshot: quota),
        .gpt: VendorQuota(
            snapshot: QuotaSnapshot(
                takenAt: now.addingTimeInterval(-40),
                windows: [
                    QuotaWindow(
                        id: gptWeek, title: "本周 · 全部模型", usedPercent: 21, resetsAt: gptReset,
                        duration: QuotaWindow.weekDuration)
                ])),
        .gemini: VendorQuota(
            snapshot: QuotaSnapshot(
                takenAt: now.addingTimeInterval(-55),
                windows: [
                    QuotaWindow(
                        id: QuotaWindow.Pool.gemini.windowID(QuotaWindow.sessionID), title: "5 小时 · Gemini 模型",
                        usedPercent: 12, resetsAt: now.addingTimeInterval(3.1 * hour),
                        duration: QuotaWindow.sessionDuration),
                    QuotaWindow(
                        id: geminiWeek, title: "本周 · Gemini 模型", usedPercent: 63, resetsAt: geminiReset,
                        duration: QuotaWindow.weekDuration),
                    QuotaWindow(
                        id: QuotaWindow.Pool.geminiThirdParty.windowID(QuotaWindow.weekID),
                        title: "本周 · Antigravity 里的 Claude 和 GPT", usedPercent: 2,
                        resetsAt: now.addingTimeInterval(5.6 * 24 * hour), duration: QuotaWindow.weekDuration),
                ])),
    ]

    /// 示例预测。
    public static let forecasts: [String: QuotaForecast] = [
        "session": QuotaForecast(
            windowID: "session", level: .comfortable, percentPerHour: 9.1, projectedPercentAtReset: 46,
            exhaustsAt: nil, evenPacePercent: 83),
        "week": QuotaForecast(
            windowID: "week", level: .comfortable, percentPerHour: 1.3, projectedPercentAtReset: 87, exhaustsAt: nil,
            evenPacePercent: 96),
        "week:fable": QuotaForecast(
            windowID: "week:fable", level: .critical, percentPerHour: 1.6, projectedPercentAtReset: 106,
            exhaustsAt: now.addingTimeInterval(3.8 * hour), evenPacePercent: 96),
        gptWeek: QuotaForecast(
            windowID: gptWeek, level: .comfortable, percentPerHour: 0, projectedPercentAtReset: 21, exhaustsAt: nil,
            evenPacePercent: 40),
        geminiWeek: QuotaForecast(
            windowID: geminiWeek, level: .critical, percentPerHour: 1.6, projectedPercentAtReset: 121,
            exhaustsAt: now.addingTimeInterval(37 / 1.6 * hour), evenPacePercent: 79),
    ]

    /// 示例测算：本周还剩不少但来得及，Fable 会提前用完，5 小时窗口还差很多。
    public static let paces: [String: QuotaPace] = [
        "session": QuotaPace(
            windowID: "session", usedPercent: 38, measuredAt: now, resetsAt: sessionReset, currentPerHour: 9.1,
            lookback: hour, costPerPercent: 11,
            record: PaceRecord(percentPerHour: 24, start: now.addingTimeInterval(-52 * hour), duration: hour),
            limit: PaceLimit(windowID: "week", title: "本周 · 全部模型", percent: 120),
            taskSpeeds: speeds(costPerPercent: 11)),
        "week": QuotaPace(
            windowID: "week", usedPercent: 77, measuredAt: now, resetsAt: weekReset, currentPerHour: 1.3,
            lookback: hour / 4, costPerPercent: 60,
            record: PaceRecord(percentPerHour: 3.4, start: now.addingTimeInterval(-58.5 * hour), duration: 8 * hour),
            limit: PaceLimit(windowID: "session", title: "5 小时窗口", percent: 31), taskSpeeds: speeds(costPerPercent: 60)),
        "week:fable": QuotaPace(
            windowID: "week:fable", usedPercent: 94, measuredAt: now, resetsAt: weekReset, currentPerHour: 1.6,
            lookback: hour / 4, costPerPercent: 20,
            record: PaceRecord(percentPerHour: 2.2, start: now.addingTimeInterval(-80 * hour), duration: 8 * hour),
            taskSpeeds: [TaskSpeed(model: "claude-fable-5-2", percentPerHour: 0.4)]),
        gptWeek: QuotaPace(
            windowID: gptWeek, usedPercent: 21, measuredAt: now, resetsAt: gptReset, currentPerHour: 0,
            lookback: 24 * hour, costPerPercent: 42,
            record: PaceRecord(percentPerHour: 1.9, start: now.addingTimeInterval(-300 * hour), duration: 101 * hour),
            taskSpeeds: [TaskSpeed(model: "gpt-6.3-astra", percentPerHour: 1.1)]),
        geminiWeek: QuotaPace(
            windowID: geminiWeek, usedPercent: 63, measuredAt: now, resetsAt: geminiReset, currentPerHour: 1.6,
            lookback: 24 * hour, costPerPercent: 9,
            record: PaceRecord(percentPerHour: 2.1, start: now.addingTimeInterval(-200 * hour), duration: 36 * hour),
            taskSpeeds: [TaskSpeed(model: "gemini-4-neon", percentPerHour: 0.3)]),
    ]

    private static func speeds(costPerPercent: Double) -> [TaskSpeed] {
        [("claude-opus-5-6", 11.0), ("claude-fable-5-2", 7.9), ("claude-sonnet-5-6", 3.3)].map {
            TaskSpeed(model: $0.0, percentPerHour: $0.1 / costPerPercent)
        }
    }

    /// 示例额度历史：前 4 天为估算，后面为官方读数；5 小时窗口呈锯齿状。
    public static let history: [String: [QuotaSample]] = [
        "session": sawtooth(), "week": pastWeeks("week", [58, 45, 38, 39]) + ramp("week", to: 77),
        "week:fable": ramp("week:fable", to: 94),
        gptWeek: ramp(gptWeek, to: 21, reset: gptReset), geminiWeek: ramp(geminiWeek, to: 63, reset: geminiReset),
    ]

    private static func pastWeeks(_ id: String, _ peaks: [Double]) -> [QuotaSample] {
        let steps = 60
        return peaks.enumerated().flatMap { index, peak -> [QuotaSample] in
            let reset = weekReset.addingTimeInterval(-Double(peaks.count - index) * QuotaWindow.weekDuration)
            return (0...steps).map { step in
                let progress = Double(step) / Double(steps)
                return QuotaSample(
                    windowID: id, at: reset.addingTimeInterval((progress - 1) * QuotaWindow.weekDuration - 1),
                    usedPercent: peak * progress, resetsAt: reset, source: .estimated)
            }
        }
    }

    private static func ramp(_ id: String, to end: Double, reset: Date = weekReset) -> [QuotaSample] {
        let start = reset.addingTimeInterval(-QuotaWindow.weekDuration)
        let steps = 160
        let span = now.timeIntervalSince(start)
        return (0...steps).map { step in
            let progress = Double(step) / Double(steps)
            let wobble = (sin(progress * 44) + 1) * 0.012 * (1 - progress)
            return QuotaSample(
                windowID: id, at: start.addingTimeInterval(span * progress),
                usedPercent: end * min(1, pow(progress, 1.15) + wobble), resetsAt: reset,
                source: progress < 0.6 ? .estimated : .official)
        }
    }

    private static func sawtooth() -> [QuotaSample] {
        let peaks: [Double] = [64, 22, 81, 47, 100, 35, 58, 73, 12, 90, 44, 66, 38]
        let step: TimeInterval = 15 * 60
        return peaks.enumerated().flatMap { index, peak -> [QuotaSample] in
            let reset = sessionReset.addingTimeInterval(-Double(peaks.count - 1 - index) * QuotaWindow.sessionDuration)
            let start = reset.addingTimeInterval(-QuotaWindow.sessionDuration)
            let end = min(reset, now)
            return stride(from: 0, through: end.timeIntervalSince(start) - 1, by: step).map { offset in
                let progress = offset / end.timeIntervalSince(start)
                return QuotaSample(
                    windowID: "session", at: start.addingTimeInterval(offset), usedPercent: peak * pow(progress, 0.9),
                    resetsAt: reset, source: .official)
            }
        }
    }

    /// 示例运行情况。
    public static let running = RunningSnapshot(
        takenAt: now,
        agents: [
            agent("s1", nil, "重构报关单导入", "/Users/demo/work/customs", "claude-opus-5-6", .busy, 96, 4),
            agent("a1", ("s1", "worker"), "实现导入校验规则", "/Users/demo/work/customs", "claude-sonnet-5-6", .busy, 12, 3),
            agent("a2", ("s1", "worker"), "补充单元测试", "/Users/demo/work/customs", "claude-sonnet-5-6", .busy, 11, 8),
            agent("a3", ("s1", "scout"), "查找旧接口的调用位置", "/Users/demo/work/customs", "claude-haiku-5-5", .busy, 2, 1),
            agent("s2", nil, "课程网站首页改版", "/Users/demo/site", "claude-fable-5-2", .busy, 41, 20),
            agent("s3", nil, "整理周报", "/Users/demo/notes", "claude-opus-5-5", .waiting, 180, 1_500),
            agent("s4", nil, "数据库迁移演练", "/Users/demo/work/db", "claude-opus-5-6", .stalled, 402, 9_600),
            agent("s5", nil, "随手问答", "/Users/demo", nil, .idle, 20, 1_100),
        ])

    private static func agent(
        _ id: String, _ parent: (String, String)?, _ title: String, _ project: String, _ model: String?,
        _ status: AgentStatus, _ minutes: Double, _ quietSeconds: Double
    ) -> RunningAgent {
        RunningAgent(
            id: id, sessionID: parent?.0 ?? id, agentType: parent?.1, title: title, project: project, model: model,
            status: status, startedAt: now.addingTimeInterval(-minutes * 60),
            lastActivity: now.addingTimeInterval(-quietSeconds), pid: parent == nil ? 4_242 : nil,
            entrypoint: parent == nil ? "claude-desktop" : nil)
    }

    /// 各模型的相对用量。
    private static let mix: [(model: String, weight: Double)] = [
        ("claude-fable-5-2", 0.18), ("claude-opus-5-6", 1.0), ("claude-opus-5-5", 0.55), ("claude-sonnet-5-6", 0.7),
        ("claude-sonnet-5-5", 0.35), ("claude-haiku-5-5", 0.06), ("gpt-6.3-astra", 0.8), ("gpt-6.2-sol", 0.12),
        ("gemini-4-neon", 0.4), ("gemini-4-carbon", 0.2), ("deepseek-flash", 0.02),
    ]

    /// 生成示例用量点；结果固定，每次相同。
    public static func points(in interval: DateInterval, bucket: TimeBucket) -> [UsagePoint] {
        var result: [UsagePoint] = []
        var cursor = bucket.start(of: interval.start)
        var seed: UInt64 = 20_261_226
        while cursor < interval.end {
            let hourOfDay = Double(Calendar.current.component(.hour, from: cursor))
            let daily = bucket == .day ? 0.6 : max(0.05, sin((hourOfDay - 5) / 24 * .pi * 2) * 0.5 + 0.5)
            for (model, weight) in mix {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                let random = Double(seed >> 40) / Double(1 << 24)
                guard random > 0.18 else { continue }
                let cost = weight * daily * random * bucket.seconds / hour * 6
                result.append(
                    UsagePoint(
                        start: cursor, model: model, tokens: tokens(forCost: cost), costUSD: cost,
                        requests: max(1, Int(cost * 14))))
            }
            cursor = bucket.start(of: cursor.addingTimeInterval(bucket.seconds * 1.5))
        }
        return result
    }

    private static func tokens(forCost cost: Double) -> TokenCounts {
        TokenCounts(
            input: Int(cost * 2_100), output: Int(cost * 11_000), cacheRead: Int(cost * 1_450_000),
            cacheWrite5m: Int(cost * 62_000), cacheWrite1h: Int(cost * 9_000))
    }

    /// 把用量点汇总成合计。
    public static func totals(_ points: [UsagePoint]) -> UsageTotals {
        points.reduce(into: UsageTotals(sessions: 14)) { totals, point in
            totals.tokens += point.tokens
            totals.costUSD += point.costUSD
            totals.requests += point.requests
        }
    }

    /// 把用量点汇总成各模型用量。
    public static func modelUsage(_ points: [UsagePoint]) -> [ModelUsage] {
        Dictionary(grouping: points, by: \.model)
            .map { ModelUsage(model: $0.key, totals: totals($0.value), lastUsed: $0.value.map(\.start).max() ?? now) }
            .sorted { $0.totals.costUSD > $1.totals.costUSD }
    }

    /// 「总览」页示例。
    public static var overview: OverviewState {
        var state = OverviewState()
        state.now = now
        state.quotas = quotas
        state.forecasts = forecasts
        state.paces = paces
        state.history = history
        state.ingest = .ready(now.addingTimeInterval(-12))
        state.running = running
        let today = points(in: UsageRange.today.interval(now: now, earliest: nil), bucket: .hour)
        state.today = totals(today)
        state.todayByModel = modelUsage(today)
        var yesterday = totals(today)
        yesterday.costUSD *= 0.72
        yesterday.requests = Int(Double(yesterday.requests) * 0.8)
        state.yesterdaySameTime = yesterday
        return state
    }

    /// 「用量走势」页示例。
    public static func trends(_ range: UsageRange = .last7Days) -> TrendsState {
        var state = TrendsState()
        let earliest = now.addingTimeInterval(-45 * 24 * hour)
        let interval = range.interval(now: now, earliest: earliest)
        let data = points(in: interval, bucket: range.bucket)
        state.now = now
        state.query = TrendsQuery(range: range)
        state.availableModels = mix.map { catalog.info(for: $0.model) }
        state.interval = interval
        state.bucket = range.bucket
        state.points = data
        state.totals = totals(data)
        state.totals.cacheSavingsUSD = state.totals.costUSD * 4
        var previous = totals(data)
        previous.costUSD *= 1.18
        previous.requests = Int(Double(previous.requests) * 1.1)
        state.previousTotals = previous
        state.breakdowns = [
            .project: rows(["customs", "site", "db", "notes", "video-lab", "playground"], data) {
                "/Users/demo/work/\($0)"
            },
            .session: rows(["重构报关单导入", "课程网站首页改版", "数据库迁移演练", "整理周报", "随手问答"], data) { _ in "customs" },
            .agentType: rows(["主对话", "worker", "acceptor", "scout", "general-purpose"], data) { _ in nil },
        ]
        state.heat = heat
        state.ingest = .ready(now)
        return state
    }

    private static func rows(
        _ names: [String], _ points: [UsagePoint], subtitle: (String) -> String?
    ) -> [BreakdownRow] {
        let base = totals(points)
        return names.enumerated().map { index, name in
            let share = pow(0.55, Double(index)) * 0.45
            var total = base
            total.costUSD *= share
            total.requests = Int(Double(base.requests) * share)
            total.tokens = tokens(forCost: total.costUSD)
            let weights = mix.map(\.weight).reduce(0, +)
            let byModel = Dictionary(uniqueKeysWithValues: mix.map { ($0.model, total.costUSD * $0.weight / weights) })
            return BreakdownRow(
                id: "\(index)-\(name)", title: name, subtitle: subtitle(name), totals: total, costByModel: byModel,
                lastUsed: now.addingTimeInterval(-Double(index) * 5_400))
        }
    }

    private static let heat: [HeatCell] = (1...7).flatMap { weekday in
        (0..<24).map { hour in
            let level = max(0, sin(Double(hour - 6) / 24 * .pi * 2)) * (weekday > 5 ? 0.5 : 1) * Double(3 + weekday % 3)
            return HeatCell(
                weekday: weekday, hour: hour,
                totals: UsageTotals(tokens: tokens(forCost: level * 4), costUSD: level * 4, requests: Int(level * 50)))
        }
    }

    /// 「模型」页示例。
    public static var models: ModelsState {
        var state = ModelsState()
        state.now = now
        state.usage = modelUsage(points(in: UsageRange.last7Days.interval(now: now, earliest: nil), bucket: .hour))
        state.catalog = catalog.models
        state.busyByModel = running.busyByModel
        state.defaultModel = DefaultModelState(value: "sonnet", resolvedModelID: "claude-sonnet-5-6")
        state.options = [
            DefaultModelOption(value: nil, title: "跟随官方默认", detail: "由 Claude Code 按账号类型决定", modelID: nil),
            DefaultModelOption(value: "opus", title: "Opus", detail: "始终使用最新的 Opus", modelID: "claude-opus-5-6"),
            DefaultModelOption(
                value: "sonnet", title: "Sonnet", detail: "始终使用最新的 Sonnet", modelID: "claude-sonnet-5-6"),
            DefaultModelOption(value: "haiku", title: "Haiku", detail: "始终使用最新的 Haiku", modelID: "claude-haiku-5-5"),
            DefaultModelOption(value: "fable", title: "Fable", detail: "始终使用最新的 Fable", modelID: "claude-fable-5-2"),
            DefaultModelOption(
                value: "opusplan", title: "Opus 规划 + Sonnet 执行", detail: "计划模式用 Opus，其余用 Sonnet", modelID: nil),
        ]
        return state
    }

    /// 「运行中」页示例。
    public static var runningPage: RunningState {
        var state = RunningState()
        state.now = now
        state.snapshot = running
        state.interval = DateInterval(start: now.addingTimeInterval(-24 * hour), end: now)
        state.bucket = .tenMinutes
        state.concurrency = points(in: state.interval, bucket: .tenMinutes).map {
            ConcurrencyPoint(start: $0.start, model: $0.model, agents: max(1, Int($0.costUSD * 6)))
        }
        return state
    }
}

private struct SampleCatalog: ModelCatalog {
    let models: [ModelInfo] = [
        ("claude-fable-5-2", 0, 8.0, 40.0, 0.2), ("claude-opus-5-6", 0, 4.0, 20.0, 0.2),
        ("claude-opus-5-5", 1, 4.0, 20.0, 0.2), ("claude-opus-5", 2, 5.0, 25.0, 0.5),
        ("claude-sonnet-5-6", 0, 2.0, 10.0, 0.1), ("claude-sonnet-5-5", 1, 2.0, 10.0, 0.1),
        ("claude-haiku-5-5", 0, 0.1, 0.5, 0.01), ("claude-haiku-4-5", 1, 1.0, 5.0, 0.1),
        ("gpt-6.3-astra", 0, 8.0, 40.0, 0.4), ("gpt-6.2-sol", 0, 2.0, 10.0, 0.1),
        ("gemini-4-carbon", 0, 4.0, 20.0, 0.2), ("gemini-4-neon", 0, 3.0, 15.0, 0.15),
        ("deepseek-flash", 0, 0.15, 0.6, 0.003),
    ].map { id, generation, input, output, read in
        ModelInfo(
            id: id, displayName: ModelID.displayName(id), family: ModelID.family(id), generation: generation,
            price: ModelPrice(
                base: PriceRates(
                    input: input, output: output, cacheWrite5m: input * 1.25, cacheWrite1h: input * 2, cacheRead: read))
        )
    }

    func price(for modelID: String) -> ModelPrice? { models.first { $0.id == modelID }?.price }

    func info(for modelID: String) -> ModelInfo {
        models.first { $0.id == modelID }
            ?? ModelInfo(
                id: modelID, displayName: ModelID.displayName(modelID), family: ModelID.family(modelID), generation: 2,
                price: nil)
    }
}
