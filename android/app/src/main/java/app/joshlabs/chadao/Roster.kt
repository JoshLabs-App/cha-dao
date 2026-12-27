package app.joshlabs.chadao

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Calendar

// MARK: - 小组名单（和 iOS 的 Roster.swift 对齐）
//
// 三份名单分开：**带领轮值**（成员里谁轮流带）、**固定成员**、**非固定组员**。
// 名单条上全展示、带编号、点人进人物页。

fun initialOf(name: String): String {
    val n = name.trim()
    if (n.isEmpty()) return "?"
    val f = n.first()
    return if (f.code < 128) n.take(1).uppercase() else n.takeLast(1)
}

private val tintTable = listOf(0xFFA94A2C, 0xFF39648E, 0xFF557A46, 0xFF855023,
                               0xFF6A56A8, 0xFF93507F, 0xFF2A7168, 0xFF9E3A4C)

@Composable
fun memberTint(i: Int): Color = Palette.lift(tintTable[i % tintTable.size])

@Composable
fun MemberAvatar(name: String, tint: Color, on: Boolean = false, size: Int = 34) {
    Box(Modifier.size(size.dp).background(if (on) tint else tint.copy(alpha = 0.14f), CircleShape),
        contentAlignment = Alignment.Center) {
        Text(initialOf(name), fontSize = (size * 0.44).sp, fontWeight = FontWeight.SemiBold,
             color = if (on) Palette.onClay else tint)
    }
}

