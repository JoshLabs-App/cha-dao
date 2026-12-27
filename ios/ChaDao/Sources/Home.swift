import SwiftUI

// MARK: - 根视图

/// 界面上的临时状态（不存盘）。
///
/// 2026-09-22：原来进到章页会把主菜单收起来（`hideMainMenu`），Josh 说主菜单要**一直在**
/// ——「进入查经就没有主图标这一排了」。所以那个开关去掉了，章页自己那条工具条叠在主菜单上面。
@Observable
final class UIState {
    /// 主菜单中间那颗「接着查」要跳到哪一章（Josh 2026-09-22）。
    /// 导航栈在各个 tab 里面，菜单够不着，所以放一个信箱：菜单写，圣经那个栈读了就清空。
    var jumpTo: ChapterKey?

    /// 主菜单这条实际有多高（含它自己的下边距）。菜单自己量，滚动页读它留白。
    /// 写死数字在 iPhone / iPad 两套尺寸上都会差一截，所以量一次（Josh 2026-09-23：「这里会档到」）。
    var menuHeight: CGFloat = 92
}

/// 四个 tab：今天 / 圣经 / 日程 / 我的（Josh 2026-09-22 定）。
/// 「今天」回答「我下一步该备哪一课」，「日程」是查经排期，「我的」是个人页（查经本都在里面）。
///
/// **不用系统 TabView**：iPadOS 26 会把它画到屏幕**顶上**，而主菜单必须在手够得着的地方
/// （Josh 2026-09-21：「今天 圣经 查经本 才是主菜单」）。所以自己画一条底部菜单，
/// 四个页面常驻、只切显示，各自的导航栈和滚动位置都保留 —— 和系统 tab 的行为一致。
struct RootView: View {
    @State private var tab = 0
    @State private var ui = UIState()

    var body: some View {
        ZStack {
            page(0) { HomeView() }
            page(1) { BookListView() }
            page(2) { ScheduleView() }
            page(3) { MeView() }
        }
        // ⚠️ 顺序不能反：`.environment(ui)` 要在 `.overlay` **之后**。
        // 写在前面的话，叠在底部的 MainMenu 不在这个环境作用域里，它读 `@Environment(UIState.self)`
        // 会取不到值 → 启动即闪退（Josh 2026-09-22 真机实测）。
        //
        // 用 `.overlay` 不用 `.safeAreaInset`：菜单外面套着四个 NavigationStack，
        // safeAreaInset 撑出来的那一截传不进栈里的 ScrollView，页面最后一块照样被菜单盖住
        // （Josh 2026-09-23 在日程页看到「新建排期」的副标题被压掉半行）。
        // 现在语义是确定的——菜单**永远浮在内容之上**，每个滚动页自己用
        // `.mainMenuClearance()` 按 `ui.menuHeight` 留白。
        .overlay(alignment: .bottom) { MainMenu(tab: $tab) }
        .environment(ui)
    }

    @ViewBuilder private func page<C: View>(_ i: Int, @ViewBuilder content: () -> C) -> some View {
        content()
            .opacity(tab == i ? 1 : 0)
            .allowsHitTesting(tab == i)
    }
}

/// 底部主菜单：**只有四个主页面**。搜索不在这儿 —— 它在每一页的右上角
/// （Josh 2026-09-22：「搜索放在右上就好了，主图标就不需要了」）。
struct MainMenu: View {
    @Binding var tab: Int
    @Environment(UserData.self) private var user
    @Environment(Store.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        // 中间那颗是「接着查」：最后打开的那一章，无记录默认跳约翰福音 5 章；全栏复用 AskBible 对称实底胶囊。
        let last = user.recentChapters.first
        HStack(spacing: 4) {
            item(0, tr("今天"), "house")
            item(1, tr("书目"), "books.vertical")
            Button {
                if let v = last, let b = store.book(v.bookId) {
                    ui.jumpTo = ChapterKey(book: b, chapter: v.chapter, study: v.hasStudy)
                } else if let b = store.book("JHN") ?? store.books.first {
                    ui.jumpTo = ChapterKey(book: b, chapter: min(5, b.chapters), study: true)
                }
                withAnimation(.easeOut(duration: 0.15)) { tab = 1 }
            } label: {
                menuIcon("book.pages", tr("接着查"), on: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("接着查"))
            item(2, tr("日程"), "calendar")
            item(3, tr("我的"), "person.crop.circle")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: 400)
        .frame(height: 58)
        .background(
            Capsule()
                .fill(Palette.dyn(0xEEE3D0, 0x262019))
        )
        .overlay(
            Capsule()
                .strokeBorder(Palette.dyn(0x785A38, 0.24, 0xEBDCC3, 0.18), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.14), radius: 10, x: 0, y: 4)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 8)
        .background {
            // 量一次真实高度给滚动页留白用。`.task(id:)` 而不是直接赋值：
            // 布局过程中改 @Observable 会触发「Modifying state during view update」。
            GeometryReader { g in
                Color.clear.task(id: g.size.height) { ui.menuHeight = g.size.height }
            }
        }
    }

