package app.joshlabs.chadao

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.GZIPInputStream

// MARK: - 内容库（和 iOS 的 Content.swift 是同一套，同一个桶、同一份清单）
//
// **内容不进 App 包**，装到 `filesDir/content/` 下，和 assets 同构：
//     content/cuv/*.json · content/lessons/*.json · content/web/*.json
//     content/headings.json · paragraphs.json · timings.json · method/*.json
// 所以 `Store` 只要把「去哪读」换成 `Content.read(...)`，其余逻辑一个字都不用改。
//
// 包是 **gzip 过的一个 JSON**：{"id","name","version","hash","files":{相对路径: 原文}}。
//
// **两种包共用这一套**（Josh 2026-09-23）：
// - **完整包**：内容打进 assets，装上就能用；内容库仍然可用——下载下来的会**盖过** assets，
//   所以内容有修改时，完整包的用户不用换 APK，在内容库点一下「更新」就行。
// - **连线包**：assets 里只有《使用指南》样例，正文和课程从内容库下载，装出来五分之一大。
//
// 读的优先级永远是「下载的 > 打进去的」，两种包因此可以用同一份代码。

@Serializable
data class PackInfo(
    val id: String,
    val name: String,
    val detail: String = "",
    val files: Int = 0,
    val bytes: Long = 0,
    val version: Int = 1,
    /** 内容指纹（`scripts/build_packs.py` 按文件内容算的）。内容改了它就变。 */
    val hash: String = "",
    val url: String = "",
)

@Serializable private data class PackIndex(val version: Int = 1, val packs: List<PackInfo> = emptyList())
@Serializable private data class PackBody(val id: String, val name: String, val version: Int = 1,
                                          val hash: String = "", val files: Map<String, String> = emptyMap())

class Content(private val ctx: Context) {
    var available by mutableStateOf<List<PackInfo>>(emptyList())
        private set
    var installed by mutableStateOf<Map<String, PackInfo>>(emptyMap())
        private set
    var busy by mutableStateOf<String?>(null)
        private set
    var error by mutableStateOf<String?>(null)

    private val root: File get() = File(ctx.filesDir, "content").apply { mkdirs() }
    private val listFile: File get() = File(ctx.filesDir, "packs.json")

    init {
        runCatching {
            if (listFile.exists()) installed = json.decodeFromString(packMap, listFile.readText())
        }
    }

    private val packMap = MapSerializer(String.serializer(), PackInfo.serializer())

    private fun persist() = runCatching { listFile.writeText(json.encodeToString(packMap, installed)) }

    /** 读一份内容文件：先看装好的，没有才回落 App 打进去的那份 */
    fun read(rel: String): String? {
        val f = File(root, rel)
        if (f.exists()) return runCatching { f.readText() }.getOrNull()
        return runCatching { ctx.assets.open(rel).bufferedReader().use { it.readText() } }.getOrNull()
    }

    /** 某个目录下的文件名（按文件名合并覆盖：已下载覆盖同名内置文件，绝不隐藏其余内置课程）。 */
    fun list(dir: String, ext: String = ".json"): List<String> {
        val merged = linkedSetOf<String>()
        ctx.assets.list(dir).orEmpty().filter { it.endsWith(ext) }.forEach { merged.add("$dir/$it") }
        val d = File(root, dir)
        d.listFiles { f -> f.isFile && f.name.endsWith(ext) }?.forEach { merged.add("$dir/${it.name}") }
        return merged.sorted()
    }

    fun isInstalled(p: PackInfo) = installed.containsKey(p.id)

    /**
     * 装着的那份和清单上的不是同一份内容 → 有更新。
     * 老版本装的包没有 hash，当成没更新，不去打扰人。
     */
    fun needsUpdate(p: PackInfo): Boolean {
        val mine = installed[p.id] ?: return false
        if (mine.hash.isEmpty() || p.hash.isEmpty()) return false
        return mine.hash != p.hash
    }

    val updateCount: Int get() = available.count { needsUpdate(it) }

