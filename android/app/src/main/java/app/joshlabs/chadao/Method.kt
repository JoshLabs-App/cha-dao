package app.joshlabs.chadao

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.serialization.Serializable

// MARK: - 方法论（和 iOS 的 Method.swift 一一对应，苹果为准）
//
// `docs/00–09` 那十篇编译成块结构随包带上（`python3 scripts/import_docs.py`），
// 在 App 里直接读，不用回电脑翻 Markdown。
// 块类型一共八种：h1 h2 h3 p li ol quote code table hr —— 排版规则全部照 iOS 那一份抄。

@Serializable data class MethodDoc(val id: String, val title: String, val summary: String = "")
@Serializable private data class MethodIndex(val docs: List<MethodDoc> = emptyList())
@Serializable data class MethodBlock(
    val t: String,
    val text: String? = null,
    val level: Int? = null,
    val num: Int? = null,
    val head: List<String>? = null,
    val rows: List<List<String>>? = null,
)
@Serializable private data class MethodFile(val blocks: List<MethodBlock> = emptyList())

object MethodLibrary {
    fun docs(content: Content): List<MethodDoc> =
        runCatching {
            json.decodeFromString<MethodIndex>(content.read("method/index.json") ?: "").docs
        }.getOrDefault(emptyList())

    fun blocks(content: Content, id: String): List<MethodBlock> =
        runCatching {
            json.decodeFromString<MethodFile>(content.read("method/$id.json") ?: "").blocks
        }.getOrDefault(emptyList())
}

/** 行内 `**粗体**` 和 `` `代码` ``。iOS 交给系统的 Markdown 解析，这里手写一个同等的。 */
fun inlineMarkdown(s: String): AnnotatedString = buildAnnotatedString {
    var i = 0
    while (i < s.length) {
        val bold = s.indexOf("**", i)
        val code = s.indexOf('`', i)
        val next = listOf(bold, code).filter { it >= 0 }.minOrNull() ?: -1
        if (next < 0) { append(s.substring(i)); break }
        append(s.substring(i, next))
        if (next == bold) {
            val end = s.indexOf("**", next + 2)
            if (end < 0) { append(s.substring(next)); break }
            withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(s.substring(next + 2, end)) }
            i = end + 2
        } else {
            val end = s.indexOf('`', next + 1)
            if (end < 0) { append(s.substring(next)); break }
            withStyle(SpanStyle(fontFamily = FontFamily.Monospace)) { append(s.substring(next + 1, end)) }
            i = end + 1
        }
    }
}

// MARK: - 目录

@Composable
fun MethodListScreen() {
    val content = LocalContentLib.current
    val nav = LocalNav.current
    val docs = remember { MethodLibrary.docs(content) }

    Column(Modifier.fillMaxSize()) {
        Bar(tr("方法"))
        LazyColumn(contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 120.dp)) {
            item {
                Text(tr("归纳法四环节：观察 → 解释 → 神学综合 → 应用。第三步是这套设计和一般查经最大的区别。"),
                     fontSize = 13.sp, color = Palette.ink2, fontFamily = Song, lineHeight = 20.sp,
                     modifier = Modifier.padding(bottom = 14.dp))
            }
            items(docs) { d ->
                Column(Modifier.padding(bottom = 10.dp).card(pad = 14)
                           .clickable { nav.push(Screen.MethodDocPage(d.id, d.title)) },
                       verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    Text(d.title, fontSize = 16.sp, fontWeight = FontWeight.SemiBold,
                         color = Palette.ink, fontFamily = Ming)
                    if (d.summary.isNotEmpty()) {
                        Text(inlineMarkdown(d.summary), fontSize = 12.sp, color = Palette.ink2, fontFamily = Song,
                             lineHeight = 18.sp, maxLines = 2)
                    }
                }
            }
        }
    }
}

// MARK: - 正文

@Composable
fun MethodDocScreen(id: String, title: String) {
    val content = LocalContentLib.current
    val blocks = remember(id) { MethodLibrary.blocks(content, id) }

    Column(Modifier.fillMaxSize()) {
        Bar(title, actions = { TextSizeMenu() })
        LazyColumn(contentPadding = PaddingValues(start = 18.dp, end = 18.dp, top = 12.dp, bottom = 120.dp)) {
            itemsIndexed(blocks) { _, b -> MethodBlockView(b) }
        }
    }
}

