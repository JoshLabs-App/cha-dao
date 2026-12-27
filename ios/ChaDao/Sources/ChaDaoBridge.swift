// 用途：iOS 轻壳与 Web 内核双向桥接（window.ChaDaoBridge <-> WKScriptMessageHandler "chadaoBridge"，严格对齐 19 方法 + 5 事件）。
import Foundation
import UIKit
import UserNotifications
import WebKit

@MainActor
final class ChaDaoBridge: NSObject, WKScriptMessageHandler {
    static let handlerName = "chadaoBridge"

    weak var webView: WKWebView?
    weak var shellState: ChaDaoShellState?
    var onBootHealthy: (() -> Void)?
    var onBootFailed: ((String) -> Void)?
    var onReloadWebView: (() -> Void)?

    private var account: AccountStore?
    private var speechTicker: Timer?
    private var lastSpeechSnapshot: String = ""

    private struct LocalBookText: Decodable { let chapters: [[String]] }
    private struct LocalBooksFile: Decodable { let books: [BookInfo] }
    private lazy var cachedBooks: [BookInfo] = {
        let url = Content.url("cuv/_books.json")
        guard let data = try? Data(contentsOf: url),
              let parsed = try? JSONDecoder().decode(LocalBooksFile.self, from: data) else { return [] }
        return parsed.books
    }()

    init(account: AccountStore?) {
        self.account = account
        super.init()
    }

    deinit {
        speechTicker?.invalidate()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let id = body["id"] as? String,
              let method = body["method"] as? String else { return }
        let payload = (body["payload"] as? [String: Any]) ?? [:]
        Task { @MainActor [weak self] in
            await self?.dispatch(id: id, method: method, payload: payload)
        }
    }

