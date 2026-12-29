import Contracts
import Foundation
import SQLiteKit
import Testing

@testable import Ingest

private func filled(_ box: Sandbox) async throws -> UsageStore {
    try box.write(
        [
            titleLine("agent-name", "agentName", "名字"), titleLine("custom-title", "customTitle", "旧"),
            titleLine("custom-title", "customTitle", "自定义"), titleLine("ai-title", "aiTitle", "自动"),
            assistant("m1", time: "2026-03-09T10:05:00.000Z"),
            assistant("m2", time: "2026-03-09T10:55:00.000Z", model: "claude-sonnet-5"),
        ], to: "p/a.jsonl")
    try box.write(
        [
            assistant("m3", time: "2026-03-09T10:20:00.000Z", agent: "x1", type: "worker", output: 500),
            assistant("m4", time: "2026-03-09T23:30:00.000Z", session: "bbbbbbbb-2222", cwd: "/work/beta"),
        ], to: "p/a/subagents/agent-x1.jsonl")
    let store = try box.store()
    _ = try await store.refresh { _ in }
    return store
}

@Test func intervalsAreHalfOpenAndFiltered() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    let store = try await filled(box)
    let range = DateInterval(start: utc("2026-03-09T10:05:00.000Z"), end: utc("2026-03-09T10:55:00.000Z"))
    #expect(try await store.totals(in: range, models: nil).requests == 2)
    #expect(try await store.totals(in: everything, models: ["claude-sonnet-5"]).requests == 1)
    #expect(try await store.totals(in: everything, models: []).requests == 0)
    #expect(try await store.totals(in: everything, models: nil).sessions == 2)
}

@Test func placeholderTitlesReadAsUntitled() {
    #expect(Labels.session(id: "abcdefgh-1", title: "Local session (from a project)") == "未命名会话 abcdefgh")
    #expect(Labels.session(id: "abcdefgh-1", title: "标题") == "标题")
}

@Test func bucketsFollowLocalTimeZone() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    _ = try await filled(box)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 5 * 3_600 + 45 * 60) ?? .current
    let queries = UsageQueries(database: try UsageSchema.open(at: box.databaseURL), calendar: calendar)
    let days = try queries.points(in: everything, bucket: .day, models: ["claude-opus-5-6"])
    #expect(days.map(\.start) == [utc("2026-03-08T18:15:00.000Z"), utc("2026-03-09T18:15:00.000Z")])
    #expect(days.map(\.requests) == [2, 1])
    let heat = try queries.heat(in: everything, models: nil)
    #expect(heat.map(\.id) == [115, 116, 205])
    let parallel = try queries.concurrency(in: everything, bucket: .day)
    #expect(parallel.map(\.agents) == [2, 1, 1])
}

@Test func breakdownsUseTitlesAndNames() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    let store = try await filled(box)
    let projects = try await store.breakdown(.project, in: everything, models: nil, limit: 10)
    #expect(projects.map(\.title) == ["alpha", "beta"])
    #expect(projects.first?.subtitle == "/work/alpha")
    #expect(projects.first?.costByModel.count == 2)
    let sessions = try await store.breakdown(.session, in: everything, models: nil, limit: 10)
    #expect(sessions.map(\.title) == ["自定义", "未命名会话 bbbbbbbb"])
    #expect(sessions.first?.subtitle == "alpha")
    let types = try await store.breakdown(.agentType, in: everything, models: nil, limit: 1)
    #expect(types.map(\.id) == ["worker"])
    let all = try await store.breakdown(.agentType, in: everything, models: nil, limit: 10)
    #expect(all.contains { $0.id == "main" && $0.title == "主对话" })
}

@Test func exportsEscapedCSV() async throws {
    let box = try Sandbox()
    defer { box.remove() }
    try box.write(
        [titleLine("custom-title", "customTitle", #"=1+1,\"x\""#), assistant("m1", model: "mystery")],
        to: "p/a.jsonl")
    let store = try box.store()
    _ = try await store.refresh { _ in }
    let url = box.root.appendingPathComponent("out.csv")
    #expect(try await store.exportCSV(in: everything, models: nil, to: url) == 1)
    #expect(try await store.exportCSV(in: everything, models: nil, to: url) == 1)
    let data = try Data(contentsOf: url)
    #expect(data.starts(with: [0xEF, 0xBB, 0xBF]))
    let text = String(decoding: data, as: UTF8.self)
    #expect(text.contains("时间,模型,项目,会话,Agent 类型"))
    #expect(text.contains(#""'=1+1,""x""""#))
    #expect(text.contains("主对话,100,10,0,0,0,\r\n"))
}
