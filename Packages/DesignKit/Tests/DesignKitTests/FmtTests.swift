import Foundation
import Testing

@testable import DesignKit

private let tokyo: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
    return calendar
}()
private let now = Date(timeIntervalSince1970: 1_798_245_000)

@Test(arguments: [
    (0.0, "0"), (9_284, "9,284"), (129_000, "12.9 万"), (3_420_000, "342 万"), (342_000_000, "3.42 亿"),
    (45_600_000_000, "456 亿"),
])
func compactNumbers(value: Double, expected: String) { #expect(Fmt.compact(value) == expected) }

@Test(arguments: [(0.0, "$0.00"), (0.004, "<$0.01"), (12.9, "$12.90"), (128.4, "$128"), (1_284, "$1,284")])
func dollars(value: Double, expected: String) { #expect(MoneyStyle.usd.text(value) == expected) }

@Test func yuan() {
    let yuan = MoneyStyle.cny(rate: 6.66)
    #expect(yuan.text(0) == "¥0.00")
    #expect(yuan.text(0.001) == "<¥0.01")
    #expect(yuan.text(10) == "¥66.60")
    #expect(yuan.text(1_000) == "¥6,660")
    #expect(yuan.price(2_000 / 6.66) == "¥2,000")
}

@Test(arguments: [(4.0, "$4"), (0.5, "$0.50"), (0.1, "$0.10"), (0.075, "$0.075"), (0.003, "$0.003"), (12.5, "$12.50")])
func unitPrices(value: Double, expected: String) { #expect(MoneyStyle.usd.price(value) == expected) }

@Test(arguments: [
    (20.0, "不到 1 分钟"), (1_500, "25 分钟"), (7_200, "2 小时"), (25_500, "7 小时 5 分"), (183_600, "2 天 3 小时"),
])
func durations(value: Double, expected: String) { #expect(Fmt.duration(value) == expected) }

@Test func moments() {
    #expect(Fmt.moment(now.addingTimeInterval(7.5 * 3_600), now: now, calendar: tokyo) == "今天 17:00")
    #expect(Fmt.moment(now.addingTimeInterval(24 * 3_600), now: now, calendar: tokyo) == "明天 09:30")
    #expect(Fmt.moment(now.addingTimeInterval(3 * 86_400), now: now, calendar: tokyo) == "周二 09:30")
    #expect(Fmt.moment(now.addingTimeInterval(-6 * 86_400), now: now, calendar: tokyo) == "12月20日 09:30")
}

@Test func shares() {
    #expect(Fmt.share(0) == "0%")
    #expect(Fmt.share(0.004) == "<1%")
    #expect(Fmt.share(0.456) == "46%")
}
