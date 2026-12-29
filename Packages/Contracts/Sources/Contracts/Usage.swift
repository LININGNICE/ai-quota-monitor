import Foundation

/// 一次请求（或一组请求合计）的 token 计数。
public struct TokenCounts: Hashable, Codable, Sendable {
    /// 未命中缓存的输入 token。
    public var input: Int
    /// 输出 token。
    public var output: Int
    /// 从缓存读取的 token。
    public var cacheRead: Int
    /// 写入 5 分钟缓存的 token。
    public var cacheWrite5m: Int
    /// 写入 1 小时缓存的 token。
    public var cacheWrite1h: Int

    /// 创建计数，未给出的项为 0。
    public init(input: Int = 0, output: Int = 0, cacheRead: Int = 0, cacheWrite5m: Int = 0, cacheWrite1h: Int = 0) {
        self.input = input
        self.output = output
        self.cacheRead = cacheRead
        self.cacheWrite5m = cacheWrite5m
        self.cacheWrite1h = cacheWrite1h
    }

    /// 全 0 计数。
    public static let zero = TokenCounts()
    /// 两种缓存写入之和。
    public var cacheWrite: Int { cacheWrite5m + cacheWrite1h }
    /// 提示词长度：未缓存输入 + 缓存读 + 缓存写。
    public var prompt: Int { input + cacheRead + cacheWrite }
    /// 全部 token。
    public var total: Int { prompt + output }
    /// 缓存命中率（0...1）；没有输入时为 nil。
    public var cacheHitRate: Double? { prompt > 0 ? Double(cacheRead) / Double(prompt) : nil }

    /// 逐项相加。
    public static func + (lhs: TokenCounts, rhs: TokenCounts) -> TokenCounts {
        TokenCounts(
            input: lhs.input + rhs.input, output: lhs.output + rhs.output, cacheRead: lhs.cacheRead + rhs.cacheRead,
            cacheWrite5m: lhs.cacheWrite5m + rhs.cacheWrite5m, cacheWrite1h: lhs.cacheWrite1h + rhs.cacheWrite1h)
    }

    /// 逐项累加。
    public static func += (lhs: inout TokenCounts, rhs: TokenCounts) { lhs = lhs + rhs }
}

/// 从本机记录解析出的一次模型请求（已按请求去重）。
public struct UsageEvent: Hashable, Sendable {
    /// API 返回的消息编号。
    public var messageID: String
    /// 请求编号；旧记录可能没有，用空字符串表示。
    public var requestID: String
    /// 请求时间。
    public var timestamp: Date
    /// 规范化后的模型编号，见 ``ModelID/canonical(_:)``。
    public var model: String
    /// 所属会话编号。
    public var sessionID: String
    /// 项目目录（记录里的 cwd）。
    public var project: String
    /// 子 Agent 编号；主会话为 nil。
    public var agentID: String?
    /// 子 Agent 类型，例如 worker；主会话为 nil。
    public var agentType: String?
    /// token 计数。
    public var tokens: TokenCounts
    /// 是否快速模式。
    public var isFast: Bool

    /// 逐项创建。
    public init(
        messageID: String, requestID: String, timestamp: Date, model: String, sessionID: String, project: String,
        agentID: String? = nil, agentType: String? = nil, tokens: TokenCounts, isFast: Bool = false
    ) {
        self.messageID = messageID
        self.requestID = requestID
        self.timestamp = timestamp
        self.model = model
        self.sessionID = sessionID
        self.project = project
        self.agentID = agentID
        self.agentType = agentType
        self.tokens = tokens
        self.isFast = isFast
    }
}

/// 统计的时间粒度，全部按本地时区对齐。
public enum TimeBucket: String, CaseIterable, Codable, Sendable {
    case tenMinutes, hour, sixHours, day

    /// 名义长度（秒）；遇到夏令时切换日，实际长度可能不同。
    public var seconds: TimeInterval {
        switch self {
        case .tenMinutes: 600
        case .hour: 3_600
        case .sixHours: 21_600
        case .day: 86_400
        }
    }

