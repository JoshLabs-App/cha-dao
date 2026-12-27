package app.joshlabs.chadao

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.jsonObject
import kotlin.math.roundToLong

// MARK: 云端 userdata 的形状转换（OPEN-ITEMS #46，DECISIONS「云端用户数据统一用 iOS 形状（2026-10-07）」）
//
// 云端 chadao_sync_documents.blobs.userdata 以 iOS 为准 —— 就是 Swift 默认 JSONEncoder 编 `UserData.File` 的样子：
//   - String 键的字典（marks / visits / chapterFavs / plans / insights）→ JSON 对象，键是记录 id；
//   - 非 String 键的字典（favorites [VerseKey: Date]、notes [VerseKey: Note]、highlights [VerseKey: VerseMark]、
//     questions [QKey: QuestionCard]）→「键, 值, 键, 值」交替数组；
//   - Date → 2001-01-01 起的秒（Double）。
// 本机 files/userdata.json 仍是安卓自己的形状（列表 + 毫秒），只在上传 / 下载时转。
// 下载时两种都认：旧版安卓推上去的（列表 + 毫秒）照旧能读。

object CloudShape {
    /** 2001-01-01 与 1970-01-01 之间的秒数（Swift Date 的参考点） */
    private const val REF = 978_307_200.0

    /** 编码用：默认值也要写出来（iOS 的 Bool / 数组是必填），null 省掉（和 Swift 一样） */
    private val out = Json { encodeDefaults = true; explicitNulls = false }

    fun msToApple(ms: Long): Double = ms / 1000.0 - REF

    /** 读日期：毫秒（旧安卓）和 2001 起的秒（iOS）靠量级区分——iOS 秒数到 1e11 要到公元 5000 年后 */
    fun toMs(e: JsonElement?): Long {
        val d = (e as? JsonPrimitive)?.doubleOrNull ?: return 0
        return if (kotlin.math.abs(d) > 1e11) d.roundToLong() else ((d + REF) * 1000).roundToLong()
    }

    // —— 推：UserFile → iOS 形状 ——

    fun encode(f: UserFile): JsonObject = buildJsonObject {
        put("favorites", pairs(f.favorites.map { out.encodeToJsonElement(it.key) to JsonPrimitive(msToApple(it.added)) }))
        put("notes", pairs(f.notes.map { out.encodeToJsonElement(it.key) to rec(it, Note.serializer()) }))
        put("marks", dict(f.marks.map { it.lessonId to rec(it, ReadMark.serializer()) }))
        put("highlights", pairs(f.highlights.map {
            out.encodeToJsonElement(it.key) to JsonObject(rec(it, VerseMark.serializer()) - "key")
        }))
        put("questions", pairs(f.questions.map { out.encodeToJsonElement(it.key) to rec(it, QuestionCard.serializer()) }))
        put("visits", dict(f.visits.map { it.id to rec(it, ChapterVisit.serializer()) }))
        put("chapterFavs", dict(f.chapterFavs.map { it.id to rec(it, ChapterFav.serializer()) }))
        put("plans", dict(f.plans.map { it.id to plan(it) }))
        put("people", out.encodeToJsonElement(f.people))
        put("deleted", JsonObject(f.deleted.mapValues { JsonPrimitive(msToApple(it.value)) }))
        put("insights", dict(f.insights.map { it.id to rec(it, Insight.serializer()) }))
    }

    private fun <T> rec(v: T, s: kotlinx.serialization.KSerializer<T>): JsonObject {
        val o = out.encodeToJsonElement(s, v).jsonObject
        val ms = (o["updated"] as? JsonPrimitive)?.content?.toLongOrNull() ?: return o
        return JsonObject(o + ("updated" to JsonPrimitive(msToApple(ms))))
    }

    private fun plan(p: StudyPlan): JsonObject {
        val o = rec(p, StudyPlan.serializer())
        return JsonObject(o + ("start" to JsonPrimitive(msToApple(p.start))))
    }

    private fun pairs(l: List<Pair<JsonElement, JsonElement>>) = buildJsonArray { l.forEach { add(it.first); add(it.second) } }
    private fun dict(l: List<Pair<String, JsonElement>>) = JsonObject(l.toMap())

    // —— 拉：iOS 形状 / 旧安卓形状 → UserFile ——

    fun decode(e: JsonElement): UserFile {
        val o = e.jsonObject
        fun recs(name: String, dates: List<String> = listOf("updated"), keyField: String? = null): JsonArray {
            val items: List<JsonElement> = when (val v = o[name]) {
                is JsonObject -> v.values.toList()                       // iOS：String 键字典
                is JsonArray -> if (keyField != null && isAlternating(v))  // iOS：键值交替数组
                    v.chunked(2).filter { it.size == 2 }.map { (k, x) ->
                        if (x is JsonObject) JsonObject(x + (keyField to k)) else x
                    }
                else v.toList()                                          // 旧安卓：记录列表
                else -> emptyList()
            }
            return JsonArray(items.filterIsInstance<JsonObject>().map { r ->
                JsonObject(r + dates.filter { it in r }.associateWith { JsonPrimitive(toMs(r[it])) })
            })
        }

        val favs: JsonArray = when (val v = o["favorites"]) {
            is JsonArray -> if (isAlternating(v))
                JsonArray(v.chunked(2).filter { it.size == 2 }.map { (k, d) ->
                    buildJsonObject { put("key", k); put("added", JsonPrimitive(toMs(d))) }
                })
            else JsonArray(v.filterIsInstance<JsonObject>().map { JsonObject(it + ("added" to JsonPrimitive(toMs(it["added"])))) })
            else -> JsonArray(emptyList())
        }
        val deleted = (o["deleted"] as? JsonObject)?.mapValues { JsonPrimitive(toMs(it.value)) } ?: emptyMap()

        val norm = buildJsonObject {
            put("favorites", favs)
            put("notes", recs("notes", keyField = "key"))
            put("marks", recs("marks"))
            put("highlights", recs("highlights", keyField = "key"))
            put("questions", recs("questions", keyField = "key"))
            put("visits", recs("visits"))
            put("chapterFavs", recs("chapterFavs"))
            put("plans", recs("plans", dates = listOf("updated", "start")))
            o["people"]?.let { put("people", it) }
            put("deleted", JsonObject(deleted))
            put("insights", recs("insights"))
        }
        return json.decodeFromJsonElement(UserFile.serializer(), norm)
    }

    /** iOS 的键值交替数组：偶数位是键（VerseKey / QKey 对象，含 book 或 lessonId），旧安卓是 {key: …} 记录 */
    private fun isAlternating(a: JsonArray): Boolean {
        val first = a.firstOrNull() as? JsonObject ?: return false
        return "key" !in first && ("book" in first || "lessonId" in first)
    }
}
