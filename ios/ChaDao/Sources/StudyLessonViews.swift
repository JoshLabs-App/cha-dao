import SwiftUI

// MARK: - 查经讲义视图、本课要旨卡片与环节分组

struct StudyView: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    let lessons: [Lesson]
    let book: BookInfo
    let chapter: Int
    @Binding var verseFilter: Int?
    let onCite: (Set<Int>) -> Void

    var body: some View {
        if lessons.isEmpty {
            ContentUnavailableView(tr("这一章还没有查经"), systemImage: "book.closed", description: Text(tr("第一版只有创世记、约翰福音带查经内容")))
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(ParchmentBackground().ignoresSafeArea())
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if let v = verseFilter {
                        HStack {
                            Image(systemName: "line.3.horizontal.decrease.circle.fill").foregroundStyle(Palette.amberD)
                            Text(tr("只看引用第 {0} 节的题", v)).font(.song(.subheadline, bold: true))
                            Spacer()
                            Button(tr("显示全部")) { withAnimation { verseFilter = nil } }
                                .font(.song(.subheadline)).buttonStyle(.borderedProminent).tint(Palette.amber)
                        }
                        .padding(12).background(Palette.amberBg, in: RoundedRectangle(cornerRadius: 12))
                    }
                    ForEach(lessons) { l in
                        if verseFilter == nil {
                            LessonHeader(lesson: l) { onCite($0) }
                        }
                        ForEach(Array(l.flow.enumerated()), id: \.element.id) { si, step in
                            let qs = (step.questions ?? []).filter { q in
                                guard let v = verseFilter else { return true }
                                return q.cites(book: book, chapter: chapter, in: store).contains(v)
                            }
                            // 「承诺」环节 2026-09-25 取消（去流程化）；旧内容包里还有的话不显示
                            if step.kind != "承诺", verseFilter == nil || !qs.isEmpty {
                                StepSection(step: step, questions: qs, showNotes: verseFilter == nil,
                                            book: book, chapter: chapter, lessonId: l.id,
                                            numberOffset: offset(in: l, upTo: si), isFirst: si == 0,
                                            onCite: onCite,
                                            onSeen: { kind, n in record(l, step: kind, number: n) })
                            }
                        }
                    }
                    // 查经查到最后要落在这两件事上（Josh 2026-09-22）
                    if verseFilter == nil {
                        ClosingCards(book: book, chapter: chapter)
                        // 资料只是辅助（2026-09-25 Josh 定的原话）
                        ToolNote()
                    }
                }
                .readableWidth()
                .padding(16)
            }
            .background(ParchmentBackground().ignoresSafeArea())
            .softScrollEdge()
            .onAppear { record(lessons.first, step: nil, number: 0) }
        }
    }

    /// 某个环节的第一题在全课里是第几题。
    private func offset(in lesson: Lesson, upTo index: Int) -> Int {
        lesson.flow.prefix(index).reduce(0) { $0 + ($1.questions?.count ?? 0) }
    }

    private func record(_ lesson: Lesson?, step: String?, number: Int) {
        guard let lesson else { return }
        let existing = user.mark(of: lesson.id)
        // 往回滑不倒退进度，也就不用每次滑动都写一次盘
        if let e = existing, number <= e.questionNumber, e.questionTotal == lesson.questionCount { return }
        user.note(ReadMark(lessonId: lesson.id, bookId: book.id, bookName: book.name, chapter: chapter,
                           lessonTitle: lesson.title,
                           stepKind: step ?? existing?.stepKind ?? lesson.flow.first?.kind ?? "开场",
                           questionNumber: max(number, existing?.questionNumber ?? 0),
                           questionTotal: lesson.questionCount,
                           done: existing?.done ?? false, updated: .now))
    }
}

// MARK: - 本课卡片

