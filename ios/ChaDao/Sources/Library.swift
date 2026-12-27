import SwiftUI

// MARK: - 本机用户数据仓库与云端增量合并（Documents/userdata.json）

@Observable
final class UserData {
    private(set) var favorites: [VerseKey: Date] = [:]
    private(set) var notes: [VerseKey: Note] = [:]
    private(set) var marks: [String: ReadMark] = [:]
    private(set) var highlights: [VerseKey: VerseMark] = [:]
    private(set) var questionCards: [QKey: QuestionCard] = [:]
    private(set) var visits: [String: ChapterVisit] = [:]
    private(set) var chapterFavs: [String: ChapterFav] = [:]
    /// 查经排期（Josh 2026-09-22）：只存规则，日期是每次现算的，见 Plan.swift
    private(set) var plans: [String: StudyPlan] = [:]
    /// 小组人员总名单（Josh 2026-09-22：「还需要小组名单」）。
    /// 和排期里的名单是两件事：这份是「我认识的这些人」，排期里的是「这个小组由谁轮流」。
    private(set) var people: [Member] = []
    /// 领受：指向基督 / 当下的光照（见 InsightKind）
    private(set) var insights: [String: Insight] = [:]
    /// 删除标记（墓碑）：`记录 id → 删除时间`。
    ///
    /// 没有它的话，在 A 设备删掉的东西会被 B 设备同步回来（合并规则只比「谁改得晚」，
    /// 而「删掉」在本机表现为那条记录**不存在**，比不了）。留 90 天，够两台设备碰面了。
    private(set) var deleted: [String: Date] = [:]

    /// 一份完整的用户数据（本机文件和云端同步用的是**同一个形状**）。
    /// 云端那份存在 `chadao_sync_documents.blobs.userdata` 里，见 Sync.swift。
    struct File: Codable {
        var favorites: [VerseKey: Date]
        var notes: [VerseKey: Note]
        /// 旧版文件没有这两个字段，用可选解码保持兼容。
        var marks: [String: ReadMark]?
        var highlights: [VerseKey: VerseMark]?
        var questions: [QKey: QuestionCard]?
        var visits: [String: ChapterVisit]?
        var chapterFavs: [String: ChapterFav]?
        var plans: [String: StudyPlan]?
        var people: [Member]?
        var deleted: [String: Date]?
        var insights: [String: Insight]?
    }
    private let url = URL.documentsDirectory.appending(path: "userdata.json")

    init() {
        if let d = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(File.self, from: d) {
            favorites = f.favorites; notes = f.notes; marks = f.marks ?? [:]
            highlights = f.highlights ?? [:]
            questionCards = f.questions ?? [:]
            visits = f.visits ?? [:]
            chapterFavs = f.chapterFavs ?? [:]
            plans = f.plans ?? [:]
            people = f.people ?? []
            deleted = f.deleted ?? [:]
            insights = f.insights ?? [:]
        }
    }

    // MARK: 进度

    /// 最近动过的课，新的在前。
    var recent: [ReadMark] { marks.values.sorted { $0.updated > $1.updated } }

    /// 首页「继续备课」显示哪一条：最近一条没备完的；全备完了就显示最近一条。
    var current: ReadMark? { recent.first { !$0.done } ?? recent.first }

    /// 「在读」按书卷聚合，每卷取最近一条。
    var readingBooks: [ReadMark] {
        var seen = Set<String>()
        return recent.filter { seen.insert($0.bookId).inserted }
    }

    var completedThisWeek: Int {
        let start = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .distantPast
        return marks.values.filter { $0.done && $0.updated >= start }.count
    }

    func mark(of lessonId: String) -> ReadMark? { marks[lessonId] }

    // MARK: 查经排期

    // MARK: 小组人员总名单

    func addPerson(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, !people.contains(where: { $0.name == n }) else { return }
        untomb(Self.personId(n))
        people.append(Member.new(n))
        save()
    }

    /// 总名单里同名的那个人跟着改（排期里改资料时调）
    func syncPerson(_ m: Member) {
        guard let i = people.firstIndex(where: { $0.name == m.name }) else { return }
        var g = people[i]
        g.phone = m.phone; g.contact = m.contact; g.note = m.note
        g.birthYear = m.birthYear; g.birthMonth = m.birthMonth; g.birthDay = m.birthDay
        g.birthLunar = m.birthLunar
        people[i] = g
        save()
    }

