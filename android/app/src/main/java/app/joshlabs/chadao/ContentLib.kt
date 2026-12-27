package app.joshlabs.chadao

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch

// MARK: - 内容库（对应 iOS 的 ContentLibraryView）
//
// 两种包都能用这一页：
// - 连线包装的时候 assets 里只有《使用指南》，正文和课程在这儿下载；
// - 完整包已经带着内容，但**内容有修改时**也在这儿点一下「更新」——下载的会盖过打进去的那份，
//   所以不用等新 APK（Josh 2026-09-23 问的就是这个）。

@Composable
fun ContentLibraryScreen() {
    val content = LocalContentLib.current
    val store = LocalStore.current
    val prefs = LocalPrefs.current
    val scope = rememberCoroutineScope()
    var index by remember {
        mutableStateOf(prefs.getString("packIndexURL", null) ?: Content.DEFAULT_INDEX)
    }
    var editing by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) { if (content.available.isEmpty()) content.refresh(index) }

    Column(Modifier.fillMaxSize()) {
        Bar(tr("内容库"))
        Column(Modifier.verticalScroll(rememberScrollState())
                   .padding(horizontal = Gap.card.dp).padding(bottom = 110.dp),
               verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {

            Text(tr("「查到」本身只是研读工具。内容从下面的清单下载，装好之后离线可用，") +
                 tr("也可以随时删掉或换成别人给的地址。"),
                 fontSize = 13.sp, color = Palette.ink2, fontFamily = Song, lineHeight = 20.sp)

            content.error?.let {
                Text(it, fontSize = 13.sp, color = Palette.clayD, fontFamily = Song)
            }

            for (p in content.available) PackRow(p)

            if (content.available.isEmpty()) {
                Text(tr("清单还没取到"), fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
            }

            // 清单地址：默认是我们自己的桶，也可以填别人给的
            Column(Modifier.card(pad = 12), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(tr("清单地址"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                         color = Palette.ink2, fontFamily = Song)
                    Spacer(Modifier.weight(1f))
                    Text(if (editing) tr("收起") else tr("修改"), fontSize = 13.sp, color = Palette.amberD,
                         fontFamily = Song, modifier = Modifier.clickable { editing = !editing })
                }
                if (editing) {
                    OutlinedTextField(
                        value = index, onValueChange = { index = it },
                        singleLine = true, modifier = Modifier.fillMaxWidth(),
                        textStyle = androidx.compose.ui.text.TextStyle(fontSize = 13.sp),
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(tr("用这个地址"), fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                             color = Palette.onClay, fontFamily = Song,
                             modifier = Modifier
                                 .background(Palette.clay, RoundedCornerShape(50))
                                 .clickable {
                                     prefs.edit().putString("packIndexURL", index).apply()
                                     scope.launch { content.refresh(index) }
                                     editing = false
                                 }
                                 .padding(horizontal = 14.dp, vertical = 8.dp))
                        Text(tr("恢复默认"), fontSize = 14.sp, color = Palette.ink2, fontFamily = Song,
                             modifier = Modifier.clickable {
                                 index = Content.DEFAULT_INDEX
                                 prefs.edit().remove("packIndexURL").apply()
                                 scope.launch { content.refresh(index) }
                             }.padding(vertical = 8.dp))
                    }
                } else {
                    Text(index, fontSize = 12.sp, color = Palette.ink2, fontFamily = Song)
                }
            }
        }
    }
}

@Composable
private fun PackRow(p: PackInfo) {
    val content = LocalContentLib.current
    val store = LocalStore.current
    val scope = rememberCoroutineScope()
    val on = content.isInstalled(p)
    val stale = content.needsUpdate(p)

    Row(Modifier.card(pad = 12), verticalAlignment = Alignment.Top,
        horizontalArrangement = Arrangement.spacedBy(Gap.row.dp)) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(p.name, fontSize = 16.sp, fontWeight = FontWeight.SemiBold,
                     color = Palette.ink, fontFamily = Ming)
                // 内容改过了：同一个包重装一次就是最新的（装过的会被覆盖）
                if (stale) Text(tr("有更新"), fontSize = 11.sp, fontWeight = FontWeight.SemiBold,
                                color = Palette.onClay, fontFamily = Song,
                                modifier = Modifier
                                    .background(Palette.amberD, RoundedCornerShape(50))
                                    .padding(horizontal = 6.dp, vertical = 2.dp))
            }
            Text(p.detail, fontSize = 13.sp, color = Palette.ink2, fontFamily = Song)
            Text(tr("{0} 个文件 · {1} MB", p.files, p.bytes / 1024 / 1024),
                 fontSize = 12.sp, color = Palette.ink2, fontFamily = Song)
        }
        when {
            content.busy == p.id -> CircularProgressIndicator(
                Modifier.size(22.dp), color = Palette.clayD, strokeWidth = 2.dp)

            stale -> Pill(tr("更新"), Palette.onClay, Palette.clay) {
                scope.launch { if (content.install(p)) store.reload() }
            }

            on -> Pill(tr("删掉"), Palette.ink2, Palette.edge.copy(alpha = 0.3f)) {
                scope.launch { content.remove(p); store.reload() }
            }

            else -> Pill(tr("下载"), Palette.onClay, Palette.clay) {
                scope.launch { if (content.install(p)) store.reload() }
            }
        }
    }
}

@Composable
private fun Pill(text: String, fg: androidx.compose.ui.graphics.Color,
                 bg: androidx.compose.ui.graphics.Color, onClick: () -> Unit) {
    Text(text, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = fg, fontFamily = Song,
         modifier = Modifier.background(bg, RoundedCornerShape(50)).clickable(onClick = onClick)
             .padding(horizontal = 14.dp, vertical = 8.dp))
}
