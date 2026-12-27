import SwiftUI

// MARK: - 经文阅读视图与重点工具条

struct BibleView: View {
    @Environment(UserData.self) private var user
    @Environment(Store.self) private var store
    @AppStorage("bibleMode") private var bibleModeRaw = BibleMode.zh.rawValue
    let book: BookInfo
    let chapter: Int
    let verses: [String]
    let canJump: Bool
    var highlight: Set<Int> = []
    /// 朗读正读到第几节：正文跟着高亮、跟着滚
    var speaking: Int? = nil
    let onVerse: (Int) -> Void
    @State private var editing: VerseKey?
    /// 上一次用的那支笔，双击直接用它；换色时顺手记住。
    @AppStorage("markColor") private var markColorRaw = MarkColor.yellow.rawValue
    /// 双击哪一节之后，底部小条就对着哪一节
    @State private var barKey: VerseKey?
    @AppStorage("verseLayout") private var layoutRaw = VerseLayout.paragraph.rawValue
    /// 画笔模式：点亮之后**单击就画**。双击画重点仍然一直有效，
    /// 但那个手势没有任何可发现性 —— 新用户根本不知道（2026-09-23 定）
    @AppStorage("penMode") private var penMode = false

    var body: some View {
        let mode = BibleMode(rawValue: bibleModeRaw) ?? .zh
        if VerseLayout(rawValue: layoutRaw) == .verse {
            verseRows(mode)
        } else {
            ParagraphBible(book: book, chapter: chapter, verses: verses, canJump: canJump,
                           mode: mode, cited: highlight, speaking: speaking, pen: penMode, onVerse: onVerse,
                           barKey: $barKey, editing: $editing, pen_color: $markColorRaw)
                .background(ParchmentBackground().ignoresSafeArea())
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let k = barKey { markBar(k) }
                }
                .sheet(item: $editing) { NoteEditor(key: $0) }
        }
    }

    /// 双击 / 长按之后贴底的小条，两种排版共用。
    @ViewBuilder private func markBar(_ k: VerseKey) -> some View {
        MarkBar(key: k,
                ref: "\(tr(book.name)) \(k.chapter):\(k.verse)",
                pen: $markColorRaw,
                onNote: { editing = k },
                onClose: { withAnimation { barKey = nil } })
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// 一节一行的老排版，留作备选（Aa 菜单 → 排版 → 逐节）。
    @ViewBuilder private func verseRows(_ mode: BibleMode) -> some View {
        let heads = store.headings(book, chapter)
        let en = mode.showsEn ? store.parallelVerses(book, chapter) : []
        let shown = mode.showsEn ? [store.primaryID, store.parallelID] : [store.primaryID]
        ScrollViewReader { proxy in
            List {
                // 读之前先求开眼（诗 119:18），和段落排版一致（2026-09-25 补：原来只有段落排版有）
                PrayLine()
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
                // 联网版本还在取的时候给个交代
                OnlineVerseStatus(version: store.primaryID, book: book, chapter: chapter)
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
                ForEach(Array(verses.enumerated()), id: \.offset) { i, v in
                let k = VerseKey(book: book.id, chapter: chapter, verse: i + 1)
                VStack(alignment: .leading, spacing: 0) {
                // 段落小标题：课件的「本章地图」优先，没有才用 WEB 的分段
                if let h = heads[i + 1] {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(mode == .en && !h.en.isEmpty ? h.en : h.zh)
                            .font(.song(.subheadline, bold: true)).foregroundStyle(Palette.clayD)
                        if mode == .both, !h.en.isEmpty {
                            Text(h.en).font(.caption).foregroundStyle(Palette.ink2)
                        }
                    }
                    .padding(.top, i == 0 ? 2 : 14).padding(.bottom, 6)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(i + 1)").font(.caption).foregroundStyle(Parch.muted).frame(width: 24, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 4) {
                        if mode.showsZh {
                            Text(v).font(.body).foregroundStyle(Parch.ink).lineSpacing(5)
                                .padding(.horizontal, 4).padding(.vertical, 2)
                                .background {
                                    // 画上的重点铺在字底下，像马克笔划过一段；没画时这层是空的，行高不变
                                    if let m = user.highlight(k) {
                                        RoundedRectangle(cornerRadius: 8).fill(m.color.fill)
                                    }
                                }
                        }
                        if mode.showsEn, i < en.count, !en[i].isEmpty {
                            Text(en[i])
                                .font(.callout).foregroundStyle(mode == .en ? Parch.ink : Parch.muted)
                                .lineSpacing(4)
                                .padding(.horizontal, 4).padding(.vertical, 2)
                                .background {
                                    if mode == .en, let m = user.highlight(k) {
                                        RoundedRectangle(cornerRadius: 8).fill(m.color.fill)
                                    }
                                }
                        }
                        if let n = user.notes[k] {
                            Label(n.text, systemImage: "square.and.pencil").font(.footnote).foregroundStyle(Parch.muted).lineLimit(2)
                                .onTapGesture { editing = k }
                        }
                    }
                    Spacer(minLength: 0)
                    if user.isFavorite(k) { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Parch.accent) }
                }
                }
                .readableWidth()
                .contentShape(Rectangle())
                // 双击 = 画重点（用上次那支笔），同时把底部小条对到这一节：换色、收藏、写笔记都在那儿
                .onTapGesture(count: 2) {
                    let c = MarkColor(rawValue: markColorRaw) ?? .yellow
                    withAnimation(.easeOut(duration: 0.16)) { user.toggleHighlight(k, c) }
                    barKey = k
                }
                .onTapGesture { if canJump { onVerse(i + 1) } }
                .contextMenu {
                    Menu {
                        ForEach(MarkColor.allCases) { c in
                            Button {
                                user.setHighlight(k, c); markColorRaw = c.rawValue
                            } label: { Label(c.label, systemImage: "highlighter") }
                        }
                        if user.highlight(k) != nil {
                            Button(role: .destructive) { user.setHighlight(k, nil) } label: {
                                Label(tr("取消重点"), systemImage: "eraser")
                            }
                        }
                    } label: { Label(tr("画重点"), systemImage: "highlighter") }
                    Button { user.toggleFavorite(k) } label: {
                        Label(user.isFavorite(k) ? tr("取消收藏") : tr("收藏"), systemImage: user.isFavorite(k) ? "star.slash" : "star")
                    }
                    Button { editing = k } label: { Label(user.notes[k] == nil ? tr("写笔记") : tr("编辑笔记"), systemImage: "square.and.pencil") }
                    Button { UIPasteboard.general.string = tr("{0}（{1} {2}:{3}）", v, tr(book.name), chapter, i + 1) } label: { Label(tr("复制"), systemImage: "doc.on.doc") }
                    if canJump { Button { onVerse(i + 1) } label: { Label(tr("看相关查经题"), systemImage: "list.bullet.rectangle") } }
                }
                .listRowSeparator(.hidden)
                .listRowBackground(speaking == i + 1 ? Palette.leafBg
                                   : highlight.contains(i + 1) ? Parch.accent.opacity(0.18) : Color.clear)
                }
                // 版权译本的署名。**跟着经文走、不能收起**——这是授权条件。
                BibleNotice(versionIDs: shown)
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let k = barKey { markBar(k) }
            }
            .background(ParchmentBackground().ignoresSafeArea())
            .onAppear { if let first = highlight.min() { proxy.scrollTo(first - 1, anchor: .center) } }
            .onChange(of: highlight) { _, h in
                if let first = h.min() { withAnimation { proxy.scrollTo(first - 1, anchor: .center) } }
            }
        }
        .sheet(item: $editing) { NoteEditor(key: $0) }
    }
}

