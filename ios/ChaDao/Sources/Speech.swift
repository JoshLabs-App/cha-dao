import AVFoundation
import MediaPlayer
import SwiftUI

// MARK: - 朗读圣经
//
// 两套声音，同一个开关（Josh 2026-09-22：「我们 ASKBIBLE.ME 就有真人的」）：
//
//   真人   和合本整章录音，FHL「闫大卫」版（media.fhl.net/unvdavid），直连原站，不经我们转发。
//          逐节时间轴从 01AskBible 导来（scripts/import_verse_timings.py → Resources/timings.json），
//          1189 章全有，所以真人朗读也能跟着高亮、跟着滚。
//   系统   AVSpeechSynthesizer，离线兜底：取不到录音（没网 / 404）、或在读英文时用它。
//
// 读完之后干什么也是设置（Josh 2026-09-22）：**默认读完就停**，另有「重复本章」「接下一章」，
// 无论哪种，**结束和开始之间空 5 秒**——一章读完立刻接下一遍会让人反应不过来。

enum ReadVoice: Int, CaseIterable {
    case human = 0, system = 1
    var label: String { [tr("真人朗读"), tr("系统语音")][rawValue] }
}

enum ReadFinish: Int, CaseIterable {
    case stop = 0, loop = 1, next = 2
    var label: String { [tr("读完停"), tr("重复本章"), tr("接下一章")][rawValue] }
}

@Observable final class Reader: NSObject, AVSpeechSynthesizerDelegate {
    /// 单例：换章、切到笔记页都不该打断朗读。
    static let shared = Reader()

    /// 一章读完到下一段开始之间空多久
    static let gap: TimeInterval = 5

    // 系统语音
    private let synth = AVSpeechSynthesizer()
    private var queue: [(verse: Int, text: String, en: Bool)] = []
    private var index = 0

    // 真人录音
    private let player = AVPlayer()
    private var ticker: Any?
    private var endWatch: NSObjectProtocol?
    private var statusWatch: NSKeyValueObservation?
    /// 这一章每节的起点 + 整章末尾，共 n+1 个数
    private var timings: [Double] = []

    /// 读完那 5 秒的等待，停止时要撤掉
    private var waiting: DispatchWorkItem?
    /// 取不到录音时回落系统语音要用的原始材料
    private var source: (book: BookInfo, chapter: Int, verses: [String], en: [String], mode: BibleMode)?

    /// 正在朗读（暂停时仍为 true —— 暂停是「还在这一章里」，停止才是退出）
    private(set) var playing = false
    private(set) var paused = false
    /// 读到第几节：正文那边靠它高亮、自动滚
    private(set) var verse: Int?
    private(set) var bookId: String?
    private(set) var chapter = 0
    /// 这一遍用的是真人还是系统语音（回落之后要如实显示）
    private(set) var human = false
    /// 一章读完、设了「接下一章」—— `ChapterView` 看到它就翻页
    var pendingNext = false
    private(set) var externalTitle: String?
    private(set) var positionSec: Double = 0
    private(set) var durationSec: Double = 0
    private var externalMode = false
    private var remoteSetupDone = false

    /// 语速。真人录音和系统语音共用这一个值。
    var speed: Double {
        didSet {
            UserDefaults.standard.set(speed, forKey: "readSpeed")
            guard playing, !paused else { return }
            if human {
                player.rate = Float(speed)
            } else {
                // 系统语音改语速要重念当前这一节（didCancel 不推进队列，所以不会跳节）
                synth.stopSpeaking(at: .immediate)
                speakCurrent()
            }
        }
    }

    /// 用哪种声音。换了之后当前这一章立刻按新声音从头再读。
    var voice: ReadVoice {
        didSet {
            UserDefaults.standard.set(voice.rawValue, forKey: "readVoice")
            guard playing, let s = source else { return }
            start(book: s.book, chapter: s.chapter, verses: s.verses, en: s.en, mode: s.mode)
        }
    }

    /// 读完之后停 / 重复 / 接下一章
    var finish: ReadFinish {
        didSet { UserDefaults.standard.set(finish.rawValue, forKey: "readFinish") }
    }

