package app.joshlabs.chadao

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

// MARK: - 圣经版本（和 iOS 的 Bible.swift 一一对应，苹果为准）
//
// 版本清单来自 assets 里的 `versions.json`（`scripts/import_versions.py` 生成、
// `scripts/sync-app-data.sh` 同步过来）。三类来源：
//
// - **随包**（path = cuv / web）：assets 里一直有。
// - **内容包**（path = bible/cuvt、bible/kjv）：在「内容库」里下载。
//   **不打进 APK** —— 共 7.5M。
// - **联网**（online = true）：NIV / ESV 这类版权译本，**只联网读、不落盘**。
//   走 Cloudflare 代理，key 在 Worker 的 secret 里，不在客户端。

@Serializable
data class BibleVersion(
    val id: String,
    val name: String,
    val lang: String = "",
    val detail: String = "",
    /** 有没有真人朗读的录音（只有和合本有）。没有的版本回落系统语音。 */
    val audio: Boolean = false,
    val online: Boolean = false,
    /** 本地版本的目录，联网版本没有 */
    val path: String? = null,
    /** 版权译本的署名。**必须随经文一起显示**，这是授权条件。 */
    val notice: String? = null,
) {
    val isBundled: Boolean get() = path == "cuv" || path == "web"
}

@Serializable
private data class VersionsFile(
    val versions: List<BibleVersion> = emptyList(),
    val proxy: String = "",
    val maxSpan: Int = 40,
)

class BibleCatalog(private val content: Content) {
    private val file: VersionsFile = runCatching {
        json.decodeFromString<VersionsFile>(content.read("versions.json") ?: "")
    }.getOrDefault(VersionsFile())

    val all: List<BibleVersion> get() = file.versions
    val proxy: String get() = file.proxy.ifEmpty { "https://chadao-bible.askbible.me" }

    /** 一次最多问多少节。联网版本一节一个上游请求，代理那边有上限。 */
    val maxSpan: Int get() = if (file.maxSpan > 0) file.maxSpan else 40

    fun find(id: String): BibleVersion? = all.firstOrNull { it.id == id }

    /** 装好了的版本：随包的和联网的一直在；内容包的要文件真的在才算。 */
    val installed: List<BibleVersion>
        get() = all.filter { v ->
            if (v.online || v.isBundled) true
            else v.path?.let { content.read("$it/JHN.json") != null } ?: false
        }

    companion object {
        const val DEFAULT_PRIMARY = "cuvs"
        const val DEFAULT_PARALLEL = "web"
    }
}

// MARK: - 联网版本
//
// **不落盘**：只在内存里留着，App 一关就没了。版权译本的授权条件就是联网读取、
// 不做离线副本、不批量缓存，所以这里刻意没有写文件那一步，**不要加**。
//
// **为什么按节区间问**：上游没有「一次拿回整章逐节文本」的端点，代理那边一节要打一个
// 上游请求，Workers 单次请求有子请求上限，整章（诗篇 119 有 176 节）会爆。
// 我们本地有和合本，**知道这一章有多少节**，所以自己切段问。

@Serializable private data class Chunk(val verses: List<String> = emptyList(), val copyright: String = "")

class OnlineBible(private val catalog: BibleCatalog) {
    /** key: "版本|书卷|章" */
    private val cache = mutableStateMapOf<String, List<String>>()
    private val loading = mutableStateMapOf<String, Boolean>()
    val failed = mutableStateMapOf<String, String>()

    companion object {
        fun key(vid: String, book: String, ch: Int) = "$vid|$book|$ch"
    }

    fun isLoading(vid: String, book: String, ch: Int) = loading[key(vid, book, ch)] == true

    /** 取一章。**还没取到就返回 null**，取回来 Compose 状态变了界面自己重组。 */
    fun verses(vid: String, book: String, chapter: Int, verseCount: Int): List<String>? {
        val k = key(vid, book, chapter)
        cache[k]?.let { return it }
        if (verseCount <= 0 || loading[k] == true) return null
        loading[k] = true
        scope.launch { fetch(vid, book, chapter, verseCount, k) }
        return null
    }

    private val scope = kotlinx.coroutines.CoroutineScope(
        kotlinx.coroutines.SupervisorJob() + Dispatchers.Main
    )

    private suspend fun fetch(vid: String, book: String, chapter: Int, verseCount: Int, k: String) {
        try {
            val out = mutableListOf<String>()
            var from = 1
            while (from <= verseCount) {
                val to = minOf(from + catalog.maxSpan - 1, verseCount)
                val url = "${catalog.proxy}/v1/verses?v=${enc(vid)}&book=${enc(book)}" +
                          "&ch=$chapter&from=$from&to=$to"
                val body = withContext(Dispatchers.IO) {
                    (URL(url).openConnection() as HttpURLConnection).run {
                        connectTimeout = 15000; readTimeout = 30000
                        try {
                            if (responseCode != 200) null
                            else inputStream.bufferedReader().use { it.readText() }
                        } finally { disconnect() }
                    }
                } ?: run { failed[k] = tr("取不到经文，稍后再试"); return }
                val chunk = runCatching { json.decodeFromString<Chunk>(body) }.getOrNull()
                    ?: run { failed[k] = tr("返回的内容看不懂"); return }
                out += chunk.verses
                // 上游那一章没这么多节：拿到多少算多少
                if (chunk.verses.size < to - from + 1) break
                from = to + 1
            }
            if (out.isEmpty()) { failed[k] = tr("这一章没有内容"); return }
            failed.remove(k)
            cache[k] = out
        } catch (e: Exception) {
            failed[k] = tr("网络不通，稍后再试")
        } finally {
            loading[k] = false
        }
    }

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")
}

