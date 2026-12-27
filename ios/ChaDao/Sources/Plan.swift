import SwiftUI

// MARK: - 查经日程
//
// Josh 2026-09-22：「要有日历功能，可以设置定按顺序的小组查经」。
// 小组查经的实际节奏是「每周三晚，马可福音一次一章，从 1 章排到 16 章」——
// 所以这里不是一个空日历让人一条条填，而是**定一次规则、整轮自动排开**：
// 书卷 + 章范围 + 每次几章 + 星期几 + 每几周 → 一串带日期的聚会，按顺序。
//
// 日期不存进文件，只存规则（`StudyPlan`），聚会是每次现算的（`sessions`）。
// 这样改了时间、改了每次几章，整轮自动重排，不会留下一堆对不上的旧条目。

/// 小组里的一个人。名单存在这份排期里 —— 一个小组一份名单，换组不互相干扰。
struct Member: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var note: String?
    /// 联系方式：电话 / 微信 / 邮箱，怎么方便怎么填（Josh 2026-09-22）
    var phone: String?
    var contact: String?
    /// 生日。年份可以不填（很多人只说几月几号）
    var birthYear: Int?
    var birthMonth: Int?
    var birthDay: Int?
    /// 生日按农历算（Josh 2026-09-22：「有国历 农历可选」）。缺省 = 国历
    var birthLunar: Bool?

    static func new(_ name: String) -> Member { Member(id: UUID().uuidString, name: name, note: nil) }

    var isLunar: Bool { birthLunar ?? false }

    var birthdayLabel: String? {
        guard let m = birthMonth, let d = birthDay, m >= 1, m <= 12, d >= 1, d <= 31 else { return nil }
        if isLunar {
            let y = birthYear.map { tr("{0} 年 ", $0) } ?? ""
            return tr("农历 ") + y + Lunar.monthName(m) + Lunar.dayName(d)
        }
        return birthYear.map { tr("{0} 年 {1} 月 {2} 日", $0, m, d) } ?? tr("{0} 月 {1} 日", m, d)
    }

    /// 下一次生日是哪天（今年的过了就是明年那次）。农历按农历历法推，不做近似换算。
    var nextBirthday: Date? { birthdayOccurrence(offsetYears: 0) ?? nil }

    /// 这一次生日（本历年 / 本农历年）落在哪天，不管过没过。
    var birthdayThisYear: Date? { birthdayOccurrence(offsetYears: 0, allowPast: true) }

    private func birthdayOccurrence(offsetYears: Int, allowPast: Bool = false) -> Date? {
        guard let m = birthMonth, let d = birthDay else { return nil }
        let cal = isLunar ? Calendar(identifier: .chinese) : PlanCal.cal
        let today = PlanCal.cal.startOfDay(for: .now)
        var c = cal.dateComponents([.year], from: today)
        c.year = (c.year ?? 0) + offsetYears
        c.month = m; c.day = d
        guard var next = cal.date(from: c) else { return nil }
        if !allowPast, next < today {
            c.year = (c.year ?? 0) + 1
            next = cal.date(from: c) ?? next
        }
        return PlanCal.cal.startOfDay(for: next)
    }

    /// 生日还有几天（过了就算下一次）；没填返回 nil
    var daysToBirthday: Int? {
        guard let next = nextBirthday else { return nil }
        return PlanCal.cal.dateComponents([.day], from: PlanCal.cal.startOfDay(for: .now), to: next).day
    }

    /// 生日落在**本月**（农历生日按它换算到的那一天算）。过没过都算。
    var birthdayInThisMonth: Date? {
        guard let d = birthdayThisYear else { return nil }
        return PlanCal.cal.isDate(d, equalTo: .now, toGranularity: .month) ? d : nil
    }

    var contactLine: String? {
        let parts = [phone, contact].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// 某一次聚会上要做的一件事。可以挂到某个人头上，也可以不挂。
struct SessionTask: Codable, Hashable, Identifiable {
    var id: String
    var text: String
    var memberId: String?
    var done: Bool

    static func new(_ text: String, _ memberId: String?) -> SessionTask {
        SessionTask(id: UUID().uuidString, text: text, memberId: memberId, done: false)
    }
}

struct StudyPlan: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var bookId: String
    var bookName: String
    var fromChapter: Int
    var toChapter: Int
    /// 每次带几章
    var perSession: Int
    /// 从哪天开始排（含当天，当天不符合星期几就顺到下一个符合的）
    var start: Date
    /// Calendar 的 weekday：1 = 周日 … 7 = 周六
    var weekdays: [Int]
    /// 每几周一次（1 = 每周，2 = 隔周）
    var everyNWeeks: Int
    /// 聚会时间，当天的第几分钟（19*60+30 = 19:30）
    var minute: Int
    /// 已经带完的那几次，存日期串 yyyy-MM-dd
    var done: [String]
    /// 要不要提醒（见 Notify.swift）。可选是为了兼容早一版存下来的文件 —— 缺这个字段当「开」
    var remind: Bool?
    /// 当天提前几分钟提醒，默认 60
    var remindAhead: Int?
    /// 结束时间（当天第几分钟）。「晚上 8–10 点」这种要写全，默认开始后两小时
    var endMinute: Int?
    /// 固定成员
    var members: [Member]?
    /// 非固定组员：偶尔来的、新来的、还在观望的（Josh 2026-09-22：「要有小组非固定组员名单，分开」）。
    /// 和固定成员分开存 —— 轮值默认只在固定成员里排，但他们一样能被派任务、一样记生日。
    var guests: [Member]?
    /// 轮流带领的顺序（成员 id）。几个人轮就写几个；空 = 不排轮值
    var rotation: [String]?
    /// 某一次临时换人：日期串 → 成员 id（"" 表示这次没人带）
    var leaderOverride: [String: String]?
    /// 每次聚会的任务：日期串 → 任务
    var tasks: [String: [SessionTask]]?
    /// 线上聚会的会议链接（钉钉 / 腾讯会议 / Zoom / Meet 都行，存原文）
    var meetingURL: String?
    var updated: Date

    static func new(book: BookInfo) -> StudyPlan {
        StudyPlan(id: UUID().uuidString, name: tr("{0}小组", tr(book.name)),
                  bookId: book.id, bookName: book.name,
                  fromChapter: 1, toChapter: book.chapters, perSession: 1,
                  start: Calendar.current.startOfDay(for: .now),
                  weekdays: [4], everyNWeeks: 1, minute: 19 * 60 + 30,
                  done: [], remind: true, remindAhead: 60, endMinute: 21 * 60 + 30,
                  members: [], guests: [], rotation: [], leaderOverride: [:], tasks: [:], updated: .now)
    }

    var timeLabel: String { String(format: "%02d:%02d", minute / 60, minute % 60) }
    /// 「19:30–21:30」这种完整时段
    var timeRangeLabel: String {
        let e = endMinute ?? (minute + 120)
        return "\(timeLabel)–" + String(format: "%02d:%02d", (e / 60) % 24, e % 60)
    }
    /// 会议链接：存的是原文，这里做个基本校验，能打开才给按钮
    var meetingLink: URL? {
        guard let raw = meetingURL?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let withScheme = raw.contains("://") ? raw : "https://" + raw
        return URL(string: withScheme)
    }

    var roster: [Member] { members ?? [] }
    /// 非固定组员
    var guestList: [Member] { guests ?? [] }
    /// 两份合起来：查「这个人是谁」「这个组一共多少人」时用
    var everyone: [Member] { roster + guestList }
    /// 给 DatePicker 用的可写结束时间（缺省 = 开始后两小时）
    var endMinuteValue: Int {
        get { endMinute ?? (minute + 120) }
        set { endMinute = newValue }
    }
    /// 带领轮值名单（有序）。**和成员名单是两回事**（Josh 2026-09-22）：
    /// 成员是这个组有谁，带领是这些人里谁轮流带。没单独设过的话（老数据）就全员轮。
    var rotationOrder: [String] {
        let r = (rotation ?? []).filter { id in roster.contains { $0.id == id } }
        return r.isEmpty ? roster.map(\.id) : r
    }
    /// 有没有单独挑过带领
    var hasLeaderList: Bool { !((rotation ?? []).filter { id in roster.contains { $0.id == id } }.isEmpty) }
    var leaders: [Member] { rotationOrder.compactMap { id in roster.first { $0.id == id } } }
    func member(_ id: String?) -> Member? {
        guard let id else { return nil }
        return everyone.first { $0.id == id }
    }
    /// 第 index 次（从 1 数）轮到谁：先看有没有临时换人，再按轮值顺序取模
    func leaderId(index: Int, key: String) -> String? {
        if let o = leaderOverride?[key] { return o.isEmpty ? nil : o }
        let order = rotationOrder
        guard !order.isEmpty else { return nil }
        return order[(index - 1) % order.count]
    }
    var weekdayLabel: String {
        weekdays.sorted().map { PlanCal.weekdayNames[$0 - 1] }.joined(separator: tr("、"))
    }
}

