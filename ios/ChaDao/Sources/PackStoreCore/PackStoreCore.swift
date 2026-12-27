// 用途：Apple 终极不死壳离线内核包引擎（纯 Foundation + CryptoKit，零 UIKit/WebKit 依赖，可 SwiftPM 单测）。
import CryptoKit
import Foundation
import os

public extension Notification.Name {
    static let chaDaoPackDidSwap = Notification.Name("app.joshlabs.chadao.packDidSwap")
}

public final class PackStoreCore: @unchecked Sendable {
    public static let shared = PackStoreCore()
    public static let supportedShellProtocolVersion = 1
    public static let prodBases = [
        "https://cd.askbible.me/v2/pack/",
        "https://chadao-media.askbible.me/v2/pack/",
        "https://chadao-4fi.pages.dev/v2/pack/",
        "https://chadao-4fi.pages.dev/v2-static/pack/",
    ]
    public static let defaultPublicKeyPEM = """
    -----BEGIN PUBLIC KEY-----
    MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE38zAGG8F4WSf2ATzB7k+YbS7rw4Q
    /2evzmN+IiZ+4aT7p/TIgotxKl4nujtSgQEPGYlGjoWTHGY2sPSJnn8Y8Q==
    -----END PUBLIC KEY-----
    """
    private static let checkInterval: TimeInterval = 30 * 60
    private static let channelDefaultsKey = "chadao.packstore.v2.channel"
    private static let quarantineDefaultsKey = "chadao.packstore.v2.quarantined"
    private static let lastBuiltinDefaultsKey = "chadao.packstore.v2.lastBuiltinFp"
    private static let unverifiedBootBundleKey = "chadao.packstore.v2.unverifiedBootBundle"
    private static let unverifiedBootCountKey = "chadao.packstore.v2.unverifiedBootCount"

    public struct ManifestFile: Codable, Sendable, Equatable {
        public let size: Int
        public let sha256: String

        public init(size: Int, sha256: String) {
            self.size = size
            self.sha256 = sha256
        }
    }

    public struct PackManifest: Codable, Sendable {
        public let schemaVersion: Int
        public let hostProtocol: Int?
        public let shellProtocolVersion: Int?
        public let bundleId: String
        public let builtAt: String?
        public let entry: String?
        public let files: [String: ManifestFile]
        public let signature: String?

        public var effectiveProtocol: Int {
            shellProtocolVersion ?? hostProtocol ?? 1
        }

        public var effectiveEntry: String {
            if let entry, !entry.isEmpty { return entry }
            return "index.html"
        }
    }

    public struct ActiveRecord: Codable, Sendable {
        public let bundleId: String
        public let builtAt: String
        public let installedOnBuiltinId: String
        public let verified: Bool
        public let channel: String
        public let previousBundleId: String?
    }

    private let log = Logger(subsystem: "app.joshlabs.chadao", category: "packstore-v2")
    private let lock = NSLock()
    private let workQueue = DispatchQueue(label: "app.joshlabs.chadao.packstore.v2", qos: .utility)

    private let storeRoot: URL
    private let activeDir: URL
    private let previousDir: URL
    private let stagingDir: URL
    private let activeFile: URL
    private let baseURLsOverride: [String]?
    private let builtinFingerprintOverride: String?
    private let defaults: UserDefaults
    private let session: URLSession
    private let publicKeyPEM: String

    private var builtinRoot: URL?
    private var builtinId: String = "builtin"
    private var activeRecord: ActiveRecord?
    private var activeManifest: PackManifest?
    private var pendingBundleId: String?
    private var lastCheckAt: Date = .distantPast
    private var lastCheckISO: String?
    private var isChecking = false
    private var configured = false

    public var currentBuiltinId: String {
        lock.lock()
        defer { lock.unlock() }
        return builtinId
    }

    public var currentBundleId: String {
        lock.lock()
        defer { lock.unlock() }
        return activeRecord?.bundleId ?? builtinId
    }

    public var currentBuiltinFingerprint: String {
        lock.lock()
        defer { lock.unlock() }
        return builtinFingerprintLocked()
    }

