import Foundation

/// 一个存活进程的信息。
struct ProcessSnapshot: Equatable {
    let startedAt: Date
    let parentPID: Int32
}

/// 查询进程；测试时可替换。
protocol ProcessInspecting: Sendable {
    /// 进程不存在或已是僵尸进程时返回 nil。
    func process(_ pid: Int32) -> ProcessSnapshot?
}

/// 用 `sysctl` 查询进程。
struct SystemProcessInspector: ProcessInspecting {
    private static let microsecondsPerSecond = 1_000_000.0

    func process(_ pid: Int32) -> ProcessSnapshot? {
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard pid > 0, sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0, size > 0,
            Int32(info.kp_proc.p_stat) != SZOMB
        else {
            return nil
        }
        let start = info.kp_proc.p_un.__p_starttime
        let seconds = Double(start.tv_sec) + Double(start.tv_usec) / Self.microsecondsPerSecond
        return ProcessSnapshot(startedAt: Date(timeIntervalSince1970: seconds), parentPID: info.kp_eproc.e_ppid)
    }
}
