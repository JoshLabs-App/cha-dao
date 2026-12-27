package app.joshlabs.chadao

import android.content.Context
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import java.io.File
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

// 与 iOS 的 Models.swift / Library.swift 对齐：同一份 assets（scripts/sync-app-data.sh 拷入）

@Serializable data class BookInfo(val id: String, val name: String, val chapters: Int, val group: String, val testament: String)
@Serializable private data class BooksFile(val books: List<BookInfo>)
@Serializable private data class BookText(val chapters: List<List<String>>)

@Serializable data class VerseRef(val chapter: Int, val verse: Int)
@Serializable data class Passage(val book: String, val start: VerseRef, val end: VerseRef)
@Serializable data class Objectives(val head: String? = null, val heart: String? = null, val hands: String? = null)
/**
 * `core` 不是布尔值就当 true，**不能让整课解析失败**。
 *
 * 2026-09-23 实测：7 份课件的 `core` 被写成了 "A"/"B"（生成时串进来的分档标记），
 * 解码抛异常 → `Store` 的 runCatching 把**整课**丢掉，创世记 1–4、林后 8–10
 * 在 App 里显示「这一章还没有查经」，只在 logcat 留一行，没人会看见。
 * 数据已经修好，这一层是兜底。iOS 侧同样的处理见 `Models.swift` 的 `Question.init(from:)`。
 */
object LenientBool : KSerializer<Boolean> {
    override val descriptor = PrimitiveSerialDescriptor("LenientBool", PrimitiveKind.BOOLEAN)
    override fun serialize(encoder: Encoder, value: Boolean) = encoder.encodeBoolean(value)
    override fun deserialize(decoder: Decoder): Boolean {
        val e = (decoder as? JsonDecoder)?.decodeJsonElement() ?: return true
        return (e as? JsonPrimitive)?.booleanOrNull ?: true
    }
}

@Serializable data class Question(
    val text: String, val level: String? = null,
    @Serializable(with = LenientBool::class) val core: Boolean? = null,
    val textualBasis: String? = null, val expectedAnswer: String? = null,
)
@Serializable data class Step(
    val kind: String, val leaderNote: String? = null, val readingMode: String? = null,
    val questions: List<Question>? = null, val minutes: Int? = null,
) {
    /** 带组时这一环节计划多久。课件多数没写，按环节类型兜底（与 iOS 一致）。 */
    val plannedMinutes: Int get() = minutes?.takeIf { it > 0 } ?: when (kind) {
        "回应与代祷" -> 8
        "开场", "初印象", "承诺", "代祷" -> 5
        "朗读" -> 6
        "观察", "应用" -> 12
        "解释" -> 15
        "神学综合" -> 10
        else -> 8
    }
}

/** 本章地图的一段：课件 `structure` 字段。 */
@Serializable data class Section(val label: String, val verses: String, val summary: String? = null) {
    /** 「1:3-6」→ 3..6 */
    val verseRange: IntRange? get() {
        val m = Regex("""(?:\d+:)?(\d+)(?:[-–](?:\d+:)?(\d+))?""").find(verses) ?: return null
        val a = m.groupValues[1].toInt(); val b = m.groupValues[2].toIntOrNull() ?: a
        return a..maxOf(a, b)
    }
}

@Serializable data class Lesson(
    val id: String, val title: String, val passage: Passage, val genre: String? = null,
    val bigIdea: String? = null, val objectives: Objectives? = null, val flow: List<Step>,
    val structure: List<Section>? = null,
) {
    val questionCount: Int get() = flow.sumOf { it.questions?.size ?: 0 }
    val plannedMinutes: Int get() = flow.sumOf { it.plannedMinutes }
}

data class CiteRef(val book: BookInfo, val chapter: Int, val verses: List<Int>)

/** 分段小标题（从 01AskBible 导来的 USFM 分段） */
@Serializable data class Heading(val zh: String = "", val en: String = "", val v: Int? = null)
/** 段落起点：v = 起始节，k = USFM 标记（p 普通段，q 诗歌） */
@Serializable data class ParaStart(val v: Int, val k: String = "p")

val json = Json { ignoreUnknownKeys = true }

/**
 * 所有内容都从 [Content] 读：**下载的优先，没有才用打进 App 的那份**。
 * 完整包和连线包因此共用这一个类——差别只在 assets 里装了多少东西。
 */
class Store(private val ctx: Context, private val content: Content) {
    /** 书目。装了新内容包要能立刻变，所以是 Compose 状态而不是 val（`reload()` 之后界面自己刷新）。 */
    var books by mutableStateOf<List<BookInfo>>(emptyList())
        private set
    /** 已读进来的经文：**版本目录 → 书卷 → 章 → 节**。按卷懒加载。
     *  以前是 `texts` / `webTexts` 两个写死的（和合本 + 英文 WEB），2026-09-23 改多版本后合一。 */
    private val texts = HashMap<String, HashMap<String, List<List<String>>>>()
    val catalog = BibleCatalog(content)
    /** 联网版本（NIV / ESV），不落盘 */
    val online = OnlineBible(catalog)
    private val lessonsByChapter = HashMap<String, MutableList<Lesson>>()
    private val lessonsById = HashMap<String, Lesson>()

