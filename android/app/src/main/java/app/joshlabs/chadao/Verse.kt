package app.joshlabs.chadao

import androidx.compose.foundation.layout.*
import androidx.compose.material3.Icon
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.Icons
import androidx.compose.foundation.clickable
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.draw.drawBehind
import androidx.compose.foundation.background
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// MARK: - 定盘经文（和 iOS 的 Verse.swift 一字不差）
//
// Josh 2026-09-23：「这些经文，都对应上」——四句各有各的位置，不是堆在一页上：
//
// - theme 路 24:27  回答「查到的是谁」。**放 logo 下一行**（Josh 指定），也就是首页
//                   「查到」那个字下面，每次打开第一眼看见。
// - spark 路 24:32  查到那一刻的体感。放空状态——还没有东西可看的时候，说清楚这件事图什么。
// - pray  诗 119:18 读之前的祷告。放每章正文最上面，读完就滑走。
// - 约 5:39-40 是反面的护栏，已经在三条判准第 ③ 条里（见 Home.kt 的 CriteriaCard）。

// 换语言后这几句要跟着变，所以是 `get()` 计算属性、不是 `const val`——
// 常量在编译期就定死了，套 tr() 也不会重算。英文用公有领域的 WEB 译本。
object Verse {
    val THEME get() = tr("于是从摩西和众先知起，凡经上所指着自己的话都给他们讲解明白了。")
    val THEME_REF get() = tr("路加福音 24:27")
    val SPARK get() = tr("在路上……给我们讲解圣经的时候，我们的心岂不是火热的吗？")
    val SPARK_REF get() = tr("路加福音 24:32")
    val PRAY get() = tr("求你开我的眼睛，使我看出你律法中的奇妙。")
    val PRAY_REF get() = tr("诗篇 119:18")
    // ToolNote 里引的那一句（2026-09-25）
    val COME get() = tr("你们查考圣经……给我作见证的就是这经。然而，你们不肯到我这里来得生命。")
    val COME_REF get() = tr("约翰福音 5:39-40")
}

// MARK: - 工具只做参考
//
// 2026-09-25 Josh 定「资料只是辅助」；2026-10-06 重写（JOSHUA：「强调智能工具并不能帮助人认识神，
// 只是帮助我们更容易的查找资料、提供线索，真正的生命来自上帝，来自基督耶稣的救赎，来自圣灵的感动，
// 工具只做参考……这是我的核心」）。
// 顺序：工具能做什么 → 不能做什么 → 生命从哪里来（三行，是重心）→ 约 5:39-40 → 资料怎么用。
// 放两处（2026-10-06 JOSHUA「工具只做参考放在首页」，同日改「放最下面」）：首页最下面用 compact（不引约 5:39-40，
// 首页「三条判准」③ 已经引了）；每章查经最末尾用完整版。「我的」页底部那一处撤了。和 iOS 的 ToolNote 对齐。
// 首页那份底下再带一行「理念、方法都公开」+ 两个入口（JOSHUA 2026-10-06「我们的方法论公开，我们的理念公开」）：
// 理念 → 方法论 00《设计原则》，方法 → 方法论目录。章末那份不带。
@Composable
fun ToolNote(compact: Boolean = false) {
    val nav = LocalNav.current
    val sources = listOf(
        tr("来自上帝") to tr("约翰福音 3:16"),
        tr("来自基督耶稣的救赎") to tr("以弗所书 1:7"),
        tr("来自圣灵的感动") to tr("约翰福音 16:13"),
    )
    val amber = Palette.amber
    Column(Modifier.fillMaxWidth().padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.fillMaxWidth().height(1.dp).background(Palette.edge))

        Text(tr("工具只做参考"), fontSize = 17.sp, fontWeight = FontWeight.SemiBold,
             color = Palette.ink, fontFamily = Song)
        Text(tr("智能工具能帮我们更方便地查找资料、提供线索，却不能叫人认识神。"),
             fontSize = 15.sp, color = Palette.ink2, fontFamily = Song, lineHeight = 23.sp)

        Column(
            Modifier
                .drawBehind { drawRect(amber, size = Size(2.dp.toPx(), size.height)) }
                .padding(start = 12.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(tr("真正的生命"), fontSize = 13.sp, color = Palette.amberD, fontFamily = Song)
            for ((t, r) in sources) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(t, fontSize = 16.sp, color = Palette.ink, fontFamily = Song,
                         modifier = Modifier.alignByBaseline())
                    Text(r, fontSize = 12.sp, color = Palette.ink2, fontFamily = Song,
                         modifier = Modifier.alignByBaseline())
                }
            }
        }

        if (!compact) Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(tr("「{0}」", Verse.COME), fontSize = 15.sp, color = Palette.ink2, fontFamily = Song, lineHeight = 22.sp)
            Text(Verse.COME_REF, fontSize = 12.sp, color = Palette.amberD, fontFamily = Song)
        }

        Text(tr("圣经才是最终的权威。这里的资料由编者借助智能工具整理，只能帮你查找，不能代替圣经；请亲自查考（{0}），求圣灵光照。",
                tr("使徒行传 17:11")),
             fontSize = 13.sp, color = Palette.ink2, fontFamily = Song, lineHeight = 21.sp)

        if (!compact) {
            val uri = androidx.compose.ui.platform.LocalUriHandler.current
            OpenLink(tr("看我们公开的理念与方法")) { uri.openUri("https://cd.askbible.me/method/") }
        }

        if (compact) Row(verticalAlignment = Alignment.CenterVertically,
                         horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Text(tr("我们的理念、方法都公开"), fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
            OpenLink(tr("理念")) { nav.push(Screen.MethodDocPage("00", tr("00 · 设计原则：两把尺子"))) }
            OpenLink(tr("方法")) { nav.push(Screen.Method) }
        }
    }
}

