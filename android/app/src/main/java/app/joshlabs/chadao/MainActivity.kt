package app.joshlabs.chadao

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.font.FontFamily

/** 页面栈：对应 iOS NavigationStack 里的几种 destination。 */
sealed interface Screen {
    data object Home : Screen
    data object StudyBook : Screen
    data object Books : Screen
    data class Chapters(val book: BookInfo) : Screen
    data class Chapter(val book: BookInfo, val chapter: Int, val verse: Int? = null, val through: Int? = null, val study: Boolean = false) : Screen
    data object Search : Screen
    data object Favorites : Screen
    data object Notes : Screen
    data object Highlights : Screen
    data object Plans : Screen
    data object People : Screen
    data object Insights : Screen
    data object Account : Screen
    data object ContentLib : Screen
    data object Method : Screen
    data class MethodDocPage(val docId: String, val docTitle: String) : Screen
    data class PlanDetail(val planId: String) : Screen
    data class Roster(val planId: String) : Screen
    data class Person(val planId: String?, val memberId: String) : Screen
}

class Nav(val push: (Screen) -> Unit, val pop: () -> Unit, val canPop: () -> Boolean = { true })

val LocalStore = staticCompositionLocalOf<Store> { error("no store") }
val LocalUser = staticCompositionLocalOf<UserData> { error("no user") }
val LocalNav = staticCompositionLocalOf<Nav> { error("no nav") }
val LocalTextSize = compositionLocalOf { mutableIntStateOf(0) }
val LocalReader = staticCompositionLocalOf<Reader> { error("no reader") }
val LocalPrefs = staticCompositionLocalOf<android.content.SharedPreferences> { error("no prefs") }
val LocalAccount = staticCompositionLocalOf<Account> { error("no account") }
val LocalSync = staticCompositionLocalOf<Sync> { error("no sync") }

/** 字号五档，与 iOS TextSize 同名同序。 */
val textSizeLabels: List<String> get() =
    listOf(tr("小"), tr("标准"), tr("大"), tr("更大"), tr("特大"))
private val textScales = listOf(0.9f, 1f, 1.15f, 1.3f, 1.5f)

class MainActivity : ComponentActivity() {
    private val deepLinkUri = mutableStateOf<Uri?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val prefs = getSharedPreferences("settings", MODE_PRIVATE)
        Lang.attach(prefs)
        val packStore = PackStore(applicationContext)
        val account = Account(applicationContext)
        val updater = Updater(applicationContext, prefs)
        // 启动后台校验会话（askbible-sync；作废就清掉，断网保留）
        lifecycleScope.launch { account.verifyRemote() }
        deepLinkUri.value = intent?.data

        setContent {
            ChaDaoWebShell(
                packStore = packStore,
                account = account,
                updater = updater,
                deepLinkUri = deepLinkUri.value,
                onDeepLinkConsumed = { deepLinkUri.value = null },
            )
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.data?.let { deepLinkUri.value = it }
    }
}

@Composable
fun ParchmentBackground() {
    Box(Modifier.fillMaxSize()) {
        Surface(Modifier.fillMaxSize(), color = Palette.ground) {}
        // 纸纹压到 30%：保留书页质感，正文底下不再一直有花纹（2026-09-16）。
        // **深色模式只留 6%**：这张纸纹本身是浅色的，30% 叠在墨底上等于把底色洗白
        //（iOS 的 ParchmentBackground 一直是这么做的，安卓 2026-09-23 才补上）。
        val grain = if (androidx.compose.foundation.isSystemInDarkTheme()) 0.06f else 0.3f
        Image(painterResource(R.drawable.parchment), null, Modifier.fillMaxSize().alpha(grain), contentScale = ContentScale.FillBounds)
    }
}

/** 大标题宋体：安卓没有苹果宋体，用系统衬线（三星上是 Noto Serif CJK）。 */
/**
 * 正文：**系统黑体**（Josh 2026-09-23：「默认系统黑体，只有大标题用大粗宋体」）。
 *
 * 安卓的中文黑体是系统自带的 `NotoSansCJK`，字重齐全、小字号下清晰，
 * 不用随包带——带一套全字符集的宋体要 3.56MB，而正文用宋体在安卓上还偏细
 * （系统那份 `NotoSerifCJK` 只有 Regular 一个字重，见 docs/DECISIONS.md）。
 */
val Song = FontFamily.SansSerif

/**
 * 大标题用的**粗宋体**，随包带。
 *
 * 只给大标题用（首页「查到」、各页页头、课题、方法论 h1），所以子集只覆盖
 * **标题会出现的字**：全部课程标题 + 66 卷书名 + 方法论标题 + 界面固定词，
 * 共 2001 个字符 —— 24MB 原字体 → **792KB**（全字符集那版要 3.56MB）。
 *
 * 用的是 Noto Serif SC（OFL，许可证在 `assets/NotoSerifSC-OFL.txt`），
 * **已经钉死成 700 的静态字体**，不需要运行时调字重。
 * 2026-09-24 从「钉 400 + 保留可变轴 + FontVariation 调粗」改过来：
 * iOS 的 `.custom(name:)` 只会拿默认实例、调不了字重，两端共用同一个文件就得钉死。
 * 声明成 `FontWeight.Bold` 是为了请求 Bold 时**精确命中**，免得 Compose 再叠一层合成粗体。
 *
 * ⚠️ **新增内容如果带来新的标题用字，要重跑 `scripts/make_font_subset.sh` 重新生成**，
 * 否则那几个字会回退到系统黑体——不会变豆腐块，但同一个标题里会混着两种字体。
 */
val Ming = FontFamily(Font(R.font.noto_serif_sc, FontWeight.Bold))
