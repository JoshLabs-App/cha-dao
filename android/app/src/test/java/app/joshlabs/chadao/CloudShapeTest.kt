package app.joshlabs.chadao

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * 云端 userdata 形状转换（CloudShape.kt）。完整的 iOS ↔ 安卓往返跑 `scripts/test-cloud-shape.sh`：
 * 它先用 Swift 生成 iOS 样本（-Dchadao.iosSample），这里解码再编码写到 -Dchadao.androidOut，再交回 Swift 解码比对。
 */
class CloudShapeTest {
    private val sample = UserFile(
        favorites = listOf(FavItem(VerseKey("JHN", 3, 16), 1_790_652_545_001)),
        notes = listOf(Note(VerseKey("JHN", 3, 16), "神爱世人", 1_790_652_546_250)),
        marks = listOf(ReadMark("jhn-3", "JHN", "约翰福音", 3, "重生", "observe", 4, 12, false, 1_790_652_547_500)),
        highlights = listOf(VerseMark(VerseKey("GEN", 1, 1), "pink", 1_790_652_548_007)),
        questions = listOf(QuestionCard(QKey("rom-8", 1), "ROM", "罗马书", 8, "apply", "定罪？", null, false, 1_790_652_549_000)),
        visits = listOf(ChapterVisit("JHN", "约翰福音", 3, true, 1_790_652_550_000)),
        chapterFavs = listOf(ChapterFav("ROM", "罗马书", 8, 1_790_652_551_000)),
        plans = listOf(StudyPlan("p1", "小组", "JHN", "约翰福音", 1, 21, 1, 1_790_524_800_000, listOf(4), 1, 1170,
            members = listOf(Member("m1", "安娜")), tasks = mapOf("1" to listOf(SessionTask("t1", "带点心"))),
            updated = 1_790_652_552_000)),
        people = listOf(Member("m1", "安娜", birthMonth = 5, birthDay = 20)),
        insights = listOf(Insight("i1", "christ", "JHN", "约翰福音", 3, "蛇被举起", updated = 1_790_652_553_000)),
        deleted = mapOf("fav:GEN.2.3" to 1_790_607_200_500),
    )

    @Test fun androidRoundTripIsLossless() {
        val cloud = CloudShape.encode(sample)
        assertEquals(sample, CloudShape.decode(Json.parseToJsonElement(cloud.toString())))
    }

    @Test fun encodesIosShape() {
        val c = CloudShape.encode(sample)
        assertTrue(c["marks"] is JsonObject && c["plans"] is JsonObject && c["visits"] is JsonObject)
        val fav = c["favorites"] as JsonArray
        assertEquals(2, fav.size)                                   // 键, 值
        assertEquals(812_345_345.001, fav[1].toString().toDouble(), 1e-6)  // 2001 起的秒
        val hl = (c["highlights"] as JsonArray)[1] as JsonObject
        assertTrue("key" !in hl)                                    // iOS VerseMark 没有 key
        val q = (c["questions"] as JsonArray)[1] as JsonObject
        assertTrue("favorite" in q)                                 // Swift 的 Bool 必填，默认值也要写出
    }

    @Test fun stillReadsOldAndroidShape() {
        val old = Json.parseToJsonElement(json.encodeToString(UserFile.serializer(), sample))
        assertEquals(sample, CloudShape.decode(old))
    }

    @Test fun iosSampleRoundTrip() {
        val inPath = System.getProperty("chadao.iosSample") ?: return  // 单独跑 gradle 时跳过
        val f = CloudShape.decode(Json.parseToJsonElement(File(inPath).readText()))
        assertEquals(2, f.favorites.size)
        assertEquals(2, f.plans.size)
        assertEquals(2, f.plans.first { it.id == "p1" }.members!!.size)
        assertEquals("yellow", f.highlights.first { it.key.book == "JHN" }.color)
        assertEquals(1_790_652_200_001, f.favorites.first { it.key.book == "JHN" }.added)
        File(System.getProperty("chadao.androidOut")).writeText(CloudShape.encode(f).toString())
    }
}
