package app.joshlabs.chadao

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// MARK: - 读经：段落连排 + 按节交互
//
// 和 iOS 的 Paragraph.swift 同一套做法：一段里有好几节，整段排成一条文本，
// 点哪一节靠「点到的字符位置 → 落在哪一节的区间」反查。
// iOS 那边下沉到 UITextView，Compose 这边用 TextLayoutResult.getOffsetForPosition，道理一样。

// 文案 2026-09-23 从「中文 / 中英对照 / 英文」改成现在这样（和 iOS 一致）：
// 对照版本已经可以选繁體、KJV、NIV……写死「中英」在选了繁體时就是错的。
// 具体是哪两个版本在版本选择器里选，这里只说两栏怎么排。
enum class BibleMode(val label: String) {
    zh(tr("只看主版本")), both(tr("两栏对照")), en(tr("只看对照版本"));
    val showsZh get() = this != en
    val showsEn get() = this != zh
}

/** 一段：从某一节到下一段开始之前 */
private data class Para(val id: Int, val verses: List<Int>, val kind: String) {
    val indent: Int get() = when (kind) {
        "q", "q1" -> 16; "q2" -> 28; "q3" -> 40; else -> 0
    }
}

private fun paragraphsOf(store: Store, book: BookInfo, chapter: Int, count: Int): List<Para> {
    if (count <= 0) return emptyList()
    val starts = store.paragraphStarts(book, chapter).filter { it.v in 1..count }
    if (starts.isEmpty()) return listOf(Para(0, (1..count).toList(), "p"))
    val out = mutableListOf<Para>()
    if (starts.first().v > 1) out += Para(0, (1 until starts.first().v).toList(), "p")
    starts.forEachIndexed { i, s ->
        val end = if (i + 1 < starts.size) starts[i + 1].v - 1 else count
        if (s.v <= end) out += Para(out.size, (s.v..end).toList(), s.k)
    }
    return out
}

/**
 * 连排正文。
 *
 * - 单击：画笔点亮时就是画重点，否则跳到引用这一节的查经题
 * - 双击：画重点（用上次那支笔）
 * - 长按：底部小条（换色 / 收藏 / 写笔记）
 */
