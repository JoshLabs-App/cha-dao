import SwiftUI

// MARK: - 定盘经文
//
// Josh 2026-09-23：「这些经文，都对应上」——四句各有各的位置，不是堆在一页上：
//
// - `theme` 路 24:27  回答「查到的是谁」。**放 logo 下一行**（Josh 指定），也就是首页
//                     「查到」那个字下面，每次打开第一眼看见。
// - `spark` 路 24:32  查到那一刻的体感。放各处空状态——还没有东西可看的时候，
//                     告诉人这件事图的是什么。
// - `pray`  诗 119:18 读之前的祷告。放每章正文最上面，读完就滑走。
// - 约 5:39-40 是反面的护栏，已经在三条判准第 ③ 条里（见 `Method.swift` 的 `CriteriaCard`）；
//   2026-09-25 起也挂在 `ToolNote`（工具只做参考）里。

// 换语言后这几句要跟着变，所以是计算属性、不是 `static let`——
// `let` 只算一次，套了 tr() 也停在第一次取到的那个语言上。英文用公有领域的 WEB 译本。
enum Verse {
    static var theme: (text: String, ref: String) {
        (tr("于是从摩西和众先知起，凡经上所指着自己的话都给他们讲解明白了。"), tr("路加福音 24:27"))
    }
    static var spark: (text: String, ref: String) {
        (tr("在路上……给我们讲解圣经的时候，我们的心岂不是火热的吗？"), tr("路加福音 24:32"))
    }
    static var pray: (text: String, ref: String) {
        (tr("求你开我的眼睛，使我看出你律法中的奇妙。"), tr("诗篇 119:18"))
    }
    /// 资料不能代替到主面前来（ToolNote 用）
    static var come: (text: String, ref: String) {
        (tr("你们查考圣经……给我作见证的就是这经。然而，你们不肯到我这里来得生命。"), tr("约翰福音 5:39-40"))
    }
}

// MARK: - 工具只做参考
//
// 2026-09-25 Josh 定「资料只是辅助」；2026-10-06 重写（JOSHUA：「强调智能工具并不能帮助人认识神，
// 只是帮助我们更容易的查找资料、提供线索，真正的生命来自上帝，来自基督耶稣的救赎，来自圣灵的感动，
// 工具只做参考……这是我的核心」）。
// 顺序是：工具能做什么 → 不能做什么 → 生命从哪里来（三行，是这一块的重心）→ 约 5:39-40 → 资料怎么用。
// 放两处（2026-10-06 JOSHUA「工具只做参考放在首页」）：
// - 首页最下面（同日先放顶上，JOSHUA 改「放最下面」）——`compact`：不引约 5:39-40（首页「三条判准」③ 已经引了），多一行理念 / 方法入口；
// - 每章查经的最末尾（资料用完的地方）——完整版。
// 原来「我的」页底部那一处撤了，首页已经有。不弹窗、不加底色，是落款不是警告；用标题和左边一道琥珀线把重心立起来。
//
// 首页那份底下再带一行「理念、方法都公开」+ 两个入口（JOSHUA 2026-10-06「我们的方法论公开，我们的理念公开」）：
// 理念 → 方法论 00《设计原则》（丁节就是这段话的出处），方法 → 方法论目录。章末那份不带（章页不一定挂了方法论的路由）。
struct ToolNote: View {
    var compact = false