    init { load() }

    private fun load() {
        books = runCatching {
            json.decodeFromString<BooksFile>(asset("cuv/_books.json")).books
        }.getOrDefault(emptyList())
        for (f in content.list("lessons")) {
            runCatching {
                val l = json.decodeFromString<Lesson>(asset(f))
                lessonsById[l.id] = l
                for (c in l.passage.start.chapter..maxOf(l.passage.start.chapter, l.passage.end.chapter))
                    lessonsByChapter.getOrPut("${l.passage.book}#$c") { mutableListOf() }.add(l)
            }.onFailure { android.util.Log.w("ChaDao", tr("课程解析失败 {0}: {1}", f, it)) }
        }
    }

    /** 装了或删了内容包之后重新读一遍（书目、课程、分段都可能变） */
    fun reload() {
        texts.clear()
        revalidateVersions()
        lessonsByChapter.clear(); lessonsById.clear()
        headingCache = null; paragraphCache = null; timingCache = null
        load()
    }

    private fun asset(p: String) = content.read(p) ?: ""


    // ——— 经文（多版本，和 iOS 的 Store 一一对应）———
    //
    // 主版本 = 正文那一栏；对照版本 = 并排的另一栏（以前写死成英文 WEB）。
    // 选择记在 SharedPreferences，换版本立刻生效。

    private val prefs by lazy { ctx.getSharedPreferences("chadao", Context.MODE_PRIVATE) }

    /** 主版本号。**必须是 Compose 状态**——写成每次现读 prefs 的普通属性，换了版本界面不会重组。 */
    var primaryID by mutableStateOf(restore("bible.primary", BibleCatalog.DEFAULT_PRIMARY))

    /** 对照版本号。 */
    var parallelID by mutableStateOf(restore("bible.parallel", BibleCatalog.DEFAULT_PARALLEL))

    /** 读回上次选的版本。**选的版本没装**（内容包删了）就回落兜底那个。 */
    private fun restore(key: String, fallback: String): String {
        val saved = prefs.getString(key, fallback) ?: fallback
        return if (catalog.installed.any { it.id == saved }) saved else fallback
    }

    /** 内容包装好/删掉之后复核一遍选的版本还在不在。 */
    fun revalidateVersions() {
        primaryID = restore("bible.primary", BibleCatalog.DEFAULT_PRIMARY)
        parallelID = restore("bible.parallel", BibleCatalog.DEFAULT_PARALLEL)
    }

    fun persistVersions() {
        prefs.edit().putString("bible.primary", primaryID)
            .putString("bible.parallel", parallelID).apply()
    }

    /** 主版本的一章。 */
    fun verses(book: BookInfo, chapter: Int): List<String> = verses(book, chapter, primaryID)

    /**
     * 经文怎么显示（只看主版本 / 两栏对照 / 只看对照版本）。
     *
     * **放在 Store 里而不是各页自己 remember**：版本选择器要能顺手把它打开——
     * Josh 2026-09-23：「对照版本选了，也没一起展示」，因为选版本和开两栏是两件事，
     * 他只做了前一件。现在选了对照版本就自动切到两栏。
     */
    private var modeState by mutableStateOf(
        runCatching { BibleMode.valueOf(prefs.getString("bibleMode", null) ?: "zh") }
            .getOrDefault(BibleMode.zh)
    )
    var bibleMode: BibleMode
        get() = modeState
        set(v) {
            modeState = v
            prefs.edit().putString("bibleMode", v.name).apply()
        }

    /** 对照版本的一章。节号对不齐的地方按节号取，取不到就是空串。 */
    fun parallelVerses(book: BookInfo, chapter: Int): List<String> = verses(book, chapter, parallelID)

    /**
     * 指定版本的一章。
     *
     * **联网版本**（NIV / ESV）走 `OnlineBible`：还没取到先返回空，取回来界面自己重组。
     * 节数从**本地和合本**那一章拿——这正是客户端能走正规接口、而网页端当年只能抓页的原因。
     */
    fun verses(book: BookInfo, chapter: Int, version: String): List<String> {
        val v = catalog.find(version) ?: return emptyList()
        if (v.online) {
            val count = localVerses(book, chapter, "cuv").size
            return online.verses(version, book.id, chapter, count) ?: emptyList()
        }
        return localVerses(book, chapter, v.path ?: "cuv")
    }

    private fun localVerses(book: BookInfo, chapter: Int, path: String): List<String> {
        val byBook = texts.getOrPut(path) { HashMap() }
        val chs = byBook.getOrPut(book.id) {
            runCatching {
                json.decodeFromString<BookText>(asset("$path/${book.id}.json")).chapters
            }.getOrDefault(emptyList())
        }
        return chs.getOrElse(chapter - 1) { emptyList() }
    }

    // ——— 2026-09-23 补齐 iOS 那边的几份数据 ———

    // 这三份不能用 by lazy —— 装了新内容包要能重读（`reload()` 把缓存清掉）
    private var headingCache: Map<String, Map<String, List<Heading>>>? = null
    private var paragraphCache: Map<String, Map<String, List<ParaStart>>>? = null
    private var timingCache: Map<String, List<Double>>? = null

