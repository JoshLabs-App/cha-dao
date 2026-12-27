import CryptoKit
import Foundation
import Testing
@testable import PackStoreCore

private final class MockPackServer {
    private let fm = FileManager.default
    let root: URL
    private let signingKey = P256.Signing.PrivateKey()
    var publicKeyPEM: String { signingKey.publicKey.pemRepresentation }

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("cd-mock-srv-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? fm.removeItem(at: root)
    }

    func writeBundle(
        subpath: String = "",
        bundleId: String,
        shellProtocolVersion: Int = 1,
        files: [String: String],
        manifestName: String = "pack-manifest.json",
        omitSignature: Bool = false,
        tamperSignature: Bool = false
    ) throws {
        let dir = subpath.isEmpty ? root : root.appendingPathComponent(subpath, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var map: [String: [String: Any]] = [:]
        var manifestFiles: [String: PackStoreCore.ManifestFile] = [:]
        for (rel, content) in files {
            let dest = dir.appendingPathComponent(rel)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = Data(content.utf8)
            try data.write(to: dest)
            let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            map[rel] = ["size": data.count, "sha256": sha]
            manifestFiles[rel] = PackStoreCore.ManifestFile(size: data.count, sha256: sha)
        }
        var manifest: [String: Any] = [
            "schemaVersion": 1,
            "shellProtocolVersion": shellProtocolVersion,
            "hostProtocol": shellProtocolVersion,
            "bundleId": bundleId,
            "builtAt": "2026-12-09T12:00:00Z",
            "entry": "index.html",
            "files": map,
        ]
        if !omitSignature {
            let doc = PackStoreCore.PackManifest(
                schemaVersion: 1,
                hostProtocol: shellProtocolVersion,
                shellProtocolVersion: shellProtocolVersion,
                bundleId: bundleId,
                builtAt: "2026-12-09T12:00:00Z",
                entry: "index.html",
                files: manifestFiles,
                signature: nil
            )
            let payload = PackStoreCore.canonicalPayload(for: doc)
            let sig = try signingKey.signature(for: payload)
            var b64 = sig.derRepresentation.base64EncodedString()
            if tamperSignature {
                b64 = String(b64.dropLast(4)) + "AAAA"
            }
            manifest["signature"] = b64
        }
        let mData = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted])
        try mData.write(to: dir.appendingPathComponent(manifestName))
    }
}

private func makeTempSuite() -> (root: URL, builtin: URL, suiteName: String, defaults: UserDefaults) {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("cd-pack-test-\(UUID().uuidString)", isDirectory: true)
    let storeRoot = base.appendingPathComponent("store", isDirectory: true)
    let builtinRoot = base.appendingPathComponent("builtin", isDirectory: true)
    try? FileManager.default.createDirectory(at: storeRoot, withIntermediateDirectories: true)
    try? FileManager.default.createDirectory(at: builtinRoot, withIntermediateDirectories: true)
    let suite = "cd.test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    return (storeRoot, builtinRoot, suite, defaults)
}

private func seedBuiltin(_ dir: URL, bundleId: String = "builtin_v1", files: [String: String]) throws {
    let fm = FileManager.default
    var map: [String: [String: Any]] = [:]
    for (rel, content) in files {
        let dst = dir.appendingPathComponent(rel)
        try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        let d = Data(content.utf8)
        try d.write(to: dst)
        let sha = SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
        map[rel] = ["size": d.count, "sha256": sha]
    }
    let manifest: [String: Any] = [
        "schemaVersion": 1,
        "shellProtocolVersion": 1,
        "bundleId": bundleId,
        "entry": "index.html",
        "files": map,
    ]
    let mData = try JSONSerialization.data(withJSONObject: manifest)
    try mData.write(to: dir.appendingPathComponent("pack-manifest.json"))
}

