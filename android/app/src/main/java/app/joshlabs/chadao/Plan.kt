package app.joshlabs.chadao

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Calendar

// MARK: - 查经日程（和 iOS 的 Plan.swift / Roster.swift 对齐）
//
// 只存规则，日期是每次现算的：哪一卷、每次几章、星期几、每几周、几点到几点。
// 小组改时间是常事，存一串死日期改规则就会留一堆对不上的旧条目。

object PlanCal {
    /// `get()` 而不是 `val ... = `——object 的属性只算一次，换语言之后会停在旧的那套。
    val weekdayNames: List<String> get() =
        if (Lang.isEnglish) listOf("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat")
        else listOf("日", "一", "二", "三", "四", "五", "六")

    fun cal(): Calendar = Calendar.getInstance()
    fun startOfDay(ms: Long): Long = cal().apply {
        timeInMillis = ms
        set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
    }.timeInMillis

    fun key(ms: Long): String = cal().run {
        timeInMillis = ms
        "%04d-%02d-%02d".format(get(Calendar.YEAR), get(Calendar.MONTH) + 1, get(Calendar.DAY_OF_MONTH))
    }

    fun sessions(p: StudyPlan): List<PlanSession> {
        val lo = minOf(p.fromChapter, p.toChapter)
        val hi = maxOf(p.fromChapter, p.toChapter)
        val per = maxOf(1, p.perSession)
        val chunks = (lo..hi).chunked(per)
        if (chunks.isEmpty() || p.weekdays.isEmpty()) return emptyList()

        val every = maxOf(1, p.everyNWeeks)
        val startDay = startOfDay(p.start)
        val startWeek = weekStart(startDay)
        val out = mutableListOf<PlanSession>()
        var day = startDay
        var guard = 0
        while (out.size < chunks.size && guard < 4000) {
            guard++
            val c = cal().apply { timeInMillis = day }
            if (p.weekdays.contains(c.get(Calendar.DAY_OF_WEEK))) {
                val weeksApart = ((weekStart(day) - startWeek) / (7L * 24 * 3600 * 1000)).toInt()
                if (weeksApart % every == 0) {
                    val i = out.size
                    val key = key(day)
                    val at = day + p.minute * 60_000L
                    val lid = p.leaderId(i + 1, key)
                    out += PlanSession(
                        planId = p.id, planName = p.name, bookId = p.bookId, bookName = p.bookName,
                        key = key, date = at, index = i + 1, total = chunks.size, chapters = chunks[i],
                        done = p.done.contains(key), leaderId = lid, leaderName = p.member(lid)?.name,
                        tasks = p.tasks?.get(key).orEmpty(), timeRange = p.timeRangeLabel,
                        meeting = p.meetingURL?.trim()?.takeIf { it.isNotEmpty() },
                    )
                }
            }
            day += 24L * 3600 * 1000
        }
        return out
    }

    private fun weekStart(ms: Long): Long = cal().apply {
        timeInMillis = startOfDay(ms)
        set(Calendar.DAY_OF_WEEK, firstDayOfWeek)
    }.timeInMillis

    /** 「今天 周三」「9/24 周三」 */
    fun dayLabel(ms: Long): String {
        val c = cal().apply { timeInMillis = ms }
        val wd = weekdayNames[c.get(Calendar.DAY_OF_WEEK) - 1]
        val days = ((startOfDay(ms) - startOfDay(System.currentTimeMillis())) / (24L * 3600 * 1000)).toInt()
        return when (days) {
            0 -> tr("今天 周{0}", wd)
            1 -> tr("明天 周{0}", wd)
            else -> tr("{0}/{1} 周{2}", c.get(Calendar.MONTH) + 1, c.get(Calendar.DAY_OF_MONTH), wd)
        }
    }
}

data class PlanSession(
    val planId: String, val planName: String, val bookId: String, val bookName: String,
    val key: String, val date: Long, val index: Int, val total: Int, val chapters: List<Int>,
    val done: Boolean, val leaderId: String?, val leaderName: String?,
    val tasks: List<SessionTask>, val timeRange: String, val meeting: String?,
) {
    val chapterLabel: String get() {
        val f = chapters.firstOrNull() ?: return ""
        val l = chapters.last()
        return if (f == l) "${tr(bookName)} $f" else "${tr(bookName)} $f–$l"
    }
}

val UserData.allSessions: List<PlanSession>
    get() = plans.values.flatMap { PlanCal.sessions(it) }.sortedBy { it.date }

