import SwiftUI

// MARK: - 配色系统、羊皮纸背景、字号外观菜单与富文本

// 配色系统（2026-09-21 统一）
//
// 一张纸 + 两个强调色 + 两套功能色，别的都不许再加：
//   底   羊皮纸 ground / card / edge —— 所有背景只在这三档里选
//   墨   ink / ink2 —— 所有文字只在这两档里选
//   主   clay 赭红 —— 可点的主行动、环节色条、经文出处标题。**一个界面只该有一处实心赭红**
//   次   amber 金 —— 次一级的可点提示（参考答案、题号、收藏星、搜索命中）
//   笔   MarkColor 四色 —— 只用于用户自己画的重点，界面本身不许用这四个色
//   目录 groupColor 十色 —— 只用于圣经目录的分组，出了那一页不许用
//
// 2026-09-21 把纯度都压下来了一档：原来的 0xFFB100 正橙、0x6D4FC4 紫在羊皮纸上像贴纸，
// 现在整体收进「暖灰 + 土色」这一族，深色一侧同步。
enum Palette {
    static func dyn(_ l: UInt32, _ d: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: d) : UIColor(hex: l) })
    }

    /// 带透明度的动态色（深浅两套各自给 alpha）。
    static func dyn(_ l: UInt32, _ la: CGFloat, _ d: UInt32, _ da: CGFloat) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark
            ? UIColor(hex: d).withAlphaComponent(da)
            : UIColor(hex: l).withAlphaComponent(la) })
    }

    /// 深色下把一个为浅底挑的颜色提亮（书卷分组色那种中性深色，铺在墨色上会发闷）。
    static func lift(_ hex: UInt32, _ amount: CGFloat = 0.42) -> Color {
        Color(UIColor { t in
            let c = UIColor(hex: hex)
            guard t.userInterfaceStyle == .dark else { return c }
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.getRed(&r, green: &g, blue: &b, alpha: &a)
            return UIColor(red: r + (1 - r) * amount, green: g + (1 - g) * amount,
                           blue: b + (1 - b) * amount, alpha: a)
        })
    }

    /// 赭红实心按钮上的文字：浅色下是白字；深色下赭红本身变亮，必须换成深字，否则浅底白字看不清。
    static let onClay = dyn(0xFFFFFF, 0x241611)
    static let ground = dyn(0xFBF4E4, 0x191713)
    static let card = dyn(0xFBF7EF, 0x221F19)
    static let edge = dyn(0xEADFC6, 0x38322A)
    static let ink = dyn(0x2C2A24, 0xF0EADD)
    static let ink2 = dyn(0x6B6456, 0xB5AC9A)
    static let amber = dyn(0xE0A231, 0xE8B855)
    static let amberD = dyn(0xB8801B, 0xF0C36A)
    static let amberBg = dyn(0xF8EBD1, 0x362B15)
    /// 题卡里收录的经文底色：比卡片底深一点点，不抢正文
    static let scripture = dyn(0xF5EEDC, 0x1F1C17)
    static let leaf = dyn(0x79B457, 0x86C064)
    static let leafD = dyn(0x5C9040, 0x9ED27E)
    static let leafBg = dyn(0xECF4E2, 0x223020)
    static let clay = dyn(0xC9603F, 0xDB7A5A)
    static let clayD = dyn(0xA94A2C, 0xE99578)
    static let clayBg = dyn(0xFAE9E2, 0x3A231B)
    static let sky = dyn(0x4E8FCB, 0x6FA9DE)
    static let skyD = dyn(0x3572AB, 0x93C1EA)
    static let skyBg = dyn(0xE3EEF8, 0x1C2A38)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// 环节的视觉身份。
///
/// 原来四个环节各有一个主色（绿/赭/蓝/琥珀），扫读时很花；现在强调色统一收敛成赭红一系，
/// 层级靠**结构**表达（左侧色条 + 贴顶小标题 + 留白），只留图标区分环节。
struct Tone {
    let main: Color, dark: Color, bg: Color, icon: String
    /// 四个正式环节用实色条，开场/朗读这类前置环节用淡一档，滑动时一眼分得出主次。
    let emphasis: Double

    static func of(_ kind: String) -> Tone {
        let icon: String
        let emphasis: Double
        switch kind {
        case "开场": icon = "sparkles"; emphasis = 0.45
        case "朗读": icon = "book.fill"; emphasis = 0.45
        case "初印象": icon = "bubble.left.fill"; emphasis = 0.45
        case "观察": icon = "magnifyingglass"; emphasis = 1
        case "解释": icon = "lightbulb.fill"; emphasis = 1
        case "神学综合": icon = "square.stack.3d.up.fill"; emphasis = 1
        case "应用": icon = "hand.raised.fill"; emphasis = 1
        case "回应与代祷", "代祷": icon = "heart.fill"; emphasis = 0.45
        default: icon = "circle.fill"; emphasis = 0.45
        }
        return Tone(main: Palette.clayD, dark: Palette.clayD, bg: Palette.clayBg, icon: icon, emphasis: emphasis)
    }
}