@Suite("PackStoreCore 不死壳状态机")
struct PackStoreCoreTests {
    @Test("1. 复用未变文件且运行期不删包，后台切包才晋升并保留 previous/")
    func incrementalReuseAndPreviousPreserved() throws {
        let srv = try MockPackServer()
        let env = makeTempSuite()
        defer {
            try? FileManager.default.removeItem(at: env.root.deletingLastPathComponent())
            env.defaults.removePersistentDomain(forName: env.suiteName)
        }

        try seedBuiltin(env.builtin, bundleId: "builtin_20261209", files: [
            "index.html": "<html>v0</html>",
            "assets/shared-12345678.js": "console.log('shared')",
            "shell-tabs.json": "{}",
        ])

        try srv.writeBundle(bundleId: "pack_20261209_a", files: [
            "index.html": "<html>v1</html>",
            "assets/shared-12345678.js": "console.log('shared')",
            "assets/chunkA-aaaaaaaa.js": "console.log('chunkA')",
            "shell-tabs.json": "{}",
        ])

        let store = PackStoreCore(
            storeRoot: env.root,
            builtinRoot: env.builtin,
            builtinFingerprintOverride: "1.0+1:builtin_20261209",
            baseURLs: [srv.root.absoluteString],
            defaults: env.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )

        let res1 = store.checkSync(manual: true)
        #expect((res1["readyToSwap"] as? Bool) == true)
        #expect((res1["reusedFiles"] as? Int) == 2)
        #expect((res1["downloadedFiles"] as? Int) == 2)
        // 运行期尚未切换，active 仍为 builtin
        #expect(store.currentBundleId == "builtin_20261209")
        #expect(store.hasPendingSwap() == true)

        let swap1 = store.commitPendingSwap()
        #expect((swap1["swapped"] as? Bool) == true)
        #expect(store.currentBundleId == "pack_20261209_a")
        #expect(store.needsBootHealthCheck() == true)
        #expect(store.markCurrentBundleHealthy() == true)

        // 切第 2 版后，previous/ 保留第 1 版的 chunkA 供在途懒分包兜底
        try srv.writeBundle(bundleId: "pack_20261209_b", files: [
            "index.html": "<html>v2</html>",
            "assets/shared-12345678.js": "console.log('shared')",
            "assets/chunkB-bbbbbbbb.js": "console.log('chunkB')",
            "shell-tabs.json": "{}",
        ])
        let res2 = store.checkSync(manual: true)
        #expect((res2["readyToSwap"] as? Bool) == true)
        let swap2 = store.commitPendingSwap()
        #expect((swap2["swapped"] as? Bool) == true)
        #expect(store.currentBundleId == "pack_20261209_b")

        let chunkA = store.resolveAppFile(urlPath: "/assets/chunkA-aaaaaaaa.js")
        #expect(chunkA != nil)
        let indexUrl = store.resolveAppFile(urlPath: "/index.html")
        #expect(try String(contentsOf: indexUrl!, encoding: .utf8) == "<html>v2</html>")
    }

    @Test("2. 高协议版本安全跳过不崩溃")
    func skipHigherProtocolVersion() throws {
        let srv = try MockPackServer()
        let env = makeTempSuite()
        defer {
            try? FileManager.default.removeItem(at: env.root.deletingLastPathComponent())
            env.defaults.removePersistentDomain(forName: env.suiteName)
        }

        try seedBuiltin(env.builtin, bundleId: "builtin_20261209", files: ["index.html": "<html>v0</html>", "shell-tabs.json": "{}"])
        try srv.writeBundle(bundleId: "pack_future_proto2", shellProtocolVersion: 99, files: [
            "index.html": "<html>v99</html>",
            "shell-tabs.json": "{}",
        ])

        let store = PackStoreCore(
            storeRoot: env.root,
            builtinRoot: env.builtin,
            builtinFingerprintOverride: "1.0+1:builtin",
            baseURLs: [srv.root.absoluteString],
            defaults: env.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )
        let res = store.checkSync(manual: true)
        #expect((res["hostUpgradeNeeded"] as? Bool) == true)
        #expect(store.hasPendingSwap() == false)
        #expect(store.currentBundleId == "builtin_20261209")
    }

