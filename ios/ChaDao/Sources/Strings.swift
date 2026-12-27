import SwiftUI

// MARK: - 界面中英文（和安卓的 I18n.kt 同一套表、同一套键）
//
// Josh 2026-09-23：「没有界面的中英文设置」。
//
// **用中文原文当键**，不另起 `home.title` 这种 key。两个理由：
//   1. 改动面只有「套一层 tr()」，不用先给 600 多条字符串起名字；
//   2. 漏译自动退回中文——界面上最坏是中文，不会出现裸键。
//
// 表由 `python3 scripts/i18n_gen.py` 从 `data/i18n.json` 生成到 `StringsTable.swift`，
// **不要手改那个文件**。
//
// 经文、课程内容不在这张表里：那是数据不是界面。

enum Lang {
    static let zh = "zh"
    static let en = "en"

    /// 存偏好里。界面跟着重绘靠 `RootView` 上那个 `.id(...)`——
    /// 和字体加载完重绘用的是同一招（`ChaDaoApp` 里的 `fonts.generation`），
    /// 换语言是极低频操作，整棵树重建一次最省事也最不会漏。
    static var code: String {
        get { UserDefaults.standard.string(forKey: "uiLang") ?? zh }
        set { UserDefaults.standard.set(newValue, forKey: "uiLang") }
    }

    static var isEnglish: Bool { code == en }
}

/// 界面文字。中文时原样返回，英文时查表，查不到退回中文。
///
/// 叫 `tr` 不叫 `t`：代码里到处是 `let t = text.trimming…` 这类局部变量，
/// Swift 的局部 `let t` 会把同名全局函数整个遮住，调用处直接编译不过。
func tr(_ s: String) -> String {
    Lang.code == Lang.zh ? s : (StringsTable.en[s] ?? s)
}

/// 带占位的版本：`tr("{0} 个版本，可对照", n)`。
///
/// 用 `{0}` 而不是 Swift 的 `\(x)` 插值——插值在调用前就拼好了，查不了表。
func tr(_ s: String, _ args: Any...) -> String {
    var out = tr(s)
    for (i, v) in args.enumerated() { out = out.replacingOccurrences(of: "{\(i)}", with: "\(v)") }
    return out
}

/// 紧凑位置的书卷名：日历格、底栏这种一格放不下「1 Corinthians」的地方。
/// 中文本来就短，原样返回；英文换成缩写，缩写表里没有才退回全名。
func trShort(_ bookName: String) -> String {
    Lang.isEnglish ? (StringsTable.short[bookName] ?? tr(bookName)) : bookName
}