    /// 返回某个时刻所在时间段的起点。
    public func start(of date: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: date)
        guard self != .day else { return day }
        let index = (date.timeIntervalSince(day) / seconds).rounded(.down)
        return day.addingTimeInterval(index * seconds)
    }
}

/// 页面上可选的时间范围。
public enum UsageRange: String, CaseIterable, Codable, Sendable, Identifiable {
    case today, last24Hours, last7Days, last30Days, all

    /// 标识。
    public var id: String { rawValue }
    /// 中文名称。
    public var title: String {
        switch self {
        case .today: "今天"
        case .last24Hours: "24 小时"
        case .last7Days: "7 天"
        case .last30Days: "30 天"
        case .all: "全部"
        }
    }

    /// 该范围默认使用的统计粒度。
    public var bucket: TimeBucket {
        switch self {
        case .today, .last24Hours: .hour
        case .last7Days: .sixHours
        case .last30Days, .all: .day
        }
    }

    /// 计算具体时间段；`earliest` 是最早一条记录的时间，只有「全部」会用到。
    public func interval(now: Date, earliest: Date?, calendar: Calendar = .current) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let start: Date
        switch self {
        case .today: start = today
        case .last24Hours: start = TimeBucket.hour.start(of: now.addingTimeInterval(-86_400), calendar: calendar)
        case .last7Days: start = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        case .last30Days: start = calendar.date(byAdding: .day, value: -29, to: today) ?? today
        case .all: start = earliest.map { calendar.startOfDay(for: $0) } ?? today
        }
        return DateInterval(start: min(start, now), end: now)
    }
}

/// 图表与排行使用的度量。
public enum UsageMetric: String, CaseIterable, Codable, Sendable, Identifiable {
    case cost, tokens, requests

    /// 标识。
    public var id: String { rawValue }
    /// 中文名称。
    public var title: String {
        switch self {
        case .cost: "等价费用"
        case .tokens: "Token"
        case .requests: "请求数"
        }
    }
}

/// 某个时间段内、某个模型的用量。
public struct UsagePoint: Hashable, Sendable, Identifiable {
    /// 时间段起点。
    public var start: Date
    /// 模型编号。
    public var model: String
    /// token 合计。
    public var tokens: TokenCounts
    /// 按 API 价格折算的费用（美元）。
    public var costUSD: Double
    /// 请求数。
    public var requests: Int

    /// 标识：时间段加模型。
    public var id: String { "\(start.timeIntervalSince1970)|\(model)" }

    /// 逐项创建。
    public init(start: Date, model: String, tokens: TokenCounts, costUSD: Double, requests: Int) {
        self.start = start
        self.model = model
        self.tokens = tokens
        self.costUSD = costUSD
        self.requests = requests
    }

    /// 取出指定度量的数值。
    public func value(_ metric: UsageMetric) -> Double {
        switch metric {
        case .cost: costUSD
        case .tokens: Double(tokens.total)
        case .requests: Double(requests)
        }
    }
}

/// 一段时间的合计。
public struct UsageTotals: Hashable, Sendable {
    /// token 合计。
    public var tokens: TokenCounts
    /// 折算费用（美元），不含未知价格的请求。
    public var costUSD: Double
    /// 请求数。
    public var requests: Int
    /// 查不到价格、没有计入费用的请求数。
    public var unpricedRequests: Int
    /// 涉及的会话数。
    public var sessions: Int
    /// 用了缓存比不用缓存省下的费用（美元）。
    public var cacheSavingsUSD: Double

    /// 逐项创建。
    public init(
        tokens: TokenCounts = .zero, costUSD: Double = 0, requests: Int = 0, unpricedRequests: Int = 0,
        sessions: Int = 0, cacheSavingsUSD: Double = 0
    ) {
        self.tokens = tokens
        self.costUSD = costUSD
        self.requests = requests
        self.unpricedRequests = unpricedRequests
        self.sessions = sessions
        self.cacheSavingsUSD = cacheSavingsUSD
    }
}

/// 单个模型在一段时间内的用量。
public struct ModelUsage: Hashable, Sendable, Identifiable {
    /// 模型编号。
    public var model: String
    /// 合计。
    public var totals: UsageTotals
    /// 最近一次使用时间。
    public var lastUsed: Date
    /// 标识。
    public var id: String { model }