    @Test("3. 看门狗超时 / 崩溃拉黑当前包并毫秒回滚至 previous/")
    func watchdogRollbackToPreviousAndQuarantine() throws {
        let srv = try MockPackServer()
        let env = makeTempSuite()
        defer {
            try? FileManager.default.removeItem(at: env.root.deletingLastPathComponent())
            env.defaults.removePersistentDomain(forName: env.suiteName)
        }

        try seedBuiltin(env.builtin, bundleId: "builtin_base", files: ["index.html": "<html>base</html>", "shell-tabs.json": "{}"])
        try srv.writeBundle(bundleId: "pack_good_v1", files: ["index.html": "<html>good1</html>", "shell-tabs.json": "{}"])

        let store = PackStoreCore(
            storeRoot: env.root,
            builtinRoot: env.builtin,
            builtinFingerprintOverride: "1.0+1:fp",
            baseURLs: [srv.root.absoluteString],
            defaults: env.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )
        _ = store.checkSync(manual: true)
        _ = store.commitPendingSwap()
        #expect(store.markCurrentBundleHealthy() == true)

        try srv.writeBundle(bundleId: "pack_bad_v2", files: ["index.html": "<html>bad2</html>", "shell-tabs.json": "{}"])
        _ = store.checkSync(manual: true)
        _ = store.commitPendingSwap()
        #expect(store.currentBundleId == "pack_bad_v2")
        #expect(store.needsBootHealthCheck() == true)

        let rolled = store.rollbackUnhealthyActiveBundle(reason: "boot_watchdog_timeout_6s")
        #expect(rolled == true)
        #expect(store.currentBundleId == "pack_good_v1")
        #expect(store.quarantinedBundleIds().contains("pack_bad_v2"))

        // 二次检查同一坏包应被黑名单跳过
        let recheck = store.checkSync(manual: true)
        #expect((recheck["quarantinedSkip"] as? Bool) == true)
        #expect(store.hasPendingSwap() == false)
    }

    @Test("4. 原生壳重装自动淘汰旧沙盒并清空旧黑名单")
    func reinstallEvictsOldSandboxAndQuarantine() throws {
        let srv = try MockPackServer()
        let env = makeTempSuite()
        defer {
            try? FileManager.default.removeItem(at: env.root.deletingLastPathComponent())
            env.defaults.removePersistentDomain(forName: env.suiteName)
        }

        try seedBuiltin(env.builtin, bundleId: "builtin_v1", files: ["index.html": "<html>b1</html>", "shell-tabs.json": "{}"])
        try srv.writeBundle(bundleId: "pack_hot_v1", files: ["index.html": "<html>h1</html>", "shell-tabs.json": "{}"])

        let store1 = PackStoreCore(
            storeRoot: env.root,
            builtinRoot: env.builtin,
            builtinFingerprintOverride: "1.0+1:builtin_v1",
            baseURLs: [srv.root.absoluteString],
            defaults: env.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )
        _ = store1.checkSync(manual: true)
        _ = store1.commitPendingSwap()
        _ = store1.rollbackUnhealthyActiveBundle(reason: "test", force: true)
        #expect(store1.quarantinedBundleIds().contains("pack_hot_v1"))

        try seedBuiltin(env.builtin, bundleId: "builtin_v2", files: ["index.html": "<html>b2</html>", "shell-tabs.json": "{}"])
        let store2 = PackStoreCore(
            storeRoot: env.root,
            builtinRoot: env.builtin,
            builtinFingerprintOverride: "1.1+2:builtin_v2",
            baseURLs: [srv.root.absoluteString],
            defaults: env.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )
        #expect(store2.currentBundleId == "builtin_v2")
        #expect(store2.quarantinedBundleIds().isEmpty)
    }

    @Test("5. preview / stable 两阶段灰度通道切换与多域名容灾")
    func previewChannelAndMultiDomainFailover() throws {
        let srv = try MockPackServer()
        let env = makeTempSuite()
        defer {
            try? FileManager.default.removeItem(at: env.root.deletingLastPathComponent())
            env.defaults.removePersistentDomain(forName: env.suiteName)
        }

        try seedBuiltin(env.builtin, bundleId: "builtin_v1", files: ["index.html": "<html>b1</html>", "shell-tabs.json": "{}"])
        try srv.writeBundle(subpath: "ok", bundleId: "pack_preview_99", files: ["index.html": "<html>preview</html>", "shell-tabs.json": "{}"], manifestName: "pack-manifest-preview.json")

        let deadBase = env.root.appendingPathComponent("dead-domain", isDirectory: true).absoluteString
        let okBase = srv.root.appendingPathComponent("ok", isDirectory: true).absoluteString

        let store = PackStoreCore(
            storeRoot: env.root,
            builtinRoot: env.builtin,
            builtinFingerprintOverride: "1.0+1:fp",
            baseURLs: [deadBase, okBase],
            defaults: env.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )
        #expect(store.setChannel("preview") == "preview")
        let res = store.checkSync(manual: true)
        #expect((res["readyToSwap"] as? Bool) == true)
        #expect((res["pendingBundleId"] as? String) == "pack_preview_99")
    }

