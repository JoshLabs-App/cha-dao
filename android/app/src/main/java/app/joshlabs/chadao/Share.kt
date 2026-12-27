package app.joshlabs.chadao

import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color as AColor
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.provider.MediaStore
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.Image
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import androidx.core.content.res.ResourcesCompat
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

// MARK: - 分享本章（对齐网页 scripts/share.js，2026-11-22）
//
// ① 发给组长 / 同工：四档短链 cd.askbible.me/s/<书><章>[/live|/split|/app]，含带领提示和参考思路。
// ② 发给小组成员：预备问题长图。**只读白名单字段**：title / passage / 朗读环节 readingMode /
//    structure[].verses / 题目 text + textualBasis。**严禁**碰 expectedAnswer、leaderNote、bigIdea、
//    objectives、structure.summary、level、core。
// 长图固定暖羊皮纸浅底，不跟随深色模式（发微信群要可读）。逻辑宽 540 × 2 = 1080px。

private const val SITE_ORIGIN = "https://cd.askbible.me"

private enum class ShareVariant(val label: String, val suffix: String, val hint: String) {
    Main("讲义", "", "打开即看完整讲义，不暴露多余参数"),
    Live("现场", "/live", "聚会现场大字收答案版，方便手机带组"),
    Split("并排", "/split", "经文与讲义左右并排，适合电脑和平板备课"),
    App("App", "/app", "网页版 App 沉浸阅读，支持划重点与收藏"),
}

data class ShareQuestion(val kind: String, val basis: String, val text: String)

data class ShareData(
    val bookId: String, val bookName: String, val chapter: Int, val unit: String,
    val title: String, val passageLabel: String, val readMinutes: Int, val segments: String,
    val questions: List<ShareQuestion>,
) {
    /** 二维码目标：书卷码全大写（和网页一致） */
    val qrUrl: String get() = "https://askbible.me/read/${bookId.uppercase()}/$chapter"
    val fileName: String get() = "查到-$bookName$chapter$unit-预备问题.png"

    fun plainText(): String = buildString {
        appendLine("查到 · 小组查经预备")
        appendLine("$bookName $chapter $unit｜$title")
        appendLine("聚会前请先通读 $passageLabel（约 $readMinutes 分钟），带着下面 ${questions.size} 个问题预备：")
        if (segments.isNotEmpty()) appendLine("分段读经建议：$segments")
        appendLine()
        questions.forEachIndexed { i, q ->
            appendLine("${i + 1}. [${if (q.basis.isNotEmpty()) "${q.kind} · ${q.basis}" else q.kind}]")
            appendLine(q.text)
            appendLine()
        }
        appendLine("$bookName $chapter $unit 小组预备 · 共 ${questions.size} 题（无剧透版）")
        append("在线读经：$qrUrl")
    }

    companion object {
        private val kindLabel = mapOf("观察" to "观察", "解释" to "解释", "神学综合" to "综合", "应用" to "应用")
        private fun dash(s: String) = s.replace(Regex("""(\d+)\s*[-–—]\s*(\d+)"""), "$1–$2")
        private fun clean(s: String?) = (s ?: "").replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), "\n")
            .replace(Regex("<[^>]+>"), "").trim()

        /** 白名单提取。取不到课返回 null。 */
        fun from(book: BookInfo, chapter: Int, lessons: List<Lesson>): ShareData? {
            val l = lessons.firstOrNull() ?: return null
            val unit = if (book.id.equals("PSA", true)) "篇" else "章"
            val p = l.passage
            val sameCh = p.start.chapter == p.end.chapter
            val range = if (sameCh) "${p.start.chapter}:${p.start.verse}–${p.end.verse}"
                        else "${p.start.chapter}:${p.start.verse}–${p.end.chapter}:${p.end.verse}"
            val verseCount = if (sameCh) maxOf(1, p.end.verse - p.start.verse + 1) else 30
            val qs = l.flow.flatMap { st ->
                val label = kindLabel[st.kind] ?: return@flatMap emptyList()
                st.questions.orEmpty().filter { it.text.isNotBlank() }.map {
                    ShareQuestion(label, it.textualBasis?.let { b -> dash(clean(b)) } ?: "", dash(clean(it.text)))
                }
            }
            return ShareData(
                book.id, book.name, chapter, unit,
                clean(l.title).ifEmpty { "${book.name} 第 $chapter $unit" },
                "${book.name} $range", maxOf(2, minOf(20, Math.round(verseCount / 8f))),
                segments(l), qs,
            )
        }

        private fun segments(l: Lesson): String {
            for (st in l.flow) {
                if (st.kind != "朗读") continue
                val rm = clean(st.readingMode)
                val m = Regex("""[：:]\s*([0-9][^（(]*)$""").find(rm) ?: continue
                if (!m.groupValues[1].contains('/')) continue
                val parts = m.groupValues[1].split('/').map { dash(it.trim()) }.filter { it.isNotEmpty() }
                if (parts.size >= 2) return parts.joinToString(" / ")
            }
            val st = l.structure.orEmpty()
            if (st.size in 2..6) {
                val segs = st.mapNotNull { s -> s.verses.trim().takeIf { it.isNotEmpty() }?.replace(Regex("^\\d+:"), "")?.let(::dash) }
                if (segs.size >= 2) return segs.joinToString(" / ")
            }
            return ""
        }
    }
}

