import SwiftUI
import UserNotifications

// MARK: - 带组提醒
//
// Josh 2026-09-22：「要提示」。排期能排、能打勾，但真正带组靠的是到点会响。
// 每一次聚会挂四条：
//   提前 3 天 / 2 天 / 1 天，同一时间 —— 备课提醒（Josh 2026-09-22：「备课提醒需要3天 2天 1天，3次」）
//   当天提前 N 分钟 —— 给出门/开机用的
// 轮到谁带就写进提醒正文里，一眼知道这次是不是自己。
//
// iOS 最多挂 64 条待发通知，一次聚会占四条，所以只挂**最近的**那些
// （每份排期取未来 6 次，总量封顶 56 条），每次改排期都整体重挂一遍——排期一改，旧的日期就作废了。

enum PlanNotify {
    static let prefix = "plan-"
    /// 一份排期最多往前挂几次；一次占四条，总量还有 56 条的封顶
    static let perPlan = 6
    /// 备课提醒提前几天（Josh 2026-09-22 定）
    static let aheadDays = [3, 2, 1]
    static let maxTotal = 56

    /// 问一次权限。已经问过就直接返回之前的结果，不会再弹。
    @discardableResult
    static func ask() async -> Bool {
        let c = UNUserNotificationCenter.current()
        let s = await c.notificationSettings()
        switch s.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default:
            return (try? await c.requestAuthorization(options: [.alert, .sound])) ?? false
        }
    }

    static func status() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// 按现在的排期重挂全部提醒。改排期、打勾、删排期、App 启动时都调它。
    static func refresh(_ plans: [StudyPlan]) {
        // 模拟器截图时不挂通知，否则授权弹窗会挡住画面
        guard ProcessInfo.processInfo.environment["CHADAO_SHOT"] == nil else { return }
        Task {
            let c = UNUserNotificationCenter.current()
            let old = await c.pendingNotificationRequests()
                .map(\.identifier).filter { $0.hasPrefix(prefix) }
            c.removePendingNotificationRequests(withIdentifiers: old)

            let wanted = plans.filter { $0.remindOn }
            guard !wanted.isEmpty, await ask() else { return }

            let now = Date()
            var made = 0
            for p in wanted {
                let coming = PlanCal.sessions(p)
                    .filter { !$0.done && $0.date > now }
                    .prefix(perPlan)
                for s in coming {
                    guard made < maxTotal else { return }
                    // 谁带写进正文：轮到别人时也知道这次不用自己准备
                    let who = s.leaderName.map { tr("，这次 {0} 带", $0) } ?? ""
                    // 备课提醒：提前 3 天、2 天、1 天各一次，都在聚会那个钟点
                    for d in aheadDays {
                        guard made < maxTotal else { return }
                        guard let when = PlanCal.cal.date(byAdding: .day, value: -d, to: s.date), when > now
                        else { continue }
                        add(id: "\(prefix)\(p.id)-\(s.key)-d\(d)", at: when,
                            title: d == 1 ? tr("明天查经：{0}", s.chapterLabel) : tr("{0} 天后查经：{1}", d, s.chapterLabel),
                            body: tr("{0} · 第 {1}/{2} 次 · {3}{4}，该备课了", p.name, s.index, s.total, p.timeRangeLabel, who))
                        made += 1
                    }
                    // 当天：提前 N 分钟
                    if let d = PlanCal.cal.date(byAdding: .minute, value: -p.remindAheadMinutes, to: s.date), d > now {
                        add(id: "\(prefix)\(p.id)-\(s.key)-b", at: d,
                            title: tr("{0}查经：{1}", aheadLabel(p.remindAheadMinutes), s.chapterLabel),
                            body: tr("{0} · 第 {1}/{2} 次{3}", p.name, s.index, s.total, who))
                        made += 1
                    }
                }
            }
        }
    }

    static func aheadLabel(_ m: Int) -> String {
        m % 60 == 0 ? tr("{0} 小时后", m / 60) : tr("{0} 分钟后", m)
    }

    private static func add(id: String, at date: Date, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let comps = PlanCal.cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let req = UNNotificationRequest(identifier: id, content: content,
                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        UNUserNotificationCenter.current().add(req)
    }
}

extension StudyPlan {
    /// 提醒默认开着（Josh 2026-09-22：「要提示」）。旧数据里没有这个字段，当开处理。
    var remindOn: Bool { remind ?? true }
    var remindAheadMinutes: Int { remindAhead ?? 60 }
}