    @Test("6. 连续 2 次冷启动未上报 healthy 即触发崩溃循环熔断回滚并包含 Pages 三源")
    func coldBootCrashLoopCircuitBreakerAndProdBases() throws {
        #expect(PackStoreCore.prodBases.contains("https://chadao-4fi.pages.dev/v2/pack/"))
        #expect(!PackStoreCore.prodBases.contains("https://cd.askbible.me/web/"))

        let srv = try MockPackServer()
        let env = makeTempSuite()
        defer {
            try? FileManager.default.removeItem(at: env.root.deletingLastPathComponent())
            env.defaults.removePersistentDomain(forName: env.suiteName)
        }

        try seedBuiltin(env.builtin, bundleId: "builtin_base", files: ["index.html": "<html>base</html>", "shell-tabs.json": "{}"])
        try srv.writeBundle(bundleId: "pack_crash_loop_v2", files: ["index.html": "<html>loop</html>", "shell-tabs.json": "{}"])

        let s0 = PackStoreCore(
            storeRoot: env.root,
            builtinRoot: env.builtin,
            builtinFingerprintOverride: "1.0+1:fp",
            baseURLs: [srv.root.absoluteString],
            defaults: env.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )
        _ = s0.checkSync(manual: true)
        _ = s0.commitPendingSwap()
        #expect(s0.currentBundleId == "pack_crash_loop_v2")
        #expect(s0.needsBootHealthCheck() == true)

        // 第 1 次冷启动未上报 healthy 仍允许尝试一次
        let s1 = PackStoreCore(
            storeRoot: env.root,
            builtinRoot: env.builtin,
            builtinFingerprintOverride: "1.0+1:fp",
            baseURLs: [srv.root.absoluteString],
            defaults: env.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )
        #expect(s1.currentBundleId == "pack_crash_loop_v2")

        // 第 2 次冷启动仍未上报 healthy，直接触发 cold_boot_crash_loop_2x 熔断回滚与拉黑
        let s2 = PackStoreCore(
            storeRoot: env.root,
            builtinRoot: env.builtin,
            builtinFingerprintOverride: "1.0+1:fp",
            baseURLs: [srv.root.absoluteString],
            defaults: env.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )
        #expect(s2.currentBundleId == "builtin_base")
        #expect(s2.quarantinedBundleIds().contains("pack_crash_loop_v2"))
    }

    @Test("7. 缺少或被篡改 ECDSA P-256 签名的热更清单必须被彻底拒收")
    func rejectInvalidOrMissingSignature() throws {
        #expect(PackStoreCore.prodBases.contains("https://chadao-4fi.pages.dev/v2-static/pack/"))

        let srv = try MockPackServer()
        let env = makeTempSuite()
        defer {
            try? FileManager.default.removeItem(at: env.root.deletingLastPathComponent())
            env.defaults.removePersistentDomain(forName: env.suiteName)
        }

        try seedBuiltin(env.builtin, bundleId: "builtin_base", files: ["index.html": "<html>base</html>", "shell-tabs.json": "{}"])

        try srv.writeBundle(bundleId: "pack_unsigned", files: ["index.html": "<html>bad</html>", "shell-tabs.json": "{}"], omitSignature: true)
        let store = PackStoreCore(
            storeRoot: env.root,
            builtinRoot: env.builtin,
            builtinFingerprintOverride: "1.0+1:fp",
            baseURLs: [srv.root.absoluteString],
            defaults: env.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )
        let r1 = store.checkSync(manual: true)
        #expect((r1["error"] as? String)?.isEmpty == false)
        #expect(store.hasPendingSwap() == false)
        #expect(store.currentBundleId == "builtin_base")

        try srv.writeBundle(bundleId: "pack_tampered", files: ["index.html": "<html>tampered</html>", "shell-tabs.json": "{}"], tamperSignature: true)
        let r2 = store.checkSync(manual: true)
        #expect((r2["error"] as? String)?.isEmpty == false)
        #expect(store.hasPendingSwap() == false)
        #expect(store.currentBundleId == "builtin_base")
    }

