import Foundation

/// 在原文本上只改顶层 `model` 一项。
enum ModelSettingEditor {
    /// 设置项的键名。
    static let key = "model"

    /// 新文件的内容。
    static func newDocument(_ value: String) throws -> Data {
        Data("{\n  \"\(key)\": ".utf8) + (try encode(value)) + Data("\n}\n".utf8)
    }

    /// 返回修改后的内容；`value` 为 nil 表示删除。
    static func apply(_ value: String?, to data: Data) throws -> Data {
        var bytes = [UInt8](data)
        var object = try scan(bytes)
        let targets = object.members.indices.filter { object.members[$0].key == key }
        if let value {
            let encoded = [UInt8](try encode(value))
            // 从后往前替换，前面的位置保持有效。
            for index in targets.reversed() {
                bytes.replaceSubrange(object.members[index].value, with: encoded)
            }
            if targets.isEmpty {
                insert(encoded, into: &bytes, object: object)
            }
        } else {
            while let index = object.members.firstIndex(where: { $0.key == key }) {
                bytes.removeSubrange(removalRange(of: index, in: object))
                object = try scan(bytes)
            }
        }
        return Data(bytes)
    }

    /// 重新解析结果，确认除 `model` 外完全相等。
    static func verify(_ updated: Data, original: [String: Any], value: String?) throws {
        var result = try SettingsFile.parse(updated)
        var expected = original
        let newValue = result.removeValue(forKey: key)
        expected.removeValue(forKey: key)
        let valueMatches = value.map { newValue as? String == $0 } ?? (newValue == nil)
        guard valueMatches, NSDictionary(dictionary: result).isEqual(to: expected) else {
            throw SettingsFile.invalidContent
        }
    }

    private static func scan(_ bytes: [UInt8]) throws -> JSONTopLevelScanner.Object {
        guard let object = JSONTopLevelScanner.scan(bytes) else {
            throw SettingsFile.invalidContent
        }
        return object
    }

    private static func encode(_ value: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes])
    }

    private static func insert(_ value: [UInt8], into bytes: inout [UInt8], object: JSONTopLevelScanner.Object) {
        let name = [UInt8]("\"\(key)\"".utf8)
        let start = object.open + 1
        guard let first = object.members.first else {
            let inner = bytes[start..<object.close]
            let isMultiline = inner.contains(JSONByte.newline)
            var entry = name + [UInt8](": ".utf8) + value
            if isMultiline {
                entry = [UInt8]("\n  ".utf8) + entry
            }
            bytes.insert(contentsOf: entry, at: start)
            return
        }
        let lead = bytes[start..<first.keyRange.lowerBound]
        let colon = bytes[first.keyRange.upperBound..<first.value.lowerBound]
        var entry = [UInt8](lead) + name + [UInt8](colon) + value + [JSONByte.comma]
        if lead.isEmpty && colon.contains(JSONByte.space) {
            entry.append(JSONByte.space)
        }
        bytes.insert(contentsOf: entry, at: start)
    }

    private static func removalRange(of index: Int, in object: JSONTopLevelScanner.Object) -> Range<Int> {
        let members = object.members
        if members.count == 1 {
            return (object.open + 1)..<object.close
        }
        if index < members.count - 1 {
            return members[index].keyRange.lowerBound..<members[index + 1].keyRange.lowerBound
        }
        return members[index - 1].value.upperBound..<members[index].value.upperBound
    }
}
