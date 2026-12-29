import Contracts

/// 运行情况的说法，总览、运行中页和菜单栏共用。
public enum RunningText {
    /// 正在工作、但还不知道用哪个模型的任务说明；没有时返回 nil。
    public static func unidentified(_ snapshot: RunningSnapshot) -> String? {
        let count = snapshot.unidentified
        guard count > 0 else { return nil }
        return "\(snapshot.busyByModel.isEmpty ? "有" : "另有") \(count) 个任务刚启动，还不知道用哪个模型"
    }
}