fun UserData.upcoming(limit: Int = 6): List<PlanSession> {
    val today = PlanCal.startOfDay(System.currentTimeMillis())
    return allSessions.filter { !it.done && it.date >= today }.take(limit)
}

// MARK: 日程主页

/**
 * 「每周」/「每 2 周」。原来是 `"每${if (n==1) "" else n}周"` 拼出来的，
 * 拼法本身不可翻译（英文是 Weekly / Every 2 weeks，词序都不一样），所以拆成两条独立的句子。
 * 后面还要接星期几，所以两条都留了结尾的空格由翻译自己决定。
 */
fun everyNWeeksLabel(n: Int): String = if (n == 1) tr("每周") else tr("每 {0} 周 ", n)

@Composable
fun PlansScreen() {
    val user = LocalUser.current
    val nav = LocalNav.current
    val all = user.allSessions
    var month by remember { mutableLongStateOf(PlanCal.startOfDay(System.currentTimeMillis())) }
    var selected by remember { mutableStateOf<String?>(null) }
    var creating by remember { mutableStateOf(false) }

    val day = selected ?: all.firstOrNull { !it.done && it.date >= PlanCal.startOfDay(System.currentTimeMillis()) }?.key
        ?: all.lastOrNull()?.key

    PinnedPage(tr("日程"), Gap.card.dp, 110.dp, textSize = false, spacing = Arrangement.spacedBy(Gap.card.dp),
        trailing = { IconButton(onClick = { nav.push(Screen.People) }) { Icon(Icons.Filled.People, tr("小组名单"), tint = Palette.ink2) } }) {
        run {

            MonthGrid(month, { month = it }, all, day) { selected = it }

            // 本月生日
            val births = user.people.mapNotNull { m -> birthdayThisMonth(m)?.let { m to it } }.sortedBy { it.second }
            if (births.isNotEmpty()) {
                Row(Modifier.fillMaxWidth()
                        .background(Palette.amberBg.copy(alpha = 0.55f), RoundedCornerShape(R8.card.dp))
                        .clickable { nav.push(Screen.People) }
                        .padding(13.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Icon(Icons.Filled.Cake, null, Modifier.size(16.dp), tint = Palette.amberD)
                    Column {
                        Text(tr("本月生日"), fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                             color = Palette.ink, fontFamily = Song)
                        Text(births.joinToString(" · ") { (m, d) ->
                            "${m.name} ${PlanCal.key(d).takeLast(5)}"
                        }, fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
                    }
                }
            }

            val today = all.filter { it.key == day }
            if (today.isEmpty()) {
                Text(if (selected == null) tr("还没有排期。下面新建一份，整轮日期会自动排开。") else tr("这一天没有安排。"),
                     fontSize = 15.sp, color = Palette.ink2, fontFamily = Song)
            } else {
                for (s in today) user.plans[s.planId]?.let { SessionCard(s, it) }
            }

            Text(tr("排期"), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = Palette.ink2, fontFamily = Song)
            for (p in user.planList) PlanCard(p) { nav.push(Screen.PlanDetail(p.id)) }

            OutlinedButton(onClick = { creating = true }, Modifier.fillMaxWidth().height(58.dp),
                           shape = RoundedCornerShape(R8.card.dp)) {
                Icon(Icons.Filled.Add, null, tint = Palette.clayD)
                Spacer(Modifier.width(6.dp))
                Column {
                    Text(tr("新建排期"), fontSize = 16.sp, color = Palette.clayD, fontFamily = Song)
                    Text(tr("一个小组一份：时间、书卷、名单各自独立"), fontSize = 12.sp, color = Palette.ink2)
                }
            }
        }
    }

    if (creating) PlanEditor(null) { creating = false }
}

/** 一个月的格子：有聚会的那天标出经文和谁带 */
@Composable
fun MonthGrid(month: Long, setMonth: (Long) -> Unit, sessions: List<PlanSession>,
              selected: String?, onSelect: (String) -> Unit) {
    val c = PlanCal.cal().apply { timeInMillis = month; set(Calendar.DAY_OF_MONTH, 1) }
    val days = c.getActualMaximum(Calendar.DAY_OF_MONTH)
    val lead = c.get(Calendar.DAY_OF_WEEK) - 1
    val byDay = sessions.groupBy { it.key }
    val todayKey = PlanCal.key(System.currentTimeMillis())

    Column(Modifier.card()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = {
                setMonth(PlanCal.cal().apply { timeInMillis = month; add(Calendar.MONTH, -1) }.timeInMillis)
            }) { Icon(Icons.Filled.ChevronLeft, null, tint = Palette.ink2) }
            Spacer(Modifier.weight(1f))
            Text(tr("{0} 年 {1} 月", c.get(Calendar.YEAR), c.get(Calendar.MONTH) + 1),
                 fontSize = 18.sp, fontWeight = FontWeight.SemiBold, color = Palette.ink, fontFamily = Ming)
            Spacer(Modifier.weight(1f))
            IconButton(onClick = {
                setMonth(PlanCal.cal().apply { timeInMillis = month; add(Calendar.MONTH, 1) }.timeInMillis)
            }) { Icon(Icons.Filled.ChevronRight, null, tint = Palette.ink2) }
        }
        Row {
            for (n in PlanCal.weekdayNames) {
                Text(n, fontSize = 13.sp, color = Palette.ink2, fontFamily = Song,
                     modifier = Modifier.weight(1f), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
            }
        }
        Spacer(Modifier.height(4.dp))
        var d = 1
        while (d <= days) {
            Row {
                for (col in 0 until 7) {
                    val cellDay = d - lead + col
                    if (cellDay in 1..days && (d > 1 || col >= lead)) {
                        val ms = PlanCal.cal().apply {
                            timeInMillis = month; set(Calendar.DAY_OF_MONTH, cellDay)
                        }.timeInMillis
                        val k = PlanCal.key(ms)
                        val here = byDay[k].orEmpty()
                        val allDone = here.isNotEmpty() && here.all { it.done }
                        Column(Modifier.weight(1f).height(56.dp).padding(1.dp)
                                   .background(if (here.isEmpty()) Color.Transparent
                                               else if (allDone) Palette.leafBg else Palette.clayBg,
                                               RoundedCornerShape(R8.small.dp))
                                   .border(if (k == selected) 2.dp else if (k == todayKey) 1.5.dp else 0.dp,
                                           if (k == selected) Palette.clay else if (k == todayKey) Palette.amberD else Color.Transparent,
                                           RoundedCornerShape(R8.small.dp))
                                   .clickable(enabled = here.isNotEmpty()) { onSelect(k) },
                               horizontalAlignment = Alignment.CenterHorizontally,
                               verticalArrangement = Arrangement.Center) {
                            // 字号和 iOS 的 MonthGrid.cell 对齐：日号 15 / 经文 10
                            Text("$cellDay", fontSize = 15.sp,
                                 fontWeight = if (here.isNotEmpty()) FontWeight.Bold else FontWeight.Normal,
                                 color = if (here.isNotEmpty()) Palette.ink else Palette.ink2)
                            here.firstOrNull()?.let { s ->
                                Text("${trShort(s.bookName)} ${s.chapters.firstOrNull()}".trim(), fontSize = 10.sp, maxLines = 1,
                                     fontWeight = FontWeight.Medium,
                                     color = if (allDone) Palette.leafD else Palette.clayD)
                                // 一天不止一场时 iOS 会标「+N」，这里补上
                                if (here.size > 1) {
                                    Text("+${here.size - 1}", fontSize = 9.sp, color = Palette.ink2)
                                }
                            }
                        }
                    } else {
                        Spacer(Modifier.weight(1f).height(56.dp))
                    }
                }
            }
            d += 7 - (if (d == 1) lead else 0)
            if (d == 1) d = 8 - lead
        }
    }
}

@Composable
fun PlanCard(p: StudyPlan, onClick: () -> Unit) {
    val ss = PlanCal.sessions(p)
    val doneCount = ss.count { it.done }
    val next = ss.firstOrNull { !it.done }
    Column(Modifier.card().clickable(onClick = onClick), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(p.name, fontSize = 18.sp, fontWeight = FontWeight.SemiBold, color = Palette.ink, fontFamily = Song)
            Spacer(Modifier.weight(1f))
            Text("$doneCount/${ss.size}", fontSize = 14.sp, color = Palette.amberD, fontFamily = Song)
        }
        LinearProgressIndicator(progress = { if (ss.isEmpty()) 0f else doneCount.toFloat() / ss.size },
                                color = Palette.clay, trackColor = Palette.edge,
                                modifier = Modifier.fillMaxWidth())
        Text(next?.let { tr("下次 {0} {1} · {2}", PlanCal.dayLabel(it.date), p.timeLabel, it.chapterLabel) } ?: tr("整轮已查完"),
             fontSize = 15.sp, color = if (next == null) Palette.leafD else Palette.ink2, fontFamily = Song)
        Text(everyNWeeksLabel(p.everyNWeeks) +
             p.weekdays.sorted().joinToString(tr("、")) { PlanCal.weekdayNames[it - 1] } +
             tr(" {0} · 每次 {1} 章", p.timeRangeLabel, p.perSession),
             fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
        if (p.roster.isNotEmpty()) RosterStrip(p, next?.leaderId, compact = true)
    }
}

/** 一次聚会摊开：谁带、任务、查经、分享、进会议、标为查完 */
/**
 * 首页那张**精简**的下次聚会卡：第几次 · 排期名 / 星期 / 章 / 去查经 · 进会议 · 看日历。
 *
 * 和日程页那张大卡（`SessionCard`，带谁带、名单、任务）不是同一张——
 * iOS 的 `NextSessionCard` 就是这么分的：首页只回答「下一次带哪一章、从哪进去」，
 * 要改人、派任务再进日程。安卓这边原来首页直接用了大卡，2026-09-23 对齐过来。
 */
@Composable
fun NextSessionCard(s: PlanSession) {
    val store = LocalStore.current
    val nav = LocalNav.current
    val ctx = LocalContext.current
    val b = store.book(s.bookId)

    Column(Modifier.card(), verticalArrangement = Arrangement.spacedBy(Gap.tight.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(tr("第 {0}/{1} 次 · {2}", s.index, s.total, s.planName), fontSize = 15.sp,
                 fontWeight = FontWeight.SemiBold, color = Palette.amberD, fontFamily = Song)
            Spacer(Modifier.weight(1f))
            Text(PlanCal.dayLabel(s.date), fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.clayD, fontFamily = Song)
        }
        Text(s.chapterLabel, fontSize = 20.sp, fontWeight = FontWeight.SemiBold,
             color = Palette.ink, fontFamily = Ming,
             modifier = Modifier.clickable(enabled = b != null) {
                 b?.let { nav.push(Screen.Chapter(it, s.chapters.first(), study = true)) }
             })
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically) {
            if (b != null) Text(tr("去查经"), fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                                color = Palette.onClay, fontFamily = Song,
                                modifier = Modifier
                                    .background(Palette.clay, RoundedCornerShape(50))
                                    .clickable { nav.push(Screen.Chapter(b, s.chapters.first(), study = true)) }
                                    .padding(horizontal = 14.dp, vertical = 8.dp))
            s.meeting?.let { link ->
                Row(Modifier.background(Palette.clayBg, RoundedCornerShape(50))
                        .clickable {
                            runCatching {
                                ctx.startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(
                                    if (link.contains("://")) link else "https://$link")))
                            }
                        }
                        .padding(horizontal = 14.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Icon(Icons.Filled.Videocam, null, Modifier.size(14.dp), tint = Palette.clayD)
                    Text(tr("进会议"), fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                         color = Palette.clayD, fontFamily = Song)
                }
            }
            Text(tr("看日历"), fontSize = 15.sp, color = Palette.clayD, fontFamily = Song,
                 modifier = Modifier.background(Palette.clayBg, RoundedCornerShape(50))
                     .clickable { nav.push(Screen.Plans) }
                     .padding(horizontal = 14.dp, vertical = 8.dp))
        }
    }
}

