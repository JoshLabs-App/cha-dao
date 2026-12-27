import Foundation
import SwiftUI

// MARK: - 圣经版本
//
// 版本清单来自 `bible/versions.json`（`scripts/import_versions.py` 生成）。三类来源：
//
// - **随包**（`path` = `cuv` / `web`）：一直就在 IPA 里，装完就能用。
// - **内容包**（`path` = `bible/cuvt` / `bible/kjv`）：要在「内容库」里下载。
//   不打进 IPA —— 全打进去会从 14M 涨到 45M+。
// - **联网**（`online = true`）：NIV / ESV 这类版权译本，**只联网读、不落盘**。
//   走 `worker/` 那个 Cloudflare 代理，key 在 Worker 的 secret 里，不在客户端。

struct BibleVersion: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let lang: String
    let detail: String
    /// 有没有真人朗读的录音（只有和合本有）。没有的版本回落系统语音。
    let audio: Bool
    let online: Bool
    /// 本地版本的目录，联网版本没有这个字段
    let path: String?
    /// 版权译本的署名。**必须随经文一起显示**，这是授权条件，不由界面决定显不显示。
    let notice: String?

    var isBundled: Bool { path == "cuv" || path == "web" }
}

private struct VersionsFile: Codable {
    let versions: [BibleVersion]
    let proxy: String
    let maxSpan: Int
}

enum BibleCatalog {
    private static let file: VersionsFile? = {
        guard let data = try? Data(contentsOf: Content.url("versions.json")) else { return nil }
        return try? JSONDecoder().decode(VersionsFile.self, from: data)
    }()

    static let all: [BibleVersion] = file?.versions ?? []
    static let proxy: String = file?.proxy ?? "https://chadao-bible.askbible.me"
    /// 一次最多问多少节。联网版本一节一个上游请求，代理那边有上限。
    static let maxSpan: Int = file?.maxSpan ?? 40

    static func find(_ id: String) -> BibleVersion? { all.first { $0.id == id } }

    /// 装好了的版本：随包的一直在；内容包的要文件真的在才算。
    static var installed: [BibleVersion] {
        all.filter { v in
            if v.online || v.isBundled { return true }
            guard let p = v.path else { return false }
            return FileManager.default.fileExists(atPath: Content.url("\(p)/JHN.json").path)
        }
    }

    static let defaultPrimary = "cuvs"
    static let defaultParallel = "web"
}

// MARK: - 联网版本

/// NIV / ESV 这类版权译本的读取。
///
/// **不落盘**：只在内存里留着，App 一关就没了。版权译本的授权条件就是联网读取、
/// 不做离线副本、不批量缓存，所以这里刻意没有写文件那一步，**不要加**。
///
/// **为什么要按节区间问**：上游没有「一次拿回整章逐节文本」的端点，
/// 代理那边一节要打一个上游请求，Workers 单次请求有子请求上限，整章（诗篇 119 有 176 节）会爆。
/// 我们本地有和合本，**知道这一章有多少节**，所以自己切成 `maxSpan` 一段来问。
@Observable
final class OnlineBible {
    /// key: "版本|书卷|章"
    private var cache: [String: [String]] = [:]
    private var loading: Set<String> = []
    private(set) var failed: [String: String] = [:]

    static func key(_ vid: String, _ book: String, _ ch: Int) -> String { "\(vid)|\(book)|\(ch)" }

    /// 取一章。**还没取到就返回 nil 并在后台去取**，取回来会触发界面刷新。
    /// `verseCount` 由调用方从本地和合本那一章的节数给出。
    func verses(_ vid: String, _ book: String, _ chapter: Int, verseCount: Int) -> [String]? {
        let k = Self.key(vid, book, chapter)
        if let hit = cache[k] { return hit }
        guard verseCount > 0, !loading.contains(k) else { return nil }
        loading.insert(k)
        Task { await fetch(vid, book, chapter, verseCount: verseCount, key: k) }
        return nil
    }

    func isLoading(_ vid: String, _ book: String, _ chapter: Int) -> Bool {
        loading.contains(Self.key(vid, book, chapter))
    }

