import Contracts
import DesignKit
import Foundation

/// 「运行中」页顶部的统计。
struct RunningSummary: Equatable {
    var models: Int
    var busySessions: Int
    var busySubagents: Int
    var waiting: Int
    var stalled: Int

    var busy: Int { busySessions + busySubagents }

    init(snapshot: RunningSnapshot) {
        models = snapshot.busyByModel.count
        busySessions = snapshot.busy.filter(\.isMain).count
        busySubagents = snapshot.busy.count - busySessions
        waiting = snapshot.agents.filter { $0.status == .waiting }.count
        stalled = snapshot.agents.filter { $0.status == .stalled }.count
    }
}

/// 某个模型正在处理的任务。
struct ModelActivity: Identifiable, Equatable {
    static let maxDots = 20

    var info: ModelInfo
    var tasks: [RunningAgent]

    var id: String { info.id }
    var dots: [RunningAgent] { Array(tasks.prefix(Self.maxDots)) }
    var overflow: Int { max(0, tasks.count - Self.maxDots) }

    /// 按模型分组，数量多的在前。
    static func build(snapshot: RunningSnapshot, catalog: any ModelCatalog) -> [ModelActivity] {
        let known = snapshot.busy.compactMap { agent in agent.model.map { (model: $0, agent: agent) } }
        return Dictionary(grouping: known, by: \.model)
            .map { ModelActivity(info: catalog.info(for: $0.key), tasks: $0.value.map(\.agent)) }
            .sorted {
                $0.tasks.count != $1.tasks.count
                    ? $0.tasks.count > $1.tasks.count : ModelOrder.precedes($0.info, $1.info)
            }
    }
}

/// 一个会话和它的子 Agent。
struct SessionGroup: Identifiable, Equatable {
    static let visibleSubagents = 6

    var main: RunningAgent
    var subagents: [RunningAgent]

    var id: String { main.sessionID }

    /// 主会话和子 Agent 全部空闲。
    var isIdle: Bool { main.status == .idle && subagents.allSatisfy { $0.status == .idle } }

    func shownSubagents(expanded: Bool) -> [RunningAgent] {
        expanded ? subagents : Array(subagents.prefix(Self.visibleSubagents))
    }

    var hiddenCount: Int { max(0, subagents.count - Self.visibleSubagents) }

    private var priority: Int {
        if isIdle { return 3 }
        let statuses = ([main] + subagents).map(\.status)
        if statuses.contains(.waiting) { return 0 }
        return statuses.contains(.busy) ? 1 : 2
    }

    /// 按会话分组；顺序为等你处理、工作中、很久没有输出、空闲，同类保持原顺序。
    static func build(_ agents: [RunningAgent]) -> [SessionGroup] {
        var order: [String] = []
        var members: [String: [RunningAgent]] = [:]
        for agent in agents {
            if members[agent.sessionID] == nil { order.append(agent.sessionID) }
            members[agent.sessionID, default: []].append(agent)
        }
        let groups = order.compactMap { id -> SessionGroup? in
            let all = members[id] ?? []
            guard let main = all.first(where: \.isMain) ?? all.first else { return nil }
            return SessionGroup(main: main, subagents: all.filter { $0.id != main.id })
        }
        return groups.enumerated()
            .sorted { ($0.element.priority, $0.offset) < ($1.element.priority, $1.offset) }
            .map(\.element)
    }
}

/// 并行走势中堆叠柱的一段。
struct ConcurrencySegment: Identifiable, Equatable {
    var start: Date
    var info: ModelInfo
    var low: Int
    var high: Int

    var id: String { "\(start.timeIntervalSince1970)|\(info.id)" }
}

/// 并行走势的计算结果。
struct ConcurrencySeries: Equatable {
    var segments: [ConcurrencySegment] = []
    var models: [ModelInfo] = []
    var totals: [Date: Int] = [:]
    var peak: (count: Int, at: Date)? {
        totals.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }
            .map { (count: $0.value, at: $0.key) }
    }

    static func == (lhs: ConcurrencySeries, rhs: ConcurrencySeries) -> Bool {
        lhs.segments == rhs.segments && lhs.models == rhs.models && lhs.totals == rhs.totals
    }

    init(points: [ConcurrencyPoint], interval: DateInterval, bucket: TimeBucket, catalog: any ModelCatalog) {
        let inside = points.filter {
            $0.agents > 0 && $0.start < interval.end && $0.start.addingTimeInterval(bucket.seconds) > interval.start
        }
        models = Set(inside.map(\.model)).map { catalog.info(for: $0) }.sorted(by: ModelOrder.precedes)
        let rank = Dictionary(uniqueKeysWithValues: models.enumerated().map { ($0.element.id, $0.offset) })
        for (start, group) in Dictionary(grouping: inside, by: \.start).sorted(by: { $0.key < $1.key }) {
            var height = 0
            for point in group.sorted(by: { rank[$0.model, default: 0] < rank[$1.model, default: 0] }) {
                segments.append(
                    ConcurrencySegment(
                        start: start, info: catalog.info(for: point.model), low: height, high: height + point.agents))
                height += point.agents
            }
            totals[start] = height
        }
    }

    /// 横轴刻度：每 4 小时一个整点；太靠右端的不标，避免文字被截断。
    static func axisDates(in interval: DateInterval, calendar: Calendar = .current) -> [Date] {
        let limit = interval.end.addingTimeInterval(-interval.duration * axisEndMargin)
        let day = calendar.startOfDay(for: interval.start)
        return stride(from: 0, through: interval.duration + 86_400, by: axisStep)
            .map { day.addingTimeInterval($0) }
            .filter { $0 >= interval.start && $0 <= limit }
    }

    private static let axisStep: TimeInterval = 4 * 3_600
    private static let axisEndMargin = 0.05

    /// 某个时间段里各模型的数量，按固定顺序。
    func segments(at start: Date) -> [ConcurrencySegment] { segments.filter { $0.start == start } }
}

extension AgentStatus {
    var title: String {
        switch self {
        case .busy: "工作中"
        case .waiting: "等你处理"
        case .stalled: "很久没有输出"
        case .idle: "空闲"
        }
    }

    var symbol: String {
        switch self {
        case .busy: "play.circle.fill"
        case .waiting: "hand.raised.circle.fill"
        case .stalled: "exclamationmark.triangle.fill"
        case .idle: "pause.circle"
        }
    }
}