    public var hasLocalPack: Bool {
        let fm = FileManager.default
        lock.lock()
        let activeHas = activeRecord != nil && fm.fileExists(atPath: activeDir.appendingPathComponent("index.html").path)
        let bRoot = builtinRoot
        lock.unlock()
        if activeHas { return true }
        if let bRoot, fm.fileExists(atPath: bRoot.appendingPathComponent("index.html").path) { return true }
        return false
    }

    public init(
        storeRoot: URL? = nil,
        builtinRoot: URL? = nil,
        builtinFingerprintOverride: String? = nil,
        baseURLs: [String]? = nil,
        defaults: UserDefaults = .standard,
        session: URLSession = .shared,
        publicKeyPEM: String = PackStoreCore.defaultPublicKeyPEM
    ) {
        let fm = FileManager.default
        let resolvedRoot: URL
        if let storeRoot {
            resolvedRoot = storeRoot
            try? fm.createDirectory(at: resolvedRoot, withIntermediateDirectories: true)
        } else {
            let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            var root = appSupport.appendingPathComponent("ChaDaoPackV2", isDirectory: true)
            try? fm.createDirectory(at: root, withIntermediateDirectories: true)
            var rv = URLResourceValues()
            rv.isExcludedFromBackup = true
            try? root.setResourceValues(rv)
            resolvedRoot = root
        }

        self.storeRoot = resolvedRoot
        self.activeDir = resolvedRoot.appendingPathComponent("active", isDirectory: true)
        self.previousDir = resolvedRoot.appendingPathComponent("previous", isDirectory: true)
        self.stagingDir = resolvedRoot.appendingPathComponent("staging", isDirectory: true)
        self.activeFile = resolvedRoot.appendingPathComponent("active.json")
        self.baseURLsOverride = baseURLs
        self.builtinFingerprintOverride = builtinFingerprintOverride
        self.defaults = defaults
        self.session = session
        self.publicKeyPEM = publicKeyPEM

        let defaultBuiltin = builtinRoot ?? Bundle.main.resourceURL?.appendingPathComponent("WebPack", isDirectory: true)
        if let bRoot = defaultBuiltin {
            self.configured = true
            self.builtinRoot = bRoot
            bootstrapLocked(builtinRoot: bRoot)
        }
    }

    public func configure(builtinRoot: URL) {
        lock.lock()
        if configured {
            lock.unlock()
            return
        }
        configured = true
        self.builtinRoot = builtinRoot
        bootstrapLocked(builtinRoot: builtinRoot)
        lock.unlock()
    }

    public func getChannel() -> String {
        lock.lock()
        defer { lock.unlock() }
        return getChannelLocked()
    }

    @discardableResult
    public func setChannel(_ raw: String) -> String {
        let norm = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "preview" ? "preview" : "stable"
        lock.lock()
        let prev = getChannelLocked()
        defaults.set(norm, forKey: Self.channelDefaultsKey)
        if prev != norm {
            lastCheckAt = .distantPast
            pendingBundleId = nil
            try? FileManager.default.removeItem(at: stagingDir)
        }
        lock.unlock()
        return norm
    }

