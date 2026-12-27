package app.joshlabs.chadao

import androidx.compose.foundation.background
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// MARK: - 重点 / 领受 两个列表页

@Composable
fun HighlightsScreen() {
    val store = LocalStore.current
    val user = LocalUser.current
    val nav = LocalNav.current
    Column(Modifier.fillMaxSize()) {
        Bar(tr("重点"))
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(Gap.card.dp),
                   verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {
            if (user.markedVerses.isEmpty() && user.markedQuestions.isEmpty()) item {
                Text(tr("还没有画重点。经文上双击、或点右上角那支笔。"),
                     fontSize = 15.sp, color = Palette.ink2, fontFamily = Song)
            }
            items(user.markedVerses.size) { i ->
                val m = user.markedVerses[i]
                val b = store.book(m.key.book)
                Row(Modifier.card().clickable {
                    b?.let { nav.push(Screen.Chapter(it, m.key.chapter, verse = m.key.verse)) }
                }, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Box(Modifier.width(4.dp).height(38.dp)
                            .background(runCatching { Pen.valueOf(m.color) }.getOrDefault(Pen.yellow).dot,
                                        RoundedCornerShape(2.dp)))
                    Column {
                        Text("${tr(b?.name.orEmpty())} ${m.key.chapter}:${m.key.verse}",
                             fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Palette.clayD)
                        Text(store.verseText(m.key), fontSize = 15.sp, color = Palette.ink,
                             fontFamily = Song, maxLines = 3)
                    }
                }
            }
            items(user.markedQuestions.size) { i ->
                val c = user.markedQuestions[i]
                val b = store.book(c.bookId)
                Column(Modifier.card().clickable {
                    b?.let { nav.push(Screen.Chapter(it, c.chapter, study = true)) }
                }) {
                    Text(tr("{0} {1} · {2} 第 {3} 题", tr(c.bookName), c.chapter, tr(c.stepKind), c.key.number),
                         fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Palette.clayD)
                    Text(c.text, fontSize = 15.sp, color = Palette.ink, fontFamily = Song, maxLines = 3)
                }
            }
        }
    }
}

@Composable
fun InsightsScreen() {
    val store = LocalStore.current
    val user = LocalUser.current
    val nav = LocalNav.current
    val all = user.insightList
    Column(Modifier.fillMaxSize()) {
        Bar(tr("领受"))
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(Gap.card.dp),
                   verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {
            if (all.isEmpty()) item {
                Text(tr("还没有领受。查完一章，页面最下面有两问：这段怎样指向基督、此刻圣灵光照了什么。"),
                     fontSize = 15.sp, color = Palette.ink2, fontFamily = Song)
            }
            items(all.size) { i ->
                val it0 = all[i]
                val b = store.book(it0.bookId)
                Column(Modifier.card().clickable {
                    b?.let { bk -> nav.push(Screen.Chapter(bk, it0.chapter, study = true)) }
                }, verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text("${tr(it0.bookName)} ${it0.chapter} · " +
                             if (it0.kind == "christ") tr("这段怎样指向基督") else tr("此刻圣灵光照了什么"),
                             fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Palette.clayD)
                        Spacer(Modifier.weight(1f))
                        if (it0.keep) Icon(Icons.Filled.Favorite, null, Modifier.size(12.dp), tint = Palette.amberD)
                    }
                    Text(it0.text, fontSize = 16.sp, color = Palette.ink, fontFamily = Song, lineHeight = 24.sp)
                }
            }
        }
    }
}
