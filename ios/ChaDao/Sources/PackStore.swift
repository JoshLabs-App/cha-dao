// 用途：iOS 0ms 离线内核包托管、/local-content/* 本地直读与 PackStoreCore 不死壳代理。
import Foundation
import UIKit
import os

final class PackStore {
    static let shared = PackStore()
    static let scheme = "chadao-pack"
    static let fallbackOnlineURL = URL(string: "https://cd.askbible.me/web/")!

    private let core = PackStoreCore.shared
    private let contentCacheLock = NSLock()
    private var bookChaptersCache: [String: [[String]]] = [:]
    private var lessonURLCache: [String: URL]?
    private var lessonTitleCache: [String: String] = [:]
    private var cachedIndexData: Data?
    private var headingsCache: [String: Any]?
    private var paragraphsCache: [String: Any]?
    private var cachedFullCuvData: Data?

    private init() {
        if let bRoot = Bundle.main.resourceURL?.appendingPathComponent("WebPack", isDirectory: true) {
            core.configure(builtinRoot: bRoot)
        }
    }

    var builtinId: String { core.currentBuiltinId }
    var currentBundleId: String { core.currentBundleId }
    var hasLocalPack: Bool { core.hasLocalPack }

    var initialURL: URL {
        hasLocalPack ? URL(string: "\(Self.scheme)://app/index.html")! : Self.fallbackOnlineURL
    }

    func statusDict() -> [String: Any] { core.statusDict() }
    func getChannel() -> String { core.getChannel() }
    @discardableResult func setChannel(_ ch: String) -> String { core.setChannel(ch) }
    func hasPendingSwap() -> Bool { core.hasPendingSwap() }
    func needsBootHealthCheck() -> Bool { core.needsBootHealthCheck() }
    @discardableResult func markCurrentBundleHealthy() -> Bool { core.markCurrentBundleHealthy() }
    @discardableResult func rollbackUnhealthyActiveBundle(reason: String, force: Bool = false) -> Bool {
        core.rollbackUnhealthyActiveBundle(reason: reason, force: force)
    }
    @discardableResult func commitPendingSwap() -> [String: Any] { core.commitPendingSwap() }
    func checkNow(manual: Bool, completion: (([String: Any]) -> Void)? = nil) {
        DispatchQueue.main.async {
            var bgTask: UIBackgroundTaskIdentifier = .invalid
            let endTask = {
                DispatchQueue.main.async {
                    if bgTask != .invalid {
                        UIApplication.shared.endBackgroundTask(bgTask)
                        bgTask = .invalid
                    }
                }
            }
            bgTask = UIApplication.shared.beginBackgroundTask(withName: "ChaDaoPackCheck") {
                endTask()
            }
            self.core.checkNow(manual: manual) { result in
                endTask()
                completion?(result)
            }
        }
    }

    /// 解析 `chadao-pack://app/<path>`（active -> previous 懒分包兜底 -> Bundle WebPack -> SPA index.html）。
    func resolveAppFile(urlPath: String) -> URL? {
        core.resolveAppFile(urlPath: urlPath)
    }

    /// 零延迟直读 `/local-content/*`（优先 Documents/content/ 下载包，次选 Bundle Resources/，带内存缓存）。
    func resolveLocalContent(urlPath: String) -> (data: Data, mime: String)? {
        let prefix = "/local-content/"
        guard urlPath.hasPrefix(prefix) else { return nil }
        let rawRel = String(urlPath.dropFirst(prefix.count))
        guard Self.isSafeRelPath(rawRel) else { return nil }
        let rel = rawRel.hasPrefix("data/") ? String(rawRel.dropFirst("data/".count)) : rawRel

        if rel.isEmpty || rel == "index.json" {
            if let data = buildLocalContentIndex() {
                return (data, "application/json; charset=utf-8")
            }
            return nil
        }

        if rel.hasPrefix("meta/"), rel.hasSuffix(".json") {
            let bookId = String(rel.dropFirst("meta/".count).dropLast(".json".count)).uppercased()
            if !bookId.isEmpty, let data = buildBookMetaData(bookId: bookId) {
                return (data, "application/json; charset=utf-8")
            }
            return nil
        }

        if rel == "cuv.json" {
            if let data = buildFullCuvData() {
                return (data, "application/json; charset=utf-8")
            }
            return nil
        }

        if let url = locateContentFile(rel: rawRel) ?? locateContentFile(rel: rel),
           let data = try? Data(contentsOf: url) {
            return (data, Self.mimeType(for: url.pathExtension))
        }

        let parts = rel.split(separator: "/").map(String.init)
        if parts.count == 3, (parts[0] == "bible" || parts[0] == "bible-en"), parts[2].hasSuffix(".json"),
           let ch = Int(parts[2].dropLast(".json".count)), ch > 0 {
            let ver = parts[0] == "bible-en" ? "web" : "cuv"
            if let data = chapterArrayData(ver: ver, bookId: parts[1].uppercased(), chapter: ch) {
                return (data, "application/json; charset=utf-8")
            }
        }
        if parts.count == 4, parts[0] == "bible", parts[3].hasSuffix(".json"),
           let ch = Int(parts[3].dropLast(".json".count)), ch > 0 {
            let ver = parts[1].lowercased()
            let bid = parts[2].uppercased()
            if let verses = chapterVerses(ver: ver, bookId: bid, chapter: ch),
               let data = try? JSONSerialization.data(withJSONObject: [
                   "version": ver,
                   "book": bid,
                   "chapter": ch,
                   "verses": verses,
               ] as [String: Any]) {
                return (data, "application/json; charset=utf-8")
            }
        }

        if parts.count == 3, parts[0] == "lessons", parts[2].hasSuffix(".json"),
           let ch = Int(parts[2].dropLast(".json".count)), ch > 0 {
            if let url = lessonFileURL(bookId: parts[1].uppercased(), chapter: ch),
               let data = try? Data(contentsOf: url) {
                return (data, "application/json; charset=utf-8")
            }
        }
        return nil
    }

