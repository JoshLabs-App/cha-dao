import SwiftUI

// MARK: - 排期编辑器、选书卷弹层与首页下次带组卡片

/// 聚会列表里的一条：点「查经」直接进那一章。
struct SessionRow: View {
    @Environment(UserData.self) private var user
    @Environment(Store.self) private var store
    let session: PlanSession
    let plan: StudyPlan

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 1) {
                Text(tr("第 {0} 次", session.index)).font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.ink2)
                Text(dayLabel(session.date)).font(.song(.caption, bold: true))
                    .foregroundStyle(session.done ? Palette.ink2 : Palette.clayD)
            }
            .frame(width: 66)
            VStack(alignment: .leading, spacing: 2) {
                if let b = store.book(session.bookId), let c = session.chapters.first {
                    NavigationLink(value: ChapterKey(book: b, chapter: c, study: true)) {
                        Text(session.chapterLabel).font(.song(.body, bold: true))
                            .foregroundStyle(session.done ? Palette.ink2 : Palette.ink)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(session.chapterLabel).font(.song(.body, bold: true))
                        .foregroundStyle(session.done ? Palette.ink2 : Palette.ink)
                }
                HStack(spacing: 6) {
                    Text(plan.timeRangeLabel).font(.song(.caption)).foregroundStyle(Palette.ink2)
                    if let n = session.leaderName {
                        Text(n).font(.song(.caption)).foregroundStyle(Palette.clayD)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Palette.clayBg, in: Capsule())
                    }
                    if !session.tasks.isEmpty {
                        Text(tr("{0}/{1} 件事", session.tasks.filter(\.done).count, session.tasks.count))
                            .font(.song(.caption)).foregroundStyle(Palette.ink2)
                    }
                }
            }
            Spacer(minLength: 0)
            if let b = store.book(session.bookId), let c = session.chapters.first {
                NavigationLink(value: ChapterKey(book: b, chapter: c, study: true)) {
                    Text(tr("查经")).font(.song(.caption, bold: true)).foregroundStyle(Palette.clayD)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Palette.clayBg, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Button {
                withAnimation { user.toggleSessionDone(plan.id, session.key) }
            } label: {
                Image(systemName: session.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20)).foregroundStyle(session.done ? Palette.leafD : Palette.edge)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
        .opacity(session.done ? 0.62 : 1)
    }
}

/// 新建 / 编辑排期。
struct PlanEditor: View {
    @Environment(UserData.self) private var user
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var p: StudyPlan
    @State private var picking = false
    @State private var denied = false
    @State private var path = NavigationPath()

    /// 名单以**存盘的那份**为准：从名单页回来时本地这份 `p` 里的还是旧的
    private var roster: [Member] { (user.plans[p.id] ?? p).roster }

