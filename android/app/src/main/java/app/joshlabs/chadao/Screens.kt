package app.joshlabs.chadao

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.outlined.EditNote
import androidx.compose.material.icons.outlined.StarOutline
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.sp

// MARK: - 顶栏

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Bar(title: String, center: (@Composable () -> Unit)? = null, actions: @Composable RowScope.() -> Unit = {}) {
    val nav = LocalNav.current
    CenterAlignedTopAppBar(
        title = { center?.invoke() ?: Text(title, fontWeight = FontWeight.SemiBold, fontSize = 17.sp, color = Parch.ink) },
        navigationIcon = { if (nav.canPop()) IconButton(onClick = nav.pop) { Icon(Icons.AutoMirrored.Filled.ArrowBack, tr("返回"), tint = Parch.accent) } },
        actions = actions,
        colors = TopAppBarDefaults.centerAlignedTopAppBarColors(containerColor = Color.Transparent),
    )
}

// MARK: - 页头（大标题 + 搜索 + 字号）
//
// 和 iOS 的 `HomeView` / `BookIndex` / `MeView` 顶上那一行对齐：左边一个大标题，
// 右边只有**搜索**和**字号**两颗（Josh 2026-09-22：「搜索放在右上就好了」）。
// 字号比 iOS 的 40pt 小一档——这台机器 360dp 宽，iPhone 是 440pt，
// 按比例 40×360/440 ≈ 33，写死 40 在安卓上会顶满一行。

@Composable
fun PageHeader(title: String, modifier: Modifier = Modifier, textSize: Boolean = true, trailing: @Composable RowScope.() -> Unit = {}) {
    val nav = LocalNav.current
    Row(modifier.fillMaxWidth().padding(top = 6.dp, bottom = 2.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, fontFamily = Ming, fontWeight = FontWeight.Bold, fontSize = 34.sp, color = Palette.clayD)
        Spacer(Modifier.weight(1f))
        trailing()
        IconButton({ nav.push(Screen.Search) }) { Icon(Icons.Filled.Search, tr("搜索"), tint = Palette.clayD) }
        if (textSize) TextSizeMenu()
    }
}

/** 四个主页面共用：大标题常驻顶上（和「听到」同一个壳），只有下面的内容滚动。 */
@Composable
fun PinnedPage(
    title: String, hPad: Dp, bottomPad: Dp = 0.dp, textSize: Boolean = true,
    spacing: Arrangement.Vertical = Arrangement.Top,
    trailing: @Composable RowScope.() -> Unit = {},
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        PageHeader(title, Modifier.padding(horizontal = hPad), textSize, trailing)
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState())
                   .padding(horizontal = hPad).padding(bottom = bottomPad),
               verticalArrangement = spacing, content = content)
    }
}

/** 字号五档。iOS 是导航栏上的 Aa 菜单（`TextSizeMenuItems`），这里同款。 */
@Composable
fun TextSizeMenu() {
    var open by remember { mutableStateOf(false) }
    val size = LocalTextSize.current
    Box {
        IconButton({ open = true }) { Icon(Icons.Filled.FormatSize, tr("字号"), tint = Palette.ink2) }
        DropdownMenu(open, onDismissRequest = { open = false }) {
            textSizeLabels.forEachIndexed { i, label ->
                DropdownMenuItem(
                    text = { Text(label, fontFamily = Song) },
                    leadingIcon = {
                        if (size.intValue == i) Icon(Icons.Filled.Check, null, tint = Palette.clayD)
                    },
                    onClick = { size.intValue = i; open = false },
                )
            }
            // 界面语言。只管界面文字；经文用哪个译本在下面的版本选择器里选，两件事互不牵扯。
            HorizontalDivider(color = Palette.edge)
            Text(tr("界面语言"), fontSize = 11.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.ink2, fontFamily = Song,
                 modifier = Modifier.padding(start = 12.dp, top = 8.dp, bottom = 2.dp))
            listOf(Lang.ZH to "中文", Lang.EN to "English").forEach { (code, label) ->
                DropdownMenuItem(
                    text = { Text(label, fontFamily = Song) },
                    leadingIcon = {
                        if (Lang.code == code) Icon(Icons.Filled.Check, null, tint = Palette.clayD)
                    },
                    onClick = { Lang.set(code); open = false },
                )
            }
            HorizontalDivider(color = Palette.edge)

            // 版本选择器：和 iOS 一样挂在这个菜单里，哪一页有这个菜单就能换版本
            VersionPickerRows()
        }
    }
}

