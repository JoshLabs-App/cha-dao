import SwiftUI
import UIKit

// MARK: - 更多 App（几个圣经类 App 互相推介；参照 AskBible D-42，本项目 DECISIONS 有一条）
//
// 清单是四个 App 共用的一份 JSON：线上 `askbible-media/sibling-apps/apps.json`
// （真源在 AskBible 仓库 `data/sibling-apps/apps.json`，改清单在那边改、跑它的上传脚本，**不在本项目改**）。
// App 内带一份同样的兜底（`Resources/sibling-apps.json` + `Images/sibling-<id>.png`）。
// 先用上次拉到的缓存，没有就用兜底；每次进「我的」顺手拉一次线上的。显示时去掉自己（chadao）。

struct SiblingApp: Decodable, Identifiable {
    let id: String
    let icon: String?
    let name: [String: String]
    let tagline: [String: String]
    let ios: String?
    let android: String?
    let googlePlay: String?
    let web: String?

    /// iOS 上点这一行去哪：App Store 优先，没上架的去网页版
    var iosTarget: String? { ios ?? web }
}

struct SiblingAppsCatalog: Decodable {
    let version: Int
    let page: [String: [String: String]]
    let apps: [SiblingApp]

    static let selfId = "chadao"
    static let remoteURL = URL(string: "https://media.askbible.me/sibling-apps/apps.json")!
    private static var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("sibling-apps.json")
    }

    static func local() -> SiblingAppsCatalog? {
        if let d = try? Data(contentsOf: cacheURL), let c = try? JSONDecoder().decode(Self.self, from: d) { return c }
        guard let url = Bundle.main.url(forResource: "sibling-apps", withExtension: "json"),
              let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: d)
    }

    static func fetchRemote() async -> SiblingAppsCatalog? {
        var req = URLRequest(url: remoteURL)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 8
        guard let (d, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let c = try? JSONDecoder().decode(Self.self, from: d) else { return nil }
        try? d.write(to: cacheURL, options: .atomic)
        return c
    }

    /// 本 App 界面只有中 / 英两种（Lang），清单是 zh-CN / zh-TW / en 三语
    static var localeKey: String { Lang.isEnglish ? "en" : "zh-CN" }

    static func pick(_ m: [String: String]?) -> String {
        guard let m else { return "" }
        return m[localeKey] ?? m["zh-CN"] ?? m["en"] ?? m.values.first ?? ""
    }
}

/// 「我的」最下面的一节，样子跟上面「笔记 / 领受 / 重点 / 收藏」那几段一样：小标题 + 一张卡片、一行一个。
struct SiblingAppsSection: View {
    @State private var catalog = SiblingAppsCatalog.local()
    @Environment(\.openURL) private var openURL

    var body: some View {
        let apps = (catalog?.apps ?? []).filter { $0.id != SiblingAppsCatalog.selfId && $0.iosTarget != nil }
        VStack(alignment: .leading, spacing: 9) {
            if let catalog, !apps.isEmpty {
                Text(SiblingAppsCatalog.pick(catalog.page["title"]))
                    .font(.song(.caption, bold: true)).foregroundStyle(Palette.ink2)
                    .tracking(0.6).padding(.leading, 2)
                VStack(spacing: 0) {
                    ForEach(Array(apps.enumerated()), id: \.element.id) { i, app in
                        if i > 0 { Divider().background(Palette.edge).padding(.leading, 70) }
                        row(app)
                    }
                }
                .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
            }
        }
        .task {
            if let fresh = await SiblingAppsCatalog.fetchRemote() { catalog = fresh }
        }
    }

    private func row(_ app: SiblingApp) -> some View {
        Button {
            if let s = app.iosTarget, let u = URL(string: s) { openURL(u) }
        } label: {
            HStack(spacing: 12) {
                icon(app)
                VStack(alignment: .leading, spacing: 3) {
                    Text(SiblingAppsCatalog.pick(app.name))
                        .font(.song(.body, bold: true)).foregroundStyle(Palette.ink)
                    Text(SiblingAppsCatalog.pick(app.tagline))
                        .font(.song(.footnote)).foregroundStyle(Palette.ink2)
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Palette.edge)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func icon(_ app: SiblingApp) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Group {
            if let ui = UIImage(named: "sibling-\(app.id)") {
                Image(uiImage: ui).resizable()
            } else if let s = app.icon, let url = URL(string: s) {
                AsyncImage(url: url) { $0.resizable() } placeholder: { Palette.edge.opacity(0.3) }
            } else {
                Palette.edge.opacity(0.3)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(shape)
        .overlay(shape.stroke(Parch.border, lineWidth: 0.5))
    }
}
