import SwiftUI

// MARK: - 章阅读容器（经文与查经切换、画笔与朗读浮条）

/// 原始值是身份（存盘、比较都用它），**不跟着界面语言变**；上屏的是 `label`。
enum ChapterTab: String, CaseIterable {
    case bible = "圣经", study = "查经"
    var label: String { self == .bible ? tr("圣经") : tr("查经") }
}

/// 现场模式：带组当下用的那一档（2026-09-23 和 ChatGPT 一起定）。
///
/// 备课和带组要的是相反的默认值 —— 备课要「一段一段看、答案摊开」，
/// 带组要「问题全在眼前、答案收起来」。原来两条默认规则各管各的，互相打架。
enum FieldMode {
    static let key = "fieldMode"
    static var on: Bool { UserDefaults.standard.bool(forKey: key) }
}

struct ChapterView: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    @Environment(\.horizontalSizeClass) private var hSize
    // 翻页不新开一层导航：连读十章不该压十层返回栈，所以这两个是 @State，翻页只换内容
    @State private var book: BookInfo
    @State private var chapter: Int
    @State private var tab: ChapterTab
    @State private var verseFilter: Int?
    @State private var highlight: Set<Int>
    @State private var picking = false
    @State private var sharing = false
    @AppStorage("penMode") private var penOn = false
    @AppStorage("markColor") private var markColor = MarkColor.yellow.rawValue
    @AppStorage(FieldMode.key) private var fieldMode = false
    /// 这次换章是朗读自动接的，不是手点的 —— 自动接的要继续读下去
    @State private var auto = false
    private var reader = Reader.shared

    init(book: BookInfo, chapter: Int, verse: Int? = nil, through: Int? = nil, study: Bool = false) {
        _book = State(initialValue: book)
        _chapter = State(initialValue: chapter)
        _tab = State(initialValue: study ? .study : .bible)
        _highlight = State(initialValue: verse.map { v in Set(v...max(v, through ?? v)) } ?? [])
    }

    var body: some View {
        let lessons = store.lessons(book, chapter)
        // iPad 宽屏：经文和查经并排，本来要来回切的两件事变成一眼都在
        // —— 点左边某节，右边只留引用这节的题；点右边的出处，左边直接高亮那一段。
        let split = hSize == .regular && !lessons.isEmpty

        Group {
            if split {
                HStack(spacing: 0) {
                    bible(lessons, split: true)
                        .containerRelativeFrame(.horizontal) { w, _ in w * Layout.bibleFraction }
                    Divider()
                    study(lessons, split: true)
                }
            } else {
                // 两个视图都常驻，只切显示：来回切换时各自的滚动位置、展开状态都保留
                ZStack {
                    bible(lessons, split: false)
                        .opacity(tab == .bible ? 1 : 0)
                        .allowsHitTesting(tab == .bible)
                    study(lessons, split: false)
                        .opacity(tab == .study ? 1 : 0)
                        .allowsHitTesting(tab == .study)
                }
            }
        }
        .navigationTitle("\(tr(book.name)) \(chapter)")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // 正在朗读 / 正在画笔时，底部给一条随手能点的浮条 ——
            // 这两件事都是「进行中的状态」，藏进菜单里现场根本来不及点（2026-09-23 定）
            VStack(spacing: 6) {
                if penOn { penBar }
            }
            .padding(.bottom, penOn ? 4 : 0)
        }
        .sheet(isPresented: $sharing) { ShareChapterSheet(book: book, chapter: chapter) }
        .sheet(isPresented: $picking) {
            ChapterPicker(current: ChapterKey(book: book, chapter: chapter)) { b, c in go((b, c)) }
        }
        .onAppear {
            record(lessons)
            // 正在读的是别的章（从别处点进来的）就别再念了
            if reader.playing, !reader.isReading(book.id, chapter) { reader.stop() }
        }
        // 翻页后：重新记一笔；是朗读自动翻过来的就接着念下去
        .onChange(of: "\(book.id)#\(chapter)") { _, _ in
            record(store.lessons(book, chapter))
            if auto {
                auto = false
                let mode = BibleMode(rawValue: UserDefaults.standard.integer(forKey: "bibleMode")) ?? .zh
                reader.start(book: book, chapter: chapter, verses: store.verses(book, chapter),
                             en: mode.showsEn ? store.parallelVerses(book, chapter) : [], mode: mode)
            } else if reader.playing {
                reader.stop()
            }
        }
        // 一章念完了：自动翻下一章接着念，念到整本圣经末尾就停
        .onChange(of: reader.pendingNext) { _, v in
            guard v else { return }
            reader.pendingNext = false
            if let t = store.nextChapter(book, chapter) {
                auto = true
                book = t.book; chapter = t.chapter
                highlight = []; verseFilter = nil
            } else {
                reader.stop()
            }
        }
        .toolbar {
            // 并排时两边都在，切换器没有意义
            if !split {
                ToolbarItem(placement: .principal) {
                    Picker(tr("视图"), selection: $tab) {
                        ForEach(ChapterTab.allCases, id: \.self) { Text($0.label) }
                    }
                    .pickerStyle(.segmented).frame(width: 160)
                }
            }
            // 章页的工具全在右上角（Josh 2026-09-22：「下面的图标与主图标重叠了…把图标放到右上角？」）
            // 底下那条浮条撤了 —— 主菜单现在常驻，两条叠在一起太挤。
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { if let t = store.prevChapter(book, chapter) { go(t) } } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(store.prevChapter(book, chapter) == nil)

                Button { if let t = store.nextChapter(book, chapter) { go(t) } } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(store.nextChapter(book, chapter) == nil)

                Button { picking = true } label: { Image(systemName: "list.bullet") }

                // 画笔：点亮之后单击即画（双击画重点一直都在，但那个手势没有可发现性）
                Menu {
                    ForEach(MarkColor.allCases) { c in
                        Button {
                            markColor = c.rawValue
                            penOn = true
                        } label: { Label(c.label, systemImage: "highlighter") }
                    }
                    if penOn {
                        Divider()
                        Button(tr("收起画笔"), systemImage: "xmark") { penOn = false }
                    }
                } label: {
                    Image(systemName: penOn ? "highlighter" : "highlighter")
                        .foregroundStyle(penOn ? Palette.clayD : Palette.ink2)
                } primaryAction: {
                    penOn.toggle()
                }

                ReadButton(book: book, chapter: chapter)

                Menu {
                    Button(tr("分享本章"), systemImage: "square.and.arrow.up") { sharing = true }
                    Divider()
                    // 现场模式：环节全展开、参考答案收起（带组当下用的那一档）
                    Toggle(isOn: $fieldMode) {
                        Label(tr("现场模式"), systemImage: "person.3")
                    }
                    Divider()
                    let on = user.isChapterFavorite(book.id, chapter)
                    Button(on ? tr("取消收藏本章") : tr("收藏本章"), systemImage: on ? "star.slash" : "star") {
                        user.toggleChapterFavorite(bookId: book.id, bookName: book.name, chapter: chapter)
                    }
                    NavigationLink(value: LibraryPage.notes) { Label(tr("我的笔记"), systemImage: "list.bullet.rectangle") }
                    NavigationLink(value: LibraryPage.search) { Label(tr("搜索"), systemImage: "magnifyingglass") }
                    Divider()
                    TextSizeMenuItems()
                } label: {
                    Image(systemName: user.isChapterFavorite(book.id, chapter) ? "star.fill" : "ellipsis.circle")
                }
            }
        }
    }

    /// 画笔浮条：换色、收笔，一眼知道自己还在画笔模式
    private var penBar: some View {
        GlassRow {
            HStack(spacing: 10) {
                Image(systemName: "highlighter").font(.system(size: 14)).foregroundStyle(Palette.clayD)
                Text(tr("点哪一节就画哪一节")).font(.song(.footnote)).foregroundStyle(Palette.ink2)
                ForEach(MarkColor.allCases) { c in
                    Button { markColor = c.rawValue } label: {
                        Circle().fill(c.dot)
                            .frame(width: 20, height: 20)
                            .overlay {
                                Circle().stroke(Palette.ink.opacity(markColor == c.rawValue ? 0.5 : 0),
                                                lineWidth: 2)
                            }
                    }
                    .buttonStyle(.plain)
                }
                Button { penOn = false } label: {
                    Text(tr("收笔")).font(.song(.footnote, bold: true)).foregroundStyle(Palette.clayD)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, Gap.card).padding(.vertical, 10)
            .floatingGlass(cornerRadius: Radius.large)
        }
    }

    /// 翻到另一章：只换内容，不入栈。上一次点的节、上一次的筛选都清掉。
    private func go(_ t: (book: BookInfo, chapter: Int)) {
        highlight = []
        verseFilter = nil
        book = t.book
        chapter = t.chapter
    }

    private func record(_ lessons: [Lesson]) {
        user.visit(ChapterVisit(bookId: book.id, bookName: book.name, chapter: chapter,
                                hasStudy: !lessons.isEmpty, updated: .now))
    }

    private func bible(_ lessons: [Lesson], split: Bool) -> some View {
        BibleView(book: book, chapter: chapter, verses: store.verses(book, chapter),
                  canJump: !lessons.isEmpty, highlight: highlight,
                  speaking: reader.isReading(book.id, chapter) ? reader.verse : nil) { v in
            highlight = []
            verseFilter = v
            if !split { tab = .study }
        }
    }

    private func study(_ lessons: [Lesson], split: Bool) -> some View {
        StudyView(lessons: lessons, book: book, chapter: chapter, verseFilter: $verseFilter,
                  onCite: { vs in
                      highlight = vs
                      if !split { tab = .bible }
                  })
    }
}
