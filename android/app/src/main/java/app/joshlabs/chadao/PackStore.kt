// 用途：Android 离线轻壳包托管（委托 PackStoreEngine）与 /local-content/* 零延迟资源拦截。
package app.joshlabs.chadao

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import androidx.webkit.WebViewAssetLoader
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileInputStream
import java.io.InputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

class PackStore(private val context: Context) : WebViewAssetLoader.PathHandler {
    companion object {
        const val ORIGIN = "https://pack.chadao.local/"
        const val FALLBACK_APP_URL = "https://cd.askbible.me/web/"
        const val SUPPORTED_SHELL_PROTOCOL = PackStoreEngine.SUPPORTED_SHELL_PROTOCOL
        private const val PREFS_NAME = "chadao_pack_store_v2"

        private val MIME = mapOf(
            "html" to "text/html",
            "htm" to "text/html",
            "js" to "text/javascript",
            "mjs" to "text/javascript",
            "css" to "text/css",
            "json" to "application/json",
            "webmanifest" to "application/manifest+json",
            "wasm" to "application/wasm",
            "svg" to "image/svg+xml",
            "png" to "image/png",
            "webp" to "image/webp",
            "jpg" to "image/jpeg",
            "jpeg" to "image/jpeg",
            "avif" to "image/avif",
            "ico" to "image/x-icon",
            "woff2" to "font/woff2",
            "ttf" to "font/ttf",
            "otf" to "font/otf",
            "mp3" to "audio/mpeg",
            "m4a" to "audio/mp4",
            "ogg" to "audio/ogg",
            "wav" to "audio/wav",
            "mp4" to "video/mp4",
            "webm" to "video/webm",
            "md" to "text/markdown",
            "txt" to "text/plain",
            "xml" to "application/xml",
            "pdf" to "application/pdf",
        )
        private val TEXT_EXTS = setOf("html", "htm", "js", "mjs", "css", "json", "webmanifest", "svg", "md", "txt", "xml")
        private val NO_CACHE_HEADERS = mapOf(
            "Cache-Control" to "no-store, no-cache",
            "Accept-Ranges" to "bytes",
            "Access-Control-Allow-Origin" to "*",
        )
        private val IMMUTABLE_HEADERS = mapOf(
            "Cache-Control" to "public, max-age=31536000, immutable",
            "Accept-Ranges" to "bytes",
            "Access-Control-Allow-Origin" to "*",
        )
        private val IMMUTABLE_ASSET_RE = Regex("""^assets/.*-[A-Za-z0-9_-]{8}\.(?:js|css|woff2?)$""")
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    private val engine: PackStoreEngine = PackStoreEngine(
        storeRoot = File(context.filesDir, "chadao_pack_v2"),
        kv = object : PackKvStore {
            private val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            override fun getString(key: String, defaultValue: String?): String? = prefs.getString(key, defaultValue)
            override fun putString(key: String, value: String?) {
                val e = prefs.edit()
                if (value == null) e.remove(key) else e.putString(key, value)
                e.apply()
            }
        },
        builtin = object : BuiltinAssetProvider {
            override fun openAsset(relPath: String): InputStream? =
                runCatching { context.assets.open(relPath) }.getOrNull()

            override fun builtinFingerprint(builtinId: String): String {
                val (verCode, lastUpdate) = runCatching {
                    val info = context.packageManager.getPackageInfo(context.packageName, 0)
                    val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else @Suppress("DEPRECATION") info.versionCode.toLong()
                    code to info.lastUpdateTime
                }.getOrDefault(0L to 0L)
                return "$verCode:$lastUpdate:$builtinId"
            }
        },
    )

    private val content by lazy { Content(context) }
    private val lessonPathCache = ConcurrentHashMap<String, String>()
    private val lessonTitleCache = ConcurrentHashMap<String, String>()
    private val bookChaptersCache = ConcurrentHashMap<String, JSONArray>()
    @Volatile private var lessonIndexBuilt = false
    @Volatile private var cachedIndexJson: String? = null
    @Volatile private var headingsRootCache: JSONObject? = null
    @Volatile private var paragraphsRootCache: JSONObject? = null
    @Volatile private var cachedFullCuvJson: String? = null

    val assetLoader: WebViewAssetLoader by lazy {
        WebViewAssetLoader.Builder()
            .setDomain("pack.chadao.local")
            .setHttpAllowed(false)
            .addPathHandler("/local-content/", LocalContentHandler())
            .addPathHandler("/", this)
            .build()
    }

    val builtinId: String get() = engine.builtinId
    val currentBundleId: String get() = engine.currentBundleId
    val pendingBundleId: String? get() = engine.pendingBundleId
    val lastCheckedIso: String? get() = engine.lastCheckedIso
    val hasLocalBundle: Boolean get() = engine.hasLocalBundle

    fun entryUrl(): String = if (hasLocalBundle) "${ORIGIN}index.html" else FALLBACK_APP_URL
    fun getChannel(): String = engine.getChannel()
    fun setChannel(raw: String): String = engine.setChannel(raw)
    fun hasPendingSwap(): Boolean = engine.hasPendingSwap()
    fun needsBootHealthCheck(): Boolean = engine.needsBootHealthCheck()
    fun markCurrentBundleHealthy(): Boolean = engine.markCurrentBundleHealthy()
    fun rollbackUnhealthyActiveBundle(reason: String, force: Boolean = false): Boolean =
        engine.rollbackUnhealthyActiveBundle(reason, force)

    fun commitSwap(): Boolean = engine.commitPendingSwap().ok

    fun statusJson(): JSONObject = toJson(engine.currentStatus())

    fun maybeCheck(onResult: ((JSONObject) -> Unit)? = null) {
        check(manual = false, onResult = onResult)
    }

    fun check(manual: Boolean, onResult: ((JSONObject) -> Unit)? = null) {
        worker.execute {
            val st = engine.checkSync(manual)
            val json = toJson(st)
            if (onResult != null) mainHandler.post { onResult(json) }
        }
    }

    fun invalidateContentCaches() {
        lessonIndexBuilt = false
        lessonPathCache.clear()
        lessonTitleCache.clear()
        bookChaptersCache.clear()
        cachedIndexJson = null
        headingsRootCache = null
        paragraphsRootCache = null
        cachedFullCuvJson = null
    }

    fun interceptWithRange(request: WebResourceRequest): WebResourceResponse? {
        val u = request.url ?: return null
        val baseResp = assetLoader.shouldInterceptRequest(u) ?: return null
        val rangeRaw = (request.requestHeaders["Range"] ?: request.requestHeaders["range"])?.trim()
        if (rangeRaw.isNullOrEmpty() || !rangeRaw.startsWith("bytes=", ignoreCase = true)) {
            return baseResp
        }
        val allBytes = runCatching { baseResp.data?.use { it.readBytes() } }.getOrNull() ?: return baseResp
        val total = allBytes.size
        if (total == 0) return baseResp
        val spec = rangeRaw.substring(6).substringBefore(',').trim()
        val parts = spec.split('-', limit = 2)
        var start: Int? = null
        var end: Int? = null
        if (parts.size == 2) {
            if (parts[0].isEmpty()) {
                val suffix = parts[1].toIntOrNull()
                if (suffix != null && suffix > 0) {
                    start = (total - suffix).coerceAtLeast(0)
                    end = total - 1
                }
            } else {
                val s = parts[0].toIntOrNull()
                if (s != null) {
                    start = s
                    end = if (parts[1].isEmpty()) total - 1 else parts[1].toIntOrNull()
                }
            }
        }
        val baseHeaders = HashMap<String, String>(baseResp.responseHeaders ?: NO_CACHE_HEADERS).apply {
            put("Accept-Ranges", "bytes")
            put("Access-Control-Allow-Origin", "*")
        }
        if (start == null || end == null || start < 0 || start >= total || end < start) {
            baseHeaders["Content-Range"] = "bytes */$total"
            baseHeaders["Content-Length"] = "0"
            return WebResourceResponse("text/plain", "utf-8", 416, "Range Not Satisfiable", baseHeaders, ByteArrayInputStream(ByteArray(0)))
        }
        val clampedEnd = end.coerceAtMost(total - 1)
        val slice = allBytes.copyOfRange(start, clampedEnd + 1)
        baseHeaders["Content-Range"] = "bytes $start-$clampedEnd/$total"
        baseHeaders["Content-Length"] = slice.size.toString()
        return WebResourceResponse(
            baseResp.mimeType,
            baseResp.encoding,
            206,
            "Partial Content",
            baseHeaders,
            ByteArrayInputStream(slice),
        )
    }

    override fun handle(path: String): WebResourceResponse? {
        val hit = engine.openBundleFile(path) ?: return null
        val (rel, stream) = hit
        val ext = rel.substringAfterLast('.', "").lowercase()
        val headers = if (IMMUTABLE_ASSET_RE.matches(rel)) IMMUTABLE_HEADERS else NO_CACHE_HEADERS
        return responseForExt("x.$ext", stream, headers)
    }

    private fun toJson(st: PackStoreEngine.UpdateStatus): JSONObject = JSONObject()
        .put("ok", st.ok)
        .put("status", st.status)
        .put("platform", "android")
        .put("bundleId", st.bundleId)
        .put("builtinId", st.builtinId)
        .put("pendingBundleId", st.pendingBundleId ?: JSONObject.NULL)
        .put("checkedAt", st.checkedAt ?: JSONObject.NULL)
        .put("channel", st.channel)
        .put("verified", st.verified)
        .put("shellProtocolVersion", SUPPORTED_SHELL_PROTOCOL)
        .put("quarantinedCount", st.quarantinedCount)
        .put("manual", st.manual)
        .put("readyToSwap", st.readyToSwap)
        .put("hostUpgradeNeeded", st.hostUpgradeNeeded)
        .put("quarantinedSkip", st.quarantinedSkip)
        .put("downloadedFiles", st.downloadedFiles)
        .put("reusedFiles", st.reusedFiles)
        .apply {
            if (st.error != null) put("message", st.error)
        }

    // ------------------------------------------------------------ local-content 零延迟拦截

    private inner class LocalContentHandler : WebViewAssetLoader.PathHandler {
        override fun handle(path: String): WebResourceResponse? {
            val rel = path.trimStart('/')
            if (!isSafeRelPath(rel.ifEmpty { "index.json" })) return null
            if (rel.isEmpty() || rel == "index.json" || rel == "data/index.json") {
                return jsonResponse(content.read("local-content/index.json") ?: buildLocalContentIndexJson())
            }
            val norm = if (rel.startsWith("data/")) rel.removePrefix("data/") else rel
            if (norm == "cuv.json") {
                buildFullCuvJson()?.let { return jsonResponse(it) }
                return null
            }
            if (norm.startsWith("meta/") && norm.endsWith(".json")) {
                val bookId = norm.removePrefix("meta/").removeSuffix(".json").uppercase()
                if (bookId.isNotEmpty()) buildBookMetaJson(bookId)?.let { return jsonResponse(it) }
                return null
            }
            if (rel.startsWith("data/")) {
                openContentAsset(norm)?.let { return responseForExt(norm, it) }
            }
            openContentAsset(rel)?.let { return responseForExt(rel, it) }

            val parts = norm.split('/')
            if (parts.size == 3 && (parts[0] == "bible" || parts[0] == "bible-en") && parts[2].endsWith(".json")) {
                val ch = parts[2].removeSuffix(".json").toIntOrNull()
                val ver = if (parts[0] == "bible-en") "web" else "cuv"
                if (ch != null && ch > 0) extractChapterArrayJson(ver, parts[1].uppercase(), ch)?.let { return jsonResponse(it) }
            }
            if (parts.size == 4 && parts[0] == "bible" && parts[3].endsWith(".json")) {
                val ch = parts[3].removeSuffix(".json").toIntOrNull()
                if (ch != null && ch > 0) extractChapterJson(parts[1], parts[2].uppercase(), ch)?.let { return jsonResponse(it) }
            }
            if (parts.size == 3 && parts[0] == "lessons" && parts[2].endsWith(".json")) {
                val ch = parts[2].removeSuffix(".json").toIntOrNull()
                if (ch != null && ch > 0) findLessonJson(parts[1].uppercase(), ch)?.let { return jsonResponse(it) }
            }
            return null
        }
    }

    private fun openContentAsset(rel: String): InputStream? {
        val local = File(File(context.filesDir, "content"), rel)
        if (local.isFile) return runCatching { FileInputStream(local) }.getOrNull()
        return runCatching { context.assets.open(rel) }.getOrNull()
    }

    private fun extractChapterArrayJson(ver: String, book: String, chapter: Int): String? {
        val cacheKey = "${ver.lowercase()}#$book"
        var chapters = bookChaptersCache[cacheKey]
        if (chapters == null) {
            val dir = when (ver.lowercase()) {
                "cuvs", "cuv" -> "cuv"
                "web" -> "web"
                else -> "bible/${ver.lowercase()}"
            }
            val raw = content.read("$dir/$book.json") ?: content.read("${ver.lowercase()}/$book.json") ?: return null
            chapters = runCatching { JSONObject(raw).optJSONArray("chapters") }.getOrNull() ?: return null
            bookChaptersCache.putIfAbsent(cacheKey, chapters)
        }
        val arr = chapters.optJSONArray(chapter - 1) ?: return null
        return arr.toString()
    }

    private fun extractChapterJson(ver: String, book: String, chapter: Int): String? {
        val arrRaw = extractChapterArrayJson(ver, book, chapter) ?: return null
        return JSONObject().put("version", ver).put("book", book).put("chapter", chapter).put("verses", JSONArray(arrRaw)).toString()
    }

    private fun ensureLessonIndex() {
        if (lessonIndexBuilt) return
        synchronized(lessonPathCache) {
            if (lessonIndexBuilt) return
            val booksArr = runCatching { JSONObject(content.read("cuv/_books.json") ?: "{}").optJSONArray("books") }.getOrNull()
            val nameToId = HashMap<String, String>()
            if (booksArr != null) {
                for (i in 0 until booksArr.length()) {
                    val b = booksArr.getJSONObject(i)
                    nameToId[b.getString("name")] = b.getString("id")
                }
            }
            for (p in content.list("lessons")) {
                runCatching {
                    val obj = JSONObject(content.read(p) ?: return@runCatching)
                    val passage = obj.getJSONObject("passage")
                    val bid = nameToId[passage.getString("book")] ?: return@runCatching
                    val startCh = passage.getJSONObject("start").getInt("chapter")
                    val endCh = passage.optJSONObject("end")?.optInt("chapter", startCh) ?: startCh
                    val title = obj.optString("title", "")
                    for (c in startCh..maxOf(startCh, endCh)) {
                        lessonPathCache.putIfAbsent("$bid#$c", p)
                        if (title.isNotEmpty()) lessonTitleCache.putIfAbsent("$bid.$c", title)
                    }
                }
            }
            lessonIndexBuilt = true
        }
    }

    private fun findLessonJson(bookId: String, chapter: Int): String? {
        ensureLessonIndex()
        val path = lessonPathCache["$bookId#$chapter"] ?: return null
        return content.read(path)
    }

    private fun buildLocalContentIndexJson(): String {
        cachedIndexJson?.let { return it }
        ensureLessonIndex()
        val booksArr = runCatching { JSONObject(content.read("cuv/_books.json") ?: "{}").optJSONArray("books") }.getOrNull() ?: JSONArray()
        val lesByBook = HashMap<String, MutableList<Int>>()
        for (k in lessonPathCache.keys) {
            val parts = k.split('#')
            if (parts.size == 2) {
                val ch = parts[1].toIntOrNull() ?: continue
                lesByBook.getOrPut(parts[0]) { mutableListOf() }.add(ch)
            }
        }
        val outBooks = JSONArray()
        var totalLessons = 0
        for (i in 0 until booksArr.length()) {
            val b = booksArr.getJSONObject(i)
            val id = b.getString("id")
            val les = (lesByBook[id] ?: emptyList()).distinct().sorted()
            totalLessons += les.size
            val item = JSONObject()
                .put("id", id)
                .put("name", b.optString("name", id))
                .put("short", b.optString("short", b.optString("name", id)))
                .put("group", b.optString("group", ""))
                .put("testament", b.optString("testament", if (i < 39) "OT" else "NT"))
                .put("chapters", b.optInt("chapters", 1))
                .put("les", JSONArray(les))
            outBooks.put(item)
        }
        val titlesObj = JSONObject()
        for ((k, v) in lessonTitleCache) titlesObj.put(k, v)
        val built = JSONObject()
            .put("n", totalLessons)
            .put("books", outBooks)
            .put("t", titlesObj)
            .toString()
        cachedIndexJson = built
        return built
    }

    private fun buildBookMetaJson(bookId: String): String? {
        if (headingsRootCache == null) {
            headingsRootCache = content.read("headings.json")?.let { runCatching { JSONObject(it) }.getOrNull() }
        }
        if (paragraphsRootCache == null) {
            paragraphsRootCache = content.read("paragraphs.json")?.let { runCatching { JSONObject(it) }.getOrNull() }
        }
        val h = headingsRootCache?.optJSONObject(bookId) ?: JSONObject()
        val p = paragraphsRootCache?.optJSONObject(bookId) ?: JSONObject()
        return JSONObject().put("h", h).put("p", p).toString()
    }

    private fun buildFullCuvJson(): String? {
        cachedFullCuvJson?.let { return it }
        val booksArr = runCatching { JSONObject(content.read("cuv/_books.json") ?: "{}").optJSONArray("books") }.getOrNull() ?: return null
        if (booksArr.length() < 60) return null
        val whole = JSONObject()
        var count = 0
        for (i in 0 until booksArr.length()) {
            val bid = booksArr.getJSONObject(i).optString("id", "")
            if (bid.isEmpty()) continue
            val raw = content.read("cuv/$bid.json") ?: continue
            val chs = runCatching { JSONObject(raw).optJSONArray("chapters") }.getOrNull() ?: continue
            whole.put(bid, chs)
            count++
        }
        if (count < 60) return null
        val out = whole.toString()
        cachedFullCuvJson = out
        return out
    }

    private fun jsonResponse(raw: String): WebResourceResponse =
        WebResourceResponse("application/json", "utf-8", 200, "OK", NO_CACHE_HEADERS, ByteArrayInputStream(raw.toByteArray()))

    private fun responseForExt(
        rel: String,
        stream: InputStream,
        headers: Map<String, String> = NO_CACHE_HEADERS,
    ): WebResourceResponse {
        val ext = rel.substringAfterLast('.', "").lowercase()
        val mime = MIME[ext] ?: "application/octet-stream"
        val encoding = if (ext in TEXT_EXTS) "utf-8" else null
        return WebResourceResponse(mime, encoding, 200, "OK", headers, stream)
    }

    private fun isSafeRelPath(p: String): Boolean =
        p.isNotEmpty() && !p.startsWith("/") && !p.contains('\\') && !p.contains('\u0000') &&
            p.split('/').all { it.isNotEmpty() && it != "." && it != ".." }
}
