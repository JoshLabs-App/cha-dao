import SwiftUI

// MARK: - 把排期分享出去
//
// Josh 2026-09-22：小组共享**先做第一步** —— 生成一段现成的话，走系统分享发到微信 / 钉钉群。
// 组员不用装这个 App 就看得到，也不需要账号、不需要后端。
//
// 只带「什么时候、查哪章、谁带、会议链接」；**名单里的电话和生日不带出去** ——
// 那是私人信息，发到群里就收不回来了。

enum PlanShare {
    /// 一整轮（或接下来几次）
    static func text(_ plan: StudyPlan, upcoming: Int = 6) -> String {
        let all = PlanCal.sessions(plan)
        let next = all.filter { !$0.done && $0.date >= PlanCal.cal.startOfDay(for: .now) }
        var lines = [tr("【{0}】", plan.name)]
        lines.append(everyNWeeksLabel(plan.everyNWeeks) + tr("{0} {1}", plan.weekdayLabel, plan.timeRangeLabel))

        if let n = next.first {
            lines.append("")
            lines.append(tr("下次：{0} {1}", dayLabel(n.date), plan.timeRangeLabel))
            lines.append(tr("经文：{0}", n.chapterLabel))
            if let who = n.leaderName { lines.append(tr("带领：{0}", who)) }
            if let link = plan.meetingURL?.trimmingCharacters(in: .whitespacesAndNewlines), !link.isEmpty {
                lines.append(tr("会议：{0}", link))
            }
        } else {
            lines.append("")
            lines.append(tr("这一轮已经查完了。"))
        }

        let rest = next.dropFirst().prefix(upcoming)
        if !rest.isEmpty {
            lines.append("")
            lines.append(tr("接下来："))
            for s in rest {
                let who = s.leaderName.map { " · \($0)" } ?? ""
                lines.append("\(shortDate(s.date)) \(s.chapterLabel)\(who)")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// 单独一次
    static func text(_ s: PlanSession, plan: StudyPlan) -> String {
        var lines = [tr("【{0}】{1} {2}", plan.name, dayLabel(s.date), s.timeRange)]
        lines.append(tr("经文：{0}（第 {1}/{2} 次）", s.chapterLabel, s.index, s.total))
        if let who = s.leaderName { lines.append(tr("带领：{0}", who)) }
        let jobs = s.tasks.filter { !$0.text.isEmpty }
        if !jobs.isEmpty {
            lines.append(tr("分工：") + jobs.map { t in
                let who = plan.member(t.memberId)?.name
                return who.map { tr("{0}（{1}）", t.text, $0) } ?? t.text
            }.joined(separator: tr("、")))
        }
        if let link = plan.meetingURL?.trimmingCharacters(in: .whitespacesAndNewlines), !link.isEmpty {
            lines.append(tr("会议：{0}", link))
        }
        return lines.joined(separator: "\n")
    }

    /// 「9/24（周三）」
    static func shortDate(_ d: Date) -> String {
        let c = PlanCal.cal.dateComponents([.month, .day, .weekday], from: d)
        return tr("{0}/{1}（周{2}）", c.month ?? 0, c.day ?? 0, PlanCal.weekdayNames[(c.weekday ?? 1) - 1])
    }
}

/// 分享按钮：一颗图标，点开就是系统分享面板。
struct PlanShareButton: View {
    let text: String
    var label = tr("分享")
    var compact = false

    var body: some View {
        ShareLink(item: text) {
            if compact {
                Image(systemName: "square.and.arrow.up").font(.system(size: 13))
                    .foregroundStyle(Palette.amberD)
            } else {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 12))
                    Text(label).font(.song(.subheadline, bold: true)).lineLimit(1).fixedSize()
                }
                .foregroundStyle(Palette.clayD)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .glassPill(solid: Palette.clayBg)
            }
        }
        .buttonStyle(.plain)
    }
}
