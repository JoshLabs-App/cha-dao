package app.joshlabs.chadao

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.*
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// MARK: - 章页（和 iOS 的 ChapterView 对齐）
//
// 工具全在右上角：‹ › 翻页、目录、画笔、朗读、⋯（收藏本章 / 笔记 / 搜索 / 现场模式）。
// 翻页**不入栈**：book/chapter 是本页的 state，翻页只换内容，连读十章不会压十层返回。

@Composable
fun ChapterScreen(s: Screen.Chapter) {
    val store = LocalStore.current
    val user = LocalUser.current
    val nav = LocalNav.current
    val reader = LocalReader.current
    val prefs = LocalPrefs.current

    var book by remember { mutableStateOf(s.book) }
    var chapter by remember { mutableIntStateOf(s.chapter) }
    var tab by remember { mutableStateOf(if (s.study) 1 else 0) }
    var highlight by remember { mutableStateOf(s.verse?.let { v -> (v..(s.through ?: v)).toSet() } ?: emptySet()) }
    var verseFilter by remember { mutableStateOf<Int?>(null) }
    var barKey by remember { mutableStateOf<VerseKey?>(null) }
    var noteKey by remember { mutableStateOf<VerseKey?>(null) }
    var picking by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    var sharing by remember { mutableStateOf(false) }
    var auto by remember { mutableStateOf(false) }

    var penOn by remember { mutableStateOf(prefs.getBoolean("penMode", false)) }
    var pen by remember { mutableStateOf(runCatching { Pen.valueOf(prefs.getString("markColor", null) ?: "yellow") }.getOrDefault(Pen.yellow)) }
    // 显示模式放在 Store 里（版本选择器要能顺手打开两栏，见 Data.kt 的 bibleMode）
    val mode = store.bibleMode
    var fieldMode by remember { mutableStateOf(prefs.getBoolean("fieldMode", false)) }
    LaunchedEffect(penOn) { prefs.edit().putBoolean("penMode", penOn).apply() }
    LaunchedEffect(pen) { prefs.edit().putString("markColor", pen.name).apply() }
    LaunchedEffect(fieldMode) { prefs.edit().putBoolean("fieldMode", fieldMode).apply() }

    val lessons = store.lessons(book, chapter)

    // 进章记一笔「最近看过」；翻页后再记一次
    LaunchedEffect(book.id, chapter) {
        user.visit(ChapterVisit(book.id, book.name, chapter, lessons.isNotEmpty(), System.currentTimeMillis()))
        if (auto) {
            auto = false
            reader.start(store, book, chapter, mode)
        } else if (reader.playing && !reader.isReading(book.id, chapter)) {
            reader.stop()
        }
    }
    // 一章念完、设了「接下一章」
    LaunchedEffect(reader.pendingNext) {
        if (!reader.pendingNext) return@LaunchedEffect
        reader.pendingNext = false
        val next = store.nextChapter(book, chapter)
        if (next == null) reader.stop()
        else { auto = true; book = next.first; chapter = next.second; highlight = emptySet(); verseFilter = null }
    }

    fun go(t: Pair<BookInfo, Int>?) {
        t ?: return
        highlight = emptySet(); verseFilter = null
        book = t.first; chapter = t.second
    }

    Column(Modifier.fillMaxSize()) {
        // ⚠️ 圣经 / 查经 的切换**不能放进 Bar 的 center**（2026-09-23 真机发现）。
        //
        // `CenterAlignedTopAppBar` 右边这排是 6 个图标（6×48dp = 288dp），
        // 左边返回还要 48dp，三星只有 360dp 宽，留给中间标题的只剩 24dp——
        // 「圣经」两个字被压成 29px 直接看不见，「查经」还和「上一章」重叠 14px。
        // iPhone 是 440pt 才放得下，安卓放不下。
        //
        // 所以这里把切换挪到工具栏**下面单独一行**：图标一个不少，切换完整可点。
        // 标题留空：这一行放不下。6 个图标占 288dp + 返回 48dp，360dp 宽的机器
        // 只剩 24dp 给标题——「约翰」会被挤成竖排（2026-09-23 真机实拍）。
        // 书名和章号挪到下面那一行，和切换并排。
        Bar("") {
            IconButton(onClick = { go(store.prevChapter(book, chapter)) },
                       enabled = store.prevChapter(book, chapter) != null) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, tr("上一章"), tint = Palette.ink2)
            }
            IconButton(onClick = { go(store.nextChapter(book, chapter)) },
                       enabled = store.nextChapter(book, chapter) != null) {
                Icon(Icons.AutoMirrored.Filled.ArrowForward, tr("下一章"), tint = Palette.ink2)
            }
            IconButton(onClick = { picking = true }) { Icon(Icons.AutoMirrored.Filled.List, tr("目录"), tint = Palette.ink2) }
            IconButton(onClick = { penOn = !penOn }) {
                Icon(Icons.Filled.Brush, tr("画笔"), tint = if (penOn) Palette.clayD else Palette.ink2)
            }
            IconButton(onClick = {
                if (reader.isReading(book.id, chapter)) reader.toggle() else reader.start(store, book, chapter, mode)
            }) {
                Icon(
                    if (reader.isReading(book.id, chapter) && !reader.paused) Icons.Filled.GraphicEq else Icons.Filled.PlayCircle,
                    tr("朗读"), tint = if (reader.isReading(book.id, chapter)) Palette.clayD else Palette.ink2,
                )
            }
            Box {
                IconButton(onClick = { menu = true }) { Icon(Icons.Filled.MoreVert, tr("更多"), tint = Palette.ink2) }
                DropdownMenu(menu, onDismissRequest = { menu = false }) {
                    DropdownMenuItem(text = { Text(tr("分享本章")) },
                                     leadingIcon = { Icon(Icons.Filled.Share, null) },
                                     onClick = { menu = false; sharing = true })
                    DropdownMenuItem(text = { Text(if (fieldMode) tr("现场模式 · 开") else tr("现场模式 · 关")) },
                                     leadingIcon = { Icon(Icons.Filled.Groups, null) },
                                     onClick = { fieldMode = !fieldMode; menu = false })
                    HorizontalDivider()
                    val fav = user.isChapterFavorite(book.id, chapter)
                    DropdownMenuItem(text = { Text(if (fav) tr("取消收藏本章") else tr("收藏本章")) },
                                     leadingIcon = { Icon(if (fav) Icons.Filled.Star else Icons.Filled.StarBorder, null) },
                                     onClick = { user.toggleChapterFavorite(book.id, book.name, chapter); menu = false })
                    DropdownMenuItem(text = { Text(tr("经文：{0}", mode.label)) },
                                     leadingIcon = { Icon(Icons.Filled.Translate, null) },
                                     onClick = {
                                         store.bibleMode = BibleMode.entries[(mode.ordinal + 1) % BibleMode.entries.size]
                                         menu = false
                                     })
                    DropdownMenuItem(text = { Text(tr("朗读：{0} · {1}", reader.voice.label, reader.finish.label)) },
                                     leadingIcon = { Icon(Icons.Filled.RecordVoiceOver, null) },
                                     onClick = {
                                         reader.finish = ReadFinish.entries[(reader.finish.ordinal + 1) % ReadFinish.entries.size]
                                         menu = false
                                     })
                    DropdownMenuItem(text = { Text(tr("我的笔记")) },
                                     leadingIcon = { Icon(Icons.AutoMirrored.Filled.ListAlt, null) },
                                     onClick = { menu = false; nav.push(Screen.Notes) })
                    DropdownMenuItem(text = { Text(tr("搜索")) },
                                     leadingIcon = { Icon(Icons.Filled.Search, null) },
                                     onClick = { menu = false; nav.push(Screen.Search) })
                    // 版本选择器。**注意别只加在 Screens.kt 的 TextSizeMenu 里**——
                    // 章页这个 ⋯ 菜单是自己建的，不走那个组件，2026-09-23 真机上就是这么发现漏的。
                    VersionPickerRows()
                    // 字号：iOS 的 ⋯ 菜单最后一段就是这五档，安卓这边原来漏了
                    HorizontalDivider()
                    val size = LocalTextSize.current
                    textSizeLabels.forEachIndexed { i, label ->
                        DropdownMenuItem(
                            text = { Text(tr("字号 · {0}", label)) },
                            leadingIcon = {
                                if (size.intValue == i) Icon(Icons.Filled.Check, null, tint = Palette.clayD)
                            },
                            onClick = { size.intValue = i },
                        )
                    }
                }
            }
        }

        // 书名 + 章号在左，圣经 / 查经 切换居中。两样都是从 Bar 里挪出来的
        // （Bar 那一行放不下，原因见上面那段注释）。
        Box(Modifier.fillMaxWidth().padding(start = Gap.card.dp, end = Gap.card.dp, bottom = 6.dp)) {
            Text("${tr(book.name)} $chapter", fontSize = 17.sp, fontFamily = Song,
                 fontWeight = FontWeight.SemiBold, color = Palette.ink,
                 modifier = Modifier.align(Alignment.CenterStart))
            if (lessons.isNotEmpty()) {
                Row(Modifier.align(Alignment.Center),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf(tr("圣经"), tr("查经")).forEachIndexed { i, t ->
                        val on = tab == i
                        Text(t, fontSize = 14.sp, fontFamily = Song,
                             fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal,
                             color = if (on) Palette.onClay else Palette.ink2,
                             modifier = Modifier
                                 .background(if (on) Palette.clay else Color.Transparent,
                                             RoundedCornerShape(R8.small.dp))
                                 .clickable { tab = i }
                                 .padding(horizontal = 16.dp, vertical = 6.dp))
                    }
                }
            }
        }

        Box(Modifier.weight(1f)) {
            if (tab == 0 || lessons.isEmpty()) {
                ParagraphBible(
                    book = book, chapter = chapter, mode = mode, cited = highlight,
                    speaking = if (reader.isReading(book.id, chapter)) reader.verse else null,
                    pen = pen, penOn = penOn, canJump = lessons.isNotEmpty(),
                    onVerse = { v -> highlight = emptySet(); verseFilter = v; tab = 1 },
                    onBar = { barKey = it },
                    modifier = Modifier.fillMaxSize(),
                )
            } else {
                StudyView(lessons, book, chapter, verseFilter, { verseFilter = it },
                          onCite = { vs -> highlight = vs; tab = 0 })
            }

            Column(Modifier.align(Alignment.BottomCenter).padding(bottom = 12.dp),
                   verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (penOn) PenBar(pen, { pen = it }) { penOn = false }
                barKey?.let { k ->
                    MarkBar(k, "${tr(book.name)} ${k.chapter}:${k.verse}", pen, { pen = it },
                            onNote = { noteKey = k }, onClose = { barKey = null })
                }
            }
        }
    }

    if (sharing) ShareSheet(book, chapter) { sharing = false }
    if (picking) {
        ChapterPicker(book, chapter, onPick = { b, c -> picking = false; go(b to c) }, onDismiss = { picking = false })
    }
    noteKey?.let { k -> NoteEditor(k) { noteKey = null } }
}