    /// 直接改总名单里的一个人
    func updatePerson(_ m: Member) {
        guard let i = people.firstIndex(where: { $0.id == m.id }) else { return }
        people[i] = m
        save()
    }

    func removePerson(at offsets: IndexSet) {
        for i in offsets where i < people.count { tomb(Self.personId(people[i].name)) }
        people.remove(atOffsets: offsets)
        save()
    }

    func movePerson(_ from: IndexSet, _ to: Int) {
        people.move(fromOffsets: from, toOffset: to)
        save()
    }

    /// 排期里加人时顺手记进总名单，下次别的组直接选
    func rememberPeople(_ ms: [Member]) {
        var changed = false
        for m in ms where !people.contains(where: { $0.name == m.name }) {
            people.append(m)
            changed = true
        }
        if changed { save() }
    }

    func savePlan(_ p: StudyPlan) {
        plans[p.id] = p
        untomb(Self.planId(p.id))
        save()
        PlanNotify.refresh(planList)
    }

    func removePlan(_ id: String) {
        plans[id] = nil
        tomb(Self.planId(id))
        save()
        PlanNotify.refresh(planList)
    }

    /// 某一次带完了 / 取消带完。存的是日期串，改了时间整轮会重排，这条就落回未完成 —— 可以接受。
    func toggleSessionDone(_ planId: String, _ key: String) {
        guard var p = plans[planId] else { return }
        if let i = p.done.firstIndex(of: key) { p.done.remove(at: i) } else { p.done.append(key) }
        p.updated = .now
        plans[planId] = p
        save()
        // 带完的那次不用再提醒了
        PlanNotify.refresh(planList)
    }

    // MARK: 最近看过

    /// 打开一章就记一笔。同一章一分钟内不重复写盘（来回切圣经/查经会反复触发）。
    func visit(_ v: ChapterVisit) {
        if let old = visits[v.id], v.updated.timeIntervalSince(old.updated) < 60 { return }
        visits[v.id] = v
        if visits.count > 60 {   // 只留最近的，不让这份文件无限长
            for k in visits.values.sorted(by: { $0.updated > $1.updated }).dropFirst(40).map(\.id) {
                visits[k] = nil
            }
        }
        save()
    }

    var recentChapters: [ChapterVisit] {
        visits.values.sorted { $0.updated > $1.updated }
    }

    /// 读到某一题时记一笔。已经标完成的课不再把 done 改回去。
    func note(_ m: ReadMark) {
        var m = m
        m.done = marks[m.lessonId]?.done ?? false
        marks[m.lessonId] = m
        save()
    }

    func setDone(_ lessonId: String, _ done: Bool) {
        guard var m = marks[lessonId] else { return }
        m.done = done
        m.updated = .now
        marks[lessonId] = m
        save()
    }

    // MARK: 画重点

    func highlight(_ k: VerseKey) -> VerseMark? { highlights[k] }

    /// 同一支笔再双击一次 = 取消；换一支笔 = 换色。
    func toggleHighlight(_ k: VerseKey, _ c: MarkColor) {
        setHighlight(k, highlights[k]?.color == c ? nil : c)
    }

    func setHighlight(_ k: VerseKey, _ c: MarkColor?) {
        highlights[k] = c.map { VerseMark(color: $0, updated: .now) }
        if c == nil { tomb(Self.hlId(k)) } else { untomb(Self.hlId(k)) }
        save()
    }

    /// 「查经本 · 重点」用，新画的在前。
    var markedVerses: [(key: VerseKey, mark: VerseMark)] {
        highlights.sorted { $0.value.updated > $1.value.updated }.map { ($0.key, $0.value) }
    }

    // MARK: 查经题的收藏与重点
    //
    // 经文是「一节」，查经题是「一道」，两边各存各的；列表页分两段显示，不混在一起。

    func card(_ k: QKey) -> QuestionCard? { questionCards[k] }

    /// 同色再标一次 = 取消；换色 = 换笔。
    func toggleQuestionHighlight(_ s: QuestionSlot, _ c: MarkColor) {
        setQuestionHighlight(s, questionCards[s.key]?.color == c ? nil : c)
    }

    func setQuestionHighlight(_ s: QuestionSlot, _ c: MarkColor?) {
        upsert(s) { $0.color = c }
    }

    func toggleQuestionFavorite(_ s: QuestionSlot) {
        upsert(s) { $0.favorite.toggle() }
    }

