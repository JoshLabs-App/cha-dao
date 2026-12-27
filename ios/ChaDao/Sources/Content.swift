import Foundation
import SwiftUI
import zlib

// MARK: - 内容库
//
// Josh 2026-09-23：「上架一个阅读工具，然后内容可以在网址下载，可导入」——
// 这样 App 本身是通用的研读工具，内容由用户自己取。顺带把安装包从 ~40MB 降到几 MB。
//
// **内容不进 App 包**，装到 `Documents/content/` 下，和原来资源目录同构：
//     content/cuv/*.json · content/lessons/*.json · content/web/*.json
//     content/headings.json · paragraphs.json · timings.json · method/*.json
// 所以 `Store` 只要把「去哪读」换成 `Content.url(_:)`，其余逻辑一个字都不用改。
//
// 包的格式是 **gzip 过的一个 JSON**：{"id","name","version","files":{相对路径: 原文}}。
// 两端都好解（iOS 用 zlib，安卓用 GZIPInputStream），导入时按 files 写盘。

struct PackInfo: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    var detail: String = ""
    var files: Int = 0
    var bytes: Int = 0
    var version: Int = 1
    /// 内容指纹（`scripts/build_packs.py` 按文件内容算出来的）。
    /// **内容改了它就变**，装着的那份和清单上的不一样，就是「有更新」。
    var hash: String = ""
    var url: String = ""
}

private struct PackIndex: Codable { let version: Int; let packs: [PackInfo] }
private struct PackBody: Decodable { let id: String; let name: String; let version: Int; let files: [String: String] }

@Observable
final class Content {
    static let shared = Content()

    /// 内容包默认从这里找（可以在「内容库」里改成别的地址）
    static let defaultIndex = "https://chadao-media.askbible.me/packs/index.json"

    static var root: URL {
        let u = URL.documentsDirectory.appending(path: "content")
        if !FileManager.default.fileExists(atPath: u.path) {
            try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        }
        return u
    }

    /// 读一份内容文件。优先级：**下载的 > 打进包里的 > 样例**。
    ///
    /// 打进包里的那份是正常发行版（Josh 2026-09-23 改回：「这个版本是有内容的，
    /// 到时中国区再特别做一个没有内容的」）；样例那份是给将来那个空装版用的。
    /// 下载的排最前，所以内容改了，在内容库点一下更新就能盖过包里的旧内容——不用换 App。
    static func url(_ rel: String) -> URL {
        let fm = FileManager.default
        let installed = root.appending(path: rel)
        if fm.fileExists(atPath: installed.path) { return installed }
        let bundled = Bundle.main.resourceURL!.appending(path: rel)
        if fm.fileExists(atPath: bundled.path) { return bundled }
        return Bundle.main.resourceURL!.appending(path: "sample/\(rel)")
    }

    /// 某个目录下的文件（按文件名合并覆盖：已下载仅覆盖同名内置文件，绝不抹掉其余内置课程）
    static func files(in dir: String, ext: String = "json") -> [URL] {
        let fm = FileManager.default
        var merged: [String: URL] = [:]
        if let res = Bundle.main.resourceURL {
            let bundled = (try? fm.contentsOfDirectory(at: res.appending(path: dir), includingPropertiesForKeys: nil)) ?? []
            let fallback = bundled.isEmpty
                ? ((try? fm.contentsOfDirectory(at: res.appending(path: "sample/\(dir)"), includingPropertiesForKeys: nil)) ?? [])
                : bundled
            for u in fallback where u.pathExtension == ext {
                merged[u.lastPathComponent] = u
            }
        }
        let downloaded = (try? fm.contentsOfDirectory(at: root.appending(path: dir), includingPropertiesForKeys: nil)) ?? []
        for u in downloaded where u.pathExtension == ext {
            merged[u.lastPathComponent] = u
        }
        return merged.keys.sorted().compactMap { merged[$0] }
    }

    // MARK: 状态

    private(set) var installed: [String: PackInfo] = [:]
    private(set) var available: [PackInfo] = []
    var busy: String?
    var progress: Double = 0
    var error: String?

    private let listURL = URL.documentsDirectory.appending(path: "packs.json")

    private init() {
        if let d = try? Data(contentsOf: listURL),
           let m = try? JSONDecoder().decode([String: PackInfo].self, from: d) { installed = m }
    }

    private func persist() {
        try? JSONEncoder().encode(installed).write(to: listURL, options: .atomic)
    }

    /// 这个包装了没有
    func isInstalled(_ pack: PackInfo) -> Bool { installed[pack.id] != nil }

    /// 装着的那份和清单上的不是同一份内容 → 有更新。
    /// 老版本装的包没有 `hash`（那时候还没这个字段），当成没更新，不去打扰人。
    func needsUpdate(_ pack: PackInfo) -> Bool {
        guard let mine = installed[pack.id], !mine.hash.isEmpty, !pack.hash.isEmpty else { return false }
        return mine.hash != pack.hash
    }

    /// 清单里有几个包需要更新（「我的 → 内容库」那一行上的小红点用它）
    var updateCount: Int { available.filter { needsUpdate($0) }.count }

