import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

// MARK: - 分享本章（对齐网页 scripts/share.js 与安卓 Share.kt，2026-11-22）
//
// ① 发给组长 / 同工：四档短链 cd.askbible.me/s/<书><章>[/live|/split|/app]，含带领提示和参考思路。
// ② 发给小组成员：预备问题长图。**只读白名单字段**：title / passage / 朗读环节 readingMode /
//    structure[].verses / 题目 text + textualBasis。**严禁**碰 expectedAnswer、leaderNote、bigIdea、
//    objectives、structure.summary / rationale、level、core。
// 长图固定暖羊皮纸浅底，不跟随深色模式（发微信群要可读）。逻辑宽 540pt，输出 2x = 1080px。

private let siteOrigin = "https://cd.askbible.me"

struct ShareQuestion { let kind: String; let basis: String; let text: String }

struct ShareData {
    let bookId: String, bookName: String, chapter: Int, unit: String
    let title: String, passageLabel: String, readMinutes: Int, segments: String
    let questions: [ShareQuestion]

    /// 二维码目标：书卷码全大写（和网页、安卓一致）
    var qrURL: String { "https://askbible.me/read/\(bookId.uppercased())/\(chapter)" }
    var fileName: String { "查到-\(bookName)\(chapter)\(unit)-预备问题.png" }

    var plainText: String {
        var l = ["查到 · 小组查经预备",
                 "\(bookName) \(chapter) \(unit)｜\(title)",
                 "聚会前请先通读 \(passageLabel)（约 \(readMinutes) 分钟），带着下面 \(questions.count) 个问题预备："]
        if !segments.isEmpty { l.append("分段读经建议：\(segments)") }
        l.append("")
        for (i, q) in questions.enumerated() {
            l.append("\(i + 1). [\(q.basis.isEmpty ? q.kind : "\(q.kind) · \(q.basis)")]")
            l.append(q.text); l.append("")
        }
        l.append("\(bookName) \(chapter) \(unit) 小组预备 · 共 \(questions.count) 题（无剧透版）")
        l.append("在线读经：\(qrURL)")
        return l.joined(separator: "\n")
    }