    public func quarantinedBundleIds() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return quarantinedIdsLocked(fingerprint: builtinFingerprintLocked())
    }

    public func hasPendingSwap() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return pendingBundleId != nil && FileManager.default.fileExists(atPath: stagingDir.appendingPathComponent("pack-manifest.json").path)
    }

    public func needsBootHealthCheck() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let rec = activeRecord else { return false }
        return !rec.verified
    }

    @discardableResult
    public func markCurrentBundleHealthy() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: Self.unverifiedBootBundleKey)
        defaults.removeObject(forKey: Self.unverifiedBootCountKey)
        guard let rec = activeRecord else { return false }
        if rec.verified { return true }
        let next = ActiveRecord(
            bundleId: rec.bundleId,
            builtAt: rec.builtAt,
            installedOnBuiltinId: rec.installedOnBuiltinId,
            verified: true,
            channel: rec.channel,
            previousBundleId: rec.previousBundleId
        )
        guard let data = try? JSONEncoder().encode(next),
              (try? data.write(to: activeFile, options: .atomic)) != nil else {
            return false
        }
        activeRecord = next
        return true
    }

    @discardableResult
    public func rollbackUnhealthyActiveBundle(reason: String, force: Bool = false) -> Bool {
        lock.lock()
        let (rolled, rolledId) = rollbackUnhealthyActiveBundleLocked(reason: reason, force: force)
        lock.unlock()
        if rolled, let rolledId {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .chaDaoPackDidSwap, object: rolledId)
            }
        }
        return rolled
    }

    private func rollbackUnhealthyActiveBundleLocked(reason: String, force: Bool) -> (Bool, String?) {
        var rolled = false
        var rolledId: String?
        if let rec = activeRecord, (force || !rec.verified) {
            let fm = FileManager.default
            let fp = builtinFingerprintLocked()
            addQuarantinedIdLocked(rec.bundleId, fingerprint: fp)
            defaults.removeObject(forKey: Self.unverifiedBootBundleKey)
            defaults.removeObject(forKey: Self.unverifiedBootCountKey)

            let discard = storeRoot.appendingPathComponent(".bad-\(UUID().uuidString)", isDirectory: true)
            if fm.fileExists(atPath: activeDir.path) {
                try? fm.moveItem(at: activeDir, to: discard)
                try? fm.removeItem(at: discard)
            }

            if let prevManifest = Self.readManifest(at: previousDir.appendingPathComponent("pack-manifest.json")),
               Self.verifyDirectory(previousDir, matches: prevManifest),
               !quarantinedIdsLocked(fingerprint: fp).contains(prevManifest.bundleId),
               prevManifest.effectiveProtocol <= Self.supportedShellProtocolVersion {
                do {
                    try fm.moveItem(at: previousDir, to: activeDir)
                    let restored = ActiveRecord(
                        bundleId: prevManifest.bundleId,
                        builtAt: prevManifest.builtAt ?? "",
                        installedOnBuiltinId: fp,
                        verified: true,
                        channel: rec.channel,
                        previousBundleId: nil
                    )
                    let data = try JSONEncoder().encode(restored)
                    try data.write(to: activeFile, options: .atomic)
                    activeRecord = restored
                    activeManifest = prevManifest
                    rolledId = prevManifest.bundleId
                    log.warning("rolled back \(rec.bundleId, privacy: .public) -> previous \(prevManifest.bundleId, privacy: .public) (\(reason, privacy: .public))")
                } catch {
                    try? fm.removeItem(at: activeDir)
                    try? fm.removeItem(at: activeFile)
                    activeRecord = nil
                    activeManifest = nil
                    rolledId = builtinId
                }
            } else {
                try? fm.removeItem(at: previousDir)
                try? fm.removeItem(at: activeFile)
                activeRecord = nil
                activeManifest = nil
                rolledId = builtinId
                log.warning("rolled back \(rec.bundleId, privacy: .public) -> builtin (\(reason, privacy: .public))")
            }

            pendingBundleId = nil
            try? fm.removeItem(at: stagingDir)
            rolled = true
        }
        return (rolled, rolledId)
    }

    /// 解析壳资源文件：加锁原子解析 active/ -> 非入口懒分包回退 previous/ -> 内置 WebPack/ -> SPA 无扩展名回退 index.html
    public func resolveAppFile(urlPath: String) -> URL? {
        var rel = urlPath
        if rel.isEmpty || rel == "/" { rel = "index.html" }
        while rel.hasPrefix("/") { rel.removeFirst() }
        guard Self.isSafeRelPath(rel) else { return nil }

        let fm = FileManager.default
        lock.lock()
        defer { lock.unlock() }
        let hasActive = (activeRecord != nil)
        let entry = activeManifest?.effectiveEntry ?? "index.html"
        let bRoot = builtinRoot

        if hasActive {
            if let hit = Self.containedFile(root: activeDir, rel: rel, fm: fm) { return hit }
            let isCoreEntry = (rel == entry || rel == "index.html" || rel == "shell-tabs.json")
            if !isCoreEntry, let prevHit = Self.containedFile(root: previousDir, rel: rel, fm: fm) {
                return prevHit
            }
        }
        if let bRoot, let hit = Self.containedFile(root: bRoot, rel: rel, fm: fm) {
            return hit
        }

        if !rel.contains(".") {
            if hasActive, let idx = Self.containedFile(root: activeDir, rel: entry, fm: fm) { return idx }
            if let bRoot, let idx = Self.containedFile(root: bRoot, rel: "index.html", fm: fm) { return idx }
        }
        return nil
    }

    public func statusDict() -> [String: Any] {
        lock.lock()
        let cur = activeRecord?.bundleId ?? builtinId
        let bin = builtinId
        let pending = pendingBundleId
        let checked = lastCheckISO
        let ch = getChannelLocked()
        let verified = activeRecord?.verified ?? true
        let qCount = quarantinedIdsLocked(fingerprint: builtinFingerprintLocked()).count
        lock.unlock()
        var out: [String: Any] = [
            "platform": "ios",
            "bundleId": cur,
            "builtinId": bin,
            "channel": ch,
            "verified": verified,
            "shellProtocolVersion": Self.supportedShellProtocolVersion,
            "quarantinedCount": qCount,
        ]
        if let pending { out["pendingBundleId"] = pending }
        if let checked { out["checkedAt"] = checked }
        return out
    }

    public func checkNow(manual: Bool, completion: (([String: Any]) -> Void)? = nil) {
        workQueue.async { [weak self] in
            guard let self else { return }
            let result = self.checkSync(manual: manual)
            if let completion {
                DispatchQueue.main.async { completion(result) }
            }
        }
    }

    @discardableResult
    public func checkSync(manual: Bool) -> [String: Any] {
        lock.lock()
        if isChecking || (!manual && Date().timeIntervalSince(lastCheckAt) < Self.checkInterval) {
            lock.unlock()
            var st = statusDict()
            st["upToDate"] = true
            return st
        }
        isChecking = true
        lock.unlock()
        defer {
            lock.lock()
            isChecking = false
            lock.unlock()
        }
        return performUpdate(manual: manual)
    }

    @discardableResult
    public func commitPendingSwap() -> [String: Any] {
        lock.lock()
        let fm = FileManager.default
        let fp = builtinFingerprintLocked()
        let ch = getChannelLocked()
        let curId = activeRecord?.bundleId ?? builtinId

        guard let staged = Self.readManifest(at: stagingDir.appendingPathComponent("pack-manifest.json")),
              Self.verifySignature(manifest: staged, publicKeyPEM: publicKeyPEM),
              Self.verifyDirectory(stagingDir, matches: staged) else {
            try? fm.removeItem(at: stagingDir)
            pendingBundleId = nil
            lock.unlock()
            return ["ok": false, "swapped": false, "bundleId": curId]
        }

        if staged.effectiveProtocol > Self.supportedShellProtocolVersion ||
            quarantinedIdsLocked(fingerprint: fp).contains(staged.bundleId) {
            try? fm.removeItem(at: stagingDir)
            pendingBundleId = nil
            lock.unlock()
            return ["ok": false, "swapped": false, "reason": "rejected_swap", "bundleId": curId]
        }

        if staged.bundleId == builtinId {
            evictSandboxLocked(keepStaging: false)
            lock.unlock()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .chaDaoPackDidSwap, object: self.builtinId)
            }
            return ["ok": true, "swapped": true, "bundleId": builtinId, "verified": true]
        }

        do {
            let next = try promoteStagingToActiveLocked(manifest: staged, fingerprint: fp, channel: ch)
            pendingBundleId = nil
            lock.unlock()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .chaDaoPackDidSwap, object: next.bundleId)
            }
            return ["ok": true, "swapped": true, "bundleId": next.bundleId, "verified": next.verified]
        } catch {
            lock.unlock()
            return ["ok": false, "swapped": false, "error": error.localizedDescription, "bundleId": curId]
        }
    }

    // MARK: - Internal State & Update Engine

    private func getChannelLocked() -> String {
        let raw = (defaults.string(forKey: Self.channelDefaultsKey) ?? "stable")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return raw == "preview" ? "preview" : "stable"
    }

    private func builtinFingerprintLocked() -> String {
        if let builtinFingerprintOverride, !builtinFingerprintOverride.isEmpty {
            return builtinFingerprintOverride
        }
        let info = Bundle.main.infoDictionary ?? [:]
        let shortVer = (info["CFBundleShortVersionString"] as? String) ?? "0"
        let buildVer = (info["CFBundleVersion"] as? String) ?? "0"
        return "\(shortVer)+\(buildVer):\(builtinId)"
    }

    private func loadQuarantineMapLocked() -> [String: [String]] {
        (defaults.dictionary(forKey: Self.quarantineDefaultsKey) as? [String: [String]]) ?? [:]
    }

    private func quarantinedIdsLocked(fingerprint: String) -> [String] {
        loadQuarantineMapLocked()[fingerprint] ?? []
    }

    private func addQuarantinedIdLocked(_ bundleId: String, fingerprint: String) {
        var map = loadQuarantineMapLocked()
        var list = map[fingerprint] ?? []
        if !list.contains(bundleId) {
            list.append(bundleId)
            if list.count > 20 { list.removeFirst(list.count - 20) }
        }
        map[fingerprint] = list
        defaults.set(map, forKey: Self.quarantineDefaultsKey)
    }

    private func pruneQuarantineMapLocked(keeping fingerprint: String) {
        var map = loadQuarantineMapLocked()
        let kept = map[fingerprint]
        map.removeAll()
        if let kept { map[fingerprint] = kept }
        defaults.set(map, forKey: Self.quarantineDefaultsKey)
    }

    private func bootstrapLocked(builtinRoot: URL) {
        let fm = FileManager.default
        if let bm = Self.readManifest(at: builtinRoot.appendingPathComponent("pack-manifest.json")),
           Self.isValidId(bm.bundleId) {
            builtinId = bm.bundleId
        }

        let fp = builtinFingerprintLocked()
        if defaults.string(forKey: Self.lastBuiltinDefaultsKey) != fp {
            defaults.set(fp, forKey: Self.lastBuiltinDefaultsKey)
            pruneQuarantineMapLocked(keeping: fp)
            evictSandboxLocked(keepStaging: false)
        }

        if let raw = try? Data(contentsOf: activeFile),
           let rec = try? JSONDecoder().decode(ActiveRecord.self, from: raw),
           Self.isValidId(rec.bundleId) {
            if rec.installedOnBuiltinId != fp ||
                rec.bundleId == builtinId ||
                quarantinedIdsLocked(fingerprint: fp).contains(rec.bundleId) {
                evictSandboxLocked(keepStaging: false)
            } else if let am = Self.readManifest(at: activeDir.appendingPathComponent("pack-manifest.json")),
                      am.bundleId == rec.bundleId,
                      am.effectiveProtocol <= Self.supportedShellProtocolVersion,
                      Self.allFilesExist(activeDir, manifest: am) {
                if !rec.verified {
                    let prevBootId = defaults.string(forKey: Self.unverifiedBootBundleKey)
                    let nextCount = (prevBootId == rec.bundleId) ? (defaults.integer(forKey: Self.unverifiedBootCountKey) + 1) : 1
                    if nextCount >= 2 {
                        activeRecord = rec
                        activeManifest = am
                        _ = rollbackUnhealthyActiveBundleLocked(reason: "cold_boot_crash_loop_2x", force: true)
                    } else {
                        defaults.set(rec.bundleId, forKey: Self.unverifiedBootBundleKey)
                        defaults.set(nextCount, forKey: Self.unverifiedBootCountKey)
                        activeRecord = rec
                        activeManifest = am
                    }
                } else {
                    defaults.removeObject(forKey: Self.unverifiedBootBundleKey)
                    defaults.removeObject(forKey: Self.unverifiedBootCountKey)
                    activeRecord = rec
                    activeManifest = am
                }
            } else {
                evictSandboxLocked(keepStaging: true)
            }
        } else {
            activeRecord = nil
            activeManifest = nil
        }

        if let staged = Self.readManifest(at: stagingDir.appendingPathComponent("pack-manifest.json")),
           Self.verifySignature(manifest: staged, publicKeyPEM: publicKeyPEM),
           Self.verifyDirectory(stagingDir, matches: staged) {
            if staged.effectiveProtocol > Self.supportedShellProtocolVersion ||
                quarantinedIdsLocked(fingerprint: fp).contains(staged.bundleId) {
                try? fm.removeItem(at: stagingDir)
                pendingBundleId = nil
            } else if staged.bundleId == builtinId {
                evictSandboxLocked(keepStaging: false)
            } else {
                if (try? promoteStagingToActiveLocked(manifest: staged, fingerprint: fp, channel: getChannelLocked())) != nil {
                    defaults.set(staged.bundleId, forKey: Self.unverifiedBootBundleKey)
                    defaults.set(1, forKey: Self.unverifiedBootCountKey)
                }
                pendingBundleId = nil
            }
        } else {
            pendingBundleId = nil
        }
    }

    private func evictSandboxLocked(keepStaging: Bool) {
        let fm = FileManager.default
        try? fm.removeItem(at: activeDir)
        try? fm.removeItem(at: previousDir)
        try? fm.removeItem(at: activeFile)
        if !keepStaging {
            try? fm.removeItem(at: stagingDir)
            pendingBundleId = nil
        }
        activeRecord = nil
        activeManifest = nil
    }

    private func promoteStagingToActiveLocked(manifest: PackManifest, fingerprint: String, channel: String) throws -> ActiveRecord {
        let fm = FileManager.default
        let backupDir = storeRoot.appendingPathComponent(".swap-\(UUID().uuidString)", isDirectory: true)
        let prevId = activeRecord?.bundleId
        var movedOld = false

        do {
            if fm.fileExists(atPath: activeDir.path) {
                try fm.moveItem(at: activeDir, to: backupDir)
                movedOld = true
            }
            try fm.moveItem(at: stagingDir, to: activeDir)

            let record = ActiveRecord(
                bundleId: manifest.bundleId,
                builtAt: manifest.builtAt ?? "",
                installedOnBuiltinId: fingerprint,
                verified: false,
                channel: channel,
                previousBundleId: prevId
            )
            let data = try JSONEncoder().encode(record)
            try data.write(to: activeFile, options: .atomic)

            if movedOld {
                if fm.fileExists(atPath: previousDir.path) { try? fm.removeItem(at: previousDir) }
                try? fm.moveItem(at: backupDir, to: previousDir)
            }

            activeRecord = record
            activeManifest = manifest
            defaults.removeObject(forKey: Self.unverifiedBootBundleKey)
            defaults.removeObject(forKey: Self.unverifiedBootCountKey)
            log.info("pack swapped -> \(manifest.bundleId, privacy: .public)")
            return record
        } catch {
            if !fm.fileExists(atPath: activeDir.path), movedOld, fm.fileExists(atPath: backupDir.path) {
                try? fm.moveItem(at: backupDir, to: activeDir)
            }
            throw error
        }
    }

    private func candidateBases() -> [String] {
        if let override = baseURLsOverride, !override.isEmpty {
            return override.map { $0.hasSuffix("/") ? $0 : $0 + "/" }
        }
        #if DEBUG
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let overrideFile = caches.appendingPathComponent("pack-update-base.txt")
            if let custom = try? String(contentsOf: overrideFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
               !custom.isEmpty {
                let norm = custom.hasSuffix("/") ? custom : custom + "/"
                return [norm] + Self.prodBases.filter { $0 != norm }
            }
        }
        #endif
        return Self.prodBases
    }

    private func markCheckSucceededLocked() {
        lastCheckAt = Date()
        lastCheckISO = ISO8601DateFormatter().string(from: lastCheckAt)
    }

    private func performUpdate(manual: Bool) -> [String: Any] {
        let fm = FileManager.default
        let channel = getChannel()
        let manifestName = (channel == "preview") ? "pack-manifest-preview.json" : "pack-manifest.json"

        lock.lock()
        let curId = activeRecord?.bundleId ?? builtinId
        let fp = builtinFingerprintLocked()
        let bRoot = builtinRoot
        lock.unlock()

        do {
            let (activeBase, manifestData, remote) = try fetchManifestWithFailover(manifestName: manifestName)

            if remote.effectiveProtocol > Self.supportedShellProtocolVersion {
                lock.lock()
                markCheckSucceededLocked()
                lock.unlock()
                var st = statusDict()
                st["hostUpgradeNeeded"] = true
                return st
            }
            if quarantinedIdsLocked(fingerprint: fp).contains(remote.bundleId) {
                lock.lock()
                markCheckSucceededLocked()
                lock.unlock()
                var st = statusDict()
                st["quarantinedSkip"] = true
                return st
            }
            if remote.bundleId == curId {
                lock.lock()
                markCheckSucceededLocked()
                lock.unlock()
                var st = statusDict()
                st["upToDate"] = true
                return st
            }

            if let stagedManifest = Self.readManifest(at: stagingDir.appendingPathComponent("pack-manifest.json")),
               stagedManifest.bundleId == remote.bundleId,
               Self.verifySignature(manifest: stagedManifest, publicKeyPEM: publicKeyPEM),
               Self.verifyDirectory(stagingDir, matches: stagedManifest) {
                lock.lock()
                pendingBundleId = remote.bundleId
                markCheckSucceededLocked()
                lock.unlock()
                var st = statusDict()
                st["readyToSwap"] = true
                return st
            }

            let tempDir = storeRoot.appendingPathComponent(".dl-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { if fm.fileExists(atPath: tempDir.path) { try? fm.removeItem(at: tempDir) } }

            var downloaded = 0
            var reused = 0
            for (rel, item) in remote.files {
                guard Self.isSafeRelPath(rel), item.size >= 0 else {
                    throw NSError(domain: "PackStoreCore", code: 2, userInfo: [NSLocalizedDescriptionKey: "非法路径: \(rel)"])
                }
                let expectedSha = item.sha256.lowercased()
                let dest = tempDir.appendingPathComponent(rel)
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)

                if let source = reusableSource(rel: rel, size: item.size, sha256: expectedSha, builtinRoot: bRoot) {
                    try fm.copyItem(at: source, to: dest)
                    reused += 1
                } else {
                    let q = expectedSha.prefix(8)
                    let bytes = try fetchBytesWithFailover(
                        rel: "\(rel)?v=\(q)",
                        primaryBase: activeBase,
                        expectedSize: item.size,
                        expectedSha256: expectedSha,
                        timeout: 35
                    )
                    try bytes.write(to: dest, options: .atomic)
                    downloaded += 1
                }
            }

            guard fm.fileExists(atPath: tempDir.appendingPathComponent(remote.effectiveEntry).path) else {
                throw NSError(domain: "PackStoreCore", code: 4, userInfo: [NSLocalizedDescriptionKey: "缺少入口文件"])
            }
            try manifestData.write(to: tempDir.appendingPathComponent("pack-manifest.json"), options: .atomic)

            lock.lock()
            if fm.fileExists(atPath: stagingDir.path) { try? fm.removeItem(at: stagingDir) }
            try fm.moveItem(at: tempDir, to: stagingDir)
            pendingBundleId = remote.bundleId
            markCheckSucceededLocked()
            lock.unlock()

            log.info("staged \(remote.bundleId, privacy: .public) (dl=\(downloaded), reused=\(reused))")
            var st = statusDict()
            st["readyToSwap"] = true
            st["downloadedFiles"] = downloaded
            st["reusedFiles"] = reused
            return st
        } catch {
            log.error("pack check failed: \(error.localizedDescription, privacy: .public)")
            var st = statusDict()
            st["error"] = error.localizedDescription
            st["manual"] = manual
            return st
        }
    }

    private func reusableSource(rel: String, size: Int, sha256: String, builtinRoot: URL?) -> URL? {
        let fm = FileManager.default
        let roots = [activeDir, previousDir, stagingDir] + (builtinRoot.map { [$0] } ?? [])
        for root in roots {
            guard let f = Self.containedFile(root: root, rel: rel, fm: fm),
                  let data = try? Data(contentsOf: f),
                  data.count == size,
                  Self.sha256Hex(data) == sha256 else { continue }
            return f
        }
        return nil
    }

    private func fetchManifestWithFailover(manifestName: String) throws -> (String, Data, PackManifest) {
        var lastError: Error = URLError(.cannotConnectToHost)
        let ts = Int(Date().timeIntervalSince1970)
        for base in candidateBases() {
            do {
                let bytes = try fetchBytes(urlString: "\(base)\(manifestName)?t=\(ts)", timeout: 12)
                let decoded = try JSONDecoder().decode(PackManifest.self, from: bytes)
                guard decoded.schemaVersion == 1, Self.isValidId(decoded.bundleId), !decoded.files.isEmpty else {
                    throw NSError(domain: "PackStoreCore", code: 1, userInfo: [NSLocalizedDescriptionKey: "热更清单格式无效"])
                }
                guard Self.verifySignature(manifest: decoded, publicKeyPEM: publicKeyPEM) else {
                    throw NSError(domain: "PackStoreCore", code: 5, userInfo: [NSLocalizedDescriptionKey: "热更清单签名校验失败"])
                }
                return (base, bytes, decoded)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func fetchBytesWithFailover(
        rel: String,
        primaryBase: String,
        expectedSize: Int,
        expectedSha256: String,
        timeout: TimeInterval
    ) throws -> Data {
        let all = candidateBases()
        let ordered = [primaryBase] + all.filter { $0 != primaryBase }
        var lastError: Error = URLError(.cannotConnectToHost)
        for base in ordered {
            do {
                let bytes = try fetchBytes(urlString: "\(base)\(rel)", timeout: timeout)
                guard bytes.count == expectedSize, Self.sha256Hex(bytes) == expectedSha256 else {
                    throw NSError(domain: "PackStoreCore", code: 3, userInfo: [NSLocalizedDescriptionKey: "SHA-256 校验失败: \(rel)"])
                }
                return bytes
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func fetchBytes(urlString: String, timeout: TimeInterval) throws -> Data {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        var lastError: Error = URLError(.cannotConnectToHost)
        for attempt in 1...2 {
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
            req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            let sem = DispatchSemaphore(value: 0)
            var outData: Data?
            var outErr: Error?
            session.dataTask(with: req) { data, resp, err in
                if let err { outErr = err }
                else if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                    outErr = NSError(domain: "PackStoreHTTP", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
                } else { outData = data }
                sem.signal()
            }.resume()
            sem.wait()
            if let outData { return outData }
            if let outErr { lastError = outErr }
            if attempt < 2 { Thread.sleep(forTimeInterval: 0.4) }
        }
        throw lastError
    }

    private static func readManifest(at url: URL) -> PackManifest? {
        guard let raw = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PackManifest.self, from: raw)
    }

    private static func allFilesExist(_ root: URL, manifest: PackManifest) -> Bool {
        let fm = FileManager.default
        for rel in manifest.files.keys {
            guard isSafeRelPath(rel), containedFile(root: root, rel: rel, fm: fm) != nil else { return false }
        }
        return containedFile(root: root, rel: manifest.effectiveEntry, fm: fm) != nil
    }

    private static func verifyDirectory(_ root: URL, matches manifest: PackManifest) -> Bool {
        let fm = FileManager.default
        for (rel, item) in manifest.files {
            guard isSafeRelPath(rel),
                  let f = containedFile(root: root, rel: rel, fm: fm),
                  let data = try? Data(contentsOf: f),
                  data.count == item.size,
                  sha256Hex(data) == item.sha256.lowercased() else {
                return false
            }
        }
        return containedFile(root: root, rel: manifest.effectiveEntry, fm: fm) != nil
    }

    private static func containedFile(root: URL, rel: String, fm: FileManager) -> URL? {
        let stdRoot = root.standardizedFileURL.path
        let file = root.appendingPathComponent(rel).standardizedFileURL
        guard file.path.hasPrefix(stdRoot + "/"), fm.fileExists(atPath: file.path) else { return nil }
        return file
    }

    private static func isValidId(_ s: String) -> Bool {
        guard (4...80).contains(s.count) else { return false }
        return s.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-" }
    }

    private static func isSafeRelPath(_ p: String) -> Bool {
        guard !p.isEmpty, !p.hasPrefix("/"), !p.contains("\\"), !p.contains("\0") else { return false }
        return p.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    public static func canonicalPayload(for manifest: PackManifest) -> Data {
        var lines = [
            "chadao-pack-v2",
            "schema=\(manifest.schemaVersion)",
            "proto=\(manifest.effectiveProtocol)",
            "bundle=\(manifest.bundleId)",
            "entry=\(manifest.effectiveEntry)",
        ]
        for rel in manifest.files.keys.sorted() {
            if let item = manifest.files[rel] {
                lines.append("\(rel):\(item.size):\(item.sha256.lowercased())")
            }
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    public static func verifySignature(manifest: PackManifest, publicKeyPEM: String = defaultPublicKeyPEM) -> Bool {
        guard let sigRaw = manifest.signature?.trimmingCharacters(in: .whitespacesAndNewlines),
              !sigRaw.isEmpty,
              let sigData = Data(base64Encoded: sigRaw),
              let pubKey = try? P256.Signing.PublicKey(pemRepresentation: publicKeyPEM),
              let sig = try? P256.Signing.ECDSASignature(derRepresentation: sigData) else {
            return false
        }
        return pubKey.isValidSignature(sig, for: canonicalPayload(for: manifest))
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