    private func item(_ i: Int, _ title: String, _ icon: String) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { tab = i }
        } label: {
            let filled = ["house": "house.fill", "books.vertical": "books.vertical.fill",
                          "person.crop.circle": "person.crop.circle.fill"][icon] ?? icon
            menuIcon(tab == i ? filled : icon, title, on: tab == i)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(tab == i ? .isSelected : [])
    }

    private func menuIcon(_ icon: String, _ title: String, on: Bool) -> some View {
        let activeColor = Palette.clayD
        let inactiveColor = Palette.ink.opacity(0.76)
        return Image(systemName: icon)
            .font(.system(size: 24, weight: on ? .semibold : .medium))
            .foregroundStyle(on ? activeColor : inactiveColor)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background {
                if on {
                    Capsule()
                        .fill(activeColor.opacity(0.16))
                }
            }
            .contentShape(Rectangle())
    }
}

/// 「日程」tab：查经排期的月历（Josh 2026-09-22：「日程安排放在主图标专门一个栏」）。
struct ScheduleView: View {
    @State private var path = NavigationPath()
    var body: some View {
        NavigationStack(path: $path) {
            PlanListView()
                .safeAreaInset(edge: .top, spacing: 0) { TabTitleBar(title: tr("日程"), textSize: false) }
                .toolbar(.hidden, for: .navigationBar)
                .chaDaoDestinations()
                .mainMenuClearance()
        }
    }
}

/// 随处可点的搜索入口（Josh 2026-09-22：「搜索是在所有地方可以点的」）。
struct SearchLink: View {
    var body: some View {
        NavigationLink(value: LibraryPage.search) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium))
                .foregroundStyle(Palette.ink2)
        }
        .buttonStyle(.plain)
    }
}

/// 四个 NavigationStack 共用同一套跳转目标。
extension View {
    /// 每个 push 出来的页面都要自己让开底部主菜单——`safeAreaPadding` 传不进 NavigationStack，
    /// 只能在每个目的地上各加一次（Josh 2026-09-23：「这里会档到」）。
    func chaDaoDestinations() -> some View {
        navigationDestination(for: BookInfo.self) { ChapterGridView(book: $0).mainMenuClearance() }
            .navigationDestination(for: ChapterKey.self) {
                ChapterView(book: $0.book, chapter: $0.chapter, verse: $0.verse, through: $0.through, study: $0.study)
                    .mainMenuClearance()
            }
            .navigationDestination(for: LibraryPage.self) { p in
                Group {
                    switch p {
                    case .search: SearchView()
                    case .favorites: FavoritesView()
                    case .notes: NotesView()
                    case .highlights: HighlightsView()
                    case .method: MethodListView()
                    case .books: BookIndex()
                    case .plans: PlanListView()
                    case .people: PeopleView()
                    case .account: AccountView()
                    case .insights: InsightsView()
                    case .content: ContentLibraryView()
                    }
                }
                .mainMenuClearance()
            }
            .navigationDestination(for: MethodDoc.self) { MethodDocView(doc: $0).mainMenuClearance() }
            .navigationDestination(for: StudyPlan.self) { PlanDetailView(plan: $0).mainMenuClearance() }
            .navigationDestination(for: RosterKey.self) { MembersView(planId: $0.planId).mainMenuClearance() }
            .navigationDestination(for: PersonKey.self) { PersonView(key: $0).mainMenuClearance() }
    }
}