/// 农历的月名日名。只用来显示生日，不做历法换算（换算交给系统的 chinese calendar）。
enum Lunar {
    // 农历月日名是汉字组合（正月初八），拆不成 tr() 的键。英文界面下不硬译，
    // 直接走「第几月第几日」的数字写法，意思不丢，也不会出现半中半英。
    static let months = ["正月", "二月", "三月", "四月", "五月", "六月",
                         "七月", "八月", "九月", "十月", "冬月", "腊月"]
    private static let dayOnes = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]

    static func monthName(_ m: Int) -> String {
        if Lang.isEnglish { return "M\(m)" }
        return (1...12).contains(m) ? months[m - 1] : "\(m) 月"
    }

    static func dayName(_ d: Int) -> String {
        if Lang.isEnglish { return "D\(d)" }
        switch d {
        case 1...10: return "初" + dayOnes[d]
        case 11...19: return "十" + dayOnes[d - 10]
        case 20: return "二十"
        case 21...29: return "廿" + dayOnes[d - 20]
        case 30: return "三十"
        default: return "\(d)"
        }
    }
}

/// 「每周」/「每 2 周」。原来是 `"每\(n == 1 ? "" : n)周"` 拼出来的，
/// 拼法本身不可翻译（英文是 Weekly / Every 2 weeks，词序都不一样），所以拆成两条独立的句子。
/// 后面还要接星期几，所以结尾留不留空格交给翻译决定。
func everyNWeeksLabel(_ n: Int) -> String { n == 1 ? tr("每周") : tr("每 {0} 周 ", n) }

