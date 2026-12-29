import SwiftUI

/// 金额用哪种货币显示。费用一律按美元计算和保存，只在显示时换算。
public struct MoneyStyle: Hashable, Sendable {
    /// 美元。
    public static let usd = MoneyStyle(symbol: "$", perUSD: 1)

    /// 人民币。
    /// - Parameter rate: 1 美元等于多少人民币。
    public static func cny(rate: Double) -> MoneyStyle { MoneyStyle(symbol: "¥", perUSD: rate) }

    private static let cent = 0.01
    /// 从这个数起不写小数。
    private static let wholeFrom = 100.0
    private static let decimals = 2

    /// 换算后与整数只差这么一点时，当作整数。
    private static let rounding = 0.000_001

    private let symbol: String
    /// 1 美元折合多少，坐标轴按它换算出整齐的刻度。
    public let perUSD: Double

    /// 金额，例如 `$0.42`、`$128`、`¥1,284`；参数是美元。
    public func text(_ usd: Double) -> String {
        let value = usd * perUSD
        if value > 0, value < Self.cent { return "<\(symbol)\(Self.cent)" }
        return symbol + Fmt.decimal(value, digits: abs(value) < Self.wholeFrom ? Self.decimals : 0)
    }

    /// 单价，整数不写小数，例如 `$4`、`$0.075`、`¥26.64`；参数是美元。
    public func price(_ usd: Double) -> String {
        let value = usd * perUSD
        let maximumDigits = 3
        if abs(value - value.rounded()) < Self.rounding { return symbol + Fmt.decimal(value, digits: 0) }
        let digits = (value * 100).rounded() == value * 100 || value >= 1 ? Self.decimals : maximumDigits
        return symbol + Fmt.decimal(value, digits: digits)
    }
}

private struct MoneyStyleKey: EnvironmentKey {
    static let defaultValue = MoneyStyle.usd
}

extension EnvironmentValues {
    /// 金额的显示方式，由应用设置决定。
    public var money: MoneyStyle {
        get { self[MoneyStyleKey.self] }
        set { self[MoneyStyleKey.self] = newValue }
    }
}
