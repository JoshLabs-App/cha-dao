package app.joshlabs.chadao

import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.provider.Settings
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

// MARK: - 应用内更新
//
// 安卓不走商店，所以发版之后得自己告诉用户（Josh 2026-09-23：「发版，用户可以自动收到更新，
// 点确认，就下载安装」）。链路是现成的：`~/bin/deploy_android.py` 每次发版都会把
// **version.json** 和 **chadao-latest.apk** 传到同一个桶，这里只要去读那份 json 就行。
//
//     {"version":"1.0.0","versionCode":2,"apkUrl":"…/chadao-latest.apk","notes":"…"}
//
// 流程：打开或切回 App → 悄悄拉一次 version.json（1 小时内不重复拉）→ 比 versionCode →
// 比装着的新就弹一次 → 用户点「立即更新」→ 下载到 App 自己的外部目录 → 调系统安装器。
// 全程只多要一个 `REQUEST_INSTALL_PACKAGES` 权限；APK 落在
// `getExternalFilesDir()` 下，通过 FileProvider 交给安装器，不需要存储权限。

@Serializable
data class Release(
    val version: String = "",
    val versionCode: Int = 0,
    val apkUrl: String = "",
    val fallbackApkUrl: String = "",
    val sha256: String = "",
    val downloadUrl: String = "",
    val date: String = "",
    val notes: String = "",
)

