// 用途：iOS A1 零业务 UI 终极不死壳容器（全屏单容器 WKWebView + 6s 看门狗 + 30s 2 次崩溃熔断 + 后台原子切包 + 通用深链）。
import SwiftUI
import UIKit
import WebKit

@Observable
final class ChaDaoShellState {
    var activeTab: String = "home"
    var canGoBack: Bool = false
    var pendingRoute: String?
}

@MainActor
final class ChaDaoDeepLinkCenter {
    static let shared = ChaDaoDeepLinkCenter()
    var pendingRoute: String?
    var onRoute: ((String) -> Void)?

    func handle(url: URL) {
        guard let route = Self.safeRoute(from: url) else { return }
        dispatch(route: route)
    }

    func dispatch(route: String) {
        guard Self.isSafeRoute(route) else { return }
        pendingRoute = route
        onRoute?(route)
    }

    static func safeRoute(from url: URL) -> String? {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "chadao" {
            let host = url.host?.lowercased() ?? ""
            if host == "open" {
                let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
                if let r = comps?.queryItems?.first(where: { $0.name == "route" })?.value, isSafeRoute(r) {
                    return r
                }
                return nil
            }
            let rawPath = url.path.isEmpty ? "/" : url.path
            var full = rawPath
            if let q = url.query, !q.isEmpty { full += "?\(q)" }
            if let frag = url.fragment, !frag.isEmpty { full += "#\(frag)" }
            return isSafeRoute(full) ? full : nil
        }
        if scheme == "https" || scheme == "http" {
            let host = url.host?.lowercased() ?? ""
            if host == "cd.askbible.me" || host == "www.cd.askbible.me" {
                var full = url.path.isEmpty ? "/" : url.path
                if let q = url.query, !q.isEmpty { full += "?\(q)" }
                if let frag = url.fragment, !frag.isEmpty { full += "#\(frag)" }
                return isSafeRoute(full) ? full : nil
            }
        }
        return nil
    }

    static func isSafeRoute(_ route: String) -> Bool {
        let trimmed = route.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 512 else { return false }
        if trimmed.hasPrefix("#/") { return !trimmed.hasPrefix("#//") }
        return trimmed.hasPrefix("/") && !trimmed.hasPrefix("//")
    }
}

struct ChaDaoWebShell: View {
    @EnvironmentObject private var account: AccountStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var shellState = ChaDaoShellState()
    @State private var bridgeHolder = BridgeHolder()

    fileprivate final class BridgeHolder {
        var bridge: ChaDaoBridge?
        var coordinator: ChaDaoWebView.Coordinator?
    }

    var body: some View {
        GeometryReader { geo in
            let safeTop = geo.safeAreaInsets.top
            let safeBottom = geo.safeAreaInsets.bottom
            ChaDaoWebView(
                account: account,
                shellState: shellState,
                bridgeHolder: bridgeHolder,
                safeTop: safeTop,
                safeBottom: safeBottom
            )
            .ignoresSafeArea(.container, edges: [.top, .bottom])
            .onChange(of: safeTop) { _, newVal in
                bridgeHolder.coordinator?.syncSafeInsets(top: newVal, bottom: safeBottom)
            }
            .onChange(of: safeBottom) { _, newVal in
                bridgeHolder.coordinator?.syncSafeInsets(top: safeTop, bottom: newVal)
            }
        }
        .background(Palette.ground.ignoresSafeArea())
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                bridgeHolder.coordinator?.handleBackgroundSwapIfReady()
            }
        }
    }
}

