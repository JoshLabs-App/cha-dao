package app.joshlabs.chadao

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

// MARK: - 界面中英文（和 iOS 的 Strings.swift 同一套表、同一套键）
//
// Josh 2026-09-23：「没有界面的中英文设置」。
//
// **用中文原文当键**，不另起 `home.title` 这种 key。两个理由：
//   1. 改动面只有「套一层 tr()」，不用先给 600 多条字符串起名字；
//   2. 漏译自动退回中文——界面上最坏是中文，不会出现裸键。
//
// 表由 `python3 scripts/i18n_gen.py` 从 `data/i18n.json` 生成到 `I18nTable.kt`，**不要手改那个文件**。
//
// 经文、课程内容不在这张表里：那是数据不是界面，中文课件本来就只有中文
// （繁體有 lessons-hant，英文经文靠切换版本）。

object Lang {
    const val ZH = "zh"
    const val EN = "en"

    private var prefs: SharedPreferences? = null

    /** 读的时候要能触发重绘，所以是 Compose 的可观察状态，不是普通字段。 */
    var code by mutableStateOf(ZH)
        private set

    fun attach(p: SharedPreferences) {
        prefs = p
        code = p.getString("uiLang", ZH) ?: ZH
    }

    fun set(value: String) {
        code = value
        prefs?.edit()?.putString("uiLang", value)?.apply()
    }

    val isEnglish: Boolean get() = code == EN
}

/**
 * 界面文字。叫 `tr` 不叫 `t`：代码里到处是 `val t = text.trim()` 这类局部变量，
 * Swift 那边局部 `let t` 会把同名全局函数整个遮住、连编译都过不了。
 *
 * 中文时原样返回，英文时查表，查不到退回中文。 */
fun tr(s: String): String = if (Lang.code == Lang.ZH) s else I18nTable.en[s] ?: s

/**
 * 带占位的版本：`tr("{0} 个版本，可对照", n)`。
 *
 * 用 `{0}` 而不是 Kotlin 的 `$x` 字符串模板——模板在编译期就拼好了，查不了表。
 */
fun tr(s: String, vararg args: Any?): String {
    var out = tr(s)
    args.forEachIndexed { i, v -> out = out.replace("{$i}", v?.toString() ?: "") }
    return out
}

/**
 * 紧凑位置的书卷名：日历格、底栏这种一格放不下「1 Corinthians」的地方。
 * 中文本来就短，原样返回；英文换成缩写，缩写表里没有才退回全名。
 */
fun trShort(bookName: String): String =
    if (Lang.isEnglish) I18nTable.short[bookName] ?: tr(bookName) else bookName