    private static let kindLabel = ["观察": "观察", "解释": "解释", "神学综合": "综合", "应用": "应用"]
    private static func dash(_ s: String) -> String {
        s.replacing(/(\d+)\s*[-–—]\s*(\d+)/) { "\($0.1)–\($0.2)" }
    }
    private static func clean(_ s: String?) -> String {
        (s ?? "").replacing(/<br\s*\/?>/.ignoresCase(), with: "\n")
            .replacing(/<[^>]+>/, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func from(book: BookInfo, chapter: Int, lessons: [Lesson]) -> ShareData? {
        guard let l = lessons.first else { return nil }
        let unit = book.id.uppercased() == "PSA" ? "篇" : "章"
        let p = l.passage
        let same = p.start.chapter == p.end.chapter
        let range = same ? "\(p.start.chapter):\(p.start.verse)–\(p.end.verse)"
                         : "\(p.start.chapter):\(p.start.verse)–\(p.end.chapter):\(p.end.verse)"
        let verseCount = same ? max(1, p.end.verse - p.start.verse + 1) : 30
        let qs: [ShareQuestion] = l.flow.flatMap { st -> [ShareQuestion] in
            guard let label = kindLabel[st.kind] else { return [] }
            return (st.questions ?? []).filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }.map {
                ShareQuestion(kind: label, basis: $0.textualBasis.map { dash(clean($0)) } ?? "", text: dash(clean($0.text)))
            }
        }
        let title = clean(l.title)
        return ShareData(bookId: book.id, bookName: book.name, chapter: chapter, unit: unit,
                         title: title.isEmpty ? "\(book.name) 第 \(chapter) \(unit)" : title,
                         passageLabel: "\(book.name) \(range)",
                         readMinutes: max(2, min(20, Int((Double(verseCount) / 8).rounded()))),
                         segments: segments(l), questions: qs)
    }

    private static func segments(_ l: Lesson) -> String {
        for st in l.flow where st.kind == "朗读" {
            let rm = clean(st.readingMode)
            guard let m = rm.firstMatch(of: /[：:]\s*([0-9][^（(]*)$/), m.1.contains("/") else { continue }
            let parts = m.1.split(separator: "/").map { dash($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
            if parts.count >= 2 { return parts.joined(separator: " / ") }
        }
        let st = l.structure ?? []
        if (2...6).contains(st.count) {
            let segs = st.compactMap { s -> String? in
                let v = s.verses.trimmingCharacters(in: .whitespaces)
                return v.isEmpty ? nil : dash(v.replacing(/^\d+:/, with: ""))
            }
            if segs.count >= 2 { return segs.joined(separator: " / ") }
        }
        return ""
    }
}

// MARK: - 长图

private enum CardColor {
    static let ink = Color(red: 0x22 / 255, green: 0x1E / 255, blue: 0x18 / 255)
    static let clay = Color(red: 0xA2 / 255, green: 0x4B / 255, blue: 0x2A / 255)
    static let mute = Color(red: 0x7A / 255, green: 0x70 / 255, blue: 0x60 / 255)
    static let mute2 = Color(red: 0x6D / 255, green: 0x64 / 255, blue: 0x55 / 255)
    static let line = Color(red: 0xE5 / 255, green: 0xDA / 255, blue: 0xC3 / 255)
    static let callout = Color(red: 0xEF / 255, green: 0xE4 / 255, blue: 0xCC / 255)
    static let bar = Color(red: 0xD4 / 255, green: 0x92 / 255, blue: 0x28 / 255)
    static let bg = LinearGradient(colors: [Color(red: 0xFB / 255, green: 0xF5 / 255, blue: 0xE8 / 255),
                                            Color(red: 0xF5 / 255, green: 0xEC / 255, blue: 0xD9 / 255)],
                                   startPoint: .top, endPoint: .bottom)
}

private func qrImage(_ s: String) -> UIImage? {
    let f = CIFilter.qrCodeGenerator()
    f.message = Data(s.utf8); f.correctionLevel = "M"
    guard let out = f.outputImage else { return nil }
    let scaled = out.transformed(by: CGAffineTransform(scaleX: 12, y: 12))   // 整数倍放大，点阵不糊
    guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
    return UIImage(cgImage: cg)
}

struct ShareCardView: View {
    let d: ShareData
    static let width: CGFloat = 540

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("查到 · 小组查经预备").font(.system(size: 15.5, weight: .medium)).foregroundStyle(CardColor.mute)
                Spacer()
                Text(d.passageLabel).font(.system(size: 16, weight: .semibold)).foregroundStyle(CardColor.clay)
            }
            Text(d.title).font(.songBold(37)).foregroundStyle(Color(red: 0x1E / 255, green: 0x1A / 255, blue: 0x15 / 255))
                .lineSpacing(6).fixedSize(horizontal: false, vertical: true).padding(.top, 12)

            HStack(spacing: 0) {
                Rectangle().fill(CardColor.bar).frame(width: 4)
                VStack(alignment: .leading, spacing: 6) {
                    Text("聚会前请先通读 \(d.passageLabel)（约 \(d.readMinutes) 分钟），带着下面 \(d.questions.count) 个问题预备：")
                        .font(.system(size: 18, weight: .semibold)).foregroundStyle(Color(red: 0x2A / 255, green: 0x24 / 255, blue: 0x1C / 255))
                    if !d.segments.isEmpty {
                        Text("分段读经建议：\(d.segments)").font(.system(size: 15.5)).foregroundStyle(CardColor.mute2)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(CardColor.callout).clipShape(RoundedRectangle(cornerRadius: 6))
            .padding(.top, 16)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(d.questions.enumerated()), id: \.offset) { i, q in
                    HStack(alignment: .top, spacing: 0) {
                        Text("\(i + 1)").font(.system(size: 16, weight: .bold)).foregroundStyle(CardColor.clay)
                            .frame(width: 30, alignment: .leading)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(q.basis.isEmpty ? q.kind : "\(q.kind) · \(q.basis)")
                                .font(.system(size: 16, weight: .semibold)).foregroundStyle(CardColor.clay)
                            Text(q.text).font(.system(size: 21)).lineSpacing(11.8).foregroundStyle(CardColor.ink)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if i < d.questions.count - 1 {
                        Rectangle().fill(CardColor.line).frame(height: 1).padding(.vertical, 16)
                    }
                }
            }
            .padding(.top, 22)

            Rectangle().fill(Color(red: 0xDC / 255, green: 0xCF / 255, blue: 0xB6 / 255)).frame(height: 1).padding(.top, 22)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 2) {
                        Text("查到").font(.songBold(21)).foregroundStyle(CardColor.ink)
                        Text(" · 让每个人都能看懂圣经").font(.system(size: 14.5)).foregroundStyle(CardColor.mute2)
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    Text("\(d.bookName) \(d.chapter) \(d.unit)小组预备 · 无剧透版")
                        .font(.system(size: 13.5)).foregroundStyle(CardColor.mute)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                HStack(spacing: 9) {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("扫码直达读经").font(.system(size: 14, weight: .semibold))
                        Text("askbible.me · \(d.bookName) \(d.chapter)").font(.system(size: 12.5)).foregroundStyle(CardColor.mute2)
                    }
                    .lineLimit(1).fixedSize()
                    if let q = qrImage(d.qrURL) {
                        Image(uiImage: q).interpolation(.none).resizable().frame(width: 68, height: 68)
                            .padding(2).background(Color.white)
                    }
                }
                .padding(8)
                .background(Color(red: 0xFC / 255, green: 0xF9 / 255, blue: 0xF1 / 255))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 0xDF / 255, green: 0xD2 / 255, blue: 0xB8 / 255)))
                .foregroundStyle(Color(red: 0x24 / 255, green: 0x1F / 255, blue: 0x18 / 255))
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, 24).padding(.top, 26).padding(.bottom, 24)
        .frame(width: Self.width, alignment: .leading)
        .background(CardColor.bg)
        .environment(\.colorScheme, .light)           // 免疫深色模式
        .environment(\.dynamicTypeSize, .large)       // 不受系统字号影响
    }

    /// 渲染成 PNG 图。总像素 > 16MP 才降倍率（最长课约 39 题）。
    @MainActor static func render(_ d: ShareData) -> UIImage? {
        let r = ImageRenderer(content: ShareCardView(d: d))
        r.scale = 1                                    // 先按 1x 量出高度，再定输出倍率（太高的直接渲染 2x 会返回 nil）
        guard let probe = r.uiImage else { return nil }
        let h = probe.size.height
        r.scale = max(0.5, min(2, (16_000_000 / (Self.width * h)).squareRoot(), 8000 / h))
        let img = r.uiImage ?? probe
        // 压成普通位图：ImageRenderer 出的大图 pngData() 可能返回 nil（实测 1080×9397）
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = img.scale; fmt.opaque = true
        return UIGraphicsImageRenderer(size: img.size, format: fmt).image { _ in img.draw(at: .zero) }
    }
}