/// 双击经文之后贴在底部的小条。
///
/// 双击本身已经把重点画上了（最常做的事一步到位），这条是用来做剩下那几件的：
/// 换一支笔、收藏、写笔记、擦掉。不做成每节旁边常驻的按钮——读经文时屏幕要干净。
struct MarkBar: View {
    @Environment(UserData.self) private var user
    let key: VerseKey
    let ref: String
    @Binding var pen: String
    let onNote: () -> Void
    let onClose: () -> Void

    var body: some View {
        GlassRow {
            HStack(spacing: 9) {
                Text(ref).font(.song(.footnote)).foregroundStyle(Palette.ink2).lineLimit(1)
                    .padding(.trailing, 2)
                ForEach(MarkColor.allCases) { c in
                    Button {
                        user.setHighlight(key, c); pen = c.rawValue
                    } label: {
                        Circle().fill(c.dot).frame(width: 24, height: 24)
                            .overlay(Circle().stroke(Palette.ink.opacity(user.highlight(key)?.color == c ? 0.7 : 0), lineWidth: 2))
                            .padding(2)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                Rectangle().fill(Palette.edge).frame(width: 1, height: 22)
                icon(user.isFavorite(key) ? "star.fill" : "star", tint: user.isFavorite(key) ? Palette.amberD : Palette.ink2) {
                    user.toggleFavorite(key)
                }
                icon("square.and.pencil", tint: Palette.ink2, action: onNote)
                if user.highlight(key) != nil {
                    icon("eraser", tint: Palette.ink2) { user.setHighlight(key, nil) }
                }
                icon("xmark", tint: Palette.ink2, action: onClose)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .floatingGlass(cornerRadius: 16)
        }
        .padding(.bottom, 12)
    }

    private func icon(_ name: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 15, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