struct LessonHeader: View {
    let lesson: Lesson
    /// 点本章地图的某一段 → 跳到圣经页并高亮那一段
    let onSection: (Set<Int>) -> Void
    /// 要旨和三个目标默认摊开 —— 打开就该看到全部，不用一处处点（2026-09-21 Josh 定）
    @State private var expanded = true
    @State private var picked: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(lesson.title).font(.song(.title, bold: true)).foregroundStyle(Palette.ink)

            // 这一课叫什么、多长、几题 —— 首屏先回答这三件事
            HStack(spacing: 8) {
                if let g = lesson.genre { Text(g) }
                if lesson.genre != nil { Text("|").foregroundStyle(Palette.edge) }
                Text(tr("{0} 题", lesson.questionCount))
                Text("|").foregroundStyle(Palette.edge)
                Text(tr("约 {0} 分钟", lesson.plannedMinutes))
            }
            .font(.song(.subheadline)).foregroundStyle(Palette.ink2)

            if let sections = lesson.structure, !sections.isEmpty {
                ChapterMap(sections: sections, picked: picked) { sec in
                    picked = sec.id
                    if let (a, b) = sec.verseRange { onSection(Set(a...b)) }
                }
            }

            if let b = lesson.bigIdea {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("本课要带出的")).font(.song(.caption, bold: true)).foregroundStyle(Palette.clayD).tracking(1)
                    // 要旨原来整块红底铺满首屏，一屏读不完就劝退；压成两行，想看全文再展开
                    Text(b).font(.song(.callout)).foregroundStyle(Palette.ink).lineSpacing(5)
                        .lineLimit(expanded ? nil : 2)
                    Button {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { expanded.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(expanded ? tr("收起") : tr("展开整章要旨")).font(.song(.footnote))
                            Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                        }
                        .foregroundStyle(Palette.amberD)
                    }
                    .buttonStyle(.plain)
                }
            }

            if expanded, let o = lesson.objectives {
                VStack(alignment: .leading, spacing: 6) {
                    objective(tr("脑"), o.head)
                    objective(tr("心"), o.heart)
                    objective(tr("手"), o.hands)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .card()
    }

    @ViewBuilder private func objective(_ tag: String, _ text: String?) -> some View {
        if let t = text {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(tag).font(.song(.caption, bold: true)).foregroundStyle(Palette.onClay)
                    .frame(width: 22, height: 22).background(Palette.clayD, in: Circle())
                Text(t).font(.song(.footnote)).foregroundStyle(Palette.ink).lineSpacing(3)
            }
            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.clayBg, in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

/// 本章地图：把课件的 `structure` 直接摆到界面上，一眼看出全章骨架和自己在哪一段。
/// 每一段都可以点——点了就跳到圣经页，把那一段标出来。
struct ChapterMap: View {
    let sections: [Lesson.Section]
    var picked: String?
    let onTap: (Lesson.Section) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("本章地图")).font(.song(.caption, bold: true)).foregroundStyle(Palette.ink2).tracking(1)
            HStack(alignment: .top, spacing: 5) {
                ForEach(sections) { sec in
                    let on = picked == sec.id
                    Button { onTap(sec) } label: {
                        VStack(spacing: 5) {
                            Capsule().fill(on ? Palette.clayD : Palette.edge).frame(height: 4)
                            Text(sec.verses.replacingOccurrences(of: ":", with: ": "))
                                .font(.system(size: 10, weight: on ? .semibold : .regular))
                                .foregroundStyle(on ? Palette.clayD : Palette.ink2)
                                .lineLimit(1).minimumScaleFactor(0.7)
                            Text(sec.label)
                                .font(.system(size: 10))
                                .foregroundStyle(on ? Palette.clayD : Palette.ink2.opacity(0.8))
                                .lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - 环节

struct StepSection: View {
    @Environment(Store.self) private var store
    let step: Lesson.Step
    let questions: [Lesson.Question]
    let showNotes: Bool
    let book: BookInfo
    let chapter: Int
    /// 收藏 / 画重点要存得住，靠「课 id + 连续题号」定位到某一道题。
    let lessonId: String
    /// 全课连续题号的起点：口头说「第 6 题」要能对上。
    let numberOffset: Int
    let onCite: (Set<Int>) -> Void
    /// 这道题滑进屏幕了 —— 首页「上次停在第几题」靠它，不再靠带组模式。
    let onSeen: (String, Int) -> Void
    /// 是不是这一课的第一个环节
    let isFirst: Bool
    /// 点环节标题收起这一环节。
    @State private var collapsed: Bool

    /// 默认**只展开第一个环节**，其余收起（2026-09-21 Josh 定）：
    /// 一整课摊开有十几屏，先看见骨架、要哪一环再点开哪一环。
    init(step: Lesson.Step, questions: [Lesson.Question], showNotes: Bool,
         book: BookInfo, chapter: Int, lessonId: String, numberOffset: Int,
         isFirst: Bool, onCite: @escaping (Set<Int>) -> Void, onSeen: @escaping (String, Int) -> Void) {
        self.step = step
        self.questions = questions
        self.showNotes = showNotes
        self.book = book
        self.chapter = chapter
        self.lessonId = lessonId
        self.numberOffset = numberOffset
        self.isFirst = isFirst
        self.onCite = onCite
        self.onSeen = onSeen
        // 现场模式：环节全展开（带组时要能一眼扫到今晚全部问题）
        // 备课模式：只开第一个（一次看一段，省得一屏全是题）
        _collapsed = State(initialValue: FieldMode.on ? false : !isFirst)
    }

    var body: some View {
        let tone = Tone.of(step.kind)
        VStack(alignment: .leading, spacing: 10) {
            // 环节名是这一页的骨架，做成宋体大标题；点一下整段收起来，长课可以只看自己要带的那一环
            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { collapsed.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Capsule().fill(Palette.clayD.opacity(tone.emphasis)).frame(width: 4, height: 24)
                    Text(tr(step.kind)).font(.song(.title3, bold: true))
                        .foregroundStyle(tone.emphasis == 1 ? Palette.ink : Palette.ink2)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                        .foregroundStyle(Palette.ink2)
                        .rotationEffect(.degrees(collapsed ? -90 : 0))
                    Spacer()
                    if !questions.isEmpty {
                        Text(tr("{0} 题", questions.count)).font(.song(.caption)).foregroundStyle(Palette.ink2).monospacedDigit()
                    } else if collapsed {
                        Text(tr("展开")).font(.song(.caption)).foregroundStyle(Palette.ink2)
                    }
                }
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 10)

            if !collapsed {
            if showNotes, step.readingMode != nil || step.leaderNote != nil {
                VStack(alignment: .leading, spacing: 4) {
                    if let r = step.readingMode { Text(richText(r)).font(.song(.callout, bold: true)).foregroundStyle(Palette.ink) }
                    if let n = step.leaderNote { Text(richText(n)).font(.song(.footnote)).foregroundStyle(Palette.ink2).lineSpacing(3) }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.edge, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            }

            ForEach(Array(questions.enumerated()), id: \.element.id) { i, q in
                let n = numberOffset + i + 1
                let cited = q.cites(book: book, chapter: chapter, in: store)
                let slot = QuestionSlot(key: QKey(lessonId: lessonId, number: n),
                                        bookId: book.id, bookName: book.name, chapter: chapter,
                                        stepKind: step.kind, text: q.text)
                // 课件写了出处就用课件的；没写就从题干里认（题干常带「创 32:2」这种）
                let refs = store.parseRefs(q.textualBasis ?? q.text, defaultBook: book)
                QuestionRow(q: q, number: n, tone: tone, cited: cited,
                            external: cited.isEmpty ? store.parseRefs(q.textualBasis, defaultBook: book).first : nil,
                            refs: refs, slot: slot,
                            onSeen: { onSeen(step.kind, n) }) { onCite(cited) }
            }
            }
        }
    }
}
