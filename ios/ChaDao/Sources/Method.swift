import SwiftUI

// MARK: - 方法论（App 内可读）
//
// `docs/00–09` 那十篇（归纳法四环节、带领手册、提问库、文体解经、常见偏差…）编译成块结构随包带上，
// 在 App 里直接读，不用回电脑翻 Markdown。
// 重新编译：`python3 scripts/import_docs.py`（改了 docs 就跑一次）

struct MethodDoc: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let summary: String
}

struct MethodBlock: Decodable {
    let t: String
    let text: String?
    let level: Int?
    let num: Int?
    let head: [String]?
    let rows: [[String]]?
}

extension MethodLibrary {
    /// 行内 Markdown（`**粗体**`、`` `代码` ``）。目录页的摘要和正文块共用这一个，
    /// 否则摘要里的星号会原样显示出来（2026-09-23 在安卓上先看见的，两端一起修）。
    static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}

enum MethodLibrary {
    static let docs: [MethodDoc] = {
        struct Index: Decodable { let docs: [MethodDoc] }
        let url = Content.url("method/index.json")
        return (try? JSONDecoder().decode(Index.self, from: Data(contentsOf: url)))?.docs ?? []
    }()

    static func blocks(_ id: String) -> [MethodBlock] {
        struct File: Decodable { let blocks: [MethodBlock] }
        let url = Content.url("method/\(id).json")
        return (try? JSONDecoder().decode(File.self, from: Data(contentsOf: url)))?.blocks ?? []
    }
}

// MARK: - 目录

struct MethodListView: View {
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                Text(tr("归纳法四环节：观察 → 解释 → 神学综合 → 应用。第三步是这套设计和一般查经最大的区别。"))
                    .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(4)
                    .padding(.bottom, 4)
                // 「要点」横滑卡 2026-10-07 从首页挪到这里（首页太杂）
                Text(tr("要点")).font(.song(.footnote, bold: true)).foregroundStyle(Palette.ink2)
                CorePoints().padding(.bottom, 8)
                Text(tr("全文")).font(.song(.footnote, bold: true)).foregroundStyle(Palette.ink2)
                ForEach(MethodLibrary.docs) { d in
                    NavigationLink(value: d) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(d.title).font(.song(.headline)).foregroundStyle(Palette.ink)
                                .multilineTextAlignment(.leading)
                            if !d.summary.isEmpty {
                                Text(MethodLibrary.inline(d.summary)).font(.song(.footnote)).foregroundStyle(Palette.ink2)
                                    .lineLimit(2).multilineTextAlignment(.leading).lineSpacing(3)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .readableWidth()
            .padding(16)
        }
        .background(ParchmentBackground().ignoresSafeArea())
        .navigationTitle(tr("方法")).navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 正文

struct MethodDocView: View {
    let doc: MethodDoc
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(MethodLibrary.blocks(doc.id).enumerated()), id: \.offset) { _, b in
                    block(b)
                }
            }
            .readableWidth()
            .padding(.horizontal, 18).padding(.vertical, 12)
        }
        .background(ParchmentBackground().ignoresSafeArea())
        .navigationTitle(doc.title).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { TextSizeMenu() } }
    }

    /// Markdown 的行内格式（**粗体**、`代码`）交给系统解析，解析不了就原样显示。
    private func inline(_ s: String) -> AttributedString { MethodLibrary.inline(s) }

    @ViewBuilder private func block(_ b: MethodBlock) -> some View {
        let t = b.text ?? ""
        switch b.t {
        case "h1":
            Text(t).font(.song(.title, bold: true)).foregroundStyle(Palette.ink)
                .padding(.top, 10).padding(.bottom, 8)
        case "h2":
            HStack(spacing: 8) {
                Capsule().fill(Palette.clayD).frame(width: 4, height: 20)
                Text(t).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
            }
            .padding(.top, 20).padding(.bottom, 8)
        case "h3":
            Text(t).font(.song(.headline)).foregroundStyle(Palette.clayD)
                .padding(.top, 14).padding(.bottom, 6)
        case "p":
            Text(inline(t)).font(.song(.body)).foregroundStyle(Palette.ink).lineSpacing(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 5)
        case "li":
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(Palette.amberD).frame(width: 5, height: 5).padding(.top, 7)
                Text(inline(t)).font(.song(.body)).foregroundStyle(Palette.ink).lineSpacing(5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, CGFloat(b.level ?? 0) * 16).padding(.vertical, 3)
        case "ol":
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(b.num ?? 1).").font(.song(.subheadline, bold: true)).foregroundStyle(Palette.amberD)
                    .monospacedDigit()
                Text(inline(t)).font(.song(.body)).foregroundStyle(Palette.ink).lineSpacing(5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 3)
        case "quote":
            Text(inline(t)).font(.song(.callout)).foregroundStyle(Palette.ink2).lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12).padding(.vertical, 8)
                .overlay(alignment: .leading) { Capsule().fill(Palette.edge).frame(width: 3) }
                .padding(.vertical, 5)
        case "code":
            ScrollView(.horizontal, showsIndicators: false) {
                Text(t).font(.system(.footnote, design: .monospaced)).foregroundStyle(Palette.ink)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.scripture, in: RoundedRectangle(cornerRadius: 8))
            .padding(.vertical, 6)
        case "table":
            MethodTable(head: b.head ?? [], rows: b.rows ?? [])
                .padding(.vertical, 8)
        case "hr":
            Rectangle().fill(Palette.edge).frame(height: 1).padding(.vertical, 14)
        default:
            EmptyView()
        }
    }
}