/** 名单条：编号 + 圆 + 全名，下次轮到谁就点亮谁；非固定组员跟在后面、虚线淡一档 */
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
fun RosterStrip(plan: StudyPlan, highlight: String?, compact: Boolean = false) {
    val nav = LocalNav.current
    if (plan.roster.isEmpty() && plan.guestList.isEmpty()) {
        Row(Modifier.clickable { nav.push(Screen.Roster(plan.id)) },
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            Icon(Icons.Filled.PersonAdd, null, Modifier.size(14.dp), tint = Palette.amberD)
            Text(tr("还没有名单，点这里加人"), fontSize = 13.sp, color = Palette.amberD, fontFamily = Song)
        }
        return
    }
    androidx.compose.foundation.layout.FlowRow(
        horizontalArrangement = Arrangement.spacedBy(if (compact) 5.dp else 7.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        plan.roster.forEachIndexed { i, m ->
            val on = m.id == highlight
            Row(Modifier
                    .background(if (on) Palette.clayBg else Color.Transparent, CircleShape)
                    .clickable { nav.push(Screen.Person(plan.id, m.id)) }
                    .padding(start = 2.dp, end = 8.dp, top = 3.dp, bottom = 3.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                Text("${i + 1}", fontSize = if (compact) 10.sp else 11.sp,
                     fontWeight = FontWeight.Bold, color = memberTint(i))
                MemberAvatar(m.name, memberTint(i), on, if (compact) 24 else 30)
                Text(m.name, fontSize = if (compact) 13.sp else 15.sp, fontFamily = Song,
                     fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal,
                     color = if (on) Palette.clayD else Palette.ink)
            }
        }
        for (m in plan.guestList) {
            Row(Modifier
                    .border(1.dp, Palette.edge, CircleShape)
                    .clickable { nav.push(Screen.Person(plan.id, m.id)) }
                    .padding(start = 2.dp, end = 8.dp, top = 3.dp, bottom = 3.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                MemberAvatar(m.name, Palette.ink2, false, if (compact) 22 else 26)
                Text(m.name, fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
            }
        }
    }
}

// MARK: 这个组的名单

@Composable
fun RosterScreen(planId: String) {
    val user = LocalUser.current
    val nav = LocalNav.current
    val plan = user.plans[planId] ?: return
    var adding by remember { mutableStateOf("") }
    var addingGuest by remember { mutableStateOf("") }
    val leaders = plan.leaders

    Column(Modifier.fillMaxSize()) {
        Bar(tr("这个组的名单"))
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState())
                   .padding(horizontal = Gap.card.dp).padding(bottom = 100.dp),
               verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {

            Text(tr("带领轮值（顺序就是轮流顺序）"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.ink2, fontFamily = Song)
            if (leaders.isEmpty()) {
                Text(tr("还没挑带领。下面「固定成员」里点右边的圆圈，就把人加进轮值。"),
                     fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
            } else {
                leaders.forEachIndexed { i, m ->
                    Row(Modifier.card(pad = 10), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text("${i + 1}", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = memberTint(i))
                        Text(m.name, fontSize = 16.sp, color = Palette.ink, fontFamily = Song)
                        Spacer(Modifier.weight(1f))
                        IconButton(onClick = {
                            user.saveLeaders(planId, leaders.filter { it.id != m.id }.map { it.id })
                        }, modifier = Modifier.size(28.dp)) {
                            Icon(Icons.Filled.RemoveCircleOutline, null, Modifier.size(18.dp), tint = Palette.ink2)
                        }
                    }
                }
                if (leaders.size > 1) {
                    Text(leaders.joinToString(" → ") { it.name } + tr(" → 回到 {0}", leaders[0].name),
                         fontSize = 12.sp, color = Palette.ink2, fontFamily = Song)
                }
            }

            Text(tr("固定成员（点名字进人物页；右边圆圈 = 进不进带领轮值）"), fontSize = 13.sp,
                 fontWeight = FontWeight.SemiBold, color = Palette.ink2, fontFamily = Song,
                 modifier = Modifier.padding(top = Gap.tight.dp))
            plan.roster.forEachIndexed { i, m ->
                val isLeader = leaders.any { it.id == m.id }
                Row(Modifier.card(pad = 10).clickable { nav.push(Screen.Person(planId, m.id)) },
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("${i + 1}", fontSize = 12.sp, color = Palette.ink2)
                    MemberAvatar(m.name, memberTint(i), isLeader)
                    Column(Modifier.weight(1f)) {
                        Text(m.name, fontSize = 16.sp, color = Palette.ink, fontFamily = Song)
                        detailLine(m)?.let { Text(it, fontSize = 12.sp, color = Palette.ink2, maxLines = 1) }
                    }
                    TextButton(onClick = { user.moveMember(planId, m.id, toFixed = false) }) {
                        Text(tr("转非固定"), fontSize = 12.sp, color = Palette.ink2)
                    }
                    IconButton(onClick = {
                        val ids = leaders.map { it.id }
                        user.saveLeaders(planId, if (isLeader) ids - m.id else ids + m.id)
                    }) {
                        Icon(if (isLeader) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked, null,
                             tint = if (isLeader) Palette.clayD else Palette.edge)
                    }
                }
            }
            AddRow(tr("加固定成员"), adding, { adding = it }) {
                val name = adding.trim()
                if (name.isNotEmpty()) {
                    val m = Member.new(name)
                    user.saveRoster(planId, plan.roster + m, leaders.map { it.id } + m.id)
                    user.rememberPeople(listOf(m))
                    adding = ""
                }
            }

            Text(tr("非固定组员"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.ink2, fontFamily = Song, modifier = Modifier.padding(top = Gap.tight.dp))
            if (plan.guestList.isEmpty()) {
                Text(tr("偶尔来的、新来的，加在这儿 —— 不进轮值，但一样能派任务、一样记生日。"),
                     fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
            }
            plan.guestList.forEachIndexed { i, m ->
                Row(Modifier.card(pad = 10).clickable { nav.push(Screen.Person(planId, m.id)) },
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("${i + 1}", fontSize = 12.sp, color = Palette.ink2)
                    MemberAvatar(m.name, Palette.ink2)
                    Column(Modifier.weight(1f)) {
                        Text(m.name, fontSize = 16.sp, color = Palette.ink, fontFamily = Song)
                        detailLine(m)?.let { Text(it, fontSize = 12.sp, color = Palette.ink2, maxLines = 1) }
                    }
                    TextButton(onClick = { user.moveMember(planId, m.id, toFixed = true) }) {
                        Text(tr("转固定"), fontSize = 12.sp, color = Palette.clayD)
                    }
                }
            }
            AddRow(tr("加一个非固定组员"), addingGuest, { addingGuest = it }) {
                val name = addingGuest.trim()
                if (name.isNotEmpty()) {
                    val m = Member.new(name)
                    user.saveGuests(planId, plan.guestList + m)
                    user.rememberPeople(listOf(m))
                    addingGuest = ""
                }
            }

            val inPlan = plan.roster.map { it.name }.toSet()
            val rest = user.people.filter { it.name !in inPlan }
            if (rest.isNotEmpty()) {
                Text(tr("从总名单添加"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                     color = Palette.ink2, fontFamily = Song, modifier = Modifier.padding(top = Gap.tight.dp))
                for (m in rest) {
                    Row(Modifier.card(pad = 10).clickable {
                        user.saveRoster(planId, plan.roster + m.copy(id = java.util.UUID.randomUUID().toString()),
                                        leaders.map { it.id })
                    }, verticalAlignment = Alignment.CenterVertically,
                       horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Icon(Icons.Filled.AddCircleOutline, null, Modifier.size(18.dp), tint = Palette.clayD)
                        Text(m.name, fontSize = 15.sp, color = Palette.ink, fontFamily = Song)
                    }
                }
            }

            Row(Modifier.card(pad = 12).clickable { nav.push(Screen.People) },
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.ManageAccounts, null, tint = Palette.clayD)
                Text(tr("管理总名单"), fontSize = 15.sp, color = Palette.ink, fontFamily = Song)
            }
        }
    }
}

@Composable
private fun AddRow(hint: String, value: String, onChange: (String) -> Unit, onAdd: () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        OutlinedTextField(value, onChange, placeholder = { Text(hint, fontSize = 14.sp) },
                          modifier = Modifier.weight(1f), singleLine = true,
                          colors = OutlinedTextFieldDefaults.colors(
                              focusedContainerColor = Palette.card, unfocusedContainerColor = Palette.card,
                              focusedBorderColor = Palette.clay, unfocusedBorderColor = Palette.edge))
        IconButton(onClick = onAdd, enabled = value.isNotBlank()) {
            Icon(Icons.Filled.AddCircle, null, tint = if (value.isNotBlank()) Palette.clayD else Palette.edge)
        }
    }
}

private fun detailLine(m: Member): String? {
    val parts = mutableListOf<String>()
    listOfNotNull(m.phone, m.contact).filter { it.isNotBlank() }.takeIf { it.isNotEmpty() }
        ?.let { parts += it.joinToString(" · ") }
    birthdayLabel(m)?.let { parts += tr("生日 {0}", it) }
    return parts.takeIf { it.isNotEmpty() }?.joinToString(" · ")
}

fun birthdayLabel(m: Member): String? {
    val mm = m.birthMonth ?: return null
    val dd = m.birthDay ?: return null
    if (m.birthLunar == true) {
        // 农历月日名是汉字组合（正月初八），拆不成 tr() 的键。
        // 英文界面不硬译，走「M3 D8」这种数字写法——意思不丢，也不会半中半英。
        if (Lang.isEnglish) return tr("农历 ") + "M$mm D$dd"
        val months = listOf("正月","二月","三月","四月","五月","六月","七月","八月","九月","十月","冬月","腊月")
        val ones = listOf("","一","二","三","四","五","六","七","八","九","十")
        val dayName = when (dd) {
            in 1..10 -> "初" + ones[dd]
            in 11..19 -> "十" + ones[dd - 10]
            20 -> "二十"
            in 21..29 -> "廿" + ones[dd - 20]
            30 -> "三十"
            else -> "$dd"
        }
        return tr("农历 ") + (m.birthYear?.let { tr("{0} 年 ", it) } ?: "") + months.getOrElse(mm - 1) { tr("{0} 月", mm) } + dayName
    }
    return (m.birthYear?.let { tr("{0} 年 ", it) } ?: "") + tr("{0} 月 {1} 日", mm, dd)
}

// MARK: 总名单

@Composable
fun PeopleScreen() {
    val user = LocalUser.current
    val nav = LocalNav.current
    var adding by remember { mutableStateOf("") }

    Column(Modifier.fillMaxSize()) {
        Bar(tr("小组名单"))
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState())
                   .padding(horizontal = Gap.card.dp).padding(bottom = 100.dp),
               verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {
            val births = user.people.mapNotNull { m -> birthdayThisMonth(m)?.let { m to it } }.sortedBy { it.second }
            if (births.isNotEmpty()) {
                Text(tr("本月生日"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                     color = Palette.ink2, fontFamily = Song)
                for ((m, d) in births) {
                    val days = ((PlanCal.startOfDay(d) - PlanCal.startOfDay(System.currentTimeMillis())) /
                                (24L * 3600 * 1000)).toInt()
                    Row(Modifier.card(pad = 10), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        MemberAvatar(m.name, Palette.amberD, days == 0)
                        Column {
                            Text(m.name, fontSize = 16.sp, color = Palette.ink, fontFamily = Song)
                            Text((birthdayLabel(m) ?: "") + " · " + when {
                                days == 0 -> tr("就是今天")
                                days > 0 -> tr("还有 {0} 天", days)
                                else -> tr("已过 {0} 天", -days)
                            }, fontSize = 12.sp, color = if (days == 0) Palette.clayD else Palette.ink2)
                        }
                    }
                }
            }

            Text(tr("所有人"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.ink2, fontFamily = Song, modifier = Modifier.padding(top = Gap.tight.dp))
            if (user.people.isEmpty()) {
                Text(tr("还没有人。写进来之后，每份排期都能从这儿挑人。"),
                     fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
            }
            user.people.forEachIndexed { i, m ->
                Row(Modifier.card(pad = 10).clickable { nav.push(Screen.Person(null, m.id)) },
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("${i + 1}", fontSize = 12.sp, color = Palette.ink2)
                    MemberAvatar(m.name, memberTint(i))
                    Column(Modifier.weight(1f)) {
                        Text(m.name, fontSize = 16.sp, color = Palette.ink, fontFamily = Song)
                        detailLine(m)?.let { Text(it, fontSize = 12.sp, color = Palette.ink2, maxLines = 1) }
                    }
                    val n = user.plans.values.count { p -> p.everyone.any { it.name == m.name } }
                    if (n > 0) Text(tr("在 {0} 个组", n), fontSize = 12.sp, color = Palette.ink2)
                }
            }
            AddRow(tr("名字"), adding, { adding = it }) { user.addPerson(adding); adding = "" }
        }
    }
}

// MARK: 人物页

@Composable
fun PersonScreen(planId: String?, memberId: String) {
    val user = LocalUser.current
    val nav = LocalNav.current
    val source = planId?.let { pid -> user.plans[pid]?.everyone?.firstOrNull { it.id == memberId } }
        ?: user.people.firstOrNull { it.id == memberId }
    var m by remember(memberId) { mutableStateOf(source) }
    val cur = m ?: return

    fun save(next: Member) {
        m = next
        if (planId != null) user.updateMember(planId, next) else user.updatePerson(next)
    }

    Column(Modifier.fillMaxSize()) {
        Bar(cur.name)
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState())
                   .padding(horizontal = Gap.card.dp).padding(bottom = 100.dp),
               verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {
            Row(Modifier.card(), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                MemberAvatar(cur.name, Palette.clayD, true, 54)
                Column {
                    Text(cur.name, fontSize = 20.sp, fontWeight = FontWeight.SemiBold,
                         color = Palette.ink, fontFamily = Song)
                    birthdayLabel(cur)?.let { Text(tr("生日 {0}", it), fontSize = 12.sp, color = Palette.ink2) }
                }
            }

            Field(tr("名字"), cur.name) { save(cur.copy(name = it)) }
            Field(tr("电话"), cur.phone ?: "") { save(cur.copy(phone = it.ifBlank { null })) }
            Field(tr("微信 / 邮箱"), cur.contact ?: "") { save(cur.copy(contact = it.ifBlank { null })) }
            Field(tr("备注"), cur.note ?: "") { save(cur.copy(note = it.ifBlank { null })) }

            Text(tr("生日"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.ink2, fontFamily = Song, modifier = Modifier.padding(top = Gap.tight.dp))
            Row(Modifier.card(pad = 10), verticalAlignment = Alignment.CenterVertically) {
                Text(tr("填生日"), fontSize = 15.sp, color = Palette.ink, fontFamily = Song)
                Spacer(Modifier.weight(1f))
                Switch(checked = cur.birthMonth != null, onCheckedChange = { on ->
                    val c = Calendar.getInstance()
                    save(if (on) cur.copy(birthMonth = c.get(Calendar.MONTH) + 1, birthDay = c.get(Calendar.DAY_OF_MONTH))
                         else cur.copy(birthMonth = null, birthDay = null, birthYear = null))
                })
            }
            if (cur.birthMonth != null) {
                Row(Modifier.card(pad = 10), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf(false, true).forEach { lunar ->
                        val on = (cur.birthLunar ?: false) == lunar
                        Text(if (lunar) tr("农历") else tr("国历"), fontSize = 14.sp, fontFamily = Song,
                             color = if (on) Palette.onClay else Palette.ink2,
                             modifier = Modifier
                                 .background(if (on) Palette.clay else Palette.clayBg, CircleShape)
                                 .clickable { save(cur.copy(birthLunar = lunar)) }
                                 .padding(horizontal = 12.dp, vertical = 6.dp))
                    }
                    Spacer(Modifier.weight(1f))
                    Stepper(tr("月"), cur.birthMonth ?: 1, 1, 12) { save(cur.copy(birthMonth = it)) }
                    Stepper(tr("日"), cur.birthDay ?: 1, 1, 30) { save(cur.copy(birthDay = it)) }
                }
            }

            if (planId != null) {
                val p = user.plans[planId]
                if (p != null) {
                    val isGuest = p.guestList.any { it.id == cur.id }
                    Row(Modifier.card(pad = 10), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(tr("身份"), fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
                        listOf(true, false).forEach { fixed ->
                            val on = !isGuest == fixed
                            Text(if (fixed) tr("固定成员") else tr("非固定"), fontSize = 14.sp, fontFamily = Song,
                                 color = if (on) Palette.onClay else Palette.ink2,
                                 modifier = Modifier
                                     .background(if (on) Palette.clay else Palette.clayBg, CircleShape)
                                     .clickable { user.moveMember(planId, cur.id, fixed) }
                                     .padding(horizontal = 12.dp, vertical = 6.dp))
                        }
                    }
                }
            }

            TextButton(onClick = {
                if (planId != null) {
                    val p = user.plans[planId]
                    if (p != null) {
                        if (p.guestList.any { it.id == cur.id }) user.saveGuests(planId, p.guestList.filter { it.id != cur.id })
                        else user.saveRoster(planId, p.roster.filter { it.id != cur.id },
                                             p.leaders.map { it.id }.filter { it != cur.id })
                    }
                } else user.removePerson(cur.id)
                nav.pop()
            }) {
                Text(if (planId == null) tr("从总名单删掉") else tr("从这个组移出"), color = Palette.clayD)
            }
        }
    }
}

@Composable
private fun Field(label: String, value: String, onChange: (String) -> Unit) {
    OutlinedTextField(value, onChange, label = { Text(label) }, modifier = Modifier.fillMaxWidth(), singleLine = true,
                      colors = OutlinedTextFieldDefaults.colors(
                          focusedContainerColor = Palette.card, unfocusedContainerColor = Palette.card,
                          focusedBorderColor = Palette.clay, unfocusedBorderColor = Palette.edge))
}

@Composable
private fun Stepper(label: String, value: Int, min: Int, max: Int, onChange: (Int) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = { if (value > min) onChange(value - 1) }, modifier = Modifier.size(28.dp)) {
            Icon(Icons.Filled.Remove, null, Modifier.size(16.dp), tint = Palette.ink2)
        }
        Text("$value$label", fontSize = 15.sp, color = Palette.ink, fontFamily = Song)
        IconButton(onClick = { if (value < max) onChange(value + 1) }, modifier = Modifier.size(28.dp)) {
            Icon(Icons.Filled.Add, null, Modifier.size(16.dp), tint = Palette.ink2)
        }
    }
}
