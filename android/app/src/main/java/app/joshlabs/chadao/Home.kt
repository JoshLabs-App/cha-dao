package app.joshlabs.chadao

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// MARK: - 今天 / 我的 / 底部主菜单（和 iOS 的 Home.swift 对齐）
//
// 底部四格：今天 / 圣经 / 日程 / 我的，中间多一颗「接着查」= 最后打开的那一章。
// 主菜单**一直在**（带组现场单手点），所以每页内容底部都要留出它的高度。

@Composable
fun RootTabs(current: Screen, select: (Screen) -> Unit) {
    val user = LocalUser.current
    val store = LocalStore.current
    val nav = LocalNav.current
    val last = user.recentChapters.firstOrNull()
    val dark = androidx.compose.foundation.isSystemInDarkTheme()
    val pillBg = if (dark) Color(0xFF262019) else Color(0xFFEEE3D0)
    val pillBorder = if (dark) Color(0xFFEBDCC3).copy(alpha = 0.18f) else Color(0xFF785A38).copy(alpha = 0.24f)

    Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(bottom = 8.dp), contentAlignment = Alignment.Center) {
        Row(
            Modifier
                .widthIn(max = 400.dp)
                .fillMaxWidth()
                .height(58.dp)
                .background(pillBg, CircleShape)
                .border(0.8.dp, pillBorder, CircleShape)
                .padding(horizontal = 6.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Tab(Modifier.weight(1f), tr("今天"), ShellSfIcons.home, current is Screen.Home) { select(Screen.Home) }
            Tab(Modifier.weight(1f), tr("书目"), ShellSfIcons.books, current is Screen.Books) { select(Screen.Books) }
            Tab(Modifier.weight(1f), tr("接着查"), ShellSfIcons.bookOpen, current is Screen.Chapter) {
                val b = last?.let { store.book(it.bookId) } ?: store.book("JHN") ?: store.books.firstOrNull()
                val ch = last?.chapter ?: 5
                val st = last?.hasStudy ?: true
                b?.let { nav.push(Screen.Chapter(it, ch.coerceAtMost(it.chapters), study = st)) }
            }
            Tab(Modifier.weight(1f), tr("日程"), ShellSfIcons.calendar, current is Screen.Plans) { select(Screen.Plans) }
            Tab(Modifier.weight(1f), tr("我的"), ShellSfIcons.user, current is Screen.StudyBook) { select(Screen.StudyBook) }
        }
    }
}

@Composable
private fun Tab(modifier: Modifier, title: String, icon: ImageVector, on: Boolean, onClick: () -> Unit) {
    val activeInk = Palette.clayD
    val inactiveInk = Palette.ink.copy(alpha = 0.78f)
    Box(
        modifier
            .height(50.dp)
            .background(if (on) activeInk.copy(alpha = 0.16f) else Color.Transparent, RoundedCornerShape(999.dp))
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, title, Modifier.size(27.dp), tint = if (on) activeInk else inactiveInk)
    }
}

// MARK: 今天