/// 文档里的表格。窄屏放不下就横向滚，不硬挤成竖条。
struct MethodTable: View {
    let head: [String]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                row(head, bold: true)
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    Rectangle().fill(Palette.edge).frame(height: 1)
                    row(r, bold: false, tint: i.isMultiple(of: 2))
                }
            }
            .background(Parch.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Parch.border, lineWidth: 1))
        }
    }

    private func row(_ cells: [String], bold: Bool, tint: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, c in
                if i > 0 { Rectangle().fill(Palette.edge).frame(width: 1) }
                Text((try? AttributedString(markdown: c)) ?? AttributedString(c))
                    .font(.song(bold ? .footnote : .footnote, bold: bold))
                    .foregroundStyle(bold ? Palette.ink : Palette.ink2)
                    .lineSpacing(3)
                    .frame(width: 168, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 9)
            }
        }
        .background(tint ? Palette.ground.opacity(0.4) : .clear)
    }
}

// MARK: - 首页常驻的要点
//
// Josh 2026-09-21：「双向标准与一些核心要点放首页」。
// 这几条是备课时**每次都要对一眼**的judgement标准，放在方法论文档里等于每次都要翻进去。
// 文字取自 `docs/09`（双向判准）、`docs/00`（两把尺子）、`docs/07`（分段）、`docs/08`（事实核查），
// 每条都能点进对应那篇读全文。改了文档记得回来同步这里。

