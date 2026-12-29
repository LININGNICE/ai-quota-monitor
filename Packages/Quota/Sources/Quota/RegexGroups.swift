import Foundation

/// 忽略大小写的正则匹配。
enum RegexGroups {
    /// 返回整体和各分组；没有匹配时返回 nil，未参与匹配的分组为 nil。
    static func match(_ pattern: String, in text: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
            let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
    }
}
