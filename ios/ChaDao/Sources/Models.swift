import Foundation

struct BookInfo: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let chapters: Int
    let group: String
    let testament: String
}

private struct BooksFile: Decodable { let books: [BookInfo] }
private struct BookText: Decodable { let chapters: [[String]] }

struct CiteRef: Hashable { let book: BookInfo; let chapter: Int; let verses: [Int] }

struct VerseRef: Decodable { let chapter: Int; let verse: Int }

struct Lesson: Decodable, Identifiable {
    struct Passage: Decodable { let book: String; let start: VerseRef; let end: VerseRef }
    struct Objectives: Decodable { let head: String?; let heart: String?; let hands: String? }
    struct Step: Decodable, Identifiable {
        let id = UUID()
        let kind: String
        let leaderNote: String?
        let readingMode: String?
        let questions: [Question]?
        /// 课件里多数为 null，`plannedMinutes` 有默认值兜底。
        let minutes: Int?
        private enum CodingKeys: String, CodingKey { case kind, leaderNote, readingMode, questions, minutes }

        /// 这一环节计划多久（课头「约 75 分钟」是各环节之和）。课件没写就按环节类型给默认值。
        var plannedMinutes: Int {
            if let m = minutes, m > 0 { return m }
            switch kind {
            case "开场": return 5
            case "朗读": return 6
            case "初印象": return 5
            case "观察": return 12
            case "解释": return 15
            case "神学综合": return 10
            case "应用": return 12
            case "回应与代祷": return 8
            case "承诺", "代祷": return 5
            default: return 8
            }
        }
    }
    struct Question: Decodable, Identifiable {
        let id = UUID()
        let text: String
        let level: String?
        let core: Bool?
        let textualBasis: String?
        let expectedAnswer: String?
        private enum CodingKeys: String, CodingKey { case text, level, core, textualBasis, expectedAnswer }

        /// `core` 只要不是 Bool 就当作 true，**不能让整课解析失败**。
        /// 2026-09-23 实测：7 份课件里 `core` 被写成了 "A"/"B"（生成时串进来的分档标记），
        /// 结果创世记 1–4、林后 8–10 整章在 App 里显示「这一章还没有查经」。
        /// 数据已经修好，这里再兜一层——一个字段写错不该让一整章消失。
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            text = try c.decode(String.self, forKey: .text)
            level = try c.decodeIfPresent(String.self, forKey: .level)
            core = (try? c.decodeIfPresent(Bool.self, forKey: .core)) ?? true
            textualBasis = try c.decodeIfPresent(String.self, forKey: .textualBasis)
            expectedAnswer = try c.decodeIfPresent(String.self, forKey: .expectedAnswer)
        }

        /// 本题引用的本卷本章节集合（写了别卷书名的不算）。
        func cites(book: BookInfo, chapter: Int, in store: Store) -> Set<Int> {
            var out = Set<Int>()
            for r in store.parseRefs(textualBasis, defaultBook: book) where r.book == book && r.chapter == chapter {
                out.formUnion(r.verses)
            }
            return out
        }
    }
    struct CrossRef: Decodable { let ref: String; let why: String? }

    /// 本章地图的一段：课件 `structure` 字段。
    struct Section: Decodable, Identifiable, Hashable {
        var id: String { verses }
        let label: String
        let verses: String
        let summary: String?
        let rationale: String?

        /// 「1:3-6」→ (3, 6)；解析不出来就返回 nil，地图按等宽退化。
        var verseRange: (Int, Int)? {
            let re = /(?:\d+:)?(\d+)(?:[-–](?:\d+:)?(\d+))?/
            guard let m = verses.firstMatch(of: re), let a = Int(m.1) else { return nil }
            let b = m.2.flatMap { Int($0) } ?? a
            return (a, max(a, b))
        }
    }

    let id: String
    let title: String
    let passage: Passage
    let genre: String?
    let bigIdea: String?
    let objectives: Objectives?
    let flow: [Step]
    let crossReferences: [CrossRef]?
    let structure: [Section]?

    /// 全课题目总数，首页进度和「13 题」这类标注都用它。
    var questionCount: Int { flow.reduce(0) { $0 + ($1.questions?.count ?? 0) } }

    /// 预计时长：各环节计划分钟数之和。
    var plannedMinutes: Int { flow.reduce(0) { $0 + $1.plannedMinutes } }
}

