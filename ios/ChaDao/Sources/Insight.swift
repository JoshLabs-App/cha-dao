import SwiftUI

// MARK: - 查经的收束：指向基督 + 当下的光照
//
// Josh 2026-09-22：「查经原则，一个很重要的点，不是来得到知识，而是指向基督，
// 并且当下圣灵在每一位心里，当下的启示和光照是非常重要的」。
//
// 所以每一章的查经页**末尾固定两问**，不管这一课的题目是什么：
//   1. 这段怎样指向基督（问在救赎故事的哪一环，不硬挤预表 —— docs/00-设计原则 第 5 条）
//   2. 此刻圣灵光照了什么（先安静，再写；写的是领受和回应，不是「这节的意思是」）
//
// 写下来的东西存成「领受」（`Insight`），和笔记分开：笔记记在经文上，领受落在自己身上。

struct ClosingCards: View {
    @Environment(UserData.self) private var user
    let book: BookInfo
    let chapter: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("查完这一章，停在两件事上"))
                .font(.song(.caption, bold: true)).foregroundStyle(Palette.ink2).tracking(1.2)
                .padding(.leading, 2)
            ForEach(InsightKind.allCases) { kind in
                InsightCard(kind: kind, book: book, chapter: chapter)
            }
        }
        .padding(.top, 8)
    }
}

struct InsightCard: View {
    @Environment(UserData.self) private var user
    let kind: InsightKind
    let book: BookInfo
    let chapter: Int
    @State private var text = ""
    @FocusState private var writing: Bool

    var body: some View {
        let mine = user.insights(book.id, chapter).filter { $0.kind == kind }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: kind.icon).font(.system(size: 15))
                    .foregroundStyle(Palette.clayD)
                Text(kind.title).font(.song(.headline)).foregroundStyle(Palette.ink)
            }
            Text(richText(kind.hint)).font(.song(.subheadline))
                .foregroundStyle(Palette.ink2).lineSpacing(5)

            ForEach(mine) { i in
                HStack(alignment: .top, spacing: 8) {
                    Button { toggleKeep(i) } label: {
                        Image(systemName: i.keep ? "hands.and.sparkles.fill" : "hands.and.sparkles")
                            .font(.system(size: 14))
                            .foregroundStyle(i.keep ? Palette.amberD : Palette.edge)
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i.text).font(.song(.callout)).foregroundStyle(Palette.ink).lineSpacing(4)
                        Text(i.updated.formatted(date: .abbreviated, time: .shortened))
                            .font(.song(.caption)).foregroundStyle(Palette.ink2)
                    }
                    Spacer(minLength: 0)
                    Button { user.removeInsight(i.id) } label: {
                        Image(systemName: "xmark").font(.system(size: 10)).foregroundStyle(Palette.edge)
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.scripture, in: RoundedRectangle(cornerRadius: 8))
            }

            HStack(alignment: .bottom, spacing: 8) {
                TextField(kind == .christ ? tr("写下这一段怎样指向祂…") : tr("写下此刻领受到的…"),
                          text: $text, axis: .vertical)
                    .font(.song(.callout))
                    .lineLimit(1...5)
                    .focused($writing)
                Button {
                    user.addInsight(kind: kind, book: book, chapter: chapter, text: text)
                    text = ""
                    writing = false
                } label: {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 22))
                        .foregroundStyle(text.trimmingCharacters(in: .whitespaces).isEmpty
                                         ? Palette.edge : Palette.clayD)
                }
                .buttonStyle(.plain)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(10)
            .background(Parch.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Parch.border, lineWidth: 1))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.clayBg.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.clay.opacity(0.25), lineWidth: 1))
    }

    private func toggleKeep(_ i: Insight) {
        var x = i
        x.keep.toggle()
        user.updateInsight(x)
    }
}

/// 「我的」里那一段：所有领受，标了「要继续为它祷告」的排在最前。
struct InsightsView: View {
    @Environment(UserData.self) private var user
    @Environment(Store.self) private var store

    var body: some View {
        let all = user.insightList
        let keep = all.filter(\.keep)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if all.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("还没有领受")).font(.song(.headline)).foregroundStyle(Palette.ink)
                        Text(tr("查完一章，页面最下面有两问：这段怎样指向基督、此刻圣灵光照了什么。写在那儿的会到这里。"))
                            .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(4)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
                }
                if !keep.isEmpty {
                    Text(tr("还在为它祷告")).font(.song(.caption, bold: true))
                        .foregroundStyle(Palette.ink2).tracking(1.2)
                    ForEach(keep) { row($0) }
                    Text(tr("其余")).font(.song(.caption, bold: true))
                        .foregroundStyle(Palette.ink2).tracking(1.2).padding(.top, 8)
                }
                ForEach(all.filter { !$0.keep }) { row($0) }
            }
            .readableWidth()
            .padding(16)
        }
        .background(ParchmentBackground().ignoresSafeArea())
        .softScrollEdge()
        .navigationTitle(tr("领受"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func row(_ i: Insight) -> some View {
        let dest = store.book(i.bookId).map { ChapterKey(book: $0, chapter: i.chapter, study: true) }
        Group {
            if let dest {
                NavigationLink(value: dest) { card(i) }.buttonStyle(.plain)
            } else {
                card(i)
            }
        }
    }

    private func card(_ i: Insight) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: i.kind.icon).font(.system(size: 11)).foregroundStyle(Palette.clayD)
                Text("\(tr(i.bookName)) \(i.chapter) · \(i.kind.title)")
                    .font(.song(.caption, bold: true)).foregroundStyle(Palette.clayD)
                Spacer(minLength: 0)
                if i.keep {
                    Image(systemName: "hands.and.sparkles.fill").font(.system(size: 11))
                        .foregroundStyle(Palette.amberD)
                }
            }
            Text(i.text).font(.song(.body)).foregroundStyle(Palette.ink).lineSpacing(5)
                .multilineTextAlignment(.leading)
            Text(i.updated.formatted(date: .abbreviated, time: .shortened))
                .font(.song(.caption)).foregroundStyle(Palette.ink2)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }
}
