import Foundation

/// 提醒的去重标识。
struct AlertKey {
    /// 提醒类别。
    enum AlertType: String {
        case threshold, forecast, reset, leftover
    }

    /// 重置时间相差在此以内视为同一周期。
    static let periodTolerance: TimeInterval = 1_800
    private static let separator: Character = "|"
    private static let partCount = 4

    let windowID: String
    let type: AlertType
    let period: Date?
    let level: Int

    init(windowID: String, type: AlertType, period: Date?, level: Int) {
        self.windowID = windowID
        self.type = type
        self.period = period
        self.level = level
    }

    /// 从 ``id`` 还原；格式不对时返回 nil。
    init?(id: String) {
        let parts = id.split(separator: Self.separator).map(String.init)
        guard parts.count == Self.partCount, let type = AlertType(rawValue: parts[1]), let level = Int(parts[3])
        else { return nil }
        self.init(
            windowID: parts[0], type: type, period: Double(parts[2]).map(Date.init(timeIntervalSince1970:)),
            level: level)
    }

    var id: String {
        let time = period.map { String(Int($0.timeIntervalSince1970.rounded())) } ?? "none"
        return [windowID, type.rawValue, time, String(level)].joined(separator: String(Self.separator))
    }

    /// 已发的这条是否让 `other` 不必再发。
    func covers(_ other: AlertKey) -> Bool {
        guard windowID == other.windowID, type == other.type, level >= other.level else { return false }
        guard let period, let otherPeriod = other.period else { return period == nil && other.period == nil }
        return abs(period.timeIntervalSince(otherPeriod)) <= Self.periodTolerance
    }
}