/// 段落起点（USFM 的 `\p` / `\q`）。
struct ParaStart: Decodable {
    let v: Int
    let k: String
}

/// 段落小标题。两个来源，课件优先（见 `Store.headings`）。
struct Heading: Decodable {
    let v: Int
    let zh: String
    let en: String
}

@Observable
final class Store {
    private(set) var books: [BookInfo] = []
    /// 已读进来的经文：**版本号 → 书卷 → 章 → 节**。按卷懒加载。
    /// 以前是 `texts` / `webTexts` 两个写死的字典（和合本 + 英文 WEB），
    /// 2026-09-23 改成多版本之后合成一个。
    private var texts: [String: [String: [[String]]]] = [:]
    /// 联网版本（NIV / ESV）单独一套，不落盘。
    let online = OnlineBible()
    /// 从 AskBible 取来的 USFM 分段小标题：书卷 → 章 → [小标题]
    private var headingFile: [String: [String: [Heading]]] = [:]
    /// 段落起点：书卷 → 章 → [(起始节, USFM 标记)]
    private var paragraphFile: [String: [String: [ParaStart]]] = [:]
    /// key: "书名#章"
    private var lessonsByChapter: [String: [Lesson]] = [:]
    /// key: lesson.id —— 首页要从进度书签直接找回课程
    private(set) var lessonsById: [String: Lesson] = [:]

    init() { load() }

    private func load() {
        let dec = JSONDecoder()
        headingFile = (try? dec.decode([String: [String: [Heading]]].self,
                                       from: Data(contentsOf: Content.url("headings.json")))) ?? [:]
        paragraphFile = (try? dec.decode([String: [String: [ParaStart]]].self,
                                         from: Data(contentsOf: Content.url("paragraphs.json")))) ?? [:]
        books = (try? dec.decode(BooksFile.self, from: Data(contentsOf: Content.url("cuv/_books.json"))))?.books ?? []
        // 课程来自内容包（Documents/content/lessons），没装就是内置样例
        for f in Content.files(in: "lessons") {
            guard let data = try? Data(contentsOf: f) else { continue }
            do {
                let l = try dec.decode(Lesson.self, from: data)
                lessonsById[l.id] = l
                for c in l.passage.start.chapter...max(l.passage.start.chapter, l.passage.end.chapter) {
                    lessonsByChapter["\(l.passage.book)#\(c)", default: []].append(l)
                }
            } catch {
                print(tr("课程解析失败 {0}: {1}", f.lastPathComponent, error))
            }
        }
    }

    /// 装了新内容包之后重新读一遍（书目、课程、分段都可能变）
    func reload() {
        texts.removeAll()
        revalidateVersions()
        lessonsByChapter.removeAll()
        lessonsById.removeAll()
        load()
    }

    // MARK: - 经文（多版本）
    //
    // 主版本 = 正文那一栏；对照版本 = 并排的另一栏（以前写死成英文 WEB）。
    // 选择记在 UserDefaults，换版本立刻生效，不用重启。

    /// 主版本号。**是存储属性不是计算属性**——`@Observable` 只盯存储属性，
    /// 写成每次现读 UserDefaults 的计算属性，换了版本阅读页不会重绘。
    var primaryID: String = Store.restore("bible.primary", BibleCatalog.defaultPrimary) {
        didSet { UserDefaults.standard.set(primaryID, forKey: "bible.primary") }
    }

    /// 对照版本号。
    var parallelID: String = Store.restore("bible.parallel", BibleCatalog.defaultParallel) {
        didSet { UserDefaults.standard.set(parallelID, forKey: "bible.parallel") }
    }