@Composable
fun HomeScreen() {
    val store = LocalStore.current
    val user = LocalUser.current
    val nav = LocalNav.current

    PinnedPage(tr("查到"), Gap.card.dp, 110.dp, spacing = Arrangement.spacedBy(Gap.section.dp)) {

        // 「查到」和主题经文是一组，中间只留一点点
        // （Josh 2026-09-23：「查到下面这一句经文与它更近一点」）。
        // 外层 Column 是 spacedBy(section=24dp)，所以这两个要自己包一层，
        // 否则中间会被撑开一整个 section 的间距。
        Column(verticalArrangement = Arrangement.spacedBy(Gap.hair.dp)) {
            ThemeVerse()
        }

        // 查经日程：下次带哪一章
        val next = user.upcoming(1).firstOrNull()
        Section(tr("查经日程"), action = tr("日历") to { nav.push(Screen.Plans) }) {
            if (next == null) {
                Row(Modifier.card().clickable { nav.push(Screen.Plans) },
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Icon(Icons.Filled.CalendarMonth, null, tint = Palette.clayD)
                    Column {
                        Text(tr("排一轮小组查经"), fontSize = 16.sp, fontWeight = FontWeight.SemiBold,
                             color = Palette.ink, fontFamily = Ming)
                        Text(tr("定好哪一卷、每次几章、星期几，整轮日期自动排开"),
                             fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
                    }
                }
            } else {
                // 首页只用精简卡（iOS 的 NextSessionCard）；改人、派任务在日程页那张大卡里
                NextSessionCard(next)
            }
        }

        // 最近看过
        val recent = user.recentChapters
        if (recent.isNotEmpty()) Section(tr("最近看过")) {
            Column(verticalArrangement = Arrangement.spacedBy(Gap.tight.dp)) {
                for (v in recent.take(6)) {
                    val b = store.book(v.bookId)
                    Row(Modifier.card(pad = 12).clickable {
                        b?.let { nav.push(Screen.Chapter(it, v.chapter, study = v.hasStudy)) }
                    }, verticalAlignment = Alignment.CenterVertically) {
                        Text(tr("{0} 第 {1} 章", tr(v.bookName), v.chapter), fontSize = 16.sp,
                             color = Palette.ink, fontFamily = Ming)
                        Spacer(Modifier.weight(1f))
                        Icon(Icons.Filled.ChevronRight, null, Modifier.size(16.dp), tint = Palette.edge)
                    }
                }
            }
        }

        // 方法对照：三条判准 + 带组现场合成一节（2026-10-06 JOSHUA 选「入口只留一处 + 方法合成一节」，和 iOS 对齐）。
        // 进方法论的入口只留在顶上「工具只做参考」那一行。
        Section(tr("方法对照")) {
            Column(verticalArrangement = Arrangement.spacedBy(Gap.section.dp)) {
                CriteriaCard()
                Column(verticalArrangement = Arrangement.spacedBy(Gap.tight.dp)) {
                    Text(tr("带组现场"), fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
                    FieldRules()
                }
            }
        }

        // 「查经资源」2026-10-07 撤出首页（JOSHUA「有些字太小，很杂」）：圣经在「书目」，收藏 / 笔记 / 重点在「我的」

        // 工具只做参考 + 理念、方法入口：放首页最下面，作落款（JOSHUA 2026-10-06 同日改「放最下面」）
        ToolNote(compact = true)
    }
}

@Composable
private fun Section(title: String, action: Pair<String, () -> Unit>? = null, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.ink2, fontFamily = Song)
            Spacer(Modifier.weight(1f))
            action?.let { (label, onClick) ->
                Text(label, fontSize = 14.sp, color = Palette.amberD, fontFamily = Song,
                     modifier = Modifier.clickable(onClick = onClick))
            }
        }
        content()
    }
}