// MARK: - 今天

struct HomeView: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Gap.section) {
                    // 「查到」和主题经文是一组，中间只留一点点
                    // （Josh 2026-09-23：「查到下面这一句经文与它更近一点」）。
                    // 外层是 spacing: Gap.section，所以这两个要自己包一层，
                    // 否则中间会被撑开一整个 section 的间距。
                    VStack(alignment: .leading, spacing: 4) {
                    // 主题经文就在「查到」下面一行（Josh 2026-09-23 指定的位置）
                    ThemeVerse()
                    }

                    // 没有任何排期时才给一个入口；有排期就直接看下面那一节（2026-09-22 Josh：不要「备课」这类字眼）
                    if user.plans.isEmpty, user.visits.isEmpty {
                        section(tr("从这里开始")) { StartCard() }
                    }

                    // 排了期就把「下次带哪一章」顶到最上面（2026-09-22 Josh 定）
                    let next = user.upcoming(limit: 1).first
                    section(tr("查经日程"), trailing: {
                        NavigationLink(value: LibraryPage.plans) {
                            HStack(spacing: 2) {
                                Text(next == nil ? tr("排期") : tr("日历")).font(.song(.subheadline))
                                Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                            }
                            .foregroundStyle(Palette.amberD)
                        }
                        .buttonStyle(.plain)
                    }) {
                        if let n = next {
                            NextSessionCard(session: n)
                        } else {
                            NavigationLink(value: LibraryPage.plans) {
                                HStack(spacing: 10) {
                                    Image(systemName: "calendar").font(.system(size: 18))
                                        .foregroundStyle(Palette.clayD)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(tr("排一轮小组查经")).font(.song(.body, bold: true))
                                            .foregroundStyle(Palette.ink)
                                        Text(tr("定好哪一卷、每次几章、星期几，整轮日期自动排开"))
                                            .font(.song(.footnote)).foregroundStyle(Palette.ink2)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                                        .foregroundStyle(Palette.edge)
                                }
                                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // 「最近看过」记的是章，不是课 —— 翻过的圣经章也在里面，比原来按书卷算进度更好找回去
                    let recent = user.recentChapters.filter { $0.chapter != user.current?.chapter || $0.bookId != user.current?.bookId }
                    if !recent.isEmpty {
                        section(tr("最近看过")) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(recent.prefix(10)) { v in RecentChapterCard(visit: v) }
                                }
                                .padding(.horizontal, 16)
                            }
                            .padding(.horizontal, -16)
                        }
                    }

                    let favs = favoriteItems()
                    if !favs.isEmpty {
                        section(tr("收藏"), trailing: {
                            NavigationLink(value: LibraryPage.favorites) {
                                HStack(spacing: 2) {
                                    Text(tr("全部")).font(.song(.subheadline))
                                    Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                                }
                                .foregroundStyle(Palette.amberD)
                            }
                            .buttonStyle(.plain)
                        }) {
                            VStack(spacing: 0) {
                                ForEach(Array(favs.prefix(5).enumerated()), id: \.offset) { i, f in
                                    if i > 0 { Divider().background(Palette.edge).padding(.leading, 14) }
                                    f.view
                                }
                            }
                            .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
                        }
                    }

                    // ── 方法对照：三条判准 / 带组现场 / 要点合成一节（2026-10-06 JOSHUA 选「入口只留一处 + 方法合成一节」）。
                    // 原来是「对一眼」「带组现场」「要点」三节，首页一半是方法；进方法论的入口只留在顶上「工具只做参考」那一行，
                    // 这里和「查经资源」都不再放「方法 ›」。内容不删。
                    section(tr("方法对照")) {
                        VStack(alignment: .leading, spacing: Gap.section) {
                            TwoWayTestCard()
                            subsection(tr("带组现场")) { FieldRules() }
                            // 「要点」横滑卡 2026-10-07 撤出首页（JOSHUA「有些字太小，很杂」），方法页里还在
                        }
                    }

