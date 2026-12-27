import SwiftUI
import UIKit

/// 大标题和主标题用**随包的**粗宋体，正文用系统黑体。
///
/// 2026-09-24 改。原来走的是苹果的 `STSongti-SC-Bold` 按需下载
/// （`CTFontDescriptorMatchFontDescriptors`），下不到就回退 `.system(design: .serif)`。
/// 问题是 **iOS 的 serif 是 New York，它没有中文**——于是中文大标题静默掉回黑体，
/// 而英文标题看着是衬线的，很容易以为「已经是宋体了」。
/// Josh 2026-09-24：「苹果版本，还是没有用粗宋」，看到的就是这个。
///
/// 现在和安卓一样随包自带：`Resources/Fonts/NotoSerifSC-Bold.ttf`，
/// 和 `android/app/src/main/res/font/noto_serif_sc.ttf` **是同一个文件**，
/// 由 `scripts/make_font_subset.sh` 一次产出两份。字体已经钉死在 700，
/// 不需要运行时调字重，`.custom(...)` 拿到的就是粗的。
enum SongFont {
    /// PostScript 名，不是文件名。改字体后用 `scripts/make_font_subset.sh` 的输出确认。
    static let bold = "NotoSerifSC-Bold"

    /// 随包的字体装不上时（理论上不会，除非漏了 UIAppFonts）退回系统衬线。
    /// 英文没问题，中文仍会是黑体——所以这只是护栏，不是方案。
    static var isInstalled: Bool { UIFont(name: bold, size: 12) != nil }
}

extension Font {
    /// **哪些用宋体**（Josh 2026-09-24：「大标题与主标题需要粗宋」）：
    ///   - 大标题：largeTitle / title / title2 / title3 —— 页头、章名、卡片大标题
    ///   - 主标题：headline —— 列表项和卡片的那一行标题
    /// 其余（body / subheadline / callout / footnote / caption…）一律系统黑体，
    /// 正文用宋体在小字号下反而糊（2026-09-23 定的「默认系统黑体」）。
    static func song(_ style: Font.TextStyle, bold: Bool = false) -> Font {
        switch style {
        case .largeTitle, .title, .title2, .title3, .headline:
            let size = UIFont.preferredFont(forTextStyle: style.uiStyle).pointSize
            return songBold(size, relativeTo: style)
        default:
            return .system(style, weight: bold ? .semibold : .regular)
        }
    }

    /// 粗宋，按点数给。`relativeTo` 让它跟着动态字体一起缩放。
    static func songBold(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        SongFont.isInstalled
            ? .custom(SongFont.bold, size: size, relativeTo: style)
            : .system(size: size, weight: .bold, design: .serif)
    }
}

private extension Font.TextStyle {
    var uiStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

/// 字体现在随包，没有「等下载」这回事了。
///
/// 这个类留着是因为 `ChaDaoApp` 用 `generation` 做根视图的 id，
/// 并且导航栏大标题的 appearance 要在启动时设一次。`start()` 现在是同步的，
/// 不再有异步回调，`generation` 也就不会再变。
@Observable
final class SongFontLoader {
    var generation = 0

    static var isInstalled: Bool { SongFont.isInstalled }

    func start() {
        // UINavigationBar 的大标题不走 SwiftUI 的 font 修饰符，得单独给 appearance
        if let f = UIFont(name: SongFont.bold, size: 34) {
            UINavigationBar.appearance().largeTitleTextAttributes = [.font: f]
        }
        if let f = UIFont(name: SongFont.bold, size: 17) {
            UINavigationBar.appearance().titleTextAttributes = [.font: f]
        }
    }
}
