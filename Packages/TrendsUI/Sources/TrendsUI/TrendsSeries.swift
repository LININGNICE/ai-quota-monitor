import Contracts
import Foundation

/// 图表里的一个系列：一家、单个模型，或合并后的其他模型。
struct TrendsSeries: Identifiable, Equatable {
    /// 合并系列的标识。
    static let legacyID = "__legacy__"
    /// 从这一代起（含）合并：两代以前的模型，以及认不出系列的模型。
    static let legacyGeneration = 2

    let info: ModelInfo
    let memberIDs: Set<String>

    var id: String { info.id }

    /// 按固定顺序排列系列：系列顺序，同系列由新到旧；两代以前的模型合并到最后。
    static func make(models: [ModelInfo]) -> [TrendsSeries] {
        let sorted = models.sorted(by: precedes)
        var result = sorted.filter { $0.generation < legacyGeneration }
            .map { TrendsSeries(info: $0, memberIDs: [$0.id]) }
        let legacy = sorted.filter { $0.generation >= legacyGeneration }
        if !legacy.isEmpty {
            let info = ModelInfo(
                id: legacyID, displayName: "其他模型", family: .other, generation: legacyGeneration, price: nil)
            result.append(TrendsSeries(info: info, memberIDs: Set(legacy.map(\.id))))
        }
        return result
    }

    /// 每家一个系列，按固定顺序排列。
    static func make(vendorsOf models: [ModelInfo]) -> [TrendsSeries] {
        Dictionary(grouping: models) { ModelID.vendor($0.id) }.sorted { $0.key.order < $1.key.order }
            .map { TrendsSeries(info: .whole($0.key), memberIDs: Set($0.value.map(\.id))) }
    }

    private static func precedes(_ lhs: ModelInfo, _ rhs: ModelInfo) -> Bool {
        (lhs.family.order, lhs.generation, lhs.id) < (rhs.family.order, rhs.generation, rhs.id)
    }
}

/// 一个时间段内各系列的数值。
struct TrendsSlot: Identifiable, Equatable {
    let start: Date
    /// 与系列顺序一致。
    let values: [Double]

    var id: Date { start }
    var total: Double { values.reduce(0, +) }
}

/// 堆叠柱中的一段。
struct StackSegment: Equatable {
    let seriesIndex: Int
    let bottom: Double
    let top: Double
    let isTop: Bool
}

/// 图表数据的整理。
enum ChartData {
    /// 覆盖整个时间段的全部时间段起点，没有用量的也保留。
    static func slotStarts(interval: DateInterval, bucket: TimeBucket, calendar: Calendar) -> [Date] {
        var result: [Date] = []
        var cursor = bucket.start(of: interval.start, calendar: calendar)
        while cursor < interval.end {
            result.append(cursor)
            cursor = next(after: cursor, bucket: bucket, calendar: calendar)
        }
        return result
    }

    /// 下一个时间段的起点。
    static func next(after start: Date, bucket: TimeBucket, calendar: Calendar) -> Date {
        if bucket == .day {
            return calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(bucket.seconds)
        }
        let halfStepFurther = 1.5
        let candidate = bucket.start(
            of: start.addingTimeInterval(bucket.seconds * halfStepFurther), calendar: calendar)
        return candidate > start ? candidate : start.addingTimeInterval(bucket.seconds)
    }

    /// 把用量点归入时间段与系列。
    static func slots(
        points: [UsagePoint], series: [TrendsSeries], starts: [Date], bucket: TimeBucket, metric: UsageMetric,
        calendar: Calendar
    ) -> [TrendsSlot] {
        var seriesByModel: [String: Int] = [:]
        for (index, item) in series.enumerated() {
            for member in item.memberIDs { seriesByModel[member] = index }
        }
        var table: [Date: [Double]] = [:]
        for point in points {
            guard let index = seriesByModel[point.model] else { continue }
            let start = bucket.start(of: point.start, calendar: calendar)
            var values = table[start] ?? Array(repeating: 0, count: series.count)
            values[index] += point.value(metric)
            table[start] = values
        }
        let empty = Array(repeating: 0.0, count: series.count)
        return starts.map { TrendsSlot(start: $0, values: table[$0] ?? empty) }
    }

    /// 计算一根柱子的堆叠段；数值为 0 的系列不占位置。
    static func segments(_ values: [Double]) -> [StackSegment] {
        let last = values.lastIndex { $0 > 0 }
        var bottom = 0.0
        var result: [StackSegment] = []
        for (index, value) in values.enumerated() where value > 0 {
            result.append(StackSegment(seriesIndex: index, bottom: bottom, top: bottom + value, isTop: index == last))
            bottom += value
        }
        return result
    }
}