@Composable
fun ParagraphBible(
    book: BookInfo,
    chapter: Int,
    mode: BibleMode,
    cited: Set<Int>,
    speaking: Int?,
    pen: Pen,
    penOn: Boolean,
    canJump: Boolean,
    onVerse: (Int) -> Unit,
    onBar: (VerseKey) -> Unit,
    modifier: Modifier = Modifier,
) {
    val store = LocalStore.current
    val user = LocalUser.current
    val zh = store.verses(book, chapter)
    val en = if (mode.showsEn) store.parallelVerses(book, chapter) else emptyList()
    val heads = store.headings(book, chapter)
    val paras = remember(book.id, chapter, zh.size) { paragraphsOf(store, book, chapter, zh.size) }
    val state = rememberLazyListState()

    // 引用跳转 / 朗读推进时把那一段滚到眼前
    LaunchedEffect(cited, speaking) {
        val v = speaking ?: cited.minOrNull() ?: return@LaunchedEffect
        val i = paras.indexOfFirst { v in it.verses }
        if (i >= 0) runCatching { state.animateScrollToItem(i) }
    }

    LazyColumn(state = state, modifier = modifier, contentPadding = PaddingValues(
        start = 18.dp, end = 18.dp, top = Gap.tight.dp, bottom = 120.dp)) {
        // 读之前先求开眼（诗 119:18）。一行字，滑一下就过去
        item(key = "pray") { PrayLine() }
        // 联网版本要等网络，这几百毫秒得有个交代，不能一片空白像坏了
        item(key = "online-status") {
            OnlineVerseStatus(store.primaryID, book, chapter)
            if (mode.showsEn) OnlineVerseStatus(store.parallelID, book, chapter)
        }
        items(paras, key = { it.id }) { p ->
            Column(Modifier.padding(bottom = 14.dp, start = p.indent.dp)) {
                heads[p.verses.firstOrNull() ?: 0]?.let { h ->
                    val title = if (mode == BibleMode.en && h.en.isNotEmpty()) h.en else h.zh
                    if (title.isNotEmpty()) {
                        Text(title, fontSize = 16.sp, fontWeight = FontWeight.SemiBold,
                             color = Palette.clayD, fontFamily = Ming,
                             modifier = Modifier.padding(top = if (p.id == 0) 0.dp else 8.dp, bottom = 4.dp))
                        if (mode == BibleMode.both && h.en.isNotEmpty()) {
                            Text(h.en, fontSize = 12.sp, color = Palette.ink2, modifier = Modifier.padding(bottom = 4.dp))
                        }
                    }
                }
                if (mode == BibleMode.both && en.isNotEmpty()) {
                    // 两个版本一节一节对照：这节主版本、紧跟这节对照版本，再下一节
                    // （JOSHUA 2026-10-14「要一句一句对照的」；原来整段中文排完才轮到整段英文）
                    p.verses.forEachIndexed { i, v ->
                        if (i > 0) Spacer(Modifier.height(8.dp))
                        VerseFlow(book, chapter, listOf(v), zh, false, mode, cited, speaking, pen, penOn, canJump, onVerse, onBar)
                        Spacer(Modifier.height(2.dp))
                        VerseFlow(book, chapter, listOf(v), en, true, mode, cited, speaking, pen, penOn, canJump, onVerse, onBar)
                    }
                } else {
                if (mode.showsZh) {
                    VerseFlow(book, chapter, p.verses, zh, false, mode, cited, speaking, pen, penOn, canJump, onVerse, onBar)
                }
                if (mode.showsEn && en.isNotEmpty()) {
                    Spacer(Modifier.height(4.dp))
                    VerseFlow(book, chapter, p.verses, en, true, mode, cited, speaking, pen, penOn, canJump, onVerse, onBar)
                }
                }
            }
        }
        // 版权译本的署名。**跟着经文走、不能收起**——这是授权条件。
        item(key = "notice") {
            BibleNotice(if (mode.showsEn) listOf(store.primaryID, store.parallelID)
                        else listOf(store.primaryID))
        }
    }
}

@Composable
private fun VerseFlow(
    book: BookInfo,
    chapter: Int,
    verses: List<Int>,
    texts: List<String>,
    english: Boolean,
    mode: BibleMode,
    cited: Set<Int>,
    speaking: Int?,
    pen: Pen,
    penOn: Boolean,
    canJump: Boolean,
    onVerse: (Int) -> Unit,
    onBar: (VerseKey) -> Unit,
) {
    val user = LocalUser.current
    val ink = if (english && mode == BibleMode.both) Palette.ink2 else Palette.ink
    val num = Palette.ink2
    val citeBg = Palette.cite
    val speakBg = Palette.speak
    // 颜色必须在 @Composable 里先取好：buildAnnotatedString 的 lambda 不是 @Composable
    val fills = Pen.entries.associateWith { it.fill }

    val ranges = remember { mutableStateListOf<Pair<Int, IntRange>>() }
    val text = remember(verses, texts, cited, speaking, user.highlights, english, mode) {
        ranges.clear()
        buildAnnotatedString {
            for (v in verses) {
                val t = texts.getOrNull(v - 1).orEmpty()
                if (t.isEmpty()) continue
                withStyle(SpanStyle(fontSize = 11.sp, color = num, baselineShift = BaselineShift.Superscript)) {
                    append("$v ")
                }
                val start = length
                val k = VerseKey(book.id, chapter, v)
                val mark = user.highlights[k]?.color?.let { runCatching { Pen.valueOf(it) }.getOrNull() }
                val bg = when {
                    mark != null && (if (mode.showsZh) !english else true) -> fills[mark] ?: Color.Transparent
                    v == speaking -> speakBg
                    cited.contains(v) -> citeBg
                    else -> Color.Transparent
                }
                withStyle(SpanStyle(color = ink, background = bg,
                                    fontSize = if (english) 15.sp else 17.sp)) {
                    append(if (english) "$t " else t)
                }
                ranges.add(v to (start until length))
            }
        }
    }

    var layout by remember { mutableStateOf<TextLayoutResult?>(null) }
    fun verseAt(x: Float, y: Float): Int? {
        val l = layout ?: return null
        val off = l.getOffsetForPosition(androidx.compose.ui.geometry.Offset(x, y))
        return ranges.firstOrNull { off in it.second }?.first
            ?: ranges.lastOrNull { it.second.last <= off }?.first
    }

    Text(
        text,
        fontFamily = Song,
        lineHeight = if (english) 22.sp else 30.sp,
        color = ink,
        onTextLayout = { layout = it },
        modifier = Modifier.fillMaxWidth().pointerInput(text, penOn, pen, canJump) {
            detectTapGestures(
                onTap = { pos ->
                    verseAt(pos.x, pos.y)?.let { v ->
                        if (penOn) user.toggleHighlight(VerseKey(book.id, chapter, v), pen)
                        else if (canJump) onVerse(v)
                    }
                },
                onDoubleTap = { pos ->
                    verseAt(pos.x, pos.y)?.let { v ->
                        val k = VerseKey(book.id, chapter, v)
                        user.toggleHighlight(k, pen)
                        onBar(k)
                    }
                },
                onLongPress = { pos ->
                    verseAt(pos.x, pos.y)?.let { v -> onBar(VerseKey(book.id, chapter, v)) }
                },
            )
        },
    )
}