// MARK: - 书目（双栏彩色分组）

@Composable
fun BookListScreen() {
    val store = LocalStore.current
    PinnedPage(tr("书目"), 18.dp) {
        // 分栏按**数据里实际有的分类**走，不写死旧约/新约（和 iOS 2026-09-23 的改法一致：
        // 内容改成可下载之后，只装了样例的机器上可能只有一类）
        val groups = store.books.map { it.testament }.distinct()
        if (groups.size >= 2) {
            Row(Modifier.align(Alignment.CenterHorizontally).padding(top = 10.dp),
                horizontalArrangement = Arrangement.spacedBy(14.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Text(tr(groups[0]), fontFamily = Ming, fontWeight = FontWeight.Bold, fontSize = 20.sp,
                     color = Palette.lift(0xFF39648E))
                Icon(Icons.Filled.FormatAlignLeft, null, tint = Palette.edge)
                Text(tr(groups[1]), fontFamily = Ming, fontWeight = FontWeight.Bold, fontSize = 20.sp,
                     color = Palette.lift(0xFFB06A1C))
            }
            Row(Modifier.padding(top = 14.dp, bottom = 40.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                BookColumn(store.books.filter { it.testament == groups[0] }, Modifier.weight(1f))
                BookColumn(store.books.filter { it.testament == groups[1] }, Modifier.weight(1f))
            }
        } else {
            Column(Modifier.padding(top = 14.dp, bottom = 40.dp)) {
                BookColumn(store.books, Modifier.fillMaxWidth())
            }
        }
        Spacer(Modifier.navigationBarsPadding())
    }
}

@Composable
private fun BookColumn(books: List<BookInfo>, modifier: Modifier) {
    val nav = LocalNav.current
    val groups = books.map { it.group }.distinct()
    Column(modifier) {
        var n = 1
        for (g in groups) {
            val color = Palette.lift(groupColorHex[g] ?: 0xFF6B6456)
            val start = n
            val inGroup = books.filter { it.group == g }
            n += inGroup.size
            Text(tr(g), fontWeight = FontWeight.SemiBold, fontSize = 16.sp, color = color, modifier = Modifier.padding(top = 9.dp, bottom = 3.dp))
            Row(Modifier.height(IntrinsicSize.Min)) {
                Box(Modifier.width(2.5.dp).fillMaxHeight().background(color))
                Column(Modifier.padding(start = 5.dp)) {
                    inGroup.forEachIndexed { i, b ->
                        Row(Modifier.fillMaxWidth().height(34.dp).clickable { nav.push(Screen.Chapters(b)) }.padding(horizontal = 5.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Text("${start + i}", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = color, modifier = Modifier.widthIn(min = 18.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(tr(b.name), fontSize = 17.sp, color = Palette.ink, maxLines = 1)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 章网格

@Composable
fun ChapterGridScreen(book: BookInfo) {
    val store = LocalStore.current
    val nav = LocalNav.current
    Column(Modifier.fillMaxSize().systemBarsPadding()) {
        Bar(tr(book.name)) { IconButton({ nav.push(Screen.Search) }) { Icon(Icons.Filled.Search, tr("搜索"), tint = Parch.accent) } }
        LazyVerticalGrid(GridCells.Fixed(6), contentPadding = PaddingValues(16.dp),
            horizontalArrangement = Arrangement.spacedBy(9.dp), verticalArrangement = Arrangement.spacedBy(9.dp)) {
            items(book.chapters) { i ->
                val c = i + 1
                val has = store.lessons(book, c).isNotEmpty()
                Box(Modifier.height(46.dp).background(Parch.surface, RoundedCornerShape(11.dp))
                    .border(if (has) 1.5.dp else 1.dp, if (has) Parch.accent.copy(alpha = 0.7f) else Parch.border, RoundedCornerShape(11.dp))
                    .clickable { nav.push(Screen.Chapter(book, c)) }, contentAlignment = Alignment.Center) {
                    Text("$c", fontSize = 19.sp, fontWeight = FontWeight.SemiBold, color = Parch.ink)
                }
            }
        }
    }
}

// MARK: - 章页：圣经 / 查经



/** 课末完成标记：只做打勾 + 本周几课，不做打卡积分 */

@Composable
private fun Pill(text: String, fg: Color, bg: Color, bold: Boolean = false, border: Color? = null) {
    Text(text, fontSize = 12.sp, fontWeight = if (bold) FontWeight.SemiBold else FontWeight.Normal, color = fg,
        modifier = Modifier.background(bg, CircleShape).let { if (border != null) it.border(1.dp, border, CircleShape) else it }
            .padding(horizontal = 8.dp, vertical = 3.dp))
}

@Composable
fun LessonHeader(lesson: Lesson, onSection: (Set<Int>) -> Unit) {
    var expanded by rememberSaveable { mutableStateOf(false) }
    var picked by rememberSaveable { mutableStateOf<String?>(null) }
    Column(Modifier.card().animateContentSize(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(lesson.title, fontFamily = Ming, fontWeight = FontWeight.Bold, fontSize = 26.sp, color = Palette.ink)
        Text(listOfNotNull(lesson.genre, tr("{0} 题", lesson.questionCount), tr("约 {0} 分钟", lesson.plannedMinutes)).joinToString("  |  "),
            fontSize = 14.sp, color = Palette.ink2)
        lesson.structure?.takeIf { it.isNotEmpty() }?.let { secs ->
            Text(tr("本章地图"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Palette.ink2, letterSpacing = 1.sp)
            Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                secs.forEach { sec ->
                    val on = picked == sec.verses
                    // 每段可点：跳到圣经页并高亮这一段
                    Column(Modifier.weight(1f).clickable { picked = sec.verses; sec.verseRange?.let { onSection(it.toSet()) } }.padding(vertical = 4.dp),
                        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        Box(Modifier.fillMaxWidth().height(4.dp).background(if (on) Palette.clayD else Palette.edge, CircleShape))
                        Text(sec.verses, fontSize = 10.sp, maxLines = 1, color = if (on) Palette.clayD else Palette.ink2,
                            fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal)
                        Text(sec.label, fontSize = 10.sp, maxLines = 1, color = if (on) Palette.clayD else Palette.ink2.copy(alpha = 0.8f))
                    }
                }
            }
        }
        lesson.bigIdea?.let {
            Text(tr("本课要带出的"), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Palette.clayD, letterSpacing = 1.sp)
            Text(richText(it), fontSize = 16.sp, lineHeight = 26.sp, color = Palette.ink, maxLines = if (expanded) Int.MAX_VALUE else 2,
                overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
            Row(Modifier.clickable { expanded = !expanded }, verticalAlignment = Alignment.CenterVertically) {
                Text(if (expanded) tr("收起") else tr("展开整章要旨"), fontSize = 13.sp, color = Palette.amberD)
                Icon(Icons.Filled.KeyboardArrowDown, null, Modifier.size(16.dp).rotate(if (expanded) 180f else 0f), tint = Palette.amberD)
            }
        }
        if (expanded) lesson.objectives?.let { o ->
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Objective(tr("脑"), o.head, Palette.clayD, Palette.clayBg)
                Objective(tr("心"), o.heart, Palette.clayD, Palette.clayBg)
                Objective(tr("手"), o.hands, Palette.clayD, Palette.clayBg)
            }
        }
    }
}

@Composable
private fun Objective(tag: String, text: String?, c: Color, bg: Color) {
    if (text == null) return
    Row(Modifier.fillMaxWidth().background(bg, RoundedCornerShape(10.dp)).padding(8.dp)) {
        Box(Modifier.size(22.dp).background(c, CircleShape), contentAlignment = Alignment.Center) {
            Text(tag, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
        }
        Spacer(Modifier.width(8.dp))
        Text(text, fontSize = 13.sp, color = Palette.ink)
    }
}