fileprivate struct ChaDaoWebView: UIViewRepresentable {
    let account: AccountStore
    let shellState: ChaDaoShellState
    let bridgeHolder: ChaDaoWebShell.BridgeHolder
    let safeTop: CGFloat
    let safeBottom: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(account: account, shellState: shellState, bridgeHolder: bridgeHolder)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(ChaDaoPackSchemeHandler(), forURLScheme: PackStore.scheme)
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let ucc = WKUserContentController()
        let bridge = context.coordinator.bridge
        ucc.add(bridge, name: ChaDaoBridge.handlerName)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let initJS = """
        (function(){
          function applyNativeAttrs(){
            var root = document.documentElement;
            if (!root) return false;
            root.setAttribute('data-native', '1');
            root.setAttribute('data-native-shell', '1');
            root.setAttribute('data-pure-web-shell', '1');
            root.style.setProperty('--chadao-safe-top', '\(Int(safeTop))px');
            root.style.setProperty('--chadao-safe-bottom', '\(Int(safeBottom))px');
            root.style.setProperty('--cd-safe-top', '\(Int(safeTop))px');
            root.style.setProperty('--cd-safe-bottom', '\(Int(safeBottom))px');
            return true;
          }
          window.__CHADAO_NATIVE__ = {
            platform: 'ios',
            version: '\(version)',
            pureWebShell: true,
            shellProtocolVersion: \(PackStoreCore.supportedShellProtocolVersion),
            siteBase: 'https://cd.askbible.me',
            mediaBase: 'https://chadao-media.askbible.me',
            apiBase: 'https://sync.askbible.me'
          };
          if (!applyNativeAttrs()) {
            document.addEventListener('DOMContentLoaded', applyNativeAttrs, { once: true });
          }
        })();
        """
        ucc.addUserScript(WKUserScript(
            source: initJS,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        config.userContentController = ucc

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = true
        let bg = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x191713) : UIColor(hex: 0xFBF4E4) }
        web.backgroundColor = bg
        web.scrollView.backgroundColor = bg
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsBackForwardNavigationGestures = true
        #if DEBUG
        if #available(iOS 16.4, *) { web.isInspectable = true }
        #endif

        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        bridge.webView = web
        bridge.shellState = shellState
        bridgeHolder.bridge = bridge
        bridgeHolder.coordinator = context.coordinator
        context.coordinator.webView = web
        ChaDaoDeepLinkCenter.shared.onRoute = { [weak coord = context.coordinator] route in
            coord?.deliverRoute(route)
        }
        context.coordinator.startPackWatcher()
        context.coordinator.loadCurrentBundle()
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.syncSafeInsets(top: safeTop, bottom: safeBottom)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: ChaDaoBridge.handlerName)
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
        coordinator.cleanup()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private static let externalSchemes: Set<String> = ["https", "http", "tel", "mailto"]
        let bridge: ChaDaoBridge
        weak var webView: WKWebView?

        private var fgObserver: NSObjectProtocol?
        private var activeObserver: NSObjectProtocol?
        private var bgObserver: NSObjectProtocol?
        private var packTimer: Timer?
        private var watchdogTask: DispatchWorkItem?
        private var crashTimestamps: [Date] = []
        private var isPageBootHealthy = false
        private var pendingWatchdogOnForeground = false

        @MainActor
        init(account: AccountStore, shellState: ChaDaoShellState, bridgeHolder: ChaDaoWebShell.BridgeHolder) {
            self.bridge = ChaDaoBridge(account: account)
            self.bridge.shellState = shellState
            bridgeHolder.bridge = self.bridge
            super.init()
            self.bridge.onBootHealthy = { [weak self] in self?.handleBootHealthy() }
            self.bridge.onBootFailed = { [weak self] reason in self?.handleBootFailed(reason: reason) }
            self.bridge.onReloadWebView = { [weak self] in self?.reloadForActiveBundle() }
        }

        deinit {
            cleanup()
        }

        func cleanup() {
            if let fgObserver { NotificationCenter.default.removeObserver(fgObserver); self.fgObserver = nil }
            if let activeObserver { NotificationCenter.default.removeObserver(activeObserver); self.activeObserver = nil }
            if let bgObserver { NotificationCenter.default.removeObserver(bgObserver); self.bgObserver = nil }
            packTimer?.invalidate()
            packTimer = nil
            watchdogTask?.cancel()
            watchdogTask = nil
        }

        func syncSafeInsets(top: CGFloat, bottom: CGFloat) {
            let t = Int(top.rounded())
            let b = Int(bottom.rounded())
            let js = """
            (function(){
              var r = document.documentElement;
              if(!r) return;
              r.style.setProperty('--chadao-safe-top','\(t)px');
              r.style.setProperty('--chadao-safe-bottom','\(b)px');
              r.style.setProperty('--cd-safe-top','\(t)px');
              r.style.setProperty('--cd-safe-bottom','\(b)px');
            })();
            """
            webView?.evaluateJavaScript(js, completionHandler: nil)
        }

        func startPackWatcher() {
            let silentCheck: () -> Void = { [weak self] in
                PackStore.shared.checkNow(manual: false) { st in
                    if let pending = st["pendingBundleId"] as? String, !pending.isEmpty {
                        Task { @MainActor in
                            self?.bridge.emit(event: "pack.readyToSwap", object: ["bundleId": pending])
                        }
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: silentCheck)
            fgObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.pendingWatchdogOnForeground || (!self.isPageBootHealthy && PackStore.shared.needsBootHealthCheck()) {
                        self.pendingWatchdogOnForeground = false
                        self.armBootWatchdogIfNeeded()
                    }
                    silentCheck()
                }
            }
            activeObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.pendingWatchdogOnForeground || (!self.isPageBootHealthy && PackStore.shared.needsBootHealthCheck()) {
                        self.pendingWatchdogOnForeground = false
                        self.armBootWatchdogIfNeeded()
                    }
                }
            }
            bgObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.handleBackgroundSwapIfReady()
                }
            }
            packTimer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { _ in silentCheck() }
        }

        @MainActor
        func loadCurrentBundle() {
            isPageBootHealthy = false
            pendingWatchdogOnForeground = false
            armBootWatchdogIfNeeded()
            webView?.load(URLRequest(url: PackStore.shared.initialURL))
        }

        @MainActor
        func reloadForActiveBundle(deferWatchdogUntilForeground: Bool = false) {
            isPageBootHealthy = false
            if deferWatchdogUntilForeground || UIApplication.shared.applicationState != .active {
                watchdogTask?.cancel()
                watchdogTask = nil
                pendingWatchdogOnForeground = PackStore.shared.needsBootHealthCheck()
            } else {
                pendingWatchdogOnForeground = false
                armBootWatchdogIfNeeded()
            }
            webView?.load(URLRequest(url: PackStore.shared.initialURL))
        }

        @MainActor
        func handleBackgroundSwapIfReady() {
            guard PackStore.shared.hasPendingSwap() else { return }
            let res = PackStore.shared.commitPendingSwap()
            if (res["swapped"] as? Bool) == true {
                reloadForActiveBundle(deferWatchdogUntilForeground: true)
            }
        }

        @MainActor
        private func armBootWatchdogIfNeeded() {
            watchdogTask?.cancel()
            watchdogTask = nil
            guard PackStore.shared.needsBootHealthCheck() else { return }
            let task = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if PackStore.shared.rollbackUnhealthyActiveBundle(reason: "boot_watchdog_timeout_6s") {
                    self.reloadForActiveBundle()
                }
            }
            watchdogTask = task
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.0, execute: task)
        }

        @MainActor
        func handleBootHealthy() {
            isPageBootHealthy = true
            pendingWatchdogOnForeground = false
            watchdogTask?.cancel()
            watchdogTask = nil
            _ = PackStore.shared.markCurrentBundleHealthy()
            if let pending = ChaDaoDeepLinkCenter.shared.pendingRoute {
                ChaDaoDeepLinkCenter.shared.pendingRoute = nil
                bridge.emitOpenRoute(pending)
            }
        }

        @MainActor
        func handleBootFailed(reason: String) {
            isPageBootHealthy = false
            pendingWatchdogOnForeground = false
            watchdogTask?.cancel()
            watchdogTask = nil
            if PackStore.shared.rollbackUnhealthyActiveBundle(reason: "boot_failed:\(reason)", force: true) {
                reloadForActiveBundle()
            }
        }

        @MainActor
        func deliverRoute(_ route: String) {
            guard ChaDaoDeepLinkCenter.isSafeRoute(route) else { return }
            if isPageBootHealthy {
                ChaDaoDeepLinkCenter.shared.pendingRoute = nil
                bridge.emitOpenRoute(route)
            } else {
                ChaDaoDeepLinkCenter.shared.pendingRoute = route
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleNavigationFailure(webView, error: error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleNavigationFailure(webView, error: error)
        }

        private func handleNavigationFailure(_ webView: WKWebView, error: Error) {
            let nsErr = error as NSError
            if (nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled) ||
                (nsErr.domain == "WebKitErrorDomain" && nsErr.code == 102) {
                return
            }
            if PackStore.shared.needsBootHealthCheck() {
                handleBootFailed(reason: "webview_nav_failed:\(nsErr.code)")
                return
            }
            let curScheme = webView.url?.scheme?.lowercased() ?? ""
            if curScheme != PackStore.scheme && !PackStore.shared.hasLocalPack {
                let html = """
                <!doctype html><html lang="zh-Hans"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><style>body{margin:0;padding:48px 24px;font-family:-apple-system,sans-serif;background:#FBF4E4;color:#2C2A24}@media(prefers-color-scheme:dark){body{background:#191713;color:#F0EADD}}h2{margin:0 0 10px;font-size:20px}p{margin:0 0 18px;font-size:15px;opacity:.8}button{padding:10px 18px;border-radius:10px;border:0;background:#A94A2C;color:#fff;font-size:15px}</style></head><body><h2>暂时无法连接到网络</h2><p>请检查网络连接后重试。</p><button onclick="location.href='https://cd.askbible.me/web/'">重新加载</button></body></html>
                """
                webView.loadHTMLString(html, baseURL: PackStore.fallbackOnlineURL)
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            let now = Date()
            crashTimestamps = crashTimestamps.filter { now.timeIntervalSince($0) <= 30.0 }
            crashTimestamps.append(now)
            if crashTimestamps.count >= 2 {
                crashTimestamps.removeAll()
                _ = PackStore.shared.rollbackUnhealthyActiveBundle(reason: "web_process_terminated_2x_30s", force: true)
            }
            Task { @MainActor [weak self] in
                self?.reloadForActiveBundle()
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            if let target = navigationAction.targetFrame, !target.isMainFrame {
                decisionHandler(.allow)
                return
            }
            let scheme = url.scheme?.lowercased() ?? ""
            let isAppHost = (scheme == PackStore.scheme)
                || (url.host == "cd.askbible.me" && (url.path.hasPrefix("/app") || url.path.hasPrefix("/web")))
                || (scheme == "about")
            if isAppHost && navigationAction.targetFrame != nil {
                decisionHandler(.allow)
                return
            }
            if Self.externalSchemes.contains(scheme) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               Self.externalSchemes.contains(scheme) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
            return nil
        }

        private func topViewController(from webView: WKWebView) -> UIViewController? {
            var vc = webView.window?.rootViewController
            while let presented = vc?.presentedViewController { vc = presented }
            return vc
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            guard let top = topViewController(from: webView) else { completionHandler(); return }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler() })
            top.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            guard let top = topViewController(from: webView) else { completionHandler(false); return }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
            top.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (String?) -> Void
        ) {
            guard let top = topViewController(from: webView) else { completionHandler(nil); return }
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { tf in tf.text = defaultText }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
                completionHandler(alert.textFields?.first?.text)
            })
            top.present(alert, animated: true)
        }
    }
}