    private val headingFile: Map<String, Map<String, List<Heading>>>
        get() = headingCache ?: runCatching {
            json.decodeFromString<Map<String, Map<String, List<Heading>>>>(asset("headings.json"))
        }.getOrDefault(emptyMap()).also { headingCache = it }

    private val paragraphFile: Map<String, Map<String, List<ParaStart>>>
        get() = paragraphCache ?: runCatching {
            json.decodeFromString<Map<String, Map<String, List<ParaStart>>>>(asset("paragraphs.json"))
        }.getOrDefault(emptyMap()).also { paragraphCache = it }

    /** 和合本整章朗读的逐节时间轴：「MRK-4」→ 每节起点 + 整章末尾（n+1 个数） */
    val timings: Map<String, List<Double>>
        get() = timingCache ?: runCatching {
            json.decodeFromString<Map<String, List<Double>>>(asset("timings.json"))
        }.getOrDefault(emptyMap()).also { timingCache = it }

    /** 这一章的分段小标题：节号 → 标题。课件的「本章地图」优先，没有才用 WEB 的分段。 */
    fun headings(book: BookInfo, chapter: Int): Map<Int, Heading> {
        val lesson = lessons(book, chapter).firstOrNull { !it.structure.isNullOrEmpty() }
        val fromLesson = lesson?.structure?.mapNotNull { sec ->
            sec.verseRange?.first?.let { v -> v to Heading(sec.label, "") }
        }?.toMap()
        if (!fromLesson.isNullOrEmpty()) return fromLesson
        return headingFile[book.id]?.get(chapter.toString())?.associateBy { it.v ?: 1 }.orEmpty()
    }

    /** 这一章分几段：[(起始节, USFM 标记)]。没有数据就整章连成一段。 */
    fun paragraphStarts(book: BookInfo, chapter: Int): List<ParaStart> =
        paragraphFile[book.id]?.get(chapter.toString()).orEmpty()

    fun lessons(book: BookInfo, chapter: Int): List<Lesson> = lessonsByChapter["${book.name}#$chapter"].orEmpty()
    fun lesson(id: String) = lessonsById[id]
    fun lessonCount(bookName: String) = lessonsById.values.count { it.passage.book == bookName }
    fun hasStudy(book: BookInfo) = (1..book.chapters).any { lessonsByChapter["${book.name}#$it"] != null }
    fun book(id: String) = books.firstOrNull { it.id == id }

    /** 下一章：本卷翻完接下一卷第 1 章；整本圣经最后一章返回 null */
    fun nextChapter(book: BookInfo, chapter: Int): Pair<BookInfo, Int>? {
        if (chapter < book.chapters) return book to (chapter + 1)
        val i = books.indexOfFirst { it.id == book.id }
        return if (i < 0 || i + 1 >= books.size) null else books[i + 1] to 1
    }

    /** 上一章：本卷第 1 章再往前是上一卷最后一章 */
    fun prevChapter(book: BookInfo, chapter: Int): Pair<BookInfo, Int>? {
        if (chapter > 1) return book to (chapter - 1)
        val i = books.indexOfFirst { it.id == book.id }
        return if (i <= 0) null else books[i - 1].let { it to it.chapters }
    }
    fun verseText(k: VerseKey): String = book(k.book)?.let { verses(it, k.chapter).getOrNull(k.verse - 1) }.orEmpty()

    /** 出处解析：「罗马书 4:3」「创 34:30 / 35:5」。没写书名的沿用前一个（起始为本卷）。 */
    fun parseRefs(text: String?, defaultBook: BookInfo): List<CiteRef> {
        if (text == null) return emptyList()
        val out = mutableListOf<CiteRef>()
        var cur = defaultBook
        for (m in refRe.findAll(text)) {
            val han = m.groupValues[1]
            if (han.isNotEmpty()) bookFor(han)?.let { cur = it }
            val c = m.groupValues[2].toInt(); val a = m.groupValues[3].toInt()
            if (c < 1 || c > cur.chapters) continue
            val e = m.groupValues[4].toIntOrNull() ?: a
            out += CiteRef(cur, c, if (a <= e) (a..e).toList() else listOf(a))
        }
        return out
    }

    /** 本题引用的本卷本章节集合（写了别卷书名的不算）。 */
    fun cites(q: Question, book: BookInfo, chapter: Int): Set<Int> =
        parseRefs(q.textualBasis, book).filter { it.book == book && it.chapter == chapter }.flatMap { it.verses }.toSet()

    private fun bookFor(han: String): BookInfo? {
        for (n in minOf(han.length, 8) downTo 1) {
            val tail = han.takeLast(n)
            if (n == 1 && han.length >= 2) {
                val prev = han.dropLast(1).takeLast(1)
                if ((prev + tail) in notRef || prev !in allowedSinglePrefix) continue
            }
            books.firstOrNull { it.name == tail }?.let { return it }
            abbr[tail]?.let { id -> book(id)?.let { return it } }
        }
        return null
    }

