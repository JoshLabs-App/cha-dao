import SwiftUI

// MARK: - 查经问题卡片与引用经文展开

struct QuestionRow: View {
    @Environment(UserData.self) private var user
    @Environment(Store.self) private var store
    @AppStorage("bibleMode") private var bibleModeRaw = BibleMode.zh.rawValue
    @AppStorage("markColor") private var markColorRaw = MarkColor.yellow.rawValue
    let q: Lesson.Question
    let number: Int
    let tone: Tone
    let cited: Set<Int>
    let external: CiteRef?
    /// 这道题引用的经文，直接摊在卡片里 —— 备课时不该为了看一节经文来回跳
    let refs: [CiteRef]
    let slot: QuestionSlot
    let onSeen: () -> Void
    let onCite: () -> Void
    /// 备课时参考思路默认展开（2026-09-21 Josh 定）；**现场模式下默认收起** ——
    /// 带组时答案摊在眼前，人会照着念，那一晚就废了（2026-09-23 定）。
    /// **观察题一律默认收起**（2026-09-25 Josh「123456都做」）：观察的答案本来就在经文里，
    /// 要自己先在经文里找到，不是先看资料。点一下仍然可以展开。
    @State private var toggled = false
    private var open: Bool { (!FieldMode.on && slot.stepKind != "观察") != toggled }

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            // 题号：口头说「我们看第 6 题」要对得上，所以是全课连续编号
            // 题号收敛成中性的一颗：一屏里赭红 / 金色同时出现在标题、编号、标签、图标上时，
            // 强调色就不再是强调（2026-09-23，ChatGPT 评审也点了「红色使用过量」）
            Text("\(number)").font(.system(.footnote, design: .rounded).weight(.semibold))
                .foregroundStyle(Palette.ink2)
                .frame(width: 26, height: 26)
                .background(Palette.edge.opacity(0.35), in: Circle())
                .padding(.top, 3)