/** 双击 / 长按之后贴底的小条：换色、收藏、写笔记 */
@Composable
fun MarkBar(key: VerseKey, ref: String, pen: Pen, setPen: (Pen) -> Unit, onNote: () -> Unit, onClose: () -> Unit) {
    val user = LocalUser.current
    Surface(color = Palette.card, shape = RoundedCornerShape(R8.large.dp), shadowElevation = 8.dp,
            modifier = Modifier.padding(horizontal = Gap.row.dp)) {
        Column(Modifier.padding(Gap.row.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(ref, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Palette.clayD, fontFamily = Song)
                Spacer(Modifier.weight(1f))
                IconButton(onClick = onClose) { Icon(Icons.Filled.Close, null, tint = Palette.ink2) }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(Gap.tight.dp), verticalAlignment = Alignment.CenterVertically) {
                for (p in Pen.entries) {
                    val on = user.highlight(key) == p
                    Box(Modifier.size(30.dp).background(p.dot, CircleShape)
                        .clickable { setPen(p); user.toggleHighlight(key, p) }) {
                        if (on) Icon(Icons.Filled.Check, null, Modifier.align(Alignment.Center).size(16.dp), tint = Color.White)
                    }
                }
                Spacer(Modifier.weight(1f))
                val fav = user.isFavorite(key)
                IconButton(onClick = { user.toggleFavorite(key) }) {
                    Icon(if (fav) Icons.Filled.Star else Icons.Filled.StarBorder, null,
                         tint = if (fav) Palette.amberD else Palette.ink2)
                }
                IconButton(onClick = onNote) { Icon(Icons.Filled.EditNote, null, tint = Palette.ink2) }
            }
        }
    }
}

/** 画笔浮条：一眼知道自己还在画笔模式 */
@Composable
fun PenBar(pen: Pen, setPen: (Pen) -> Unit, onClose: () -> Unit) {
    Surface(color = Palette.card, shape = RoundedCornerShape(R8.large.dp), shadowElevation = 8.dp,
            modifier = Modifier.padding(horizontal = Gap.row.dp)) {
        Row(Modifier.padding(horizontal = Gap.card.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Gap.tight.dp)) {
            Icon(Icons.Filled.Brush, null, Modifier.size(16.dp), tint = Palette.clayD)
            Text(tr("点哪一节就画哪一节"), fontSize = 12.sp, color = Palette.ink2, fontFamily = Song)
            Spacer(Modifier.weight(1f))
            for (p in Pen.entries) {
                Box(Modifier.size(22.dp).background(p.dot, CircleShape).clickable { setPen(p) }) {
                    if (p == pen) Icon(Icons.Filled.Check, null, Modifier.align(Alignment.Center).size(13.dp), tint = Color.White)
                }
            }
            TextButton(onClick = onClose) { Text(tr("收笔"), fontSize = 12.sp, color = Palette.clayD) }
        }
    }
}