// MARK: - 长图渲染

object ShareCard {
    private const val W = 540f
    private const val PAD = 24f
    internal const val MAX_AREA = 16_000_000.0
    internal const val MAX_HEIGHT = 8000

    /** 输出倍率：目标 2x（1080px 宽）；总像素 > 16MP 或高度 > 8000px 时同步下调，避免超出 GPU 8192px 纹理上限。 */
    internal fun outputScale(logicalH: Float): Float {
        if (logicalH <= 0f) return 2f
        val byArea = Math.sqrt(MAX_AREA / (W * logicalH))
        val byHeight = MAX_HEIGHT.toDouble() / logicalH
        val raw = minOf(2.0, byArea, byHeight)
        var dpr = (Math.floor(raw * 100.0) / 100.0).toFloat()
        if (dpr < 0.5f && Math.round(logicalH * 0.5f) <= MAX_HEIGHT) dpr = 0.5f
        if (Math.round(logicalH * dpr) > MAX_HEIGHT) dpr = ((MAX_HEIGHT - 0.5) / logicalH).toFloat()
        return maxOf(0.1f, dpr)
    }

    private fun paint(ctx: Context, size: Float, color: Int, weight: Int = 400, serif: Boolean = false): TextPaint =
        TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = size; this.color = color
            typeface = if (serif) ResourcesCompat.getFont(ctx, R.font.noto_serif_sc)
                       else Typeface.create(Typeface.SANS_SERIF, if (weight >= 600) Typeface.BOLD else Typeface.NORMAL)
            if (weight >= 600 && !serif) isFakeBoldText = false
        }

    private fun layout(text: String, p: TextPaint, w: Float, lh: Float = 0f): StaticLayout =
        StaticLayout.Builder.obtain(text, 0, text.length, p, w.toInt())
            .setBreakStrategy(android.text.Layout.BREAK_STRATEGY_HIGH_QUALITY)
            .setHyphenationFrequency(android.text.Layout.HYPHENATION_FREQUENCY_NONE)
            .setLineSpacing(if (lh > 0) lh - p.fontMetrics.let { it.descent - it.ascent } else 0f, 1f)
            .setIncludePad(false).build()

    private fun StaticLayout.drawAt(c: Canvas, x: Float, y: Float) { c.save(); c.translate(x, y); draw(c); c.restore() }

    fun render(ctx: Context, d: ShareData): Bitmap {
        val innerW = W - PAD * 2
        val numW = 30f
        val qW = innerW - numW

        val eyebrow = paint(ctx, 15.5f, 0xFF7A7060.toInt())
        val eyebrowR = paint(ctx, 16f, 0xFFA24B2A.toInt(), 600)
        val title = paint(ctx, 37f, 0xFF1E1A15.toInt(), 700, serif = true)
        val introP = paint(ctx, 18f, 0xFF2A241C.toInt(), 600)
        val segP = paint(ctx, 15.5f, 0xFF6D6455.toInt())
        val metaP = paint(ctx, 16f, 0xFFA24B2A.toInt(), 600)
        val bodyP = paint(ctx, 21f, 0xFF221E18.toInt())
        val numP = paint(ctx, 16f, 0xFFA24B2A.toInt(), 700)

        var y = 26f
        val eyebrowY = y; y += 24 + 12
        val titleL = layout(d.title, title, innerW, 47f); val titleY = y; y += titleL.height + 16

        val barW = 4f; val cPadX = 16f
        val cTextW = innerW - barW - cPadX * 2
        val intro = "聚会前请先通读 ${d.passageLabel}（约 ${d.readMinutes} 分钟），带着下面 ${d.questions.size} 个问题预备："
        val introL = layout(intro, introP, cTextW, 27f)
        val segL = if (d.segments.isNotEmpty()) layout("分段读经建议：${d.segments}", segP, cTextW, 22.5f) else null
        val calloutY = y
        val calloutH = 14 + introL.height + (segL?.let { 6 + it.height } ?: 0) + 14
        y += calloutH + 22

        class Blk(val meta: StaticLayout, val body: StaticLayout, val y: Float, val divY: Float?)
        val blks = d.questions.mapIndexed { i, q ->
            val m = layout(if (q.basis.isNotEmpty()) "${q.kind} · ${q.basis}" else q.kind, metaP, qW, 22.5f)
            val b = layout(q.text, bodyP, qW, 32.76f)
            val by = y; y += m.height + 6 + b.height
            var dy: Float? = null
            if (i < d.questions.size - 1) { y += 16; dy = y; y += 16 }
            Blk(m, b, by, dy)
        }

        y += 22; val footDivY = y; y += 18; val footY = y
        val qrSize = 68f; val qrPad = 8f
        val q1 = "扫码直达读经"; val q2 = "askbible.me · ${d.bookName} ${d.chapter}"
        val p1 = paint(ctx, 14f, 0xFF241F18.toInt(), 600); val p2 = paint(ctx, 12.5f, 0xFF6F6657.toInt())
        val qrTextW = Math.ceil(maxOf(p1.measureText(q1), p2.measureText(q2)).toDouble()).toFloat()
        val qrCardW = qrPad + qrTextW + 9 + qrSize + qrPad
        val qrCardH = qrSize + qrPad * 2
        val leftMax = maxOf(200f, innerW - qrCardW - 12)
        val sub = "${d.bookName} ${d.chapter} ${d.unit}小组预备 · 无剧透版"
        val subP = paint(ctx, 13.5f, 0xFF7A7060.toInt())
        for (s in listOf(13.5f, 13f, 12.5f, 12f, 11.5f, 11f)) { subP.textSize = s; if (subP.measureText(sub) <= leftMax) break }
        val leftH = 28f + 6 + 19
        val footH = maxOf(qrCardH, leftH)
        val logicalH = Math.ceil((footY + footH + 24).toDouble()).toFloat()

        val dpr = outputScale(logicalH)
        val outW = maxOf(1, Math.round(W * dpr))
        val outH = minOf(MAX_HEIGHT, maxOf(1, Math.round(logicalH * dpr)))
        val bmp = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp); c.scale(dpr, dpr)

        val bg = Paint().apply {
            shader = LinearGradient(0f, 0f, 0f, logicalH,
                intArrayOf(0xFFFBF5E8.toInt(), 0xFFF8F0DF.toInt(), 0xFFF5ECD9.toInt()), floatArrayOf(0f, .5f, 1f), Shader.TileMode.CLAMP)
        }
        c.drawRect(0f, 0f, W, logicalH, bg)

        c.drawText("查到 · 小组查经预备", PAD, eyebrowY - eyebrow.fontMetrics.ascent, eyebrow)
        eyebrowR.textAlign = Paint.Align.RIGHT
        c.drawText(d.passageLabel, W - PAD, eyebrowY - eyebrowR.fontMetrics.ascent, eyebrowR)
        titleL.drawAt(c, PAD, titleY)

        val fill = Paint(Paint.ANTI_ALIAS_FLAG)
        fill.color = 0xFFEFE4CC.toInt()
        c.drawRoundRect(RectF(PAD, calloutY, PAD + innerW, calloutY + calloutH), 6f, 6f, fill)
        fill.color = 0xFFD49228.toInt()
        c.drawRect(PAD, calloutY, PAD + barW, calloutY + calloutH, fill)
        val cx = PAD + barW + cPadX; var cy = calloutY + 14
        introL.drawAt(c, cx, cy); cy += introL.height + 6
        segL?.drawAt(c, cx, cy)

        val qx = PAD + numW
        val line = Paint().apply { color = 0xFFE5DAC3.toInt() }
        for ((i, b) in blks.withIndex()) {
            c.drawText((i + 1).toString(), PAD, b.y - numP.fontMetrics.ascent, numP)
            b.meta.drawAt(c, qx, b.y)
            b.body.drawAt(c, qx, b.y + b.meta.height + 6)
            b.divY?.let { c.drawRect(PAD, it, PAD + innerW, it + 1, line) }
        }

        line.color = 0xFFDCCFB6.toInt()
        c.drawRect(PAD, footDivY, PAD + innerW, footDivY + 1, line)
        val brandY = footY + maxOf(0f, Math.floor(((footH - leftH) / 2).toDouble()).toFloat())
        val brand = paint(ctx, 21f, 0xFF221D16.toInt(), 700, serif = true)
        c.drawText("查到", PAD, brandY - brand.fontMetrics.ascent, brand)
        val tag = paint(ctx, 14.5f, 0xFF6D6455.toInt())
        c.drawText(" · 让每个人都能看懂圣经", PAD + brand.measureText("查到") + 2, brandY + 4.5f - tag.fontMetrics.ascent, tag)
        c.drawText(sub, PAD, brandY + 32 - subP.fontMetrics.ascent, subP)

        val qcx = W - PAD - qrCardW
        val qcy = footY + maxOf(0f, Math.floor(((footH - qrCardH) / 2).toDouble()).toFloat())
        fill.color = 0xFFFCF9F1.toInt()
        c.drawRoundRect(RectF(qcx, qcy, qcx + qrCardW, qcy + qrCardH), 10f, 10f, fill)
        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1f; color = 0xFFDFD2B8.toInt() }
        c.drawRoundRect(RectF(qcx, qcy, qcx + qrCardW, qcy + qrCardH), 10f, 10f, stroke)
        val qrX = qcx + qrCardW - qrPad - qrSize; val qrY = qcy + qrPad
        p1.textAlign = Paint.Align.RIGHT; p2.textAlign = Paint.Align.RIGHT
        c.drawText(q1, qrX - 9, qcy + Math.floor((qrCardH / 2).toDouble()).toFloat() - 17 - p1.fontMetrics.ascent, p1)
        c.drawText(q2, qrX - 9, qcy + Math.floor((qrCardH / 2).toDouble()).toFloat() + 4 - p2.fontMetrics.ascent, p2)

        // 离线二维码：zxing 只出点阵，自己按整数格对齐画（2 格安静区）
        val m = QRCodeWriter().encode(d.qrUrl, BarcodeFormat.QR_CODE, 0, 0,
            mapOf(EncodeHintType.MARGIN to 0, EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M))
        val quiet = 2; val total = m.width + quiet * 2; val cell = qrSize / total
        fill.color = AColor.WHITE
        c.drawRect(qrX, qrY, qrX + qrSize, qrY + qrSize, fill)
        fill.color = 0xFF1E1A15.toInt()
        for (r in 0 until m.height) for (col in 0 until m.width) if (m[col, r]) {
            c.drawRect(qrX + (col + quiet) * cell, qrY + (r + quiet) * cell,
                       qrX + (col + quiet + 1) * cell + .05f, qrY + (r + quiet + 1) * cell + .05f, fill)
        }
        return bmp
    }

    /** 存进系统相册 Pictures/查到（Android 10+ 不需要存储权限；更低版本走私有目录失败时提示） */
    fun saveToGallery(ctx: Context, bmp: Bitmap, name: String): Boolean = runCatching {
        val cv = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, name)
            put(MediaStore.Images.Media.MIME_TYPE, "image/png")
            if (Build.VERSION.SDK_INT >= 29) put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/查到")
        }
        val uri = ctx.contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, cv) ?: return false
        ctx.contentResolver.openOutputStream(uri)?.use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
        true
    }.getOrDefault(false)

    fun shareFile(ctx: Context, bmp: Bitmap, name: String): android.net.Uri {
        val dir = File(ctx.cacheDir, "share").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val f = File(dir, name)
        f.outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
        return FileProvider.getUriForFile(ctx, "${ctx.packageName}.fileprovider", f)
    }
}