    private func dispatch(id: String, method: String, payload: [String: Any]) async {
        switch method {
        case "content.listPacks":
            resolve(id: id, ok: true, object: listContentPacks())
        case "content.downloadPack":
            let packId = (payload["id"] as? String) ?? ""
            let downloadUrl = (payload["downloadUrl"] as? String) ?? ""
            let name = (payload["name"] as? String) ?? packId
            let result = await downloadContentPack(id: packId, downloadUrl: downloadUrl, name: name)
            resolve(id: id, ok: (result["ok"] as? Bool) ?? false, object: result)
        case "content.removePack":
            let remId = ((payload["id"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard remId == "__all__" || remId.range(of: "^[A-Za-z0-9._-]{1,64}$", options: .regularExpression) != nil else {
                resolve(id: id, ok: false, object: ["ok": false, "error": "invalid_pack_id"])
                return
            }
            let remOk = await Content.shared.removeById(remId)
            PackStore.shared.invalidateContentCaches()
            resolve(id: id, ok: remOk, object: ["ok": remOk, "id": remId])
        case "speech.intent":
            resolve(id: id, ok: true, object: handleSpeechIntent(payload))
        case "shell.setTab":
            let tab = (payload["tab"] as? String) ?? "home"
            shellState?.activeTab = tab
            resolve(id: id, ok: true, object: ["ok": true, "tab": tab])
        case "shell.setTheme":
            let mode = (payload["mode"] as? String) ?? "system"
            applyTheme(mode: mode)
            resolve(id: id, ok: true, object: ["ok": true, "mode": mode])
        case "shell.haptic":
            triggerHaptic(style: (payload["style"] as? String) ?? "light")
            resolve(id: id, ok: true, object: ["ok": true])
        case "pack.status":
            resolve(id: id, ok: true, object: PackStore.shared.statusDict())
        case "pack.checkNow":
            PackStore.shared.checkNow(manual: (payload["manual"] as? Bool) ?? true) { [weak self] st in
                if let pending = st["pendingBundleId"] as? String, !pending.isEmpty {
                    self?.emit(event: "pack.readyToSwap", object: ["bundleId": pending])
                }
                self?.resolve(id: id, ok: true, object: st)
            }
        case "pack.commitSwap":
            let res = PackStore.shared.commitPendingSwap()
            if (res["swapped"] as? Bool) == true {
                if let onReloadWebView {
                    onReloadWebView()
                } else if let webView {
                    webView.load(URLRequest(url: PackStore.shared.initialURL))
                }
            }
            resolve(id: id, ok: (res["ok"] as? Bool) ?? false, object: res)
        case "pack.bootHealthy":
            onBootHealthy?()
            _ = PackStore.shared.markCurrentBundleHealthy()
            resolve(id: id, ok: true, object: ["ok": true, "bundleId": PackStore.shared.currentBundleId])
        case "pack.bootFailed":
            let reason = (payload["reason"] as? String) ?? "kernel_reported_failure"
            onBootFailed?(reason)
            resolve(id: id, ok: true, object: ["ok": true, "rolledBack": true])
        case "pack.setChannel":
            let ch = PackStore.shared.setChannel((payload["channel"] as? String) ?? "stable")
            resolve(id: id, ok: true, object: ["ok": true, "channel": ch])
        case "pack.clearCache":
            let cacheTypes: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
            await WKWebsiteDataStore.default().removeData(ofTypes: cacheTypes, modifiedSince: .distantPast)
            resolve(id: id, ok: true, object: ["ok": true])
        case "auth.signIn":
            let provider = (payload["provider"] as? String) ?? "email"
            let res = await handleSignIn(provider: provider, payload: payload)
            resolve(id: id, ok: true, object: res)
        case "auth.getSession":
            resolve(id: id, ok: true, object: currentSessionDict())
        case "auth.setSession":
            let ok = applyExternalSession(payload)
            resolve(id: id, ok: ok, object: ok ? currentSessionDict() : ["ok": false, "error": "invalid_session"])
        case "auth.signOut":
            account?.signOut()
            resolve(id: id, ok: true, object: ["ok": true, "signedIn": false])
        case "sys.setReminder":
            let res = await handleSetReminder(payload)
            resolve(id: id, ok: true, object: res)
        case "sys.shareImage":
            let ok = shareImageOrText(payload)
            resolve(id: id, ok: ok, object: ["ok": ok])
        case "sys.importLegacyData":
            resolve(id: id, ok: true, object: LegacyDataMigrator.importPayload())
        case "storage.get":
            resolve(id: id, ok: true, object: handleStorageGet(payload))
        case "storage.set":
            let stRes = handleStorageSet(payload)
            resolve(id: id, ok: (stRes["ok"] as? Bool) ?? false, object: stRes)
        case "sys.clipboard":
            let cbRes = handleClipboard(payload)
            resolve(id: id, ok: (cbRes["ok"] as? Bool) ?? false, object: cbRes)
        case "sys.openSettings":
            if let settingsUrl = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(settingsUrl, options: [:], completionHandler: nil)
                resolve(id: id, ok: true, object: ["ok": true])
            } else {
                resolve(id: id, ok: false, object: ["ok": false, "error": "settings_unavailable"])
            }
        case "shell.exitApp":
            resolve(id: id, ok: true, object: ["ok": true])
        case "shell.openExternal":
            let raw = ((payload["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let low = raw.lowercased()
            if (low.hasPrefix("https://") || low.hasPrefix("http://") || low.hasPrefix("mailto:") || low.hasPrefix("tel:")),
               let url = URL(string: raw) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                resolve(id: id, ok: true, object: ["ok": true])
            } else {
                resolve(id: id, ok: false, object: ["ok": false, "error": "invalid_external_url"])
            }
        default:
            resolve(id: id, ok: false, object: ["error": "Unsupported method: \(method)"])
        }
    }

    // MARK: - Native JS Callbacks & Events

    func resolve(id: String, ok: Bool, object: Any) {
        let jsonStr = Self.jsonString(from: object) ?? "{}"
        let idLit = Self.jsStringLiteral(id)
        let jsonLit = Self.jsStringLiteral(jsonStr)
        let js = "window.__chadaoNativeResolve && window.__chadaoNativeResolve(\(idLit), \(ok ? "true" : "false"), \(jsonLit));"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    func emit(event: String, object: Any) {
        let eventLit = Self.jsStringLiteral(event)
        let jsonStr = Self.jsonString(from: object) ?? "{}"
        let js = "window.__chadaoEmit && window.__chadaoEmit(\(eventLit), \(jsonStr));"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    func emitTabSelected(_ tab: String) {
        emit(event: "shell.tabSelected", object: ["tab": tab])
    }

    func emitBackPressed() {
        emit(event: "shell.backPressed", object: [:])
    }

    func emitOpenRoute(_ route: String) {
        emit(event: "shell.openRoute", object: ["route": route])
    }

    // MARK: - Content

    private func listContentPacks() -> [String: Any] {
        var packs: [[String: Any]] = BibleCatalog.all.map { v in
            let installed: Bool
            if v.isBundled { installed = true }
            else if let p = v.path { installed = FileManager.default.fileExists(atPath: Content.url("\(p)/JHN.json").path) }
            else { installed = false }
            return [
                "id": v.id,
                "name": v.name,
                "lang": v.lang,
                "detail": v.detail,
                "online": v.online,
                "installed": installed,
            ]
        }
        if packs.isEmpty {
            packs = [
                ["id": "cuv", "name": "和合本（简体）", "installed": true],
                ["id": "web", "name": "World English Bible", "installed": true],
            ]
        }
        let remote = Content.shared.available.map { p -> [String: Any] in
            [
                "id": p.id,
                "name": p.name,
                "detail": p.detail,
                "bytes": p.bytes,
                "installed": Content.shared.isInstalled(p),
                "needsUpdate": Content.shared.needsUpdate(p),
            ]
        }
        return ["packs": packs, "downloadable": remote]
    }

    private static let allowedDownloadHosts: Set<String> = [
        "chadao-media.askbible.me",
        "cd.askbible.me",
        "chadao-4fi.pages.dev",
    ]

    private func downloadContentPack(id: String, downloadUrl: String, name: String) async -> [String: Any] {
        let cleanId = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanId.range(of: "^[A-Za-z0-9._-]{1,64}$", options: .regularExpression) != nil else {
            return ["ok": false, "id": id, "error": "invalid_pack_id"]
        }
        if !downloadUrl.isEmpty {
            guard downloadUrl.lowercased().hasPrefix("https://"),
                  let parsedUrl = URL(string: downloadUrl),
                  let host = parsedUrl.host?.lowercased(),
                  Self.allowedDownloadHosts.contains(host) else {
                return ["ok": false, "id": cleanId, "error": "untrusted_download_host"]
            }
            let direct = PackInfo(id: cleanId, name: name.isEmpty ? cleanId : name, url: downloadUrl)
            await Content.shared.install(direct)
            if let err = Content.shared.error {
                return ["ok": false, "id": cleanId, "error": err]
            }
            PackStore.shared.invalidateContentCaches()
            return ["ok": true, "id": cleanId]
        }

        if Content.shared.available.isEmpty {
            await Content.shared.refresh()
        }
        guard let target = Content.shared.available.first(where: { $0.id == cleanId }) else {
            return ["ok": false, "id": cleanId, "error": "pack_not_found"]
        }
        await Content.shared.install(target)
        if let err = Content.shared.error {
            return ["ok": false, "id": cleanId, "error": err]
        }
        PackStore.shared.invalidateContentCaches()
        return ["ok": true, "id": cleanId]
    }

    // MARK: - Speech

    private func handleSpeechIntent(_ payload: [String: Any]) -> [String: Any] {
        let action = (payload["action"] as? String) ?? "play"
        let reader = Reader.shared
        if let rate = payload["rate"] as? Double, rate > 0 {
            reader.speed = rate
        }

        switch action {
        case "stop":
            reader.stop()
            stopSpeechTicker()
            emitSpeechSnapshot()
        case "pause":
            reader.pause()
            emitSpeechSnapshot()
        case "resume":
            reader.resume()
            startSpeechTicker()
            emitSpeechSnapshot()
        case "toggle":
            reader.toggle()
            emitSpeechSnapshot()
        case "seek":
            let sec = (payload["seekSec"] as? Double) ?? Double(payload["seekSec"] as? Int ?? 0)
            reader.seek(to: sec)
            emitSpeechSnapshot()
        default:
            if let urlStr = (payload["url"] as? String) ?? (payload["audioUrl"] as? String),
               urlStr.lowercased().hasPrefix("https://"),
               let audioUrl = URL(string: urlStr) {
                reader.startExternalAudio(
                    url: audioUrl,
                    title: payload["title"] as? String,
                    book: payload["book"] as? String,
                    chapter: payload["chapter"] as? Int
                )
                if let sec = (payload["seekSec"] as? Double) ?? (payload["seekSec"] as? Int).map(Double.init), sec > 0 {
                    reader.seek(to: sec)
                }
                startSpeechTicker()
                emitSpeechSnapshot()
                break
            }
            let bookId = (payload["book"] as? String) ?? "GEN"
            let chapter = max(1, (payload["chapter"] as? Int) ?? 1)
            let book = cachedBooks.first { $0.id == bookId || $0.name == bookId }
                ?? BookInfo(id: bookId, name: bookId, chapters: max(chapter, 1), group: "", testament: "")
            let zhVerses = loadVerses(path: "cuv", bookId: book.id, chapter: chapter)
            let enVerses = loadVerses(path: "web", bookId: book.id, chapter: chapter)
            let fallbackText = (payload["text"] as? String).map { [$0] } ?? []
            reader.start(
                book: book,
                chapter: chapter,
                verses: zhVerses.isEmpty ? fallbackText : zhVerses,
                en: enVerses,
                mode: zhVerses.isEmpty && !enVerses.isEmpty ? .en : .zh
            )
            startSpeechTicker()
            emitSpeechSnapshot()
        }
        return ["ok": true, "playing": reader.playing, "paused": reader.paused]
    }

    private func loadVerses(path: String, bookId: String, chapter: Int) -> [String] {
        let url = Content.url("\(path)/\(bookId).json")
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(LocalBookText.self, from: data),
              chapter - 1 < decoded.chapters.count else { return [] }
        return decoded.chapters[chapter - 1]
    }

    private func startSpeechTicker() {
        speechTicker?.invalidate()
        speechTicker = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.emitSpeechSnapshot()
                if !Reader.shared.playing {
                    self.stopSpeechTicker()
                }
            }
        }
    }

    private func stopSpeechTicker() {
        speechTicker?.invalidate()
        speechTicker = nil
    }

    private func emitSpeechSnapshot() {
        let r = Reader.shared
        var snap: [String: Any] = [
            "playing": r.playing && !r.paused,
            "paused": r.paused,
            "chapter": r.chapter,
            "rate": r.speed,
        ]
        if let b = r.bookId { snap["book"] = b }
        if let v = r.verse { snap["verse"] = v }
        if r.durationSec > 0 || r.positionSec > 0 {
            snap["positionSec"] = r.positionSec
            snap["durationSec"] = r.durationSec
        }
        let key = "\(r.playing)-\(r.paused)-\(r.bookId ?? "")-\(r.chapter)-\(r.verse ?? 0)-\(r.speed)-\(Int(r.positionSec))"
        guard key != lastSpeechSnapshot else { return }
        lastSpeechSnapshot = key
        emit(event: "speech.state", object: snap)
    }

    // MARK: - Shell, Auth & System

    private func applyTheme(mode: String) {
        let raw: Int
        switch mode.lowercased() {
        case "light": raw = Appearance.light.rawValue
        case "dark": raw = Appearance.dark.rawValue
        default: raw = Appearance.system.rawValue
        }
        UserDefaults.standard.set(raw, forKey: "appearance")
    }

    private func triggerHaptic(style: String) {
        switch style.lowercased() {
        case "success":
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case "warning":
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case "error":
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        case "selection":
            UISelectionFeedbackGenerator().selectionChanged()
        case "heavy":
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        case "medium":
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case "soft":
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        case "rigid":
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        default:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func currentSessionDict() -> [String: Any] {
        guard let account, let u = account.user else {
            return ["signedIn": false]
        }
        return [
            "signedIn": true,
            "token": account.sessionToken ?? "",
            "user": [
                "id": u.id,
                "email": u.email,
                "name": u.name,
                "locale": u.locale ?? Lang.code,
            ],
        ]
    }

    private func applyExternalSession(_ payload: [String: Any]) -> Bool {
        guard let account,
              let token = payload["token"] as? String, !token.isEmpty,
              let userDict = payload["user"] as? [String: Any],
              let uid = userDict["id"] as? String, !uid.isEmpty,
              let email = userDict["email"] as? String, !email.isEmpty else {
            return false
        }
        let name = (userDict["name"] as? String) ?? email.components(separatedBy: "@").first ?? email
        let locale = (userDict["locale"] as? String) ?? Lang.code
        let expiresAt = payload["expiresAt"] as? String
        account.applyExternalSession(token: token, expiresAt: expiresAt, userId: uid, email: email, name: name, locale: locale)
        return true
    }

    private func handleSignIn(provider: String, payload: [String: Any]) async -> [String: Any] {
        guard let account else { return ["signedIn": false, "error": "account_unavailable"] }
        let locale = (payload["locale"] as? String) ?? Lang.code
        switch provider.lowercased() {
        case "email":
            let email = (payload["email"] as? String) ?? ""
            let code = (payload["code"] as? String) ?? ""
            let pendingId = (payload["pendingId"] as? String) ?? ""
            if !code.isEmpty {
                if let err = await account.signInWithCode(email: email, code: code, locale: locale) { return ["signedIn": false, "error": err] }
                return currentSessionDict()
            }
            if !pendingId.isEmpty {
                switch await account.pollEmailLink(pendingId: pendingId, locale: locale) {
                case .done: return currentSessionDict()
                case .pending: return ["signedIn": false, "pending": true]
                case .expired: return ["signedIn": false, "expired": true, "error": tr("确认链接已失效，请输入验证码或重发")]
                }
            }
            guard email.contains("@") else { return ["signedIn": false, "error": "missing_email"] }
            switch await account.sendCode(email: email, locale: locale) {
            case .sent(let pid, let pick):
                var o: [String: Any] = ["signedIn": false, "sent": true]
                if let pid { o["pendingId"] = pid }
                if let pick { o["pick"] = pick }
                return o
            case .failed(let m): return ["signedIn": false, "error": m]
            }
        default:
            return ["signedIn": false, "error": "unsupported_provider", "code": "email_only"]
        }
    }

    private func handleSetReminder(_ payload: [String: Any]) async -> [String: Any] {
        let granted = await PlanNotify.ask()
        guard granted else { return ["ok": false, "granted": false] }
        if let rawPlans = payload["plans"],
           let data = try? JSONSerialization.data(withJSONObject: rawPlans),
           let plans = try? JSONDecoder().decode([StudyPlan].self, from: data) {
            PlanNotify.refresh(plans)
            return ["ok": true, "granted": true, "count": plans.count]
        }
        if let items = payload["notifications"] as? [[String: Any]] {
            let center = UNUserNotificationCenter.current()
            let pending = await center.pendingNotificationRequests()
            let staleWebIds = pending.map(\.identifier).filter { $0.hasPrefix("cd-web-") }
            if !staleWebIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: staleWebIds)
            }
            for item in items {
                guard let nid = item["id"] as? String,
                      let title = item["title"] as? String,
                      let body = item["body"] as? String,
                      let tsMs = item["timestampMs"] as? Double else { continue }
                let date = Date(timeIntervalSince1970: tsMs / 1000.0)
                guard date > Date() else { continue }
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
                if let route = item["route"] as? String, ChaDaoDeepLinkCenter.isSafeRoute(route) {
                    content.userInfo = ["route": route]
                }
                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                let req = UNNotificationRequest(identifier: "cd-web-\(nid)", content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
                try? await center.add(req)
            }
        }
        return ["ok": true, "granted": true]
    }

    private func shareImageOrText(_ payload: [String: Any]) -> Bool {
        var items: [Any] = []
        let rawName = (payload["fileName"] as? String) ?? ""
        let safeName = rawName.components(separatedBy: "/").last?
            .replacingOccurrences(of: "[^A-Za-z0-9._\\u{4e00}-\\u{9fa5}-]", with: "_", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let mimeType = ((payload["mimeType"] as? String) ?? "").lowercased()

        if let dataUrl = payload["dataUrl"] as? String, !dataUrl.isEmpty {
            let comma = dataUrl.firstIndex(of: ",")
            let b64Str = comma.map { String(dataUrl[dataUrl.index(after: $0)...]) } ?? dataUrl
            if let rawData = Data(base64Encoded: b64Str, options: .ignoreUnknownCharacters) {
                if (mimeType.isEmpty || mimeType.hasPrefix("image/")), let image = UIImage(data: rawData), safeName.isEmpty {
                    items.append(image)
                } else {
                    let name = safeName.isEmpty ? "chadao-share.bin" : safeName
                    if let fileUrl = writeShareTempFile(name: name, data: rawData) { items.append(fileUrl) }
                }
            }
        } else if let b64 = payload["base64"] as? String, !b64.isEmpty,
                  let rawData = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) {
            let name = safeName.isEmpty ? "chadao-share.bin" : safeName
            if let fileUrl = writeShareTempFile(name: name, data: rawData) { items.append(fileUrl) }
        } else if let fileContent = payload["fileContent"] as? String, !fileContent.isEmpty {
            let name = safeName.isEmpty ? "chadao-export.txt" : safeName
            if let fileUrl = writeShareTempFile(name: name, data: Data(fileContent.utf8)) { items.append(fileUrl) }
        }

        if let text = payload["text"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.append(text)
        }
        guard !items.isEmpty, let top = topController else { return false }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        vc.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        top.present(vc, animated: true)
        return true
    }

    private func writeShareTempFile(name: String, data: Data) -> URL? {
        let dir = FileManager.default.temporaryDirectory.appending(path: "chadao-share", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appending(path: name)
        guard (try? data.write(to: target, options: .atomic)) != nil else { return nil }
        return target
    }

    private static func isValidStorageKey(_ key: String) -> Bool {
        key.range(of: "^[A-Za-z0-9._-]{1,64}$", options: .regularExpression) != nil
    }

    private func handleStorageGet(_ payload: [String: Any]) -> [String: Any] {
        let key = ((payload["key"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidStorageKey(key) else {
            return ["ok": false, "error": "invalid_storage_key"]
        }
        let file = URL.documentsDirectory.appending(path: "chadao-kv/\(key).json")
        guard FileManager.default.fileExists(atPath: file.path),
              let text = try? String(contentsOf: file, encoding: .utf8) else {
            return ["ok": true, "value": NSNull()]
        }
        return ["ok": true, "value": text]
    }

    private func handleStorageSet(_ payload: [String: Any]) -> [String: Any] {
        let key = ((payload["key"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidStorageKey(key) else {
            return ["ok": false, "error": "invalid_storage_key"]
        }
        let dir = URL.documentsDirectory.appending(path: "chadao-kv", directoryHint: .isDirectory)
        let file = dir.appending(path: "\(key).json")
        let fm = FileManager.default
        let rawVal = payload["value"]
        if rawVal == nil || rawVal is NSNull {
            try? fm.removeItem(at: file)
            return ["ok": true]
        }
        let serialized: String
        if let s = rawVal as? String {
            serialized = s
        } else if let json = Self.jsonString(from: rawVal as Any) {
            serialized = json
        } else {
            return ["ok": false, "error": "invalid_storage_value"]
        }
        guard serialized.utf8.count <= 20 * 1024 * 1024 else {
            return ["ok": false, "error": "storage_limit_exceeded"]
        }
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(serialized.utf8).write(to: file, options: .atomic)
            return ["ok": true]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    private func handleClipboard(_ payload: [String: Any]) -> [String: Any] {
        let action = ((payload["action"] as? String) ?? "write").lowercased()
        if action == "read" {
            return ["ok": true, "text": UIPasteboard.general.string ?? ""]
        }
        let text = (payload["text"] as? String) ?? ""
        UIPasteboard.general.string = text
        return ["ok": true]
    }

    private var topController: UIViewController? {
        var vc = webView?.window?.rootViewController
        while let presented = vc?.presentedViewController { vc = presented }
        return vc
    }

    private static func jsonString(from object: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func jsStringLiteral(_ s: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [s]),
              let arr = String(data: data, encoding: .utf8),
              arr.count >= 2 else { return "\"\"" }
        return String(arr.dropFirst().dropLast())
    }
}
