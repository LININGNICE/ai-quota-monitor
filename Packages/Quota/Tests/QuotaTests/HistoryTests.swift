import Contracts
import Foundation
import SQLiteKit
import Testing

@testable import Quota

private let everything = DateInterval(start: localTime(0), end: localTime(23))

@Test func compressesFlatRunsAndKeepsLatest() async throws {
    let url = try temporaryDirectory().appendingPathComponent("nested/quota.db")
    let store = try QuotaHistoryDatabase(databaseURL: url)
    #expect(try await store.latest(for: .claude) == nil)
    let reset = localTime(15)
    let readings: [(Int, Double, TimeInterval)] = [(0, 5, 0), (5, 5, 2), (10, 5, -3), (15, 5, 0), (20, 6, 0)]
    for (minute, percent, jitter) in readings {
        let value = window(used: percent, resets: reset.addingTimeInterval(jitter))
        try await store.append(QuotaSnapshot(takenAt: localTime(11, minute), windows: [value]), for: .claude)
    }
    let samples = try await store.samples(windowID: "session", in: everything)
    #expect(samples.map(\.at) == [localTime(11, 0), localTime(11, 15), localTime(11, 20)])
    #expect(samples.allSatisfy { $0.source == .official })
    #expect(try await store.latest(for: .claude)?.takenAt == localTime(11, 20))
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    #expect(attributes[.posixPermissions] as? Int == 0o600)
}

@Test func keepsNewPeriodAndToleratesClockGoingBack() async throws {
    let store = try QuotaHistoryDatabase(databaseURL: temporaryDirectory().appendingPathComponent("quota.db"))
    let readings = [(11, 10), (11, 20), (10, 0), (10, 0), (11, 20), (12, 0)]
    for (hour, minute) in readings {
        let value = window(used: 0, resets: nil)
        try await store.append(QuotaSnapshot(takenAt: localTime(hour, minute), windows: [value]), for: .claude)
    }
    let next = QuotaSnapshot(takenAt: localTime(13), windows: [window(used: 0, resets: localTime(18))])
    try await store.append(next, for: .claude)
    let samples = try await store.samples(windowID: "session", in: everything)
    #expect(samples.last?.resetsAt == localTime(18))
    #expect(samples.map(\.at) == samples.map(\.at).sorted())
    #expect(try await store.latest(for: .claude) == next)
}

@Test func upgradesTheOldDatabase() async throws {
    let url = try temporaryDirectory().appendingPathComponent("quota.db")
    let old = QuotaSnapshot(takenAt: localTime(9), windows: [window("week", used: 40, resets: localTime(17))])
    let json = String(decoding: try JSONEncoder().encode(old), as: UTF8.self)
    try oldDatabase(at: url, latest: json)
    let store = try QuotaHistoryDatabase(databaseURL: url)
    #expect(try await store.latest(for: .claude) == old)
    #expect(try await store.samples(windowID: "week", in: everything).map(\.usedPercent) == [40])
    let next = QuotaSnapshot(takenAt: localTime(10), windows: [window("week", used: 41, resets: localTime(17))])
    try await store.append(next, for: .claude)
    // 再次打开时不能被旧表里的读数盖掉。
    #expect(try await QuotaHistoryDatabase(databaseURL: url).latest(for: .claude) == next)
}

private func oldDatabase(at url: URL, latest: String) throws {
    let database = try Database(path: url.path)
    try database.execute(
        """
        CREATE TABLE samples (window_id TEXT NOT NULL, at REAL NOT NULL, percent REAL NOT NULL, resets_at REAL,
            UNIQUE (window_id, at));
        CREATE TABLE latest (id INTEGER PRIMARY KEY CHECK (id = 1), snapshot TEXT NOT NULL);
        """)
    try database.run("INSERT INTO latest VALUES (1, ?)", [.text(latest)])
    let times = [localTime(9), localTime(17)].map(\.timeIntervalSince1970)
    try database.run("INSERT INTO samples VALUES ('week', ?, 40, ?)", times.map { .real($0) })
}
