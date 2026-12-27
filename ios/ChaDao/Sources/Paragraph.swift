import SwiftUI
import UIKit

// MARK: - 段落连排
//
// 一节一行是「查经索引」的读法，一整段连排才是「读经」的读法（2026-09-21 Josh 定，默认连排）。
// 连排之后一段里有好几节，SwiftUI 的 Text 没法按节响应点击，所以这一屏走 UITextView：
// 排版交给 TextKit，点/双击/长按自己按字符位置反查是第几节。

enum VerseLayout: Int, CaseIterable {
    case paragraph = 0, verse = 1
    var label: String { [tr("段落"), tr("逐节")][rawValue] }
}

/// 一段：从某一节开始，到下一段开始之前。
struct Para: Identifiable {
    let id: Int
    let verses: [Int]
    /// USFM 标记：p 普通段，q/q1/q2/q3 诗歌（缩进一级级），m 顶格
    let kind: String

    var indent: CGFloat {
        switch kind {
        case "q", "q1": return 16
        case "q2": return 28
        case "q3": return 40
        default: return 0
        }
    }
    var isPoetry: Bool { kind.hasPrefix("q") }
}

// MARK: - 连排正文

struct ParagraphBible: View {
    @Environment(Store.self) private var store
    @Environment(UserData.self) private var user
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    let book: BookInfo
    let chapter: Int
    let verses: [String]
    let canJump: Bool
    let mode: BibleMode
    /// 点了题目出处要高亮的那几节
    var cited: Set<Int> = []
    /// 朗读正读到第几节 —— 跟着走的那一条底色
    var speaking: Int? = nil
    /// 画笔模式：单击即画（不用双击）
    var pen: Bool = false
    let onVerse: (Int) -> Void
    @Binding var barKey: VerseKey?
    @Binding var editing: VerseKey?
    /// 上次用的那支笔（颜色），画笔模式和双击共用
    @Binding var pen_color: String