/// 拦截 `chadao-pack://app/` 内核静态资源与 `/local-content/*` 本地经文/课程直读请求（后台并发读盘 + 主线程安全回写）。
final class ChaDaoPackSchemeHandler: NSObject, WKURLSchemeHandler {
    private static let immutableAssetRE = try! NSRegularExpression(
        pattern: "^/assets/.*-[A-Za-z0-9_-]{8}\\.(?:js|css|woff2?)$"
    )
    private let ioQueue = DispatchQueue(label: "app.joshlabs.chadao.scheme", qos: .userInitiated, attributes: .concurrent)
    // WebKit 始终在主线程调用 start/stop；主线程唯一持有 activeTaskIds 即可杜绝竞态闪退。
    private var activeTaskIds = Set<ObjectIdentifier>()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else {
            task.didFailWithError(URLError(.badURL)); return
        }
        let tid = ObjectIdentifier(task)
        let path = url.path
        let rangeHeader = task.request.value(forHTTPHeaderField: "Range")
        activeTaskIds.insert(tid)
        ioQueue.async { [weak self] in
            guard let self else { return }
            if path.hasPrefix("/local-content/") {
                if let hit = PackStore.shared.resolveLocalContent(urlPath: path) {
                    self.respondWithOptionalRange(task, tid: tid, url: url, mime: hit.mime, data: hit.data, cacheControl: "no-store, no-cache", rangeHeader: rangeHeader)
                } else {
                    self.respond(task, tid: tid, url: url, status: 404, mime: "application/json", data: Data("{\"error\":\"not_found\"}".utf8), cacheControl: "no-store, no-cache")
                }
                return
            }
            guard let file = PackStore.shared.resolveAppFile(urlPath: path), let data = try? Data(contentsOf: file) else {
                self.respond(task, tid: tid, url: url, status: 404, mime: "text/plain; charset=utf-8", data: Data("not found".utf8), cacheControl: "no-store, no-cache")
                return
            }
            let range = NSRange(path.startIndex..<path.endIndex, in: path)
            let isImmutable = Self.immutableAssetRE.firstMatch(in: path, range: range) != nil
            let cc = isImmutable ? "public, max-age=31536000, immutable" : "no-store, no-cache"
            self.respondWithOptionalRange(task, tid: tid, url: url, mime: PackStore.mimeType(for: file.pathExtension), data: data, cacheControl: cc, rangeHeader: rangeHeader)
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        activeTaskIds.remove(ObjectIdentifier(task))
    }

