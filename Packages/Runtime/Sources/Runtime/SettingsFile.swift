import Contracts
import Foundation

/// 设置文件的读取和原子写入。
enum SettingsFile {
    private static let newFileMode: mode_t = 0o600
    private static let permissionMask: mode_t = 0o7777
    private static let maxLinkDepth = 32

    /// 读取内容；文件不存在返回 nil。
    static func read(_ url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: resolveLinks(url))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw UserFacingError(title: "无法读取设置文件。", suggestion: "请检查 \(url.path) 的访问权限。")
        }
    }

    /// 解析为顶层对象；不合法时抛错。
    static func parse(_ data: Data) throws -> [String: Any] {
        guard let object = JSONFile.object(from: data) else {
            throw invalidContent
        }
        return object
    }

    /// 设置文件内容不合法时的错误。
    static var invalidContent: UserFacingError {
        UserFacingError(title: "设置文件不是合法的 JSON。", suggestion: "请先手动修正 settings.json，本应用不会覆盖它。")
    }

    /// 原子写入到链接指向的真实文件，保留原权限。
    static func write(_ data: Data, to url: URL) throws {
        let target = resolveLinks(url)
        var status = stat()
        let mode = stat(target.path, &status) == 0 ? status.st_mode & permissionMask : newFileMode
        let directory = target.deletingLastPathComponent()
        let temporary = directory.appendingPathComponent(".\(target.lastPathComponent).\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try writeNewFile(data, at: temporary, mode: mode)
            guard rename(temporary.path, target.path) == 0 else {
                throw CocoaError(.fileWriteUnknown)
            }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw UserFacingError(title: "无法写入设置文件。", suggestion: "请检查 \(target.path) 的访问权限和磁盘空间。")
        }
    }

    private static func writeNewFile(_ data: Data, at url: URL, mode: mode_t) throws {
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL, newFileMode)
        guard descriptor >= 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: data)
        try handle.synchronize()
        guard fchmod(descriptor, mode) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    /// 沿符号链接找到真实路径，链接目标不存在时也适用。
    private static func resolveLinks(_ url: URL) -> URL {
        var current = url
        for _ in 0..<maxLinkDepth {
            guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: current.path) else {
                break
            }
            current = URL(fileURLWithPath: target, relativeTo: current.deletingLastPathComponent()).absoluteURL
        }
        return current
    }
}
