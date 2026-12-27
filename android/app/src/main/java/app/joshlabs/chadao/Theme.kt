package app.joshlabs.chadao

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp

// 配色和 iOS 的 Views.swift（Palette / Parch）一一对应，**浅色深色两套**。
//
// iOS 那边用的是 UIColor 的动态色；Compose 没有等价物，所以这里用「可组合属性」：
// 每个颜色都是 `@Composable get()`，取值时看当前是不是深色模式。
// 代价是这些属性只能在 @Composable 里读 —— 非 @Composable 的地方（比如 Tone）不要存颜色。

private fun dyn(light: Long, dark: Long, isDark: Boolean) = Color(if (isDark) dark else light)

object Palette {
    val ground: Color @Composable @ReadOnlyComposable get() = dyn(0xFFFBF4E4, 0xFF191713, isSystemInDarkTheme())
    val card: Color @Composable @ReadOnlyComposable get() = dyn(0xFFFBF7EF, 0xFF221F19, isSystemInDarkTheme())
    val edge: Color @Composable @ReadOnlyComposable get() = dyn(0xFFEADFC6, 0xFF38322A, isSystemInDarkTheme())
    val ink: Color @Composable @ReadOnlyComposable get() = dyn(0xFF2C2A24, 0xFFF0EADD, isSystemInDarkTheme())
    val ink2: Color @Composable @ReadOnlyComposable get() = dyn(0xFF6B6456, 0xFFB5AC9A, isSystemInDarkTheme())

    val amber: Color @Composable @ReadOnlyComposable get() = dyn(0xFFE0A231, 0xFFE8B855, isSystemInDarkTheme())
    val amberD: Color @Composable @ReadOnlyComposable get() = dyn(0xFFB8801B, 0xFFF0C36A, isSystemInDarkTheme())
    val amberBg: Color @Composable @ReadOnlyComposable get() = dyn(0xFFF8EBD1, 0xFF362B15, isSystemInDarkTheme())

    val clay: Color @Composable @ReadOnlyComposable get() = dyn(0xFFC9603F, 0xFFDB7A5A, isSystemInDarkTheme())
    val clayD: Color @Composable @ReadOnlyComposable get() = dyn(0xFFA94A2C, 0xFFE99578, isSystemInDarkTheme())
    val clayBg: Color @Composable @ReadOnlyComposable get() = dyn(0xFFFAE9E2, 0xFF3A231B, isSystemInDarkTheme())
    /// 赭红实心上的字：浅色下白字，深色下赭红变亮、必须换深字
    val onClay: Color @Composable @ReadOnlyComposable get() = dyn(0xFFFFFFFF, 0xFF241611, isSystemInDarkTheme())

    val leaf: Color @Composable @ReadOnlyComposable get() = dyn(0xFF79B457, 0xFF86C064, isSystemInDarkTheme())
    val leafD: Color @Composable @ReadOnlyComposable get() = dyn(0xFF5C9040, 0xFF9ED27E, isSystemInDarkTheme())
    val leafBg: Color @Composable @ReadOnlyComposable get() = dyn(0xFFECF4E2, 0xFF223020, isSystemInDarkTheme())

    /// 题卡里收录的经文底色
    val scripture: Color @Composable @ReadOnlyComposable get() = dyn(0xFFF5EEDC, 0xFF1F1C17, isSystemInDarkTheme())
    /// 点题目出处跳过来时那几节的临时底色
    val cite: Color @Composable @ReadOnlyComposable get() = dyn(0xFFF3E2BC, 0xFF4A3C1C, isSystemInDarkTheme())
    /// 朗读正在念的那一节
    val speak: Color @Composable @ReadOnlyComposable get() = dyn(0xFFE2EFD4, 0xFF2C3A24, isSystemInDarkTheme())

    /// 深色下把为浅底挑的颜色提亮（书卷分组色铺在墨底上会发闷）
    @Composable @ReadOnlyComposable
    fun lift(hex: Long, amount: Float = 0.42f): Color {
        val c = Color(hex)
        if (!isSystemInDarkTheme()) return c
        return Color(c.red + (1 - c.red) * amount, c.green + (1 - c.green) * amount, c.blue + (1 - c.blue) * amount)
    }
}