class Updater(private val ctx: Context, private val prefs: SharedPreferences) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    /** 给界面用的「点一下就开始」入口——下载是挂起函数，按钮不能直接调 */
    fun startCheck(manual: Boolean) { scope.launch { check(manual) } }
    fun startDownload(r: Release) { scope.launch { downloadAndInstall(r) } }

    /** 查到的新版本；为 null 就是没有新版（或还没查） */
    var found by mutableStateOf<Release?>(null)
        private set

    /** 下载进度 0–100；-1 表示没在下载 */
    var progress by mutableIntStateOf(-1)
        private set

    /** 一句话状态：没有新版、下载失败、要先给权限之类 */
    var message by mutableStateOf<String?>(null)

    var checking by mutableStateOf(false)
        private set

    /** 装着的是第几版 */
    val installedCode: Long
        get() = runCatching {
            ctx.packageManager.getPackageInfo(ctx.packageName, 0).longVersionCode
        }.getOrDefault(0L)

    /**
     * 拉一次清单。`manual = false` 是开 App / 切回 App 时的自动检查——1 小时内只查一次，
     * 也不报「已经是最新版」，免得每次打开都打扰。
     */
    suspend fun check(manual: Boolean) {
        if (checking) return
        val now = System.currentTimeMillis()
        if (!manual && now - prefs.getLong(LAST_CHECK, 0L) < INTERVAL) return
        checking = true
        message = null
        sweep()
        try {
            val r = withContext(Dispatchers.IO) {
                runCatching { json.decodeFromString<Release>(get(FEED)) }.getOrNull()
                    ?: runCatching { json.decodeFromString<Release>(get(FALLBACK_FEED)) }.getOrNull()
            }
            prefs.edit().putLong(LAST_CHECK, now).apply()
            when {
                r == null -> if (manual) message = tr("查不到更新，检查一下网络")
                r.versionCode > installedCode -> {
                    // 这一版用户点过「以后再说」就不再自动弹；手动查还是要给他看
                    if (manual || prefs.getInt(SKIPPED, 0) != r.versionCode) found = r
                }
                else -> if (manual) message = tr("已经是最新版（{0}）", r.version)
            }
        } finally {
            checking = false
        }
    }

    /**
     * 清掉装完之后留下的安装包。一个 APK 20M，不扫的话每更新一次就在用户机器上多压 20M。
     * 只删「版本号不比现在装着的新」的那些——正在下的那个不会被误删。
     */
    private fun sweep() {
        val dir = ctx.getExternalFilesDir(null) ?: return
        dir.listFiles { f -> f.name.startsWith("chadao-") && f.name.endsWith(".apk") }?.forEach { f ->
            val code = f.name.removePrefix("chadao-").removeSuffix(".apk").toLongOrNull() ?: return@forEach
            if (code <= installedCode) f.delete()
        }
    }

    /** 这一版先不装，下次开 App 不用再弹 */
    fun skip() {
        found?.let { prefs.edit().putInt(SKIPPED, it.versionCode).apply() }
        found = null
    }

    fun dismiss() {
        found = null
        progress = -1
    }

    /** 下载 APK，完成后检验 SHA-256（若声明）并调系统安装器 */
    suspend fun downloadAndInstall(r: Release) {
        progress = 0
        message = null
        val file = File(ctx.getExternalFilesDir(null), "chadao-${r.versionCode}.apk")
        val candidates = buildList {
            if (r.apkUrl.isNotBlank()) add(r.apkUrl)
            if (r.fallbackApkUrl.isNotBlank()) add(r.fallbackApkUrl)
            if (r.apkUrl.contains("chadao-media.askbible.me")) {
                add(r.apkUrl.replace("https://chadao-media.askbible.me", "https://chadao-4fi.pages.dev"))
            }
        }.distinct()
        val ok = withContext(Dispatchers.IO) {
            var downloaded = false
            for (urlStr in candidates) {
                val success = runCatching {
                    val c = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                        connectTimeout = 15_000
                        readTimeout = 60_000
                    }
                    c.inputStream.use { input ->
                        val total = c.contentLengthLong
                        file.outputStream().use { out ->
                            val buf = ByteArray(64 * 1024)
                            var read = 0L
                            while (true) {
                                val n = input.read(buf)
                                if (n < 0) break
                                out.write(buf, 0, n)
                                read += n
                                if (total > 0) progress = ((read * 100) / total).toInt()
                            }
                        }
                    }
                    true
                }.getOrElse { false }
                if (success && file.isFile && file.length() > 0) {
                    val expectedSha = r.sha256.trim().lowercase()
                    if (expectedSha.isEmpty() || sha256File(file) == expectedSha) {
                        downloaded = true
                        break
                    }
                    file.delete()
                } else {
                    file.delete()
                }
            }
            downloaded
        }
        progress = -1
        if (!ok) {
            file.delete()
            message = tr("下载或校验失败，可以到 {0} 手动装", r.downloadUrl.ifEmpty { tr("下载页") })
            return
        }
        install(file)
    }

    private fun sha256File(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        val buf = ByteArray(64 * 1024)
        file.inputStream().use { ins ->
            while (true) {
                val n = ins.read(buf)
                if (n < 0) break
                md.update(buf, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    /**
     * 交给系统安装器。安卓 8 起每个 App 要单独拿「安装未知应用」的许可，
     * 没有就先把用户送到那个设置页，回来再点一次。
     */
    fun install(file: File) {
        if (!ctx.packageManager.canRequestPackageInstalls()) {
            message = tr("请先允许「查到」安装应用，然后回来再点一次")
            runCatching {
                ctx.startActivity(
                    Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${ctx.packageName}"))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            }
            return
        }
        val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.fileprovider", file)
        runCatching {
            ctx.startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        }.onFailure { message = tr("打不开安装器，可以到下载页手动装") }
    }

    private fun get(url: String): String =
        (URL(url).openConnection() as HttpURLConnection).run {
            connectTimeout = 10_000
            readTimeout = 15_000
            inputStream.bufferedReader().use { it.readText() }
        }

    companion object {
        const val FEED = "https://chadao-media.askbible.me/version.json"
        private const val FALLBACK_FEED = "https://chadao-4fi.pages.dev/version.json"
        private const val LAST_CHECK = "updateLastCheck"
        private const val SKIPPED = "updateSkipped"
        private const val INTERVAL = 60 * 60 * 1000L
    }
}

val LocalUpdater = staticCompositionLocalOf<Updater> { error("no updater") }

/**
 * 更新弹窗。挂在根上，四个 tab 哪一页都能弹。
 * 下载中不给关——中途关掉只会留一个下不完的文件。
 */
@Composable
fun UpdateDialog() {
    val up = LocalUpdater.current
    val r = up.found
    val downloading = up.progress >= 0

    if (r != null) {
        AlertDialog(
            onDismissRequest = { if (!downloading) up.dismiss() },
            title = {
                Text(tr("有新版本 {0}", r.version), fontSize = 18.sp,
                     fontWeight = FontWeight.SemiBold, fontFamily = Ming, color = Palette.ink)
            },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    if (r.notes.isNotBlank()) {
                        Text(r.notes, fontSize = 14.sp, fontFamily = Song, color = Palette.ink2)
                    }
                    if (downloading) {
                        LinearProgressIndicator(
                            progress = { up.progress / 100f },
                            modifier = Modifier.fillMaxWidth(),
                            color = Palette.clayD,
                        )
                        Text(tr("正在下载 {0}%", up.progress), fontSize = 13.sp,
                             fontFamily = Song, color = Palette.ink2)
                    }
                    up.message?.let {
                        Text(it, fontSize = 13.sp, fontFamily = Song, color = Palette.clayD)
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { up.startDownload(r) }, enabled = !downloading) {
                    Text(if (downloading) tr("下载中…") else tr("立即更新"),
                         fontFamily = Song, color = Palette.clayD)
                }
            },
            dismissButton = {
                if (!downloading) TextButton(onClick = { up.skip() }) {
                    Text(tr("以后再说"), fontFamily = Song, color = Palette.ink2)
                }
            },
            containerColor = Palette.card,
        )
    }
}