@Composable
private fun ResourceRow(icon: ImageVector, title: String, detail: String, onClick: () -> Unit) {
    Row(Modifier.card(pad = 12).clickable(onClick = onClick),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(icon, null, Modifier.size(18.dp), tint = Palette.clayD)
        Text(title, fontSize = 16.sp, color = Palette.ink, fontFamily = Song)
        Spacer(Modifier.weight(1f))
        Text(detail, fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
        Icon(Icons.Filled.ChevronRight, null, Modifier.size(16.dp), tint = Palette.edge)
    }
}

/** 三条判准（两条判内容，一条判去向）—— 文字与 docs/09 一致 */
@Composable
private fun CriteriaCard() {
    val nav = LocalNav.current
    var open by remember { mutableStateOf(false) }
    Column(Modifier.card(), verticalArrangement = Arrangement.spacedBy(9.dp)) {
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(tr("三条判准"), fontSize = 18.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.ink, fontFamily = Song)
            Text(tr("两条判内容，一条判去向"), fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
        }
        // 三条各自带出处（Josh 2026-09-23：「这些怎么加在3条里，给人证据」）。
        // 出处是活的：点一下直接跳到那一节去核对——这正是第 2 条要求的动作。
        Rule("1", tr("如果本次讲的，一个无神论者也能完全同意，那可能是道德，不是福音。"), tr("可能"),
             tr("加 5:11"), tr("十字架讨厌的地方就没有了"))
        Rule("2", tr("如果本次讲的，在经文里指不出来，那可能是你加的，不是圣经说的。"), tr("可能"),
             tr("林前 4:6"), tr("不可过于圣经所记"))
        Rule("3", tr("如果查完之后，人只是多知道了一些知识，没有被带到祂面前，那可能是查考知识，不是来得生命。"),
             tr("多知道了一些知识"), tr("约 5:39-40"), tr("你们查考圣经……然而你们不肯到我这里来得生命"))
        if (open) Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
            Caught(tr("被第 1 条抓住"), tr("那我们的力量从哪里来？"))
            Caught(tr("被第 2 条抓住"), tr("你从哪一节看出来的？"))
            Caught(tr("被第 3 条抓住"), tr("本次我们看见祂什么？这段现在在对你说什么？"))
            Text(tr("能过第 2 条的话，通常都指得出具体某一节。指不出节的，多半就是加进去的。"),
                 fontSize = 13.sp, color = Palette.ink2, fontFamily = Song, lineHeight = 21.sp)
            Text(tr("第 3 条不靠再讲一段：问完就停，留几分钟安静，让各人自己说圣灵光照了什么。") +
                 tr("替圣灵总结，就是把第三条又变回第一条。"),
                 fontSize = 13.sp, color = Palette.ink2, fontFamily = Song, lineHeight = 21.sp)

            HorizontalDivider(Modifier.padding(vertical = 2.dp), color = Palette.edge)
            Text(tr("凭什么这么说"), fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.ink, fontFamily = Song)
            Basis(tr("第 1 条"), tr("加 5:11 · 林前 1:23 · 林前 2:14"),
                  tr("这一条是推出来的，不是经文原话。前提是十字架本身带着冒犯：保罗说「十字架讨厌的地方就没有了」，") +
                  tr("意思是冒犯没了，说明内容被换掉了。反过来，罗 2:14-15 说律法的功用刻在人心里——") +
                  tr("所以无神论者认同「要诚实、要饶恕」是正常的。第 1 条不是说凡他同意的都错，") +
                  tr("而是说本次的落点如果整个不需要神也成立，那讲的是道德。"))
            Basis(tr("第 2 条"), tr("林前 4:6 · 箴 30:6 · 可 7:7-8 · 徒 17:11"),
                  tr("几乎是经文原话。「不可过于圣经所记」「他的言语，你不可加添」；") +
                  tr("耶稣责备的是「将人的吩咐当作道理教导人」。徒 17:11 的庇哩亚人「天天考查圣经，要晓得这道是与不是」") +
                  tr("——第 2 条要求的动作，圣经里本来就有人在做。"))
            Basis(tr("第 3 条"), tr("约 5:39-40 · 路 24:27, 32 · 林前 8:1 · 雅 1:22"),
                  tr("约 5:39-40 是耶稣直接描述的状态：查考了，却没来得生命。路 24:27 是它的正面版本——") +
                  tr("祂亲自把整本圣经讲成指向他自己，24:32 的「心火热」就是查到了的样子。"))
        }
        Row(verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier.clickable { open = !open }) {
                Text(if (open) tr("收起") else tr("被抓住了怎么问"), fontSize = 15.sp,
                     color = Palette.amberD, fontFamily = Song)
                Icon(if (open) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null,
                     Modifier.size(14.dp), tint = Palette.amberD)
            }
            // 读全文：和 iOS 一样指向 docs/09《换个问法》
            Row(verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(3.dp),
                modifier = Modifier.clickable {
                    nav.push(Screen.MethodDocPage("09", tr("09 · 换个问法：同一个点，另一条路")))
                }) {
                Text(tr("读全文"), fontSize = 15.sp, color = Palette.ink2, fontFamily = Song)
                Icon(Icons.Filled.ChevronRight, null, Modifier.size(12.dp), tint = Palette.ink2)
            }
        }
    }
}

/**
 * 一条判准。序号是**白字 + 赭红实心圆**（iOS `CriteriaCard.rule` 就是这么画的），
 * 「可能」这类词加粗——判准的分寸全在那两个字上，不加粗就读成了断言。
 */
