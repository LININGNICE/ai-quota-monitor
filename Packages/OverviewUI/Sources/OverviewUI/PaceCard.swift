import Contracts
import DesignKit
import SwiftUI

/// 「重置前能用完吗」：结论、关键数字、速度对比，以及该再多开几个任务。
struct PaceCard: View {
    let state: OverviewState
    let window: QuotaWindow
    let catalog: any ModelCatalog
    @Environment(\.money) private var money

    private static let minTileWidth: CGFloat = 150
    private static let minColumnWidth: CGFloat = 380
    /// 不管有没有测算、列出几行，至少占这么高，切换额度时下面的内容不会跳动。
    private static let contentHeight: CGFloat = 246

    var body: some View {
        Card {
            CardHeader("重置前能用完吗 · \(window.fullTitle)")
            if let pace = state.paces[window.id], window.usedPercent < TrendMath.fullPercent {
                result(pace).frame(minHeight: Self.contentHeight, alignment: .top)
            } else {
                let text = OverviewText.missingPace(window, state: state)
                VStack(spacing: 6) {
                    Text(text.title).font(.system(size: 20, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    ForEach(text.details, id: \.self) {
                        Text($0).font(.system(size: 12.5)).foregroundStyle(Palette.textSecondary)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: Self.contentHeight)
            }
        }
    }

    private func result(_ pace: QuotaPace) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            answer(pace)
            EqualColumns(minWidth: Self.minTileWidth) {
                ForEach(PaceTile.tiles(pace, now: state.now, money: money)) {
                    StatTile($0.label, value: $0.value, note: $0.note)
                }
            }
            Divider()
            EqualColumns(minWidth: Self.minColumnWidth, gap: Metrics.gap * 2) {
                SpeedBars(rows: SpeedRow.rows(pace, now: state.now))
                TaskAdvice(pace: pace, catalog: catalog)
            }
        }
    }

    private func answer(_ pace: QuotaPace) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: pace.verdict.symbol).foregroundStyle(pace.verdict.color)
                Text(PaceText.headline(pace)).foregroundStyle(Palette.textPrimary)
            }
            .font(.system(size: 20, weight: .semibold))
            Text(PaceText.detail(pace, now: state.now)).font(.system(size: 12.5))
                .foregroundStyle(Palette.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

extension QuotaPace.Verdict {
    fileprivate var symbol: String {
        switch self {
        case .early: "exclamationmark.triangle.fill"
        case .onTime: "checkmark.circle.fill"
        case .reachable, .unknown: "forward.fill"
        case .hard: "hourglass"
        }
    }

    fileprivate var color: Color {
        switch self {
        case .early: Palette.line(for: .critical)
        case .onTime: Palette.line(for: .comfortable)
        case .reachable, .unknown: Palette.sequential
        case .hard: Palette.line(for: .tight)
        }
    }
}

/// 一格关键数字。
struct PaceTile: Identifiable, Equatable {
    var label: String
    var value: String
    var note: String
    var id: String { label }

    static func tiles(
        _ pace: QuotaPace, now: Date, money: MoneyStyle = .usd, calendar: Calendar = .current
    ) -> [PaceTile] {
        let left = pace.resetsAt.timeIntervalSince(now)
        let worth = { (percent: Double) in "约等价 \(money.text(percent * pace.costPerPercent))" }
        return [
            PaceTile(
                label: "还剩额度", value: Fmt.percent(pace.remainingPercent),
                note: worth(pace.remainingPercent)),
            PaceTile(
                label: "距重置", value: Fmt.duration(left),
                note: "\(Fmt.moment(pace.resetsAt, now: now, calendar: calendar)) 重置"),
            outcome(pace, now: now, calendar: calendar, worth: worth), target(pace),
        ]
    }

    private static func outcome(
        _ pace: QuotaPace, now: Date, calendar: Calendar, worth: (Double) -> String
    ) -> PaceTile {
        guard pace.verdict == .early, let end = pace.exhaustsAt else {
            return PaceTile(
                label: "照现在会剩下", value: Fmt.percent(pace.leftoverPercent), note: worth(pace.leftoverPercent))
        }
        return PaceTile(
            label: "照现在会用到", value: Fmt.moment(end, now: now, calendar: calendar),
            note: "比重置早 \(Fmt.duration(pace.resetsAt.timeIntervalSince(end)))")
    }

    private static func target(_ pace: QuotaPace) -> PaceTile {
        let needed = "每小时 \(PaceFormat.speed(pace.neededPerHour))"
        if pace.verdict != .onTime, pace.isBlockedByLimit, let limit = pace.limit {
            return PaceTile(label: "最多能用到", value: Fmt.percent(pace.goalPercent), note: "\(limit.title)会先用完")
        }
        guard let times = pace.multiplier, pace.verdict != .onTime else {
            return PaceTile(label: "用完需要的速度", value: needed, note: pace.isIdle ? "现在没有在用" : "和现在差不多")
        }
        return PaceTile(
            label: pace.verdict == .early ? "撑到重置要放慢到" : "用完要加快到", value: PaceFormat.times(times), note: needed)
    }
}

/// 一种速度。
struct SpeedRow: Identifiable, Equatable {
    var title: String
    var percentPerHour: Double
    var note: String
    var isCurrent = false
    var id: String { title }

    /// 超过一天的一段，起点只写日期。
    private static let longStretch: TimeInterval = 86_400

    static func rows(_ pace: QuotaPace, now: Date, calendar: Calendar = .current) -> [SpeedRow] {
        var rows = [
            SpeedRow(
                title: "现在", percentPerHour: pace.currentPerHour,
                note: "最近 \(PaceText.length(pace.lookback))平均", isCurrent: true),
            target(pace),
        ]
        if let record = pace.record {
            // 这是和剩余时间一样长的一段的平均，时间越长越低，所以可能比最近的速度还慢；写明「平均」免得误会。
            let start =
                record.duration > longStretch
                ? Fmt.day(record.start, calendar: calendar)
                : Fmt.moment(record.start, now: now, calendar: calendar) + " "
            rows.append(
                SpeedRow(
                    title: "你的最快", percentPerHour: record.percentPerHour,
                    note: "\(start)起 \(PaceText.length(record.duration))平均"))
        }
        return rows
    }

    /// 刚好用完需要的速度；会先被其他窗口卡住时，是追到卡住的位置需要的速度。
    private static func target(_ pace: QuotaPace) -> SpeedRow {
        let times = pace.goalMultiplier.map { "现在的 \(PaceFormat.times($0))" } ?? "从现在到重置"
        let title =
            pace.verdict == .early
            ? "撑到重置" : pace.isBlockedByLimit ? "用到 \(Fmt.percent(pace.goalPercent))" : "用完需要"
        return SpeedRow(
            title: title, percentPerHour: pace.goalPerHour, note: pace.isStuck ? "现在的速度已经够" : times)
    }
}

/// 三种速度的横条对比。
struct SpeedBars: View {
    let rows: [SpeedRow]

    private static let barHeight: CGFloat = 10
    private static let referenceOpacity = 0.45

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("每小时用掉多少额度").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.textPrimary)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
                ForEach(rows) { row in
                    GridRow {
                        Text(row.title).foregroundStyle(Palette.textPrimary).fixedSize()
                        bar(row)
                        Text(PaceFormat.speed(row.percentPerHour)).fontWeight(.semibold).monospacedDigit()
                            .foregroundStyle(Palette.textPrimary).fixedSize().gridColumnAlignment(.trailing)
                        Text(row.note).foregroundStyle(Palette.textSecondary).fixedSize()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.system(size: 12))
        }
    }

    private func bar(_ row: SpeedRow) -> some View {
        let top = rows.map(\.percentPerHour).max() ?? 0
        return GeometryReader { proxy in
            UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3)
                .fill(row.isCurrent ? Palette.sequential : Palette.textSecondary.opacity(Self.referenceOpacity))
                .frame(width: top > 0 ? max(2, proxy.size.width * row.percentPerHour / top) : 2)
        }
        .frame(height: Self.barHeight)
        .accessibilityHidden(true)
    }
}

