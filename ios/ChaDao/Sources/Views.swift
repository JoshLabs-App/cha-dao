import SwiftUI

// MARK: - 圣经书目与章网格

/// 圣经目录：照 AskBible 的双栏 + 彩色分组（旧约左、新约右，分组左侧色条，书前序号）。
struct BookListView: View {
    @Environment(Store.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    private var wide: Bool { hSize == .regular }


    @Environment(UIState.self) private var ui
    @State private var path = NavigationPath()
    var body: some View {
        NavigationStack(path: $path) {
            BookIndex()
                .chaDaoDestinations()
                .mainMenuClearance()
        }
        // 主菜单中间那颗「接着查」把章号放进 ui.jumpTo，这里读了就清空
        .onChange(of: ui.jumpTo) { _, k in
            guard let k else { return }
            ui.jumpTo = nil
            path.append(k)
        }
    }
}

/// 书目正文。「圣经」这个 tab 和首页「查经资源 → 圣经」共用它，
/// 所以它自己不能带 NavigationStack —— 被 push 时会套两层。
struct BookIndex: View {
    @Environment(Store.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    private var wide: Bool { hSize == .regular }

    /// 目录分组色：只在这一页用。2026-09-21 统一压了饱和度 —— 原来的紫 0x6D4FC4、
    /// 洋红 0x9B4B8F 在羊皮纸上是两块跳出来的塑料色，现在十个色同族同明度。
    static let groupColor: [String: UInt32] = [
        "摩西五经": 0x39648E, "历史书": 0xA55A1E, "诗歌智慧": 0x557A46, "大先知书": 0x855023, "小先知书": 0x6E7A49,
        "四福音": 0xB06A1C, "历史": 0x2A7168, "保罗书信": 0x6A56A8, "普通书信": 0x93507F, "预言书": 0x9E3A4C,
    ]
    static let oldColor = Palette.lift(0x39648E)
    static let newColor = Palette.lift(0xB06A1C)

    var body: some View {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    // 分栏按**数据里实际有的分类**走：装了完整内容就是两约分栏，
                    // 只有样例时就一栏（2026-09-23 内容改成可下载之后，不能再写死旧约/新约）
                    let groups = store.books.map(\.testament).reduce(into: [String]()) {
                        if !$0.contains($1) { $0.append($1) }
                    }
                    if store.books.isEmpty {
                        emptyContent
                    } else if wide, groups.count >= 2 {
                        HStack(alignment: .top, spacing: 40) {
                            testament(groups[0], color: Self.oldColor)
                            testament(groups[1], color: Self.newColor)
                        }
                        .readableWidth(Layout.wide)
                        .padding(.horizontal, 24).padding(.top, 18)
                    } else if groups.count >= 2 {
                        HStack(spacing: 14) {
                            Text(tr(groups[0])).font(.song(.title3, bold: true)).foregroundStyle(Self.oldColor)
                            Image(systemName: "text.alignleft").foregroundStyle(Palette.edge)
                            Text(tr(groups[1])).font(.song(.title3, bold: true)).foregroundStyle(Self.newColor)
                        }
                        .padding(.top, 10)
                        HStack(alignment: .top, spacing: 12) {
                            column(entries(groups[0]))
                            column(entries(groups[1]))
                        }
                        .padding(.horizontal, 18).padding(.top, 14)
                    } else {
                        column(entries(groups.first ?? ""))
                            .readableWidth()
                            .padding(.horizontal, 18).padding(.top, 14)
                    }
                }
            }
            .background(ParchmentBackground().ignoresSafeArea())
            .softScrollEdge()
            .safeAreaInset(edge: .top, spacing: 0) { TabTitleBar(title: tr("书目")) }
            .toolbar(.hidden, for: .navigationBar)
    }

