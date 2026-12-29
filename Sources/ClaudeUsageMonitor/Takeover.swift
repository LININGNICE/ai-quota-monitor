import AppKit

/// 同一时间只留一个应用：更新后或换了位置重新打开时，先让还开着的旧版退出。
/// 否则菜单栏会有两个图标，提醒也会重复。
@MainActor
enum Takeover {
    private static let waitLimit: TimeInterval = 5
    private static let checkInterval: TimeInterval = 0.05

    /// 请其他同名应用正常退出，并等它们结束。用临时数据目录调试时互不影响，所以不处理。
    static func quitOtherCopies() {
        guard !AppPaths.usesCustomDataDirectory, let identifier = Bundle.main.bundleIdentifier else { return }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .filter { $0 != .current }
        others.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(waitLimit)
        while others.contains(where: { isRunning($0.processIdentifier) }), Date() < deadline {
            Thread.sleep(forTimeInterval: checkInterval)
        }
    }

    private static func isRunning(_ process: pid_t) -> Bool { kill(process, 0) == 0 }
}