    var body: some View {
        let paras = paragraphs()
        let heads = store.headings(book, chapter)
        let en = mode.showsEn ? store.parallelVerses(book, chapter) : []
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    // 读之前先求开眼（诗 119:18）。一行字，滑一下就过去
                    PrayLine()
                    // 联网版本要等网络，这几百毫秒得有个交代，不能一片空白像坏了
                    OnlineVerseStatus(version: store.primaryID, book: book, chapter: chapter)
                    if mode.showsEn {
                        OnlineVerseStatus(version: store.parallelID, book: book, chapter: chapter)
                    }
                    ForEach(paras) { p in
                        VStack(alignment: .leading, spacing: 8) {
                            // 小标题挂在它开头那一节上
                            if let first = p.verses.first, let h = heads[first], !(mode == .en && h.en.isEmpty) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(mode == .en ? h.en : h.zh)
                                        .font(.song(.subheadline, bold: true)).foregroundStyle(Palette.clayD)
                                    if mode == .both, !h.en.isEmpty {
                                        Text(h.en).font(.caption).foregroundStyle(Palette.ink2)
                                    }
                                }
                                .padding(.top, p.id == 0 ? 0 : 8)
                            }
                            if mode == .both {
                                // 两个版本一节一节对照：这节主版本、紧跟这节对照版本，再下一节
                                // （JOSHUA 2026-10-14「要一句一句对照的」；原来整段中文排完才轮到整段英文）
                                ForEach(p.verses, id: \.self) { v in
                                    let one = Para(id: p.id, verses: [v], kind: p.kind)
                                    VStack(alignment: .leading, spacing: 3) {
                                        flow(one, texts: verses, english: false)
                                        flow(one, texts: en, english: true)
                                    }
                                }
                            } else {
                                if mode.showsZh {
                                    flow(p, texts: verses, english: false)
                                }
                                if mode.showsEn {
                                    flow(p, texts: en, english: true)
                                }
                            }
                        }
                        .id(p.id)
                    }
                    // 版权译本的署名。**跟着经文走、不能收起**——这是授权条件。
                    BibleNotice(versionIDs: mode.showsEn ? [store.primaryID, store.parallelID]
                                                         : [store.primaryID])
                }
                .readableWidth()
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.immediately)
            .onAppear { jump(proxy, paras) }
            .onChange(of: cited) { _, _ in withAnimation { jump(proxy, paras) } }
            // 朗读读到哪，页面跟到哪（按段滚，不是按节抖）
            .onChange(of: speaking) { old, v in
                guard let v, let p = paras.first(where: { $0.verses.contains(v) }) else { return }
                guard old == nil || !p.verses.contains(old!) else { return }
                withAnimation { proxy.scrollTo(p.id, anchor: .center) }
            }
        }
    }

    private func jump(_ proxy: ScrollViewProxy, _ paras: [Para]) {
        guard let v = cited.min(), let p = paras.first(where: { $0.verses.contains(v) }) else { return }
        proxy.scrollTo(p.id, anchor: .center)
    }

    @ViewBuilder private func flow(_ p: Para, texts: [String], english: Bool) -> some View {
        let built = build(p, texts: texts, english: english)
        FlowText(text: built.text, ranges: built.ranges) { verse, kind in
            switch kind {
            case .single:
                if pen {
                    // 画笔点亮时，单击就是画 —— 手指落在哪一节就画哪一节
                    let c = MarkColor(rawValue: pen_color) ?? .yellow
                    user.toggleHighlight(VerseKey(book: book.id, chapter: chapter, verse: verse), c)
                } else if canJump {
                    onVerse(verse)
                }
            case .double:
                let c = MarkColor(rawValue: pen_color) ?? .yellow
                let k = VerseKey(book: book.id, chapter: chapter, verse: verse)
                user.toggleHighlight(k, c)
                barKey = k
            case .long:
                barKey = VerseKey(book: book.id, chapter: chapter, verse: verse)
            }
        }
        .padding(.leading, p.indent)
    }

    /// 把一段里的几节拼成一条属性串，同时记下每一节占哪一段字符 —— 命中测试要用。
    private func build(_ p: Para, texts: [String], english: Bool) -> (text: NSAttributedString, ranges: [(Int, NSRange)]) {
        let body = UIFont.preferredFont(forTextStyle: english ? .callout : .body,
                                        compatibleWith: UITraitCollection(preferredContentSizeCategory: typeSize.uiCategory))
        let small = body.withSize(max(10, body.pointSize * 0.62))
        let ink = english && mode == .both ? Palette.uiInk2 : Palette.uiInk

        let style = NSMutableParagraphStyle()
        style.lineSpacing = english ? 4 : 6
        style.paragraphSpacing = 0
        style.alignment = .natural

        let out = NSMutableAttributedString()
        var ranges: [(Int, NSRange)] = []
        for v in p.verses {
            let t = v - 1 < texts.count ? texts[v - 1] : ""
            if t.isEmpty { continue }
            // 节号：小一号、抬高一点，不打断正文的行气
            out.append(NSAttributedString(string: "\(v) ", attributes: [
                .font: small, .foregroundColor: Palette.uiInk2,
                .baselineOffset: body.pointSize * 0.28, .paragraphStyle: style,
            ]))
            let start = out.length
            var attrs: [NSAttributedString.Key: Any] = [
                .font: body, .foregroundColor: ink, .paragraphStyle: style,
            ]
            let k = VerseKey(book: book.id, chapter: chapter, verse: v)
            // 用户画的重点铺底；题目出处跳过来的临时高亮用金色，两者不会同时出现在一节上
            if let m = user.highlight(k), mode.showsZh ? !english : true {
                attrs[.backgroundColor] = m.color.uiFill
            } else if v == speaking {
                attrs[.backgroundColor] = Palette.uiSpeak
            } else if cited.contains(v) {
                attrs[.backgroundColor] = Palette.uiCite
            }
            out.append(NSAttributedString(string: t + (english ? " " : ""), attributes: attrs))
            ranges.append((v, NSRange(location: start, length: out.length - start)))
        }
        return (out, ranges)
    }

    /// 这一章分几段。没有段落数据的章就整章连成一段 —— 那也正是「连一起」。
    private func paragraphs() -> [Para] {
        let n = verses.count
        guard n > 0 else { return [] }
        let starts = store.paragraphStarts(book, chapter).filter { $0.v >= 1 && $0.v <= n }
        guard !starts.isEmpty else { return [Para(id: 0, verses: Array(1...n), kind: "p")] }
        var out: [Para] = []
        // 段落数据可能不是从第 1 节开始，前面漏掉的补一段
        if let f = starts.first, f.v > 1 {
            out.append(Para(id: 0, verses: Array(1..<f.v), kind: "p"))
        }
        for (i, s) in starts.enumerated() {
            let end = i + 1 < starts.count ? starts[i + 1].v - 1 : n
            if s.v <= end { out.append(Para(id: out.count, verses: Array(s.v...end), kind: s.k)) }
        }
        return out
    }
}