/** 读经时随手翻目录：左边书卷、右边章号，点一下就换过去 */
@Composable
fun ChapterPicker(current: BookInfo, chapter: Int, onPick: (BookInfo, Int) -> Unit, onDismiss: () -> Unit) {
    val store = LocalStore.current
    var sel by remember { mutableStateOf(current) }
    AlertDialog(
        onDismissRequest = onDismiss,
        confirmButton = { TextButton(onClick = onDismiss) { Text(tr("关闭")) } },
        title = { Text(tr("圣经目录"), fontFamily = Song, fontWeight = FontWeight.SemiBold) },
        text = {
            Row(Modifier.height(420.dp)) {
                LazyColumn(Modifier.width(132.dp)) {
                    items(store.books, key = { it.id }) { b ->
                        val on = b.id == sel.id
                        Text(tr(b.name), fontSize = 15.sp, fontFamily = Song,
                             fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal,
                             color = if (on) Palette.clayD else Palette.ink,
                             modifier = Modifier.fillMaxWidth()
                                 .background(if (on) Palette.clayBg else Color.Transparent)
                                 .clickable { sel = b }
                                 .padding(horizontal = 10.dp, vertical = 9.dp))
                    }
                }
                VerticalDivider()
                LazyVerticalGrid(GridCells.Adaptive(52.dp), Modifier.padding(start = 10.dp)) {
                    items((1..sel.chapters).toList()) { c ->
                        val has = store.lessons(sel, c).isNotEmpty()
                        val here = sel.id == current.id && c == chapter
                        Box(Modifier.padding(3.dp).height(44.dp)
                                .background(if (here) Palette.clay else Palette.card, RoundedCornerShape(R8.small.dp))
                                .clickable { onPick(sel, c) },
                            contentAlignment = Alignment.Center) {
                            Text("$c", fontSize = 16.sp, fontWeight = FontWeight.SemiBold,
                                 color = if (here) Palette.onClay else if (has) Palette.clayD else Palette.ink)
                        }
                    }
                }
            }
        },
        containerColor = Palette.card,
    )
}
