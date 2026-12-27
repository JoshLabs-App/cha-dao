// 云端 userdata 往返测试的 Swift 一端（OPEN-ITEMS #46）。由 scripts/test-cloud-shape.sh 调用。
//
// 下面的结构体**只抄存储字段**，和 ios/ChaDao/Sources/Library.swift、Plan.swift 一一对应
// （字段名、可选性、类型都要一样；iOS 那边改了字段这里也要跟着改）。
// 编码用 Swift 默认 JSONEncoder —— 和 iOS Sync.swift 推云端的完全一样。
//
//   swift userdata_roundtrip.swift gen   <out.json>              生成 iOS 形状样本
//   swift userdata_roundtrip.swift check <in.json> <canon.json>  用 JSONDecoder 解开（解不开就失败），
//                                                               再按「毫秒整数」日期写出，供 python 比对
import Foundation

struct VerseKey: Codable, Hashable { let book: String; let chapter: Int; let verse: Int }
struct Note: Codable { let key: VerseKey; var text: String; var updated: Date }
enum MarkColor: String, Codable { case yellow, green, blue, pink }
struct VerseMark: Codable, Hashable { var color: MarkColor; var updated: Date }
struct QKey: Codable, Hashable { let lessonId: String; let number: Int }
struct QuestionCard: Codable, Hashable {
    let key: QKey; let bookId: String; let bookName: String; let chapter: Int
    let stepKind: String; let text: String; var color: MarkColor?; var favorite: Bool; var updated: Date
}
struct ChapterVisit: Codable, Hashable {
    let bookId: String; let bookName: String; let chapter: Int; var hasStudy: Bool; var updated: Date
}
struct ChapterFav: Codable, Hashable { let bookId: String; let bookName: String; let chapter: Int; var updated: Date }
enum InsightKind: String, Codable { case christ, light }
struct Insight: Codable, Hashable {
    var id: String; var kind: InsightKind; var bookId: String; var bookName: String
    var chapter: Int; var text: String; var keep: Bool; var updated: Date
}
struct ReadMark: Codable, Hashable {
    let lessonId: String; let bookId: String; let bookName: String; let chapter: Int; let lessonTitle: String
    var stepKind: String; var questionNumber: Int; var questionTotal: Int; var done: Bool; var updated: Date
}
struct Member: Codable, Hashable {
    var id: String; var name: String; var note: String?; var phone: String?; var contact: String?
    var birthYear: Int?; var birthMonth: Int?; var birthDay: Int?; var birthLunar: Bool?
}
struct SessionTask: Codable, Hashable { var id: String; var text: String; var memberId: String?; var done: Bool }
struct StudyPlan: Codable, Hashable {
    var id: String; var name: String; var bookId: String; var bookName: String
    var fromChapter: Int; var toChapter: Int; var perSession: Int; var start: Date
    var weekdays: [Int]; var everyNWeeks: Int; var minute: Int; var done: [String]
    var remind: Bool?; var remindAhead: Int?; var endMinute: Int?
    var members: [Member]?; var guests: [Member]?; var rotation: [String]?
    var leaderOverride: [String: String]?; var tasks: [String: [SessionTask]]?
    var meetingURL: String?; var updated: Date
}
struct File: Codable {
    var favorites: [VerseKey: Date]
    var notes: [VerseKey: Note]
    var marks: [String: ReadMark]?
    var highlights: [VerseKey: VerseMark]?
    var questions: [QKey: QuestionCard]?
    var visits: [String: ChapterVisit]?
    var chapterFavs: [String: ChapterFav]?
    var plans: [String: StudyPlan]?
    var people: [Member]?
    var deleted: [String: Date]?
    var insights: [String: Insight]?
}

// 日期带毫秒小数，验证精度不丢
func d(_ s: Double) -> Date { Date(timeIntervalSinceReferenceDate: s) }