    @Test("8. 首源坏签名或坏文件字节时无缝切换备用源，全失败不锁 30 分钟冷却")
    func failoverWhenPrimaryHasInvalidSignatureOrCorruptedFile() throws {
        let srv = try MockPackServer()
        let env = makeTempSuite()
        defer {
            try? FileManager.default.removeItem(at: env.root.deletingLastPathComponent())
            env.defaults.removePersistentDomain(forName: env.suiteName)
        }

        try seedBuiltin(env.builtin, bundleId: "builtin_base", files: ["index.html": "<html>base</html>", "shell-tabs.json": "{}"])

        // 场景 A：源1 签名被篡改，源2 完好 -> 必须无缝切换源2 并成功 staged
        try srv.writeBundle(subpath: "bad_sig", bundleId: "pack_failover_v2", files: [
            "index.html": "<html>good</html>",
            "assets/app-12345678.js": "console.log('ok')",
            "shell-tabs.json": "{}",
        ], tamperSignature: true)
        try srv.writeBundle(subpath: "good", bundleId: "pack_failover_v2", files: [
            "index.html": "<html>good</html>",
            "assets/app-12345678.js": "console.log('ok')",
            "shell-tabs.json": "{}",
        ])

        let badSigBase = srv.root.appendingPathComponent("bad_sig", isDirectory: true).absoluteString
        let goodBase = srv.root.appendingPathComponent("good", isDirectory: true).absoluteString
        let storeA = PackStoreCore(
            storeRoot: env.root,
            builtinRoot: env.builtin,
            builtinFingerprintOverride: "1.0+1:fp",
            baseURLs: [badSigBase, goodBase],
            defaults: env.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )
        let resA = storeA.checkSync(manual: true)
        #expect((resA["readyToSwap"] as? Bool) == true)
        #expect((resA["pendingBundleId"] as? String) == "pack_failover_v2")

        // 场景 B：源1 清单与签名合法，但 js 文件内容在边缘被损坏，源2 文件完好 -> 必须切换源2 下载校验通过
        try srv.writeBundle(subpath: "corrupt_file", bundleId: "pack_failover_v3", files: [
            "index.html": "<html>v3</html>",
            "assets/app-99999999.js": "console.log('real-v3')",
            "shell-tabs.json": "{}",
        ])
        let corruptTarget = srv.root.appendingPathComponent("corrupt_file/assets/app-99999999.js")
        try Data("TRUNCATED".utf8).write(to: corruptTarget)
        try srv.writeBundle(subpath: "good", bundleId: "pack_failover_v3", files: [
            "index.html": "<html>v3</html>",
            "assets/app-99999999.js": "console.log('real-v3')",
            "shell-tabs.json": "{}",
        ])
        let corruptBase = srv.root.appendingPathComponent("corrupt_file", isDirectory: true).absoluteString
        let storeB = PackStoreCore(
            storeRoot: env.root,
            builtinRoot: env.builtin,
            builtinFingerprintOverride: "1.0+1:fp",
            baseURLs: [corruptBase, goodBase],
            defaults: env.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )
        let resB = storeB.checkSync(manual: true)
        #expect((resB["readyToSwap"] as? Bool) == true)
        #expect((resB["pendingBundleId"] as? String) == "pack_failover_v3")

        // 场景 C：全源失败后，紧接着调用 manual=false 不应被 30 分钟冷却锁死
        let envC = makeTempSuite()
        defer {
            try? FileManager.default.removeItem(at: envC.root.deletingLastPathComponent())
            envC.defaults.removePersistentDomain(forName: envC.suiteName)
        }
        try seedBuiltin(envC.builtin, bundleId: "builtin_c", files: ["index.html": "<html>c</html>", "shell-tabs.json": "{}"])
        let deadBase = srv.root.appendingPathComponent("not_found_yet", isDirectory: true).absoluteString
        let storeC = PackStoreCore(
            storeRoot: envC.root,
            builtinRoot: envC.builtin,
            builtinFingerprintOverride: "1.0+1:fp",
            baseURLs: [deadBase],
            defaults: envC.defaults,
            publicKeyPEM: srv.publicKeyPEM
        )
        let failRes = storeC.checkSync(manual: false)
        #expect((failRes["error"] as? String)?.isEmpty == false)
        try srv.writeBundle(subpath: "not_found_yet", bundleId: "pack_recovered", files: [
            "index.html": "<html>recovered</html>",
            "shell-tabs.json": "{}",
        ])
        let recoverRes = storeC.checkSync(manual: false)
        #expect((recoverRes["readyToSwap"] as? Bool) == true)
        #expect((recoverRes["pendingBundleId"] as? String) == "pack_recovered")
    }
}