    /// 拉可下载的内容包清单
    @MainActor
    func refresh(from index: String = Content.defaultIndex) async {
        error = nil
        guard let u = URL(string: index) else { error = tr("地址不对"); return }
        do {
            let (data, _) = try await URLSession.shared.data(from: u)
            available = try JSONDecoder().decode(PackIndex.self, from: data).packs
        } catch {
            self.error = tr("取不到内容清单：请检查网络或地址")
        }
    }

    /// 下载 + 解压 + 写盘
    @MainActor
    func install(_ pack: PackInfo) async {
        guard let u = URL(string: pack.url) else { error = tr("这个包没有下载地址"); return }
        busy = pack.id
        progress = 0
        error = nil
        defer { busy = nil }
        do {
            let (data, _) = try await URLSession.shared.data(from: u)
            progress = 0.5
            let json = try Self.gunzip(data)
            let body = try JSONDecoder().decode(PackBody.self, from: json)
            let fm = FileManager.default
            let stageDir = URL.documentsDirectory.appending(path: ".content-stage-\(UUID().uuidString)", directoryHint: .isDirectory)
            try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: stageDir) }

            var pairs: [(staged: URL, finalDest: URL)] = []
            for (rel, text) in body.files {
                guard let finalDest = Self.safeDestination(rel: rel),
                      let stagedDest = Self.safeDestination(rel: rel, under: stageDir) else {
                    throw Err.unsafePath
                }
                try fm.createDirectory(at: stagedDest.deletingLastPathComponent(), withIntermediateDirectories: true)
                try text.data(using: .utf8)?.write(to: stagedDest, options: .atomic)
                pairs.append((stagedDest, finalDest))
            }
            for pair in pairs {
                try fm.createDirectory(at: pair.finalDest.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: pair.finalDest.path) {
                    _ = try fm.replaceItemAt(pair.finalDest, withItemAt: pair.staged)
                } else {
                    try fm.moveItem(at: pair.staged, to: pair.finalDest)
                }
            }
            progress = 1
            installed[pack.id] = pack
            persist()
        } catch {
            self.error = tr("导入失败：{0}", error.localizedDescription)
        }
    }

    /// 卸掉一个包：把它带来的文件删掉（按包里记的清单）
    @MainActor
    func remove(_ pack: PackInfo) async {
        guard let u = URL(string: pack.url) else { return }
        busy = pack.id
        defer { busy = nil }
        if let (data, _) = try? await URLSession.shared.data(from: u),
           let json = try? Self.gunzip(data),
           let body = try? JSONDecoder().decode(PackBody.self, from: json) {
            for rel in body.files.keys {
                if let dst = Self.safeDestination(rel: rel) {
                    try? FileManager.default.removeItem(at: dst)
                }
            }
        }
        installed[pack.id] = nil
        persist()
    }

    @MainActor
    func removeById(_ id: String) async -> Bool {
        if id == "__all__" {
            try? FileManager.default.removeItem(at: Self.root)
            installed.removeAll()
            persist()
            return true
        }
        if let target = installed[id] ?? available.first(where: { $0.id == id }) {
            await remove(target)
            return true
        }
        installed[id] = nil
        persist()
        return true
    }

    /// 装了内容没有（决定首页要不要提示去下载）
    var hasContent: Bool { !installed.isEmpty }

    // MARK: gzip
    //
    // Foundation 不带 gzip；用 zlib 的 inflate（windowBits = 47 表示自动识别 gzip 头）。

    static func gunzip(_ data: Data) throws -> Data {
        var stream = z_stream()
        var status = inflateInit2_(&stream, 47, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard status == Z_OK else { throw Err.zlib }
        defer { inflateEnd(&stream) }

        var out = Data()
        let chunk = 1 << 18
        var buffer = [UInt8](repeating: 0, count: chunk)

        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            stream.next_in = UnsafeMutablePointer(mutating: raw.bindMemory(to: UInt8.self).baseAddress!)
            stream.avail_in = uInt(data.count)
            repeat {
                try buffer.withUnsafeMutableBufferPointer { buf in
                    stream.next_out = buf.baseAddress!
                    stream.avail_out = uInt(chunk)
                    status = inflate(&stream, Z_NO_FLUSH)
                    guard status == Z_OK || status == Z_STREAM_END || status == Z_BUF_ERROR else { throw Err.zlib }
                    out.append(buf.baseAddress!, count: chunk - Int(stream.avail_out))
                }
            } while status != Z_STREAM_END && stream.avail_in > 0
        }
        return out
    }

    static func isSafeRelPath(_ rel: String) -> Bool {
        guard !rel.isEmpty, !rel.hasPrefix("/"), !rel.contains("\\"), !rel.contains("\0") else { return false }
        return rel.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    static func safeDestination(rel: String, under base: URL = root) -> URL? {
        guard isSafeRelPath(rel) else { return nil }
        let stdBase = base.standardizedFileURL.path
        let dst = base.appending(path: rel).standardizedFileURL
        guard dst.path.hasPrefix(stdBase + "/") else { return nil }
        return dst
    }

    enum Err: Error { case zlib, unsafePath }
}