// MARK: - 分享面板

private enum ShareVariant: String, CaseIterable, Identifiable {
    case main, live, split, app
    var id: String { rawValue }
    var label: String { ["main": "讲义", "live": "现场", "split": "并排", "app": "App"][rawValue]! }
    var suffix: String { self == .main ? "" : "/\(rawValue)" }
    var hint: String {
        ["main": "打开即看完整讲义，不暴露多余参数", "live": "聚会现场大字收答案版，方便手机带组",
         "split": "经文与讲义左右并排，适合电脑和平板备课", "app": "网页版 App 沉浸阅读，支持划重点与收藏"][rawValue]!
    }
}

struct ShareChapterSheet: View {
    let book: BookInfo
    let chapter: Int
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var variant = ShareVariant.main
    @State private var image: UIImage?
    @State private var toast: String?

    private var data: ShareData? { ShareData.from(book: book, chapter: chapter, lessons: store.lessons(book, chapter)) }
    private var unit: String { book.id.uppercased() == "PSA" ? "篇" : "章" }
    private var url: String { "\(siteOrigin)/s/\(book.id.lowercased())\(chapter)\(variant.suffix)" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    section(tr("① 发给组长 / 同工"), tr("含带领提示与参考思路"))
                    Picker("", selection: $variant) {
                        ForEach(ShareVariant.allCases) { Text(tr($0.label)).tag($0) }
                    }.pickerStyle(.segmented)
                    HStack {
                        Text(url.replacingOccurrences(of: "https://", with: ""))
                            .font(.system(size: 14, weight: .semibold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 8)
                        Button(tr("复制短网址")) { UIPasteboard.general.string = url; show(tr("已复制短网址")) }
                            .buttonStyle(.borderedProminent).tint(Palette.ink).controlSize(.small)
                    }
                    .padding(10).background(Palette.card).clipShape(RoundedRectangle(cornerRadius: 13))
                    HStack {
                        Text(tr(variant.hint)).font(.footnote).foregroundStyle(Palette.ink2)
                        Spacer()
                        ShareLink(item: URL(string: url)!, subject: Text("\(book.name) \(chapter) \(unit)"),
                                  message: Text("\(book.name) \(chapter) \(unit) 查经（含带领提示与参考思路）")) {
                            Label(tr("系统转发"), systemImage: "square.and.arrow.up").font(.footnote.weight(.semibold))
                        }.tint(Palette.clayD)
                    }

                    Divider().padding(.vertical, 4)

                    HStack {
                        section(tr("② 发给小组成员"), tr("预备问题图"))
                        Spacer()
                        if let d = data {
                            Text(tr("共 {0} 题 · 无剧透", d.questions.count)).font(.caption.weight(.semibold))
                                .foregroundStyle(Palette.clayD).padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Palette.clayBg).clipShape(Capsule())
                        }
                    }
                    preview
                    Text(tr("已自动隐藏参考思路与带领提示 · 图片固定浅色，方便发微信群"))
                        .font(.footnote).foregroundStyle(Palette.ink2)

                    HStack(spacing: 8) {
                        Button(tr("复制文字")) { if let d = data { UIPasteboard.general.string = d.plainText; show(tr("已复制文字")) } }
                            .buttonStyle(.bordered).disabled(data == nil)
                        Button(tr("复制图片")) { if let i = image { UIPasteboard.general.image = i; show(tr("已复制图片")) } }
                            .buttonStyle(.bordered).disabled(image == nil)
                        if let i = image, let d = data {
                            ShareLink(item: Image(uiImage: i), preview: SharePreview(d.fileName, image: Image(uiImage: i))) {
                                Label(tr("保存 / 分享图片"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                            }.buttonStyle(.borderedProminent).tint(Palette.clayD)
                        } else {
                            Button(tr("保存 / 分享图片")) {}.buttonStyle(.borderedProminent).disabled(true)
                        }
                    }
                    .controlSize(.regular).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(18)
            }
            .background(Palette.ground)
            .navigationTitle(tr("分享 · {0} {1} {2}", book.name, chapter, unit))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tr("关闭")) { dismiss() } } }
            .overlay(alignment: .bottom) {
                if let t = toast {
                    Text(t).font(.footnote.weight(.medium)).foregroundStyle(Palette.ground)
                        .padding(.horizontal, 16).padding(.vertical, 9).background(Palette.ink, in: Capsule())
                        .padding(.bottom, 90).transition(.opacity)
                }
            }
        }
        .presentationDetents([.large])
        .task {
            guard image == nil, let d = data else { return }
            image = ShareCardView.render(d)
        }
    }

    @ViewBuilder private var preview: some View {
        Group {
            if data == nil {
                Text(tr("这一章还没有查经，暂时没有预备问题图")).foregroundStyle(Palette.ink2).font(.subheadline).padding(30)
            } else if let i = image {
                Image(uiImage: i).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 10))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            } else {
                HStack { ProgressView(); Text(tr("正在生成高清预备问题图…")).font(.subheadline).foregroundStyle(Palette.ink2) }.padding(30)
            }
        }
        .frame(maxWidth: .infinity).padding(14)
        .background(Palette.edge).clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func section(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.bold)).foregroundStyle(Palette.ink)
            Text(sub).font(.footnote).foregroundStyle(Palette.ink2)
        }
    }

    private func show(_ s: String) {
        withAnimation { toast = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { withAnimation { toast = nil } }
    }
}
