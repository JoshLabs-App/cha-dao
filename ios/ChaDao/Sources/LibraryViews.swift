import SwiftUI

// MARK: - 查经本界面（搜索、收藏、重点、笔记与编辑弹层）

struct LibraryButtons: View {
    var body: some View {
        HStack(spacing: 4) {
            link(.search, "magnifyingglass")
            link(.favorites, "star")
            link(.notes, "square.and.pencil")
            // 字号和外观原来只在章页的 Aa 菜单里，进不去章就改不了，挪一份到这里
            TextSizeMenu().frame(width: 40, height: 40)
        }
    }
    private func link(_ p: LibraryPage, _ icon: String) -> some View {
        NavigationLink(value: p) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Parch.ink).frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
    }
}

/// 羊皮纸那一套颜色。原来是五个写死的浅色，2026-09-20 接暗黑模式时全部改成动态：
/// 深色一侧沿用 `Palette` 里已经调好的墨色系，不另起一套。
enum Parch {
    static let ink = Palette.dyn(0x1C1410, 0xF0EADD)
    static let muted = Palette.dyn(0x5C4030, 0xB5AC9A)
    static let border = Palette.dyn(0x78350F, 0.28, 0xC8B79A, 0.26)
    /// 卡片底。2026-09-23 从近白 0xFFFCF5 压到 0xFBF7EF —— 近白在羊皮纸上会跳出来，像贴了张
    /// SaaS 卡片（ChatGPT 评审也点了这一条）；压暖一档之后整页才是「一张纸上的分区」。
    static let surface = Palette.dyn(0xFBF7EF, 0.92, 0x241F19, 0.92)
    /// 和 `Palette.amberD` 是同一个金 —— 原来两处各写各的（0xD97707 / 0xDB9600），扫一眼就能看出不一致
    static var accent: Color { Palette.amberD }
}

// MARK: - 搜索

struct SearchView: View {
    @Environment(Store.self) private var store
    @State private var query = ""
    @State private var scope = 0
    @FocusState private var focused: Bool

