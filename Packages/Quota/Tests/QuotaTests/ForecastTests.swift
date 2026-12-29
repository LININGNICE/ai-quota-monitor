import Contracts
import Foundation
import Testing

@testable import Quota

private let reset = localTime(15)

private func point(_ at: Date, _ percent: Double, resets: Date = reset) -> QuotaSample {
    QuotaSample(windowID: "session", at: at, usedPercent: percent, resetsAt: resets, source: .official)
}

private func forecast(_ used: Double, _ samples: [QuotaSample], now: Date) -> QuotaForecast {
    QuotaForecaster.forecast(window: window(used: used, resets: reset), samples: samples, now: now)
}

@Test func usesRecentRateAndIgnoresOtherPeriods() {
    let samples = [
        point(localTime(11, 30), 90, resets: localTime(10)), point(localTime(11, 30), 20),
        point(localTime(12, 0), 30, resets: reset.addingTimeInterval(60)),
    ]
    let result = forecast(30, samples, now: localTime(12))
    #expect(result.percentPerHour == 20)
    #expect(result.projectedPercentAtReset == 90)
    #expect(result.exhaustsAt == nil)
    #expect(result.level == .comfortable)
    #expect(result.evenPacePercent == 40)
}

@Test func interpolatesCompressedIdleSegment() {
    let samples = [point(localTime(10, 30), 30), point(localTime(12), 30)]
    #expect(forecast(30, samples, now: localTime(12)).percentPerHour == 0)
}

@Test func fallsBackToAverageAndPredictsExhaustion() {
    let result = forecast(60, [point(localTime(12), 60)], now: localTime(12))
    #expect(result.percentPerHour == 30)
    #expect(result.exhaustsAt == localTime(13, 20))
    #expect(result.level == .critical)
}

@Test func givesNoForecastEarlyOrAfterReset() {
    let early = forecast(2, [], now: localTime(10, 5))
    #expect(early.percentPerHour == nil)
    #expect(early.level == .comfortable)
    let stale = forecast(80, [], now: localTime(16))
    #expect(stale.projectedPercentAtReset == nil)
    #expect(stale.evenPacePercent == nil)
    #expect(stale.level == .tight)
    #expect(forecast(100, [], now: localTime(12)).level == .exhausted)
    #expect(forecast(92, [], now: localTime(14, 59)).level == .tight)
    #expect(forecast(92, [], now: localTime(16)).level == .critical)
}

@Test func staysComfortableWhenQuotaLastsUntilReset() {
    let samples = [point(localTime(13, 30), 77), point(localTime(14), 78)]
    let result = forecast(78, samples, now: localTime(14))
    #expect(result.projectedPercentAtReset == 80)
    #expect(result.level == .comfortable)
}

@Test func prefersMeasuredSpeed() {
    let value = window(used: 60, resets: reset)
    let result = { (speed: Double) in
        QuotaForecaster.forecast(window: value, samples: [], now: localTime(12), currentPerHour: speed)
    }
    #expect(result(10).projectedPercentAtReset == 90)
    #expect(result(12).level == .tight)
    // 只差一点点时算刚好用完，不算提前。
    #expect(result(13.6).exhaustsAt == nil)
    #expect(result(13.6).level == .tight)
    #expect(result(20).exhaustsAt == localTime(14))
    #expect(result(20).level == .critical)
}

@Test func neverReportsNegativeRate() {
    let samples = [point(localTime(11, 30), 40), point(localTime(12), 30)]
    #expect(forecast(30, samples, now: localTime(12)).percentPerHour == 0)
}

private func usage(_ at: Date, _ model: String, _ cost: Double) -> UsagePoint {
    UsagePoint(start: at, model: model, tokens: .zero, costUSD: cost, requests: 1)
}

@Test func estimatesByCostShare() {
    let points = [
        usage(localTime(12), "claude-opus-5-6", 1), usage(localTime(10), "claude-fable-5", 1),
        usage(localTime(10), "claude-opus-5-6", 2),
    ]
    let value = window(used: 40, resets: reset)
    let result = QuotaEstimator.estimate(window: value, takenAt: localTime(12, 30), points: points)
    #expect(result.map(\.at) == [localTime(10), localTime(11), localTime(12, 30)])
    #expect(result.map(\.usedPercent) == [0, 30, 40])
    #expect(result.allSatisfy { $0.source == .estimated && $0.resetsAt == reset })
}

@Test func estimatesOnlyMatchingFamily() {
    let points = [usage(localTime(10), "claude-opus-5-6", 5), usage(localTime(11), "claude-fable-5", 1)]
    let fable = window("week:fable", used: 10, resets: localTime(17), family: .fable)
    let result = QuotaEstimator.estimate(window: fable, takenAt: localTime(12), points: points)
    #expect(result.map(\.usedPercent) == [0, 10])
}

@Test func estimatesNothingWithoutData() {
    let at = localTime(12)
    let points = [usage(localTime(11), "claude-opus-5-6", 1)]
    for value in [window(used: 0, resets: reset), window(used: 5, resets: nil)] {
        #expect(QuotaEstimator.estimate(window: value, takenAt: at, points: points).isEmpty)
    }
    #expect(QuotaEstimator.estimate(window: window(used: 5, resets: reset), takenAt: at, points: []).isEmpty)
}
