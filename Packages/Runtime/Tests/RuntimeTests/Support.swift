import Foundation

@testable import Runtime

/// 测试用临时目录，释放时删除。
final class TempDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("cum-runtime-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    /// 写入文件并创建父目录，可指定修改时间。
    @discardableResult
    func write(_ path: String, _ text: String, modified: Date? = nil) throws -> URL {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        if let modified {
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
        }
        return file
    }
}

/// 模拟进程表。
struct FakeInspector: ProcessInspecting {
    var processes: [Int32: ProcessSnapshot]

    func process(_ pid: Int32) -> ProcessSnapshot? {
        processes[pid]
    }
}