// MARK: - TextKit 那一层

enum FlowTap { case single, double, long }

/// 只读的 UITextView：排版归 TextKit，点击归我们自己按字符位置反查节号。
struct FlowText: UIViewRepresentable {
    let text: NSAttributedString
    /// (节号, 该节在串里的范围)，顺序即正文顺序
    let ranges: [(Int, NSRange)]
    let onHit: (Int, FlowTap) -> Void

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isScrollEnabled = false
        // 自己处理手势：系统的选中菜单会把双击吃掉
        tv.isSelectable = false
        tv.backgroundColor = .clear
        tv.textContainerInset = .zero
        tv.textContainer.lineFragmentPadding = 0
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let single = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        let double = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        double.numberOfTapsRequired = 2
        single.require(toFail: double)
        let long = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.long(_:)))
        tv.addGestureRecognizer(single)
        tv.addGestureRecognizer(double)
        tv.addGestureRecognizer(long)
        context.coordinator.view = tv
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        context.coordinator.parent = self
        if tv.attributedText != text { tv.attributedText = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let w = proposal.width ?? UIScreen.main.bounds.width
        let h = uiView.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude)).height
        return CGSize(width: w, height: ceil(h))
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject {
        var parent: FlowText
        weak var view: UITextView?
        init(_ p: FlowText) { parent = p }

        @objc func tap(_ g: UITapGestureRecognizer) { hit(g, .single) }
        @objc func doubleTap(_ g: UITapGestureRecognizer) { hit(g, .double) }
        @objc func long(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            hit(g, .long)
        }

        private func hit(_ g: UIGestureRecognizer, _ kind: FlowTap) {
            guard let tv = view, let pos = tv.closestPosition(to: g.location(in: tv)) else { return }
            let i = tv.offset(from: tv.beginningOfDocument, to: pos)
            // 落在节号或空隙上时，算作它后面那一节
            let v = parent.ranges.first { NSLocationInRange(i, $0.1) }?.0
                ?? parent.ranges.first { i <= $0.1.location + $0.1.length }?.0
            if let v { parent.onHit(v, kind) }
        }
    }
}

// MARK: - UIKit 侧的颜色

extension Palette {
    static func uiDyn(_ l: UInt32, _ d: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: d) : UIColor(hex: l) }
    }
    static let uiInk = uiDyn(0x2C2A24, 0xF0EADD)
    static let uiInk2 = uiDyn(0x6B6456, 0xB5AC9A)
    /// 点题目出处跳过来时，那几节的临时底色
    static let uiCite = uiDyn(0xF3E2BC, 0x4A3C1C)
    /// 朗读正在念的那一节：绿一档，和「出处」的金色分得开
    static let uiSpeak = uiDyn(0xE2EFD4, 0x2C3A24)
}

extension MarkColor {
    var uiFill: UIColor {
        switch self {
        case .yellow: return Palette.uiDyn(0xF6E3A6, 0x554318)
        case .green:  return Palette.uiDyn(0xD9E6BA, 0x3A4726)
        case .blue:   return Palette.uiDyn(0xCFDCEA, 0x27394B)
        case .pink:   return Palette.uiDyn(0xF1D4CC, 0x4A2C24)
        }
    }
}

extension DynamicTypeSize {
    /// SwiftUI 的字号档位 → UIKit 的，属性串里的 UIFont 要靠它跟上「Aa」设置
    var uiCategory: UIContentSizeCategory {
        switch self {
        case .xSmall: return .extraSmall
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        case .xLarge: return .extraLarge
        case .xxLarge: return .extraExtraLarge
        case .xxxLarge: return .extraExtraExtraLarge
        case .accessibility1: return .accessibilityMedium
        case .accessibility2: return .accessibilityLarge
        case .accessibility3: return .accessibilityExtraLarge
        case .accessibility4: return .accessibilityExtraExtraLarge
        case .accessibility5: return .accessibilityExtraExtraExtraLarge
        @unknown default: return .large
        }
    }
}
