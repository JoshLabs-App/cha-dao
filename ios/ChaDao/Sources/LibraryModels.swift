import SwiftUI

// MARK: - 收藏、笔记、重点与领受数据模型

struct VerseKey: Codable, Hashable {
    let book: String   // BookInfo.id，如 GEN
    let chapter: Int
    let verse: Int
}

struct Note: Codable, Identifiable {
    var id: VerseKey { key }
    let key: VerseKey
    var text: String
    var updated: Date
}

/// 画重点的四支笔。查经最常见的用法是**分类标**（人物 / 动作 / 重复词 / 存疑），
/// 所以给四色而不是一色；颜色深浅两套，暗黑模式下铺在墨色上也读得出字。
enum MarkColor: String, Codable, CaseIterable, Identifiable {
    case yellow, green, blue, pink
    var id: String { rawValue }
    var label: String {
        switch self {
        case .yellow: return tr("黄")
        case .green:  return tr("绿")
        case .blue:   return tr("蓝")
        case .pink:   return tr("粉")
        }
    }
    /// 铺在字底下的马克笔色。2026-09-21 统一：四个色同明度、都往暖里收，
    /// 盖在羊皮纸上是「纸上划的笔」，不是贴上去的塑料块。
    var fill: Color {
        switch self {
        case .yellow: return Palette.dyn(0xF6E3A6, 0x554318)
        case .green:  return Palette.dyn(0xD9E6BA, 0x3A4726)
        case .blue:   return Palette.dyn(0xCFDCEA, 0x27394B)
        case .pink:   return Palette.dyn(0xF1D4CC, 0x4A2C24)
        }
    }
    /// 工具条上的实心小圆点（比 fill 深两档，单独拿出来才看得清）
    var dot: Color {
        switch self {
        case .yellow: return Palette.dyn(0xC99A24, 0xE0BC5E)
        case .green:  return Palette.dyn(0x7E9A4E, 0xA3BE79)
        case .blue:   return Palette.dyn(0x5B83A8, 0x8FB0CE)
        case .pink:   return Palette.dyn(0xC1705E, 0xDA9C8C)
        }
    }
}

/// 一节经文上的重点。
struct VerseMark: Codable, Hashable {
    var color: MarkColor
    var updated: Date
}

/// 一道查经题的身份。
/// 用「课 id + 全课连续题号」而不是 `Question.id`——后者是解码时现生成的 UUID，重启就变，存不住。
struct QKey: Codable, Hashable {
    let lessonId: String
    let number: Int
}

/// 标记过的一道题。题干一起存下来，列表页直接显示，不用回去翻课件。
struct QuestionCard: Codable, Hashable {
    let key: QKey
    let bookId: String
    let bookName: String
    let chapter: Int
    let stepKind: String
    let text: String
    var color: MarkColor?
    var favorite: Bool
    var updated: Date
}

/// 视图里传下来的「这是哪道题」，只用于补齐展示信息，不存盘。
struct QuestionSlot {
    let key: QKey
    let bookId: String
    let bookName: String
    let chapter: Int
    let stepKind: String
    let text: String
}

/// 看过的一章。和「课」不是一回事：没有查经内容的章也会记，翻过就算。
struct ChapterVisit: Codable, Hashable, Identifiable {
    var id: String { "\(bookId)#\(chapter)" }
    let bookId: String
    let bookName: String
    let chapter: Int
    var hasStudy: Bool
    var updated: Date
}

/// 收藏起来的一整章。经文收藏到「节」，有时候想收的是整章（「这章以后还要带」）。
struct ChapterFav: Codable, Hashable, Identifiable {
    var id: String { "\(bookId)#\(chapter)" }
    let bookId: String
    let bookName: String
    let chapter: Int
    var updated: Date
}

/// 查经查到最后要落在两件事上（Josh 2026-09-22）：
/// **这段怎样指向基督**，以及**此刻圣灵在我心里光照了什么**。
/// 前者防止查经变成「拿到知识」，后者认真对待「当下的启示」——所以它不是笔记的一种，单独一类。
enum InsightKind: String, Codable, CaseIterable, Identifiable {
    case christ, light
    var id: String { rawValue }
    var title: String {
        switch self {
        case .christ: return tr("这段怎样指向基督")
        case .light:  return tr("此刻圣灵光照了什么")
        }
    }
    /// 写在输入框上方的提示：照 docs/00-设计原则 第 5 条和带领手册的次序
    var hint: String {
        switch self {
        case .christ:
            return tr("问「这段在神救赎故事的哪一环」，不要硬挤预表。诚实的答案常常是：这段显出人的罪与神的圣洁，所以我们需要一位救主。")
        case .light:
            return tr("先安静一分钟再写。写下来的是**领受和回应**，不是「这节的意思是」——那是解释环节的事。")
        }
    }
    var icon: String {
        switch self {
        case .christ: return "cross"
        case .light:  return "flame"
        }
    }
}

/// 一条领受。属于某一章，但和「笔记」分开：笔记是记在经文上的，领受是这一次查经**落在自己身上**的。
struct Insight: Codable, Hashable, Identifiable {
    var id: String
    var kind: InsightKind
    var bookId: String
    var bookName: String
    var chapter: Int
    var text: String
    /// 要不要继续为这条祷告 / 回应
    var keep: Bool
    var updated: Date
}

/// 一课的进度书签：首页「继续备课」读它。
struct ReadMark: Codable, Hashable, Identifiable {
    var id: String { lessonId }
    let lessonId: String
    let bookId: String
    let bookName: String
    let chapter: Int
    let lessonTitle: String
    /// 停在哪个环节、第几题（题号是全课连续编号，不是环节内编号）。
    var stepKind: String
    var questionNumber: Int
    var questionTotal: Int
    var done: Bool
    var updated: Date
}

enum LibraryPage: Hashable { case search, favorites, notes, highlights, method, books, plans, people, account, insights, content }
