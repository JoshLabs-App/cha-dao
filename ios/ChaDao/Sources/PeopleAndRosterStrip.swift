import SwiftUI

// MARK: - 人物详情页、人员总名单与名单可视化流式条

/// 导航用：点名单上的人进他的「人物页」。
/// `planId` 有值 = 改的是那个组名单里的这个人；为空 = 改的是总名单里的人。
struct PersonKey: Hashable {
    var planId: String?
    var memberId: String
}

/// 人物页：一个人的全部信息都在这儿改（Josh 2026-09-22：「点名单的人，就可以去到人物页，
/// 去设置人的相关信息」）。原来是个弹层，改成一页 —— 信息多了弹层装不下，也不好回看。
struct PersonView: View {
    @Environment(UserData.self) private var user
    @Environment(\.dismiss) private var dismiss
    let key: PersonKey
    @State private var m: Member?
    @State private var loaded = false

    var body: some View {
        Form {
            if let member = m {
                Section {
                    HStack(spacing: 14) {
                        MemberAvatar(name: member.name, tint: Palette.clayD, on: true, size: 54)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(member.name).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
                            if let b = member.birthdayLabel {
                                Text(tr("生日 ") + b + (member.daysToBirthday.map { " · " + birthdayHint($0) } ?? ""))
                                    .font(.song(.caption)).foregroundStyle(Palette.ink2)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section(tr("怎么称呼 / 怎么联系")) {
                    TextField(tr("名字"), text: bind(\.name, ""))
                    TextField(tr("电话"), text: bindOpt(\.phone)).keyboardType(.phonePad)
                    TextField(tr("微信 / 邮箱"), text: bindOpt(\.contact))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField(tr("备注（怎么认识的、要为他记得什么）"), text: bindOpt(\.note), axis: .vertical)
                        .lineLimit(1...4)
                }

                birthdaySection(member)

                if let pid = key.planId, let p = user.plans[pid] {
                    let isGuest = p.guestList.contains { $0.id == member.id }
                    Section(tr("在这个组里")) {
                        Picker(tr("身份"), selection: Binding(
                            get: { !isGuest },
                            set: { user.moveMember(pid, member.id, toFixed: $0) })) {
                            Text(tr("固定成员")).tag(true)
                            Text(tr("非固定")).tag(false)
                        }
                        .pickerStyle(.segmented)
                        if !isGuest {
                            let isLeader = p.leaders.contains { $0.id == member.id }
                            Toggle(tr("在带领轮值里"), isOn: Binding(
                                get: { isLeader },
                                set: { on in
                                    var ids = p.leaders.map(\.id)
                                    if on { ids.append(member.id) } else { ids.removeAll { $0 == member.id } }
                                    user.saveLeaders(pid, ids)
                                }))
                        }
                    }
                }

                Section(tr("在哪些组")) {
                    let groups = user.plans.values.filter { p in p.everyone.contains { $0.name == member.name } }
                    if groups.isEmpty {
                        Text(tr("还没进任何一个组")).font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                    } else {
                        ForEach(groups.sorted { $0.name < $1.name }) { p in
                            let isLeader = p.leaders.contains { $0.name == member.name }
                            let isGuest = p.guestList.contains { $0.name == member.name }
                            HStack {
                                Text(p.name).foregroundStyle(Palette.ink)
                                Spacer()
                                Text(isLeader ? tr("带领轮值中") : (isGuest ? tr("非固定") : tr("固定成员")))
                                    .font(.song(.caption))
                                    .foregroundStyle(isLeader ? Palette.clayD : Palette.ink2)
                            }
                        }
                    }
                }

                Section {
                    Button(role: .destructive) { remove() } label: {
                        Text(key.planId == nil ? tr("从总名单删掉") : tr("从这个组移出"))
                    }
                }
            } else {
                Text(tr("这个人已经不在名单里了")).foregroundStyle(Palette.ink2)
            }
        }
        .navigationTitle(m?.name ?? tr("成员"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            m = lookup()
        }
        .onDisappear { save() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(tr("保存")) { save() }.font(.song(.body, bold: true))
            }
        }
    }

    @ViewBuilder private func birthdaySection(_ member: Member) -> some View {
        let has = member.birthMonth != nil && member.birthDay != nil
        Section(tr("生日")) {
            Toggle(tr("填生日"), isOn: Binding(
                get: { has },
                set: { on in
                    if on {
                        let c = PlanCal.cal.dateComponents([.month, .day], from: .now)
                        m?.birthMonth = c.month; m?.birthDay = c.day
                    } else {
                        m?.birthMonth = nil; m?.birthDay = nil; m?.birthYear = nil
                    }
                }))
            if has {
                Picker(tr("历法"), selection: Binding(get: { member.isLunar }, set: { m?.birthLunar = $0 })) {
                    Text(tr("国历")).tag(false)
                    Text(tr("农历")).tag(true)
                }
                .pickerStyle(.segmented)

                Picker(tr("月"), selection: Binding(get: { member.birthMonth ?? 1 }, set: { m?.birthMonth = $0 })) {
                    ForEach(1...12, id: \.self) { i in
                        Text(member.isLunar ? Lunar.monthName(i) : tr("{0} 月", i)).tag(i)
                    }
                }
                Picker(tr("日"), selection: Binding(get: { member.birthDay ?? 1 }, set: { m?.birthDay = $0 })) {
                    ForEach(1...30, id: \.self) { i in
                        Text(member.isLunar ? Lunar.dayName(i) : tr("{0} 日", i)).tag(i)
                    }
                }
                Toggle(tr("记得是哪一年"), isOn: Binding(
                    get: { member.birthYear != nil },
                    set: { on in m?.birthYear = on ? (PlanCal.cal.component(.year, from: .now) - 30) : nil }))
                if member.birthYear != nil {
                    Picker(tr("年"), selection: Binding(get: { member.birthYear ?? 1990 }, set: { m?.birthYear = $0 })) {
                        let thisYear = PlanCal.cal.component(.year, from: .now)
                        ForEach((thisYear - 100)...thisYear, id: \.self) { y in Text("\(y)").tag(y) }
                    }
                }
            }
        }
    }

    // MARK: 存取

    private func lookup() -> Member? {
        if let pid = key.planId {
            return user.plans[pid]?.everyone.first { $0.id == key.memberId }
        }
        return user.people.first { $0.id == key.memberId }
    }

    private func bind(_ path: WritableKeyPath<Member, String>, _ fallback: String) -> Binding<String> {
        Binding(get: { m?[keyPath: path] ?? fallback }, set: { m?[keyPath: path] = $0 })
    }

    private func bindOpt(_ path: WritableKeyPath<Member, String?>) -> Binding<String> {
        Binding(get: { m?[keyPath: path] ?? "" }, set: { m?[keyPath: path] = $0.isEmpty ? nil : $0 })
    }

    private func save() {
        guard let member = m, !member.name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if let pid = key.planId {
            user.updateMember(pid, member)
        } else {
            user.updatePerson(member)
        }
    }

    private func remove() {
        if let pid = key.planId, let p = user.plans[pid] {
            if p.guestList.contains(where: { $0.id == key.memberId }) {
                user.saveGuests(pid, p.guestList.filter { $0.id != key.memberId })
                m = nil
                dismiss()
                return
            }
            let list = p.roster.filter { $0.id != key.memberId }
            user.saveRoster(pid, members: list, rotation: p.leaders.map(\.id).filter { $0 != key.memberId })
        } else if let i = user.people.firstIndex(where: { $0.id == key.memberId }) {
            user.removePerson(at: IndexSet(integer: i))
        }
        m = nil
        dismiss()
    }
}

/// 小组人员总名单：不挂在任何一份排期下面，就是「我这边有这些人」。
/// 排期里的名单从这里挑人；这里删人不会动已经排好的轮值。
struct PeopleView: View {
    @Environment(UserData.self) private var user
    @State private var adding = ""

    var body: some View {
        List {
            // 本月生日顶到最上面（Josh 2026-09-22：「本月生日的也提示」）——过了的也列出来，
            // 免得「这个月谁过生日」只剩没到的那几个。农历生日按换算到的那一天归月。
            let month = user.people
                .compactMap { m in m.birthdayInThisMonth.map { (m, $0) } }
                .sorted { $0.1 < $1.1 }
            if !month.isEmpty {
                Section(tr("本月生日")) {
                    ForEach(month, id: \.0.id) { m, day in
                        let days = PlanCal.cal.dateComponents([.day],
                                                              from: PlanCal.cal.startOfDay(for: .now),
                                                              to: day).day ?? 0
                        HStack(spacing: 11) {
                            MemberAvatar(name: m.name, tint: Palette.amberD, on: days == 0)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.name).font(.song(.body)).foregroundStyle(Palette.ink)
                                Text((m.birthdayLabel ?? "") + " · " + birthdayHint(days))
                                    .font(.song(.caption))
                                    .foregroundStyle(days == 0 ? Palette.clayD : Palette.ink2)
                            }
                            Spacer(minLength: 0)
                            Text(PlanCal.key(day).suffix(5)).font(.song(.caption))
                                .foregroundStyle(Palette.ink2)
                        }
                    }
                }
            }

            Section(tr("所有人")) {
                if user.people.isEmpty {
                    Text(tr("还没有人。写进来之后，每份排期都能从这儿挑人。"))
                        .font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                } else {
                    ForEach(Array(user.people.enumerated()), id: \.element.id) { i, m in
                        NavigationLink(value: PersonKey(planId: nil, memberId: m.id)) {
                            HStack(spacing: 11) {
                                Text("\(i + 1)").font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Palette.ink2).frame(width: 20, alignment: .trailing)
                                MemberAvatar(name: m.name, tint: memberTint(i))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.name).font(.song(.body)).foregroundStyle(Palette.ink)
                                    if let line = line(m) {
                                        Text(line).font(.song(.caption)).foregroundStyle(Palette.ink2).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                let n = user.plans.values.filter { p in p.roster.contains { $0.name == m.name } }.count
                                if n > 0 {
                                    Text(tr("在 {0} 个组", n)).font(.song(.caption)).foregroundStyle(Palette.ink2)
                                }
                                Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                                    .foregroundStyle(Palette.edge)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { user.removePerson(at: $0) }
                    .onMove { user.movePerson($0, $1) }
                }
            }

            Section(tr("加人")) {
                HStack {
                    TextField(tr("名字（输入后回车）"), text: $adding).onSubmit(add)
                    Button(action: add) { Image(systemName: "plus.circle.fill") }
                        .disabled(adding.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .navigationTitle(tr("小组名单"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
    }

    private func line(_ m: Member) -> String? {
        var parts: [String] = []
        if let c = m.contactLine { parts.append(c) }
        if let b = m.birthdayLabel { parts.append(tr("生日 ") + b) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func add() {
        user.addPerson(adding)
        adding = ""
    }
}


/// 「就是今天 / 还有 N 天 / 已过 N 天」
func birthdayHint(_ days: Int) -> String {
    if days == 0 { return tr("就是今天") }
    return days > 0 ? tr("还有 {0} 天", days) : tr("已过 {0} 天", -days)
}

// MARK: - 名单可视化
//
// Josh 2026-09-22：「每小组名单，展示出来，可视化」「名单要全展示出来」「加编号」。
// 排期卡片和聚会卡片上直接把这个组的人摊开：**编号 + 圆 + 全名**，下次轮到谁就点亮谁，
// 人多了自动折行，不省略、不显示「+N」。点一个人进他的人物页。

/// 名字缩成一个字：中文取最后一个字（「张伟」→「伟」，比取姓好认），英文取首字母。
func initialOf(_ name: String) -> String {
    let n = name.trimmingCharacters(in: .whitespaces)
    guard let f = n.unicodeScalars.first else { return "?" }
    if f.isASCII { return String(n.prefix(1)).uppercased() }
    return String(n.suffix(1))
}

/// 每个人一个固定的颜色：按他在名单里的位置取，名单顺序不变颜色就不变。
func memberTint(_ i: Int) -> Color {
    let table: [UInt32] = [0xA94A2C, 0x39648E, 0x557A46, 0x855023, 0x6A56A8, 0x93507F, 0x2A7168, 0x9E3A4C]
    return Palette.lift(table[i % table.count])
}

struct RosterStrip: View {
    let plan: StudyPlan
    /// 下次轮到谁（成员 id）；给 nil 就不点亮
    var highlight: String?
    var compact = false

    var body: some View {
        let roster = plan.roster
        if roster.isEmpty, plan.guestList.isEmpty {
            NavigationLink(value: RosterKey(planId: plan.id)) {
                HStack(spacing: 5) {
                    Image(systemName: "person.badge.plus").font(.system(size: compact ? 11 : 12))
                    Text(tr("还没有名单，点这里加人")).font(.song(compact ? .caption : .subheadline))
                }
                .foregroundStyle(Palette.amberD)
            }
            .buttonStyle(.plain)
        } else {
            ChipFlow(spacing: compact ? 5 : 7) {
                ForEach(Array(roster.enumerated()), id: \.element.id) { i, m in
                    let on = m.id == highlight
                    NavigationLink(value: PersonKey(planId: plan.id, memberId: m.id)) {
                        HStack(spacing: 5) {
                            Text("\(i + 1)")
                                .font(.system(size: compact ? 10 : 11, weight: .bold))
                                .foregroundStyle(memberTint(i))
                                .frame(minWidth: 12, alignment: .trailing)
                            MemberAvatar(name: m.name, tint: memberTint(i), on: on, size: compact ? 24 : 30)
                            Text(m.name)
                                .font(.song(compact ? .caption : .subheadline, bold: on))
                                .foregroundStyle(on ? Palette.clayD : Palette.ink)
                                .lineLimit(1)
                        }
                        .padding(.leading, 2).padding(.trailing, 8).padding(.vertical, 3)
                        .background(on ? Palette.clayBg : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                // 非固定组员跟在固定成员后面，虚线框、淡一档（Josh 2026-09-22：要分开）
                ForEach(plan.guestList) { m in
                    NavigationLink(value: PersonKey(planId: plan.id, memberId: m.id)) {
                        HStack(spacing: 5) {
                            MemberAvatar(name: m.name, tint: Palette.ink2, size: compact ? 22 : 26)
                            Text(m.name).font(.song(.caption)).foregroundStyle(Palette.ink2).lineLimit(1)
                        }
                        .padding(.leading, 2).padding(.trailing, 8).padding(.vertical, 3)
                        .overlay(Capsule().stroke(Palette.edge, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                NavigationLink(value: RosterKey(planId: plan.id)) {
                    HStack(spacing: 3) {
                        Image(systemName: "person.2").font(.system(size: compact ? 11 : 12))
                        Text(tr("名单")).font(.song(.caption))
                    }
                    .foregroundStyle(Palette.amberD)
                    .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 一排能自动换行的小块（人多时名单要能折行）。
struct ChipFlow<Content: View>: View {
    var spacing: CGFloat = 6
    @ViewBuilder let content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: spacing) { content }
            FlowLayout(spacing: spacing) { content }
        }
    }
}

/// 极简流式布局：一行排不下就换行，行高取这一行里最高的。
/// ⚠️ 必须写 `SwiftUI.Layout`——本工程自己有个 `Layout`（Adaptive.swift 的尺寸表），不写全名会撞上。
struct FlowLayout: SwiftUI.Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: SwiftUI.LayoutSubviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > maxW { x = 0; y += lineH + spacing; lineH = 0 }
            x += s.width + spacing
            lineH = Swift.max(lineH, s.height)
        }
        return CGSize(width: maxW == .infinity ? x : maxW, height: y + lineH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: SwiftUI.LayoutSubviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { x = bounds.minX; y += lineH + spacing; lineH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            lineH = Swift.max(lineH, s.height)
        }
    }
}
