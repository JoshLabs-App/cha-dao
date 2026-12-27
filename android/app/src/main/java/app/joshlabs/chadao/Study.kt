package app.joshlabs.chadao

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// MARK: - 查经页（和 iOS 的 StudyView / StepSection / QuestionRow / ClosingCards 对齐）
//
// 环节是大标题，点标题收起；**备课档只开第一个，现场档全展开**。
// 参考思路备课档默认展开、现场档默认收起 —— 现场把答案摊在眼前，人会照着念。
// 观察题两档都默认收起（2026-09-25）：观察的答案本来就在经文里，先自己在经文里找。
// 每一章最后固定两问：这段怎样指向基督 / 此刻圣灵光照了什么，写下来存成「领受」。

@Composable
fun StudyView(
    lessons: List<Lesson>,
    book: BookInfo,
    chapter: Int,
    verseFilter: Int?,
    setFilter: (Int?) -> Unit,
    onCite: (Set<Int>) -> Unit,
) {
    val store = LocalStore.current
    val user = LocalUser.current
    val prefs = LocalPrefs.current
    val fieldMode = prefs.getBoolean("fieldMode", false)

    if (lessons.isEmpty()) {
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.Center,
               horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(Icons.Filled.MenuBook, null, Modifier.size(44.dp), tint = Parch.muted)
            Text(tr("这一章还没有查经"), fontWeight = FontWeight.SemiBold, fontSize = 20.sp,
                 color = Parch.ink, fontFamily = Ming, modifier = Modifier.padding(top = 10.dp))
        }
        return
    }

    LaunchedEffect(lessons.first().id) {
        val l = lessons.first()
        val old = user.mark(l.id)
        user.note(ReadMark(l.id, book.id, book.name, chapter, l.title,
                           old?.stepKind ?: l.flow.firstOrNull()?.kind ?: "开场",
                           old?.questionNumber ?: 0, l.questionCount, old?.done ?: false,
                           System.currentTimeMillis()))
    }

    LazyColumn(contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 130.dp),
               verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (verseFilter != null) item {
            Row(Modifier.fillMaxWidth().background(Palette.amberBg, RoundedCornerShape(R8.card.dp)).padding(12.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.FilterList, null, tint = Palette.amberD)
                Spacer(Modifier.width(6.dp))
                Text(tr("只看引用第 {0} 节的题", verseFilter), fontWeight = FontWeight.SemiBold,
                     fontSize = 15.sp, fontFamily = Song, modifier = Modifier.weight(1f))
                TextButton({ setFilter(null) }) { Text(tr("显示全部"), color = Palette.clayD) }
            }
        }
        for (l in lessons) {
            if (verseFilter == null) item(key = "h-${l.id}") { LessonHeader(l, onCite) }
            var offset = 0
            l.flow.forEachIndexed { si, step ->
                val start = offset
                offset += step.questions?.size ?: 0
                val qs = step.questions.orEmpty()
                    .filter { verseFilter == null || verseFilter in store.cites(it, book, chapter) }
                // 「承诺」环节 2026-09-25 取消（去流程化）；旧内容包里还有的话不显示
                if (step.kind != "承诺" && (verseFilter == null || qs.isNotEmpty())) item(key = "s-${l.id}-$si-$verseFilter") {
                    StepSection(step, qs, book, chapter, l.id, start, si == 0, fieldMode, onCite)
                }
            }
        }
        if (verseFilter == null) item(key = "closing") { ClosingCards(book, chapter) }
        // 资料只是辅助（Josh 2026-09-25）
        if (verseFilter == null) item(key = "tool-note") { ToolNote() }
    }
}

