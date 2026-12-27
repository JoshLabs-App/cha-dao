package app.joshlabs.chadao

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

// MARK: - 更多 App（几个圣经类 App 互相推介；参照 AskBible D-42，和 iOS SiblingApps.swift 一致）
//
// 清单是四个 App 共用的一份 JSON：线上 askbible-media/sibling-apps/apps.json
// （真源在 AskBible 仓库 data/sibling-apps/apps.json，改清单在那边改，**不在本项目改**）。
// assets 带一份兜底（sibling-apps.json + sibling-apps/<id>.png）。先用上次缓存，没有用兜底；显示时去掉自己（chadao）。

data class SiblingApp(
    val id: String,
    val icon: String?,
    val name: Map<String, String>,
    val tagline: Map<String, String>,
    val googlePlay: String?,
    val android: String?,
    val web: String?,
) {
    /** 安卓上点这一行去哪：上了 Play 去 Play；没上的去网页版 / 官网，不直接给 APK 下载页（Play 政策） */
    val androidTarget: String? get() = googlePlay ?: web ?: android
}

class SiblingAppsCatalog(val page: Map<String, Map<String, String>>, val apps: List<SiblingApp>) {
    companion object {
        const val SELF_ID = "chadao"
        private const val REMOTE = "https://media.askbible.me/sibling-apps/apps.json"

        /** 本 App 界面只有中 / 英（Lang），清单是 zh-CN / zh-TW / en 三语 */
        fun pick(m: Map<String, String>?): String {
            val key = if (Lang.isEnglish) "en" else "zh-CN"
            return m?.get(key) ?: m?.get("zh-CN") ?: m?.get("en") ?: m?.values?.firstOrNull() ?: ""
        }

        private fun cacheFile(ctx: Context) = File(ctx.cacheDir, "sibling-apps.json")

        fun parse(text: String): SiblingAppsCatalog? = runCatching {
            val o = JSONObject(text)
            fun map(j: JSONObject?): Map<String, String> =
                j?.keys()?.asSequence()?.associateWith { j.getString(it) } ?: emptyMap()
            val page = o.optJSONObject("page")
            val pageMap = page?.keys()?.asSequence()?.associateWith { map(page.optJSONObject(it)) } ?: emptyMap()
            val arr = o.getJSONArray("apps")
            val apps = (0 until arr.length()).map { i ->
                val a = arr.getJSONObject(i)
                fun s(k: String) = a.optString(k).takeIf { it.isNotBlank() }
                SiblingApp(a.getString("id"), s("icon"), map(a.optJSONObject("name")), map(a.optJSONObject("tagline")),
                           s("googlePlay"), s("android"), s("web"))
            }
            SiblingAppsCatalog(pageMap, apps)
        }.getOrNull()

        fun local(ctx: Context): SiblingAppsCatalog? {
            cacheFile(ctx).takeIf { it.exists() }?.readText()?.let { parse(it) }?.let { return it }
            return runCatching { ctx.assets.open("sibling-apps.json").bufferedReader().use { it.readText() } }
                .getOrNull()?.let { parse(it) }
        }

        suspend fun fetchRemote(ctx: Context): SiblingAppsCatalog? = withContext(Dispatchers.IO) {
            runCatching {
                val c = URL(REMOTE).openConnection() as HttpURLConnection
                c.connectTimeout = 8000; c.readTimeout = 8000; c.useCaches = false
                try {
                    if (c.responseCode != 200) return@runCatching null
                    val text = c.inputStream.bufferedReader().use { it.readText() }
                    parse(text)?.also { cacheFile(ctx).writeText(text) }
                } finally { c.disconnect() }
            }.getOrNull()
        }
    }
}

/** 「我的」最下面的一节，样子跟上面几段一样：小标题 + 一张卡片、一行一个，整行可点。 */
@Composable
fun SiblingAppsSection() {
    val ctx = LocalContext.current
    var catalog by remember { mutableStateOf(SiblingAppsCatalog.local(ctx)) }
    LaunchedEffect(Unit) { SiblingAppsCatalog.fetchRemote(ctx)?.let { catalog = it } }
    val c = catalog ?: return
    val apps = c.apps.filter { it.id != SiblingAppsCatalog.SELF_ID && it.androidTarget != null }
    if (apps.isEmpty()) return

    Column(verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {
        Text(SiblingAppsCatalog.pick(c.page["title"]), fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
             color = Palette.ink2, fontFamily = Song)
        Column(Modifier.card(pad = 0)) {
            apps.forEachIndexed { i, app ->
                if (i > 0) HorizontalDivider(Modifier.padding(start = 70.dp), color = Palette.edge.copy(alpha = 0.5f))
                Row(Modifier.fillMaxWidth()
                        .clickable { app.androidTarget?.let { openSiblingLink(ctx, it) } }
                        .padding(horizontal = 14.dp, vertical = 11.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    SiblingIcon(app)
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(SiblingAppsCatalog.pick(app.name), fontSize = 16.sp, fontWeight = FontWeight.SemiBold,
                             color = Palette.ink, fontFamily = Song)
                        Text(SiblingAppsCatalog.pick(app.tagline), fontSize = 13.sp, lineHeight = 18.sp,
                             color = Palette.ink2, fontFamily = Song, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    }
                    Spacer(Modifier.width(8.dp))
                    Icon(Icons.Filled.ChevronRight, null, Modifier.size(16.dp), tint = Palette.edge)
                }
            }
        }
    }
}

@Composable
private fun SiblingIcon(app: SiblingApp) {
    val ctx = LocalContext.current
    val shape = RoundedCornerShape(10.dp)
    // 先用 assets 里带的图标；新加的 App 没带图标就按清单里的地址下载
    val bmp by produceState<Bitmap?>(null, app.id) {
        value = withContext(Dispatchers.IO) {
            runCatching { ctx.assets.open("sibling-apps/${app.id}.png").use { BitmapFactory.decodeStream(it) } }.getOrNull()
                ?: app.icon?.let { u -> runCatching { URL(u).openStream().use { BitmapFactory.decodeStream(it) } }.getOrNull() }
        }
    }
    Box(Modifier.size(44.dp).clip(shape).background(Palette.edge.copy(alpha = 0.3f))
            .border(0.5.dp, Parch.border, shape)) {
        bmp?.let { Image(it.asImageBitmap(), null, Modifier.size(44.dp), contentScale = ContentScale.Crop) }
    }
}

private fun openSiblingLink(ctx: Context, url: String) {
    runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
}