@Composable
private fun MethodBlockView(b: MethodBlock) {
    val t = b.text.orEmpty()
    when (b.t) {
        "h1" -> Text(t, fontSize = 26.sp, fontWeight = FontWeight.Bold, color = Palette.ink,
                     fontFamily = Ming, lineHeight = 36.sp,
                     modifier = Modifier.padding(top = 10.dp, bottom = 8.dp))

        "h2" -> Row(Modifier.padding(top = 20.dp, bottom = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.width(4.dp).height(20.dp).background(Palette.clayD, CircleShape))
            Text(t, fontSize = 19.sp, fontWeight = FontWeight.Bold, color = Palette.ink, fontFamily = Ming)
        }

        "h3" -> Text(t, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = Palette.clayD,
                     fontFamily = Ming, modifier = Modifier.padding(top = 14.dp, bottom = 6.dp))

        "p" -> Text(inlineMarkdown(t), fontSize = 16.sp, color = Palette.ink, fontFamily = Song,
                    lineHeight = 27.sp, modifier = Modifier.fillMaxWidth().padding(vertical = 5.dp))

        "li" -> Row(Modifier.fillMaxWidth()
                        .padding(start = ((b.level ?: 0) * 16).dp, top = 3.dp, bottom = 3.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.padding(top = 9.dp).size(5.dp).background(Palette.amberD, CircleShape))
            Text(inlineMarkdown(t), fontSize = 16.sp, color = Palette.ink, fontFamily = Song, lineHeight = 26.sp)
        }

        "ol" -> Row(Modifier.fillMaxWidth().padding(vertical = 3.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("${b.num ?: 1}.", fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                 color = Palette.amberD, fontFamily = Song)
            Text(inlineMarkdown(t), fontSize = 16.sp, color = Palette.ink, fontFamily = Song, lineHeight = 26.sp)
        }

        "quote" -> Row(Modifier.fillMaxWidth().padding(vertical = 5.dp)) {
            Box(Modifier.width(3.dp).heightIn(min = 20.dp).background(Palette.edge, CircleShape))
            Text(inlineMarkdown(t), fontSize = 15.sp, color = Palette.ink2, fontFamily = Song,
                 lineHeight = 25.sp, modifier = Modifier.padding(start = 12.dp, top = 8.dp, bottom = 8.dp))
        }

        "code" -> Box(Modifier.fillMaxWidth().padding(vertical = 6.dp)
                          .background(Palette.scripture, RoundedCornerShape(R8.small.dp))
                          .horizontalScroll(rememberScrollState()).padding(12.dp)) {
            Text(t, fontSize = 13.sp, fontFamily = FontFamily.Monospace, color = Palette.ink)
        }

        "table" -> MethodTable(b.head.orEmpty(), b.rows.orEmpty())

        "hr" -> HorizontalDivider(Modifier.padding(vertical = 14.dp), color = Palette.edge)
    }
}

/** 文档里的表格。窄屏放不下就横向滚，不硬挤成竖条（和 iOS 的 MethodTable 一样）。 */
@Composable
private fun MethodTable(head: List<String>, rows: List<List<String>>) {
    Box(Modifier.padding(vertical = 8.dp).horizontalScroll(rememberScrollState())) {
        Column(Modifier.background(Parch.surface, RoundedCornerShape(R8.small.dp))) {
            TableRow(head, bold = true)
            rows.forEachIndexed { i, r ->
                HorizontalDivider(color = Palette.edge)
                TableRow(r, bold = false, tint = i % 2 == 0)
            }
        }
    }
}

@Composable
private fun TableRow(cells: List<String>, bold: Boolean, tint: Boolean = false) {
    Row(Modifier.background(if (tint) Palette.ground.copy(alpha = 0.4f) else androidx.compose.ui.graphics.Color.Transparent),
        verticalAlignment = Alignment.Top) {
        cells.forEachIndexed { i, c ->
            if (i > 0) Box(Modifier.width(1.dp).height(48.dp).background(Palette.edge))
            Text(inlineMarkdown(c), fontSize = 12.sp,
                 fontWeight = if (bold) FontWeight.SemiBold else FontWeight.Normal,
                 color = if (bold) Palette.ink else Palette.ink2,
                 fontFamily = Song, lineHeight = 18.sp,
                 modifier = Modifier.width(168.dp).padding(horizontal = 10.dp, vertical = 9.dp))
        }
    }
}