    companion object {
        private val refRe = Regex("""(\p{IsHan}*)\s*(\d+):(\d+)(?:[-–](\d+))?""")
        private val allowedSinglePrefix = "参见读引如与和同及或即在从自按据照对向由把将比连于到归回看应的是用".map { it.toString() }.toSet()
        private val notRef = setOf(
            "指出", "说出", "找出", "列出", "圈出", "引出", "看出", "标出", "读出", "补出",
            "带出", "显出", "生出", "活出", "救出", "分出", "背出", "抽出", "本书", "全书",
            "大约", "新约", "旧约", "盟约", "立约", "犹太", "原来", "本来", "后来", "下来",
            "起来", "出来", "回来", "许多", "更多", "总结", "约伯", "撒但", "以利", "摩西", "保罗", "撒拉",
        )
        val abbr = mapOf(
            "创" to "GEN", "出" to "EXO", "利" to "LEV", "民" to "NUM", "申" to "DEU", "书" to "JOS", "士" to "JDG", "得" to "RUT",
            "撒上" to "1SA", "撒下" to "2SA", "王上" to "1KI", "王下" to "2KI", "代上" to "1CH", "代下" to "2CH", "拉" to "EZR", "尼" to "NEH",
            "斯" to "EST", "伯" to "JOB", "诗" to "PSA", "箴" to "PRO", "传" to "ECC", "歌" to "SNG", "赛" to "ISA", "耶" to "JER", "哀" to "LAM", "哀歌" to "LAM",
            "结" to "EZK", "但" to "DAN", "何" to "HOS", "珥" to "JOL", "摩" to "AMO", "俄" to "OBA", "拿" to "JON", "弥" to "MIC", "鸿" to "NAM",
            "哈" to "HAB", "番" to "ZEP", "该" to "HAG", "亚" to "ZEC", "玛" to "MAL", "太" to "MAT", "马太" to "MAT", "可" to "MRK", "马可" to "MRK", "路" to "LUK", "路加" to "LUK", "约" to "JHN",
            "徒" to "ACT", "罗" to "ROM", "罗马" to "ROM", "林前" to "1CO", "林后" to "2CO", "加" to "GAL", "弗" to "EPH", "腓" to "PHP", "西" to "COL",
            "帖前" to "1TH", "帖后" to "2TH", "提前" to "1TI", "提后" to "2TI", "多" to "TIT", "门" to "PHM", "来" to "HEB", "希伯来" to "HEB", "雅" to "JAS",
            "彼前" to "1PE", "彼后" to "2PE", "约壹" to "1JN", "约一" to "1JN", "约贰" to "2JN", "约二" to "2JN", "约叁" to "3JN", "约三" to "3JN",
            "犹" to "JUD", "启" to "REV",
        )
    }
}

// MARK: 本机用户数据（files/userdata.json）
//
// 和 iOS 的 Library.swift 一一对应：九份数据 + 删除标记，字段名也一样，
// 因为**云端同步存的就是这个形状**（chadao_sync_documents.blobs.userdata，见 Account.kt）。

@Serializable data class VerseKey(val book: String, val chapter: Int, val verse: Int)
@Serializable data class Note(val key: VerseKey, val text: String, val updated: Long)
@Serializable data class FavItem(val key: VerseKey, val added: Long)
@Serializable data class VerseMark(val key: VerseKey, val color: String, val updated: Long)
/** 一道查经题的身份：课 id + 全课连续题号 */
@Serializable data class QKey(val lessonId: String, val number: Int)
@Serializable data class QuestionCard(
    val key: QKey, val bookId: String, val bookName: String, val chapter: Int,
    val stepKind: String, val text: String, val color: String? = null,
    val favorite: Boolean = false, val updated: Long,
)
@Serializable data class ChapterVisit(
    val bookId: String, val bookName: String, val chapter: Int, val hasStudy: Boolean, val updated: Long,
) { val id: String get() = "$bookId#$chapter" }
@Serializable data class ChapterFav(
    val bookId: String, val bookName: String, val chapter: Int, val updated: Long,
) { val id: String get() = "$bookId#$chapter" }
/** 一课的进度书签（与 iOS ReadMark 同字段） */
@Serializable data class ReadMark(
    val lessonId: String, val bookId: String, val bookName: String, val chapter: Int, val lessonTitle: String,
    val stepKind: String, val questionNumber: Int, val questionTotal: Int, val done: Boolean, val updated: Long,
)

// —— 小组与排期 ——

@Serializable data class Member(
    val id: String, val name: String, val note: String? = null,
    val phone: String? = null, val contact: String? = null,
    val birthYear: Int? = null, val birthMonth: Int? = null, val birthDay: Int? = null,
    val birthLunar: Boolean? = null,
) {
    companion object { fun new(name: String) = Member(java.util.UUID.randomUUID().toString(), name) }
}

@Serializable data class SessionTask(
    val id: String, val text: String, val memberId: String? = null, val done: Boolean = false,
) {
    companion object { fun new(text: String, memberId: String?) = SessionTask(java.util.UUID.randomUUID().toString(), text, memberId) }
}