/** 一个环节：大标题 + 可收起 */
@Composable
fun StepSection(
    step: Step,
    questions: List<Question>,
    book: BookInfo,
    chapter: Int,
    lessonId: String,
    numberOffset: Int,
    isFirst: Boolean,
    fieldMode: Boolean,
    onCite: (Set<Int>) -> Unit,
) {
    val store = LocalStore.current
    val tone = Tone.of(step.kind)
    var collapsed by remember(lessonId, step.kind) { mutableStateOf(if (fieldMode) false else !isFirst) }

    Column(Modifier.fillMaxWidth()) {
        Row(Modifier.fillMaxWidth().clickable { collapsed = !collapsed }.padding(vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Icon(tone.icon, null, Modifier.size(20.dp), tint = Palette.clayD.copy(alpha = tone.emphasis))
            Spacer(Modifier.width(8.dp))
            Text(tr(step.kind), fontSize = 22.sp, fontWeight = FontWeight.SemiBold,
                 fontFamily = Song, color = Palette.ink)
            Spacer(Modifier.width(8.dp))
            if (questions.isNotEmpty()) {
                Text(tr("{0} 题", questions.size), fontSize = 12.sp, color = Palette.ink2)
            }
            Spacer(Modifier.weight(1f))
            Icon(if (collapsed) Icons.Filled.ExpandMore else Icons.Filled.ExpandLess, null, tint = Palette.ink2)
        }
        step.leaderNote?.takeIf { !collapsed && it.isNotBlank() }?.let {
            Text(richText(it), fontSize = 14.sp, color = Palette.ink2, fontFamily = Song,
                 modifier = Modifier.padding(bottom = 8.dp))
        }
        AnimatedVisibility(!collapsed) {
            Column(verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {
                questions.forEachIndexed { i, q ->
                    QuestionRow(q, numberOffset + i + 1, tone, book, chapter, lessonId, step.kind, fieldMode, onCite)
                }
            }
        }
    }
}

/** 一道题：收藏 / 画重点（长按）、参考思路、引用经文直接摊开 */
@Composable
fun QuestionRow(
    q: Question,
    number: Int,
    tone: Tone,
    book: BookInfo,
    chapter: Int,
    lessonId: String,
    stepKind: String,
    fieldMode: Boolean,
    onCite: (Set<Int>) -> Unit,
) {
    val store = LocalStore.current
    val user = LocalUser.current
    val prefs = LocalPrefs.current
    var open by remember(lessonId, number) { mutableStateOf(!fieldMode && stepKind != "观察") }
    var menu by remember { mutableStateOf(false) }

    val key = QKey(lessonId, number)
    val card = user.card(key)
    val cited = store.cites(q, book, chapter)
    val refs = store.parseRefs(q.textualBasis, book)
    val penColor = card?.color?.let { runCatching { Pen.valueOf(it) }.getOrNull() }

    Box {
        Row(Modifier.fillMaxWidth()
                .clip(RoundedCornerShape(R8.card.dp))
                .background(penColor?.fill ?: Parch.surface)
                .border(1.dp, Parch.border, RoundedCornerShape(R8.card.dp))
                .clickable { open = !open }
                .padding(Gap.card.dp),
            verticalAlignment = Alignment.Top) {
            // 题号：中性一颗，强调色留给出处（2026-09-23 收敛）
            Box(Modifier.size(26.dp).background(Palette.edge.copy(alpha = 0.35f), CircleShape),
                contentAlignment = Alignment.Center) {
                Text("$number", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Palette.ink2)
            }
            Spacer(Modifier.width(11.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(9.dp)) {
                Text(richText(q.text), fontSize = 17.sp, color = Palette.ink, fontFamily = Song, lineHeight = 26.sp)

                Row(verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    if (q.expectedAnswer != null) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(if (open) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null,
                                 Modifier.size(14.dp), tint = Palette.amberD)
                            Text(tr("参考思路"), fontSize = 13.sp, color = Palette.amberD, fontFamily = Song)
                        }
                    }
                    q.textualBasis?.let { b ->
                        Text(b, fontSize = 13.sp, color = Palette.ink2, fontFamily = Song,
                             modifier = Modifier.clickable { if (cited.isNotEmpty()) onCite(cited) })
                    }
                    Spacer(Modifier.weight(1f))
                    if (card?.favorite == true) {
                        Icon(Icons.Filled.Star, null, Modifier.size(14.dp), tint = Palette.amberD)
                    }
                    IconButton(onClick = { menu = true }, modifier = Modifier.size(24.dp)) {
                        Icon(Icons.Filled.MoreHoriz, null, Modifier.size(16.dp), tint = Palette.ink2)
                    }
                }

                // 引用的经文直接摊在卡片里，按段落连排（不是一节一行）
                if (open && refs.isNotEmpty()) {
                    Column(Modifier.fillMaxWidth()
                            .background(Palette.scripture, RoundedCornerShape(R8.small.dp))
                            .padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        for (r in refs) {
                            Text("${tr(r.book.name)} ${r.chapter}:${r.verses.firstOrNull()}" +
                                 (if ((r.verses.size) > 1) "-${r.verses.last()}" else ""),
                                 fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
                                 color = Palette.clayD, fontFamily = Song)
                            val ink = Palette.ink
                            val num = Palette.ink2
                            Text(buildAnnotatedString {
                                for (v in r.verses) {
                                    val t = store.verseText(VerseKey(r.book.id, r.chapter, v))
                                    if (t.isEmpty()) continue
                                    withStyle(SpanStyle(fontSize = 10.sp, color = num,
                                                        baselineShift = BaselineShift.Superscript)) { append("$v ") }
                                    withStyle(SpanStyle(fontSize = 15.sp, color = ink)) { append(t) }
                                }
                            }, fontFamily = Song, lineHeight = 24.sp)
                        }
                    }
                }

                if (open) q.expectedAnswer?.let { a ->
                    Text(richText(a), fontSize = 15.sp, color = Palette.ink, fontFamily = Song, lineHeight = 23.sp,
                         modifier = Modifier.fillMaxWidth()
                             .background(Palette.amberBg.copy(alpha = 0.7f), RoundedCornerShape(R8.small.dp))
                             .padding(12.dp))
                }
            }
        }

        DropdownMenu(menu, onDismissRequest = { menu = false }) {
            val base = QuestionCard(key, book.id, book.name, chapter, stepKind, q.text,
                                    card?.color, card?.favorite ?: false, System.currentTimeMillis())
            DropdownMenuItem(text = { Text(if (card?.favorite == true) tr("取消收藏") else tr("收藏这道题")) },
                             leadingIcon = { Icon(Icons.Filled.Star, null) },
                             onClick = { user.toggleQuestionFavorite(base); menu = false })
            for (p in Pen.entries) {
                DropdownMenuItem(text = { Text(tr("画重点 · {0}", p.label)) },
                                 leadingIcon = { Box(Modifier.size(14.dp).background(p.dot, CircleShape)) },
                                 onClick = {
                                     user.toggleQuestionHighlight(base, p)
                                     prefs.edit().putString("markColor", p.name).apply()
                                     menu = false
                                 })
            }
        }
    }
}

/** 查完这一章，停在两件事上：指向基督 / 此刻圣灵光照了什么 */
@Composable
fun ClosingCards(book: BookInfo, chapter: Int) {
    Column(Modifier.padding(top = Gap.tight.dp), verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {
        Text(tr("查完这一章，停在两件事上"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
             color = Palette.ink2, fontFamily = Song)
        InsightCard("christ", tr("这段怎样指向基督"), Icons.Filled.Add,
                    tr("问「这段在神救赎故事的哪一环」，不要硬挤预表。诚实的答案常常是：这段显出人的罪与神的圣洁，所以我们需要一位救主。"),
                    book, chapter)
        InsightCard("light", tr("此刻圣灵光照了什么"), Icons.Filled.LocalFireDepartment,
                    tr("先安静一分钟再写。写下来的是领受和回应，不是「这节的意思是」——那是解释环节的事。"),
                    book, chapter)
    }
}

@Composable
private fun InsightCard(kind: String, title: String, icon: androidx.compose.ui.graphics.vector.ImageVector,
                        hint: String, book: BookInfo, chapter: Int) {
    val user = LocalUser.current
    var text by remember { mutableStateOf("") }
    val mine = user.insightsOf(book.id, chapter).filter { it.kind == kind }

    Column(Modifier.fillMaxWidth()
            .background(Palette.clayBg.copy(alpha = 0.45f), RoundedCornerShape(R8.card.dp))
            .border(1.dp, Palette.clay.copy(alpha = 0.25f), RoundedCornerShape(R8.card.dp))
            .padding(Gap.card.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(icon, null, Modifier.size(16.dp), tint = Palette.clayD)
            Text(title, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = Palette.ink, fontFamily = Ming)
        }
        Text(hint, fontSize = 14.sp, color = Palette.ink2, fontFamily = Song, lineHeight = 21.sp)

        for (i in mine) {
            Row(Modifier.fillMaxWidth().background(Palette.scripture, RoundedCornerShape(R8.small.dp)).padding(10.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                IconButton(onClick = { user.updateInsight(i.copy(keep = !i.keep)) }, modifier = Modifier.size(24.dp)) {
                    Icon(Icons.Filled.Favorite, null, Modifier.size(14.dp),
                         tint = if (i.keep) Palette.amberD else Palette.edge)
                }
                Text(i.text, fontSize = 15.sp, color = Palette.ink, fontFamily = Song,
                     lineHeight = 22.sp, modifier = Modifier.weight(1f))
                IconButton(onClick = { user.removeInsight(i.id) }, modifier = Modifier.size(24.dp)) {
                    Icon(Icons.Filled.Close, null, Modifier.size(12.dp), tint = Palette.edge)
                }
            }
        }

        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                value = text, onValueChange = { text = it },
                placeholder = { Text(if (kind == "christ") tr("写下这一段怎样指向祂…") else tr("写下此刻领受到的…"),
                                     fontSize = 14.sp, color = Palette.ink2) },
                modifier = Modifier.weight(1f), maxLines = 5,
                colors = OutlinedTextFieldDefaults.colors(
                    focusedContainerColor = Palette.card, unfocusedContainerColor = Palette.card,
                    focusedBorderColor = Palette.clay, unfocusedBorderColor = Palette.edge),
            )
            IconButton(onClick = {
                user.addInsight(kind, book, chapter, text)
                text = ""
            }, enabled = text.isNotBlank()) {
                Icon(Icons.Filled.CheckCircle, null, tint = if (text.isNotBlank()) Palette.clayD else Palette.edge)
            }
        }
    }
}
