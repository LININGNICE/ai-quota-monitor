import Foundation

/// JSON 中用到的字节。
enum JSONByte {
    static let space = UInt8(ascii: " ")
    static let tab = UInt8(ascii: "\t")
    static let newline = UInt8(ascii: "\n")
    static let carriageReturn = UInt8(ascii: "\r")
    static let quote = UInt8(ascii: "\"")
    static let backslash = UInt8(ascii: "\\")
    static let comma = UInt8(ascii: ",")
    static let colon = UInt8(ascii: ":")
    static let openBrace = UInt8(ascii: "{")
    static let closeBrace = UInt8(ascii: "}")
    static let openBracket = UInt8(ascii: "[")
    static let closeBracket = UInt8(ascii: "]")
    static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
    static let whitespace: Set<UInt8> = [space, tab, newline, carriageReturn]
}

/// 定位顶层对象各成员在原文中的位置。输入需已通过 JSON 解析。
struct JSONTopLevelScanner {
    /// 一个顶层成员。
    struct Member {
        let key: String
        let keyRange: Range<Int>
        let value: Range<Int>
    }

    /// 顶层对象。
    struct Object {
        let open: Int
        let close: Int
        let members: [Member]
    }

    private let bytes: [UInt8]
    private var position = 0

    /// 扫描顶层对象；结构不符返回 nil。
    static func scan(_ bytes: [UInt8]) -> Object? {
        var scanner = JSONTopLevelScanner(bytes: bytes)
        return scanner.scanObject()
    }

    private mutating func scanObject() -> Object? {
        if bytes.starts(with: JSONByte.byteOrderMark) {
            position = JSONByte.byteOrderMark.count
        }
        skipWhitespace()
        let open = position
        guard consume(JSONByte.openBrace) else {
            return nil
        }
        var members: [Member] = []
        skipWhitespace()
        while peek != JSONByte.closeBrace {
            guard let member = scanMember() else {
                return nil
            }
            members.append(member)
            skipWhitespace()
            if consume(JSONByte.comma) {
                skipWhitespace()
                if peek != JSONByte.quote {
                    return nil
                }
            } else if peek != JSONByte.closeBrace {
                return nil
            }
        }
        return Object(open: open, close: position, members: members)
    }

    private mutating func scanMember() -> Member? {
        let keyStart = position
        guard skipString() else {
            return nil
        }
        let keyRange = keyStart..<position
        let token = Data(bytes[keyRange])
        guard
            let key = (try? JSONSerialization.jsonObject(with: token, options: .fragmentsAllowed)) as? String
        else {
            return nil
        }
        skipWhitespace()
        guard consume(JSONByte.colon) else {
            return nil
        }
        skipWhitespace()
        let valueStart = position
        guard skipValue(), position > valueStart else {
            return nil
        }
        return Member(key: key, keyRange: keyRange, value: valueStart..<position)
    }

    private var peek: UInt8? { position < bytes.count ? bytes[position] : nil }

    private mutating func consume(_ byte: UInt8) -> Bool {
        guard peek == byte else {
            return false
        }
        position += 1
        return true
    }

    private mutating func skipWhitespace() {
        while let byte = peek, JSONByte.whitespace.contains(byte) {
            position += 1
        }
    }

    private mutating func skipString() -> Bool {
        guard consume(JSONByte.quote) else {
            return false
        }
        while let byte = peek {
            position += byte == JSONByte.backslash ? 2 : 1
            if byte == JSONByte.quote {
                return true
            }
        }
        return false
    }

    private mutating func skipValue() -> Bool {
        var depth = 0
        while let byte = peek {
            switch byte {
            case JSONByte.quote:
                guard skipString() else {
                    return false
                }
                if depth == 0 {
                    return true
                }
                continue
            case JSONByte.openBrace, JSONByte.openBracket:
                depth += 1
            case JSONByte.closeBrace, JSONByte.closeBracket:
                if depth == 0 {
                    return true
                }
                depth -= 1
                if depth == 0 {
                    position += 1
                    return true
                }
            case JSONByte.comma:
                if depth == 0 {
                    return true
                }
            default:
                if depth == 0 && JSONByte.whitespace.contains(byte) {
                    return true
                }
            }
            position += 1
        }
        return false
    }
}