    /// 读回上次选的版本。**选的版本没装**（内容包被删了）就回落到兜底那个。
    private static func restore(_ key: String, _ fallback: String) -> String {
        let saved = UserDefaults.standard.string(forKey: key) ?? fallback
        return BibleCatalog.installed.contains { $0.id == saved } ? saved : fallback
    }

    /// 内容包装好/删掉之后重新确认一遍选的版本还在不在。
    func revalidateVersions() {
        primaryID = Store.restore("bible.primary", BibleCatalog.defaultPrimary)
        parallelID = Store.restore("bible.parallel", BibleCatalog.defaultParallel)
    }

    /// 主版本的一章。
    func verses(_ book: BookInfo, _ chapter: Int) -> [String] {
        verses(book, chapter, version: primaryID)
    }

    /// 对照版本的一章。节号对不齐的地方按节号取，取不到就是空串。
    func parallelVerses(_ book: BookInfo, _ chapter: Int) -> [String] {
        verses(book, chapter, version: parallelID)
    }

    /// 指定版本的一章。
    ///
    /// **联网版本**（NIV / ESV）走 `OnlineBible`：还没取到先返回空数组，
    /// 取回来之后 `@Observable` 会让界面自己刷新。节数从**本地和合本**那一章拿——
    /// 这正是客户端能走正规接口、而网页端当年只能抓页的原因（见 docs/DECISIONS.md）。
    func verses(_ book: BookInfo, _ chapter: Int, version vid: String) -> [String] {
        guard let v = BibleCatalog.find(vid) else { return [] }
        if v.online {
            let count = localVerses(book, chapter, path: "cuv").count
            return online.verses(vid, book.id, chapter, verseCount: count) ?? []
        }
        return localVerses(book, chapter, path: v.path ?? "cuv")
    }

    private func localVerses(_ book: BookInfo, _ chapter: Int, path: String) -> [String] {
        if texts[path]?[book.id] == nil {
            let url = Content.url("\(path)/\(book.id).json")
            let chs = (try? JSONDecoder().decode(BookText.self, from: Data(contentsOf: url)))?.chapters ?? []
            texts[path, default: [:]][book.id] = chs
        }
        let chs = texts[path]?[book.id] ?? []
        return chapter - 1 < chs.count ? chs[chapter - 1] : []
    }

    /// 这一章分几段：[(起始节, USFM 标记)]。没有数据就返回空，调用方整章连成一段。
    func paragraphStarts(_ book: BookInfo, _ chapter: Int) -> [(v: Int, k: String)] {
        (paragraphFile[book.id]?[String(chapter)] ?? []).map { ($0.v, $0.k) }
    }

    /// 这一章的分段小标题：节号 → (中文, 英文)。
    ///
    /// **课件里的「本章地图」优先**——那是这套查经自己的分段（约翰福音 5 章那种「三个弧线」），
    /// 比通用译本的分段更贴这一课；没有课件的章才退回 AskBible 取来的 WEB 分段。
    func headings(_ book: BookInfo, _ chapter: Int) -> [Int: (zh: String, en: String)] {
        if let secs = lessons(book, chapter).first(where: { $0.structure?.isEmpty == false })?.structure {
            var out: [Int: (zh: String, en: String)] = [:]
            for s in secs {
                if let (a, _) = s.verseRange { out[a] = (s.label, "") }
            }
            if !out.isEmpty { return out }
        }
        var out: [Int: (zh: String, en: String)] = [:]
        for h in headingFile[book.id]?[String(chapter)] ?? [] { out[h.v] = (h.zh, h.en) }
        return out
    }

    func lessons(_ book: BookInfo, _ chapter: Int) -> [Lesson] {
        lessonsByChapter["\(book.name)#\(chapter)"] ?? []
    }

    func lesson(_ id: String) -> Lesson? { lessonsById[id] }

    /// 一卷书总共有几课（同一课跨章只算一次）。
    func lessonCount(bookName: String) -> Int {
        lessonsById.values.filter { $0.passage.book == bookName }.count
    }