                    // 「查经资源」2026-10-07 撤出首页：只剩「圣经」一行，和底部「书目」重复

                    // 工具只做参考 + 理念、方法入口：放首页最下面，作落款（JOSHUA 2026-10-06 先放顶上，同日改「放最下面」）
                    ToolNote(compact: true)

                }
                .padding(.horizontal, 16)
                .mainMenuClearance()
                // iPad 上首页不铺满：卡片拉到 1000pt 宽，一行字读起来会串行
                .readableWidth()
            }
            .background(ParchmentBackground().ignoresSafeArea())
            .softScrollEdge()
            .safeAreaInset(edge: .top, spacing: 0) { TabTitleBar(title: tr("查到")) }
            .toolbar(.hidden, for: .navigationBar)
            .chaDaoDestinations()
        }
    }

    @ViewBuilder private func section<C: View, T: View>(
        _ title: String,
        @ViewBuilder trailing: () -> T = { EmptyView() },
        @ViewBuilder content: () -> C
    ) -> some View {
        VStack(alignment: .leading, spacing: Gap.row) {
            HStack {
                Text(title).font(.song(.footnote, bold: true)).foregroundStyle(Palette.ink2)
                    .tracking(0.6).padding(.leading, 2)
                Spacer()
                trailing()
            }
            content()
        }
    }

    /// 「方法对照」里的小标题：比 section 标题轻一级，不加字距。
    @ViewBuilder private func subsection<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Gap.tight) {
            Text(title).font(.song(.footnote)).foregroundStyle(Palette.ink2).padding(.leading, 2)
            content()
        }
    }

    /// 收藏的经文和查经题按时间混在一起排，首页只露前几条。
    private func favoriteItems() -> [(date: Date, view: AnyView)] {
        var out: [(Date, AnyView)] = []
        for c in user.favoriteChapters {
            guard let b = store.book(c.bookId) else { continue }
            out.append((c.updated, AnyView(
                NavigationLink(value: ChapterKey(book: b, chapter: c.chapter)) {
                    favRow(tag: tr("整章"), text: tr("{0} 第 {1} 章", tr(c.bookName), c.chapter))
                }
                .buttonStyle(.plain)
            )))
        }
        for (k, d) in user.favorites {
            guard let b = store.book(k.book) else { continue }
            out.append((d, AnyView(
                NavigationLink(value: ChapterKey(book: b, chapter: k.chapter, verse: k.verse)) {
                    favRow(tag: "\(tr(b.name)) \(k.chapter):\(k.verse)", text: store.verseText(k))
                }
                .buttonStyle(.plain)
            )))
        }
        for c in user.favoriteQuestions {
            guard let b = store.book(c.bookId) else { continue }
            out.append((c.updated, AnyView(
                NavigationLink(value: ChapterKey(book: b, chapter: c.chapter, study: true)) {
                    favRow(tag: tr("{0} {1} · {2} 第 {3} 题", tr(c.bookName), c.chapter, tr(c.stepKind), c.key.number), text: c.text)
                }
                .buttonStyle(.plain)
            )))
        }
        return out.sorted { $0.0 > $1.0 }.map { (date: $0.0, view: $0.1) }
    }

    private func favRow(tag: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(tag).font(.song(.footnote, bold: true)).foregroundStyle(Palette.amberD)
            Text(richText(text)).font(.song(.subheadline)).foregroundStyle(Palette.ink)
                .lineLimit(2).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

/// 一次都还没读过时的入口。
struct StartCard: View {
    @Environment(Store.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("还没有开始的课")).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
            Text(tr("挑一卷书，点带圈的章就是有查经内容的。"))
                .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(3)
            if let book = store.books.first(where: { store.hasStudy($0) }) {
                NavigationLink(value: book) {
                    Text(tr("从{0}开始", tr(book.name))).font(.song(.headline)).foregroundStyle(Palette.onClay)
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .background(Palette.clayD, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }
}

/// 「最近看过」横滑卡：点一下回到那一章。
struct RecentChapterCard: View {
    @Environment(Store.self) private var store
    let visit: ChapterVisit
    var body: some View {
        Group {
            if let b = store.book(visit.bookId) {
                NavigationLink(value: ChapterKey(book: b, chapter: visit.chapter, study: visit.hasStudy)) { card }
                    .buttonStyle(.plain)
            } else {
                card
            }
        }
    }
    private var card: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr(visit.bookName)).font(.song(.headline)).foregroundStyle(Palette.ink).lineLimit(1)
            Text(tr("第 {0} 章", visit.chapter)).font(.song(.footnote)).foregroundStyle(Palette.ink2)
        }
        .padding(12)
        .frame(width: 140, alignment: .leading)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }
}