/// 排出来的一次聚会。只在内存里，不存盘。
struct PlanSession: Identifiable, Hashable {
    let planId: String
    let planName: String
    let bookId: String
    let bookName: String
    /// 日期串 yyyy-MM-dd，也是「这一次」的身份
    let key: String
    let date: Date
    /// 第几次（从 1 数）
    let index: Int
    let total: Int
    let chapters: [Int]
    var done: Bool
    /// 这次轮到谁带（临时换人已经算进去了）
    var leaderId: String?
    var leaderName: String?
    var tasks: [SessionTask]
    /// 「19:30–21:30」
    let timeRange: String
    /// 线上聚会的链接（没有就是 nil）
    let meeting: URL?

    var id: String { "\(planId)@\(key)" }
    var chapterLabel: String {
        guard let f = chapters.first, let l = chapters.last else { return "" }
        return f == l ? "\(tr(bookName)) \(f)" : "\(tr(bookName)) \(f)–\(l)"
    }
}

enum PlanCal {
    /// 计算属性，不是 `let`——`let` 只算一次，换语言之后停在旧的那套。
    static var weekdayNames: [String] {
        Lang.isEnglish ? ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
                       : ["日", "一", "二", "三", "四", "五", "六"]
    }
    static var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "zh_CN")
        c.firstWeekday = 1
        return c
    }

    static func key(_ d: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 把规则摊成一串聚会：章按顺序切块，日期按星期几往后走，一块配一天。
    static func sessions(_ p: StudyPlan) -> [PlanSession] {
        let lo = min(p.fromChapter, p.toChapter), hi = max(p.fromChapter, p.toChapter)
        let per = max(1, p.perSession)
        var chunks: [[Int]] = []
        var c = lo
        while c <= hi {
            chunks.append(Array(c...min(c + per - 1, hi)))
            c += per
        }
        guard !chunks.isEmpty, !p.weekdays.isEmpty else { return [] }

        let cal = Self.cal
        let startDay = cal.startOfDay(for: p.start)
        let every = max(1, p.everyNWeeks)
        // 「每几周」按「这一周的周日」之间差几天算：用周序号会在跨年处断掉（52/53 周）
        let startWeekStart = cal.dateInterval(of: .weekOfYear, for: startDay)?.start ?? startDay
        var out: [PlanSession] = []
        var day = startDay
        var guard_ = 0
        while out.count < chunks.count, guard_ < 4000 {
            guard_ += 1
            let wd = cal.component(.weekday, from: day)
            if p.weekdays.contains(wd) {
                let ws = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? day
                let weeksApart = (cal.dateComponents([.day], from: startWeekStart, to: ws).day ?? 0) / 7
                if weeksApart % every == 0 {
                    let i = out.count
                    let at = cal.date(byAdding: .minute, value: p.minute, to: day) ?? day
                    let k = key(day)
                    let lid = p.leaderId(index: i + 1, key: k)
                    out.append(PlanSession(planId: p.id, planName: p.name, bookId: p.bookId,
                                           bookName: p.bookName, key: k, date: at,
                                           index: i + 1, total: chunks.count,
                                           chapters: chunks[i], done: p.done.contains(k),
                                           leaderId: lid, leaderName: p.member(lid)?.name,
                                           tasks: p.tasks?[k] ?? [],
                                           timeRange: p.timeRangeLabel,
                                           meeting: p.meetingLink))
                }
            }
            day = cal.date(byAdding: .day, value: 1, to: day) ?? day
        }
        return out
    }

}