@Serializable data class StudyPlan(
    val id: String, val name: String, val bookId: String, val bookName: String,
    val fromChapter: Int, val toChapter: Int, val perSession: Int,
    /** 开始日期：当天零点的毫秒时间戳（iOS 存的是 Date，同步时两边都按 ISO 处理，见 Account.kt） */
    val start: Long, val weekdays: List<Int>, val everyNWeeks: Int,
    val minute: Int, val endMinute: Int? = null,
    val done: List<String> = emptyList(),
    val remind: Boolean? = null, val remindAhead: Int? = null,
    val members: List<Member>? = null, val guests: List<Member>? = null,
    val rotation: List<String>? = null,
    val leaderOverride: Map<String, String>? = null,
    val tasks: Map<String, List<SessionTask>>? = null,
    val meetingURL: String? = null,
    val updated: Long,
) {
    val roster: List<Member> get() = members.orEmpty()
    val guestList: List<Member> get() = guests.orEmpty()
    val everyone: List<Member> get() = roster + guestList
    val remindOn: Boolean get() = remind ?: true
    val remindAheadMinutes: Int get() = remindAhead ?: 60
    val endMinuteValue: Int get() = endMinute ?: (minute + 120)
    val timeLabel: String get() = "%02d:%02d".format(minute / 60, minute % 60)
    val timeRangeLabel: String get() = "$timeLabel–%02d:%02d".format((endMinuteValue / 60) % 24, endMinuteValue % 60)
    val rotationOrder: List<String>
        get() = rotation.orEmpty().filter { id -> roster.any { it.id == id } }.ifEmpty { roster.map { it.id } }
    val leaders: List<Member> get() = rotationOrder.mapNotNull { id -> roster.firstOrNull { it.id == id } }
    fun member(id: String?) = id?.let { mid -> everyone.firstOrNull { it.id == mid } }
    fun leaderId(index: Int, key: String): String? {
        leaderOverride?.get(key)?.let { return it.ifEmpty { null } }
        val order = rotationOrder
        return if (order.isEmpty()) null else order[(index - 1) % order.size]
    }
}

/** 领受：指向基督 / 当下的光照 */
@Serializable data class Insight(
    val id: String, val kind: String, val bookId: String, val bookName: String,
    val chapter: Int, val text: String, val keep: Boolean = false, val updated: Long,
)

@Serializable data class UserFile(
    val favorites: List<FavItem> = emptyList(),
    val notes: List<Note> = emptyList(),
    val marks: List<ReadMark> = emptyList(),
    val highlights: List<VerseMark> = emptyList(),
    val questions: List<QuestionCard> = emptyList(),
    val visits: List<ChapterVisit> = emptyList(),
    val chapterFavs: List<ChapterFav> = emptyList(),
    val plans: List<StudyPlan> = emptyList(),
    val people: List<Member> = emptyList(),
    val insights: List<Insight> = emptyList(),
    val deleted: Map<String, Long> = emptyMap(),
)

class UserData(ctx: Context) {
    private val file = File(ctx.filesDir, "userdata.json")
    var favorites by androidx.compose.runtime.mutableStateOf(mapOf<VerseKey, Long>()); private set
    var notes by androidx.compose.runtime.mutableStateOf(mapOf<VerseKey, Note>()); private set
    var marks by androidx.compose.runtime.mutableStateOf(mapOf<String, ReadMark>()); private set
    var highlights by androidx.compose.runtime.mutableStateOf(mapOf<VerseKey, VerseMark>()); private set
    var questionCards by androidx.compose.runtime.mutableStateOf(mapOf<QKey, QuestionCard>()); private set
    var visits by androidx.compose.runtime.mutableStateOf(mapOf<String, ChapterVisit>()); private set
    var chapterFavs by androidx.compose.runtime.mutableStateOf(mapOf<String, ChapterFav>()); private set
    var plans by androidx.compose.runtime.mutableStateOf(mapOf<String, StudyPlan>()); private set
    var people by androidx.compose.runtime.mutableStateOf(listOf<Member>()); private set
    var insights by androidx.compose.runtime.mutableStateOf(mapOf<String, Insight>()); private set
    /** 删除标记：记录 id → 删除时间。没有它，A 设备删掉的东西会被 B 设备同步回来。 */
    var deleted by androidx.compose.runtime.mutableStateOf(mapOf<String, Long>()); private set

    init {
        runCatching {
            val f = json.decodeFromString<UserFile>(file.readText())
            apply(f)
        }
    }

    private fun apply(f: UserFile) {
        favorites = f.favorites.associate { it.key to it.added }
        notes = f.notes.associateBy { it.key }
        marks = f.marks.associateBy { it.lessonId }
        highlights = f.highlights.associateBy { it.key }
        questionCards = f.questions.associateBy { it.key }
        visits = f.visits.associateBy { it.id }
        chapterFavs = f.chapterFavs.associateBy { it.id }
        plans = f.plans.associateBy { it.id }
        people = f.people
        insights = f.insights.associateBy { it.id }
        deleted = f.deleted
    }