    /// 既没画重点又没收藏的记录不留在盘上。
    private func upsert(_ s: QuestionSlot, _ change: (inout QuestionCard) -> Void) {
        var c = questionCards[s.key] ?? QuestionCard(key: s.key, bookId: s.bookId, bookName: s.bookName,
                                                     chapter: s.chapter, stepKind: s.stepKind, text: s.text,
                                                     color: nil, favorite: false, updated: .now)
        change(&c)
        c.updated = .now
        let gone = c.color == nil && !c.favorite
        questionCards[s.key] = gone ? nil : c
        if gone { tomb(Self.qId(s.key)) } else { untomb(Self.qId(s.key)) }
        save()
    }

    var markedQuestions: [QuestionCard] {
        questionCards.values.filter { $0.color != nil }.sorted { $0.updated > $1.updated }
    }
    var favoriteQuestions: [QuestionCard] {
        questionCards.values.filter(\.favorite).sorted { $0.updated > $1.updated }
    }

    // MARK: 整章收藏

    func isChapterFavorite(_ bookId: String, _ chapter: Int) -> Bool {
        chapterFavs["\(bookId)#\(chapter)"] != nil
    }

    func toggleChapterFavorite(bookId: String, bookName: String, chapter: Int) {
        let k = "\(bookId)#\(chapter)"
        if chapterFavs[k] == nil {
            chapterFavs[k] = ChapterFav(bookId: bookId, bookName: bookName, chapter: chapter, updated: .now)
            untomb(Self.chfavId(k))
        } else {
            chapterFavs[k] = nil
            tomb(Self.chfavId(k))
        }
        save()
    }

    var favoriteChapters: [ChapterFav] {
        chapterFavs.values.sorted { $0.updated > $1.updated }
    }

    func isFavorite(_ k: VerseKey) -> Bool { favorites[k] != nil }
    func toggleFavorite(_ k: VerseKey) {
        if favorites[k] == nil {
            favorites[k] = .now
            untomb(Self.favId(k))
        } else {
            favorites[k] = nil
            tomb(Self.favId(k))
        }
        save()
    }
    func setNote(_ k: VerseKey, _ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        notes[k] = t.isEmpty ? nil : Note(key: k, text: t, updated: .now)
        if t.isEmpty { tomb(Self.noteId(k)) } else { untomb(Self.noteId(k)) }
        save()
    }
    // MARK: 删除标记

    /// 删一条就记一笔；同一个 id 重新出现（比如又收藏回来）就把墓碑撤掉。
    private func tomb(_ id: String) { deleted[id] = .now }
    private func untomb(_ id: String) { deleted[id] = nil }

    static func favId(_ k: VerseKey) -> String { "fav:\(k.book)-\(k.chapter)-\(k.verse)" }
    static func noteId(_ k: VerseKey) -> String { "note:\(k.book)-\(k.chapter)-\(k.verse)" }
    static func hlId(_ k: VerseKey) -> String { "hl:\(k.book)-\(k.chapter)-\(k.verse)" }
    static func qId(_ k: QKey) -> String { "q:\(k.lessonId)#\(k.number)" }
    static func chfavId(_ id: String) -> String { "chfav:\(id)" }
    static func planId(_ id: String) -> String { "plan:\(id)" }
    static func personId(_ name: String) -> String { "person:\(name)" }
    static func insightId(_ id: String) -> String { "insight:\(id)" }

    // MARK: 领受

    func addInsight(kind: InsightKind, book: BookInfo, chapter: Int, text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let i = Insight(id: UUID().uuidString, kind: kind, bookId: book.id, bookName: book.name,
                        chapter: chapter, text: t, keep: false, updated: .now)
        insights[i.id] = i
        save()
    }

    func updateInsight(_ i: Insight) {
        var x = i
        x.updated = .now
        insights[x.id] = x
        untomb(Self.insightId(x.id))
        save()
    }

    func removeInsight(_ id: String) {
        insights[id] = nil
        tomb(Self.insightId(id))
        save()
    }

    /// 某一章上已经写过的领受（新的在前）
    func insights(_ bookId: String, _ chapter: Int) -> [Insight] {
        insights.values.filter { $0.bookId == bookId && $0.chapter == chapter }
            .sorted { $0.updated > $1.updated }
    }

    var insightList: [Insight] { insights.values.sorted { $0.updated > $1.updated } }

    // MARK: 同步（见 Sync.swift）