    private override init() {
        let d = UserDefaults.standard
        let s = d.double(forKey: "readSpeed")
        speed = s > 0 ? s : 1.0
        voice = ReadVoice(rawValue: d.integer(forKey: "readVoice")) ?? .human
        finish = ReadFinish(rawValue: d.integer(forKey: "readFinish")) ?? .stop
        super.init()
        synth.delegate = self
        setupAudioSessionObservers()
    }

    private func setupAudioSessionObservers() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let info = note.userInfo,
                  let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
            switch type {
            case .began:
                if self.playing && !self.paused { self.pause() }
            case .ended:
                let rawOpts = (info[AVAudioSessionInterruptionOptionKey] as? UInt) ?? 0
                let opts = AVAudioSession.InterruptionOptions(rawValue: rawOpts)
                if opts.contains(.shouldResume), self.playing && self.paused {
                    self.resume()
                }
            @unknown default:
                break
            }
        }
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let info = note.userInfo,
                  let rawReason = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else { return }
            if reason == .oldDeviceUnavailable, self.playing && !self.paused {
                self.pause()
            }
        }
    }

    func isReading(_ bookId: String, _ chapter: Int) -> Bool {
        playing && self.bookId == bookId && self.chapter == chapter
    }

    // MARK: 开始 / 暂停 / 停止

    func start(book: BookInfo, chapter: Int, verses: [String], en: [String], mode: BibleMode) {
        quiet()
        session(on: true)
        source = (book, chapter, verses, en, mode)
        bookId = book.id
        self.chapter = chapter
        playing = true
        paused = false
        verse = nil

        // 英文那一栏没有和合本录音，只能系统语音念
        if voice == .human, mode != .en, let url = Self.humanURL(book.id, chapter) {
            human = true
            playHuman(url: url, key: "\(book.id)-\(chapter)")
        } else {
            human = false
            speakChapter(verses: verses, en: en, mode: mode)
        }
    }

    /// 播放任意 HTTPS 音频流（有声书/讲道/课程音频），支持锁屏控制与进度拖拽。
    func startExternalAudio(url: URL, title: String? = nil, book: String? = nil, chapter: Int? = nil) {
        quiet()
        session(on: true)
        setupRemoteCommands()
        source = nil
        bookId = book
        self.chapter = chapter ?? 0
        playing = true
        paused = false
        human = true
        externalMode = true
        externalTitle = title
        verse = nil
        timings = []

        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .timeDomain
        player.replaceCurrentItem(with: item)

        statusWatch = item.observe(\.status) { [weak self] it, _ in
            guard it.status == .failed else { return }
            DispatchQueue.main.async { self?.stop() }
        }
        endWatch = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in self?.stop() }

        ticker = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] t in
            guard let self else { return }
            self.positionSec = t.seconds.isFinite ? max(0, t.seconds) : 0
            let dur = item.duration.seconds
            if dur.isFinite, dur > 0 { self.durationSec = dur }
            self.updateNowPlaying()
        }
        player.play()
        player.rate = Float(speed)
        updateNowPlaying()
    }

    func seek(to seconds: Double) {
        guard human else { return }
        let target = max(0, seconds)
        let cm = CMTime(seconds: target, preferredTimescale: 600)
        player.seek(to: cm) { [weak self] _ in
            DispatchQueue.main.async {
                self?.positionSec = target
                self?.updateNowPlaying()
            }
        }
    }

    func pause() {
        guard playing, !paused else { return }
        paused = true
        waiting?.cancel()
        if human { player.pause() } else { synth.pauseSpeaking(at: .word) }
        updateNowPlaying()
    }

    func resume() {
        guard playing, paused else { return }
        paused = false
        if human {
            player.play()
            player.rate = Float(speed)
        } else {
            synth.continueSpeaking()
        }
        updateNowPlaying()
    }

    func toggle() { paused ? resume() : pause() }

    func stop() {
        playing = false
        paused = false
        human = false
        verse = nil
        pendingNext = false
        source = nil
        quiet()
        session(on: false)
    }

    /// 把两个引擎都关掉，但不动 playing/paused 这些对外状态（换声音、换章时用）。
    private func quiet() {
        waiting?.cancel(); waiting = nil
        synth.stopSpeaking(at: .immediate)
        queue = []; index = 0
        player.pause()
        if let t = ticker { player.removeTimeObserver(t); ticker = nil }
        if let e = endWatch { NotificationCenter.default.removeObserver(e); endWatch = nil }
        statusWatch = nil
        player.replaceCurrentItem(with: nil)
        timings = []
        externalMode = false
        externalTitle = nil
        positionSec = 0
        durationSec = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func setupRemoteCommands() {
        guard !remoteSetupDone else { return }
        remoteSetupDone = true
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.addTarget { [weak self] _ in self?.resume(); return .success }
        cc.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in self?.toggle(); return .success }
        cc.changePlaybackPositionCommand.addTarget { [weak self] ev in
            guard let pos = ev as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(to: pos.positionTime)
            return .success
        }
    }

    private func updateNowPlaying() {
        guard playing else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        let fallbackTitle = (bookId ?? "查到") + (chapter > 0 ? " 第\(chapter)章" : "")
        let elapsed = player.currentTime().seconds
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: externalTitle ?? fallbackTitle,
            MPMediaItemPropertyArtist: "查到",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed.isFinite ? max(0, elapsed) : positionSec,
            MPNowPlayingInfoPropertyPlaybackRate: paused ? 0.0 : speed,
        ]
        let dur = player.currentItem?.duration.seconds ?? durationSec
        if dur.isFinite, dur > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = dur
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: 真人录音

    private func playHuman(url: URL, key: String) {
        timings = Self.timings[key] ?? []
        // 听过的那一章留在本地，下次没网也能听（Josh 2026-09-22：「读过的可以缓存，
        // 没有读过的，就不需要全套下载」）。没缓存就照样流式播，同时后台存一份。
        let local = AudioCache.file(key)
        let item = AVPlayerItem(url: local ?? url)
        if local == nil { AudioCache.save(key, from: url) }
        item.audioTimePitchAlgorithm = .timeDomain   // 变速不变调，念稿子用这个
        player.replaceCurrentItem(with: item)

        // 取不到（没网、404、格式不对）就回落系统语音，不要让人点了没反应
        statusWatch = item.observe(\.status) { [weak self] it, _ in
            guard it.status == .failed else { return }
            DispatchQueue.main.async { self?.fallbackToSystem() }
        }
        endWatch = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in self?.chapterFinished() }

        ticker = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main
        ) { [weak self] t in
            guard let self, !timings.isEmpty else { return }
            let now = t.seconds
            // timings 是升序的 n+1 个数：落在第 i 段就是第 i+1 节
            var lo = 0, hi = timings.count - 1, found = 0
            while lo <= hi {
                let mid = (lo + hi) / 2
                if timings[mid] <= now { found = mid; lo = mid + 1 } else { hi = mid - 1 }
            }
            let v = min(found + 1, timings.count - 1)
            if verse != v { verse = v }
        }
        player.play()
        player.rate = Float(speed)
    }

    private func fallbackToSystem() {
        guard playing, let s = source else { return }
        quiet()
        human = false
        speakChapter(verses: s.verses, en: s.en, mode: s.mode)
    }

    /// FHL 闫大卫版和合本整章录音：`unvdavid/<书序>/<书序>_<三位章号>.mp3`
    static func humanURL(_ bookId: String, _ chapter: Int) -> URL? {
        guard let n = bookNumber[bookId], chapter >= 1 else { return nil }
        return URL(string: "https://media.fhl.net/unvdavid/\(n)/\(n)_\(String(format: "%03d", chapter)).mp3")
    }

    /// 逐节时间轴（Resources/timings.json，和上面那套录音对齐）
    private static let timings: [String: [Double]] = {
        let u = Content.url("timings.json")
        guard let d = try? Data(contentsOf: u),
              let m = try? JSONDecoder().decode([String: [Double]].self, from: d) else { return [:] }
        return m
    }()

    static let bookNumber: [String: Int] = [
        "GEN": 1, "EXO": 2, "LEV": 3, "NUM": 4, "DEU": 5, "JOS": 6, "JDG": 7, "RUT": 8,
        "1SA": 9, "2SA": 10, "1KI": 11, "2KI": 12, "1CH": 13, "2CH": 14,
        "EZR": 15, "NEH": 16, "EST": 17, "JOB": 18, "PSA": 19, "PRO": 20, "ECC": 21, "SNG": 22,
        "ISA": 23, "JER": 24, "LAM": 25, "EZK": 26, "DAN": 27, "HOS": 28, "JOL": 29, "AMO": 30,
        "OBA": 31, "JON": 32, "MIC": 33, "NAM": 34, "HAB": 35, "ZEP": 36, "HAG": 37, "ZEC": 38, "MAL": 39,
        "MAT": 40, "MRK": 41, "LUK": 42, "JHN": 43, "ACT": 44, "ROM": 45, "1CO": 46, "2CO": 47,
        "GAL": 48, "EPH": 49, "PHP": 50, "COL": 51, "1TH": 52, "2TH": 53, "1TI": 54, "2TI": 55,
        "TIT": 56, "PHM": 57, "HEB": 58, "JAS": 59, "1PE": 60, "2PE": 61, "1JN": 62, "2JN": 63,
        "3JN": 64, "JUD": 65, "REV": 66,
    ]

    // MARK: 系统语音

    private func speakChapter(verses: [String], en: [String], mode: BibleMode) {
        queue = []
        for (i, t) in verses.enumerated() {
            if mode.showsZh, !t.isEmpty { queue.append((i + 1, t, false)) }
            if mode.showsEn, i < en.count, !en[i].isEmpty { queue.append((i + 1, en[i], true)) }
        }
        index = 0
        guard !queue.isEmpty else { stop(); return }
        verse = queue.first?.verse
        speakCurrent()
    }

    private func speakCurrent() {
        guard index < queue.count else { return }
        let item = queue[index]
        verse = item.verse
        let u = AVSpeechUtterance(string: item.text)
        u.voice = Self.systemVoice(item.en ? "en-US" : "zh-CN")
        u.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        // 节与节之间留一口气，不然整章糊成一条
        u.postUtteranceDelay = item.en ? 0.12 : 0.22
        synth.speak(u)
    }

    /// 同一种语言里挑质量最好的那把嗓子：premium > enhanced > 默认。
    private static func systemVoice(_ lang: String) -> AVSpeechSynthesisVoice? {
        let all = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == lang }
        return all.first { $0.quality == .premium }
            ?? all.first { $0.quality == .enhanced }
            ?? AVSpeechSynthesisVoice(language: lang)
    }

    // MARK: 一章读完了

    private func chapterFinished() {
        verse = nil
        switch finish {
        case .stop:
            stop()
        case .loop, .next:
            // 结束和开始之间空 5 秒（Josh 2026-09-22 定）
            let w = DispatchWorkItem { [weak self] in
                guard let self, playing else { return }
                if finish == .loop, let s = source {
                    start(book: s.book, chapter: s.chapter, verses: s.verses, en: s.en, mode: s.mode)
                } else {
                    pendingNext = true
                }
            }
            waiting = w
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.gap, execute: w)
        }
    }

    private func session(on: Bool) {
        let s = AVAudioSession.sharedInstance()
        if on {
            // .spokenAudio：跟车载/播客一个语义；别人在放音乐时我们接管，不是混在一起念
            try? s.setCategory(.playback, mode: .spokenAudio)
            try? s.setActive(true)
        } else {
            try? s.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: AVSpeechSynthesizerDelegate

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        // 回调不保证在主线程，而这里改的全是 SwiftUI 正在观察的状态，必须回主线程
        DispatchQueue.main.async { [self] in
            index += 1
            if index < queue.count { speakCurrent() } else { chapterFinished() }
        }
    }

    // 被 stopSpeaking 打断时什么都不做 —— 推进队列的只有 didFinish
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {}
}