/// 「在读」横滑卡：一眼看出这卷走到哪了。（首页已改用「最近看过」，这张卡暂时留着备用）
struct ReadingCard: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    let mark: ReadMark

    var body: some View {
        let total = max(store.lessonCount(bookName: mark.bookName), 1)
        let done = user.marks.values.filter { $0.bookId == mark.bookId && $0.done }.count
        Group {
            if let book = store.book(mark.bookId) {
                NavigationLink(value: ChapterKey(book: book, chapter: mark.chapter, study: true)) {
                    card(total: total, done: done)
                }
                .buttonStyle(.plain)
            } else {
                card(total: total, done: done)
            }
        }
    }

    private func card(total: Int, done: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(tr(mark.bookName)).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
                Spacer(minLength: 6)
                ZStack {
                    Circle().stroke(Palette.edge, lineWidth: 3)
                    Circle().trim(from: 0, to: Double(done) / Double(total))
                        .stroke(Palette.clayD, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 24, height: 24)
            }
            Text(tr("{0} 课 · 走到第 {1} 章", total, mark.chapter))
                .font(.song(.caption)).foregroundStyle(Palette.ink2)
        }
        .padding(12)
        .frame(width: 160, alignment: .leading)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }
}

/// 「经文 / 方法」两张大卡压成一条资源入口 —— 它们是配置，不该占首屏。
struct ResourceList: View {
    var body: some View {
        VStack(spacing: 0) {
            // 两行都是真链接（原来只画了 chevron，点了没反应）
            NavigationLink(value: LibraryPage.books) {
                // 文案跟着实际装了几个版本走，不要写死译本名
                // （2026-09-23 之前写的是「和合本 · 中英对照」，多版本之后就不对了）
                row(icon: "book", title: tr("圣经"), detail: tr("{0} 个版本，可对照", BibleCatalog.installed.count))
            }
            .buttonStyle(.plain)
            // 「方法」行 2026-10-06 撤了：进方法论的入口只留首页顶上「工具只做参考」那一行
        }
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }

    private func row(icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon).font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.clayD)
                .frame(width: 22)
            Text(title).font(.song(.body)).foregroundStyle(Palette.ink)
            Spacer()
            Text(detail).font(.song(.subheadline)).foregroundStyle(Palette.ink2)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.edge)
        }
        .padding(.horizontal, 14).padding(.vertical, 13)
    }
}

// MARK: - 查经本