    struct VerseHit: Identifiable { let id = UUID(); let key: VerseKey; let bookName: String; let text: String }
    struct QuestionHit: Identifiable { let id = UUID(); let book: BookInfo; let chapter: Int; let kind: String; let text: String }

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Parch.muted)
                    TextField(tr("搜经文或查经题目"), text: $query).focused($focused).submitLabel(.search)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Parch.muted) } }
                }
                .padding(10).background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border))
                Picker(tr("范围"), selection: $scope) { Text(tr("经文")).tag(0); Text(tr("查经题目")).tag(1) }.pickerStyle(.segmented)
            }
            .readableWidth()
            .padding(16)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if q.isEmpty {
                        Text(tr("输入关键词，比如「信心」「亚伯拉罕」")).foregroundStyle(Parch.muted).padding(.top, 30).frame(maxWidth: .infinity)
                    } else if scope == 0 {
                        let hits = verseHits(q)
                        Text(hits.count >= 300 ? tr("前 300 条") : tr("{0} 条", hits.count)).font(.caption).foregroundStyle(Parch.muted)
                        ForEach(hits) { h in
                            if let b = store.book(h.key.book) {
                                NavigationLink(value: ChapterKey(book: b, chapter: h.key.chapter, verse: h.key.verse)) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("\(tr(h.bookName)) \(h.key.chapter):\(h.key.verse)").font(.caption.weight(.semibold)).foregroundStyle(Parch.accent)
                                        Text(marked(h.text, q)).font(.body).foregroundStyle(Parch.ink).multilineTextAlignment(.leading)
                                    }
                                    .parchCard()
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else {
                        let hits = questionHits(q)
                        Text(tr("{0} 条", hits.count)).font(.caption).foregroundStyle(Parch.muted)
                        ForEach(hits) { h in
                            NavigationLink(value: ChapterKey(book: h.book, chapter: h.chapter, study: true)) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(tr(h.book.name)) \(h.chapter) · \(tr(h.kind))").font(.caption.weight(.semibold)).foregroundStyle(Parch.accent)
                                    Text(marked(h.text, q)).font(.body).foregroundStyle(Parch.ink).multilineTextAlignment(.leading)
                                }
                                .parchCard()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .readableWidth()
                .padding(.horizontal, 16).padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(ParchmentBackground().ignoresSafeArea())
        .navigationTitle(tr("搜索")).navigationBarTitleDisplayMode(.inline)
        .onAppear { focused = true }
    }

    private func verseHits(_ q: String) -> [VerseHit] {
        var out: [VerseHit] = []
        for b in store.books {
            for c in 1...b.chapters {
                for (i, v) in store.verses(b, c).enumerated() where v.contains(q) {
                    out.append(VerseHit(key: VerseKey(book: b.id, chapter: c, verse: i + 1), bookName: b.name, text: v))
                    if out.count >= 300 { return out }
                }
            }
        }
        return out
    }

    private func questionHits(_ q: String) -> [QuestionHit] {
        var out: [QuestionHit] = []
        for b in store.books where store.hasStudy(b) {
            for c in 1...b.chapters {
                for l in store.lessons(b, c) where l.passage.start.chapter == c {
                    for s in l.flow {
                        for qu in s.questions ?? [] where qu.text.contains(q) || (qu.expectedAnswer ?? "").contains(q) {
                            out.append(QuestionHit(book: b, chapter: c, kind: s.kind, text: qu.text))
                        }
                    }
                }
            }
        }
        return out
    }

    private func marked(_ text: String, _ q: String) -> AttributedString {
        var a = AttributedString(text)
        var r = a.startIndex..<a.endIndex
        while let f = a[r].range(of: q) {
            a[f].backgroundColor = Parch.accent.opacity(0.25)
            a[f].font = .body.weight(.semibold)
            r = f.upperBound..<a.endIndex
        }
        return a
    }
}

// MARK: - 收藏

struct FavoritesView: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    var body: some View {
        let keys = user.favorites.sorted { $0.value > $1.value }.map(\.key)
        let qs = user.favoriteQuestions
        let chs = user.favoriteChapters
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if keys.isEmpty && qs.isEmpty && chs.isEmpty {
                    empty(tr("还没有收藏"), tr("整章在章页右上角点星；经文和查经题长按选「收藏」"))
                }
                if !chs.isEmpty {
                    if !keys.isEmpty || !qs.isEmpty { listHeader(tr("整章")) }
                    ForEach(chs) { c in ChapterFavRow(fav: c) }
                }
                if !keys.isEmpty && (!qs.isEmpty || !chs.isEmpty) { listHeader(tr("经文")) }
                ForEach(keys, id: \.self) { k in
                    if let b = store.book(k.book) {
                        NavigationLink(value: ChapterKey(book: b, chapter: k.chapter, verse: k.verse)) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(tr(b.name)) \(k.chapter):\(k.verse)").font(.caption.weight(.semibold)).foregroundStyle(Parch.accent)
                                    Text(store.verseText(k)).foregroundStyle(Parch.ink).multilineTextAlignment(.leading)
                                }
                                Spacer()
                                Button { withAnimation { user.toggleFavorite(k) } } label: {
                                    Image(systemName: "star.fill").foregroundStyle(Parch.accent)
                                }
                                .buttonStyle(.borderless)
                            }
                            .parchCard()
                        }
                        .buttonStyle(.plain)
                    }
                }
                if !qs.isEmpty {
                    if !keys.isEmpty || !chs.isEmpty { listHeader(tr("查经题")) }
                    ForEach(qs, id: \.key) { QuestionCardRow(card: $0) }
                }
            }
            .readableWidth()
            .padding(16)
        }
        .background(ParchmentBackground().ignoresSafeArea())
        .navigationTitle(tr("收藏")).navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 重点

struct HighlightsView: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    var body: some View {
        let items = user.markedVerses
        let qs = user.markedQuestions
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if items.isEmpty && qs.isEmpty { empty(tr("还没有画重点"), tr("经文上双击、查经题上长按，都能画")) }
                if !items.isEmpty && !qs.isEmpty { listHeader(tr("经文")) }
                ForEach(items, id: \.key) { item in
                    if let b = store.book(item.key.book) {
                        NavigationLink(value: ChapterKey(book: b, chapter: item.key.chapter, verse: item.key.verse)) {
                            HStack(alignment: .top, spacing: 10) {
                                Capsule().fill(item.mark.color.dot).frame(width: 4).padding(.vertical, 2)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(tr(b.name)) \(item.key.chapter):\(item.key.verse)")
                                        .font(.caption.weight(.semibold)).foregroundStyle(Parch.accent)
                                    Text(store.verseText(item.key)).foregroundStyle(Parch.ink)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 0)
                                Button { withAnimation { user.setHighlight(item.key, nil) } } label: {
                                    Image(systemName: "eraser").foregroundStyle(Parch.muted)
                                }
                                .buttonStyle(.borderless)
                            }
                            .parchCard()
                        }
                        .buttonStyle(.plain)
                    }
                }
                if !qs.isEmpty {
                    if !items.isEmpty { listHeader(tr("查经题")) }
                    ForEach(qs, id: \.key) { QuestionCardRow(card: $0) }
                }
            }
            .readableWidth()
            .padding(16)
        }
        .background(ParchmentBackground().ignoresSafeArea())
        .navigationTitle(tr("重点")).navigationBarTitleDisplayMode(.inline)
    }
}