    init(plan: StudyPlan) { _p = State(initialValue: plan) }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section(tr("小组")) {
                    TextField(tr("名称"), text: $p.name)
                    // 名单入口放在这儿，新建的排期点进去会先存一份（不然名单没处可挂）
                    Button {
                        user.savePlan(p)
                        path.append(RosterKey(planId: p.id))
                    } label: {
                        HStack {
                            Label(tr("小组名单"), systemImage: "person.2").foregroundStyle(Palette.ink)
                            Spacer()
                            Text(roster.isEmpty ? tr("还没有人") : tr("{0} 人", roster.count))
                                .foregroundStyle(Palette.ink2)
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Palette.edge)
                        }
                    }
                    Button { picking = true } label: {
                        HStack {
                            Text(tr("书卷")).foregroundStyle(Palette.ink)
                            Spacer()
                            Text(tr(p.bookName)).foregroundStyle(Palette.ink2)
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Palette.edge)
                        }
                    }
                }
                Section(tr("查哪些章")) {
                    Stepper(tr("从第 {0} 章", p.fromChapter), value: $p.fromChapter, in: 1...max(1, chapters))
                    Stepper(tr("到第 {0} 章", p.toChapter), value: $p.toChapter, in: 1...max(1, chapters))
                    Stepper(tr("每次 {0} 章", p.perSession), value: $p.perSession, in: 1...10)
                    Text(tr("一共排 {0} 次", PlanCal.sessions(p).count))
                        .font(.song(.caption)).foregroundStyle(Palette.ink2)
                }
                Section(tr("什么时候聚")) {
                    DatePicker(tr("从哪天开始"), selection: $p.start, displayedComponents: .date)
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { wd in
                            let on = p.weekdays.contains(wd)
                            Button {
                                if on { p.weekdays.removeAll { $0 == wd } } else { p.weekdays.append(wd) }
                            } label: {
                                Text(PlanCal.weekdayNames[wd - 1])
                                    .font(.song(.subheadline, bold: on))
                                    .foregroundStyle(on ? Palette.onClay : Palette.ink2)
                                    .frame(maxWidth: .infinity).frame(height: 34)
                                    .background(on ? Palette.clay : Palette.clayBg.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Stepper(p.everyNWeeks == 1 ? tr("每周一次") : tr("每 {0} 周一次", p.everyNWeeks),
                            value: $p.everyNWeeks, in: 1...6)
                    DatePicker(tr("开始"), selection: minuteBinding(\.minute), displayedComponents: .hourAndMinute)
                    DatePicker(tr("结束"), selection: minuteBinding(\.endMinuteValue), displayedComponents: .hourAndMinute)
                }
                Section(tr("线上聚会")) {
                    TextField(tr("会议链接（钉钉 / 腾讯会议 / Zoom 都行）"),
                              text: Binding(get: { p.meetingURL ?? "" },
                                            set: { p.meetingURL = $0.isEmpty ? nil : $0 }))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .keyboardType(.URL)
                    if p.meetingLink != nil {
                        Text(tr("聚会卡片上会多一个「进会议」按钮，点了直接跳到会议 App。"))
                            .font(.song(.caption)).foregroundStyle(Palette.ink2)
                    }
                }

                Section(tr("提醒")) {
                    Toggle(tr("到点提醒我"), isOn: Binding(get: { p.remindOn }, set: { p.remind = $0 }))
                    if p.remindOn {
                        Picker(tr("当天提前"), selection: Binding(get: { p.remindAheadMinutes },
                                                          set: { p.remindAhead = $0 })) {
                            Text(tr("15 分钟")).tag(15)
                            Text(tr("30 分钟")).tag(30)
                            Text(tr("1 小时")).tag(60)
                            Text(tr("2 小时")).tag(120)
                        }
                        Text(tr("另外聚会前 3 天、2 天、1 天各提醒一次备课（Josh 2026-09-22 定）。"))
                            .font(.song(.caption)).foregroundStyle(Palette.ink2)
                        if denied {
                            Text(tr("系统通知被关掉了 —— 到「设置 → 通知 → 查到」打开才收得到。"))
                                .font(.song(.caption)).foregroundStyle(Palette.clayD)
                        }
                    }
                }
            }
            .navigationTitle(tr("排期"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(tr("取消")) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("保存")) {
                        // 名单是在另一页改的，保存时要把存盘那份接回来，别用本地的旧值覆盖掉
                        if let saved = user.plans[p.id] {
                            p.members = saved.members
                            p.rotation = saved.rotation
                            p.leaderOverride = saved.leaderOverride
                            p.tasks = saved.tasks
                            p.done = saved.done
                        }
                        p.updated = .now
                        user.savePlan(p)
                        dismiss()
                    }
                    .font(.song(.body, bold: true))
                    .disabled(p.weekdays.isEmpty)
                }
            }
            .sheet(isPresented: $picking) {
                BookChooser { b in
                    p.bookId = b.id; p.bookName = b.name
                    p.fromChapter = 1; p.toChapter = b.chapters
                }
            }
            .navigationDestination(for: RosterKey.self) { MembersView(planId: $0.planId) }
            .task { denied = await PlanNotify.status() == .denied }
            .onChange(of: p.remindOn) { _, on in
                // 打开开关的当下就问权限，别等到保存完才弹
                if on { Task { _ = await PlanNotify.ask(); denied = await PlanNotify.status() == .denied } }
            }
        }
    }

    private var chapters: Int { store.book(p.bookId)?.chapters ?? 1 }

    /// 「当天第几分钟」和 DatePicker 之间的桥
    private func minuteBinding(_ path: WritableKeyPath<StudyPlan, Int>) -> Binding<Date> {
        Binding(
            get: { PlanCal.cal.date(byAdding: .minute, value: p[keyPath: path],
                                    to: PlanCal.cal.startOfDay(for: .now)) ?? .now },
            set: { d in
                let c = PlanCal.cal.dateComponents([.hour, .minute], from: d)
                p[keyPath: path] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            })
    }
}