    func invalidateContentCaches() {
        contentCacheLock.lock()
        bookChaptersCache.removeAll()
        lessonURLCache = nil
        lessonTitleCache.removeAll()
        cachedIndexData = nil
        headingsCache = nil
        paragraphsCache = nil
        cachedFullCuvData = nil
        contentCacheLock.unlock()
    }

    private func locateContentFile(rel: String) -> URL? {
        let fm = FileManager.default
        var candidates = [rel]
        if rel.hasPrefix("bible/") {
            candidates.append(String(rel.dropFirst("bible/".count)))
        }
        for c in candidates where Self.isSafeRelPath(c) {
            if let f = Self.containedFile(root: Content.root, rel: c, fm: fm) { return f }
            if let res = Bundle.main.resourceURL, let f = Self.containedFile(root: res, rel: c, fm: fm) { return f }
            if let res = Bundle.main.resourceURL?.appendingPathComponent("sample", isDirectory: true),
               let f = Self.containedFile(root: res, rel: c, fm: fm) { return f }
        }
        return nil
    }

    private func chapterVerses(ver: String, bookId: String, chapter: Int) -> [String]? {
        let cacheKey = "\(ver)#\(bookId)"
        contentCacheLock.lock()
        let cached = bookChaptersCache[cacheKey]
        contentCacheLock.unlock()

        let chapters: [[String]]
        if let cached {
            chapters = cached
        } else {
            let rel = "\(ver)/\(bookId).json"
            guard let url = locateContentFile(rel: rel),
                  let raw = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
                  let parsed = obj["chapters"] as? [[String]] else { return nil }
            chapters = parsed
            contentCacheLock.lock()
            bookChaptersCache[cacheKey] = parsed
            contentCacheLock.unlock()
        }
        guard chapter >= 1, chapter <= chapters.count else { return nil }
        return chapters[chapter - 1]
    }

    private func chapterArrayData(ver: String, bookId: String, chapter: Int) -> Data? {
        guard let verses = chapterVerses(ver: ver, bookId: bookId, chapter: chapter) else { return nil }
        return try? JSONSerialization.data(withJSONObject: verses)
    }

    private func ensureLessonIndexLocked() -> ([String: URL], [String: String]) {
        if let map = lessonURLCache { return (map, lessonTitleCache) }
        var nameToId: [String: String] = [:]
        if let booksURL = locateContentFile(rel: "cuv/_books.json"),
           let raw = try? Data(contentsOf: booksURL),
           let root = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           let books = root["books"] as? [[String: Any]] {
            for b in books {
                if let name = b["name"] as? String, let bid = b["id"] as? String {
                    nameToId[name] = bid
                }
            }
        }
        var map: [String: URL] = [:]
        var titles: [String: String] = [:]
        for url in Content.files(in: "lessons") {
            guard let raw = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
                  let passage = obj["passage"] as? [String: Any],
                  let bookName = passage["book"] as? String,
                  let bid = nameToId[bookName],
                  let start = passage["start"] as? [String: Any],
                  let startCh = start["chapter"] as? Int else { continue }
            let endCh = (passage["end"] as? [String: Any])?["chapter"] as? Int ?? startCh
            let title = obj["title"] as? String ?? ""
            for c in startCh...max(startCh, endCh) {
                let key = "\(bid)#\(c)"
                if map[key] == nil { map[key] = url }
                if !title.isEmpty { titles["\(bid).\(c)"] = title }
            }
        }
        lessonURLCache = map
        lessonTitleCache = titles
        return (map, titles)
    }

    private func lessonFileURL(bookId: String, chapter: Int) -> URL? {
        contentCacheLock.lock()
        let (map, _) = ensureLessonIndexLocked()
        contentCacheLock.unlock()
        return map["\(bookId)#\(chapter)"]
    }