@Composable
fun SessionCard(s: PlanSession, plan: StudyPlan) {
    val user = LocalUser.current
    val store = LocalStore.current
    val nav = LocalNav.current
    val ctx = LocalContext.current
    var newTask by remember { mutableStateOf("") }
    var confirmDone by remember { mutableStateOf(false) }
    var leaderMenu by remember { mutableStateOf(false) }

    Column(Modifier.card(), verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(PlanCal.dayLabel(s.date), fontSize = 18.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.ink, fontFamily = Ming)
            Spacer(Modifier.width(6.dp))
            Text(s.timeRange, fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
            Spacer(Modifier.weight(1f))
            Text(tr("第 {0}/{1} 次", s.index, s.total), fontSize = 13.sp, color = Palette.amberD, fontFamily = Song)
            IconButton(onClick = { confirmDone = true }, modifier = Modifier.size(30.dp)) {
                Icon(if (s.done) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked, null,
                     tint = if (s.done) Palette.leafD else Palette.edge)
            }
        }

        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            val b = store.book(s.bookId)
            Text(s.chapterLabel, fontSize = 20.sp, fontWeight = FontWeight.SemiBold, fontFamily = Ming,
                 color = if (s.done) Palette.ink2 else Palette.ink,
                 modifier = Modifier.clickable(enabled = b != null) {
                     b?.let { nav.push(Screen.Chapter(it, s.chapters.first(), study = true)) }
                 })
            Spacer(Modifier.weight(1f))
        }

        FlowRowSimple {
            val b = store.book(s.bookId)
            if (b != null) Chip(tr("查经"), Palette.clayD, Palette.clayBg) {
                nav.push(Screen.Chapter(b, s.chapters.first(), study = true))
            }
            Chip(tr("分享"), Palette.clayD, Palette.clayBg) {
                val text = shareText(s, plan)
                ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"; putExtra(Intent.EXTRA_TEXT, text)
                }, tr("分享这一次")))
            }
            s.meeting?.let { link ->
                Chip(tr("进会议"), Palette.onClay, Palette.clay) {
                    runCatching {
                        ctx.startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(
                            if (link.contains("://")) link else "https://$link")))
                    }
                }
            }
        }

        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(tr("谁带"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Palette.ink2, fontFamily = Song)
            Box {
                Text(s.leaderName ?: if (plan.roster.isEmpty()) tr("建名单") else tr("未排"),
                     fontSize = 15.sp, fontWeight = FontWeight.SemiBold, fontFamily = Song,
                     color = if (s.leaderName == null) Palette.ink2 else Palette.clayD,
                     modifier = Modifier
                         .background(Palette.clayBg, CircleShape)
                         .clickable {
                             if (plan.roster.isEmpty()) nav.push(Screen.Roster(plan.id)) else leaderMenu = true
                         }
                         .padding(horizontal = 10.dp, vertical = 6.dp))
                DropdownMenu(leaderMenu, onDismissRequest = { leaderMenu = false }) {
                    DropdownMenuItem(text = { Text(tr("按轮值")) },
                                     onClick = { user.setLeader(plan.id, s.key, null); leaderMenu = false })
                    DropdownMenuItem(text = { Text(tr("这次不排人")) },
                                     onClick = { user.setLeader(plan.id, s.key, ""); leaderMenu = false })
                    HorizontalDivider()
                    for (m in plan.roster) DropdownMenuItem(text = { Text(m.name) },
                        onClick = { user.setLeader(plan.id, s.key, m.id); leaderMenu = false })
                }
            }
            Spacer(Modifier.weight(1f))
            TextButton(onClick = { nav.push(Screen.Roster(plan.id)) }) {
                Text(tr("名单 {0} 人", plan.roster.size), fontSize = 13.sp, color = Palette.amberD)
            }
        }

        if (plan.roster.isNotEmpty() || plan.guestList.isNotEmpty()) {
            RosterStrip(plan, s.leaderId, compact = true)
        }

        // 这次要做的事
        for (t in s.tasks) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                IconButton(onClick = { user.toggleTask(plan.id, s.key, t.id) }, modifier = Modifier.size(26.dp)) {
                    Icon(if (t.done) Icons.Filled.CheckBox else Icons.Filled.CheckBoxOutlineBlank, null,
                         Modifier.size(18.dp), tint = if (t.done) Palette.leafD else Palette.edge)
                }
                Text(t.text, fontSize = 15.sp, fontFamily = Song,
                     color = if (t.done) Palette.ink2 else Palette.ink)
                plan.member(t.memberId)?.let {
                    Text(it.name, fontSize = 12.sp, color = Palette.clayD, fontFamily = Song,
                         modifier = Modifier.background(Palette.clayBg, CircleShape)
                             .padding(horizontal = 7.dp, vertical = 2.dp))
                }
                Spacer(Modifier.weight(1f))
                IconButton(onClick = { user.removeTask(plan.id, s.key, t.id) }, modifier = Modifier.size(24.dp)) {
                    Icon(Icons.Filled.Close, null, Modifier.size(12.dp), tint = Palette.edge)
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(newTask, { newTask = it },
                              placeholder = { Text(tr("加一件事（点心、敬拜、代祷…）"), fontSize = 14.sp) },
                              modifier = Modifier.weight(1f), singleLine = true,
                              colors = OutlinedTextFieldDefaults.colors(
                                  focusedContainerColor = Palette.scripture,
                                  unfocusedContainerColor = Palette.scripture,
                                  focusedBorderColor = Palette.clay, unfocusedBorderColor = Palette.edge))
            IconButton(onClick = { user.addTask(plan.id, s.key, newTask, null); newTask = "" },
                       enabled = newTask.isNotBlank()) {
                Icon(Icons.Filled.AddCircle, null, tint = if (newTask.isNotBlank()) Palette.clayD else Palette.edge)
            }
        }
    }

    if (confirmDone) AlertDialog(
        onDismissRequest = { confirmDone = false },
        title = { Text(if (s.done) tr("把这次改回没查完？") else tr("这次查完了？")) },
        confirmButton = {
            TextButton(onClick = { user.toggleSessionDone(plan.id, s.key); confirmDone = false }) {
                Text(if (s.done) tr("改回未完成") else tr("标为查完"))
            }
        },
        dismissButton = { TextButton(onClick = { confirmDone = false }) { Text(tr("取消")) } },
        containerColor = Palette.card,
    )
}