@Composable
private fun OpenLink(label: String, onClick: () -> Unit) {
    Row(Modifier.clickable(onClick = onClick), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(label, fontSize = 13.sp, color = Palette.amberD, fontFamily = Song)
        Icon(Icons.Filled.ChevronRight, null, Modifier.size(12.dp), tint = Palette.amberD)
    }
}

/** 主题经文：首页标题下面那一行。不加框不加底色——它是落款，不是卡片。 */
@Composable
fun ThemeVerse() {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(Verse.THEME, fontSize = 15.sp, color = Palette.ink2,
             fontFamily = Song, lineHeight = 22.sp)
        Text(Verse.THEME_REF, fontSize = 13.sp, color = Palette.amberD, fontFamily = Song)
    }
}

/** 空状态那一句。 */
@Composable
fun SparkLine() {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(tr("「{0}」", Verse.SPARK), fontSize = 13.sp, color = Palette.ink2,
             fontFamily = Song, lineHeight = 19.sp)
        Text(Verse.SPARK_REF, fontSize = 12.sp, color = Palette.ink2, fontFamily = Song)
    }
}

/** 每章正文最上面那一行祷告。 */
@Composable
fun PrayLine() {
    Row(Modifier.fillMaxWidth().padding(bottom = 4.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically) {
        Text(Verse.PRAY, fontSize = 12.sp, color = Palette.ink2, fontFamily = Song,
             textAlign = TextAlign.Center)
        Spacer(Modifier.width(6.dp))
        Text(Verse.PRAY_REF, fontSize = 11.sp, color = Palette.edge, fontFamily = Song)
    }
}

// MARK: - 把 App 发给别人
//
// Josh 2026-09-23：「在查到里，可以有下载网址的连接，用户可以点复制，去给别人下载」。
// 和 iOS 发的是同一段话、同样两个链接——对方拿什么机器都能装。

object ShareApp {
    const val ANDROID_URL = "https://chadao-media.askbible.me/download.html"
    const val IOS_URL = "https://apps.apple.com/app/id6815240486"

    val text get() = tr("查到 · 小组查经") + "\n" +
        tr("段落连排读经、一章一课的问题与参考思路、小组排期轮值，一套做完。") + "\n\n" +
        tr("安卓：{0}", ANDROID_URL) + "\n" +
        tr("iPhone / iPad：{0}", IOS_URL)
}
