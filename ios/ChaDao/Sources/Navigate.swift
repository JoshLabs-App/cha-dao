import SwiftUI

// MARK: - 章与章之间怎么走
//
// 一章读完要能直接翻下一章，也要能随时跳到别的书卷（Josh 2026-09-22 提）。
// 翻页不新开一层导航 —— `ChapterView` 里 book/chapter 是 @State，翻页只是换内容，
// 否则连读十章就压了十层返回栈。

extension Store {
    /// 下一章：本卷翻完接下一卷第 1 章；整本圣经最后一章返回 nil。
    func nextChapter(_ book: BookInfo, _ chapter: Int) -> (book: BookInfo, chapter: Int)? {
        if chapter < book.chapters { return (book, chapter + 1) }
        guard let i = books.firstIndex(where: { $0.id == book.id }), i + 1 < books.count else { return nil }
        return (books[i + 1], 1)
    }

    /// 上一章：本卷第 1 章再往前是上一卷的最后一章。
    func prevChapter(_ book: BookInfo, _ chapter: Int) -> (book: BookInfo, chapter: Int)? {
        if chapter > 1 { return (book, chapter - 1) }
        guard let i = books.firstIndex(where: { $0.id == book.id }), i > 0 else { return nil }
        let p = books[i - 1]
        return (p, p.chapters)
    }
}

/// 读经时随手翻目录用的弹层：左边书卷、右边章号，点一下就跳，不离开当前这一页。
///
/// 和首页那个 `BookIndex` 是两回事：那个是「进圣经」的大目录（带分组色、两约分栏），
/// 这个是「正在读某一章、想换一章」用的，窄、密、一屏能点到。
struct ChapterPicker: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let current: ChapterKey
    let pick: (BookInfo, Int) -> Void

    @State private var sel: BookInfo?

    private var book: BookInfo { sel ?? current.book }

    var body: some View {
        NavigationStack {
            // 2026-09-22 Josh：「圣经目录看起来没有优化好」（指的是内页点「目录」这个面板）。
            // 原来按 horizontalSizeClass 排版 —— 但这是个 sheet，iPad 上它只有 ~350pt 宽，
            // size class 却仍是 regular，于是左边书卷列按 iPad 宽度吃掉 260pt，右边章号挤成一条。
            // 改成按**这个面板自己的宽度**排。
            GeometryReader { geo in
                let w = geo.size.width
                let narrow = w < 560
                HStack(spacing: 0) {
                    books(width: narrow ? max(132, w * 0.40) : 250, narrow: narrow)
                    Divider()
                    chapters(narrow: narrow)
                }
            }
            .background(ParchmentBackground().ignoresSafeArea())
            .navigationTitle(tr("圣经目录"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("关闭")) { dismiss() }.font(.song(.body))
                }
            }
        }
        .presentationDetents([.large])
    }

    /// 左边：书卷。带分组小标题和色条，和主目录一套观感；打开时滚到正在读的那卷。
    private func books(width: CGFloat, narrow: Bool) -> some View {
        let books = store.books
        var groups: [String] = []
        for b in books where !groups.contains(b.group) { groups.append(b.group) }
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                    ForEach(groups, id: \.self) { g in
                        let color = Palette.lift(BookIndex.groupColor[g] ?? 0x6B6456)
                        Text(g).font(.song(.subheadline, bold: true)).foregroundStyle(color)
                            .padding(.horizontal, 12).padding(.top, 13).padding(.bottom, 4)
                        ForEach(books.filter { $0.group == g }) { b in
                            let on = b.id == book.id
                            Button { sel = b } label: {
                                HStack(spacing: 6) {
                                    Text(tr(b.name))
                                        .font(.song(narrow ? .body : .title3, bold: on))
                                        .foregroundStyle(on ? Palette.clayD : Palette.ink)
                                        .lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
                                    Spacer(minLength: 0)
                                    if b.id == current.book.id {
                                        Image(systemName: "book.fill").font(.system(size: 9))
                                            .foregroundStyle(Palette.amberD)
                                    }
                                }
                                .padding(.horizontal, 12).frame(height: narrow ? 40 : 46)
                                .background(on ? Palette.clayBg : .clear)
                                .overlay(alignment: .leading) {
                                    Rectangle().fill(color).frame(width: 2.5)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(b.id)
                        }
                    }
                }
                .padding(.bottom, 16)
            }
            .onAppear { proxy.scrollTo(current.book.id, anchor: .center) }
        }
        .frame(width: width)
    }

    /// 右边：章号。列数按可用宽度自适应 —— 原来写死八列，面板一窄就挤成一团。
    private func chapters(narrow: Bool) -> some View {
        let side: CGFloat = narrow ? 46 : 54
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(tr(book.name)).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
                    Text(tr("{0} 章", book.chapters)).font(.song(.caption)).foregroundStyle(Palette.ink2)
                    Spacer(minLength: 0)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: side), spacing: 8)], spacing: 8) {
                    ForEach(1...book.chapters, id: \.self) { c in
                        let has = !store.lessons(book, c).isEmpty
                        let here = book.id == current.book.id && c == current.chapter
                        Button {
                            pick(book, c)
                            dismiss()
                        } label: {
                            Text("\(c)").font(.system(size: narrow ? 16 : 18, weight: .semibold))
                                .foregroundStyle(here ? Palette.onClay : Palette.ink)
                                .frame(maxWidth: .infinity).frame(height: side - 6)
                                .background(here ? Palette.clay : Parch.surface, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(has ? Parch.accent.opacity(0.7) : Parch.border,
                                                  lineWidth: has ? 1.5 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
        }
    }
}