@Composable
fun Chip(text: String, fg: Color, bg: Color, onClick: () -> Unit) {
    Text(text, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = fg, fontFamily = Song,
         modifier = Modifier.background(bg, CircleShape).clickable(onClick = onClick)
             .padding(horizontal = 14.dp, vertical = 8.dp))
}

@Composable
fun FlowRowSimple(content: @Composable RowScope.() -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
        content = content)
}

/** 分享到群里的一段话：不带联系方式和生日 */
fun shareText(s: PlanSession, plan: StudyPlan): String = buildString {
    appendLine(tr("【{0}】{1} {2}", plan.name, PlanCal.dayLabel(s.date), s.timeRange))
    appendLine(tr("经文：{0}（第 {1}/{2} 次）", s.chapterLabel, s.index, s.total))
    s.leaderName?.let { appendLine(tr("带领：{0}", it)) }
    val jobs = s.tasks.filter { it.text.isNotBlank() }
    if (jobs.isNotEmpty()) appendLine(tr("分工：") + jobs.joinToString(tr("、")) { t ->
        plan.member(t.memberId)?.let { tr("{0}（{1}）", t.text, it.name) } ?: t.text
    })
    s.meeting?.let { append(tr("会议：{0}", it)) }
}

/** 生日落在本月（农历按换算到的那天算） */
fun birthdayThisMonth(m: Member): Long? {
    val mm = m.birthMonth ?: return null
    val dd = m.birthDay ?: return null
    val cal = if (m.birthLunar == true) Calendar.getInstance(java.util.Locale.CHINA) else Calendar.getInstance()
    val now = Calendar.getInstance()
    val c = Calendar.getInstance().apply {
        set(Calendar.YEAR, now.get(Calendar.YEAR)); set(Calendar.MONTH, mm - 1); set(Calendar.DAY_OF_MONTH, dd)
        set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
    }
    return if (c.get(Calendar.MONTH) == now.get(Calendar.MONTH)) c.timeInMillis else null
}

