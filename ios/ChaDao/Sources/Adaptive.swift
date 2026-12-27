import SwiftUI

// MARK: - iPad 适配的共用度量
//
// 一条原则：iPad 多出来的宽度**不给正文**，给的是「同时看见两样东西」。
// 正文一行超过 ~40 个汉字，眼睛回扫时会串行；所以文字列一律压到可读宽度居中，
// 多出来的空间用来并排（经文 | 查经）或多列（书目、章号）。

enum Layout {
    /// 单列正文的最大宽度。再宽就该分栏了。
    static let readable: CGFloat = 700
    /// 需要多列的页面（书目、章号网格）用这个上限，比正文松一点。
    /// 1120 是配合 iPad 上放大一档的目录字号定的：再窄书名会换行，再宽 13" 上两约会离得太散。
    static let wide: CGFloat = 1120
    /// 经文 / 查经并排时，左边经文占容器的比例。
    static let bibleFraction: CGFloat = 0.44

    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
}

extension View {
    /// 限制最大宽度并居中。iPhone 上宽度本来就小于上限，等于什么都没做。
    func readableWidth(_ max: CGFloat = Layout.readable) -> some View {
        frame(maxWidth: max).frame(maxWidth: .infinity)
    }
}

// 各页面判断「现在够不够宽」一律用 @Environment(\.horizontalSizeClass) == .regular，
// 不自己量像素：iPad 全屏（含竖屏）是 regular，被拖进 Slide Over 或窄分屏时变 compact，
// 界面自动退回手机那一套。

// MARK: - 间距与圆角的固定档位（2026-09-23 和 ChatGPT 一起定）
//
// 之前同一种关系在不同页用了 9/10/11/13/14/18 各种值，扫一眼就知道「这十页不是一个人做的」。
// 现在只留这几档，新代码一律从这里取：
//
//   圆角  8 小控件/小标签 · 12 普通卡片/输入区/列表容器 · 16 大主卡片/Sheet/底部主菜单
//   间距  4 图标贴文字 · 8 同一行的小元素 · 12 列表行内部 · 16 卡片内部与卡片之间
//         24 区块与区块 · 32 页面级大分组
enum Gap {
    static let hair: CGFloat = 4
    static let tight: CGFloat = 8
    static let row: CGFloat = 12
    static let card: CGFloat = 16
    static let section: CGFloat = 24
    static let block: CGFloat = 32
}

enum Radius {
    static let small: CGFloat = 8
    static let card: CGFloat = 12
    static let large: CGFloat = 16
}


/// 底部常驻主菜单浮在内容之上，滚动内容的最后一块要**整条**让开它。
///
/// 原来只留 40pt，是以为 `safeAreaInset` 已经把内容顶上去了；
/// 实际上那一截传不进 NavigationStack 里的 ScrollView，最后一张卡照样被压掉半行
/// （Josh 2026-09-23：「这里会档到」）。现在菜单改成 `.overlay`，高度由它自己量，
/// 这里按量到的值加一口气留白，iPhone / iPad 都不用各写一个数。
/// 不用 `ViewModifier`：它的 `Content` 关联类型会撞上本项目的 `enum Content`（内容包那个），
/// 编译器把 `content.safeAreaPadding` 解析到那个枚举上去。套一层 View 就没这问题。
private struct MainMenuClearance<C: View>: View {
    @Environment(UIState.self) private var ui
    let content: C
    var body: some View {
        // safeAreaPadding 而不是 padding：正文照样能滑到菜单底下（玻璃才有东西可透），
        // 但滚动到底时最后一块停在菜单上方；页面自己的 safeAreaInset 工具条也会跟着抬起来。
        content.safeAreaPadding(.bottom, ui.menuHeight + 12)
    }
}

extension View {
    func mainMenuClearance() -> some View { MainMenuClearance(content: self) }
}