    private var sources: [(text: String, ref: String)] {
        [(tr("来自上帝"), tr("约翰福音 3:16")),
         (tr("来自基督耶稣的救赎"), tr("以弗所书 1:7")),
         (tr("来自圣灵的感动"), tr("约翰福音 16:13"))]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Rectangle().fill(Palette.edge).frame(height: 1)

            Text(tr("工具只做参考"))
                .font(.song(.headline)).foregroundStyle(Palette.ink)
            Text(tr("智能工具能帮我们更方便地查找资料、提供线索，却不能叫人认识神。"))
                .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                Text(tr("真正的生命"))
                    .font(.song(.footnote)).foregroundStyle(Palette.amberD)
                ForEach(sources, id: \.ref) { s in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(s.text).font(.song(.body)).foregroundStyle(Palette.ink)
                        Text(s.ref).font(.song(.caption)).foregroundStyle(Palette.ink2)
                    }
                }
            }
            .padding(.leading, 12)
            .overlay(alignment: .leading) {
                Rectangle().fill(Palette.amber).frame(width: 2)
            }

            if !compact {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("「{0}」", Verse.come.text))
                    .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Verse.come.ref).font(.song(.caption)).foregroundStyle(Palette.amberD)
            }
            }

            Text(tr("圣经才是最终的权威。这里的资料由编者借助智能工具整理，只能帮你查找，不能代替圣经；请亲自查考（{0}），求圣灵光照。",
                    tr("使徒行传 17:11")))
                .font(.song(.footnote)).foregroundStyle(Palette.ink2).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if !compact, let url = URL(string: "https://cd.askbible.me/method/") {
                Link(destination: url) { openLink(tr("看我们公开的理念与方法")) }.buttonStyle(.plain)
            }

            if compact {
                HStack(spacing: 14) {
                    Text(tr("我们的理念、方法都公开")).font(.song(.footnote)).foregroundStyle(Palette.ink2)
                    if let d = MethodLibrary.docs.first(where: { $0.id == "00" }) {
                        NavigationLink(value: d) { openLink(tr("理念")) }.buttonStyle(.plain)
                    }
                    NavigationLink(value: LibraryPage.method) { openLink(tr("方法")) }.buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    private func openLink(_ label: String) -> some View {
        HStack(spacing: 2) {
            Text(label).font(.song(.subheadline))
            Image(systemName: "chevron.right").font(.caption2.weight(.bold))
        }
        .foregroundStyle(Palette.amberD)
    }
}

/// 主题经文：首页标题下面那一行。安静，不加框不加底色——它是落款，不是卡片。
struct ThemeVerse: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Verse.theme.text)
                .font(.song(.subheadline)).foregroundStyle(Palette.ink2).lineSpacing(3)
            Text(Verse.theme.ref)
                .font(.song(.footnote)).foregroundStyle(Palette.amberD)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 空状态那一句：没东西可看的时候，说清楚这件事图什么。
struct SparkLine: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tr("「{0}」", Verse.spark.text))
                .font(.song(.footnote)).foregroundStyle(Palette.ink2).lineSpacing(3)
            Text(Verse.spark.ref)
                .font(.song(.caption)).foregroundStyle(Palette.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 每章正文最上面那一行祷告。读经之前先求开眼——一行字，滑一下就过去。
struct PrayLine: View {
    var body: some View {
        HStack(spacing: 6) {
            Text(Verse.pray.text).font(.song(.caption)).foregroundStyle(Palette.ink2)
            Text(Verse.pray.ref).font(.song(.caption2)).foregroundStyle(Palette.edge)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.bottom, 4)
    }
}

// MARK: - 把 App 发给别人
//
// Josh 2026-09-23：「在查到里，可以有下载网址的连接，用户可以点复制，去给别人下载」。
// 两个平台各一个入口，发出去的是**同一段话、两个链接**——对方拿什么机器都能装。

enum ShareApp {
    static let androidURL = "https://chadao-media.askbible.me/download.html"
    static let iosURL = "https://apps.apple.com/app/id6815240486"

    /// 发给别人的那段话。一段里带两个链接，省得还要问对方用什么手机。
    static var text: String {
        tr("查到 · 小组查经") + "\n"
            + tr("段落连排读经、一章一课的问题与参考思路、小组排期轮值，一套做完。") + "\n\n"
            + tr("安卓：{0}", androidURL) + "\n"
            + tr("iPhone / iPad：{0}", iosURL)
    }
}

/// 「我的」里那一行：点一下分享，右边那颗是直接复制。
struct ShareAppRow: View {
    @State private var copied = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.and.arrow.up").font(.system(size: 15))
                .foregroundStyle(Palette.clayD)
            ShareLink(item: ShareApp.text) {
                HStack(spacing: 8) {
                    Text(tr("发给别人")).font(.song(.body)).foregroundStyle(Palette.ink)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                UIPasteboard.general.string = ShareApp.text
                withAnimation { copied = true }
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation { copied = false }
                }
            } label: {
                Text(copied ? tr("已复制") : tr("复制链接"))
                    .font(.song(.subheadline)).foregroundStyle(copied ? Palette.leafD : Palette.amberD)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }
}
