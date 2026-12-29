import Foundation

/// 读取顶层为对象的 JSON 文件。
enum JSONFile {
    /// 读取失败或顶层不是对象时返回 nil。
    static func object(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        return object(from: data)
    }

    /// 解析数据；失败或顶层不是对象时返回 nil。
    static func object(from data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