/// 想用完该再多开几个任务；会提前用完或刚好用完时，改为列出每个任务的消耗。
struct TaskAdvice: View {
    let pace: QuotaPace
    let catalog: any ModelCatalog

    private static let limit = 3
    /// 要多开这么多任务已经不现实，不再列出。
    private static let maxTasks = 99

    private var needsMore: Bool { pace.verdict != .early && pace.verdict != .onTime }

    /// 照现在的速度就会先碰到其他窗口的上限，多开也没用。
    private var isStuck: Bool { needsMore && pace.isStuck }

    private var speeds: [TaskSpeed] {
        if isStuck { return [] }
        return Array(pace.taskSpeeds.filter { !needsMore || pace.extraTasks($0) <= Self.maxTasks }.prefix(Self.limit))
    }

    private var title: String {
        guard needsMore else { return "每个任务每小时大约用掉" }
        if isStuck { return "还要再多开吗" }
        let goal = pace.isBlockedByLimit ? "想用到 \(Fmt.percent(pace.goalPercent))" : "想用完"
        return "\(goal)，还要再多开（任选一种）"
    }

    private var emptyText: String {
        if isStuck, let limit = pace.limit { return "照现在的速度，\(limit.title)就会先用完，多开也没用" }
        return pace.taskSpeeds.isEmpty ? "本机记录还不够，暂时算不出单个任务的消耗" : "只靠多开任务已经不够"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.textPrimary)
            if speeds.isEmpty {
                Text(emptyText).foregroundStyle(Palette.textSecondary)
            }
            ForEach(speeds) { speed in
                HStack {
                    ModelLabel(catalog.info(for: speed.model))
                    Spacer(minLength: 12)
                    Text(needsMore ? "\(pace.extraTasks(speed)) 个任务" : PaceFormat.speed(speed.percentPerHour))
                        .fontWeight(.semibold).monospacedDigit().foregroundStyle(Palette.textPrimary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.system(size: 12))
        .help("按每个模型最近 7 天里，一个任务持续工作一小时的平均消耗折算")
    }
}