// MARK: - 存在 UserData 里

extension UserData {
    var planList: [StudyPlan] { plans.values.sorted { $0.updated > $1.updated } }

    /// 全部排期合并起来的聚会，按时间排 —— 月历要的是这一份，不是某一份排期的
    var allSessions: [PlanSession] {
        plans.values.flatMap { PlanCal.sessions($0) }.sorted { $0.date < $1.date }
    }

    private func mutate(_ planId: String, _ f: (inout StudyPlan) -> Void) {
        guard var p = plans[planId] else { return }
        f(&p)
        p.updated = .now
        savePlan(p)   // plans 是 private(set)，跨文件只能走这个口
    }

    func saveRoster(_ planId: String, members: [Member], rotation: [String]) {
        mutate(planId) { $0.members = members; $0.rotation = rotation }
    }

    /// 只改带领轮值，不动成员名单
    func saveLeaders(_ planId: String, _ ids: [String]) {
        mutate(planId) { $0.rotation = ids }
    }

    func saveGuests(_ planId: String, _ list: [Member]) {
        mutate(planId) { $0.guests = list }
    }

    /// 非固定 → 固定（「他现在稳定来了」），或者反过来
    func moveMember(_ planId: String, _ memberId: String, toFixed: Bool) {
        mutate(planId) { p in
            var fixed = p.roster
            var guests = p.guestList
            if toFixed, let i = guests.firstIndex(where: { $0.id == memberId }) {
                fixed.append(guests.remove(at: i))
            } else if !toFixed, let i = fixed.firstIndex(where: { $0.id == memberId }) {
                guests.append(fixed.remove(at: i))
                p.rotation = (p.rotation ?? []).filter { $0 != memberId }   // 挪出固定名单就不再轮值
            }
            p.members = fixed
            p.guests = guests
        }
    }

    /// 改一个人的资料：排期里那份改掉（固定或非固定都找），总名单里同名的那份也跟着改
    func updateMember(_ planId: String, _ m: Member) {
        mutate(planId) { p in
            if var list = p.members, let i = list.firstIndex(where: { $0.id == m.id }) {
                list[i] = m
                p.members = list
            } else if var list = p.guests, let i = list.firstIndex(where: { $0.id == m.id }) {
                list[i] = m
                p.guests = list
            }
        }
        syncPerson(m)
    }

    /// 某一次临时换人。传 nil 表示回到轮值顺序，传 "" 表示这次不排人。
    func setLeader(_ planId: String, _ key: String, _ memberId: String?) {
        mutate(planId) { p in
            var o = p.leaderOverride ?? [:]
            if let memberId { o[key] = memberId } else { o[key] = nil }
            p.leaderOverride = o
        }
    }

    func addTask(_ planId: String, _ key: String, _ text: String, _ memberId: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        mutate(planId) { p in
            var m = p.tasks ?? [:]
            m[key, default: []].append(SessionTask.new(t, memberId))
            p.tasks = m
        }
    }

    func toggleTask(_ planId: String, _ key: String, _ taskId: String) {
        mutate(planId) { p in
            var m = p.tasks ?? [:]
            guard var list = m[key], let i = list.firstIndex(where: { $0.id == taskId }) else { return }
            list[i].done.toggle()
            m[key] = list
            p.tasks = m
        }
    }

    func removeTask(_ planId: String, _ key: String, _ taskId: String) {
        mutate(planId) { p in
            var m = p.tasks ?? [:]
            m[key]?.removeAll { $0.id == taskId }
            p.tasks = m
        }
    }

    /// 所有计划里还没到的聚会，按时间排；首页「下次带组」取第一条。
    func upcoming(limit: Int = 6) -> [PlanSession] {
        let today = PlanCal.cal.startOfDay(for: .now)
        return plans.values
            .flatMap { PlanCal.sessions($0) }
            .filter { !$0.done && $0.date >= today }
            .sorted { $0.date < $1.date }
            .prefix(limit)
            .map { $0 }
    }
}