/// 收藏和笔记原来散在各章，这里反向聚合成一处。
/// 「我的」：个人页，**只列和我自己有关的东西**（Josh 2026-09-22）。
///
/// 三段上下排开：笔记 / 重点 / 收藏，每段只露最近 5 条，点「全部 N」才进那一段的整页。
/// 原来那个分段控件（笔记|重点|收藏 三选一）撤掉了 —— 一屏只看得见三分之一，
/// 而这一页的用处是「我最近都记了些什么」，那就该三样都看得见。
struct MeView: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    @EnvironmentObject private var account: AccountStore
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Gap.section) {
                    HStack(spacing: Gap.tight) {
                        stat(tr("笔记"), user.notes.count)
                        stat(tr("重点"), user.highlights.count + user.markedQuestions.count)
                        stat(tr("收藏"), user.favorites.count + user.chapterFavs.count + user.favoriteQuestions.count)
                        stat(tr("领受"), user.insights.count)
                    }

                    // 账号：登录只为换设备时把东西带走，不登录全功能可用（Josh 2026-09-22）
                    NavigationLink(value: LibraryPage.account) {
                        HStack(spacing: 10) {
                            Image(systemName: account.user == nil ? "person.crop.circle" : "person.crop.circle.fill")
                                .font(.system(size: 26)).foregroundStyle(Palette.clayD)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.user?.name ?? tr("登录")).font(.song(.body, bold: true))
                                    .foregroundStyle(Palette.ink).lineLimit(1)
                                Text(account.user?.email ?? tr("用邮箱登录"))
                                    .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Palette.edge)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    // 内容库：App 只是工具，内容在这里下载（Josh 2026-09-23）
                    NavigationLink(value: LibraryPage.content) {
                        HStack(spacing: 8) {
                            Image(systemName: "square.and.arrow.down").font(.system(size: 15))
                                .foregroundStyle(Palette.clayD)
                            Text(tr("内容库")).font(.song(.body)).foregroundStyle(Palette.ink)
                            Spacer(minLength: 0)
                            Text(Content.shared.hasContent ? tr("已装 {0} 个包", Content.shared.installed.count) : tr("去下载"))
                                .font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Palette.edge)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    // 把 App 发给别人（Josh 2026-09-23）：一段话带两个链接，安卓 iPhone 都能装
                    ShareAppRow()

                    // 小组名单是「我的」东西，放在这儿（Josh 2026-09-22：「还需要小组名单」）
                    NavigationLink(value: LibraryPage.people) {
                        HStack(spacing: 8) {
                            Image(systemName: "person.2").font(.system(size: 15)).foregroundStyle(Palette.clayD)
                            Text(tr("小组名单")).font(.song(.body)).foregroundStyle(Palette.ink)
                            Spacer(minLength: 0)
                            Text(user.people.isEmpty ? tr("还没有人") : tr("{0} 人", user.people.count))
                                .font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Palette.edge)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    let notes = user.notes.values.sorted { $0.updated > $1.updated }
                    block(tr("笔记"), total: notes.count, page: .notes,
                          rows: notes.prefix(5).map { n in
                              AnyView(row(book: n.key.book, chapter: n.key.chapter, verse: n.key.verse,
                                          text: n.text, tint: Palette.amberD))
                          })

                    let ins = user.insightList
                    block(tr("领受"), total: ins.count, page: .insights,
                          rows: ins.prefix(5).map { i in
                              AnyView(row(book: i.bookId, chapter: i.chapter, verse: nil,
                                          text: i.text, tint: Palette.clayD))
                          })

                    let marks = markItems()
                    block(tr("重点"), total: marks.count, page: .highlights,
                          rows: marks.prefix(5).map(\.view))

                    let favs = favItems()
                    block(tr("收藏"), total: favs.count, page: .favorites,
                          rows: favs.prefix(5).map(\.view))

                    // 同系列的其它圣经 App（参照 AskBible D-42）：直接列在最下面，不进菜单
                    SiblingAppsSection()
                }
                .readableWidth()
                .padding(16)
                .mainMenuClearance()
            }
            .background(ParchmentBackground().ignoresSafeArea())
            .softScrollEdge()
            .safeAreaInset(edge: .top, spacing: 0) { TabTitleBar(title: tr("我的")) }
            .toolbar(.hidden, for: .navigationBar)
            .chaDaoDestinations()
        }
    }

    // MARK: 一段

    @ViewBuilder private func block(_ title: String, total: Int, page: LibraryPage,
                                    rows: [AnyView]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title).font(.song(.caption, bold: true)).foregroundStyle(Palette.ink2)
                    .tracking(0.6).padding(.leading, 2)
                Spacer()
                if total > 0 {
                    NavigationLink(value: page) {
                        HStack(spacing: 2) {
                            Text(tr("全部 {0}", total)).font(.song(.footnote))
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(Palette.amberD)
                    }
                    .buttonStyle(.plain)
                }
            }
            if total == 0 {
                Text(hint(title)).font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                    .padding(.horizontal, 14).padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.prefix(5).enumerated()), id: \.offset) { i, v in
                        if i > 0 { Divider().background(Palette.edge).padding(.leading, 14) }
                        v
                    }
                }
                .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
            }
        }
    }

    private func hint(_ title: String) -> String {
        switch title {
        case "笔记": return "在经文上长按，选「写笔记」"
        case "重点": return "经文上双击、查经题上长按，都能画重点"
        default: return "整章在章页底下点星；经文和查经题长按选「收藏」"
        }
    }

    // MARK: 一行

    /// 一条经文类的预览：出处 + 内容两行，点一下回到那一节。
    @ViewBuilder private func row(book: String, chapter: Int, verse: Int?,
                                  text: String, tint: Color, bar: Color? = nil) -> some View {
        if let b = store.book(book) {
            NavigationLink(value: ChapterKey(book: b, chapter: chapter, verse: verse)) {
                HStack(alignment: .top, spacing: 9) {
                    if let bar { Capsule().fill(bar).frame(width: 3).padding(.vertical, 2) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verse.map { "\(tr(b.name)) \(chapter):\($0)" } ?? "\(tr(b.name)) \(chapter)")
                            .font(.song(.caption, bold: true)).foregroundStyle(tint)
                        Text(richText(text)).font(.song(.subheadline)).foregroundStyle(Palette.ink)
                            .lineLimit(2).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// 查经题类的预览（收藏的题、画了重点的题）。
    @ViewBuilder private func questionRow(_ c: QuestionCard, tint: Color) -> some View {
        if let b = store.book(c.bookId) {
            NavigationLink(value: ChapterKey(book: b, chapter: c.chapter, study: true)) {
                HStack(alignment: .top, spacing: 9) {
                    if let col = c.color { Capsule().fill(col.dot).frame(width: 3).padding(.vertical, 2) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("{0} {1} · {2} 第 {3} 题", tr(c.bookName), c.chapter, tr(c.stepKind), c.key.number))
                            .font(.song(.caption, bold: true)).foregroundStyle(tint)
                        Text(richText(c.text)).font(.song(.subheadline)).foregroundStyle(Palette.ink)
                            .lineLimit(2).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 合并排序（经文和查经题混在一起，按时间倒序）

    private func markItems() -> [(date: Date, view: AnyView)] {
        var out: [(Date, AnyView)] = []
        for m in user.markedVerses {
            out.append((m.mark.updated, AnyView(
                row(book: m.key.book, chapter: m.key.chapter, verse: m.key.verse,
                    text: store.verseText(m.key), tint: Palette.clayD, bar: m.mark.color.dot))))
        }
        for c in user.markedQuestions {
            out.append((c.updated, AnyView(questionRow(c, tint: Palette.clayD))))
        }
        return out.sorted { $0.0 > $1.0 }.map { (date: $0.0, view: $0.1) }
    }

    private func favItems() -> [(date: Date, view: AnyView)] {
        var out: [(Date, AnyView)] = []
        for c in user.favoriteChapters {
            out.append((c.updated, AnyView(
                row(book: c.bookId, chapter: c.chapter, verse: nil,
                    text: tr("整章收藏"), tint: Palette.amberD))))
        }
        for (k, d) in user.favorites {
            out.append((d, AnyView(
                row(book: k.book, chapter: k.chapter, verse: k.verse,
                    text: store.verseText(k), tint: Palette.amberD))))
        }
        for c in user.favoriteQuestions {
            out.append((c.updated, AnyView(questionRow(c, tint: Palette.amberD))))
        }
        return out.sorted { $0.0 > $1.0 }.map { (date: $0.0, view: $0.1) }
    }

    private func stat(_ title: String, _ n: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
            Text(title).font(.song(.caption)).foregroundStyle(Palette.ink2)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }
}

/// 四个主页面顶上的常驻大标题（粗宋 34pt，吸顶不随内容滚走；和「听到」同一个壳）。
struct TabTitleBar: View {
    let title: String
    var textSize = true
    var body: some View {
        HStack(alignment: .center) {
            Text(title).font(.songBold(34)).foregroundStyle(Palette.clayD)
            Spacer()
            NavigationLink(value: LibraryPage.search) {
                Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Palette.clayD).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            if textSize {
                Menu { TextSizeMenuItems() } label: {
                    Image(systemName: "textformat.size").font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Palette.clayD).frame(width: 44, height: 44)
                }
            }
        }
        .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .background(ParchmentBackground().ignoresSafeArea(edges: .top))
    }
}