/// 首页那张「双向判准」卡。两条都过才算讲了福音：一把防讲得太少，一把防讲得太多。
struct TwoWayTestCard: View {
    @Environment(Store.self) private var store
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(tr("三条判准")).font(.song(.title3, bold: true)).foregroundStyle(Palette.ink)
                Text(tr("两条判内容，一条判去向")).font(.song(.footnote)).foregroundStyle(Palette.ink2)
                Spacer(minLength: 0)
            }

            // 三条各自带出处（Josh 2026-09-23：「这些怎么加在3条里，给人证据」）。
            // 点得开：出处是活的链接，直接跳到那一章那一节去核对——这正是第 2 条要求的动作。
            rule("1", tr("如果本次讲的，一个无神论者也能完全同意，那**可能**是道德，不是福音。"),
                 ref: tr("加 5:11"), quote: tr("十字架讨厌的地方就没有了"))
            rule("2", tr("如果本次讲的，在经文里指不出来，那**可能**是你加的，不是圣经说的。"),
                 ref: tr("林前 4:6"), quote: tr("不可过于圣经所记"))
            // Josh 2026-09-22：①② 判「讲了什么」，这一条判「去了哪里」——约 5:39-40
            rule("3", tr("如果查完之后，人只是**多知道了一些知识**，没有被带到祂面前，那**可能**是查考知识，不是来得生命。"),
                 ref: tr("约 5:39-40"), quote: tr("你们查考圣经……然而你们不肯到我这里来得生命"))

            if expanded {
                VStack(alignment: .leading, spacing: 7) {
                    caught(tr("被第 1 条抓住"), tr("那我们的力量从哪里来？"))
                    caught(tr("被第 2 条抓住"), tr("你从哪一节看出来的？"))
                    caught(tr("被第 3 条抓住"), tr("本次我们看见祂什么？这段现在在对你说什么？"))
                    Text(tr("能过第 2 条的话，通常都指得出具体某一节。指不出节的，多半就是加进去的。"))
                        .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(4)
                    Text(tr("第 3 条**不靠再讲一段**：问完就停，留几分钟安静，让各人自己说圣灵光照了什么。替圣灵总结，就是把第三条又变回第一条。"))
                        .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(4)

                    Divider().padding(.vertical, 2)
                    Text(tr("凭什么这么说")).font(.song(.subheadline, bold: true)).foregroundStyle(Palette.ink)
                    basis(tr("第 1 条"), tr("加 5:11 · 林前 1:23 · 林前 2:14"),
                          tr("**这一条是推出来的，不是经文原话。** 前提是十字架本身带着冒犯：") +
                          tr("保罗说「十字架讨厌的地方就没有了」，意思是**冒犯没了，说明内容被换掉了**。") +
                          tr("反过来，罗 2:14-15 说律法的功用刻在人心里——所以无神论者认同「要诚实、要饶恕」是正常的。") +
                          tr("第 1 条不是说凡他同意的都错，而是说**本次的落点如果整个不需要神也成立，那讲的是道德**。"))
                    basis(tr("第 2 条"), tr("林前 4:6 · 箴 30:6 · 可 7:7-8 · 徒 17:11"),
                          tr("几乎是经文原话。「不可过于圣经所记」「他的言语，你不可加添」；") +
                          tr("耶稣责备的是「将人的吩咐当作道理教导人」。徒 17:11 的庇哩亚人「天天考查圣经，要晓得这道是与不是」——") +
                          tr("第 2 条要求的动作，圣经里本来就有人在做。"))
                    basis(tr("第 3 条"), tr("约 5:39-40 · 路 24:27, 32 · 林前 8:1 · 雅 1:22"),
                          tr("约 5:39-40 是耶稣直接描述的状态：查考了，却没来得生命。") +
                          tr("路 24:27 是它的**正面版本**——祂亲自把整本圣经讲成指向他自己，24:32 的「心火热」就是查到了的样子。"))
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            HStack(spacing: 14) {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(expanded ? tr("收起") : tr("被抓住了怎么问")).font(.song(.subheadline))
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                    .foregroundStyle(Palette.amberD)
                }
                .buttonStyle(.plain)

                if let d = MethodLibrary.docs.first(where: { $0.id == "09" }) {
                    NavigationLink(value: d) {
                        HStack(spacing: 3) {
                            Text(tr("读全文")).font(.song(.subheadline))
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(Palette.ink2)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
        .card()
    }

    private func rule(_ tag: String, _ text: String, ref: String, quote: String) -> some View {
        // ⚠️ 编号用**普通数字**，不要用 ①②③（Josh 2026-09-23：「三条标准，编号会错位」）。
        // 那几个字符本身就自带一个圆圈，套进实心圆里就是「圈中圈」；
        // 安卓上还会因为字形重心偏右下被切掉一角。两端都改成数字，保持一致。
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Text(tag).font(.song(.subheadline, bold: true)).foregroundStyle(.white)
                .frame(width: 22, height: 22).background(Palette.clayD, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text((try? AttributedString(markdown: text)) ?? AttributedString(text))
                    .font(.song(.callout)).foregroundStyle(Palette.ink).lineSpacing(5)
                citation(ref, quote)
            }
        }
    }

    /// 出处那一行。书卷认得出来就做成链接，点一下直接去那一节核对；认不出来（内容没装）就是普通小字。
    @ViewBuilder private func citation(_ ref: String, _ quote: String) -> some View {
        let label = Text(tr("{0}「{1}」", ref, quote))
            .font(.song(.footnote)).foregroundStyle(Palette.amberD)
        if let first = store.books.first,
           let r = store.parseRefs(ref, defaultBook: first).first {
            NavigationLink(value: ChapterKey(book: r.book, chapter: r.chapter, verse: r.verses.first)) {
                label.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            label
        }
    }

    /// 展开之后那一段「凭什么这么说」：出处列表 + 一句说明。
    private func basis(_ tag: String, _ refs: String, _ why: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(tag).font(.song(.footnote, bold: true)).foregroundStyle(Palette.clayD)
                Text(refs).font(.song(.footnote, bold: true)).foregroundStyle(Palette.amberD)
            }
            Text((try? AttributedString(markdown: why)) ?? AttributedString(why))
                .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func caught(_ tag: String, _ q: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(tag).font(.song(.footnote, bold: true)).foregroundStyle(Palette.clayD)
            Text(tr("追问：{0}", q)).font(.song(.subheadline)).foregroundStyle(Palette.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Palette.clayBg, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// 首页横滑的几条硬规矩，点进去读全文。
struct CorePoints: View {
    struct Point: Identifiable {
        var id: String { doc + title }
        let title: String
        let text: String
        let doc: String
    }

    static let points: [Point] = [
        .init(title: tr("归纳法四环节"), text: tr("观察 → 解释 → 神学综合 → 应用。第三步是这套设计和一般查经最大的区别。"), doc: "00"),
        .init(title: tr("一课一个主旨"), text: tr("认知负荷：一次聚会只扛得动一个主旨，其余都是它的支撑。"), doc: "00"),
        .init(title: tr("默认一章一课"), text: tr("拆开是例外，合并也是例外，都需要理由。"), doc: "07"),
        .init(title: tr("可数的必须可列"), text: tr("组员当场能翻圣经核对的话，带领者必须当场摆得出证据。"), doc: "08"),
        .init(title: tr("推算 ≠ 经文明说"), text: tr("把推算说成经文明说，是这套材料里最容易犯、后果也最坏的错。"), doc: "08"),
        .init(title: tr("基要坚守，次要并存"), text: tr("次要议题呈现各方经文依据，不逼站队。"), doc: "00"),
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Self.points) { p in
                    Group {
                        if let d = MethodLibrary.docs.first(where: { $0.id == p.doc }) {
                            NavigationLink(value: d) { card(p) }.buttonStyle(.plain)
                        } else {
                            card(p)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.horizontal, -16)
    }

    private func card(_ p: CorePoints.Point) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(p.title).font(.song(.headline)).foregroundStyle(Palette.ink)
            Text(p.text).font(.song(.footnote)).foregroundStyle(Palette.ink2)
                .lineSpacing(4).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(width: 210, height: 108, alignment: .topLeading)
        .padding(12)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }
}

/// 带组现场的硬指标。这几条是**当场能对照的数字**，不是原则，所以单独一张卡、用数字说话。
/// 出处：`docs/01-带领手册`（自查清单、控场、沉默那一节）。
struct FieldRules: View {
    struct Rule: Identifiable {
        var id: String { value + label }
        let value: String
        let unit: String
        let label: String
        let note: String
    }

    static let rules: [Rule] = [
        .init(value: "30", unit: "%", label: tr("我说话的上限"),
              note: tr("会后自查第一条：超过 30% 就是我在讲课，不是他们在查经")),
        .init(value: "7", unit: tr("秒"), label: tr("提问后先等够"),
              note: tr("多数人撑不过 3 秒就自己把答案说了，久了组员学会「等他说」")),
        .init(value: "30", unit: tr("秒"), label: tr("一人一次发言"),
              note: tr("不许一人独占；主导者请他当「守护者」，帮你留意谁还没开口")),
        .init(value: "0", unit: tr("人"), label: tr("本次没开口的"),
              note: tr("让每个人在开头就已经开过口 —— 开过口的人之后更容易再开口")),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(Self.rules.enumerated()), id: \.element.id) { i, r in
                if i > 0 { Divider().background(Palette.edge).padding(.leading, 74) }
                HStack(alignment: .top, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(r.value).font(.songBold(26, relativeTo: .title2))
                            .foregroundStyle(Palette.clayD).monospacedDigit()
                        Text(r.unit).font(.song(.footnote, bold: true)).foregroundStyle(Palette.clayD)
                    }
                    .frame(width: 50, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(r.label).font(.song(.subheadline, bold: true)).foregroundStyle(Palette.ink)
                        Text(r.note).font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
            }
            if let d = MethodLibrary.docs.first(where: { $0.id == "01" }) {
                Divider().background(Palette.edge)
                NavigationLink(value: d) {
                    HStack(spacing: 4) {
                        Text(tr("带领手册 · 控场与自查清单")).font(.song(.subheadline)).foregroundStyle(Palette.ink2)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Palette.edge)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }
}