/// 选书卷的小弹层（新建排期、换书卷都用它）。
struct BookChooser: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let pick: (BookInfo) -> Void

    var body: some View {
        NavigationStack {
            List(store.books) { b in
                Button {
                    pick(b)
                    dismiss()
                } label: {
                    HStack {
                        Text(tr(b.name)).foregroundStyle(Palette.ink)
                        Spacer()
                        Text(tr("{0} 章", b.chapters)).font(.song(.caption)).foregroundStyle(Palette.ink2)
                    }
                }
            }
            .navigationTitle(tr("选书卷"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tr("关闭")) { dismiss() } } }
        }
    }
}

/// 「9月24日 周三」这种短日期，列表和卡片共用。
func dayLabel(_ d: Date) -> String {
    let cal = PlanCal.cal
    let c = cal.dateComponents([.month, .day, .weekday], from: d)
    let wd = PlanCal.weekdayNames[(c.weekday ?? 1) - 1]
    let days = cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: cal.startOfDay(for: d)).day ?? 0
    switch days {
    case 0: return tr("今天 周{0}", wd)
    case 1: return tr("明天 周{0}", wd)
    default: return tr("{0}/{1} 周{2}", c.month ?? 0, c.day ?? 0, wd)
    }
}

/// 首页那张「下次带组」卡。
struct NextSessionCard: View {
    @Environment(UserData.self) private var user
    @Environment(Store.self) private var store
    let session: PlanSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("第 {0}/{1} 次 · {2}", session.index, session.total, session.planName))
                    .font(.song(.footnote, bold: true)).foregroundStyle(Palette.amberD)
                Spacer()
                Text(dayLabel(session.date)).font(.song(.footnote, bold: true))
                    .foregroundStyle(Palette.clayD)
            }
            if let b = store.book(session.bookId), let c = session.chapters.first {
                NavigationLink(value: ChapterKey(book: b, chapter: c, study: true)) {
                    Text(session.chapterLabel).font(.song(.title3, bold: true))
                        .foregroundStyle(Palette.ink).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text(session.chapterLabel).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
            }
            HStack(spacing: 10) {
                if let b = store.book(session.bookId), let c = session.chapters.first {
                    NavigationLink(value: ChapterKey(book: b, chapter: c, study: true)) {
                        Text(tr("去查经")).font(.song(.subheadline, bold: true))
                            .foregroundStyle(Palette.onClay)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Palette.clay, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if let link = session.meeting {
                    Link(destination: link) {
                        HStack(spacing: 4) {
                            Image(systemName: "video.fill").font(.system(size: 14))
                            Text(tr("进会议")).font(.song(.subheadline, bold: true)).lineLimit(1).fixedSize()
                        }
                        .foregroundStyle(Palette.clayD)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Palette.clayBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                NavigationLink(value: LibraryPage.plans) {
                    Text(tr("看日历")).font(.song(.subheadline))
                        .foregroundStyle(Palette.clayD)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Palette.clayBg, in: Capsule())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }
}