    @MainActor
    private func fetch(_ vid: String, _ book: String, _ chapter: Int, verseCount: Int, key k: String) async {
        defer { loading.remove(k) }
        var out: [String] = []
        var from = 1
        while from <= verseCount {
            let to = min(from + BibleCatalog.maxSpan - 1, verseCount)
            guard var c = URLComponents(string: "\(BibleCatalog.proxy)/v1/verses") else { break }
            c.queryItems = [
                .init(name: "v", value: vid),
                .init(name: "book", value: book),
                .init(name: "ch", value: String(chapter)),
                .init(name: "from", value: String(from)),
                .init(name: "to", value: String(to)),
            ]
            guard let url = c.url else { break }
            do {
                var req = URLRequest(url: url)
                req.timeoutInterval = 30
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                    failed[k] = tr("取不到经文（{0}）", (resp as? HTTPURLResponse)?.statusCode ?? 0)
                    return
                }
                let body = try JSONDecoder().decode(Chunk.self, from: data)
                out.append(contentsOf: body.verses)
                // 上游那一章没有这么多节：拿到多少算多少，不再往下问
                if body.verses.count < to - from + 1 { break }
            } catch {
                failed[k] = tr("网络不通，稍后再试")
                return
            }
            from = to + 1
        }
        guard !out.isEmpty else { failed[k] = tr("这一章没有内容"); return }
        failed.removeValue(forKey: k)
        cache[k] = out
    }

    private struct Chunk: Decodable {
        let verses: [String]
        let copyright: String?
    }
}

// MARK: - 版本选择器
//
// 挂在「字号 / 外观 / 经文 / 排版」那个菜单里（`TextSizeMenuItems`），
// 所以章页、课页、搜索结果页……凡是有那个菜单的地方都能换版本，不用专门跑一趟设置。

struct VersionPickers: View {
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var store = store
        let list = BibleCatalog.installed
        // 只有一个版本可选时不摆两个选择器出来占地方
        if list.count > 1 {
            Divider()
            Picker(tr("主版本"), selection: $store.primaryID) {
                ForEach(list) { v in Text(tr(v.name)).tag(v.id) }
            }
            Picker(tr("对照版本"), selection: $store.parallelID) {
                ForEach(list) { v in Text(tr(v.name)).tag(v.id) }
            }
            .onChange(of: store.parallelID) { _, _ in
                // 选了对照版本就顺手把两栏打开——Josh 2026-09-23：「对照版本选了，也没一起展示」，
                // 因为选版本和开两栏本来是两件事，他只做了前一件。
                // 只在当前是「只看主版本」时才自动切；已经是两栏或只看对照的，尊重他的选择。
                if UserDefaults.standard.integer(forKey: "bibleMode") == BibleMode.zh.rawValue {
                    UserDefaults.standard.set(BibleMode.both.rawValue, forKey: "bibleMode")
                }
            }
        }
    }
}

// MARK: - 版权署名
//
// **版权译本的署名必须随经文一起显示**，这是授权条件，不由界面决定显不显示
// （见 docs/DECISIONS.md）。所以这一行不加开关、不能收起。
// 只有当前真的在读版权译本时才出现——读和合本时不该有这一行。

struct BibleNotice: View {
    @Environment(Store.self) private var store
    /// 这一屏实际用到的版本号（主版本，两栏时还有对照版本）
    let versionIDs: [String]

    private var notices: [String] {
        var seen = Set<String>()
        return versionIDs
            .compactMap { BibleCatalog.find($0)?.notice }
            .filter { seen.insert($0).inserted }
    }

    var body: some View {
        if !notices.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(notices, id: \.self) { n in
                    Text(n)
                        .font(.song(.caption2))
                        .foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.top, 10)
        }
    }
}

// MARK: - 联网版本的状态提示
//
// 联网版本要等网络，中间那几百毫秒不能是一片空白——不然像是坏了。

struct OnlineVerseStatus: View {
    @Environment(Store.self) private var store
    let version: String
    let book: BookInfo
    let chapter: Int

    var body: some View {
        let v = BibleCatalog.find(version)
        if v?.online == true {
            let key = OnlineBible.key(version, book.id, chapter)
            if let err = store.online.failed[key] {
                Label(err, systemImage: "wifi.slash")
                    .font(.song(.footnote)).foregroundStyle(Palette.clayD)
                    .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 12)
            } else if store.online.isLoading(version, book.id, chapter) {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(tr("正在取 {0}…", tr(v?.name ?? "经文")))
                        .font(.song(.footnote)).foregroundStyle(Palette.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 12)
            }
        }
    }
}
