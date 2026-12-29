import Foundation

/// 一个额度窗口，例如 5 小时窗口或每周窗口。
public struct QuotaWindow: Hashable, Codable, Sendable, Identifiable {
    /// 5 小时窗口的标识。
    public static let sessionID = "session"
    /// 每周全部模型窗口的标识。
    public static let weekID = "week"
    /// 5 小时窗口长度（秒）。
    public static let sessionDuration: TimeInterval = 5 * 3_600
    /// 每周窗口长度（秒）。
    public static let weekDuration: TimeInterval = 7 * 86_400

    /// 稳定标识。Claude 是 `session`、`week`，或按模型的 `week:fable`；其他家带前缀，例如 `gpt:week`、
    /// `gemini:session`、`gemini-3p:week`。不能包含 `|`。
    public var id: String
    /// 中文名称，例如「5 小时窗口」「本周 · 全部模型」「本周 · Fable」。
    public var title: String
    /// 已用百分比（0...100，可能超过 100）。
    public var usedPercent: Double
    /// 重置时间；窗口还没开始时为 nil。
    public var resetsAt: Date?
    /// 窗口长度（秒）。
    public var duration: TimeInterval
    /// 只统计某个系列时的系列；统计全部模型时为 nil。
    public var family: ModelFamily?

    /// 逐项创建。
    public init(
        id: String, title: String, usedPercent: Double, resetsAt: Date?, duration: TimeInterval,
        family: ModelFamily? = nil
    ) {
        self.id = id
        self.title = title
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
        self.duration = duration
        self.family = family
    }

    /// 窗口开始时间。
    public var startsAt: Date? { resetsAt?.addingTimeInterval(-duration) }
    /// 剩余百分比，最低为 0。
    public var remainingPercent: Double { max(0, 100 - usedPercent) }
}

/// 窗口属于哪一家、统计哪些模型；全部从标识推出，历史数据不需要改动。
extension QuotaWindow {
    /// 一份独立计算的额度。同一份里可以有 5 小时和每周两个窗口，互相限制。
    public enum Pool: String, CaseIterable, Sendable {
        case claude, gpt, gemini
        /// Antigravity 里的 Claude 和 GPT 模型。
        case geminiThirdParty = "gemini-3p"

        /// 属于哪一家。
        public var vendor: AIVendor {
            switch self {
            case .claude: .claude
            case .gpt: .gpt
            case .gemini, .geminiThirdParty: .gemini
            }
        }

        /// 拼出窗口标识；`period` 是 `session`、`week` 之类。
        public func windowID(_ period: String) -> String { self == .claude ? period : "\(rawValue):\(period)" }

        /// 按窗口长度（秒）拼出标识：5 小时是 `session`，7 天是 `week`，其他长度是 `<分钟>m`。
        public func windowID(duration: TimeInterval) -> String {
            switch duration {
            case QuotaWindow.weekDuration: windowID(QuotaWindow.weekID)
            case QuotaWindow.sessionDuration: windowID(QuotaWindow.sessionID)
            default: windowID("\(Int(duration / 60))m")
            }
        }
    }

    /// 所属的那一份额度。
    public var pool: Pool {
        Pool.allCases.first { $0 != .claude && id.hasPrefix("\($0.rawValue):") } ?? .claude
    }
    /// 所属的一家。
    public var vendor: AIVendor { pool.vendor }
    /// 是否是这一家的主窗口：每周总额度。
    public var isPrimary: Bool { id == vendor.primaryWindowID }
    /// 带上所属一家的名称，例如「GPT · 本周 · 全部模型」。
    public var fullTitle: String { "\(vendor.title) · \(title)" }

    /// 这个窗口是否统计某个模型；参数是规范化后的模型编号。
    public func covers(_ model: String) -> Bool {
        guard ModelID.vendor(model) == vendor, ModelID.isThirdParty(model) == (pool == .geminiThirdParty) else {
            return false
        }
        return family == nil || ModelID.family(model) == family
    }
}

extension AIVendor {
    /// 主窗口的标识；没有额度的几家为 nil。
    public var primaryWindowID: String? {
        switch self {
        case .claude: QuotaWindow.weekID
        case .gpt: QuotaWindow.Pool.gpt.windowID(QuotaWindow.weekID)
        case .gemini: QuotaWindow.Pool.gemini.windowID(QuotaWindow.weekID)
        case .deepseek, .local: nil
        }
    }
}

/// 某一时刻的全部额度窗口。
public struct QuotaSnapshot: Hashable, Codable, Sendable {
    /// 读取时间。
    public var takenAt: Date
    /// 各窗口，按官方给出的顺序。
    public var windows: [QuotaWindow]
    /// 付费套餐是否已经没了、只剩免费档；nil 表示没有判断依据，例如旧版本存下的读数。
    public var lacksPaidPlan: Bool?

    /// 逐项创建。
    public init(takenAt: Date, windows: [QuotaWindow], lacksPaidPlan: Bool? = nil) {
        self.takenAt = takenAt
        self.windows = windows
        self.lacksPaidPlan = lacksPaidPlan
    }
}

/// 走势图上的一个额度采样点。
public struct QuotaSample: Hashable, Codable, Sendable, Identifiable {
    /// 数据来源。
    public enum Source: String, Codable, Sendable {
        /// 官方返回的百分比。
        case official
        /// 用本机记录按比例推算，界面必须标明「估算」。
        case estimated
    }