func sample() -> File {
    let k1 = VerseKey(book: "JHN", chapter: 3, verse: 16), k2 = VerseKey(book: "GEN", chapter: 1, verse: 1)
    let q1 = QKey(lessonId: "jhn-3", number: 4), q2 = QKey(lessonId: "rom-8", number: 1)
    let anna = Member(id: "m1", name: "安娜", note: "带饭", phone: "123", contact: nil,
                      birthYear: nil, birthMonth: 5, birthDay: 20, birthLunar: true)
    let ben = Member(id: "m2", name: "Ben", note: nil, phone: nil, contact: nil,
                     birthYear: nil, birthMonth: nil, birthDay: nil, birthLunar: nil)
    let plan = StudyPlan(id: "p1", name: "约翰福音小组", bookId: "JHN", bookName: "约翰福音",
                         fromChapter: 1, toChapter: 21, perSession: 1, start: d(812_217_600),
                         weekdays: [4, 6], everyNWeeks: 1, minute: 1170, done: ["1", "2"],
                         remind: true, remindAhead: 60, endMinute: 1290,
                         members: [anna, ben], guests: [], rotation: ["m2", "m1"],
                         leaderOverride: ["3": "m1", "4": ""],
                         tasks: ["1": [SessionTask(id: "t1", text: "带点心", memberId: "m1", done: true),
                                       SessionTask(id: "t2", text: "开门", memberId: nil, done: false)]],
                         meetingURL: "zoom.us/j/1", updated: d(812_345_678.123))
    let plan2 = StudyPlan(id: "p2", name: "罗马书", bookId: "ROM", bookName: "罗马书",
                          fromChapter: 1, toChapter: 16, perSession: 2, start: d(812_000_000),
                          weekdays: [1], everyNWeeks: 2, minute: 600, done: [],
                          remind: nil, remindAhead: nil, endMinute: nil, members: nil, guests: nil,
                          rotation: nil, leaderOverride: nil, tasks: nil, meetingURL: nil, updated: d(812_000_001.5))
    return File(
        favorites: [k1: d(812_345_000.001), k2: d(812_345_001.999)],
        notes: [k1: Note(key: k1, text: "神爱世人\n第二行", updated: d(812_345_002.25))],
        marks: ["jhn-3": ReadMark(lessonId: "jhn-3", bookId: "JHN", bookName: "约翰福音", chapter: 3,
                                  lessonTitle: "重生", stepKind: "observe", questionNumber: 4, questionTotal: 12,
                                  done: false, updated: d(812_345_003.5))],
        highlights: [k1: VerseMark(color: .yellow, updated: d(812_345_004)),
                     k2: VerseMark(color: .pink, updated: d(812_345_005.007))],
        questions: [q1: QuestionCard(key: q1, bookId: "JHN", bookName: "约翰福音", chapter: 3, stepKind: "observe",
                                     text: "谁来见耶稣？", color: .blue, favorite: true, updated: d(812_345_006)),
                    q2: QuestionCard(key: q2, bookId: "ROM", bookName: "罗马书", chapter: 8, stepKind: "apply",
                                     text: "定罪？", color: nil, favorite: false, updated: d(812_345_007))],
        visits: ["JHN#3": ChapterVisit(bookId: "JHN", bookName: "约翰福音", chapter: 3, hasStudy: true, updated: d(812_345_008))],
        chapterFavs: ["ROM#8": ChapterFav(bookId: "ROM", bookName: "罗马书", chapter: 8, updated: d(812_345_009))],
        plans: ["p1": plan, "p2": plan2],
        people: [anna, ben],
        deleted: ["fav:GEN.2.3": d(812_300_000.5), "plan:p9": d(812_300_001)],
        insights: ["i1": Insight(id: "i1", kind: .christ, bookId: "JHN", bookName: "约翰福音", chapter: 3,
                                 text: "蛇被举起", keep: true, updated: d(812_345_010)),
                   "i2": Insight(id: "i2", kind: .light, bookId: "JHN", bookName: "约翰福音", chapter: 3,
                                 text: "不要怕", keep: false, updated: d(812_345_011))])
}

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "gen":
    let data = try JSONEncoder().encode(sample())
    try data.write(to: URL(fileURLWithPath: args[2]))
case "check":
    let f = try JSONDecoder().decode(File.self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
    let enc = JSONEncoder()
    enc.dateEncodingStrategy = .custom { date, e in
        var c = e.singleValueContainer()
        try c.encode(Int64(((date.timeIntervalSince1970) * 1000).rounded()))
    }
    try enc.encode(f).write(to: URL(fileURLWithPath: args[3]))
    try enc.encode(sample()).write(to: URL(fileURLWithPath: args[3] + ".sample"))
default:
    print("用法见文件头"); exit(2)
}