    /// 逐项创建。
    public init(model: String, totals: UsageTotals, lastUsed: Date) {
        self.model = model
        self.totals = totals
        self.lastUsed = lastUsed
    }
}

/// 排行的维度。
public enum BreakdownDimension: String, CaseIterable, Codable, Sendable, Identifiable {
    case project, session, agentType

    /// 标识。
    public var id: String { rawValue }
    /// 中文名称。
    public var title: String {
        switch self {
        case .project: "项目"
        case .session: "会话"
        case .agentType: "Agent 类型"
        }
    }
}

/// 排行中的一行。
public struct BreakdownRow: Hashable, Sendable, Identifiable {
    /// 项目路径、会话编号或 Agent 类型。
    public var id: String
    /// 显示名：项目目录名、会话标题或 Agent 类型；主会话显示「主对话」。
    public var title: String
    /// 补充说明：完整路径或所属项目。
    public var subtitle: String?
    /// 合计。
    public var totals: UsageTotals
    /// 各模型的折算费用。
    public var costByModel: [String: Double]
    /// 最近活动时间。
    public var lastUsed: Date

    /// 逐项创建。
    public init(
        id: String, title: String, subtitle: String? = nil, totals: UsageTotals, costByModel: [String: Double],
        lastUsed: Date
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.totals = totals
        self.costByModel = costByModel
        self.lastUsed = lastUsed
    }
}

/// 一周内某个小时的用量，用于热力图。
public struct HeatCell: Hashable, Sendable, Identifiable {
    /// 星期：1 为周一，7 为周日。
    public var weekday: Int
    /// 小时：0...23，本地时间。
    public var hour: Int
    /// 合计。
    public var totals: UsageTotals
    /// 标识。
    public var id: Int { weekday * 100 + hour }

    /// 逐项创建。
    public init(weekday: Int, hour: Int, totals: UsageTotals) {
        self.weekday = weekday
        self.hour = hour
        self.totals = totals
    }
}

/// 某个时间段内，同一模型有多少个不同的会话或子 Agent 发出过请求。
public struct ConcurrencyPoint: Hashable, Sendable, Identifiable {
    /// 时间段起点。
    public var start: Date
    /// 模型编号。
    public var model: String
    /// 去重后的会话与子 Agent 数量。
    public var agents: Int
    /// 标识。
    public var id: String { "\(start.timeIntervalSince1970)|\(model)" }

    /// 逐项创建。
    public init(start: Date, model: String, agents: Int) {
        self.start = start
        self.model = model
        self.agents = agents
    }
}

/// 建立索引的进度。
public struct IngestProgress: Hashable, Sendable {
    /// 已处理文件数。
    public var filesDone: Int
    /// 需要处理的文件数。
    public var filesTotal: Int
    /// 已处理字节数。
    public var bytesDone: Int64
    /// 需要处理的字节数。
    public var bytesTotal: Int64

    /// 逐项创建。
    public init(filesDone: Int, filesTotal: Int, bytesDone: Int64, bytesTotal: Int64) {
        self.filesDone = filesDone
        self.filesTotal = filesTotal
        self.bytesDone = bytesDone
        self.bytesTotal = bytesTotal
    }

    /// 完成比例（0...1）。
    public var fraction: Double { bytesTotal > 0 ? min(1, Double(bytesDone) / Double(bytesTotal)) : 1 }
}

/// 一次增量读取的结果。
public struct IngestSummary: Hashable, Sendable {
    /// 本次读取的文件数。
    public var filesRead: Int
    /// 本次新增或更新的请求数。
    public var eventsWritten: Int
    /// 耗时（秒）。
    public var duration: TimeInterval
    /// 本次有新用量的几家。
    public var vendors: Set<AIVendor>

    /// 逐项创建。
    public init(filesRead: Int, eventsWritten: Int, duration: TimeInterval, vendors: Set<AIVendor> = []) {
        self.filesRead = filesRead
        self.eventsWritten = eventsWritten
        self.duration = duration
        self.vendors = vendors
    }
}
