import Contracts
import Foundation

/// 提醒的中文标题和正文。
struct AlertText {
    let window: QuotaWindow
    let now: Date

    private var name: String {
        let period = window.duration <= QuotaWindow.sessionDuration ? "5 小时" : "本周"
        switch window.pool {
        case .geminiThirdParty: return "Antigravity 里 Claude 和 GPT 的\(period)额度"
        case .claude where window.family != nil:
            let model = window.title.components(separatedBy: " · ").last ?? window.title
            return "Claude \(period) \(model) 额度"
        default: return "\(window.vendor.title) \(period)额度"
        }
    }

    /// 向下取整，避免没到上限却显示 100%。
    private var used: Int { Int(window.usedPercent.rounded(.down)) }
    private var remaining: Int { max(0, 100 - used) }

    func threshold(key: AlertKey) -> QuotaAlert {
        let isExhausted = window.usedPercent >= QuotaThreshold.exhausted
        let title = isExhausted ? "\(name)已用完" : "\(name)已用 \(used)%"
        let rest = isExhausted ? "重置后恢复使用" : "还剩 \(remaining)%"
        let body = window.resetsAt.map { "\(moment($0)) 重置，\(rest)。" } ?? "\(rest)。"
        return alert(.threshold(key.level), title: title, body: body, key: key)
    }

    func forecast(exhaustsAt: Date, key: AlertKey) -> QuotaAlert {
        let reset = window.resetsAt.map { "，\(moment($0)) 才重置" } ?? ""
        let body = "按目前速度，预计 \(moment(exhaustsAt)) 用完\(reset)。现在已用 \(used)%。"
        return alert(.willExhaust, title: "\(name)预计提前用完", body: body, key: key)
    }

    func reset(key: AlertKey) -> QuotaAlert {
        let next = window.resetsAt.map { "，下次 \(moment($0)) 重置" } ?? ""
        return alert(.reset, title: "\(name)已重置", body: "现在已用 \(used)%\(next)。", key: key)
    }

    /// 快重置却还剩很多；速度的单位是百分点/小时。
    /// `blocked` 是会先被其他窗口卡住时的测算：这时加多快都用不完，要说清楚最多能用到多少。
    func leftover(
        projected: Double, needed: Double, current: Double, blocked: QuotaPace?, key: AlertKey
    ) -> QuotaAlert {
        let reset = window.resetsAt.map { "\(moment($0)) 重置。" } ?? ""
        let isIdle = current < QuotaPace.idlePerHour
        let waste = Int((QuotaThreshold.exhausted - projected).rounded())
        let status = isIdle ? "现在没有在用" : "照现在的速度会剩 \(waste)% 用不上"
        let finish =
            isIdle
            ? "每小时用掉 \(PaceFormat.speed(needed)) 才能用完" : "加快到 \(PaceFormat.times(needed / current))才能用完"
        return alert(
            .leftover, title: "\(name)快重置了，还剩 \(remaining)%",
            body: "\(reset)\(status)，\(blocked.map(limitedAdvice) ?? finish)。", key: key)
    }

    private func limitedAdvice(_ pace: QuotaPace) -> String {
        let other = pace.limit?.title ?? "其他额度"
        if pace.isStuck { return "\(other)会先用完，再加快也没用" }
        let faster =
            pace.goalMultiplier.map { "加快到 \(PaceFormat.times($0))" }
            ?? "每小时用掉 \(PaceFormat.speed(pace.goalPerHour)) "
        return "\(faster)能用到 \(Int(pace.goalPercent.rounded()))%，再快 \(other)就会先用完"
    }

    private func alert(_ kind: QuotaAlert.Kind, title: String, body: String, key: AlertKey) -> QuotaAlert {
        QuotaAlert(windowID: window.id, kind: kind, title: title, body: body, id: key.id)
    }

    /// 例如「今天 17:00」「明天 09:00」「1月2日 09:00」。
    private func moment(_ date: Date) -> String {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
        let time = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day
        switch days {
        case 0: return "今天 \(time)"
        case 1: return "明天 \(time)"
        default: return "\(parts.month ?? 0)月\(parts.day ?? 0)日 \(time)"
        }
    }
}