    private func respondWithOptionalRange(
        _ task: WKURLSchemeTask,
        tid: ObjectIdentifier,
        url: URL,
        mime: String,
        data: Data,
        cacheControl: String,
        rangeHeader: String?
    ) {
        guard let rawRange = rangeHeader?.trimmingCharacters(in: .whitespacesAndNewlines),
              rawRange.lowercased().hasPrefix("bytes="),
              !data.isEmpty else {
            respond(task, tid: tid, url: url, status: 200, mime: mime, data: data, cacheControl: cacheControl)
            return
        }
        let spec = String(rawRange.dropFirst("bytes=".count)).split(separator: ",").first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        let total = data.count
        var start: Int?
        var end: Int?
        if parts.count == 2 {
            if parts[0].isEmpty, let suffix = Int(parts[1]), suffix > 0 {
                start = max(0, total - suffix)
                end = total - 1
            } else if let s = Int(parts[0]) {
                start = s
                end = parts[1].isEmpty ? (total - 1) : Int(parts[1])
            }
        }
        guard let s = start, let e = end, s >= 0, s < total, e >= s else {
            respond(task, tid: tid, url: url, status: 416, mime: "text/plain; charset=utf-8", data: Data(), cacheControl: cacheControl, extraHeaders: ["Content-Range": "bytes */\(total)"])
            return
        }
        let clampedEnd = min(e, total - 1)
        let slice = data.subdata(in: s..<(clampedEnd + 1))
        respond(
            task,
            tid: tid,
            url: url,
            status: 206,
            mime: mime,
            data: slice,
            cacheControl: cacheControl,
            extraHeaders: ["Content-Range": "bytes \(s)-\(clampedEnd)/\(total)"]
        )
    }

    private func respond(
        _ task: WKURLSchemeTask,
        tid: ObjectIdentifier,
        url: URL,
        status: Int,
        mime: String,
        data: Data,
        cacheControl: String,
        extraHeaders: [String: String] = [:]
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.activeTaskIds.remove(tid) != nil else { return }
            var headers = [
                "Content-Type": mime,
                "Content-Length": "\(data.count)",
                "Cache-Control": cacheControl,
                "Accept-Ranges": "bytes",
                "Access-Control-Allow-Origin": "*",
            ]
            for (k, v) in extraHeaders { headers[k] = v }
            if let resp = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) {
                task.didReceive(resp)
                task.didReceive(data)
                task.didFinish()
            } else {
                task.didFailWithError(URLError(.cannotLoadFromNetwork))
            }
        }
    }
}