@Composable
private fun Rule(tag: String, text: String, bold: String, ref: String, quote: String) {
    val store = LocalStore.current
    val nav = LocalNav.current
    // ⚠️ 编号用**普通数字**，不要用 ①②③（Josh 2026-09-23：「三条标准，编号会错位」）。
    // 那几个字符**本身就自带一个圆圈**，套进我们画的实心圆里就是「圈中圈」，
    // 而且字形重心偏右下、在 22dp 里会被切掉一角。实拍确认过。
    Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
        Box(Modifier.size(22.dp).background(Palette.clayD, CircleShape), Alignment.Center) {
            Text(tag, fontSize = 12.sp, fontWeight = FontWeight.Bold,
                 color = Palette.onClay, fontFamily = Song)
        }
        Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(emphasize(text, bold), fontSize = 15.sp, color = Palette.ink,
                 fontFamily = Song, lineHeight = 23.sp)
            // 书卷认得出来就做成链接；认不出来（内容没装）就是普通小字
            val hit = store.books.firstOrNull()?.let { store.parseRefs(ref, it).firstOrNull() }
            Text(tr("{0}「{1}」", ref, quote), fontSize = 12.sp, color = Palette.amberD,
                 fontFamily = Song, lineHeight = 18.sp,
                 modifier = if (hit == null) Modifier else Modifier.clickable {
                     nav.push(Screen.Chapter(hit.book, hit.chapter, verse = hit.verses.firstOrNull()))
                 })
        }
    }
}

/** 展开之后那一段「凭什么这么说」：出处列表 + 一句说明。 */
@Composable
private fun Basis(tag: String, refs: String, why: String) {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(tag, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Palette.clayD)
            Text(refs, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Palette.amberD,
                 fontFamily = Song)
        }
        Text(why, fontSize = 12.sp, color = Palette.ink2, fontFamily = Song, lineHeight = 18.sp)
    }
}

/** 把 `key` 这一段加粗，其余原样 */
private fun emphasize(text: String, key: String) = buildAnnotatedString {
    val i = text.indexOf(key)
    if (i < 0) { append(text); return@buildAnnotatedString }
    append(text.substring(0, i))
    withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(key) }
    append(text.substring(i + key.length))
}

