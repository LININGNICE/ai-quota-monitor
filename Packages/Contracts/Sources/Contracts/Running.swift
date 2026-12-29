import Foundation

/// 会话或子 Agent 的状态。
public enum AgentStatus: String, Codable, Sendable {
    /// 正在工作。
    case busy
    /// 等待用户处理。
    case waiting
    /// 进程在，但没有任务。
    case idle
    /// 标记为工作中，但很久没有新输出。
    case stalled
}

/// 一个正在运行的会话或子 Agent。
public struct RunningAgent: Hashable, Sendable, Identifiable {
    /// 会话编号或子 Agent 编号。
    public var id: String
    /// 所属会话编号；主会话时等于 `id`。
    public var sessionID: String
    /// 子 Agent 类型，例如 worker；主会话为 nil。
    public var agentType: String?
    /// 会话名称，或子 Agent 的任务描述。
    public var title: String
    /// 项目目录。
    public var project: String
    /// 最近一次请求使用的模型（规范化编号）；还没有请求时为 nil。
    public var model: String?
    /// 状态。
    public var status: AgentStatus
    /// 开始时间。
    public var startedAt: Date?
    /// 最近一次写入记录的时间。
    public var lastActivity: Date?
    /// 进程号；子 Agent 与所属会话共用进程，为 nil。
    public var pid: Int32?
    /// 启动来源，例如 `claude-desktop`、`cli`。
    public var entrypoint: String?

    /// 是否主会话。
    public var isMain: Bool { agentType == nil }

    /// 逐项创建。
    public init(
        id: String, sessionID: String, agentType: String? = nil, title: String, project: String, model: String?,
        status: AgentStatus, startedAt: Date? = nil, lastActivity: Date? = nil, pid: Int32? = nil,
        entrypoint: String? = nil
    ) {
        self.id = id
        self.sessionID = sessionID
        self.agentType = agentType
        self.title = title
        self.project = project
        self.model = model
        self.status = status
        self.startedAt = startedAt
        self.lastActivity = lastActivity
        self.pid = pid
        self.entrypoint = entrypoint
    }
}

/// 某一时刻的运行情况。
public struct RunningSnapshot: Hashable, Sendable {
    /// 读取时间。
    public var takenAt: Date
    /// 全部会话和子 Agent；子 Agent 紧跟在所属会话后面。
    public var agents: [RunningAgent]

    /// 逐项创建。
    public init(takenAt: Date, agents: [RunningAgent]) {
        self.takenAt = takenAt
        self.agents = agents
    }

    /// 正在工作的会话和子 Agent。
    public var busy: [RunningAgent] { agents.filter { $0.status == .busy } }

    /// 每个模型正在工作的数量；还不知道模型的不计入。
    public var busyByModel: [String: Int] {
        busy.reduce(into: [:]) { counts, agent in
            if let model = agent.model { counts[model, default: 0] += 1 }
        }
    }

    /// 正在工作、但还没有输出，所以不知道用哪个模型的数量。
    public var unidentified: Int { busy.filter { $0.model == nil }.count }
}

/// 检测正在运行的会话和子 Agent。
public protocol RunningMonitor: Sendable {
    /// 读取一次当前状态。
    func snapshot() async -> RunningSnapshot
}
