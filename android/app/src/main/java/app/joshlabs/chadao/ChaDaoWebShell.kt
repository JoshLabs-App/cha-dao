// 用途：Android A1 零业务 UI 终极不死壳容器（全屏单容器 WebView + 6s 看门狗 + 30s 2 次崩溃熔断 + ON_STOP 后台切包 + 通用深链）。
package app.joshlabs.chadao

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.HapticFeedbackConstants
import android.webkit.RenderProcessGoneDetail
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.CompositionLocalProvider
import androidx.core.content.ContextCompat
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.statusBars
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlinx.coroutines.delay
import org.json.JSONObject

/** 旧版原生屏引用图标定义（A1 轻壳已交网页渲染，此处仅保留兼容符号）。 */
internal object ShellSfIcons {
    private fun sfStroke(name: String, d: String): ImageVector =
        ImageVector.Builder(
            name = name,
            defaultWidth = 24.dp,
            defaultHeight = 24.dp,
            viewportWidth = 24f,
            viewportHeight = 24f,
        ).addPath(
            pathData = PathParser().parsePathString(d).toNodes(),
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 1.85f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ).build()

    val home: ImageVector by lazy {
        sfStroke("sf_home", "M4 10.6 L12 3.8 L20 10.6 V19 A1.5 1.5 0 0 1 18.5 20.5 H14.3 V14.9 H9.7 V20.5 H5.5 A1.5 1.5 0 0 1 4 19 Z")
    }
    val books: ImageVector by lazy {
        sfStroke("sf_books", "M5 4.5 H7 A1 1 0 0 1 8 5.5 V18.5 A1 1 0 0 1 7 19.5 H5 A1 1 0 0 1 4 18.5 V5.5 A1 1 0 0 1 5 4.5 Z M11 4.5 H13 A1 1 0 0 1 14 5.5 V18.5 A1 1 0 0 1 13 19.5 H11 A1 1 0 0 1 10 18.5 V5.5 A1 1 0 0 1 11 4.5 Z M16.2 5.2 L20 18.9")
    }
    val bookOpen: ImageVector by lazy {
        sfStroke("sf_book_open", "M12 6.5 C10.2 5.2 7.4 4.7 4.5 5 V18 C7.4 17.7 10.2 18.2 12 19.5 M12 6.5 C13.8 5.2 16.6 4.7 19.5 5 V18 C16.6 17.7 13.8 18.2 12 19.5 M12 6.5 V19.5")
    }
    val calendar: ImageVector by lazy {
        sfStroke("sf_calendar", "M6 5 H18 A2.5 2.5 0 0 1 20.5 7.5 V18 A2.5 2.5 0 0 1 18 20.5 H6 A2.5 2.5 0 0 1 3.5 18 V7.5 A2.5 2.5 0 0 1 6 5 Z M3.5 9.5 H20.5 M8 3.5 V6.5 M16 3.5 V6.5")
    }
    val user: ImageVector by lazy {
        sfStroke("sf_user", "M12 3 A9 9 0 1 0 12 21 A9 9 0 1 0 12 3 Z M12 6.7 A2.8 2.8 0 1 0 12 12.3 A2.8 2.8 0 1 0 12 6.7 Z M6.8 18.4 A6.2 6.2 0 0 1 17.2 18.4")
    }
}

internal object ChaDaoDeepLinkParser {
    fun isSafeRoute(raw: String): Boolean {
        val t = raw.trim()
        if (t.length > 512) return false
        if (t.startsWith("#/")) return !t.startsWith("#//")
        return t.startsWith("/") && !t.startsWith("//")
    }

    fun extractSafeRoute(uri: Uri?): String? {
        uri ?: return null
        val scheme = uri.scheme?.lowercase().orEmpty()
        if (scheme == "chadao") {
            val host = uri.host?.lowercase().orEmpty()
            if (host == "open") {
                val r = uri.getQueryParameter("route").orEmpty()
                return r.takeIf { isSafeRoute(it) }
            }
            val base = uri.path.orEmpty().ifBlank { "/" }
            val q = uri.encodedQuery?.takeIf { it.isNotBlank() }?.let { "?$it" }.orEmpty()
            val frag = uri.encodedFragment?.takeIf { it.isNotBlank() }?.let { "#$it" }.orEmpty()
            val full = base + q + frag
            return full.takeIf { isSafeRoute(it) }
        }
        if (scheme == "https" || scheme == "http") {
            val host = uri.host?.lowercase().orEmpty()
            if (host == "cd.askbible.me" || host == "www.cd.askbible.me") {
                val base = uri.path.orEmpty().ifBlank { "/" }
                val q = uri.encodedQuery?.takeIf { it.isNotBlank() }?.let { "?$it" }.orEmpty()
                val frag = uri.encodedFragment?.takeIf { it.isNotBlank() }?.let { "#$it" }.orEmpty()
                val full = base + q + frag
                return full.takeIf { isSafeRoute(it) }
            }
        }
        return null
    }
}