    private func buildLocalContentIndex() -> Data? {
        contentCacheLock.lock()
        if let cachedIndexData {
            contentCacheLock.unlock()
            return cachedIndexData
        }
        let (map, titles) = ensureLessonIndexLocked()
        contentCacheLock.unlock()

        guard let booksURL = locateContentFile(rel: "cuv/_books.json"),
              let raw = try? Data(contentsOf: booksURL),
              let root = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let books = root["books"] as? [[String: Any]] else { return nil }

        var lesByBook: [String: [Int]] = [:]
        for key in map.keys {
            let parts = key.split(separator: "#")
            if parts.count == 2, let ch = Int(parts[1]) {
                lesByBook[String(parts[0]), default: []].append(ch)
            }
        }
        var outBooks: [[String: Any]] = []
        var totalLessons = 0
        for (idx, b) in books.enumerated() {
            guard let bid = b["id"] as? String else { continue }
            let les = Array(Set(lesByBook[bid] ?? [])).sorted()
            totalLessons += les.count
            let name = b["name"] as? String ?? bid
            outBooks.append([
                "id": bid,
                "name": name,
                "short": (b["short"] as? String) ?? name,
                "group": (b["group"] as? String) ?? "",
                "testament": (b["testament"] as? String) ?? (idx < 39 ? "OT" : "NT"),
                "chapters": (b["chapters"] as? Int) ?? 1,
                "les": les,
            ])
        }
        let payload: [String: Any] = ["n": totalLessons, "books": outBooks, "t": titles]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        contentCacheLock.lock()
        cachedIndexData = data
        contentCacheLock.unlock()
        return data
    }

    private func buildBookMetaData(bookId: String) -> Data? {
        contentCacheLock.lock()
        if headingsCache == nil, let hURL = locateContentFile(rel: "headings.json"),
           let hData = try? Data(contentsOf: hURL),
           let hObj = try? JSONSerialization.jsonObject(with: hData) as? [String: Any] {
            headingsCache = hObj
        }
        if paragraphsCache == nil, let pURL = locateContentFile(rel: "paragraphs.json"),
           let pData = try? Data(contentsOf: pURL),
           let pObj = try? JSONSerialization.jsonObject(with: pData) as? [String: Any] {
            paragraphsCache = pObj
        }
        let hBook = headingsCache?[bookId] ?? [:]
        let pBook = paragraphsCache?[bookId] ?? [:]
        contentCacheLock.unlock()
        return try? JSONSerialization.data(withJSONObject: ["h": hBook, "p": pBook])
    }

    private func buildFullCuvData() -> Data? {
        contentCacheLock.lock()
        if let cachedFullCuvData {
            contentCacheLock.unlock()
            return cachedFullCuvData
        }
        contentCacheLock.unlock()

        guard let booksURL = locateContentFile(rel: "cuv/_books.json"),
              let raw = try? Data(contentsOf: booksURL),
              let root = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let books = root["books"] as? [[String: Any]], books.count >= 60 else { return nil }

        var whole: [String: [[String]]] = [:]
        for b in books {
            guard let bid = b["id"] as? String,
                  let bURL = locateContentFile(rel: "cuv/\(bid).json"),
                  let bRaw = try? Data(contentsOf: bURL),
                  let bObj = try? JSONSerialization.jsonObject(with: bRaw) as? [String: Any],
                  let chs = bObj["chapters"] as? [[String]] else { continue }
            whole[bid] = chs
        }
        guard whole.count >= 60, let data = try? JSONSerialization.data(withJSONObject: whole) else { return nil }
        contentCacheLock.lock()
        cachedFullCuvData = data
        contentCacheLock.unlock()
        return data
    }

    private static func containedFile(root: URL, rel: String, fm: FileManager) -> URL? {
        let stdRoot = root.standardizedFileURL.path
        let file = root.appendingPathComponent(rel).standardizedFileURL
        guard file.path.hasPrefix(stdRoot + "/"), fm.fileExists(atPath: file.path) else { return nil }
        return file
    }

    private static func isSafeRelPath(_ p: String) -> Bool {
        guard !p.isEmpty, !p.hasPrefix("/"), !p.contains("\\"), !p.contains("\0") else { return false }
        return p.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "webmanifest": return "application/manifest+json; charset=utf-8"
        case "wasm": return "application/wasm"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "webp": return "image/webp"
        case "jpg", "jpeg": return "image/jpeg"
        case "avif": return "image/avif"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "ogg": return "audio/ogg"
        case "wav": return "audio/wav"
        case "mp4": return "video/mp4"
        case "webm": return "video/webm"
        case "md": return "text/markdown; charset=utf-8"
        case "txt": return "text/plain; charset=utf-8"
        case "xml": return "application/xml; charset=utf-8"
        case "pdf": return "application/pdf"
        default: return "application/octet-stream"
        }
    }
}
