import Contracts
import Foundation

/// 「重置前能不能用完」的说法，总览、菜单栏共用。
public enum PaceText {
    private static let minute: TimeInterval = 60
    private static let hour: TimeInterval = 3_600

    /// 一句话结论。
    public static func headline(_ pace: QuotaPace) -> String {
        switch pace.verdict {
        case .early: "照现在的速度，会提前 \(gap(pace))用完"
        case .onTime: pace.isIdle ? almostGone(pace) : "照现在的速度，重置前刚好用完"
        case .hard: "很难全部用完，照现在会剩 \(Fmt.percent(pace.leftoverPercent))"
        case .reachable, .unknown:
            if let times = pace.multiplier {
                "加快到 \(PaceFormat.times(times))\(pace.verdict == .reachable ? "就" : "才")能用完"
            } else {
                "现在没有在用，还剩 \(Fmt.percent(pace.remainingPercent))"
            }
        }
    }

    /// 最短的结论，用在卡片标题。
    public static func short(_ pace: QuotaPace) -> String {
        switch pace.verdict {
        case .early: "会提前用完"
        case .onTime: pace.isIdle ? "差不多用完了" : "刚好能用完"
        case .reachable: pace.isIdle ? "照现在用不完" : "加快就能用完"
        case .hard: "很难用完"
        case .unknown: "照现在用不完"
        }
    }

    /// 结论的依据和下一步。
    public static func detail(_ pace: QuotaPace, now: Date, calendar: Calendar = .current) -> String {
        switch pace.verdict {
        case .early:
            let end = pace.exhaustsAt.map { "\(Fmt.moment($0, now: now, calendar: calendar)) 就会用完。" } ?? ""
            return end + "放慢到现在的 \(PaceFormat.times(pace.multiplier ?? 1))，才能撑到重置。"
        case .onTime:
            return pace.isIdle ? "现在没有在用。剩得不多，不用也不算浪费。" : "保持每小时 \(PaceFormat.speed(pace.currentPerHour)) 就行。"
        case .hard:
            return hardDetail(pace)
        case .reachable, .unknown:
            let need =
                pace.isIdle
                ? "每小时用掉 \(PaceFormat.speed(pace.neededPerHour)) 才能用完。"
                : "照现在的速度，重置时会剩 \(Fmt.percent(pace.leftoverPercent)) 用不上。"
            guard pace.verdict == .reachable, let record = pace.record else { return need }
            return need + "你最快的 \(length(record.duration))里每小时用过 \(PaceFormat.speed(record.percentPerHour))，来得及。"
        }
    }

    private static func hardDetail(_ pace: QuotaPace) -> String {
        let best = pace.bestPercent.map(Fmt.percent) ?? ""
        if pace.isBlockedByLimit, let limit = pace.limit {
            // 加多快都用不完，所以不说「加快到几倍才能用完」。
            let goal = Fmt.percent(pace.goalPercent)
            let blocked = "\(limit.title)的额度会先用完，重置前最多能用到 \(goal)。"
            return best == goal ? blocked : blocked + "照你最快的速度只能用到 \(best)。"
        }
        let need =
            pace.multiplier.map { "要加快到 \(PaceFormat.times($0))才能用完" }
            ?? "每小时用掉 \(PaceFormat.speed(pace.neededPerHour)) 才能用完"
        guard let record = pace.record else { return "\(need)。" }
        return "\(need)，比你最快的 \(length(record.duration))还快。照最快的速度，最多能用到 \(best)。"
    }

    /// 菜单栏里的一行。
    public static func summary(_ pace: QuotaPace) -> String {
        let leftover = "照现在会剩 \(Fmt.percent(pace.leftoverPercent))"
        switch pace.verdict {
        case .early: return "照现在会提前 \(gap(pace))用完"
        case .onTime: return pace.isIdle ? almostGone(pace) : "照现在的速度，刚好用完"
        case .hard:
            let most = pace.isBlockedByLimit ? pace.goalPercent : pace.bestPercent
            return leftover + (most.map { "，最多能用到 \(Fmt.percent($0))" } ?? "")
        case .reachable, .unknown:
            guard let times = pace.multiplier else {
                return "现在没有在用，每小时用 \(PaceFormat.speed(pace.neededPerHour)) 才能用完"
            }
            return "\(leftover)，加快到 \(PaceFormat.times(times))能用完"
        }
    }

    /// 时间段长度；不到一小时用分钟，两天以内用小时，更长用天。
    public static func length(_ seconds: TimeInterval) -> String {
        if seconds < hour { return "\(Int((seconds / minute).rounded())) 分钟" }
        let hours = Int((seconds / hour).rounded())
        return hours <= 48 ? "\(hours) 小时" : Fmt.duration(seconds)
    }

    private static func almostGone(_ pace: QuotaPace) -> String {
        "差不多用完了，还剩 \(Fmt.percent(pace.remainingPercent))"
    }

    /// 比重置早多久。
    private static func gap(_ pace: QuotaPace) -> String {
        "\(Fmt.duration(pace.resetsAt.timeIntervalSince(pace.exhaustsAt ?? pace.resetsAt)))"
    }
}