@SuppressLint("SetJavaScriptEnabled")
@Composable
fun ChaDaoWebShell(
    packStore: PackStore,
    account: Account,
    updater: Updater? = null,
    deepLinkUri: Uri?,
    onDeepLinkConsumed: () -> Unit,
) {
    val context = LocalContext.current
    val hostView = LocalView.current
    val themePrefs = remember(context) { context.getSharedPreferences("settings", android.content.Context.MODE_PRIVATE) }
    val shellUpdater = remember(updater, context, themePrefs) { updater ?: Updater(context.applicationContext, themePrefs) }
    var themeMode by remember { mutableStateOf(themePrefs.getString("themeMode", "system") ?: "system") }
    val systemDark = isSystemInDarkTheme()
    val dark = when (themeMode.lowercase()) {
        "dark" -> true
        "light" -> false
        else -> systemDark
    }

    val safeTopDp = maxOf(
        WindowInsets.statusBars.asPaddingValues().calculateTopPadding().value,
        WindowInsets.displayCutout.asPaddingValues().calculateTopPadding().value,
    ).toInt()
    val safeBottomDp = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding().value.toInt()
    val latestInsets = remember { intArrayOf(0, 0) }
    latestInsets[0] = safeTopDp
    latestInsets[1] = safeBottomDp

    var webViewRef by remember { mutableStateOf<WebView?>(null) }
    var webContainerKey by remember { mutableIntStateOf(0) }
    var pendingRoute by remember { mutableStateOf<String?>(null) }
    var isPageBootHealthy by remember { mutableStateOf(false) }
    var pendingWatchdogOnResume by remember { mutableStateOf(false) }
    var isHostResumed by remember { mutableStateOf(true) }
    var pendingFileChooser by remember { mutableStateOf<ValueCallback<Array<Uri>>?>(null) }
    var customFullscreenView by remember { mutableStateOf<android.view.View?>(null) }
    var customViewCallback by remember { mutableStateOf<WebChromeClient.CustomViewCallback?>(null) }

    val filePickerLauncher = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val uris = WebChromeClient.FileChooserParams.parseResult(result.resultCode, result.data)
        pendingFileChooser?.onReceiveValue(uris)
        pendingFileChooser = null
    }
    val notifyPermLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { }

    val mainHandler = remember { Handler(Looper.getMainLooper()) }
    val crashTimestamps = remember { ArrayDeque<Long>() }
    val watchdogHolder = remember { arrayOfNulls<Runnable>(1) }

    val groundColor = if (dark) Color(0xFF191713) else Color(0xFFFBF4E4)
    val cardColor = if (dark) Color(0xFF221F19) else Color(0xFFFBF7EF)
    val inkColor = if (dark) Color(0xFFF0EADD) else Color(0xFF2C2A24)
    val clayDColor = if (dark) Color(0xFFE99578) else Color(0xFFA94A2C)

    SideEffect {
        val window = (context as? android.app.Activity)?.window ?: return@SideEffect
        @Suppress("DEPRECATION")
        window.statusBarColor = groundColor.toArgb()
        @Suppress("DEPRECATION")
        window.navigationBarColor = groundColor.toArgb()
        WindowCompat.getInsetsController(window, hostView).apply {
            isAppearanceLightStatusBars = !dark
            isAppearanceLightNavigationBars = !dark
        }
    }

    fun cancelWatchdog() {
        watchdogHolder[0]?.let { mainHandler.removeCallbacks(it) }
        watchdogHolder[0] = null
    }

    fun armWatchdog(reloadBlock: () -> Unit) {
        cancelWatchdog()
        if (!packStore.needsBootHealthCheck()) return
        val r = Runnable {
            if (packStore.rollbackUnhealthyActiveBundle("boot_watchdog_timeout_6s")) {
                reloadBlock()
            }
        }
        watchdogHolder[0] = r
        mainHandler.postDelayed(r, 6_000L)
    }

    val bridge = remember(packStore, account) {
        ChaDaoBridge(
            context = context,
            packStore = packStore,
            account = account,
            host = object : ChaDaoBridge.HostCallbacks {
                override fun evalJs(script: String) {
                    webViewRef?.post { webViewRef?.evaluateJavascript(script, null) }
                }
                override fun setTab(tab: String) {
                    /* A1 零原生底栏，保留协议兼容 */
                }
                override fun setTheme(mode: String) {
                    val norm = when (mode.lowercase()) {
                        "dark", "light", "system" -> mode.lowercase()
                        else -> "system"
                    }
                    themeMode = norm
                    themePrefs.edit().putString("themeMode", norm).apply()
                }
                override fun performHaptic(style: String) {
                    val code = when (style.lowercase()) {
                        "selection", "light" -> HapticFeedbackConstants.CLOCK_TICK
                        "medium", "heavy" -> HapticFeedbackConstants.CONTEXT_CLICK
                        else -> HapticFeedbackConstants.KEYBOARD_TAP
                    }
                    hostView.performHapticFeedback(code)
                }
                override fun reloadPack() {
                    isPageBootHealthy = false
                    webViewRef?.post {
                        if (isHostResumed) {
                            pendingWatchdogOnResume = false
                            armWatchdog { webViewRef?.loadUrl(packStore.entryUrl()) }
                        } else {
                            cancelWatchdog()
                            pendingWatchdogOnResume = packStore.needsBootHealthCheck()
                        }
                        webViewRef?.loadUrl(packStore.entryUrl())
                    }
                }
                override fun onBootHealthy() {
                    isPageBootHealthy = true
                    pendingWatchdogOnResume = false
                    cancelWatchdog()
                    packStore.markCurrentBundleHealthy()
                    pendingRoute?.let { r ->
                        pendingRoute = null
                        val safeRoute = JSONObject.quote(r)
                        webViewRef?.post {
                            webViewRef?.evaluateJavascript(
                                "window.__chadaoEmit && window.__chadaoEmit('shell.openRoute', {route:$safeRoute});",
                                null,
                            )
                        }
                    }
                }
                override fun onBootFailed(reason: String) {
                    isPageBootHealthy = false
                    pendingWatchdogOnResume = false
                    cancelWatchdog()
                    if (packStore.rollbackUnhealthyActiveBundle("boot_failed:$reason", force = true)) {
                        reloadPack()
                    }
                }
                override fun openAuthUrl(url: String) {
                    runCatching {
                        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                }
                override fun exitApp() {
                    (context as? Activity)?.moveTaskToBack(true)
                }
                override fun requestNotificationPermission() {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                    ) {
                        runCatching { notifyPermLauncher.launch(Manifest.permission.POST_NOTIFICATIONS) }
                    }
                }
                override fun clearWebCache() {
                    webViewRef?.post { webViewRef?.clearCache(true) }
                }
            },
        )
    }

    DisposableEffect(bridge) {
        onDispose {
            cancelWatchdog()
            webViewRef?.removeJavascriptInterface("ChaDaoAndroid")
            bridge.destroy()
        }
    }

    LaunchedEffect(deepLinkUri) {
        val route = ChaDaoDeepLinkParser.extractSafeRoute(deepLinkUri)
        if (route != null) {
            if (isPageBootHealthy) {
                pendingRoute = null
                bridge.emitOpenRoute(route)
            } else {
                pendingRoute = route
            }
        }
        if (deepLinkUri != null) onDeepLinkConsumed()
    }

    // 切后台（ON_STOP）原子切包并延后至回到前台（ON_RESUME）再启动 6 秒看门狗，防止后台冻结误杀好包
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle) {
        val obs = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_RESUME -> {
                    isHostResumed = true
                    if (pendingWatchdogOnResume || (!isPageBootHealthy && packStore.needsBootHealthCheck())) {
                        pendingWatchdogOnResume = false
                        armWatchdog { webViewRef?.loadUrl(packStore.entryUrl()) }
                    }
                    packStore.maybeCheck { res ->
                        val pending = res.optString("pendingBundleId", "")
                        if (res.optBoolean("readyToSwap", false) && pending.isNotBlank()) {
                            bridge.emitReadyToSwap(pending)
                        }
                    }
                    shellUpdater.startCheck(manual = false)
                }
                Lifecycle.Event.ON_PAUSE -> {
                    isHostResumed = false
                }
                Lifecycle.Event.ON_STOP -> {
                    isHostResumed = false
                    if (packStore.hasPendingSwap() && packStore.commitSwap()) {
                        isPageBootHealthy = false
                        cancelWatchdog()
                        pendingWatchdogOnResume = packStore.needsBootHealthCheck()
                        webViewRef?.post {
                            webViewRef?.loadUrl(packStore.entryUrl())
                        }
                    }
                }
                else -> {}
            }
        }
        lifecycle.addObserver(obs)
        onDispose { lifecycle.removeObserver(obs) }
    }

    LaunchedEffect(Unit) {
        while (true) {
            delay(30 * 60 * 1000L)
            packStore.maybeCheck { res ->
                val pending = res.optString("pendingBundleId", "")
                if (res.optBoolean("readyToSwap", false) && pending.isNotBlank()) {
                    bridge.emitReadyToSwap(pending)
                }
            }
        }
    }

    BackHandler(enabled = true) {
        if (customFullscreenView != null) {
            runCatching { customViewCallback?.onCustomViewHidden() }
            customFullscreenView = null
            customViewCallback = null
        } else {
            bridge.emitBackPressed()
        }
    }

    CompositionLocalProvider(LocalUpdater provides shellUpdater) {
        MaterialTheme(
            colorScheme = if (dark) {
                darkColorScheme(primary = clayDColor, background = groundColor, surface = cardColor, onSurface = inkColor)
            } else {
                lightColorScheme(primary = clayDColor, background = groundColor, surface = cardColor, onSurface = inkColor)
            }
        ) {
            Box(
                Modifier
                    .fillMaxSize()
                    .background(groundColor)
                    .imePadding()
            ) {
                key(webContainerKey) {
                    AndroidView(
                        modifier = Modifier.fillMaxSize(),
                        factory = { ctx ->
                            WebView(ctx).apply {
                                setBackgroundColor(groundColor.toArgb())
                                val debuggable = (ctx.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
                                WebView.setWebContentsDebuggingEnabled(debuggable)
                                with(settings) {
                                    javaScriptEnabled = true
                                    domStorageEnabled = true
                                    databaseEnabled = true
                                    mediaPlaybackRequiresUserGesture = false
                                    allowFileAccess = false
                                    allowContentAccess = false
                                    mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
                                }
                                addJavascriptInterface(bridge, "ChaDaoAndroid")
                                setDownloadListener { url, _, _, _, _ ->
                                    val low = url.trim().lowercase()
                                    if (low.startsWith("https://") || low.startsWith("http://")) {
                                        runCatching {
                                            ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                        }
                                    }
                                }
                                webChromeClient = object : WebChromeClient() {
                                    override fun onShowCustomView(view: android.view.View?, callback: CustomViewCallback?) {
                                        if (view == null) return
                                        customViewCallback?.onCustomViewHidden()
                                        customFullscreenView = view
                                        customViewCallback = callback
                                    }

                                    override fun onHideCustomView() {
                                        customFullscreenView = null
                                        customViewCallback = null
                                    }

                                    override fun onShowFileChooser(
                                        webView: WebView?,
                                        filePathCallback: ValueCallback<Array<Uri>>?,
                                        fileChooserParams: FileChooserParams?,
                                    ): Boolean {
                                        pendingFileChooser?.onReceiveValue(null)
                                        pendingFileChooser = filePathCallback
                                        val intent = runCatching { fileChooserParams?.createIntent() }.getOrNull()
                                            ?: Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
                                        return runCatching {
                                            filePickerLauncher.launch(intent)
                                            true
                                        }.getOrElse {
                                            pendingFileChooser?.onReceiveValue(null)
                                            pendingFileChooser = null
                                            false
                                        }
                                    }
                                }
                            webViewClient = object : WebViewClient() {
                                private fun injectShellInitScript(view: WebView?) {
                                    val topDp = latestInsets[0]
                                    val bottomDp = latestInsets[1]
                                    val versionName = runCatching {
                                        ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName ?: "1.0"
                                    }.getOrDefault("1.0")
                                    val js = """
                                    (function(){
                                      var r = document.documentElement;
                                      if (!r) return;
                                      r.setAttribute('data-native', '1');
                                      r.setAttribute('data-pure-web-shell', '1');
                                      r.style.setProperty('--chadao-safe-top', '${topDp}px');
                                      r.style.setProperty('--chadao-safe-bottom', '${bottomDp}px');
                                      r.style.setProperty('--cd-safe-top', '${topDp}px');
                                      r.style.setProperty('--cd-safe-bottom', '${bottomDp}px');
                                      window.__CHADAO_NATIVE__ = {
                                        platform: 'android',
                                        version: ${JSONObject.quote(versionName)},
                                        pureWebShell: true,
                                        shellProtocolVersion: ${PackStore.SUPPORTED_SHELL_PROTOCOL},
                                        siteBase: 'https://cd.askbible.me',
                                        mediaBase: 'https://chadao-media.askbible.me',
                                        apiBase: 'https://sync.askbible.me'
                                      };
                                    })();
                                    """.trimIndent()
                                    view?.evaluateJavascript(js, null)
                                }

                                override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                                    super.onPageStarted(view, url, favicon)
                                    isPageBootHealthy = false
                                    injectShellInitScript(view)
                                }

                                override fun onPageFinished(view: WebView?, url: String?) {
                                    super.onPageFinished(view, url)
                                    injectShellInitScript(view)
                                }

                                override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                                    val u = request.url ?: return null
                                    if (u.host.equals("pack.chadao.local", ignoreCase = true)) {
                                        return packStore.interceptWithRange(request)
                                    }
                                    return null
                                }

                                override fun onReceivedError(view: WebView?, request: WebResourceRequest?, error: WebResourceError?) {
                                    super.onReceivedError(view, request, error)
                                    if (request?.isForMainFrame != true) return
                                    val code = error?.errorCode ?: -1
                                    if (packStore.needsBootHealthCheck()) {
                                        if (packStore.rollbackUnhealthyActiveBundle("webview_error_$code", force = true)) {
                                            view?.post { view.loadUrl(packStore.entryUrl()) }
                                        }
                                        return
                                    }
                                    if (!packStore.hasLocalBundle) {
                                        val html = """
                                            <!doctype html><html lang="zh-Hans"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{margin:0;padding:48px 24px;font-family:sans-serif;background:#FBF4E4;color:#2C2A24}@media(prefers-color-scheme:dark){body{background:#191713;color:#F0EADD}}h2{margin:0 0 10px;font-size:20px}p{margin:0 0 18px;font-size:15px;opacity:.8}button{padding:10px 18px;border-radius:10px;border:0;background:#A94A2C;color:#fff;font-size:15px}</style></head><body><h2>暂时无法连接到网络</h2><p>请检查网络连接后重试。</p><button onclick="location.href='https://cd.askbible.me/web/'">重新加载</button></body></html>
                                        """.trimIndent()
                                        view?.loadDataWithBaseURL(PackStore.FALLBACK_APP_URL, html, "text/html", "utf-8", null)
                                    }
                                }

                                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                                    val u = request.url ?: return false
                                    val scheme = u.scheme?.lowercase().orEmpty()
                                    if (scheme in setOf("about", "blob", "data")) {
                                        return false
                                    }
                                    if (!request.isForMainFrame && scheme in setOf("http", "https")) {
                                        return false
                                    }
                                    val host = u.host?.lowercase().orEmpty()
                                    val path = u.path.orEmpty()
                                    val isInternal = u.scheme.equals("https", ignoreCase = true) && (
                                        host == "pack.chadao.local" ||
                                        (host == "cd.askbible.me" && (path.startsWith("/app") || path.startsWith("/web")))
                                    )
                                    if (isInternal) {
                                        return false
                                    }
                                    if (scheme in setOf("https", "http", "mailto", "tel")) {
                                        runCatching {
                                            ctx.startActivity(Intent(Intent.ACTION_VIEW, u).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                        }
                                    }
                                    return true
                                }

                                override fun onRenderProcessGone(view: WebView?, detail: RenderProcessGoneDetail?): Boolean {
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                        val now = System.currentTimeMillis()
                                        while (crashTimestamps.isNotEmpty() && now - crashTimestamps.first() > 30_000L) {
                                            crashTimestamps.removeFirst()
                                        }
                                        crashTimestamps.addLast(now)
                                        if (crashTimestamps.size >= 2) {
                                            crashTimestamps.clear()
                                            packStore.rollbackUnhealthyActiveBundle("render_process_gone_2x_30s", force = true)
                                        }
                                        webContainerKey++
                                        return true
                                    }
                                    return false
                                }
                            }
                            armWatchdog { loadUrl(packStore.entryUrl()) }
                            loadUrl(packStore.entryUrl())
                            webViewRef = this
                        }
                    },
                    update = { web ->
                        web.setBackgroundColor(groundColor.toArgb())
                        web.evaluateJavascript(
                            "(function(){var r=document.documentElement;if(r){r.style.setProperty('--chadao-safe-top','${safeTopDp}px');r.style.setProperty('--chadao-safe-bottom','${safeBottomDp}px');r.style.setProperty('--cd-safe-top','${safeTopDp}px');r.style.setProperty('--cd-safe-bottom','${safeBottomDp}px');}})();",
                            null,
                        )
                    }
                )
            }
            customFullscreenView?.let { fsView ->
                AndroidView(
                    modifier = Modifier.fillMaxSize().background(Color.Black),
                    factory = { fsView },
                )
            }
            UpdateDialog()
        }
    }
    }
}
