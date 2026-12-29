import Contracts
import Foundation
import Testing

@testable import Runtime

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let started = now.addingTimeInterval(-3600)
private let ownPID: Int32 = 999

private struct Fixture {
    let temp: TempDirectory
    var processes: [Int32: ProcessSnapshot] = [:]

    init() throws {
        temp = try TempDirectory()
    }

    mutating func session(
        _ pid: Int32, _ status: String, parent: Int32 = 1, processStart: Date = started, name: String? = nil
    ) throws {
        let nameField = name.map { ",\"name\":\"\($0)\"" } ?? ""
        let millis = Int(started.timeIntervalSince1970 * 1000)
        try temp.write(
            ".claude/sessions/\(pid).json",
            "{\"pid\":\(pid),\"sessionId\":\"s\(pid)\",\"cwd\":\"/p\",\"startedAt\":\(millis),"
                + "\"statusUpdatedAt\":\(millis),\"status\":\"\(status)\"\(nameField)}")
        processes[pid] = ProcessSnapshot(startedAt: processStart, parentPID: parent)
    }

    func transcript(_ path: String, _ lines: [String], age: TimeInterval) throws {
        try temp.write(
            ".claude/projects/proj/\(path)", lines.joined(separator: "\n") + "\n",
            modified: now.addingTimeInterval(-age))
    }

    func agent(_ session: String, _ id: String, meta: String, lines: [String] = [], age: TimeInterval = 10) throws {
        try transcript("\(session)/subagents/agent-\(id).jsonl", lines, age: age)
        try temp.write(".claude/projects/proj/\(session)/subagents/agent-\(id).meta.json", meta)
    }

    func monitor() -> ClaudeRunningMonitor {
        ClaudeRunningMonitor(
            claudeDirectory: temp.url.appendingPathComponent(".claude"), ownPID: ownPID,
            inspector: FakeInspector(processes: processes), now: { now })
    }
}

private func assistant(_ model: String) -> String {
    "{\"type\":\"assistant\",\"message\":{\"model\":\"\(model)\"}}"
}

private func request(_ model: String) -> String {
    "{\"type\":\"api-request\",\"params\":{\"model\":\"\(model)\"}}"
}

@Test func filtersDeadReusedAndOwnSessions() async throws {
    var fixture = try Fixture()
    try fixture.session(1, "idle")
    try fixture.session(2, "idle")
    fixture.processes[2] = nil
    try fixture.session(3, "idle", processStart: started.addingTimeInterval(60))
    try fixture.session(4, "idle", parent: ownPID)
    try fixture.temp.write(".claude/sessions/1.abc.key", "secret")
    let agents = await fixture.monitor().snapshot().agents
    #expect(agents.map(\.id) == ["s1"])
    #expect(agents.first?.title == "未命名会话")
    #expect(agents.first?.model == nil)
}

@Test func statusesAndOrder() async throws {
    var fixture = try Fixture()
    try fixture.session(1, "idle")
    try fixture.session(2, "busy")
    try fixture.session(3, "waiting_for_permission")
    try fixture.session(4, "busy")
    try fixture.session(5, "compacting")
    try fixture.session(6, "busy")
    try fixture.transcript("s4.jsonl", [assistant("claude-opus-5-6")], age: 5)
    try fixture.transcript("s2.jsonl", [assistant("claude-opus-5-6")], age: 3600)
    try fixture.transcript("s6.jsonl", [], age: 3600)
    try fixture.agent("s6", "a", meta: "{\"agentType\":\"worker\"}")
    let agents = await fixture.monitor().snapshot().agents
    let main = agents.filter(\.isMain)
    #expect(main.map(\.id) == ["s4", "s6", "s5", "s3", "s2", "s1"])
    #expect(main.map(\.status) == [.busy, .busy, .busy, .waiting, .stalled, .idle])
    #expect(agents[2].id == "a")
}

@Test func subagentFilteringAndModels() async throws {
    var fixture = try Fixture()
    try fixture.session(1, "busy", name: "任务")
    try fixture.transcript(
        "s1.jsonl", [request("claude-opus-5-5"), assistant("claude-opus-5-6[1m]"), assistant("<synthetic>")], age: 1)
    try fixture.agent("s1", "alias", meta: "{\"agentType\":\"worker\",\"model\":\"sonnet\",\"description\":\"d\"}")
    try fixture.agent("s1", "inherit", meta: "{\"agentType\":\"scout\",\"model\":\"inherit\"}", age: 20)
    try fixture.agent(
        "s1", "newer", meta: "{\"agentType\":\"worker\",\"model\":\"opus\"}",
        lines: [assistant("claude-opus-5-6"), request("claude-haiku-5-5-20260101")], age: 30)
    try fixture.agent("s1", "done", meta: "{\"agentType\":\"worker\",\"finished\":true}")
    try fixture.agent("s1", "stopped", meta: "{\"agentType\":\"worker\",\"stoppedByUser\":true}")
    try fixture.agent("s1", "old", meta: "{\"agentType\":\"worker\"}", age: 1000)
    let snapshot = await fixture.monitor().snapshot()
    let agents = snapshot.agents
    #expect(agents.map(\.id) == ["s1", "alias", "inherit", "newer"])
    #expect(
        agents.map(\.model) == [
            "claude-opus-5-6", "claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5",
        ])
    #expect(agents.map(\.title) == ["任务", "d", "scout", "worker"])
    #expect(agents.allSatisfy { $0.startedAt != nil })
    #expect(snapshot.busy.count == 4)
}

@Test func readsLargeAndGrowingTranscripts() async throws {
    var fixture = try Fixture()
    try fixture.session(1, "busy")
    let filler = "{\"type\":\"user\",\"x\":\"\(String(repeating: "a", count: 700_000))\"}"
    try fixture.transcript("s1.jsonl", [assistant("claude-opus-5-6"), filler], age: 30)
    let monitor = fixture.monitor()
    #expect(await monitor.snapshot().agents.first?.model == "claude-opus-5-6")
    try fixture.transcript("s1.jsonl", [assistant("claude-opus-5-6"), filler, filler], age: 20)
    #expect(await monitor.snapshot().agents.first?.model == "claude-opus-5-6")
    try fixture.transcript(
        "s1.jsonl", [assistant("claude-opus-5-6"), filler, filler, request("claude-sonnet-5-6")], age: 10)
    #expect(await monitor.snapshot().agents.first?.model == "claude-sonnet-5-6")
}

@Test func placeholderNameReadsAsUntitled() async throws {
    var fixture = try Fixture()
    try fixture.session(1, "idle", name: "Local session (from a project)")
    #expect(await fixture.monitor().snapshot().agents.first?.title == "未命名会话")
}

@Test func parsesProcStart() {
    let date = SessionReader.parseProcStart("Sat Dec  5 00:53:45 2026")
    #expect(date?.timeIntervalSince1970 == 1_796_432_025)
}

@Test func inspectsOwnProcess() {
    #expect(SystemProcessInspector().process(getpid())?.parentPID == getppid())
}
