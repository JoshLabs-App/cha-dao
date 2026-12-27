import SwiftUI

// MARK: - 查经日程月历、排期卡片与整轮详情页

/// 查经日程主页：**整月日历摊开在最上面**（Josh 2026-09-22），下面是选中那天的详情。
///
/// 日历合并**全部排期**——一个人可能同时带两个小组，月历要一眼看全，不该分两个页面看。
struct PlanListView: View {
    @Environment(UserData.self) private var user
    @Environment(Store.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var month: Date = PlanCal.cal.startOfDay(for: .now)
    @State private var selected: String?
    @State private var editing: StudyPlan?
    @State private var picking = false

    var body: some View {
        let all = user.allSessions
        let wide = hSize == .regular
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // iPad 横向空间够，就把「月历」和「选中那天」并排放（2026-09-23）
                if wide {
                    HStack(alignment: .top, spacing: 16) {
                        MonthGrid(month: $month, selected: $selected, sessions: all)
                            .frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 12) {
                            dayColumn(all)
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                } else {
                    MonthGrid(month: $month, selected: $selected, sessions: all)
                    dayColumn(all)
                }

                // 本月生日也在这儿提一句（Josh 2026-09-22），点进去是小组名单

                let births = user.people
                    .compactMap { m in m.birthdayInThisMonth.map { (m, $0) } }
                    .sorted { $0.1 < $1.1 }
                if !births.isEmpty {
                    NavigationLink(value: LibraryPage.people) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "birthday.cake").font(.system(size: 14))
                                .foregroundStyle(Palette.amberD)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(tr("本月生日")).font(.song(.subheadline, bold: true))
                                    .foregroundStyle(Palette.ink)
                                Text(births.map { m, d in
                                    "\(m.name) " + String(PlanCal.key(d).suffix(5))
                                }.joined(separator: " · "))
                                .font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                                .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                                .foregroundStyle(Palette.edge)
                        }
                        .padding(13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.amberBg.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }

                // 本月还有哪几次
                let mine = inMonth(all)
                if !mine.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr("本月 {0} 次", mine.count)).font(.song(.subheadline, bold: true))
                            .foregroundStyle(Palette.ink2).tracking(1.2)
                        ForEach(mine) { sn in
                            Button { withAnimation { selected = sn.key } } label: {
                                MonthLine(session: sn, on: sn.key == (selected ?? nextKey(all)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // 排期本身（改规则、看整轮、管名单）
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(tr("排期")).font(.song(.subheadline, bold: true))
                            .foregroundStyle(Palette.ink2).tracking(1.2)
                        Spacer()
                        NavigationLink(value: LibraryPage.people) {
                            HStack(spacing: 3) {
                                Image(systemName: "person.2").font(.system(size: 12))
                                Text(tr("小组名单")).font(.song(.subheadline))
                            }
                            .foregroundStyle(Palette.amberD)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(user.planList) { p in
                        NavigationLink(value: p) { PlanCard(plan: p) }
                            .buttonStyle(.plain)
                            // 发到群里：一段现成的话，组员不用装 App 也看得到（Josh 2026-09-22）
                            .contextMenu {
                                ShareLink(item: PlanShare.text(p)) {
                                    Label(tr("分享这一轮"), systemImage: "square.and.arrow.up")
                                }
                            }
                    }
                    Button { picking = true } label: {
                        VStack(spacing: 3) {
                            Label(tr("新建排期"), systemImage: "plus")
                                .font(.song(.headline)).foregroundStyle(Palette.clayD)
                            // 一周里可以有好几份：周二的组、周四的组、各查各的卷（Josh 2026-09-22）
                            Text(tr("一个小组一份：时间、书卷、名单各自独立"))
                                .font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .glassPill(solid: Palette.clayBg)
                    }
                    .buttonStyle(.plain)
                }
            }
            .readableWidth(wide ? Layout.wide : Layout.readable)
            .padding(16)
        }
        .background(ParchmentBackground().ignoresSafeArea())
        .softScrollEdge()
        .navigationTitle(tr("查经日程"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $picking) {
            BookChooser { b in
                var p = StudyPlan.new(book: b)
                p.updated = .now
                editing = p
            }
        }
        .sheet(item: $editing) { p in PlanEditor(plan: p) }
        .onAppear { if selected == nil, let k = nextKey(all) { month = keyDate(k, all) ?? month } }
    }

    /// 选中那天的聚会（一天可能有两个小组）
    @ViewBuilder private func dayColumn(_ all: [PlanSession]) -> some View {
        let day = selected ?? nextKey(all)
        let today = all.filter { $0.key == day }
        if today.isEmpty {
            Text(selected == nil ? tr("还没有排期。下面新建一份，整轮日期会自动排开。") : tr("这一天没有安排。"))
                .font(.song(.body)).foregroundStyle(Palette.ink2)
                .padding(.horizontal, 2)
        } else {
            ForEach(today) { sn in
                if let plan = user.plans[sn.planId] {
                    SessionCard(session: sn, plan: plan)
                }
            }
        }
    }

    /// 没点任何一天时，默认摊开「下一次」
    private func nextKey(_ all: [PlanSession]) -> String? {
        let today = PlanCal.cal.startOfDay(for: .now)
        return (all.first { !$0.done && $0.date >= today } ?? all.last)?.key
    }

    private func keyDate(_ k: String, _ all: [PlanSession]) -> Date? {
        all.first { $0.key == k }?.date
    }

    private func inMonth(_ all: [PlanSession]) -> [PlanSession] {
        let c = PlanCal.cal
        return all.filter { c.isDate($0.date, equalTo: month, toGranularity: .month) }
    }
}

/// 「本月 N 次」里的一行：日期 + 经文 + 谁带。
struct MonthLine: View {
    @Environment(Store.self) private var store
    let session: PlanSession
    let on: Bool
    var body: some View {
        HStack(spacing: 10) {
            Text(dayLabel(session.date)).font(.song(.subheadline, bold: true))
                .foregroundStyle(session.done ? Palette.ink2 : Palette.clayD)
                .frame(width: 92, alignment: .leading)
            if let b = store.book(session.bookId), let c = session.chapters.first {
                NavigationLink(value: ChapterKey(book: b, chapter: c, study: true)) {
                    Text(session.chapterLabel).font(.song(.body))
                        .foregroundStyle(session.done ? Palette.ink2 : Palette.ink)
                        .underline(color: Palette.edge)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text(session.chapterLabel).font(.song(.body))
                    .foregroundStyle(session.done ? Palette.ink2 : Palette.ink)
            }
            Spacer(minLength: 0)
            if let n = session.leaderName {
                Text(n).font(.song(.subheadline)).foregroundStyle(Palette.clayD)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Palette.clayBg, in: Capsule())
            }
            if session.done {
                Image(systemName: "checkmark.circle.fill").font(.body).foregroundStyle(Palette.leafD)
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 11)
        .background(on ? Palette.clayBg.opacity(0.6) : Parch.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? Palette.clay.opacity(0.5) : Parch.border, lineWidth: 1))
    }
}

/// 列表上的一条：进度 + 下一次是什么时候、带哪几章。
struct PlanCard: View {
    let plan: StudyPlan
    var body: some View {
        let ss = PlanCal.sessions(plan)
        let doneCount = ss.filter(\.done).count
        let next = ss.first { !$0.done }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(plan.name).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
                Spacer()
                Text("\(doneCount)/\(ss.count)").font(.song(.subheadline, bold: true)).foregroundStyle(Palette.amberD)
            }
            ProgressView(value: ss.isEmpty ? 0 : Double(doneCount) / Double(ss.count))
                .tint(Palette.clay)
            if let n = next {
                Text(tr("下次 {0}{1} · {2}", dayLabel(n.date), plan.timeLabel, n.chapterLabel))
                    .font(.song(.body)).foregroundStyle(Palette.ink2)
            } else {
                Text(tr("整轮已查完")).font(.song(.body)).foregroundStyle(Palette.leafD)
            }
            Text(everyNWeeksLabel(plan.everyNWeeks)
                 + tr("{0} {1} · 每次 {2} 章", plan.weekdayLabel, plan.timeRangeLabel, plan.perSession))
                .font(.song(.subheadline)).foregroundStyle(Palette.ink2)
            // 这个组有哪些人、下次轮到谁，一眼看见（Josh 2026-09-22：「每小组名单，展示出来，可视化」）
            RosterStrip(plan: plan, highlight: next?.leaderId, compact: true)
                .padding(.top, 2)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }
}

/// 一份排期的日历 + 全部聚会。
struct PlanDetailView: View {
    @Environment(UserData.self) private var user
    @Environment(Store.self) private var store
    let plan: StudyPlan
    @State private var month: Date = PlanCal.cal.startOfDay(for: .now)
    @State private var editing = false

    var body: some View {
        // 从 user 里重新取一份：编辑之后要跟着变
        let p = user.plans[plan.id] ?? plan
        let ss = PlanCal.sessions(p)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(tr("小组名单")).font(.song(.subheadline, bold: true))
                            .foregroundStyle(Palette.ink2).tracking(1.2)
                        Spacer()
                        if let n = ss.first(where: { !$0.done })?.leaderName {
                            Text(tr("下次 {0} 带", n)).font(.song(.subheadline)).foregroundStyle(Palette.clayD)
                        }
                    }
                    RosterStrip(plan: p, highlight: ss.first(where: { !$0.done })?.leaderId)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
                }
                MonthGrid(month: $month, sessions: ss)
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("全部 {0} 次", ss.count)).font(.song(.caption, bold: true))
                        .foregroundStyle(Palette.ink2).tracking(1.2)
                    ForEach(ss) { s in SessionRow(session: s, plan: p) }
                }
            }
            .readableWidth()
            .padding(16)
        }
        .background(ParchmentBackground().ignoresSafeArea())
        .navigationTitle(p.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                PlanShareButton(text: PlanShare.text(p), compact: true)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(tr("编辑排期"), systemImage: "slider.horizontal.3") { editing = true }
                    NavigationLink(value: RosterKey(planId: p.id)) {
                        Label(tr("小组名单"), systemImage: "person.2")
                    }
                    Button(tr("删除排期"), systemImage: "trash", role: .destructive) { user.removePlan(p.id) }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $editing) { PlanEditor(plan: p) }
        // 日历默认停在「下一次」那个月：整轮可能几个月后才开始，停在当月是空的
        .onAppear {
            if let n = ss.first(where: { !$0.done }) ?? ss.first { month = n.date }
        }
    }
}

