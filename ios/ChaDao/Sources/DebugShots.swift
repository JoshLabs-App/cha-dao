#if DEBUG
import SwiftUI

// MARK: - 临时：商店截图用
//
// 只在模拟器里跑，用环境变量选页面、灌一点样例数据。
// **上架打包前整个文件删掉**（scripts/shot.sh 会检查）。

enum Shot {
    static var screen: String { ProcessInfo.processInfo.environment["CHADAO_SHOT"] ?? "" }

    /// 灌一份像样的样例数据：一个小组、几条领受、几处收藏和重点
    @MainActor static func seed(_ user: UserData, _ store: Store) {
        guard user.plans.isEmpty else { return }
        guard let guide = store.books.first else { return }

        var plan = StudyPlan.new(book: guide)
        plan.name = "周三读书会"
        plan.weekdays = [4]
        plan.minute = 19 * 60 + 30
        plan.endMinute = 21 * 60 + 30
        plan.perSession = 1
        plan.toChapter = guide.chapters
        plan.meetingURL = "https://meeting.dingtalk.com/j/示例"
        let names = ["张伟", "李婷", "陈牧", "王恩"]
        var members = names.map { Member.new($0) }
        members[0].birthMonth = PlanCal.cal.component(.month, from: .now)
        members[0].birthDay = min(28, PlanCal.cal.component(.day, from: .now) + 3)
        members[1].phone = "138 0000 0000"
        plan.members = members
        plan.rotation = members.prefix(3).map(\.id)
        plan.guests = [Member.new("小林")]
        user.savePlan(plan)

        let key = PlanCal.sessions(plan).first?.key ?? ""
        user.addTask(plan.id, key, "带敬拜", members[1].id)
        user.addTask(plan.id, key, "准备点心", members[2].id)

        user.addInsight(kind: .christ, book: guide, chapter: 1,
                        text: "读一段就顺手标一段，比读完整章再回头找要牢得多。")
        user.addInsight(kind: .light, book: guide, chapter: 2,
                        text: "画重点这件事我一直在用错：标得太多等于没标。这周只标真正想记住的那一句。")
        user.toggleFavorite(VerseKey(book: guide.id, chapter: 1, verse: 2))
        user.toggleHighlight(VerseKey(book: guide.id, chapter: 2, verse: 1), .yellow)
        user.setNote(VerseKey(book: guide.id, chapter: 2, verse: 2),
                     "长按弹出的那条小工具比想象中顺手，换色不用退出阅读。")
        user.visit(ChapterVisit(bookId: guide.id, bookName: guide.name, chapter: 1, hasStudy: true, updated: .now))
        user.visit(ChapterVisit(bookId: guide.id, bookName: guide.name, chapter: 2, hasStudy: false,
                                updated: .now.addingTimeInterval(-3600)))
    }
}

/// 按环境变量直接进某一页
struct ShotRoute: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    @State private var ui = UIState()

    private var userData: UserData? { user }
    private var firstPlanId: String? { user.planList.first?.id }

    var body: some View {
        Group {
            switch Shot.screen {
            case "bible":
                NavigationStack {
                    if let b = store.books.first {
                        ChapterView(book: b, chapter: 2).chaDaoDestinations().mainMenuClearance()
                    }
                }
            case "study":
                NavigationStack {
                    if let b = store.books.first {
                        ChapterView(book: b, chapter: 1, study: true).chaDaoDestinations().mainMenuClearance()
                    }
                }
            case "plans":
                NavigationStack { PlanListView().chaDaoDestinations().mainMenuClearance() }
            case "me":
                MeView()
            case "books":
                BookListView()
            case "packs":
                NavigationStack { ContentLibraryView().chaDaoDestinations().mainMenuClearance() }
            case "packinstall":
                // 临时：跑一遍「拉清单 → 下载 → 解压 → 写盘 → 重载」，验证内容包这条链路
                NavigationStack { ContentLibraryView().chaDaoDestinations().mainMenuClearance() }
                    .task {
                        let c = Content.shared
                        await c.refresh()
                        if let small = c.available.min(by: { $0.bytes < $1.bytes }) {
                            await c.install(small)
                            store.reload()
                        }
                    }
            case "roster":
                NavigationStack {
                    if let id = firstPlanId { MembersView(planId: id).chaDaoDestinations().mainMenuClearance() }
                }
            case "insights":
                NavigationStack { InsightsView().chaDaoDestinations().mainMenuClearance() }
            case "account":
                NavigationStack { AccountView().chaDaoDestinations().mainMenuClearance() }
            case "person":
                NavigationStack {
                    if let id = firstPlanId, let m = userData?.plans[id]?.roster.first {
                        PersonView(key: PersonKey(planId: id, memberId: m.id)).chaDaoDestinations().mainMenuClearance()
                    }
                }
            default:
                RootView()
            }
        }
        // 截图里也要有底部那一排（不然评审看到的不是真实画面）。
        // 和 RootView 一样用 overlay：safeAreaInset 那一截传不进 NavigationStack（2026-09-23）
        .overlay(alignment: .bottom) {
            if Shot.screen != "root" { MainMenu(tab: .constant(tabIndex)) }
        }
        .environment(ui)
    }

    /// 这一页对应主菜单哪一格
    private var tabIndex: Int {
        switch Shot.screen {
        case "home": return 0
        case "books", "bible", "study": return 1
        case "plans": return 2
        default: return 3
        }
    }
}

#endif