    /// 所属窗口标识。
    public var windowID: String
    /// 采样时间。
    public var at: Date
    /// 已用百分比。
    public var usedPercent: Double
    /// 采样时窗口的重置时间；两个相邻采样的重置时间不同，说明中间发生过重置。
    public var resetsAt: Date?
    /// 数据来源。
    public var source: Source
    /// 标识。
    public var id: String { "\(windowID)|\(at.timeIntervalSince1970)|\(source.rawValue)" }

    /// 逐项创建。
    public init(windowID: String, at: Date, usedPercent: Double, resetsAt: Date?, source: Source) {
        self.windowID = windowID
        self.at = at
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
        self.source = source
    }
}

/// 一个已经结束的周期。
public struct FinishedCycle: Hashable, Codable, Sendable {
    private static let resetJitter: TimeInterval = 300

    /// 重置时间。
    public var resetsAt: Date
    /// 重置前用到的百分比。
    public var percent: Double

    /// 逐项创建。
    public init(resetsAt: Date, percent: Double) {
        self.resetsAt = resetsAt
        self.percent = percent
    }

    /// 从采样里整理出已经结束的周期，按时间升序。官方可能提前重置：后面出现了新的周期，就算旧的已经结束。
    /// - Parameters:
    ///   - samples: 同一窗口的采样，按时间升序。
    ///   - now: 当前时间。
    public static func all(in samples: [QuotaSample], now: Date) -> [FinishedCycle] {
        var result: [FinishedCycle] = []
        var current: (reset: Date, percent: Double)?
        func finish(at end: Date) {
            if let current { result.append(FinishedCycle(resetsAt: min(current.reset, end), percent: current.percent)) }
        }
        for sample in samples {
            guard let reset = sample.resetsAt else { continue }
            if let known = current, abs(known.reset.timeIntervalSince(reset)) <= resetJitter {
                current?.percent = max(known.percent, sample.usedPercent)
            } else {
                finish(at: sample.at)
                current = (reset, sample.usedPercent)
            }
        }
        if let current, current.reset <= now { finish(at: now) }
        return result
    }
}

/// 额度松紧程度。
public enum QuotaLevel: Int, Codable, Sendable, Comparable {
    /// 充足。
    case comfortable
    /// 偏紧。
    case tight
    /// 预计提前用完，或已经接近上限。
    case critical
    /// 已用完。
    case exhausted

    /// 按严重程度比较。
    public static func < (lhs: QuotaLevel, rhs: QuotaLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// 对一个窗口的预测。
public struct QuotaForecast: Hashable, Codable, Sendable {
    /// 窗口标识。
    public var windowID: String
    /// 松紧程度。
    public var level: QuotaLevel
    /// 近期消耗速度（百分点/小时）；数据不足时为 nil。
    public var percentPerHour: Double?
    /// 照此速度，重置时的已用百分比；数据不足时为 nil。
    public var projectedPercentAtReset: Double?
    /// 预计用完的时间；重置前用不完时为 nil。
    public var exhaustsAt: Date?
    /// 如果匀速使用，此刻应该用到的百分比；没有重置时间时为 nil。
    public var evenPacePercent: Double?

    /// 逐项创建。
    public init(
        windowID: String, level: QuotaLevel, percentPerHour: Double?, projectedPercentAtReset: Double?,
        exhaustsAt: Date?, evenPacePercent: Double?
    ) {
        self.windowID = windowID
        self.level = level
        self.percentPerHour = percentPerHour
        self.projectedPercentAtReset = projectedPercentAtReset
        self.exhaustsAt = exhaustsAt
        self.evenPacePercent = evenPacePercent
    }
}

/// 读取当前额度。
public protocol QuotaProvider: Sendable {
    /// 读取一次；失败时抛出 ``UserFacingError``。
    func fetch() async throws -> QuotaSnapshot
}

/// 保存和查询额度历史。
public protocol QuotaHistoryStore: Sendable {
    /// 追加一家的一次官方读数。
    func append(_ snapshot: QuotaSnapshot, for vendor: AIVendor) async throws
    /// 查询某个窗口在时间段内的采样，按时间升序。
    func samples(windowID: String, in interval: DateInterval) async throws -> [QuotaSample]
    /// 某一家最近一次读数。
    func latest(for vendor: AIVendor) async throws -> QuotaSnapshot?
}

/// 需要提醒用户的事件。
public struct QuotaAlert: Hashable, Sendable, Identifiable {
    /// 提醒类型。
    public enum Kind: Hashable, Sendable {
        /// 已用百分比达到阈值。
        case threshold(Int)
        /// 预计在重置前用完。
        case willExhaust
        /// 窗口已重置。
        case reset
        /// 快重置了，照现在的速度还会剩下很多。
        case leftover
    }

    /// 窗口标识。
    public var windowID: String
    /// 类型。
    public var kind: Kind
    /// 通知标题。
    public var title: String
    /// 通知正文。
    public var body: String
    /// 去重标识：同一窗口周期、同一类型只提醒一次。
    public var id: String

    /// 逐项创建。
    public init(windowID: String, kind: Kind, title: String, body: String, id: String) {
        self.windowID = windowID
        self.kind = kind
        self.title = title
        self.body = body
        self.id = id
    }
}