/// 一个月的格子：有聚会的那天标出经文和谁带，今天描一圈，点一天就摊开那天。
struct MonthGrid: View {
    @Environment(\.horizontalSizeClass) private var hSize
    @Binding var month: Date
    var selected: Binding<String?>? = nil
    let sessions: [PlanSession]

    /// iPhone 上月历不能占掉半屏 —— 下面还有当天的安排要看（Josh 2026-09-23 在真机上看到被主菜单挡住）
    private var cellHeight: CGFloat { hSize == .regular ? 76 : 56 }
    private var showsLeader: Bool { hSize == .regular }

    var body: some View {
        let cal = PlanCal.cal
        let first = cal.date(from: cal.dateComponents([.year, .month], from: month)) ?? month
        let days = cal.range(of: .day, in: .month, for: first)?.count ?? 30
        let lead = cal.component(.weekday, from: first) - 1
        let byDay = Dictionary(grouping: sessions, by: \.key)
        let todayKey = PlanCal.key(.now)

        VStack(spacing: 10) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                Spacer()
                Text(title(first)).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
            }
            .foregroundStyle(Palette.ink2)
            HStack(spacing: 0) {
                ForEach(PlanCal.weekdayNames, id: \.self) { n in
                    Text(n).font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                        .frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7), spacing: 5) {
                ForEach(0..<(lead + days), id: \.self) { i in
                    if i < lead {
                        Color.clear.frame(height: cellHeight)
                    } else {
                        let day = cal.date(byAdding: .day, value: i - lead, to: first) ?? first
                        let k = PlanCal.key(day)
                        let here = byDay[k] ?? []
                        Button {
                            if !here.isEmpty { withAnimation { selected?.wrappedValue = k } }
                        } label: {
                            cell(day: i - lead + 1, here: here, today: k == todayKey,
                                 on: selected?.wrappedValue == k)
                        }
                        .buttonStyle(.plain)
                        .disabled(here.isEmpty)
                    }
                }
            }
        }
        .padding(14)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }

    /// 一格：日号 + 这天带哪一章 + 谁带。格子小，经文和人名各留一行，装不下就缩字。
    private func cell(day: Int, here: [PlanSession], today: Bool, on: Bool) -> some View {
        let s = here.first
        let allDone = !here.isEmpty && here.allSatisfy(\.done)
        return VStack(spacing: 1) {
            Text("\(day)").font(.system(size: showsLeader ? 17 : 15, weight: s != nil ? .bold : .regular))
                .foregroundStyle(s != nil ? Palette.ink : Palette.ink2)
            if let s {
                Text(s.chapters.first.map { "\(trShort(s.bookName)) \($0)" } ?? "")
                    .font(.system(size: showsLeader ? 12 : 10, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(allDone ? Palette.leafD : Palette.clayD)
                // 窄屏放不下第三行：谁带的信息在下面那张卡里写着
                if showsLeader {
                    Text(here.count > 1 ? tr("+{0} 场", here.count - 1) : (s.leaderName ?? " "))
                        .font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(Palette.ink2)
                } else if here.count > 1 {
                    Text("+\(here.count - 1)").font(.system(size: 9)).foregroundStyle(Palette.ink2)
                }
            }
        }
        .frame(maxWidth: .infinity).frame(height: cellHeight)
        .background {
            if s != nil {
                RoundedRectangle(cornerRadius: 8).fill(allDone ? Palette.leafBg : Palette.clayBg)
            }
        }
        .overlay {
            if on {
                RoundedRectangle(cornerRadius: 8).stroke(Palette.clay, lineWidth: 2)
            } else if today {
                RoundedRectangle(cornerRadius: 8).stroke(Palette.amberD, lineWidth: 1.5)
            }
        }
    }

    private func shift(_ n: Int) {
        withAnimation { month = PlanCal.cal.date(byAdding: .month, value: n, to: month) ?? month }
    }

    private func title(_ d: Date) -> String {
        let c = PlanCal.cal.dateComponents([.year, .month], from: d)
        return tr("{0} 年 {1} 月", c.year ?? 0, c.month ?? 0)
    }
}
