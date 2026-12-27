import SwiftUI

// MARK: - 单次聚会详情卡片（带领人调整与聚会任务）

/// 一次聚会摊开的样子：谁带、几点到几点、这次要做哪些事。
struct SessionCard: View {
    @Environment(UserData.self) private var user
    @Environment(Store.self) private var store
    let session: PlanSession
    let plan: StudyPlan
    @State private var newTask = ""
    @State private var assignTo: String?
    @State private var confirmDone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(dayLabel(session.date)).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
                Text(session.timeRange).font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                Spacer()
                Text(tr("第 {0}/{1} 次", session.index, session.total))
                    .font(.song(.subheadline, bold: true)).foregroundStyle(Palette.amberD)
                // 「标为查完」挪到卡片右上角：原来和查经/分享/进会议并排，现场容易误触（2026-09-23 定）
                Button { confirmDone = true } label: {
                    Image(systemName: session.done ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(session.done ? Palette.leafD : Palette.edge)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                // 经文本身就是入口（Josh 2026-09-22：「日程上点这个章，也可以进入这一章内容」）
                if let b = store.book(session.bookId), let c = session.chapters.first {
                    NavigationLink(value: ChapterKey(book: b, chapter: c, study: true)) {
                        Text(session.chapterLabel).font(.song(.title2, bold: true))
                            .foregroundStyle(session.done ? Palette.ink2 : Palette.ink)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(session.chapterLabel).font(.song(.title2, bold: true))
                        .foregroundStyle(session.done ? Palette.ink2 : Palette.ink)
                }
                Spacer(minLength: 0)
                if let b = store.book(session.bookId), let c = session.chapters.first {
                    NavigationLink(value: ChapterKey(book: b, chapter: c, study: true)) {
                        Text(tr("查经")).font(.song(.subheadline, bold: true)).foregroundStyle(Palette.clayD)
                            .lineLimit(1).fixedSize()
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .glassPill(solid: Palette.clayBg)
                    }
                    .buttonStyle(.plain)
                }
                PlanShareButton(text: PlanShare.text(session, plan: plan), label: tr("分享"))
                // 线上聚会：点一下直接跳会议 App（钉钉的链接是 universal link，装了钉钉就直接开）
                if let link = session.meeting {
                    Link(destination: link) {
                        HStack(spacing: 4) {
                            Image(systemName: "video.fill").font(.system(size: 12))
                            Text(tr("进会议")).font(.song(.subheadline, bold: true)).lineLimit(1).fixedSize()
                        }
                        .foregroundStyle(Palette.onClay)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .glassPill(tint: Palette.clay, solid: Palette.clay)
                    }
                    .buttonStyle(.plain)
                }
            }

            // 谁带 —— 默认按名单顺序轮，这里改只改这一次
            HStack(spacing: 8) {
                Text(tr("谁带")).font(.song(.subheadline, bold: true)).foregroundStyle(Palette.ink2)
                if plan.roster.isEmpty {
                    // 名单空的时候原来只显示「先建名单」四个字，却点不出建的地方（Josh 2026-09-22）
                    NavigationLink(value: RosterKey(planId: plan.id)) {
                        HStack(spacing: 4) {
                            Image(systemName: "person.badge.plus").font(.system(size: 11))
                            Text(tr("建名单")).font(.song(.subheadline, bold: true))
                        }
                        .foregroundStyle(Palette.clayD)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Palette.clayBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Text(tr("加了人才排得了轮流")).font(.song(.caption)).foregroundStyle(Palette.ink2)
                    Spacer(minLength: 0)
                } else {
                Menu {
                    Button(tr("按轮值{0}", rotationHint)) { user.setLeader(plan.id, session.key, nil) }
                    Button(tr("这次不排人")) { user.setLeader(plan.id, session.key, "") }
                    if !plan.roster.isEmpty { Divider() }
                    ForEach(plan.roster) { m in
                        Button(m.name) { user.setLeader(plan.id, session.key, m.id) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "person.fill").font(.system(size: 11))
                        Text(session.leaderName ?? tr("未排"))
                            .font(.song(.body, bold: true))
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(session.leaderName == nil ? Palette.ink2 : Palette.clayD)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(session.leaderName == nil ? Palette.clayBg.opacity(0.5) : Palette.clayBg,
                                in: Capsule())
                }
                if plan.leaderOverride?[session.key] != nil {
                    Text(tr("已换人")).font(.song(.caption)).foregroundStyle(Palette.amberD)
                }
                Spacer(minLength: 0)
                NavigationLink(value: RosterKey(planId: plan.id)) {
                    HStack(spacing: 3) {
                        Image(systemName: "person.2").font(.system(size: 10))
                        Text(tr("名单 {0} 人", plan.roster.count)).font(.song(.caption))
                    }
                    .foregroundStyle(Palette.amberD)
                }
                .buttonStyle(.plain)
                }
            }

            // 这个组有谁，以及这次点亮的是谁
            if !plan.roster.isEmpty {
                RosterStrip(plan: plan, highlight: session.leaderId, compact: true)
            }

            // 这次要做的事
            VStack(alignment: .leading, spacing: 6) {
                ForEach(session.tasks) { t in
                    HStack(spacing: 8) {
                        Button { user.toggleTask(plan.id, session.key, t.id) } label: {
                            Image(systemName: t.done ? "checkmark.square.fill" : "square")
                                .foregroundStyle(t.done ? Palette.leafD : Palette.edge)
                        }
                        .buttonStyle(.plain)
                        Text(t.text).font(.song(.body))
                            .foregroundStyle(t.done ? Palette.ink2 : Palette.ink)
                            .strikethrough(t.done, color: Palette.ink2)
                        if let n = plan.member(t.memberId)?.name {
                            Text(n).font(.song(.subheadline)).foregroundStyle(Palette.clayD)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Palette.clayBg, in: Capsule())
                        }
                        Spacer(minLength: 0)
                        Button { user.removeTask(plan.id, session.key, t.id) } label: {
                            Image(systemName: "xmark").font(.system(size: 10))
                                .foregroundStyle(Palette.edge)
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 8) {
                    TextField(tr("加一件事（点心、敬拜、代祷…）"), text: $newTask)
                        .font(.song(.body))
                        .textFieldStyle(.plain)
                        .onSubmit(add)
                    if !plan.roster.isEmpty {
                        Menu {
                            Button(tr("不指定人")) { assignTo = nil }
                            ForEach(plan.roster) { m in Button(m.name) { assignTo = m.id } }
                        } label: {
                            Text(plan.member(assignTo)?.name ?? tr("谁做"))
                                .font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                        }
                    }
                    Button(action: add) {
                        Image(systemName: "plus.circle.fill").foregroundStyle(Palette.clayD)
                    }
                    .buttonStyle(.plain)
                    .disabled(newTask.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(Palette.scripture, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(Gap.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).stroke(Parch.border, lineWidth: 1))
        .confirmationDialog(session.done ? tr("把这次改回没查完？") : tr("这次查完了？"),
                            isPresented: $confirmDone, titleVisibility: .visible) {
            Button(session.done ? tr("改回未完成") : tr("标为查完")) {
                withAnimation { user.toggleSessionDone(plan.id, session.key) }
            }
            Button(tr("取消"), role: .cancel) {}
        }
    }

    private var rotationHint: String {
        let order = plan.rotationOrder
        guard !order.isEmpty else { return "" }
        let id = order[(session.index - 1) % order.count]
        return plan.member(id).map { tr("（{0}）", $0.name) } ?? ""
    }

    private func add() {
        user.addTask(plan.id, session.key, newTask, assignTo)
        newTask = ""
    }
}