// MARK: - 分享面板

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ShareSheet(book: BookInfo, chapter: Int, onDismiss: () -> Unit) {
    val ctx = LocalContext.current
    val store = LocalStore.current
    val data = remember(book.id, chapter) { ShareData.from(book, chapter, store.lessons(book, chapter)) }
    var variant by remember { mutableStateOf(ShareVariant.Main) }
    var bmp by remember { mutableStateOf<Bitmap?>(null) }
    var failed by remember { mutableStateOf(false) }
    val unit = if (book.id.equals("PSA", true)) "篇" else "章"
    val slug = book.id.lowercase()

    LaunchedEffect(data) {
        if (data == null) return@LaunchedEffect
        bmp = withContext(Dispatchers.Default) { runCatching { ShareCard.render(ctx, data) }.getOrNull() }
        failed = bmp == null
    }
    fun toast(s: String) = Toast.makeText(ctx, s, Toast.LENGTH_SHORT).show()
    fun copy(label: String, text: String) {
        (ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText(label, text))
    }

    ModalBottomSheet(onDismissRequest = onDismiss, containerColor = Palette.ground, contentColor = Palette.ink) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding()
                   .padding(horizontal = 18.dp).padding(bottom = 16.dp)) {
            Text(tr("分享 · {0} {1} {2}", book.name, chapter, unit), fontSize = 20.sp,
                 fontWeight = FontWeight.Bold, fontFamily = Ming, color = Palette.ink)
            Spacer(Modifier.height(14.dp))

            // ① 组长
            Text(tr("① 发给组长 / 同工"), fontWeight = FontWeight.Bold, fontSize = 15.sp, color = Palette.ink)
            Text(tr("含带领提示与参考思路"), fontSize = 13.sp, color = Palette.ink2)
            Spacer(Modifier.height(8.dp))
            Row(Modifier.clip(RoundedCornerShape(10.dp)).background(Palette.edge).padding(3.dp)) {
                for (v in ShareVariant.entries) {
                    val on = v == variant
                    Text(tr(v.label), fontSize = 13.sp, fontWeight = if (on) FontWeight.Bold else FontWeight.Medium,
                         color = if (on) Palette.clayD else Palette.ink2,
                         modifier = Modifier.clip(RoundedCornerShape(7.dp))
                             .background(if (on) Palette.card else Color0)
                             .clickable { variant = v }.padding(horizontal = 14.dp, vertical = 6.dp))
                }
            }
            Spacer(Modifier.height(8.dp))
            val full = "$SITE_ORIGIN/s/$slug$chapter${variant.suffix}"
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(13.dp)).background(Palette.card).padding(8.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Text(full.removePrefix("https://"), Modifier.weight(1f), fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                     maxLines = 1, color = Palette.ink)
                Button({ copy("查到", full); toast(tr("已复制短网址")) },
                       colors = ButtonDefaults.buttonColors(containerColor = Palette.ink, contentColor = Palette.ground),
                       contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp)) { Text(tr("复制短网址"), fontSize = 13.sp) }
            }
            Row(Modifier.fillMaxWidth().padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(tr(variant.hint), Modifier.weight(1f), fontSize = 12.5.sp, color = Palette.ink2)
                TextButton({
                    ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_SUBJECT, "${book.name} $chapter $unit")
                        putExtra(Intent.EXTRA_TEXT, "${book.name} $chapter $unit 查经（含带领提示与参考思路）\n$full")
                    }, null))
                }) { Text(tr("系统转发"), color = Palette.clayD, fontWeight = FontWeight.SemiBold) }
            }

            HorizontalDivider(Modifier.padding(vertical = 14.dp), color = Palette.edge)

            // ② 组员
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(tr("② 发给小组成员"), fontWeight = FontWeight.Bold, fontSize = 15.sp, color = Palette.ink)
                    Text(tr("预备问题图"), fontSize = 13.sp, color = Palette.ink2)
                }
                if (data != null) Text(tr("共 {0} 题 · 无剧透", data.questions.size), fontSize = 12.5.sp,
                                       fontWeight = FontWeight.SemiBold, color = Palette.clayD,
                                       modifier = Modifier.clip(RoundedCornerShape(99.dp)).background(Palette.clayBg)
                                           .padding(horizontal = 10.dp, vertical = 4.dp))
            }
            Spacer(Modifier.height(8.dp))
            Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Palette.edge).padding(14.dp)
                    .heightIn(min = 200.dp, max = 380.dp), contentAlignment = Alignment.TopCenter) {
                when {
                    data == null -> Text(tr("这一章还没有查经，暂时没有预备问题图"), color = Palette.ink2, fontSize = 14.sp)
                    failed -> Text(tr("预备问题图生成失败，可先「复制文字」"), color = Palette.clayD, fontSize = 14.sp)
                    bmp == null -> Row(verticalAlignment = Alignment.CenterVertically) {
                        CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Palette.clayD)
                        Spacer(Modifier.width(8.dp)); Text(tr("正在生成高清预备问题图…"), color = Palette.ink2, fontSize = 14.sp)
                    }
                    else -> Box(Modifier.verticalScroll(rememberScrollState())) {
                        Image(bmp!!.asImageBitmap(), null, Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)),
                              contentScale = ContentScale.FillWidth)
                    }
                }
            }
            Text(tr("已自动隐藏参考思路与带领提示 · 图片固定浅色，方便发微信群"), Modifier.fillMaxWidth().padding(top = 8.dp),
                 fontSize = 12.5.sp, color = Palette.ink2)

            Spacer(Modifier.height(12.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton({ data?.let { copy("查到", it.plainText()); toast(tr("已复制文字")) } },
                               Modifier.weight(1f), enabled = data != null, contentPadding = PaddingValues(horizontal = 4.dp)) {
                    Text(tr("复制文字"), fontSize = 14.sp, maxLines = 1)
                }
                OutlinedButton({
                    val ok = ShareCard.saveToGallery(ctx, bmp!!, data!!.fileName)
                    toast(if (ok) tr("已保存到相册「查到」") else tr("保存失败"))
                }, Modifier.weight(1f), enabled = bmp != null, contentPadding = PaddingValues(horizontal = 4.dp)) {
                    Text(tr("保存图片"), fontSize = 14.sp, maxLines = 1)
                }
                Button({
                    runCatching {
                        val uri = ShareCard.shareFile(ctx, bmp!!, data!!.fileName)
                        ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                            type = "image/png"; putExtra(Intent.EXTRA_STREAM, uri)
                            clipData = ClipData.newRawUri("", uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }, null))
                    }.onFailure { toast(tr("分享失败")) }
                }, Modifier.weight(1.3f), enabled = bmp != null, contentPadding = PaddingValues(horizontal = 4.dp),
                       colors = ButtonDefaults.buttonColors(containerColor = Palette.clayD, contentColor = Palette.onClay)) {
                    Icon(Icons.Filled.Share, null, Modifier.size(16.dp)); Spacer(Modifier.width(4.dp))
                    Text(tr("分享图片"), fontSize = 14.sp, maxLines = 1)
                }
            }
        }
    }
}

private val Color0 = androidx.compose.ui.graphics.Color.Transparent