    /// 出处解析：「罗马书 4:3」「创 34:30 / 35:5」「出 16:4、15」。没写书名的沿用前一个（起始为本卷）。
    func parseRefs(_ text: String?, defaultBook: BookInfo) -> [CiteRef] {
        guard let text else { return [] }
        var out: [CiteRef] = []
        var cur = defaultBook
        let re = /([\p{Han}]*)\s*(\d+):(\d+)(?:[-–](\d+))?/
        for m in text.matches(of: re) {
            let han = String(m.1)
            if !han.isEmpty, let b = bookFor(han) { cur = b }
            guard let c = Int(m.2), let a = Int(m.3), c >= 1, c <= cur.chapters else { continue }
            let e = m.4.flatMap { Int($0) } ?? a
            out.append(CiteRef(book: cur, chapter: c, verses: a <= e ? Array(a...e) : [a]))
        }
        return out
    }

    /// 取汉字串末尾能匹配的最长书名或简称（防动词/人名粘连单字简称，如「指出 27:3」「哀歌 3:22」）。
    private func bookFor(_ han: String) -> BookInfo? {
        for n in stride(from: min(han.count, 8), through: 1, by: -1) {
            let tail = String(han.suffix(n))
            if n == 1, han.count >= 2 {
                let prev = String(han.dropLast().suffix(1))
                if Store.notRef.contains(prev + tail) || !Store.allowedSinglePrefix.contains(prev) {
                    continue
                }
            }
            if let b = books.first(where: { $0.name == tail }) ?? Store.abbr[tail].flatMap({ id in books.first { $0.id == id } }) { return b }
        }
        return nil
    }

    private static let allowedSinglePrefix: Set<String> = Set("参见读引如与和同及或即在从自按据照对向由把将比连于到归回看应的是用".map(String.init))
    private static let notRef: Set<String> = [
        "指出", "说出", "找出", "列出", "圈出", "引出", "看出", "标出", "读出", "补出",
        "带出", "显出", "生出", "活出", "救出", "分出", "背出", "抽出", "本书", "全书",
        "大约", "新约", "旧约", "盟约", "立约", "犹太", "原来", "本来", "后来", "下来",
        "起来", "出来", "回来", "许多", "更多", "总结", "约伯", "撒但", "以利", "摩西", "保罗", "撒拉",
    ]

    static let abbr: [String: String] = [
        "创": "GEN", "出": "EXO", "利": "LEV", "民": "NUM", "申": "DEU", "书": "JOS", "士": "JDG", "得": "RUT",
        "撒上": "1SA", "撒下": "2SA", "王上": "1KI", "王下": "2KI", "代上": "1CH", "代下": "2CH", "拉": "EZR", "尼": "NEH",
        "斯": "EST", "伯": "JOB", "诗": "PSA", "箴": "PRO", "传": "ECC", "歌": "SNG", "赛": "ISA", "耶": "JER", "哀": "LAM", "哀歌": "LAM",
        "结": "EZK", "但": "DAN", "何": "HOS", "珥": "JOL", "摩": "AMO", "俄": "OBA", "拿": "JON", "弥": "MIC", "鸿": "NAM",
        "哈": "HAB", "番": "ZEP", "该": "HAG", "亚": "ZEC", "玛": "MAL", "太": "MAT", "马太": "MAT", "可": "MRK", "马可": "MRK", "路": "LUK", "路加": "LUK", "约": "JHN",
        "徒": "ACT", "罗": "ROM", "罗马": "ROM", "林前": "1CO", "林后": "2CO", "加": "GAL", "弗": "EPH", "腓": "PHP", "西": "COL",
        "帖前": "1TH", "帖后": "2TH", "提前": "1TI", "提后": "2TI", "多": "TIT", "门": "PHM", "来": "HEB", "希伯来": "HEB", "雅": "JAS",
        "彼前": "1PE", "彼后": "2PE", "约壹": "1JN", "约一": "1JN", "约贰": "2JN", "约二": "2JN", "约叁": "3JN", "约三": "3JN",
        "犹": "JUD", "启": "REV",
    ]

    func hasStudy(_ book: BookInfo) -> Bool {
        (1...book.chapters).contains { lessonsByChapter["\(book.name)#\($0)"] != nil }
    }
}