    /// 当前全部用户数据的快照：收藏、笔记、重点、题卡、最近看过、整章收藏、课进度、查经日程、小组名单。
    func snapshot() -> File {
        File(favorites: favorites, notes: notes, marks: marks, highlights: highlights,
             questions: questionCards, visits: visits, chapterFavs: chapterFavs,
             plans: plans, people: people, deleted: deleted, insights: insights)
    }

    /// 把云端那份并进来：**同一条记录取 `updated` 晚的那份**，两边都有的键不会互相覆盖。
    ///
    /// 没有墓碑（tombstone）—— 在 A 设备删掉的东西，B 设备还留着的话会被同步回来。
    /// 先这样，真遇到了再加删除标记（docs/OPEN-ITEMS.md）。
    @discardableResult
    func merge(_ r: File) -> Bool {
        var changed = false

        // 两边的墓碑先并起来：同一条 id 取晚的那次删除
        for (id, at) in r.deleted ?? [:] where (deleted[id] ?? .distantPast) < at {
            deleted[id] = at
            changed = true
        }

        /// 一份数据的合并：远端更新的收下；但对方那条比我这边的墓碑**早**，就说明它已经被删了，不要收
        func take<K: Hashable, V>(_ local: inout [K: V], _ remote: [K: V]?,
                                  id: (K) -> String, at: (V) -> Date, newer: (V, V) -> Bool) {
            guard let remote else { return }
            for (k, rv) in remote {
                if let killed = deleted[id(k)], at(rv) <= killed {
                    if local[k] != nil { local[k] = nil; changed = true }   // 对方删的，我这边也删掉
                    continue
                }
                if let lv = local[k] {
                    if newer(rv, lv) { local[k] = rv; changed = true }
                } else {
                    local[k] = rv
                    changed = true
                }
            }
            // 我这边已经有、但被对方删掉的（对方的墓碑比我这条晚）
            for (k, lv) in local {
                if let killed = deleted[id(k)], at(lv) <= killed { local[k] = nil; changed = true }
            }
        }

        take(&favorites, r.favorites, id: Self.favId, at: { $0 }) { $0 > $1 }
        take(&notes, r.notes, id: Self.noteId, at: \.updated) { $0.updated > $1.updated }
        take(&marks, r.marks, id: { "mark:\($0)" }, at: \.updated) { $0.updated > $1.updated }
        take(&highlights, r.highlights, id: Self.hlId, at: \.updated) { $0.updated > $1.updated }
        take(&questionCards, r.questions, id: Self.qId, at: \.updated) { $0.updated > $1.updated }
        take(&visits, r.visits, id: { "visit:\($0)" }, at: \.updated) { $0.updated > $1.updated }
        take(&chapterFavs, r.chapterFavs, id: Self.chfavId, at: \.updated) { $0.updated > $1.updated }
        take(&plans, r.plans, id: Self.planId, at: \.updated) { $0.updated > $1.updated }
        take(&insights, r.insights, id: Self.insightId, at: \.updated) { $0.updated > $1.updated }

        // 名单没有时间戳：删过的名字不再收回来
        for m in r.people ?? [] where !people.contains(where: { $0.name == m.name }) {
            if deleted[Self.personId(m.name)] != nil { continue }
            people.append(m)
            changed = true
        }
        for name in (r.deleted ?? [:]).keys.compactMap({ $0.hasPrefix("person:") ? String($0.dropFirst(7)) : nil }) {
            if let i = people.firstIndex(where: { $0.name == name }) { people.remove(at: i); changed = true }
        }

        // 墓碑留 90 天就够了：两台设备再不碰面，那条也早就没人记得
        let cutoff = Date().addingTimeInterval(-90 * 24 * 3600)
        for (id, at) in deleted where at < cutoff { deleted[id] = nil }

        if changed { save() }
        return changed
    }

    private func save() {
        try? JSONEncoder().encode(File(favorites: favorites, notes: notes, marks: marks,
                                       highlights: highlights, questions: questionCards, visits: visits,
                                       chapterFavs: chapterFavs, plans: plans, people: people,
                                       deleted: deleted, insights: insights))
            .write(to: url, options: .atomic)
    }
}

extension Store {
    func book(_ id: String) -> BookInfo? { books.first { $0.id == id } }
    func verseText(_ k: VerseKey) -> String {
        guard let b = book(k.book) else { return "" }
        let vs = verses(b, k.chapter)
        return k.verse - 1 < vs.count ? vs[k.verse - 1] : ""
    }
}