            VStack(alignment: .leading, spacing: 9) {
                Text(richText(q.text)).font(.song(.body)).foregroundStyle(Palette.ink).lineSpacing(6)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 14) {
                    if q.expectedAnswer != nil {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                                .rotationEffect(.degrees(open ? 180 : 0))
                            Text(tr("参考思路")).font(.song(.footnote))
                        }
                        .foregroundStyle(Palette.amberD)
                    }
                    // 出处从抢眼的胶囊降级成一行淡文字，不再把正文打碎
                    if let b = q.textualBasis {
                        if cited.isEmpty, let r = external {
                            NavigationLink(value: ChapterKey(book: r.book, chapter: r.chapter, verse: r.verses.first, through: r.verses.last)) {
                                citeLabel(b, icon: "arrow.up.right")
                            }
                            .buttonStyle(.plain)
                        } else if cited.isEmpty {
                            citeLabel(b, icon: nil)
                        } else {
                            Button(action: onCite) { citeLabel(b, icon: "book") }
                                .buttonStyle(.plain)
                        }
                    }
                    Spacer(minLength: 0)
                }

                if open, !refs.isEmpty {
                    let mode = BibleMode(rawValue: bibleModeRaw) ?? .zh
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(Array(refs.enumerated()), id: \.offset) { _, r in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(refTitle(r)).font(.song(.caption, bold: true))
                                    .foregroundStyle(Palette.clayD).tracking(0.5)
                                // 引用的经文按段落连排，不再一节一行 —— 和圣经页一致（2026-09-21 Josh 定）
                                if mode == .both {
                                    // 两栏对照时一节一节交替（JOSHUA 2026-10-14）
                                    ForEach(r.verses, id: \.self) { v in
                                        let one = CiteRef(book: r.book, chapter: r.chapter, verses: [v])
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(flowedRef(one, mode: mode, english: false)).lineSpacing(5)
                                            Text(flowedRef(one, mode: mode, english: true)).lineSpacing(4)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                } else {
                                    if mode.showsZh {
                                        Text(flowedRef(r, mode: mode, english: false)).lineSpacing(5)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    if mode.showsEn {
                                        Text(flowedRef(r, mode: mode, english: true)).lineSpacing(4)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                        }
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.scripture, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .leading) {
                        Capsule().fill(Palette.clayD.opacity(0.35)).frame(width: 2).padding(.vertical, 8)
                    }
                    .transition(.opacity)
                }

                if open, let a = q.expectedAnswer {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(richText(a)).font(.song(.callout)).foregroundStyle(Palette.ink).lineSpacing(5)
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.amberBg.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
                    .transition(.asymmetric(insertion: .scale(scale: 0.94, anchor: .top).combined(with: .opacity), removal: .opacity))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // 底色 + 左侧色条画在同一层里再一起裁圆角：分开画的话色条是直边，
            // 会从卡片的圆角里探出去（2026-09-21 Josh 指出「左边的线跟它的框不匹配」）
            let card = user.card(slot.key)
            RoundedRectangle(cornerRadius: 12)
                .fill(card?.color?.fill ?? Parch.surface)
                .overlay(alignment: .leading) {
                    Rectangle().fill(Palette.clayD.opacity(tone.emphasis)).frame(width: 3)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            if user.card(slot.key)?.favorite == true {
                Image(systemName: "star.fill").font(.caption2).foregroundStyle(Palette.amberD)
                    .padding(8)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { toggled.toggle() } }
        .contextMenu {
            Menu {
                ForEach(MarkColor.allCases) { c in
                    Button {
                        user.setQuestionHighlight(slot, c); markColorRaw = c.rawValue
                    } label: { Label(c.label, systemImage: "highlighter") }
                }
                if user.card(slot.key)?.color != nil {
                    Button(role: .destructive) { user.setQuestionHighlight(slot, nil) } label: {
                        Label(tr("取消重点"), systemImage: "eraser")
                    }
                }
            } label: { Label(tr("画重点"), systemImage: "highlighter") }
            Button { user.toggleQuestionFavorite(slot) } label: {
                let on = user.card(slot.key)?.favorite == true
                Label(on ? tr("取消收藏") : tr("收藏"), systemImage: on ? "star.slash" : "star")
            }
            Button { UIPasteboard.general.string = q.text } label: { Label(tr("复制题目"), systemImage: "doc.on.doc") }
        }
        .onAppear(perform: onSeen)
    }

    /// 「创世记 32:24–28」
    /// 把一处引用的几节拼成一段连排文字：节号小一号、抬高一点，正文接着走，不换行。
    /// 和圣经页的 `ParagraphBible.build` 是同一套观感，只是这里是只读的，不需要命中测试。
    private func flowedRef(_ r: CiteRef, mode: BibleMode, english: Bool) -> AttributedString {
        let e = english ? store.parallelVerses(r.book, r.chapter) : []
        var out = AttributedString()
        for v in r.verses {
            let t = english
                ? (v - 1 < e.count ? e[v - 1] : "")
                : store.verseText(VerseKey(book: r.book.id, chapter: r.chapter, verse: v))
            if t.isEmpty { continue }
            var num = AttributedString("\(v) ")
            num.font = .system(size: 10, weight: .semibold)
            num.foregroundColor = Palette.ink2
            num.baselineOffset = 4
            out.append(num)
            var body = AttributedString(t + (english ? " " : ""))
            body.font = english ? .footnote : .song(.callout)
            body.foregroundColor = english && mode == .both ? Palette.ink2 : Palette.ink
            out.append(body)
        }
        return out
    }

    private func refTitle(_ r: CiteRef) -> String {
        guard let a = r.verses.first else { return tr(r.book.name) }
        let tail = r.verses.count > 1 ? "–\(r.verses.last ?? a)" : ""
        return "\(tr(r.book.name)) \(r.chapter):\(a)\(tail)"
    }

    private func citeLabel(_ text: String, icon: String?) -> some View {
        HStack(spacing: 3) {
            if let icon { Image(systemName: icon).font(.system(size: 10)) }
            Text(text).font(.song(.footnote))
        }
        .foregroundStyle(Palette.ink2)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.amberD.opacity(0.45)).frame(height: 1).offset(y: 2)
        }
    }
}
