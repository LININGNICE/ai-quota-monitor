import Foundation

/// 文件大小、修改时间和创建时间；前两项用来判断缓存是否有效。
struct FileStamp: Equatable {
    let size: Int
    let modified: Date
    let created: Date

    /// 文件不存在时返回 nil。
    init?(_ url: URL) {
        var status = stat()
        guard stat(url.path, &status) == 0 else {
            return nil
        }
        size = Int(status.st_size)
        modified = Self.date(status.st_mtimespec)
        created = Self.date(status.st_birthtimespec)
    }

    private static func date(_ time: timespec) -> Date {
        let nanosecondsPerSecond = 1_000_000_000.0
        return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / nanosecondsPerSecond)
    }
}
