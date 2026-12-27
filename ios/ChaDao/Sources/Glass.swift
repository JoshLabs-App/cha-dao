import SwiftUI

// MARK: - iOS 26 Liquid Glass 渐进增强
//
// 项目最低支持 iOS 17，所以每一处新效果都包在 `if #available(iOS 26, *)` 里：
// 新系统拿到真玻璃与软边缘，旧系统走原来的材质实现，不抬最低版本。

extension View {
    /// 顶部软边缘：正文滚动到顶栏下方时自然淡出，替掉原来那条硬分隔线。
    @ViewBuilder func softScrollEdge() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
    }

    /// 浮在正文之上的工具条/胶囊。旧系统用 ultraThinMaterial 近似。
    @ViewBuilder func floatingGlass(cornerRadius: CGFloat = 26) -> some View {
        if #available(iOS 26.0, *) {
            // interactive() 让玻璃跟随触摸反馈；没有它时这层在某些容器里会吞掉命中
            glassEffect(.regular.interactive(), in: .rect(cornerRadius: cornerRadius))
        } else {
            background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius).stroke(Palette.edge, lineWidth: 1))
                .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
        }
    }

    /// 读经文时底部 tab 栏随下滑收起，正文多出一条。
    @ViewBuilder func minimizeTabBarOnScroll() -> some View {
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}

extension View {
    /// 小动作胶囊（查经 / 分享 / 进会议 / 发验证码这类）：
    /// iOS 26 起走真玻璃 + 品牌色 tint，旧系统还是原来的实色胶囊。
    /// 玻璃只给**浮在内容之上的控件**，正文卡片一律不加 —— 那是苹果自己的规矩，也免得整页发灰。
    @ViewBuilder func glassPill(tint: Color? = nil, solid: Color) -> some View {
        if #available(iOS 26.0, *) {
            if let tint {
                glassEffect(.regular.tint(tint).interactive(), in: .capsule)
            } else {
                glassEffect(.regular.interactive(), in: .capsule)
            }
        } else {
            background(solid, in: Capsule())
        }
    }
}

/// 多个玻璃元素挨在一起时必须共用一个容器，否则各折射各的、边缘会打架。
struct GlassRow<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: Content
    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// 主行动按钮：新系统用 glassProminent，旧系统用原来的实心赭红。
struct PrimaryActionButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label
    var body: some View {
        if #available(iOS 26.0, *) {
            Button(action: action) { label }
                .buttonStyle(.glassProminent)
                .tint(Palette.clayD)
        } else {
            Button(action: action) { label }
                .buttonStyle(.borderedProminent)
                .tint(Palette.clayD)
        }
    }
}