/// 底部工具条上的朗读按钮：点一下读/停，展开是声音、读完之后、语速。
struct ReadButton: View {
    @Environment(Store.self) private var store
    @AppStorage("bibleMode") private var bibleModeRaw = BibleMode.zh.rawValue
    var reader = Reader.shared
    let book: BookInfo
    let chapter: Int

    var body: some View {
        let here = reader.isReading(book.id, chapter)
        Menu {
            if here {
                Button(reader.paused ? tr("继续") : tr("暂停"),
                       systemImage: reader.paused ? "play.fill" : "pause.fill") { reader.toggle() }
                Button(tr("停止"), systemImage: "stop.fill") { reader.stop() }
            } else {
                Button(tr("朗读本章"), systemImage: "play.fill") { play() }
            }
            Picker(tr("声音"), selection: Binding(get: { reader.voice }, set: { reader.voice = $0 })) {
                ForEach(ReadVoice.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Picker(tr("读完之后"), selection: Binding(get: { reader.finish }, set: { reader.finish = $0 })) {
                ForEach(ReadFinish.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Picker(tr("语速"), selection: Binding(get: { reader.speed }, set: { reader.speed = $0 })) {
                Text(tr("慢")).tag(0.75)
                Text(tr("正常")).tag(1.0)
                Text(tr("快")).tag(1.25)
                Text(tr("更快")).tag(1.5)
            }
            if here, !reader.human, reader.voice == .human {
                // 回落了要说一声，不然会以为「真人」这个设置没生效
                Text(tr("这一章取不到录音，正在用系统语音"))
            }
        } label: {
            // 章页的工具都在导航栏右上角了（2026-09-22），所以这里只画一个图标
            Image(systemName: here ? (reader.paused ? "play.circle.fill" : "waveform") : "play.circle")
                .foregroundStyle(here ? Palette.clayD : Palette.ink2)
        } primaryAction: {
            here ? reader.toggle() : play()
        }
        .buttonStyle(.plain)
    }

    private func play() {
        let mode = BibleMode(rawValue: bibleModeRaw) ?? .zh
        reader.start(book: book, chapter: chapter,
                     verses: store.verses(book, chapter),
                     en: mode.showsEn ? store.parallelVerses(book, chapter) : [],
                     mode: mode)
    }
}


// MARK: - 听过的章存一份
//
// 不做整卷下载（那是几十上百 MB），只把**已经听过**的章留在本地：
// 第一次听是流式，同时后台把 mp3 存进 Caches；再听就是本地文件，没网也能听。
// 放 Caches 目录：磁盘紧张时系统可以自己回收，不占用户的「文稿」配额。

enum AudioCache {
    static let limitBytes: Int64 = 300 * 1024 * 1024   // 300MB 封顶，超了删最久没听的

    private static var dir: URL? {
        guard let base = try? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true) else { return nil }
        let d = base.appending(path: "chapter-audio")
        if !FileManager.default.fileExists(atPath: d.path) {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
        return d
    }

    /// 缓存好的文件；没有就返回 nil
    static func file(_ key: String) -> URL? {
        guard let u = dir?.appending(path: "\(key).mp3"),
              FileManager.default.fileExists(atPath: u.path) else { return nil }
        // 记一次「刚用过」，淘汰时按这个排
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: u.path)
        return u
    }

    /// 后台下一份存起来。下不动就算了，不影响当前播放。
    static func save(_ key: String, from remote: URL) {
        guard let d = dir else { return }
        let target = d.appending(path: "\(key).mp3")
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        URLSession.shared.downloadTask(with: remote) { tmp, resp, _ in
            guard let tmp, (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
            try? FileManager.default.moveItem(at: tmp, to: target)
            prune()
        }.resume()
    }

    static func size() -> Int64 {
        guard let d = dir, let items = try? FileManager.default.contentsOfDirectory(
            at: d, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return items.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    static func clear() {
        guard let d = dir else { return }
        try? FileManager.default.removeItem(at: d)
    }

    /// 超过上限就从最久没听的开始删
    private static func prune() {
        guard let d = dir,
              let items = try? FileManager.default.contentsOfDirectory(
                at: d, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        var total: Int64 = 0
        var rows: [(url: URL, size: Int64, at: Date)] = []
        for u in items {
            let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = Int64(v?.fileSize ?? 0)
            total += sz
            rows.append((u, sz, v?.contentModificationDate ?? .distantPast))
        }
        guard total > limitBytes else { return }
        for row in rows.sorted(by: { $0.at < $1.at }) {
            try? FileManager.default.removeItem(at: row.url)
            total -= row.size
            if total <= limitBytes { break }
        }
    }
}