// MARK: - 版本选择器
//
// 挂在「字号 / 外观 / 经文 / 排版」那个菜单里，和 iOS 一样——
// 凡是有那个菜单的页面都能换版本，不用专门跑一趟设置。

@Composable
fun VersionPickerRows() {
    val store = LocalStore.current
    val list = store.catalog.installed
    // 只有一个版本可选时不摆出来占地方
    if (list.size <= 1) return
    HorizontalDivider(Modifier.padding(vertical = 4.dp), color = Palette.edge)
    // 选完要落盘，否则重启回默认（`persistVersions()` 写 SharedPreferences）
    VersionRow(tr("主版本"), list, store.primaryID) { store.primaryID = it; store.persistVersions() }
    // 选了对照版本就顺手把两栏打开——Josh 2026-09-23：「对照版本选了，也没一起展示」。
    // 只在当前是「只看主版本」时才自动切；已经是两栏或只看对照的，尊重他的选择。
    VersionRow(tr("对照版本"), list, store.parallelID) {
        store.parallelID = it
        store.persistVersions()
        if (store.bibleMode == BibleMode.zh) store.bibleMode = BibleMode.both
    }
}

@Composable
private fun VersionRow(
    title: String,
    list: List<BibleVersion>,
    current: String,
    onPick: (String) -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    val now = list.firstOrNull { it.id == current }
    Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp)
            .clickable { open = true },
        verticalAlignment = Alignment.CenterVertically) {
        Text(title, fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
        Spacer(Modifier.weight(1f))
        Text(tr(now?.name ?: current), fontSize = 14.sp, color = Palette.clayD, fontFamily = Song)
    }
    // 版本现在有 12 个（2026-09-24 加了当代译本 / 中文标准译本 / 和修）。
    // 这是**挂在 Aa 菜单里的二级菜单**，不给高度上限的话整条会顶出屏幕；
    // 给了上限 M3 的 DropdownMenu 内部自带 verticalScroll，就能滚。
    DropdownMenu(
        expanded = open,
        onDismissRequest = { open = false },
        modifier = Modifier.heightIn(max = 400.dp),
    ) {
        for (v in list) {
            DropdownMenuItem(
                text = {
                    Column {
                        Text(tr(v.name), fontSize = 15.sp, fontFamily = Song,
                             color = if (v.id == current) Palette.clayD else Palette.ink)
                        if (v.online) Text(tr("联网读取"), fontSize = 11.sp, color = Palette.ink2, fontFamily = Song)
                    }
                },
                onClick = { onPick(v.id); open = false },
            )
        }
    }
}

// MARK: - 版权署名
//
// **版权译本的署名必须随经文一起显示**，这是授权条件，不由界面决定显不显示。
// 所以这一行不加开关、不能收起。只有真的在读版权译本时才出现。

@Composable
fun BibleNotice(versionIDs: List<String>) {
    val store = LocalStore.current
    val notices = versionIDs.mapNotNull { store.catalog.find(it)?.notice }.distinct()
    if (notices.isEmpty()) return
    Column(Modifier.fillMaxWidth().padding(top = 10.dp, start = 4.dp, end = 4.dp),
           verticalArrangement = Arrangement.spacedBy(6.dp)) {
        for (n in notices) {
            Text(n, fontSize = 11.sp, color = Palette.ink2, fontFamily = Song, lineHeight = 16.sp)
        }
    }
}

// MARK: - 联网版本的状态
//
// 联网版本要等网络，中间那几百毫秒不能是一片空白——不然像是坏了。

@Composable
fun OnlineVerseStatus(version: String, book: BookInfo, chapter: Int) {
    val store = LocalStore.current
    val v = store.catalog.find(version) ?: return
    if (!v.online) return
    val k = OnlineBible.key(version, book.id, chapter)
    val err = store.online.failed[k]
    when {
        err != null -> Text(err, fontSize = 13.sp, color = Palette.clayD, fontFamily = Song,
                            modifier = Modifier.fillMaxWidth().padding(vertical = 12.dp))
        store.online.isLoading(version, book.id, chapter) -> Row(
            Modifier.fillMaxWidth().padding(vertical = 12.dp),
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            CircularProgressIndicator(Modifier.size(16.dp), color = Palette.clayD, strokeWidth = 2.dp)
            Spacer(Modifier.width(8.dp))
            Text(tr("正在取 {0}…", tr(v.name)), fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
        }
    }
}