// MARK: 排期编辑 / 详情

@Composable
fun PlanEditor(existing: StudyPlan?, onClose: () -> Unit) {
    val store = LocalStore.current
    val user = LocalUser.current
    val ctx = LocalContext.current
    var pickingBook by remember { mutableStateOf(existing == null) }
    var draft by remember {
        mutableStateOf(existing ?: StudyPlan(
            id = java.util.UUID.randomUUID().toString(), name = "", bookId = "MRK", bookName = "马可福音",
            fromChapter = 1, toChapter = 16, perSession = 1,
            start = PlanCal.startOfDay(System.currentTimeMillis()), weekdays = listOf(4), everyNWeeks = 1,
            minute = 19 * 60 + 30, endMinute = 21 * 60 + 30, updated = System.currentTimeMillis()))
    }

    if (pickingBook) {
        AlertDialog(onDismissRequest = onClose,
            confirmButton = {},
            title = { Text(tr("选书卷")) },
            text = {
                LazyColumn(Modifier.height(420.dp)) {
                    items(store.books, key = { it.id }) { b ->
                        Row(Modifier.fillMaxWidth().clickable {
                            draft = draft.copy(bookId = b.id, bookName = b.name, fromChapter = 1,
                                               toChapter = b.chapters,
                                               name = if (draft.name.isBlank()) tr("{0}小组", tr(b.name)) else draft.name)
                            pickingBook = false
                        }.padding(vertical = 10.dp)) {
                            Text(tr(b.name), fontSize = 16.sp, color = Palette.ink, fontFamily = Song,
                                 modifier = Modifier.weight(1f))
                            Text(tr("{0} 章", b.chapters), fontSize = 12.sp, color = Palette.ink2)
                        }
                    }
                }
            }, containerColor = Palette.card)
        return
    }

    AlertDialog(
        onDismissRequest = onClose,
        confirmButton = {
            TextButton(onClick = {
                user.savePlan(draft)
                PlanNotify.refresh(ctx, user)
                onClose()
            }, enabled = draft.weekdays.isNotEmpty()) { Text(tr("保存"), color = Palette.clayD) }
        },
        dismissButton = { TextButton(onClick = onClose) { Text(tr("取消")) } },
        title = { Text(tr("排期"), fontFamily = Song) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()),
                   verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {
                OutlinedTextField(draft.name, { draft = draft.copy(name = it) },
                                  label = { Text(tr("名称")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(tr("书卷"), fontSize = 15.sp, color = Palette.ink, fontFamily = Song)
                    Spacer(Modifier.weight(1f))
                    TextButton(onClick = { pickingBook = true }) { Text(tr(draft.bookName), color = Palette.clayD) }
                }
                NumberRow(tr("从第几章"), draft.fromChapter, 1, store.book(draft.bookId)?.chapters ?: 1) {
                    draft = draft.copy(fromChapter = it)
                }
                NumberRow(tr("到第几章"), draft.toChapter, 1, store.book(draft.bookId)?.chapters ?: 1) {
                    draft = draft.copy(toChapter = it)
                }
                NumberRow(tr("每次几章"), draft.perSession, 1, 10) { draft = draft.copy(perSession = it) }
                Text(tr("一共排 {0} 次", PlanCal.sessions(draft).size), fontSize = 12.sp, color = Palette.ink2)

                Text(tr("星期几"), fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    for (wd in 1..7) {
                        val on = draft.weekdays.contains(wd)
                        Text(PlanCal.weekdayNames[wd - 1], fontSize = 14.sp, fontFamily = Song,
                             color = if (on) Palette.onClay else Palette.ink2,
                             modifier = Modifier.weight(1f)
                                 .background(if (on) Palette.clay else Palette.clayBg.copy(alpha = 0.5f),
                                             RoundedCornerShape(R8.small.dp))
                                 .clickable {
                                     draft = draft.copy(weekdays = if (on) draft.weekdays - wd else draft.weekdays + wd)
                                 }
                                 .padding(vertical = 8.dp),
                             textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                    }
                }
                NumberRow(tr("每几周一次"), draft.everyNWeeks, 1, 6) { draft = draft.copy(everyNWeeks = it) }
                NumberRow(tr("开始（时）"), draft.minute / 60, 0, 23) { draft = draft.copy(minute = it * 60 + draft.minute % 60) }
                NumberRow(tr("开始（分）"), draft.minute % 60, 0, 59) { draft = draft.copy(minute = draft.minute / 60 * 60 + it) }
                NumberRow(tr("结束（时）"), draft.endMinuteValue / 60, 0, 23) {
                    draft = draft.copy(endMinute = it * 60 + draft.endMinuteValue % 60)
                }
                OutlinedTextField(draft.meetingURL ?: "", { draft = draft.copy(meetingURL = it.ifBlank { null }) },
                                  label = { Text(tr("会议链接（钉钉 / 腾讯会议 / Zoom）")) }, singleLine = true,
                                  modifier = Modifier.fillMaxWidth())
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(tr("到点提醒我"), fontSize = 15.sp, color = Palette.ink, fontFamily = Song)
                    Spacer(Modifier.weight(1f))
                    Switch(draft.remindOn, { draft = draft.copy(remind = it) })
                }
                Text(tr("聚会前 3 天、2 天、1 天各提醒一次备课，当天再提前 {0} 分钟提醒一次。", draft.remindAheadMinutes),
                     fontSize = 12.sp, color = Palette.ink2, fontFamily = Song)
            }
        },
        containerColor = Palette.card,
    )
}

@Composable
private fun NumberRow(label: String, value: Int, min: Int, max: Int, onChange: (Int) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, fontSize = 15.sp, color = Palette.ink, fontFamily = Song)
        Spacer(Modifier.weight(1f))
        IconButton(onClick = { if (value > min) onChange(value - 1) }, modifier = Modifier.size(30.dp)) {
            Icon(Icons.Filled.Remove, null, Modifier.size(16.dp), tint = Palette.ink2)
        }
        Text("$value", fontSize = 16.sp, color = Palette.ink, fontFamily = Song,
             modifier = Modifier.widthIn(min = 34.dp),
             textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        IconButton(onClick = { if (value < max) onChange(value + 1) }, modifier = Modifier.size(30.dp)) {
            Icon(Icons.Filled.Add, null, Modifier.size(16.dp), tint = Palette.ink2)
        }
    }
}