struct CitePillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Palette.amberD)
            .background(configuration.isPressed ? Palette.amber.opacity(0.35) : Palette.amberBg, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    func card() -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Parch.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Parch.border, lineWidth: 1))
    }
}

/// 羊皮纸底（照 AskBible：底色 #ECD9B9 + parchment.jpg 纸纹拉伸铺满）。
struct ParchmentBackground: View {
    @Environment(\.colorScheme) private var scheme
    private static let image: UIImage? = Bundle.main.path(forResource: "parchment", ofType: "jpg").flatMap(UIImage.init(contentsOfFile:))
    var body: some View {
        ZStack {
            // 纸纹压到 30%：保留书页的质感，但正文底下不再一直有花纹（2026-09-16 Josh 定）
            Palette.ground
            // 深色模式下这张纸纹本身是浅色的，叠上去等于把底色洗白；压到 6% 只留一点颗粒
            if let img = Self.image {
                Image(uiImage: img).resizable().opacity(scheme == .dark ? 0.06 : 0.3)
            }
        }
        .clipped()
    }
}

// MARK: - 字号

enum TextSize: Int, CaseIterable {
    case small = -1, standard = 0, large = 1, larger = 2, largest = 3
    var label: String { [tr("小"), tr("标准"), tr("大"), tr("更大"), tr("特大")][rawValue + 1] }
    var dynamic: DynamicTypeSize { [.medium, .large, .xLarge, .xxLarge, .xxxLarge][rawValue + 1] }
}

/// 经文怎么显示：只看主版本 / 两栏对照 / 只看对照版本。
///
/// 文案 2026-09-23 从「中文 / 中英对照 / 英文」改成现在这样：
/// 对照版本已经可以选繁體、KJV、NIV……写死「中英」在选了繁體时就是错的。
/// 具体是哪两个版本，在上面那两个版本选择器里选，这里只说两栏怎么排。
enum BibleMode: Int, CaseIterable {
    case zh = 0, both = 1, en = 2
    var label: String { [tr("只看主版本"), tr("两栏对照"), tr("只看对照版本")][rawValue] }
    var showsZh: Bool { self != .en }
    var showsEn: Bool { self != .zh }
}

/// 深色模式：默认跟随系统。也留了手动两档 —— 带组时屋里灯光和系统设置未必一致，
/// 现场要能一秒切过去，不该让人退出去改系统设置。
enum Appearance: Int, CaseIterable {
    case system = 0, light = 1, dark = 2
    var label: String { [tr("跟随系统"), tr("浅色"), tr("深色")][rawValue] }
    var scheme: ColorScheme? { [nil, .light, .dark][rawValue] }
}

struct TextSizeMenu: View {
    var body: some View {
        Menu { TextSizeMenuItems() } label: { Image(systemName: "textformat.size") }
    }
}

/// 字号 / 外观 / 经文 / 排版四个选择，顶栏菜单和底部工具条共用。
struct TextSizeMenuItems: View {
    @AppStorage("textSize") private var size = TextSize.standard.rawValue
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue
    @AppStorage("bibleMode") private var bibleMode = BibleMode.zh.rawValue
    @AppStorage("verseLayout") private var layout = VerseLayout.paragraph.rawValue
    /// 界面语言。只管界面文字；经文用哪个译本在下面的版本选择器里选，两件事互不牵扯。
    @AppStorage("uiLang") private var uiLang = Lang.zh
    var body: some View {
        Group {
            Picker(tr("界面语言"), selection: $uiLang) {
                Text("中文").tag(Lang.zh)
                Text("English").tag(Lang.en)
            }
            Picker(tr("字号"), selection: $size) {
                ForEach(TextSize.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
            }
            Picker(tr("外观"), selection: $appearance) {
                ForEach(Appearance.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
            }
            Picker(tr("经文"), selection: $bibleMode) {
                ForEach(BibleMode.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
            }
            VersionPickers()
            Picker(tr("排版"), selection: $layout) {
                ForEach(VerseLayout.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
            }
        }
    }
}

/// 课件里的 <b>…</b> 转成粗体（网页端直接渲染 HTML，iOS 需自己转）
func richText(_ s: String) -> AttributedString {
    var out = AttributedString()
    var rest = Substring(s.replacingOccurrences(of: "<br>", with: "\n"))
    while let open = rest.range(of: "<b>") {
        out += AttributedString(String(rest[..<open.lowerBound]))
        rest = rest[open.upperBound...]
        let close = rest.range(of: "</b>")
        var bold = AttributedString(String(rest[..<(close?.lowerBound ?? rest.endIndex)]))
        bold.inlinePresentationIntent = .stronglyEmphasized
        out += bold
        rest = close.map { rest[$0.upperBound...] } ?? ""
    }
    out += AttributedString(String(rest))
    return out
}
