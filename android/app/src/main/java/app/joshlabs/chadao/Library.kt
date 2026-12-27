package app.joshlabs.chadao

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

// MARK: - 搜索

private sealed interface Hit
private data class VerseHit(val key: VerseKey, val bookName: String, val text: String) : Hit
private data class QuestionHit(val book: BookInfo, val chapter: Int, val kind: String, val text: String) : Hit

@Composable
fun SearchScreen() {
    val store = LocalStore.current
    val nav = LocalNav.current
    var query by rememberSaveable { mutableStateOf("") }
    var scope by rememberSaveable { mutableIntStateOf(0) }
    val focus = remember { FocusRequester() }
    val fm = LocalFocusManager.current
    val q = query.trim()
    val hits = remember(q, scope) { if (q.isEmpty()) emptyList() else if (scope == 0) verseHits(store, q) else questionHits(store, q) }
    LaunchedEffect(Unit) { focus.requestFocus() }

    Column(Modifier.fillMaxSize().systemBarsPadding().imePadding()) {
        Bar(tr("搜索"))
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(Modifier.fillMaxWidth().background(Parch.surface, RoundedCornerShape(12.dp)).border(1.dp, Parch.border, RoundedCornerShape(12.dp))
                .padding(horizontal = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Search, null, tint = Parch.muted)
                TextField(query, { query = it }, Modifier.weight(1f).focusRequester(focus), placeholder = { Text(tr("搜经文或查经题目")) }, singleLine = true,
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search), keyboardActions = KeyboardActions { fm.clearFocus() },
                    colors = TextFieldDefaults.colors(focusedContainerColor = Color.Transparent, unfocusedContainerColor = Color.Transparent,
                        focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent))
                if (query.isNotEmpty()) IconButton({ query = "" }) { Icon(Icons.Filled.Cancel, tr("清除"), tint = Parch.muted) }
            }
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                listOf(tr("经文"), tr("查经题目")).forEachIndexed { i, t ->
                    SegmentedButton(scope == i, { scope = i }, SegmentedButtonDefaults.itemShape(i, 2), icon = {},
                        colors = SegmentedButtonDefaults.colors(activeContainerColor = Parch.surfaceSolid, inactiveContainerColor = Color.Transparent)) { Text(t) }
                }
            }
        }
        LazyColumn(contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 30.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (q.isEmpty()) item {
                Text(tr("输入关键词，比如「信心」「亚伯拉罕」"), color = Parch.muted, modifier = Modifier.fillMaxWidth().padding(top = 30.dp).wrapContentWidth())
            } else {
                item { Text(if (scope == 0 && hits.size >= 300) tr("前 300 条") else tr("{0} 条", hits.size), fontSize = 12.sp, color = Parch.muted) }
                items(hits) { h ->
                    when (h) {
                        is VerseHit -> ResultCard("${tr(h.bookName)} ${h.key.chapter}:${h.key.verse}", h.text, q) {
                            store.book(h.key.book)?.let { nav.push(Screen.Chapter(it, h.key.chapter, h.key.verse)) }
                        }
                        is QuestionHit -> ResultCard("${tr(h.book.name)} ${h.chapter} · ${tr(h.kind)}", h.text, q) {
                            nav.push(Screen.Chapter(h.book, h.chapter, study = true))
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ResultCard(title: String, text: String, q: String, onClick: () -> Unit) {
    Column(Modifier.card(12).clickable(onClick = onClick), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(title, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Parch.accent)
        Text(marked(text, q, Parch.accent), fontSize = 17.sp, color = Parch.ink)
    }
}

private fun marked(text: String, q: String, hit: androidx.compose.ui.graphics.Color) = buildAnnotatedString {
    var i = 0
    while (true) {
        val f = text.indexOf(q, i)
        if (f < 0) { append(text.substring(i)); break }
        append(text.substring(i, f))
        withStyle(SpanStyle(background = hit.copy(alpha = 0.25f), fontWeight = FontWeight.SemiBold)) { append(q) }
        i = f + q.length
    }
}

private fun verseHits(store: Store, q: String): List<Hit> {
    val out = mutableListOf<Hit>()
    for (b in store.books) for (c in 1..b.chapters) store.verses(b, c).forEachIndexed { i, v ->
        if (v.contains(q)) { out += VerseHit(VerseKey(b.id, c, i + 1), b.name, v); if (out.size >= 300) return out }
    }
    return out
}

private fun questionHits(store: Store, q: String): List<Hit> {
    val out = mutableListOf<Hit>()
    for (b in store.books) {
        if (!store.hasStudy(b)) continue
        for (c in 1..b.chapters) for (l in store.lessons(b, c)) {
            if (l.passage.start.chapter != c) continue
            for (s in l.flow) for (qu in s.questions.orEmpty())
                if (qu.text.contains(q) || qu.expectedAnswer.orEmpty().contains(q)) out += QuestionHit(b, c, s.kind, qu.text)
        }
    }
    return out
}

// MARK: - 收藏

@Composable
fun FavoritesScreen() {
    val store = LocalStore.current
    val user = LocalUser.current
    val nav = LocalNav.current
    val keys = user.favorites.entries.sortedByDescending { it.value }.map { it.key }
    Column(Modifier.fillMaxSize().systemBarsPadding()) {
        Bar(tr("收藏"))
        LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (keys.isEmpty()) item { Empty(tr("还没有收藏"), tr("在经文上长按，选「收藏」")) }
            items(keys, key = { "${it.book}${it.chapter}:${it.verse}" }) { k ->
                val b = store.book(k.book) ?: return@items
                Row(Modifier.card(12).clickable { nav.push(Screen.Chapter(b, k.chapter, k.verse)) }) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text("${tr(b.name)} ${k.chapter}:${k.verse}", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Parch.accent)
                        Text(store.verseText(k), fontSize = 17.sp, color = Parch.ink)
                    }
                    IconButton({ user.toggleFavorite(k) }) { Icon(Icons.Filled.Star, tr("取消收藏"), tint = Parch.accent) }
                }
            }
        }
    }
}

// MARK: - 笔记

@Composable
fun NotesScreen() {
    val store = LocalStore.current
    val user = LocalUser.current
    val nav = LocalNav.current
    var editing by remember { mutableStateOf<VerseKey?>(null) }
    val notes = user.notes.values.sortedByDescending { it.updated }
    // 日期格式跟着界面语言走（remember 的键带上 Lang.code，切了语言要重建）
    val fmt = remember(Lang.code) {
        if (Lang.isEnglish) SimpleDateFormat("MMM d, yyyy HH:mm", Locale.US)
        else SimpleDateFormat("yyyy年M月d日 HH:mm", Locale.CHINA)
    }
    Column(Modifier.fillMaxSize().systemBarsPadding()) {
        Bar(tr("笔记"))
        LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (notes.isEmpty()) item { Empty(tr("还没有笔记"), tr("在经文上长按，选「写笔记」")) }
            items(notes, key = { "${it.key.book}${it.key.chapter}:${it.key.verse}" }) { n ->
                val b = store.book(n.key.book) ?: return@items
                Column(Modifier.card(12), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Column(Modifier.clickable { nav.push(Screen.Chapter(b, n.key.chapter, n.key.verse)) }, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text("${tr(b.name)} ${n.key.chapter}:${n.key.verse}", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Parch.accent)
                        Text(store.verseText(n.key), fontSize = 13.sp, color = Parch.muted, maxLines = 2)
                    }
                    Text(n.text, fontSize = 17.sp, color = Parch.ink)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(fmt.format(Date(n.updated)), fontSize = 11.sp, color = Parch.muted, modifier = Modifier.weight(1f))
                        TextButton({ editing = n.key }) { Text(tr("编辑"), color = Parch.accent, fontSize = 13.sp) }
                    }
                }
            }
        }
    }
    editing?.let { NoteEditor(it) { editing = null } }
}

@Composable
fun NoteEditor(key: VerseKey, onDismiss: () -> Unit) {
    val store = LocalStore.current
    val user = LocalUser.current
    var text by remember(key) { mutableStateOf(user.notes[key]?.text.orEmpty()) }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = Color(0xFFF5E8D0),
        title = { Text("${tr(store.book(key.book)?.name.orEmpty())} ${key.chapter}:${key.verse}", fontSize = 17.sp, fontWeight = FontWeight.SemiBold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(store.verseText(key), fontSize = 15.sp, color = Parch.muted, modifier = Modifier.card(12))
                OutlinedTextField(text, { text = it }, Modifier.fillMaxWidth().heightIn(min = 140.dp))
            }
        },
        confirmButton = { TextButton({ user.setNote(key, text); onDismiss() }) { Text(tr("保存"), color = Parch.accent) } },
        dismissButton = { TextButton(onDismiss) { Text(tr("取消"), color = Parch.accent) } },
    )
}

@Composable
private fun Empty(title: String, hint: String) {
    Column(Modifier.fillMaxWidth().padding(top = 60.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(title, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = Parch.ink)
        Text(hint, fontSize = 13.sp, color = Parch.muted)
    }
}
