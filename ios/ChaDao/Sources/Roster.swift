import SwiftUI

// MARK: - 小组名单、轮值、每次的任务
//
// Josh 2026-09-22：「可以填每次带的人员，有可能是不一样的人带的，如果 3 个人轮流每周二晚上
// 8-10 点带，那就是这 3 个人轮流，如果是 4 人，5 人呢，然后可以写小组人员名单存放」。
//
// 做法：名单存在排期里（一个小组一份），**轮值顺序就是名单顺序** —— 不另做一套排序，
// 3 个人就是 1→2→3→1，5 个人就是 1→…→5→1，第 n 次轮到 `名单[(n-1) % 人数]`。
// 某一次要换人就在那一次上改（`leaderOverride`），不影响后面的轮次。

/// 导航用的小 key：名单页挂在某一份排期下面。
struct RosterKey: Hashable { let planId: String }

/// 这个组的名单。**带领轮值和成员名单是两回事**（Josh 2026-09-22）：
/// 成员是这个组有谁，带领是这些人里谁轮流带 —— 有人只来不带，也有人一个人带好几轮。
struct MembersView: View {
    @Environment(UserData.self) private var user
    let planId: String
    @State private var adding = ""
    @State private var addingGuest = ""

    var body: some View {
        let plan = user.plans[planId]
        let roster = plan?.roster ?? []
        let leaders = plan?.leaders ?? []

        List {
            // —— 带领轮值 ——
            Section {
                if leaders.isEmpty {
                    Text(tr("还没挑带领。下面「小组成员」里点右边的圆圈，就把人加进轮值。"))
                        .font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                } else {
                    ForEach(Array(leaders.enumerated()), id: \.element.id) { i, m in
                        HStack(spacing: 10) {
                            Text("\(i + 1)").font(.system(size: 12, weight: .bold))
                                .foregroundStyle(memberTint(i))
                                .frame(width: 20)
                            Text(m.name).font(.song(.body)).foregroundStyle(Palette.ink)
                            Spacer()
                            Button {
                                user.saveLeaders(planId, leaders.filter { $0.id != m.id }.map(\.id))
                            } label: {
                                Image(systemName: "minus.circle").foregroundStyle(Palette.ink2)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .onMove { from, to in
                        var ids = leaders.map(\.id)
                        ids.move(fromOffsets: from, toOffset: to)
                        user.saveLeaders(planId, ids)
                    }
                }
            } header: {
                Text(tr("带领轮值（顺序就是轮流顺序）"))
            } footer: {
                if leaders.count > 1 {
                    Text(leaders.map(\.name).joined(separator: " → ") + tr(" → 回到 {0}", leaders[0].name))
                }
            }

            // —— 小组成员 ——
            Section {
                if roster.isEmpty {
                    Text(tr("还没有人。下面加进来。")).font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                } else {
                    ForEach(Array(roster.enumerated()), id: \.element.id) { i, m in
                        let isLeader = leaders.contains { $0.id == m.id }
                        NavigationLink(value: PersonKey(planId: planId, memberId: m.id)) {
                            HStack(spacing: 11) {
                                Text("\(i + 1)").font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Palette.ink2).frame(width: 20, alignment: .trailing)
                                MemberAvatar(name: m.name, tint: memberTint(i), on: isLeader)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.name).font(.song(.body)).foregroundStyle(Palette.ink)
                                    if let line = detail(m) {
                                        Text(line).font(.song(.caption)).foregroundStyle(Palette.ink2).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                Button {
                                    user.moveMember(planId, m.id, toFixed: false)
                                } label: {
                                    Text(tr("转非固定")).font(.song(.caption)).foregroundStyle(Palette.ink2)
                                        .padding(.horizontal, 7).padding(.vertical, 4)
                                        .background(Palette.edge.opacity(0.25), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                Button {
                                    var ids = leaders.map(\.id)
                                    if isLeader { ids.removeAll { $0 == m.id } } else { ids.append(m.id) }
                                    user.saveLeaders(planId, ids)
                                } label: {
                                    Image(systemName: isLeader ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 20))
                                        .foregroundStyle(isLeader ? Palette.clayD : Palette.edge)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { idx in
                        var list = roster
                        let goneIds = idx.map { roster[$0].id }
                        list.remove(atOffsets: idx)
                        user.saveRoster(planId, members: list,
                                        rotation: leaders.map(\.id).filter { !goneIds.contains($0) })
                    }
                }
            } header: {
                Text(tr("固定成员（点名字进人物页；右边圆圈 = 进不进带领轮值）"))
            }

            // —— 非固定组员 ——
            Section {
                let guests = plan?.guestList ?? []
                if guests.isEmpty {
                    Text(tr("偶尔来的、新来的，加在这儿 —— 不进轮值，但一样能派任务、一样记生日。"))
                        .font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                } else {
                    ForEach(Array(guests.enumerated()), id: \.element.id) { i, m in
                        NavigationLink(value: PersonKey(planId: planId, memberId: m.id)) {
                            HStack(spacing: 11) {
                                Text("\(i + 1)").font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Palette.ink2).frame(width: 20, alignment: .trailing)
                                MemberAvatar(name: m.name, tint: Palette.ink2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.name).font(.song(.body)).foregroundStyle(Palette.ink)
                                    if let line = detail(m) {
                                        Text(line).font(.song(.caption)).foregroundStyle(Palette.ink2).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                Button {
                                    user.moveMember(planId, m.id, toFixed: true)
                                } label: {
                                    Text(tr("转固定")).font(.song(.caption)).foregroundStyle(Palette.clayD)
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(Palette.clayBg, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { idx in
                        var list = guests
                        list.remove(atOffsets: idx)
                        user.saveGuests(planId, list)
                    }
                }
                HStack {
                    TextField(tr("加一个非固定组员"), text: $addingGuest).onSubmit(addGuest)
                    Button(action: addGuest) { Image(systemName: "plus.circle.fill") }
                        .disabled(addingGuest.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text(tr("非固定组员"))
            }

            Section(tr("加固定成员")) {
                HStack {
                    TextField(tr("名字（输入后回车）"), text: $adding).onSubmit(add)
                    Button(action: add) { Image(systemName: "plus.circle.fill") }
                        .disabled(adding.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            // 从总名单挑：别的组已经写过的人，不用再打一遍
            let inPlan = Set(roster.map(\.name))
            let rest = user.people.filter { !inPlan.contains($0.name) }
            if !rest.isEmpty {
                Section(tr("从总名单添加")) {
                    ForEach(rest) { m in
                        Button {
                            var list = roster
                            var copy = m
                            copy.id = UUID().uuidString
                            list.append(copy)
                            user.saveRoster(planId, members: list, rotation: leaders.map(\.id))
                        } label: {
                            Label(m.name, systemImage: "plus.circle")
                        }
                    }
                }
            }

            Section {
                NavigationLink(value: LibraryPage.people) {
                    Label(tr("管理总名单"), systemImage: "person.2.badge.gearshape")
                }
            }
        }
        .navigationTitle(tr("这个组的名单"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
    }

    private func detail(_ m: Member) -> String? {
        var parts: [String] = []
        if let c = m.contactLine { parts.append(c) }
        if let b = m.birthdayLabel {
            if let d = m.daysToBirthday, d <= 30 {
                parts.append(tr("生日 {0}", b) + (d == 0 ? tr("（就是今天）") : tr("（还有 {0} 天）", d)))
            } else {
                parts.append(tr("生日 {0}", b))
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func addGuest() {
        let name = addingGuest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let p = user.plans[planId] else { return }
        let m = Member.new(name)
        user.saveGuests(planId, p.guestList + [m])
        user.rememberPeople([m])
        addingGuest = ""
    }

    private func add() {
        let name = adding.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let p = user.plans[planId] else { return }
        var list = p.roster
        list.append(Member.new(name))
        // 新人默认也进轮值：多数情况下新来的就是要一起轮
        user.saveRoster(planId, members: list, rotation: p.leaders.map(\.id) + [list[list.count - 1].id])
        user.rememberPeople(list)
        adding = ""
    }
}

/// 名单上的一个圆：名字缩成一个字，带领的那几个点亮。
struct MemberAvatar: View {
    let name: String
    let tint: Color
    var on: Bool = false
    var size: CGFloat = 34
    var body: some View {
        Text(initialOf(name))
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(on ? Palette.onClay : tint)
            .frame(width: size, height: size)
            .background { Circle().fill(on ? tint : tint.opacity(0.14)) }
            .overlay { Circle().stroke(tint.opacity(on ? 0 : 0.35), lineWidth: 1) }
    }
}