    fun snapshot() = UserFile(
        favorites.map { FavItem(it.key, it.value) }, notes.values.toList(), marks.values.toList(),
        highlights.values.toList(), questionCards.values.toList(), visits.values.toList(),
        chapterFavs.values.toList(), plans.values.toList(), people, insights.values.toList(), deleted,
    )

    // —— 进度 ——

    val recent: List<ReadMark> get() = marks.values.sortedByDescending { it.updated }
    val current: ReadMark? get() = recent.firstOrNull { !it.done } ?: recent.firstOrNull()
    val readingBooks: List<ReadMark> get() = recent.distinctBy { it.bookId }
    val completedThisWeek: Int get() {
        val c = java.util.Calendar.getInstance().apply {
            set(java.util.Calendar.DAY_OF_WEEK, firstDayOfWeek); set(java.util.Calendar.HOUR_OF_DAY, 0)
            set(java.util.Calendar.MINUTE, 0); set(java.util.Calendar.SECOND, 0)
        }
        return marks.values.count { it.done && it.updated >= c.timeInMillis }
    }
    fun mark(lessonId: String) = marks[lessonId]
    fun note(m: ReadMark) {
        marks = marks + (m.lessonId to m.copy(done = marks[m.lessonId]?.done ?: false))
        save()
    }
    fun setDone(lessonId: String, done: Boolean) {
        val m = marks[lessonId] ?: return
        marks = marks + (lessonId to m.copy(done = done, updated = now()))
        save()
    }

    // —— 收藏 / 笔记 / 重点 ——

    fun isFavorite(k: VerseKey) = favorites.containsKey(k)
    fun toggleFavorite(k: VerseKey) {
        if (isFavorite(k)) { favorites = favorites - k; tomb(favId(k)) }
        else { favorites = favorites + (k to now()); untomb(favId(k)) }
        save()
    }
    fun setNote(k: VerseKey, text: String) {
        val t = text.trim()
        if (t.isEmpty()) { notes = notes - k; tomb(noteId(k)) }
        else { notes = notes + (k to Note(k, t, now())); untomb(noteId(k)) }
        save()
    }
    fun highlight(k: VerseKey): Pen? = highlights[k]?.let { m -> runCatching { Pen.valueOf(m.color) }.getOrNull() }
    fun toggleHighlight(k: VerseKey, pen: Pen) = setHighlight(k, if (highlights[k]?.color == pen.name) null else pen)
    fun setHighlight(k: VerseKey, pen: Pen?) {
        if (pen == null) { highlights = highlights - k; tomb(hlId(k)) }
        else { highlights = highlights + (k to VerseMark(k, pen.name, now())); untomb(hlId(k)) }
        save()
    }
    val markedVerses: List<VerseMark> get() = highlights.values.sortedByDescending { it.updated }

    // —— 查经题 ——

    fun card(k: QKey) = questionCards[k]
    fun toggleQuestionHighlight(c: QuestionCard, pen: Pen) =
        setQuestionCard(c.copy(color = if (c.color == pen.name) null else pen.name))
    fun toggleQuestionFavorite(c: QuestionCard) = setQuestionCard(c.copy(favorite = !c.favorite))
    fun setQuestionCard(c: QuestionCard) {
        val next = c.copy(updated = now())
        if (next.color == null && !next.favorite) {
            questionCards = questionCards - next.key
            tomb(qId(next.key))
        } else {
            questionCards = questionCards + (next.key to next)
            untomb(qId(next.key))
        }
        save()
    }
    val markedQuestions: List<QuestionCard> get() = questionCards.values.filter { it.color != null }.sortedByDescending { it.updated }
    val favoriteQuestions: List<QuestionCard> get() = questionCards.values.filter { it.favorite }.sortedByDescending { it.updated }

    // —— 最近看过 / 整章收藏 ——

    fun visit(v: ChapterVisit) {
        val old = visits[v.id]
        if (old != null && v.updated - old.updated < 60_000) return
        var next = visits + (v.id to v)
        if (next.size > 60) next = next.values.sortedByDescending { it.updated }.take(40).associateBy { it.id }
        visits = next
        save()
    }
    val recentChapters: List<ChapterVisit> get() = visits.values.sortedByDescending { it.updated }

    fun isChapterFavorite(bookId: String, chapter: Int) = chapterFavs.containsKey("$bookId#$chapter")
    fun toggleChapterFavorite(bookId: String, bookName: String, chapter: Int) {
        val k = "$bookId#$chapter"
        if (chapterFavs.containsKey(k)) { chapterFavs = chapterFavs - k; tomb("chfav:$k") }
        else { chapterFavs = chapterFavs + (k to ChapterFav(bookId, bookName, chapter, now())); untomb("chfav:$k") }
        save()
    }
    val favoriteChapters: List<ChapterFav> get() = chapterFavs.values.sortedByDescending { it.updated }

    // —— 领受 ——