@Composable
private fun Caught(tag: String, q: String) {
    Row(Modifier.fillMaxWidth()
            .background(Palette.clayBg, RoundedCornerShape(R8.small.dp))
            .padding(horizontal = 10.dp, vertical = 7.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(tag, fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
             color = Palette.clayD, fontFamily = Song)
        Text(tr("追问：{0}", q), fontSize = 13.sp, color = Palette.ink, fontFamily = Song)
    }
}

/** 带组现场的硬指标（取自 docs/07、08） */
@Composable
private fun FieldRules() {
    val rules = listOf(
        Triple("30%", tr("我说话的上限"), tr("会后自查第一条：超过 30% 就是我在讲课，不是在带组。")),
        Triple(tr("7 秒"), tr("问完之后的沉默"), tr("问完数七秒再开口。最好的答案通常在第五秒之后。")),
        Triple(tr("30 秒"), tr("一次回应的上限"), tr("超过 30 秒的分享，温和地接一句「这一点我们待会儿接着说」。")),
        Triple(tr("0 人"), tr("允许全程不说话的人数"), tr("每个人都要开口，哪怕只是读一节经文。")),
    )
    Column(verticalArrangement = Arrangement.spacedBy(Gap.tight.dp)) {
        for ((n, title, detail) in rules) {
            Row(Modifier.card(pad = 12), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(n, fontSize = 20.sp, fontWeight = FontWeight.Bold, color = Palette.clayD,
                     modifier = Modifier.width(56.dp))
                Column {
                    Text(title, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                         color = Palette.ink, fontFamily = Song)
                    Text(detail, fontSize = 15.sp, color = Palette.ink2, fontFamily = Song, lineHeight = 22.sp)
                }
            }
        }
    }
}

// MARK: 我的

@Composable
fun StudyBookScreen() {
    val store = LocalStore.current
    val user = LocalUser.current
    val nav = LocalNav.current
    val account = LocalAccount.current

    PinnedPage(tr("我的"), Gap.card.dp, 110.dp, spacing = Arrangement.spacedBy(Gap.section.dp)) {

        Row(horizontalArrangement = Arrangement.spacedBy(Gap.tight.dp)) {
            Stat(tr("笔记"), user.notes.size)
            Stat(tr("重点"), user.highlights.size + user.markedQuestions.size)
            Stat(tr("收藏"), user.favorites.size + user.chapterFavs.size + user.favoriteQuestions.size)
            Stat(tr("领受"), user.insights.size)
        }

        Row(Modifier.card(pad = 12).clickable { nav.push(Screen.Account) },
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Icon(Icons.Filled.AccountCircle, null, Modifier.size(26.dp), tint = Palette.clayD)
            Column(Modifier.weight(1f)) {
                Text(account.name ?: tr("登录"), fontSize = 16.sp, fontWeight = FontWeight.SemiBold,
                     color = Palette.ink, fontFamily = Song)
                Text(account.email ?: tr("用邮箱登录"), fontSize = 13.sp,
                     color = Palette.ink2, fontFamily = Song)
            }
            Icon(Icons.Filled.ChevronRight, null, Modifier.size(16.dp), tint = Palette.edge)
        }

        // 方法论：docs/00–09 那十篇，App 里直接读（和 iOS 的「方法」同一套）
        Row(Modifier.card(pad = 12).clickable { nav.push(Screen.Method) },
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Icon(Icons.Filled.MenuBook, null, Modifier.size(20.dp), tint = Palette.clayD)
            Text(tr("方法论"), fontSize = 16.sp, color = Palette.ink, fontFamily = Song)
            Spacer(Modifier.weight(1f))
            Icon(Icons.Filled.ChevronRight, null, Modifier.size(16.dp), tint = Palette.edge)
        }

        // 发给别人（Josh 2026-09-23）：一段话带两个链接，安卓 iPhone 都能装
        ShareAppRow()

        // 内容库：连线包在这儿下内容；完整包在这儿更新内容（和 iOS 的「我的 → 内容库」同一行）
        val contentLib = LocalContentLib.current
        Row(Modifier.card(pad = 12).clickable { nav.push(Screen.ContentLib) },
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Icon(Icons.Filled.Inventory2, null, Modifier.size(20.dp), tint = Palette.clayD)
            Text(tr("内容库"), fontSize = 16.sp, color = Palette.ink, fontFamily = Song)
            Spacer(Modifier.weight(1f))
            val n = contentLib.updateCount
            Text(if (n > 0) tr("{0} 个有更新", n) else tr("去下载"), fontSize = 13.sp,
                 color = if (n > 0) Palette.amberD else Palette.ink2, fontFamily = Song)
            Icon(Icons.Filled.ChevronRight, null, Modifier.size(16.dp), tint = Palette.edge)
        }

        Row(Modifier.card(pad = 12).clickable { nav.push(Screen.People) },
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Icon(Icons.Filled.People, null, Modifier.size(20.dp), tint = Palette.clayD)
            Text(tr("小组名单"), fontSize = 16.sp, color = Palette.ink, fontFamily = Song)
            Spacer(Modifier.weight(1f))
            Text(if (user.people.isEmpty()) tr("还没有人") else tr("{0} 人", user.people.size),
                 fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
        }

        // 安卓不走商店，更新靠 App 自己查（自动查一次在 MainActivity，这里是手动入口）
        val updater = LocalUpdater.current
        Row(Modifier.card(pad = 12).clickable { updater.startCheck(manual = true) },
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Icon(Icons.Filled.Refresh, null, Modifier.size(20.dp), tint = Palette.clayD)
            Column(Modifier.weight(1f)) {
                Text(tr("检查更新"), fontSize = 16.sp, color = Palette.ink, fontFamily = Song)
                updater.message?.let {
                    Text(it, fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
                }
            }
            Text(if (updater.checking) tr("查询中…") else tr("当前 {0}", appVersionName(LocalContext.current)),
                 fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
        }

        Block(tr("笔记"), user.notes.size, { nav.push(Screen.Notes) }) {
            for (n in user.notes.values.sortedByDescending { it.updated }.take(5)) {
                val b = store.book(n.key.book)
                MiniRow("${tr(b?.name.orEmpty())} ${n.key.chapter}:${n.key.verse}", n.text) {
                    b?.let { nav.push(Screen.Chapter(it, n.key.chapter, verse = n.key.verse)) }
                }
            }
        }
        Block(tr("领受"), user.insights.size, { nav.push(Screen.Insights) }) {
            for (i in user.insightList.take(5)) {
                val b = store.book(i.bookId)
                MiniRow("${tr(i.bookName)} ${i.chapter}", i.text) {
                    b?.let { nav.push(Screen.Chapter(it, i.chapter, study = true)) }
                }
            }
        }
        Block(tr("重点"), user.highlights.size + user.markedQuestions.size, { nav.push(Screen.Highlights) }) {
            for (m in user.markedVerses.take(5)) {
                val b = store.book(m.key.book)
                MiniRow("${tr(b?.name.orEmpty())} ${m.key.chapter}:${m.key.verse}", store.verseText(m.key)) {
                    b?.let { nav.push(Screen.Chapter(it, m.key.chapter, verse = m.key.verse)) }
                }
            }
        }
        Block(tr("收藏"), user.favorites.size + user.chapterFavs.size, { nav.push(Screen.Favorites) }) {
            for (c in user.favoriteChapters.take(3)) {
                val b = store.book(c.bookId)
                MiniRow("${tr(c.bookName)} ${c.chapter}", tr("整章收藏")) {
                    b?.let { nav.push(Screen.Chapter(it, c.chapter)) }
                }
            }
            for ((k, _) in user.favorites.entries.take(3)) {
                val b = store.book(k.book)
                MiniRow("${tr(b?.name.orEmpty())} ${k.chapter}:${k.verse}", store.verseText(k)) {
                    b?.let { nav.push(Screen.Chapter(it, k.chapter, verse = k.verse)) }
                }
            }
        }

        // 同系列的其它圣经 App（参照 AskBible D-42）：直接列在最下面，不进菜单
        SiblingAppsSection()
    }
}

@Composable
private fun RowScope.Stat(title: String, n: Int) {
    Column(Modifier.weight(1f).card(pad = 10), horizontalAlignment = Alignment.CenterHorizontally) {
        Text("$n", fontSize = 20.sp, fontWeight = FontWeight.SemiBold, color = Palette.ink, fontFamily = Ming)
        Text(title, fontSize = 12.sp, color = Palette.ink2, fontFamily = Song)
    }
}

@Composable
private fun Block(title: String, total: Int, onAll: () -> Unit, rows: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.ink2, fontFamily = Song)
            Spacer(Modifier.weight(1f))
            if (total > 0) Text(tr("全部 {0}", total), fontSize = 13.sp, color = Palette.amberD,
                                fontFamily = Song, modifier = Modifier.clickable(onClick = onAll))
        }
        if (total == 0) {
            Text(tr("还没有"), fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
        } else {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) { rows() }
        }
    }
}

@Composable
private fun MiniRow(tag: String, text: String, onClick: () -> Unit) {
    Column(Modifier.card(pad = 12).clickable(onClick = onClick),
           verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Text(tag, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Palette.amberD, fontFamily = Song)
        Text(text, fontSize = 15.sp, color = Palette.ink, fontFamily = Song, maxLines = 2, lineHeight = 22.sp)
    }
}

/** 当前装的是哪一版，给「检查更新」那一行显示 */
fun appVersionName(ctx: android.content.Context): String =
    runCatching { ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName ?: "" }.getOrDefault("")

/** 「我的」里那一行：点一下分享，右边那颗是直接复制。 */
@Composable
private fun ShareAppRow() {
    val ctx = LocalContext.current
    var copied by remember { mutableStateOf(false) }
    LaunchedEffect(copied) { if (copied) { kotlinx.coroutines.delay(2000); copied = false } }

    Row(Modifier.card(pad = 12).clickable {
            runCatching {
                ctx.startActivity(android.content.Intent.createChooser(
                    android.content.Intent(android.content.Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(android.content.Intent.EXTRA_TEXT, ShareApp.text)
                    }, tr("发给别人")))
            }
        }, verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(Icons.Filled.Share, null, Modifier.size(20.dp), tint = Palette.clayD)
        Text(tr("发给别人"), fontSize = 16.sp, color = Palette.ink, fontFamily = Song)
        Spacer(Modifier.weight(1f))
        Text(if (copied) tr("已复制") else tr("复制链接"), fontSize = 13.sp,
             color = if (copied) Palette.leafD else Palette.amberD, fontFamily = Song,
             modifier = Modifier.clickable {
                 val cm = ctx.getSystemService(android.content.ClipboardManager::class.java)
                 cm?.setPrimaryClip(android.content.ClipData.newPlainText(tr("查到"), ShareApp.text))
                 copied = true
             }.padding(horizontal = 4.dp, vertical = 4.dp))
    }
}
