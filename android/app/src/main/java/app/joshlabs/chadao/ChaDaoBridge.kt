// 用途：查到 Android 轻壳与静态内核的双向桥接（严格对齐 scripts/check-contracts.mjs 19 方法 + 5 事件）。
package app.joshlabs.chadao

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Base64
import android.webkit.JavascriptInterface
import androidx.core.content.FileProvider
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.Locale

class ChaDaoBridge(
    private val context: Context,
    private val packStore: PackStore,
    private val account: Account,
    private val host: HostCallbacks,
) {
    interface HostCallbacks {
        fun evalJs(script: String)
        fun setTab(tab: String)
        fun setTheme(mode: String)
        fun performHaptic(style: String)
        fun reloadPack()
        fun onBootHealthy()
        fun onBootFailed(reason: String)
        fun openAuthUrl(url: String)
        fun exitApp()
        fun requestNotificationPermission()
        fun clearWebCache()
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val content by lazy { Content(context) }
    private val store by lazy { Store(context, content) }
    private val reader by lazy { Reader(context) }
    private var fallbackTts: TextToSpeech? = null
    private var speechPlaying = false
    private var speechTickerJob: Job? = null

    @JavascriptInterface
    fun invoke(id: String, method: String, payloadJson: String) {
        val payload = runCatching {
            if (payloadJson.isBlank()) JSONObject() else JSONObject(payloadJson)
        }.getOrElse { JSONObject() }

        scope.launch {
            try {
                val res = dispatch(method, payload)
                resolve(id, true, res)
            } catch (t: Throwable) {
                resolve(id, false, JSONObject().put("error", t.message ?: "Bridge error"))
            }
        }
    }

    /** 供网页首帧内联脚本同步读取原生壳元数据，消除 onPageStarted 异步 evaluateJavascript 竞态。 */
    @JavascriptInterface
    fun shellInfo(): String {
        val versionName = runCatching {
            context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: "1.0"
        }.getOrDefault("1.0")
        return JSONObject()
            .put("platform", "android")
            .put("version", versionName)
            .put("pureWebShell", true)
            .put("shellProtocolVersion", PackStore.SUPPORTED_SHELL_PROTOCOL)
            .put("siteBase", "https://cd.askbible.me")
            .put("mediaBase", "https://chadao-media.askbible.me")
            .put("apiBase", "https://sync.askbible.me")
            .toString()
    }

    fun emit(event: String, data: JSONObject = JSONObject()) {
        val safeEvent = JSONObject.quote(event)
        host.evalJs("window.__chadaoEmit && window.__chadaoEmit($safeEvent, $data)")
    }

    fun emitTabSelected(tab: String) {
        emit("shell.tabSelected", JSONObject().put("tab", tab))
    }

    fun emitBackPressed() {
        emit("shell.backPressed", JSONObject().put("ts", System.currentTimeMillis()))
    }

    fun emitOpenRoute(route: String) {
        emit("shell.openRoute", JSONObject().put("route", route))
    }

    fun emitReadyToSwap(bundleId: String) {
        emit("pack.readyToSwap", JSONObject().put("bundleId", bundleId))
    }

    private fun resolve(id: String, ok: Boolean, result: JSONObject) {
        val qId = JSONObject.quote(id)
        val qJson = JSONObject.quote(result.toString())
        host.evalJs("window.__chadaoNativeResolve && window.__chadaoNativeResolve($qId, $ok, $qJson)")
    }

    private suspend fun dispatch(method: String, payload: JSONObject): JSONObject = when (method) {
        "content.listPacks" -> handleListPacks()
        "content.downloadPack" -> handleDownloadPack(payload)
        "content.removePack" -> handleRemovePack(payload)
        "speech.intent" -> handleSpeechIntent(payload)
        "shell.setTab" -> {
            val tab = payload.optString("tab", "home")
            host.setTab(tab)
            JSONObject().put("ok", true).put("tab", tab)
        }
        "shell.setTheme" -> {
            val mode = payload.optString("mode", "system")
            host.setTheme(mode)
            JSONObject().put("ok", true).put("mode", mode)
        }
        "shell.haptic" -> {
            host.performHaptic(payload.optString("style", "light"))
            JSONObject().put("ok", true)
        }
        "pack.status" -> packStore.statusJson()
        "pack.checkNow" -> handlePackCheckNow()
        "pack.commitSwap" -> {
            val swapped = packStore.commitSwap()
            if (swapped) host.reloadPack()
            JSONObject().put("ok", swapped).put("bundleId", packStore.currentBundleId)
        }
        "pack.bootHealthy" -> {
            host.onBootHealthy()
            JSONObject().put("ok", true).put("bundleId", packStore.currentBundleId)
        }
        "pack.bootFailed" -> {
            val reason = payload.optString("reason", "kernel_reported_failure")
            host.onBootFailed(reason)
            JSONObject().put("ok", true).put("rolledBack", true)
        }
        "pack.setChannel" -> {
            val ch = packStore.setChannel(payload.optString("channel", "stable"))
            JSONObject().put("ok", true).put("channel", ch)
        }
        "pack.clearCache" -> {
            host.clearWebCache()
            JSONObject().put("ok", true)
        }
        "auth.signIn" -> handleAuthSignIn(payload)
        "auth.getSession" -> sessionJson()
        "auth.setSession" -> handleAuthSetSession(payload)
        "auth.signOut" -> {
            account.signOut()
            JSONObject().put("ok", true)
        }
        "sys.setReminder" -> handleSetReminder(payload)
        "sys.shareImage" -> handleShareImage(payload)
        "sys.importLegacyData" -> withContext(Dispatchers.IO) {
            LegacyDataMigrator.exportForKernel(context, payload.optBoolean("force", false))
        }
        "storage.get" -> handleStorageGet(payload)
        "storage.set" -> handleStorageSet(payload)
        "sys.clipboard" -> handleClipboard(payload)
        "sys.openSettings" -> handleOpenSettings(payload)
        "shell.exitApp" -> {
            host.exitApp()
            JSONObject().put("ok", true)
        }
        "shell.openExternal" -> {
            val raw = payload.optString("url", "").trim()
            val low = raw.lowercase()
            if (low.startsWith("https://") || low.startsWith("http://") || low.startsWith("mailto:") || low.startsWith("tel:")) {
                host.openAuthUrl(raw)
                JSONObject().put("ok", true)
            } else {
                JSONObject().put("ok", false).put("error", "invalid_external_url")
            }
        }
        else -> throw IllegalArgumentException("Unsupported bridge method: $method")
    }

    private suspend fun handleListPacks(): JSONObject {
        if (content.available.isEmpty()) {
            content.refresh()
        }
        val arr = JSONArray()
        for (p in content.available) {
            arr.put(
                JSONObject()
                    .put("id", p.id)
                    .put("name", p.name)
                    .put("detail", p.detail)
                    .put("bytes", p.bytes)
                    .put("files", p.files)
                    .put("installed", content.isInstalled(p))
                    .put("needsUpdate", content.needsUpdate(p))
            )
        }
        if (arr.length() == 0) {
            arr.put(JSONObject().put("id", "cuv").put("name", "和合本（简体）").put("installed", true))
            arr.put(JSONObject().put("id", "web").put("name", "World English Bible").put("installed", true))
        }
        return JSONObject().put("packs", arr)
    }

    private suspend fun handleDownloadPack(payload: JSONObject): JSONObject {
        val id = payload.optString("id", "").trim()
        if (!Regex("^[A-Za-z0-9._-]{1,64}$").matches(id)) {
            return JSONObject().put("ok", false).put("error", "invalid_pack_id")
        }
        val downloadUrl = payload.optString("downloadUrl", "").trim()
        if (downloadUrl.isNotEmpty()) {
            val host = runCatching { Uri.parse(downloadUrl).host?.lowercase() }.getOrNull()
            val allowedHosts = setOf("chadao-media.askbible.me", "cd.askbible.me", "chadao-4fi.pages.dev")
            if (!downloadUrl.startsWith("https://", ignoreCase = true) || host !in allowedHosts) {
                return JSONObject().put("ok", false).put("id", id).put("error", "untrusted_download_host")
            }
            val direct = PackInfo(id = id, name = payload.optString("name", id).ifBlank { id }, url = downloadUrl)
            val ok = content.install(direct)
            if (ok) {
                store.reload()
                packStore.invalidateContentCaches()
            }
            return JSONObject().put("ok", ok).put("id", id)
        }

        if (content.available.isEmpty()) content.refresh()
        val target = content.available.firstOrNull { it.id == id }
            ?: return JSONObject().put("ok", false).put("id", id).put("error", content.error ?: "pack not found")
        val ok = content.install(target)
        if (ok) {
            store.reload()
            packStore.invalidateContentCaches()
        }
        return JSONObject().put("ok", ok).put("id", id)
    }

    private suspend fun handleRemovePack(payload: JSONObject): JSONObject {
        val id = payload.optString("id", "").trim()
        if (id != "__all__" && !Regex("^[A-Za-z0-9._-]{1,64}$").matches(id)) {
            return JSONObject().put("ok", false).put("error", "invalid_pack_id")
        }
        val ok = content.removeById(id)
        if (ok) {
            store.reload()
            packStore.invalidateContentCaches()
        }
        return JSONObject().put("ok", ok).put("id", id)
    }

    private fun handleSpeechIntent(payload: JSONObject): JSONObject {
        val action = payload.optString("action", "stop").lowercase()
        val rate = payload.optDouble("rate", 1.0).toFloat().coerceIn(0.5f, 2.5f)
        val bookId = payload.optString("book", "").uppercase()
        val chapter = payload.optInt("chapter", 0)
        val verse = payload.optInt("verse", 0)
        val text = payload.optString("text", "")
        val audioUrl = payload.optString("url", payload.optString("audioUrl", "")).trim()
        val seekSec = payload.optDouble("seekSec", -1.0)

        when (action) {
            "stop" -> {
                reader.stop()
                fallbackTts?.stop()
                speechPlaying = false
                stopSpeechTicker()
                emitSpeechState(false, bookId, chapter, verse, rate)
            }
            "pause" -> {
                reader.pause()
                fallbackTts?.stop()
                speechPlaying = false
                stopSpeechTicker()
                emitSpeechState(false, bookId, chapter, verse, rate)
            }
            "resume" -> {
                reader.resume()
                speechPlaying = reader.playing && !reader.paused
                if (speechPlaying) startSpeechTicker(rate) else stopSpeechTicker()
                emitSpeechState(speechPlaying, reader.bookId ?: bookId, if (reader.chapter > 0) reader.chapter else chapter, reader.verse ?: verse, rate)
            }
            "toggle" -> {
                reader.toggle()
                speechPlaying = reader.playing && !reader.paused
                if (speechPlaying) startSpeechTicker(rate) else stopSpeechTicker()
                emitSpeechState(speechPlaying, reader.bookId ?: bookId, if (reader.chapter > 0) reader.chapter else chapter, reader.verse ?: verse, rate)
            }
            "seek" -> {
                if (seekSec >= 0.0) {
                    reader.seekTo(seekSec)
                }
                emitSpeechState(reader.playing && !reader.paused, reader.bookId ?: bookId, if (reader.chapter > 0) reader.chapter else chapter, reader.verse ?: verse, rate)
            }
            "play" -> {
                reader.speed = rate
                if (audioUrl.startsWith("https://", ignoreCase = true)) {
                    reader.startExternalAudio(audioUrl, bookId, chapter, if (seekSec > 0.0) seekSec else 0.0)
                    speechPlaying = true
                    startSpeechTicker(rate)
                    emitSpeechState(true, bookId, chapter, verse, rate)
                } else {
                    val book = if (bookId.isNotBlank()) store.book(bookId) else null
                    if (book != null && chapter > 0 && text.isBlank()) {
                        reader.start(store, book, chapter, store.bibleMode)
                        speechPlaying = true
                        startSpeechTicker(rate)
                        emitSpeechState(true, book.id, chapter, verse, rate)
                    } else if (text.isNotBlank()) {
                        reader.stop()
                        stopSpeechTicker()
                        speakRawText(text, rate, bookId, chapter, verse)
                    } else {
                        return JSONObject().put("ok", false).put("error", "missing speech target")
                    }
                }
            }
            else -> return JSONObject().put("ok", false).put("error", "unknown speech action: $action")
        }
        return JSONObject().put("ok", true)
    }

    private fun speakRawText(text: String, rate: Float, book: String, chapter: Int, verse: Int) {
        val tts = fallbackTts ?: TextToSpeech(context) { status ->
            if (status == TextToSpeech.SUCCESS) {
                fallbackTts?.language = Locale.SIMPLIFIED_CHINESE
                fallbackTts?.setSpeechRate(rate)
                fallbackTts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "cd-utterance")
            }
        }.also { instance ->
            instance.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {
                    speechPlaying = true
                    emitSpeechState(true, book, chapter, verse, rate)
                }
                override fun onDone(utteranceId: String?) {
                    speechPlaying = false
                    emitSpeechState(false, book, chapter, verse, rate)
                }
                @Deprecated("deprecated")
                override fun onError(utteranceId: String?) {
                    speechPlaying = false
                    emitSpeechState(false, book, chapter, verse, rate)
                }
            })
            fallbackTts = instance
        }
        tts.setSpeechRate(rate)
        tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, "cd-utterance")
        speechPlaying = true
        emitSpeechState(true, book, chapter, verse, rate)
    }

    private fun startSpeechTicker(rate: Float) {
        speechTickerJob?.cancel()
        speechTickerJob = scope.launch {
            while (isActive) {
                delay(500)
                val active = reader.playing && !reader.paused
                emitSpeechState(active, reader.bookId.orEmpty(), reader.chapter, reader.verse ?: 0, rate)
                if (!reader.playing) {
                    speechPlaying = false
                    break
                }
            }
        }
    }

    private fun stopSpeechTicker() {
        speechTickerJob?.cancel()
        speechTickerJob = null
    }

    private fun emitSpeechState(playing: Boolean, book: String, chapter: Int, verse: Int, rate: Float) {
        val snap = JSONObject().put("playing", playing).put("paused", reader.paused).put("rate", rate.toDouble())
        if (book.isNotBlank()) snap.put("book", book)
        if (chapter > 0) snap.put("chapter", chapter)
        if (verse > 0) snap.put("verse", verse)
        if (reader.durationSec > 0.0 || reader.positionSec > 0.0) {
            snap.put("positionSec", reader.positionSec)
            snap.put("durationSec", reader.durationSec)
        }
        emit("speech.state", snap)
    }

    private suspend fun handlePackCheckNow(): JSONObject {
        val deferred = kotlinx.coroutines.CompletableDeferred<JSONObject>()
        packStore.check(manual = true) { res ->
            val pending = res.optString("pendingBundleId", "")
            if (res.optBoolean("readyToSwap", false) && pending.isNotBlank()) {
                emitReadyToSwap(pending)
            }
            deferred.complete(res)
        }
        return deferred.await()
    }

    private suspend fun handleAuthSignIn(payload: JSONObject): JSONObject {
        val provider = payload.optString("provider", "email").lowercase()
        if (provider != "email") {
            return JSONObject().put("ok", false).put("code", "email_only").put("error", "unsupported_provider")
        }
        val email = payload.optString("email", "").trim()
        val code = payload.optString("code", "").trim()
        val pendingId = payload.optString("pendingId", "").trim()
        if (code.isNotBlank()) {
            val err = account.signInWithCode(email, code)
            return if (err == null) sessionJson().put("ok", true) else JSONObject().put("ok", false).put("error", err)
        }
        if (pendingId.isNotBlank()) {
            return when (account.pollEmailLink(pendingId)) {
                LinkPoll.DONE -> sessionJson().put("ok", true)
                LinkPoll.PENDING -> JSONObject().put("ok", true).put("pending", true)
                LinkPoll.EXPIRED -> JSONObject().put("ok", false).put("expired", true)
                    .put("error", tr("确认链接已失效，请重新发一个"))
            }
        }
        if (email.isBlank()) return JSONObject().put("ok", false).put("error", "missing email")
        val r = account.sendCode(email)
        if (r.error != null) return JSONObject().put("ok", false).put("error", r.error)
        return JSONObject().put("ok", true).put("sent", true)
            .put("pendingId", r.pendingId ?: JSONObject.NULL).put("pick", r.pick ?: JSONObject.NULL)
    }

    private fun handleAuthSetSession(payload: JSONObject): JSONObject {
        val token = payload.optString("token", "")
        val u = payload.optJSONObject("user")
        val uid = u?.optString("id", "").orEmpty()
        val email = u?.optString("email", "").orEmpty()
        if (token.isBlank() || uid.isBlank() || email.isBlank()) {
            return JSONObject().put("ok", false).put("error", "invalid_session")
        }
        val name = u?.optString("name", "").orEmpty().ifBlank { email.substringBefore('@') }
        val expiresAt = payload.optString("expiresAt", "")
        account.applyExternalSession(token, uid, email, name, expiresAt)
        return sessionJson().put("ok", true)
    }

    private fun sessionJson(): JSONObject = JSONObject()
        .put("signedIn", account.signedIn)
        .put("token", account.accessToken() ?: JSONObject.NULL)
        .put("user", if (account.signedIn) {
            JSONObject()
                .put("id", account.userId ?: "")
                .put("email", account.email ?: "")
                .put("name", account.name ?: "")
        } else JSONObject.NULL)

    private suspend fun handleSetReminder(payload: JSONObject): JSONObject = withContext(Dispatchers.IO) {
        withContext(Dispatchers.Main) { host.requestNotificationPermission() }
        val items = payload.optJSONArray("notifications")
        if (items != null) {
            PlanNotify.ensureChannel(context)
            val am = context.getSystemService(android.app.AlarmManager::class.java)
            val nPrefs = context.getSharedPreferences("chadao_web_notify_prefs", Context.MODE_PRIVATE)
            val prevRaw = nPrefs.getString("cd_web_notify_ids", "").orEmpty()
            for (rawId in prevRaw.split(',')) {
                val oldId = rawId.trim().toIntOrNull() ?: continue
                val oldPi = android.app.PendingIntent.getBroadcast(
                    context,
                    oldId,
                    Intent(context, ReminderReceiver::class.java),
                    android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_NO_CREATE,
                )
                if (oldPi != null) {
                    runCatching { am?.cancel(oldPi) }
                    oldPi.cancel()
                }
            }
            val newIds = mutableListOf<Int>()
            var count = 0
            val now = System.currentTimeMillis()
            for (i in 0 until items.length()) {
                val obj = items.optJSONObject(i) ?: continue
                val title = obj.optString("title", "").trim()
                val body = obj.optString("body", "").trim()
                val at = obj.optLong("timestampMs", 0L)
                if (title.isEmpty() || at <= now) continue
                val route = obj.optString("route", "").takeIf { ChaDaoDeepLinkParser.isSafeRoute(it) }
                val nid = (title + body + at).hashCode() and 0x7FFFFFFF
                val intent = Intent(context, ReminderReceiver::class.java).apply {
                    putExtra("title", title)
                    putExtra("body", body)
                    putExtra("id", nid)
                    if (route != null) putExtra("route", route)
                }
                val pi = android.app.PendingIntent.getBroadcast(
                    context,
                    nid,
                    intent,
                    android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT,
                )
                runCatching { am?.set(android.app.AlarmManager.RTC_WAKEUP, at, pi) }
                newIds.add(nid)
                count++
            }
            nPrefs.edit()
                .putString("cd_web_notify_ids", newIds.joinToString(","))
                .putString("cd_web_notify_payload", items.toString())
                .apply()
            return@withContext JSONObject().put("ok", true).put("scheduled", count)
        }
        val user = UserData(context)
        PlanNotify.refresh(context, user)
        val plansCount = payload.optJSONArray("plans")?.length() ?: user.planList.size
        JSONObject().put("ok", true).put("plansCount", plansCount)
    }

    private fun handleShareImage(payload: JSONObject): JSONObject {
        val dataUrl = payload.optString("dataUrl", "")
        val base64Direct = payload.optString("base64", "")
        val fileContent = payload.optString("fileContent", "")
        val text = payload.optString("text", "")
        val title = payload.optString("title", "查到分享")
        val mimeType = payload.optString("mimeType", "").trim().ifBlank {
            if (fileContent.isNotEmpty()) "text/plain" else "image/png"
        }
        val defaultName = if (fileContent.isNotEmpty()) "chadao-export.txt" else "chadao-share.png"
        val rawName = payload.optString("fileName", defaultName)
        val safeName = rawName.substringAfterLast('/').replace(Regex("[^A-Za-z0-9._\\u4e00-\\u9fa5-]"), "_").ifBlank { defaultName }

        val fileBytes: ByteArray? = when {
            dataUrl.isNotBlank() -> {
                val base64Part = dataUrl.substringAfter("base64,", dataUrl)
                runCatching { Base64.decode(base64Part, Base64.DEFAULT) }.getOrNull()
                    ?: return JSONObject().put("ok", false).put("error", "invalid image base64")
            }
            base64Direct.isNotBlank() -> {
                runCatching { Base64.decode(base64Direct, Base64.DEFAULT) }.getOrNull()
                    ?: return JSONObject().put("ok", false).put("error", "invalid base64")
            }
            fileContent.isNotEmpty() -> fileContent.toByteArray(Charsets.UTF_8)
            else -> null
        }

        if (fileBytes != null) {
            val dir = File(context.cacheDir, "share").apply { mkdirs() }
            val file = File(dir, safeName).apply { writeBytes(fileBytes) }
            val uri: Uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
            val send = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                if (text.isNotBlank()) putExtra(Intent.EXTRA_TEXT, text)
                clipData = ClipData.newRawUri(title, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            context.startActivity(Intent.createChooser(send, title).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            return JSONObject().put("ok", true)
        }

        if (text.isNotBlank()) {
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_SUBJECT, title)
                putExtra(Intent.EXTRA_TEXT, text)
            }
            context.startActivity(Intent.createChooser(send, title).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            return JSONObject().put("ok", true)
        }

        return JSONObject().put("ok", false).put("error", "nothing to share")
    }

    private fun handleOpenSettings(payload: JSONObject): JSONObject {
        val section = payload.optString("section", "").lowercase()
        val opened = if (section == "notifications" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            runCatching {
                context.startActivity(
                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            }.isSuccess
        } else {
            false
        }
        if (opened) return JSONObject().put("ok", true)
        val fallbackOk = runCatching {
            context.startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${context.packageName}"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        }.isSuccess
        return JSONObject().put("ok", fallbackOk)
    }

    private suspend fun handleStorageGet(payload: JSONObject): JSONObject = withContext(Dispatchers.IO) {
        val key = payload.optString("key", "").trim()
        if (!Regex("^[A-Za-z0-9._-]{1,64}$").matches(key)) {
            return@withContext JSONObject().put("ok", false).put("error", "invalid_storage_key")
        }
        val file = File(File(context.filesDir, "chadao-kv"), "$key.json")
        if (!file.isFile) {
            return@withContext JSONObject().put("ok", true).put("value", JSONObject.NULL)
        }
        val text = runCatching { file.readText(Charsets.UTF_8) }.getOrNull()
        JSONObject().put("ok", true).put("value", text ?: JSONObject.NULL)
    }

    private suspend fun handleStorageSet(payload: JSONObject): JSONObject = withContext(Dispatchers.IO) {
        val key = payload.optString("key", "").trim()
        if (!Regex("^[A-Za-z0-9._-]{1,64}$").matches(key)) {
            return@withContext JSONObject().put("ok", false).put("error", "invalid_storage_key")
        }
        val dir = File(context.filesDir, "chadao-kv").apply { mkdirs() }
        val file = File(dir, "$key.json")
        val raw = payload.opt("value")
        if (raw == null || raw == JSONObject.NULL) {
            file.delete()
            return@withContext JSONObject().put("ok", true)
        }
        val text = when (raw) {
            is String -> raw
            else -> raw.toString()
        }
        val bytes = text.toByteArray(Charsets.UTF_8)
        if (bytes.size > 20 * 1024 * 1024) {
            return@withContext JSONObject().put("ok", false).put("error", "storage_limit_exceeded")
        }
        val tmp = File(dir, "$key.${java.util.UUID.randomUUID()}.tmp")
        tmp.writeBytes(bytes)
        if (!tmp.renameTo(file)) {
            file.writeBytes(bytes)
            tmp.delete()
        }
        JSONObject().put("ok", true)
    }

    private fun handleClipboard(payload: JSONObject): JSONObject {
        val mgr = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
            ?: return JSONObject().put("ok", false).put("error", "clipboard_unavailable")
        val action = payload.optString("action", "write").lowercase()
        if (action == "read") {
            val txt = mgr.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(context)?.toString().orEmpty()
            return JSONObject().put("ok", true).put("text", txt)
        }
        val text = payload.optString("text", "")
        mgr.setPrimaryClip(ClipData.newPlainText("查到", text))
        return JSONObject().put("ok", true)
    }

    fun destroy() {
        stopSpeechTicker()
        reader.stop()
        fallbackTts?.stop()
        fallbackTts?.shutdown()
        fallbackTts = null
        scope.cancel()
    }
}
