import Contracts
import Foundation

@testable import Quota

/// 本地时区 2026-12-26 的某个时刻。
func localTime(_ hour: Int, _ minute: Int = 0, day: Int = 26) -> Date {
    let parts = DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)
    return Calendar.current.date(from: parts) ?? .distantPast
}

func window(
    _ id: String = QuotaWindow.sessionID, used: Double, resets: Date?, family: ModelFamily? = nil
) -> QuotaWindow {
    let duration = id == QuotaWindow.sessionID ? QuotaWindow.sessionDuration : QuotaWindow.weekDuration
    return QuotaWindow(id: id, title: id, usedPercent: used, resetsAt: resets, duration: duration, family: family)
}

func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("quota-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// 写一个可执行的假脚本。
func script(_ body: String, at url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
}
