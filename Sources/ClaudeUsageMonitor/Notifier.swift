import Contracts
import UserNotifications

/// 发送提醒。
@MainActor
protocol AlertSending {
    func send(_ alerts: [QuotaAlert])
}

/// 通过系统通知中心发送。第一次需要提醒时才向用户申请权限。
@MainActor
struct SystemNotifier: AlertSending {
    func send(_ alerts: [QuotaAlert]) {
        guard !alerts.isEmpty, Bundle.main.bundleIdentifier != nil else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            for alert in alerts {
                let content = UNMutableNotificationContent()
                content.title = alert.title
                content.body = alert.body
                content.sound = .default
                try? await center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: nil))
            }
        }
    }
}
