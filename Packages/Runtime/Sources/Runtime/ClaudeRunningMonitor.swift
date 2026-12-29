import Contracts
import Foundation

/// 检测本机正在运行的 Claude Code 会话和子 Agent。
public actor ClaudeRunningMonitor: RunningMonitor {
    /// 超过这么久没有写入视为中断或停滞。
    static let activityWindow: TimeInterval = 15 * 60
    private static let untitled = "未命名会话"
    /// 桌面版给未命名会话的占位名。
    private static let placeholderName = "Local session"
    private static let waitingHints = ["wait", "permission", "input"]

    private struct Group {
        let main: RunningAgent
        let children: [RunningAgent]
    }

    private let sessions: SessionReader
    private let catalog: OfficialModelCatalog
    private let now: @Sendable () -> Date
    private var locator: ProjectLocator
    private var subagents = SubagentScanner()
    private var models = TranscriptModelReader()

    /// 创建；`claudeDirectory` 通常是 `~/.claude`。父进程是 `ownPID` 的会话是本应用自己发起的额度查询，会被忽略。
    public init(claudeDirectory: URL, ownPID: Int32 = getpid()) {
        self.init(
            claudeDirectory: claudeDirectory, ownPID: ownPID, inspector: SystemProcessInspector(), now: { Date() })
    }

    init(
        claudeDirectory: URL, ownPID: Int32, inspector: any ProcessInspecting,
        now: @escaping @Sendable () -> Date
    ) {
        sessions = SessionReader(
            directory: claudeDirectory.appendingPathComponent("sessions"), inspector: inspector, ownPID: ownPID)
        catalog = OfficialModelCatalog(
            claudeConfigFile: claudeDirectory.deletingLastPathComponent().appendingPathComponent(".claude.json"))
        locator = ProjectLocator(root: claudeDirectory.appendingPathComponent("projects"))
        self.now = now
    }

    /// 读取一次当前状态。
    public func snapshot() async -> RunningSnapshot {
        let time = now()
        let groups = sessions.liveSessions().map { group($0, now: time) }.sorted(by: Self.precedes)
        return RunningSnapshot(takenAt: time, agents: groups.flatMap { [$0.main] + $0.children })
    }

    private func group(_ session: SessionRecord, now: Date) -> Group {
        let directories = locator.directories(of: session.sessionID, now: now)
        let transcript =
            directories
            .map { $0.appendingPathComponent(session.sessionID).appendingPathExtension("jsonl") }
            .compactMap { url in FileStamp(url).map { (url: url, stamp: $0) } }
            .max { $0.stamp.modified < $1.stamp.modified }
        let model = transcript.flatMap { models.model(at: $0.url, stamp: $0.stamp) }
        let records = directories.flatMap {
            subagents.running(
                in: $0.appendingPathComponent(session.sessionID), now: now, window: Self.activityWindow)
        }
        let children = records.map { child($0, of: session, parentModel: model) }
            .sorted { ($0.lastActivity ?? .distantPast, $1.id) > ($1.lastActivity ?? .distantPast, $0.id) }
        let written = ([transcript?.stamp.modified] + records.map(\.stamp.modified)).compactMap { $0 }.max()
        let main = RunningAgent(
            id: session.sessionID, sessionID: session.sessionID,
            title: title(session.name), project: session.directory, model: model,
            status: status(session, written: written, now: now), startedAt: session.startedAt,
            lastActivity: written, pid: session.pid, entrypoint: session.entrypoint)
        return Group(main: main, children: children)
    }

    private func child(_ record: SubagentRecord, of session: SessionRecord, parentModel: String?) -> RunningAgent {
        let model =
            models.model(at: record.transcript, stamp: record.stamp)
            ?? declared(record.declaredModel, parentModel: parentModel)
        return RunningAgent(
            id: record.id, sessionID: session.sessionID, agentType: record.agentType,
            title: nonEmpty(record.description) ?? record.agentType, project: session.directory, model: model,
            status: .busy, startedAt: max(record.stamp.created, session.startedAt ?? .distantPast),
            lastActivity: record.stamp.modified,
            entrypoint: session.entrypoint)
    }

    /// 把 `meta.model`（别名、完整编号或 `inherit`）转成具体模型。
    private func declared(_ value: String?, parentModel: String?) -> String? {
        guard let value = nonEmpty(value) else {
            return nil
        }
        let id = ModelID.canonical(value)
        if id == "inherit" {
            return parentModel
        }
        if let family = ModelFamily(rawValue: id) {
            return catalog.latest(family)?.id
        }
        return ModelID.family(id) == .other ? nil : id
    }

    private func status(_ session: SessionRecord, written: Date?, now: Date) -> AgentStatus {
        let value = session.status.lowercased()
        if value == "idle" {
            return .idle
        }
        if Self.waitingHints.contains(where: value.contains) {
            return .waiting
        }
        guard value == "busy" else {
            return .busy
        }
        // 刚切换为 busy 还没写记录时，以状态变更时间为准。
        let latest = [written, session.statusUpdatedAt ?? session.startedAt].compactMap { $0 }.max()
        let stalled = latest.map { now.timeIntervalSince($0) > Self.activityWindow } ?? false
        return stalled ? .stalled : .busy
    }

    private func title(_ name: String?) -> String {
        guard let name = nonEmpty(name), !name.hasPrefix(Self.placeholderName) else { return Self.untitled }
        return name
    }

    private func nonEmpty(_ text: String?) -> String? {
        text.flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func precedes(_ lhs: Group, _ rhs: Group) -> Bool {
        let left = rank(lhs.main.status)
        let right = rank(rhs.main.status)
        if left != right {
            return left < right
        }
        let leftTime = lhs.main.lastActivity ?? .distantPast
        let rightTime = rhs.main.lastActivity ?? .distantPast
        return leftTime == rightTime ? lhs.main.id < rhs.main.id : leftTime > rightTime
    }

    private static func rank(_ status: AgentStatus) -> Int {
        switch status {
        case .busy: 0
        case .waiting: 1
        case .stalled: 2
        case .idle: 3
        }
    }
}