/// 列表里「经文 / 查经题」两段之间的小标题。
@ViewBuilder func listHeader(_ t: String) -> some View {
    Text(t).font(.song(.caption, bold: true)).foregroundStyle(Parch.muted)
        .tracking(1.2).padding(.top, 6)
}

/// 收藏的一整章。
struct ChapterFavRow: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    let fav: ChapterFav
    var body: some View {
        if let b = store.book(fav.bookId) {
            NavigationLink(value: ChapterKey(book: b, chapter: fav.chapter)) {
                HStack(spacing: 10) {
                    Image(systemName: "book.closed.fill").font(.system(size: 14)).foregroundStyle(Parch.accent)
                    Text(tr("{0} 第 {1} 章", tr(fav.bookName), fav.chapter)).font(.song(.headline)).foregroundStyle(Parch.ink)
                    Spacer(minLength: 0)
                    Button { withAnimation { user.toggleChapterFavorite(bookId: fav.bookId, bookName: fav.bookName, chapter: fav.chapter) } } label: {
                        Image(systemName: "star.fill").foregroundStyle(Parch.accent)
                    }
                    .buttonStyle(.borderless)
                }
                .parchCard()
            }
            .buttonStyle(.plain)
        }
    }
}

/// 标记过的一道查经题，点进去回到那一章的查经页。
struct QuestionCardRow: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    let card: QuestionCard
    var body: some View {
        Group {
            if let b = store.book(card.bookId) {
                NavigationLink(value: ChapterKey(book: b, chapter: card.chapter, study: true)) { body(inner: true) }
                    .buttonStyle(.plain)
            } else {
                body(inner: false)
            }
        }
    }

    private func body(inner: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if let c = card.color {
                Capsule().fill(c.dot).frame(width: 4).padding(.vertical, 2)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("{0} {1} · {2} 第 {3} 题", tr(card.bookName), card.chapter, tr(card.stepKind), card.key.number))
                    .font(.caption.weight(.semibold)).foregroundStyle(Parch.accent)
                Text(richText(card.text)).foregroundStyle(Parch.ink).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            if card.favorite { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Parch.accent) }
        }
        .parchCard()
    }
}

// MARK: - 笔记

struct NotesView: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    @State private var editing: VerseKey?
    var body: some View {
        let notes = user.notes.values.sorted { $0.updated > $1.updated }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if notes.isEmpty { empty(tr("还没有笔记"), tr("在经文上长按，选「写笔记」")) }
                ForEach(notes) { n in
                    if let b = store.book(n.key.book) {
                        VStack(alignment: .leading, spacing: 6) {
                            NavigationLink(value: ChapterKey(book: b, chapter: n.key.chapter, verse: n.key.verse)) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(tr(b.name)) \(n.key.chapter):\(n.key.verse)").font(.caption.weight(.semibold)).foregroundStyle(Parch.accent)
                                    Text(store.verseText(n.key)).font(.footnote).foregroundStyle(Parch.muted).lineLimit(2).multilineTextAlignment(.leading)
                                }
                            }
                            .buttonStyle(.plain)
                            Text(n.text).foregroundStyle(Parch.ink)
                            HStack {
                                Text(n.updated.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(Parch.muted)
                                Spacer()
                                Button(tr("编辑")) { editing = n.key }.font(.caption).buttonStyle(.borderless).tint(Parch.accent)
                            }
                        }
                        .parchCard()
                    }
                }
            }
            .readableWidth()
            .padding(16)
        }
        .background(ParchmentBackground().ignoresSafeArea())
        .navigationTitle(tr("笔记")).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { NoteEditor(key: $0) }
    }
}

extension VerseKey: Identifiable { var id: Self { self } }

struct NoteEditor: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    @Environment(\.dismiss) private var dismiss
    let key: VerseKey
    @State private var text = ""
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(store.verseText(key)).font(.callout).foregroundStyle(Parch.muted).parchCard()
                TextEditor(text: $text).scrollContentBackground(.hidden)
                    .padding(8).background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border))
            }
            .padding(16)
            .background(ParchmentBackground().ignoresSafeArea())
            .navigationTitle("\(store.book(key.book)?.name ?? "") \(key.chapter):\(key.verse)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("保存")) { user.setNote(key, text); dismiss() } }
            }
            .onAppear { text = user.notes[key]?.text ?? "" }
        }
        .presentationDetents([.medium, .large])
    }
}

@ViewBuilder func empty(_ title: String, _ hint: String) -> some View {
    VStack(spacing: 6) {
        Text(title).font(.headline).foregroundStyle(Parch.ink)
        Text(hint).font(.footnote).foregroundStyle(Parch.muted)
    }
    .frame(maxWidth: .infinity).padding(.top, 60)
}

extension View {
    func parchCard() -> some View {
        padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border))
    }
}