object Parch {
    val ink: Color @Composable @ReadOnlyComposable get() = Palette.ink
    val muted: Color @Composable @ReadOnlyComposable get() = Palette.ink2
    val border: Color @Composable @ReadOnlyComposable get() = dyn(0xFFEADFC6, 0xFF3E372E, isSystemInDarkTheme())
    val surface: Color @Composable @ReadOnlyComposable get() = Palette.card
    val surfaceSolid: Color @Composable @ReadOnlyComposable get() = Palette.card
    val accent: Color @Composable @ReadOnlyComposable get() = Palette.amberD
}

/** 圆角只留三档（和 iOS 2026-09-23 定的一致）：小控件 8 / 普通卡片 12 / 大卡片与浮层 16 */
object R8 { const val small = 8; const val card = 12; const val large = 16 }

/** 间距只留六档 */
object Gap { const val hair = 4; const val tight = 8; const val row = 12; const val card = 16; const val section = 24; const val block = 32 }

/** 圣经目录的分组色：只负责「属于哪一组」，层级交给字号字重间距（2026-09-23 定） */
val groupColorHex = mapOf(
    "摩西五经" to 0xFF39648E, "历史书" to 0xFFA55A1E, "诗歌智慧" to 0xFF557A46, "大先知书" to 0xFF855023,
    "小先知书" to 0xFF6E7A49, "四福音" to 0xFFB06A1C, "历史" to 0xFF2A7168, "保罗书信" to 0xFF6A56A8,
    "普通书信" to 0xFF93507F, "预言书" to 0xFF9E3A4C,
)

/**
 * 环节的视觉身份。**不存颜色** —— 颜色是 @Composable 取的，这里只留图标和强调度，
 * 用色在画的地方现取（和 iOS 一样：强调色统一赭红，层级靠结构表达）。
 */
data class Tone(val icon: ImageVector, val emphasis: Float) {
    companion object {
        fun of(kind: String): Tone = when (kind) {
            "开场" -> Tone(Icons.Filled.AutoAwesome, 0.45f)
            "朗读" -> Tone(Icons.Filled.MenuBook, 0.45f)
            "初印象" -> Tone(Icons.Filled.ChatBubble, 0.45f)
            "观察" -> Tone(Icons.Filled.Search, 1f)
            "解释" -> Tone(Icons.Filled.Lightbulb, 1f)
            "神学综合" -> Tone(Icons.Filled.Layers, 1f)
            "应用" -> Tone(Icons.Filled.PanTool, 1f)
            "回应与代祷", "代祷" -> Tone(Icons.Filled.Favorite, 0.45f)
            else -> Tone(Icons.Filled.Circle, 0.45f)
        }
    }
}

/** 四支笔：和 iOS 的 MarkColor 同名同色 */
enum class Pen(val label: String) {
    yellow("黄"), green("绿"), blue("蓝"), pink("粉");

    val fill: Color @Composable @ReadOnlyComposable get() = when (this) {
        yellow -> dyn(0xFFF6E3A6, 0xFF554318, isSystemInDarkTheme())
        green -> dyn(0xFFD9E6BA, 0xFF3A4726, isSystemInDarkTheme())
        blue -> dyn(0xFFCFDCEA, 0xFF27394B, isSystemInDarkTheme())
        pink -> dyn(0xFFF1D4CC, 0xFF4A2C24, isSystemInDarkTheme())
    }
    val dot: Color @Composable @ReadOnlyComposable get() = when (this) {
        yellow -> dyn(0xFFC99A24, 0xFFE0BC5E, isSystemInDarkTheme())
        green -> dyn(0xFF7E9A4E, 0xFFA3BE79, isSystemInDarkTheme())
        blue -> dyn(0xFF5B83A8, 0xFF8FB0CE, isSystemInDarkTheme())
        pink -> dyn(0xFFC1705E, 0xFFDA9C8C, isSystemInDarkTheme())
    }
}

@Composable
fun Modifier.card(pad: Int = Gap.card, radius: Int = R8.card): Modifier = this
    .fillMaxWidth()
    .background(Parch.surface, RoundedCornerShape(radius.dp))
    .border(1.dp, Parch.border, RoundedCornerShape(radius.dp))
    .padding(pad.dp)