    fun addInsight(kind: String, book: BookInfo, chapter: Int, text: String) {
        val t = text.trim()
        if (t.isEmpty()) return
        val i = Insight(java.util.UUID.randomUUID().toString(), kind, book.id, book.name, chapter, t, false, now())
        insights = insights + (i.id to i)
        save()
    }
    fun updateInsight(i: Insight) {
        insights = insights + (i.id to i.copy(updated = now()))
        untomb("insight:${i.id}")
        save()
    }
    fun removeInsight(id: String) {
        insights = insights - id
        tomb("insight:$id")
        save()
    }
    fun insightsOf(bookId: String, chapter: Int) =
        insights.values.filter { it.bookId == bookId && it.chapter == chapter }.sortedByDescending { it.updated }
    val insightList: List<Insight> get() = insights.values.sortedByDescending { it.updated }

    // —— 排期与名单 ——

    val planList: List<StudyPlan> get() = plans.values.sortedByDescending { it.updated }

    fun savePlan(p: StudyPlan) {
        plans = plans + (p.id to p.copy(updated = now()))
        untomb("plan:${p.id}")
        save()
    }
    fun removePlan(id: String) {
        plans = plans - id
        tomb("plan:$id")
        save()
    }
    private fun mutate(planId: String, f: (StudyPlan) -> StudyPlan) {
        plans[planId]?.let { savePlan(f(it)) }
    }
    fun toggleSessionDone(planId: String, key: String) = mutate(planId) { p ->
        p.copy(done = if (p.done.contains(key)) p.done - key else p.done + key)
    }
    fun saveRoster(planId: String, members: List<Member>, rotation: List<String>) =
        mutate(planId) { it.copy(members = members, rotation = rotation) }
    fun saveGuests(planId: String, list: List<Member>) = mutate(planId) { it.copy(guests = list) }
    fun saveLeaders(planId: String, ids: List<String>) = mutate(planId) { it.copy(rotation = ids) }
    fun moveMember(planId: String, memberId: String, toFixed: Boolean) = mutate(planId) { p ->
        val fixed = p.roster.toMutableList()
        val guests = p.guestList.toMutableList()
        if (toFixed) guests.firstOrNull { it.id == memberId }?.let { guests.remove(it); fixed.add(it) }
        else fixed.firstOrNull { it.id == memberId }?.let { fixed.remove(it); guests.add(it) }
        p.copy(members = fixed, guests = guests,
               rotation = if (toFixed) p.rotation else p.rotation?.filter { it != memberId })
    }
    fun setLeader(planId: String, key: String, memberId: String?) = mutate(planId) { p ->
        val o = p.leaderOverride.orEmpty().toMutableMap()
        if (memberId == null) o.remove(key) else o[key] = memberId
        p.copy(leaderOverride = o)
    }
    fun addTask(planId: String, key: String, text: String, memberId: String?) {
        if (text.isBlank()) return
        mutate(planId) { p ->
            val m = p.tasks.orEmpty().toMutableMap()
            m[key] = m[key].orEmpty() + SessionTask.new(text.trim(), memberId)
            p.copy(tasks = m)
        }
    }
    fun toggleTask(planId: String, key: String, taskId: String) = mutate(planId) { p ->
        val m = p.tasks.orEmpty().toMutableMap()
        m[key] = m[key].orEmpty().map { if (it.id == taskId) it.copy(done = !it.done) else it }
        p.copy(tasks = m)
    }
    fun removeTask(planId: String, key: String, taskId: String) = mutate(planId) { p ->
        val m = p.tasks.orEmpty().toMutableMap()
        m[key] = m[key].orEmpty().filter { it.id != taskId }
        p.copy(tasks = m)
    }
    fun updateMember(planId: String, m: Member) {
        mutate(planId) { p ->
            when {
                p.roster.any { it.id == m.id } -> p.copy(members = p.roster.map { if (it.id == m.id) m else it })
                p.guestList.any { it.id == m.id } -> p.copy(guests = p.guestList.map { if (it.id == m.id) m else it })
                else -> p
            }
        }
        syncPerson(m)
    }

    fun addPerson(name: String) {
        val n = name.trim()
        if (n.isEmpty() || people.any { it.name == n }) return
        untomb("person:$n")
        people = people + Member.new(n)
        save()
    }
    fun removePerson(id: String) {
        people.firstOrNull { it.id == id }?.let { tomb("person:${it.name}") }
        people = people.filter { it.id != id }
        save()
    }
    fun updatePerson(m: Member) {
        people = people.map { if (it.id == m.id) m else it }
        save()
    }
    fun rememberPeople(ms: List<Member>) {
        var changed = false
        var list = people
        for (m in ms) if (list.none { it.name == m.name }) { list = list + m; changed = true }
        if (changed) { people = list; save() }
    }
    private fun syncPerson(m: Member) {
        val i = people.indexOfFirst { it.name == m.name }
        if (i < 0) return
        people = people.mapIndexed { idx, p ->
            if (idx == i) p.copy(phone = m.phone, contact = m.contact, note = m.note,
                                 birthYear = m.birthYear, birthMonth = m.birthMonth,
                                 birthDay = m.birthDay, birthLunar = m.birthLunar) else p
        }
        save()
    }

    // —— 删除标记 ——

    private fun tomb(id: String) { deleted = deleted + (id to now()) }
    private fun untomb(id: String) { deleted = deleted - id }

