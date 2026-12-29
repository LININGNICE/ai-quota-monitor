import Contracts
import Foundation
import Testing

@testable import Quota

private let success = #"echo '{"is_error":false,"result":"Current session: 7% used"}'"#

private func provider(_ body: String, timeout: TimeInterval = 20) throws -> ClaudeCLIQuotaProvider {
    let url = try temporaryDirectory().appendingPathComponent("claude")
    try script(body, at: url)
    return ClaudeCLIQuotaProvider(executable: url, timeout: timeout)
}

private func failure(_ body: String, timeout: TimeInterval = 20) async throws -> UserFacingError? {
    do {
        _ = try await provider(body, timeout: timeout).fetch()
        return nil
    } catch let error as UserFacingError {
        return error
    }
}

@Test func fetchesFromScript() async throws {
    let check = #"[ "$1 $2" = "-p /usage" ] && [ -z "$CLAUDECODE" ] && [ "$LANG" = en_US.UTF-8 ] || exit 9"#
    let snapshot = try await provider("\(check)\ncat\n\(success)").fetch()
    #expect(snapshot.windows.map(\.usedPercent) == [7])
}

@Test func filtersEnvironment() {
    let source = ["HOME": "/h", "CLAUDECODE": "1", "ANTHROPIC_API_KEY": "x", "CLAUDE_CODE_X": "1", "PATH": "/bin"]
    let result = QuotaCommand.environment(executable: URL(fileURLWithPath: "/opt/x/claude"), from: source)
    #expect(Set(result.keys) == ["HOME", "USER", "PATH", "LANG"])
    #expect(result["PATH"] == "/bin:/opt/x")
}

@Test func classifiesErrors() async throws {
    let login = #"echo '{"is_error":true,"result":"Not logged in · Please run /login"}'; exit 1"#
    let apiKey = #"echo '{"is_error":false,"result":"Total cost: $0.00"}'"#
    #expect(try await failure(login) == QuotaError.claude.notLoggedIn)
    #expect(try await failure(apiKey) == QuotaError.claude.noSubscription)
    #expect(try await failure(#"echo '{"is_error":false,"result":"new format"}'"#) == QuotaError.claude.unreadable)
    #expect(try await failure("echo boom >&2; exit 3") == QuotaError.claude.failed)
}

@Test func reportsMissingExecutable() async {
    await #expect(throws: QuotaError.claude.notFound) {
        try await ClaudeCLIQuotaProvider(executable: nil).fetch()
    }
}

@Test func killsOnTimeoutEvenIfTermIsIgnored() async throws {
    let start = Date()
    let body = "trap '' TERM\nwhile :; do sleep 0.1; done"
    #expect(try await failure(body, timeout: 0.5) == QuotaError.claude.timedOut)
    #expect(Date().timeIntervalSince(start) < 10)
}

@Test func handlesLargeOutput() async throws {
    let flood = "head -c 1048576 /dev/zero | tr '\\0' 'a'\necho\nhead -c 1048576 /dev/zero | tr '\\0' 'b' >&2"
    let snapshot = try await provider("\(flood)\n\(success)").fetch()
    #expect(snapshot.windows.count == 1)
}

@Test func cancellationStopsProcess() async throws {
    let directory = try temporaryDirectory()
    let pidFile = directory.appendingPathComponent("pid")
    let reader = try provider("echo $$ > '\(pidFile.path)'\nexec sleep 30")
    let task = Task { try await reader.fetch() }
    var pid: Int32?
    for _ in 0..<200 where pid == nil {
        try await Task.sleep(for: .milliseconds(25))
        let text = try? String(contentsOf: pidFile, encoding: .utf8)
        pid = text.flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    let child = try #require(pid)
    #expect(kill(child, 0) != 0)
}

@Test func locatesByPriorityAndNumericVersion() throws {
    let home = try temporaryDirectory()
    let root = home.appendingPathComponent("Library/Application Support/Claude/claude-code")
    let binary = "claude.app/Contents/MacOS/claude"
    let older = root.appendingPathComponent("2.1.9/abc/\(binary)")
    let newer = root.appendingPathComponent("2.1.10/def/\(binary)")
    try script("", at: older)
    try script("", at: newer)
    let find = { (custom: URL?) in ClaudeCLILocator.locate(custom: custom, home: home, systemPaths: []) }
    #expect(find(nil)?.path == newer.path)
    let local = home.appendingPathComponent(".local/bin/claude")
    try script("", at: local)
    #expect(find(home.appendingPathComponent("missing"))?.path == local.path)
    #expect(find(older)?.path == older.path)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CUM_REAL_DATA"] == "1"))
func readsRealQuota() async throws {
    let executable = ClaudeCLILocator.locate(custom: nil)
    let snapshot = try await ClaudeCLIQuotaProvider(executable: executable).fetch()
    for window in snapshot.windows {
        print("REAL \(window.id) \(window.usedPercent)% resets \(window.resetsAt?.description ?? "-")")
    }
    #expect(!snapshot.windows.isEmpty)
}