    suspend fun refresh(index: String = DEFAULT_INDEX) {
        error = null
        val txt = withContext(Dispatchers.IO) {
            runCatching {
                (URL(index).openConnection() as HttpURLConnection).run {
                    connectTimeout = 10_000; readTimeout = 20_000
                    inputStream.bufferedReader().use { it.readText() }
                }
            }.getOrNull()
        }
        if (txt == null) { error = tr("取不到内容清单：检查网络或地址"); return }
        available = runCatching { json.decodeFromString<PackIndex>(txt).packs }.getOrElse {
            error = tr("清单格式不对"); emptyList()
        }
    }

    /** 下载 + 解压 + 写盘。重装同一个包就是覆盖，所以「更新」和「安装」走的是同一条路。 */
    suspend fun install(p: PackInfo): Boolean {
        busy = p.id
        error = null
        val ok = withContext(Dispatchers.IO) {
            val stageDir = File(ctx.filesDir, ".content-stage-${java.util.UUID.randomUUID()}")
            try {
                val raw = (URL(p.url).openConnection() as HttpURLConnection).run {
                    connectTimeout = 15_000; readTimeout = 120_000
                    GZIPInputStream(inputStream).bufferedReader().use { it.readText() }
                }
                val body = json.decodeFromString<PackBody>(raw)
                stageDir.mkdirs()
                val stagePath = stageDir.canonicalPath
                val pairs = ArrayList<Pair<File, File>>(body.files.size)
                for ((rel, text) in body.files) {
                    val dst = safeDest(rel) ?: throw SecurityException("unsafe path: $rel")
                    val staged = File(stageDir, rel)
                    if (!staged.canonicalPath.startsWith("$stagePath${File.separator}")) {
                        throw SecurityException("unsafe staged path: $rel")
                    }
                    staged.parentFile?.mkdirs()
                    staged.writeText(text)
                    pairs.add(staged to dst)
                }
                for ((staged, dst) in pairs) {
                    dst.parentFile?.mkdirs()
                    if (dst.exists()) dst.delete()
                    if (!staged.renameTo(dst)) {
                        staged.copyTo(dst, overwrite = true)
                    }
                }
                true
            } catch (_: Throwable) {
                false
            } finally {
                stageDir.deleteRecursively()
            }
        }
        busy = null
        if (!ok) { error = tr("下载或解压失败"); return false }
        installed = installed + (p.id to p)
        persist()
        return true
    }

    /** 卸掉一个包：按包里记的清单把文件删掉 */
    suspend fun remove(p: PackInfo): Boolean {
        busy = p.id
        val ok = withContext(Dispatchers.IO) {
            runCatching {
                val raw = (URL(p.url).openConnection() as HttpURLConnection).run {
                    connectTimeout = 15_000; readTimeout = 120_000
                    GZIPInputStream(inputStream).bufferedReader().use { it.readText() }
                }
                for (rel in json.decodeFromString<PackBody>(raw).files.keys) safeDest(rel)?.delete()
                true
            }.getOrElse { false }
        }
        busy = null
        installed = installed - p.id
        persist()
        return ok
    }

    suspend fun removeById(id: String): Boolean {
        if (id == "__all__") {
            withContext(Dispatchers.IO) { root.deleteRecursively(); root.mkdirs() }
            installed = emptyMap()
            persist()
            return true
        }
        val target = installed[id] ?: available.firstOrNull { it.id == id }
        if (target != null) {
            return remove(target)
        }
        installed = installed - id
        persist()
        return true
    }

    private fun isSafeRelPath(rel: String): Boolean =
        rel.isNotEmpty() && !rel.startsWith("/") && !rel.contains('\\') && !rel.contains('\u0000') &&
            rel.split('/').all { it.isNotEmpty() && it != "." && it != ".." }

    private fun safeDest(rel: String): File? {
        if (!isSafeRelPath(rel)) return null
        val basePath = runCatching { root.canonicalPath }.getOrNull() ?: return null
        val dst = File(root, rel)
        val candPath = runCatching { dst.canonicalPath }.getOrNull() ?: return null
        if (!candPath.startsWith("$basePath${File.separator}")) return null
        return dst
    }

    companion object {
        const val DEFAULT_INDEX = "https://chadao-media.askbible.me/packs/index.json"
    }
}

val LocalContentLib = staticCompositionLocalOf<Content> { error("no content") }