    /** 把云端那份并进来：同一条记录取 updated 晚的；对方删过的不收回来 */
    fun merge(r: UserFile): Boolean {
        var changed = false
        for ((id, at) in r.deleted) if ((deleted[id] ?: 0L) < at) { deleted = deleted + (id to at); changed = true }

        fun killed(id: String, at: Long) = (deleted[id] ?: 0L) >= at

        for (f in r.favorites) {
            val id = favId(f.key)
            if (killed(id, f.added)) { if (favorites.containsKey(f.key)) { favorites = favorites - f.key; changed = true }; continue }
            if ((favorites[f.key] ?: 0L) < f.added) { favorites = favorites + (f.key to f.added); changed = true }
        }
        for (n in r.notes) {
            val id = noteId(n.key)
            if (killed(id, n.updated)) { if (notes.containsKey(n.key)) { notes = notes - n.key; changed = true }; continue }
            if ((notes[n.key]?.updated ?: 0L) < n.updated) { notes = notes + (n.key to n); changed = true }
        }
        for (h in r.highlights) {
            val id = hlId(h.key)
            if (killed(id, h.updated)) { if (highlights.containsKey(h.key)) { highlights = highlights - h.key; changed = true }; continue }
            if ((highlights[h.key]?.updated ?: 0L) < h.updated) { highlights = highlights + (h.key to h); changed = true }
        }
        for (m in r.marks) if ((marks[m.lessonId]?.updated ?: 0L) < m.updated) { marks = marks + (m.lessonId to m); changed = true }
        for (q in r.questions) {
            val id = qId(q.key)
            if (killed(id, q.updated)) { if (questionCards.containsKey(q.key)) { questionCards = questionCards - q.key; changed = true }; continue }
            if ((questionCards[q.key]?.updated ?: 0L) < q.updated) { questionCards = questionCards + (q.key to q); changed = true }
        }
        for (v in r.visits) if ((visits[v.id]?.updated ?: 0L) < v.updated) { visits = visits + (v.id to v); changed = true }
        for (c in r.chapterFavs) {
            if (killed("chfav:${c.id}", c.updated)) { if (chapterFavs.containsKey(c.id)) { chapterFavs = chapterFavs - c.id; changed = true }; continue }
            if ((chapterFavs[c.id]?.updated ?: 0L) < c.updated) { chapterFavs = chapterFavs + (c.id to c); changed = true }
        }
        for (p in r.plans) {
            if (killed("plan:${p.id}", p.updated)) { if (plans.containsKey(p.id)) { plans = plans - p.id; changed = true }; continue }
            if ((plans[p.id]?.updated ?: 0L) < p.updated) { plans = plans + (p.id to p); changed = true }
        }
        for (i in r.insights) {
            if (killed("insight:${i.id}", i.updated)) { if (insights.containsKey(i.id)) { insights = insights - i.id; changed = true }; continue }
            if ((insights[i.id]?.updated ?: 0L) < i.updated) { insights = insights + (i.id to i); changed = true }
        }
        for (m in r.people) if (people.none { it.name == m.name } && !deleted.containsKey("person:${m.name}")) {
            people = people + m; changed = true
        }
        for (id in r.deleted.keys) if (id.startsWith("person:")) {
            val name = id.removePrefix("person:")
            if (people.any { it.name == name }) { people = people.filter { it.name != name }; changed = true }
        }
        val cutoff = now() - 90L * 24 * 3600 * 1000
        deleted = deleted.filterValues { it >= cutoff }
        if (changed) save()
        return changed
    }

    private fun save() = runCatching { file.writeText(json.encodeToString(UserFile.serializer(), snapshot())) }

    companion object {
        fun now() = System.currentTimeMillis()
        fun favId(k: VerseKey) = "fav:${k.book}-${k.chapter}-${k.verse}"
        fun noteId(k: VerseKey) = "note:${k.book}-${k.chapter}-${k.verse}"
        fun hlId(k: VerseKey) = "hl:${k.book}-${k.chapter}-${k.verse}"
        fun qId(k: QKey) = "q:${k.lessonId}#${k.number}"
    }
}

private fun now() = System.currentTimeMillis()
private fun favId(k: VerseKey) = UserData.favId(k)
private fun noteId(k: VerseKey) = UserData.noteId(k)
private fun hlId(k: VerseKey) = UserData.hlId(k)
private fun qId(k: QKey) = UserData.qId(k)

/** 课件里的 <b>…</b> / <br> 转成富文本（iOS 的 richText 同款）。 */
fun richText(s: String): androidx.compose.ui.text.AnnotatedString = androidx.compose.ui.text.buildAnnotatedString {
    var rest = s.replace("<br>", "\n")
    while (true) {
        val open = rest.indexOf("<b>")
        if (open < 0) { append(rest); break }
        append(rest.substring(0, open))
        rest = rest.substring(open + 3)
        val close = rest.indexOf("</b>").let { if (it < 0) rest.length else it }
        pushStyle(androidx.compose.ui.text.SpanStyle(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold))
        append(rest.substring(0, close)); pop()
        rest = if (close + 4 <= rest.length) rest.substring(close + 4) else ""
    }
}
