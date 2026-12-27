package app.joshlabs.chadao

import java.io.File
import org.junit.Assert.*
import org.junit.Test

/** 分享白名单：全部课件提取一遍，输出里不能出现参考答案 / 带领提示 / 大意 / 目标 / 分段说明的原文 */
class ShareDataTest {
    private val dir = File("src/full/assets/lessons")

    @Test fun noSpoilersInAnyLesson() {
        val files = dir.listFiles { f -> f.name.endsWith(".json") }!!.sorted()
        assertTrue(files.size > 1000)
        var checked = 0
        for (f in files) {
            val l = json.decodeFromString<Lesson>(f.readText())
            val b = BookInfo(l.id.substringAfter("-").substringBefore("-").uppercase(), l.passage.book, 50, "", "")
            val d = ShareData.from(b, l.passage.start.chapter, listOf(l)) ?: continue
            val text = d.plainText()
            val secrets = l.flow.flatMap { s -> listOfNotNull(s.leaderNote) + s.questions.orEmpty().mapNotNull { it.expectedAnswer } } +
                listOfNotNull(l.bigIdea, l.objectives?.head, l.objectives?.heart, l.objectives?.hands) +
                l.structure.orEmpty().mapNotNull { it.summary }
            // 题干自己引的经文（和参考答案重合）不算泄漏
            val own = l.flow.flatMap { it.questions.orEmpty() }.joinToString("\n") { it.text }
            for (s in secrets.filter { it.length > 12 && !own.contains(it.take(12)) }) assertFalse("${f.name} 泄漏: ${s.take(20)}", text.contains(s))
            assertEquals(l.flow.filter { it.kind in setOf("观察","解释","神学综合","应用") }.sumOf { it.questions?.count { q -> q.text.isNotBlank() } ?: 0 }, d.questions.size)
            checked++
        }
        println("SHARE-CHECKED $checked")
        assertTrue(checked > 1000)
    }

    @Test fun urls() {
        val d = ShareData("1JN", "约翰一书", 3, "章", "t", "p", 2, "", emptyList())
        assertEquals("https://askbible.me/read/1JN/3", d.qrUrl)
        assertEquals("https://chadao-media.askbible.me/version.json", Updater.FEED)
        assertTrue(Updater.FEED.startsWith("https://chadao-media.askbible.me/"))
    }

    @Test fun outputHeightCappedAt8000() {
        // 常规高度保持 2x（1080px 宽）
        assertEquals(2f, ShareCard.outputScale(2000f), 0.001f)
        assertEquals(2f, ShareCard.outputScale(4000f), 0.001f)

        // 最长课：约翰福音 6 章（39 题），按每行字数估算逻辑高并在高危边界值上验证 ≤ 8000px 与 ≤ 16MP
        val john6 = File(dir, "01-john-06.json")
        val l = json.decodeFromString<Lesson>(john6.readText())
        val b = BookInfo("JHN", l.passage.book, 21, "", "")
        val d = ShareData.from(b, 6, listOf(l))!!
        assertEquals(39, d.questions.size)
        val estLogicalH = 320f + d.questions.sumOf { q ->
            val lines = maxOf(1, (q.text.length + 20) / 21)
            (23 + 6 + lines * 33 + 32)
        }.toFloat()
        assertTrue("John 6 logicalH should exceed 4000 (was $estLogicalH)", estLogicalH > 4000f)

        for (h in listOf(4001f, estLogicalH, 4700f, 5012f, 9400f, 18000f)) {
            val dpr = ShareCard.outputScale(h)
            val outW = Math.round(540f * dpr)
            val outH = Math.round(h * dpr)
            assertTrue("h=$h -> outH=$outH > 8000", outH <= ShareCard.MAX_HEIGHT)
            assertTrue("h=$h -> area=${outW.toLong() * outH} > 16MP", outW.toLong() * outH <= 16_000_000L)
        }
    }
}