    /// 还没装内容时的样子：说清楚内容从哪来，并给一个直达入口
    private var emptyContent: some View {
        VStack(alignment: .leading, spacing: Gap.row) {
            Text(tr("这里还没有内容")).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
            Text(tr("「查到」本身只是研读工具。去内容库下载一份内容包，装好之后离线可用；也可以填别人给的地址。"))
                .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(4)
            SparkLine()
            NavigationLink(value: LibraryPage.content) {
                Text(tr("去内容库")).font(.song(.body, bold: true)).foregroundStyle(Palette.onClay)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(Palette.clay, in: RoundedRectangle(cornerRadius: Radius.small))
            }
            .buttonStyle(.plain)
        }
        .padding(Gap.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).stroke(Parch.border, lineWidth: 1))
        .readableWidth()
        .padding(.horizontal, 18).padding(.top, 20)
    }

    /// 一约一块：自己的标题 + 内部两列。
    private func testament(_ name: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr(name)).font(.song(.title2, bold: true)).foregroundStyle(color)
                .frame(maxWidth: .infinity, alignment: .center)
            HStack(alignment: .top, spacing: 18) {
                ForEach(Array(balanced(name, into: 2).enumerated()), id: \.offset) { _, col in
                    column(col)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 目录里的一行：要么是分组名，要么是一卷书。
    private enum Entry: Hashable {
        case group(String, UInt32)
        case book(BookInfo, Int, UInt32)

        /// 排版用的高度权重：分组标题比书名矮一点
        var weight: Double { if case .group = self { return 0.85 } else { return 1 } }
    }

    /// 把一约摊成一串条目（分组名 + 书卷，序号按整约连续编）。
    private func entries(_ testament: String) -> [Entry] {
        let books = store.books.filter { $0.testament == testament }
        var groups: [String] = []
        for b in books where !groups.contains(b.group) { groups.append(b.group) }
        var out: [Entry] = []
        var n = 1
        for g in groups {
            let hex = Self.groupColor[g] ?? 0x6B6456
            out.append(.group(g, hex))
            for b in books where b.group == g {
                out.append(.book(b, n, hex))
                n += 1
            }
        }
        return out
    }

    /// 按**行数**把一约均分成几列，而不是按分组对半切。
    ///
    /// 2026-09-22 Josh：「圣经目录看起来没有优化好」——按分组切的结果是四列长短差一大截
    /// （旧约左列到箴言还在往下，新约右列早早就空了），右下角一大片白，还得滚。
    /// 改成按累计权重找切点，四列就齐了，一屏排得完。分组标题不落在列尾（会变成孤儿标题）。
    private func balanced(_ testament: String, into n: Int) -> [[Entry]] {
        let all = entries(testament)
        guard n > 1, !all.isEmpty else { return [all] }
        let total = all.reduce(0) { $0 + $1.weight }
        var cols: [[Entry]] = []
        var cur: [Entry] = []
        var acc = 0.0
        for (i, e) in all.enumerated() {
            // 一列满了就换列；但分组标题要跟着它下面的书走，不能自己留在列尾
            let target = total / Double(n) * Double(cols.count + 1)
            if cols.count < n - 1, acc >= target, !cur.isEmpty, !isGroup(all[max(i - 1, 0)]) {
                cols.append(cur)
                cur = []
            }
            cur.append(e)
            acc += e.weight
        }
        if !cur.isEmpty { cols.append(cur) }
        return cols
    }

    private func isGroup(_ e: Entry) -> Bool { if case .group = e { return true } else { return false } }

    /// 画一列。
    private func column(_ items: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, e in
                switch e {
                case let .group(name, hex):
                    Text(tr(name))
                        .font(wide ? .song(.title3, bold: true) : .song(.callout, bold: true))
                        .foregroundStyle(Palette.lift(hex))
                        .padding(.top, i == 0 ? 0 : (wide ? 14 : 11)).padding(.bottom, wide ? 4 : 3)
                case let .book(b, num, hex):
                    let color = Palette.lift(hex)
                    NavigationLink(value: b) {
                        HStack(spacing: wide ? 9 : 7) {
                            Text("\(num)")
                                .font(.system(size: wide ? 14 : 12, weight: .semibold)).foregroundStyle(color)
                                .frame(minWidth: wide ? 22 : 18, alignment: .leading)
                            // 长书名（帖撒罗尼迦前书）不靠缩字塞进去 —— 缩下去那两行明显比别的小一截。
                            // 列宽给够，只留 0.85 兜底。
                            // 目录是最常扫的一页，宁可多滚一点也不要眯着眼看（Josh 2026-09-23）
                            Text(tr(b.name)).font(wide ? .song(.title3) : .song(.body))
                                .foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.8)
                                .layoutPriority(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, wide ? 7 : 5)
                        .frame(height: wide ? 46 : 38)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, wide ? 7 : 5)
                    .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: wide ? 3 : 2.5) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


struct ChapterKey: Hashable { let book: BookInfo; let chapter: Int; var verse: Int? = nil; var study = false; var through: Int? = nil }

struct ChapterGridView: View {
    @Environment(Store.self) private var store
    @Environment(\.horizontalSizeClass) private var hSize
    let book: BookInfo
    var body: some View {
        let wide = hSize == .regular
        // iPad 一行八个：格子和数字都放大一档，仍然比手机一屏装得多
        let cols = wide ? 8 : 6
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: wide ? 12 : 9), count: cols), spacing: wide ? 12 : 9) {
                ForEach(1...book.chapters, id: \.self) { c in
                    let has = !store.lessons(book, c).isEmpty
                    NavigationLink(value: ChapterKey(book: book, chapter: c)) {
                        Text("\(c)").font(.system(size: wide ? 26 : 19, weight: .semibold)).foregroundStyle(Parch.ink)
                            .frame(maxWidth: .infinity).frame(height: wide ? 62 : 46)
                            .background(Parch.surface, in: RoundedRectangle(cornerRadius: wide ? 14 : 11))
                            .overlay(RoundedRectangle(cornerRadius: wide ? 14 : 11).strokeBorder(has ? Parch.accent.opacity(0.7) : Parch.border, lineWidth: has ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .readableWidth(Layout.wide)
            .padding(16)
        }
        .background(ParchmentBackground().ignoresSafeArea())
        .navigationTitle(tr(book.name))
        .toolbar { ToolbarItem(placement: .topBarTrailing) { NavigationLink(value: LibraryPage.search) { Image(systemName: "magnifyingglass") } } }
    }
}