@Composable
fun PlanDetailScreen(planId: String) {
    val user = LocalUser.current
    val nav = LocalNav.current
    val ctx = LocalContext.current
    val p = user.plans[planId] ?: return
    val ss = PlanCal.sessions(p)
    var month by remember { mutableLongStateOf(ss.firstOrNull { !it.done }?.date ?: System.currentTimeMillis()) }
    var selected by remember { mutableStateOf<String?>(null) }
    var editing by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }

    Column(Modifier.fillMaxSize()) {
        Bar(p.name) {
            IconButton(onClick = {
                ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"; putExtra(Intent.EXTRA_TEXT, sharePlanText(p))
                }, tr("分享这一轮")))
            }) { Icon(Icons.Filled.Share, tr("分享"), tint = Palette.ink2) }
            Box {
                IconButton(onClick = { menu = true }) { Icon(Icons.Filled.MoreVert, null, tint = Palette.ink2) }
                DropdownMenu(menu, onDismissRequest = { menu = false }) {
                    DropdownMenuItem(text = { Text(tr("编辑排期")) }, onClick = { menu = false; editing = true })
                    DropdownMenuItem(text = { Text(tr("小组名单")) },
                                     onClick = { menu = false; nav.push(Screen.Roster(planId)) })
                    DropdownMenuItem(text = { Text(tr("删除排期")) }, onClick = {
                        menu = false; user.removePlan(planId); PlanNotify.refresh(ctx, user); nav.pop()
                    })
                }
            }
        }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState())
                   .padding(horizontal = Gap.card.dp).padding(bottom = 110.dp),
               verticalArrangement = Arrangement.spacedBy(Gap.card.dp)) {
            Text(tr("小组名单"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.ink2, fontFamily = Song)
            Box(Modifier.card()) { RosterStrip(p, ss.firstOrNull { !it.done }?.leaderId) }
            MonthGrid(month, { month = it }, ss, selected) { selected = it }
            val day = selected
            if (day != null) ss.filter { it.key == day }.forEach { SessionCard(it, p) }
            Text(tr("全部 {0} 次", ss.size), fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.ink2, fontFamily = Song)
            for (s in ss) {
                Row(Modifier.card(pad = 10).clickable { selected = s.key },
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(tr("第 {0} 次", s.index), fontSize = 11.sp, color = Palette.ink2)
                    Text(PlanCal.dayLabel(s.date), fontSize = 13.sp, fontFamily = Song,
                         fontWeight = FontWeight.SemiBold,
                         color = if (s.done) Palette.ink2 else Palette.clayD)
                    Text(s.chapterLabel, fontSize = 15.sp, fontFamily = Song,
                         color = if (s.done) Palette.ink2 else Palette.ink, modifier = Modifier.weight(1f))
                    s.leaderName?.let {
                        Text(it, fontSize = 12.sp, color = Palette.clayD, fontFamily = Song,
                             modifier = Modifier.background(Palette.clayBg, CircleShape)
                                 .padding(horizontal = 7.dp, vertical = 2.dp))
                    }
                    if (s.done) Icon(Icons.Filled.CheckCircle, null, Modifier.size(16.dp), tint = Palette.leafD)
                }
            }
        }
    }
    if (editing) PlanEditor(p) { editing = false }
}

fun sharePlanText(p: StudyPlan): String = buildString {
    val all = PlanCal.sessions(p)
    val next = all.filter { !it.done && it.date >= PlanCal.startOfDay(System.currentTimeMillis()) }
    appendLine(tr("【{0}】", p.name))
    appendLine(everyNWeeksLabel(p.everyNWeeks) +
               p.weekdays.sorted().joinToString(tr("、")) { PlanCal.weekdayNames[it - 1] } + " ${p.timeRangeLabel}")
    next.firstOrNull()?.let { n ->
        appendLine()
        appendLine(tr("下次：{0} {1}", PlanCal.dayLabel(n.date), p.timeRangeLabel))
        appendLine(tr("经文：{0}", n.chapterLabel))
        n.leaderName?.let { appendLine(tr("带领：{0}", it)) }
        p.meetingURL?.takeIf { it.isNotBlank() }?.let { appendLine(tr("会议：{0}", it)) }
    }
    val rest = next.drop(1).take(6)
    if (rest.isNotEmpty()) {
        appendLine()
        appendLine(tr("接下来："))
        for (s in rest) appendLine("${PlanCal.dayLabel(s.date)} ${s.chapterLabel}" +
                                   (s.leaderName?.let { " · $it" } ?: ""))
    }
}
