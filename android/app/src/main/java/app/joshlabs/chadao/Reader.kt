package app.joshlabs.chadao

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale

// MARK: - 朗读圣经（和 iOS 的 Speech.swift 同一套）
//
//   真人   和合本整章录音，FHL「闫大卫」版（media.fhl.net/unvdavid），直连原站。
//          逐节时间轴从 assets/timings.json 读，所以真人朗读也能跟着高亮、跟着滚。
//   系统   TextToSpeech 兜底：取不到录音（没网 / 404）或在读英文时用它。
//
// 读完之后干什么是设置：**默认读完停**，另有「重复本章」「接下一章」，中间一律空 5 秒。
// 听过的那一章会缓存在 cacheDir，下次没网也能听（不做整卷预下载）。

enum class ReadVoice(val label: String) { human(tr("真人朗读")), system(tr("系统语音")) }
enum class ReadFinish(val label: String) { stop(tr("读完停")), loop(tr("重复本章")), next(tr("接下一章")) }

class Reader(private val ctx: Context) {
    companion object {
        const val GAP_MS = 5_000L
        private const val CACHE_LIMIT = 300L * 1024 * 1024
        val bookNumber = mapOf(
            "GEN" to 1, "EXO" to 2, "LEV" to 3, "NUM" to 4, "DEU" to 5, "JOS" to 6, "JDG" to 7, "RUT" to 8,
            "1SA" to 9, "2SA" to 10, "1KI" to 11, "2KI" to 12, "1CH" to 13, "2CH" to 14, "EZR" to 15, "NEH" to 16,
            "EST" to 17, "JOB" to 18, "PSA" to 19, "PRO" to 20, "ECC" to 21, "SNG" to 22, "ISA" to 23, "JER" to 24,
            "LAM" to 25, "EZK" to 26, "DAN" to 27, "HOS" to 28, "JOL" to 29, "AMO" to 30, "OBA" to 31, "JON" to 32,
            "MIC" to 33, "NAM" to 34, "HAB" to 35, "ZEP" to 36, "HAG" to 37, "ZEC" to 38, "MAL" to 39, "MAT" to 40,
            "MRK" to 41, "LUK" to 42, "JHN" to 43, "ACT" to 44, "ROM" to 45, "1CO" to 46, "2CO" to 47, "GAL" to 48,
            "EPH" to 49, "PHP" to 50, "COL" to 51, "1TH" to 52, "2TH" to 53, "1TI" to 54, "2TI" to 55, "TIT" to 56,
            "PHM" to 57, "HEB" to 58, "JAS" to 59, "1PE" to 60, "2PE" to 61, "1JN" to 62, "2JN" to 63, "3JN" to 64,
            "JUD" to 65, "REV" to 66,
        )
        fun humanUrl(bookId: String, chapter: Int): String? {
            val n = bookNumber[bookId] ?: return null
            return "https://media.fhl.net/unvdavid/$n/${n}_%03d.mp3".format(chapter)
        }
    }

    private val prefs = ctx.getSharedPreferences("settings", Context.MODE_PRIVATE)
    private val scope = CoroutineScope(Dispatchers.Main)

    var playing by mutableStateOf(false); private set
    var paused by mutableStateOf(false); private set
    var verse by mutableStateOf<Int?>(null); private set
    var bookId by mutableStateOf<String?>(null); private set
    var chapter by mutableStateOf(0); private set
    var human by mutableStateOf(false); private set
    /** 一章读完、设了「接下一章」——章页看到它就翻页 */
    var pendingNext by mutableStateOf(false)
    var positionSec by mutableStateOf(0.0)
        private set
    var durationSec by mutableStateOf(0.0)
        private set
    private var externalMode = false

    var speed: Float = prefs.getFloat("readSpeed", 1f)
        set(v) { field = v; prefs.edit().putFloat("readSpeed", v).apply(); applySpeed() }
    var voice: ReadVoice = runCatching { ReadVoice.valueOf(prefs.getString("readVoice", null) ?: "human") }.getOrDefault(ReadVoice.human)
        set(v) { field = v; prefs.edit().putString("readVoice", v.name).apply() }
    var finish: ReadFinish = runCatching { ReadFinish.valueOf(prefs.getString("readFinish", null) ?: "stop") }.getOrDefault(ReadFinish.stop)
        set(v) { field = v; prefs.edit().putString("readFinish", v.name).apply() }

    private var player: MediaPlayer? = null
    private var ticker: Job? = null
    private var waiting: Job? = null
    private var timings: List<Double> = emptyList()
    private val audioManager by lazy { ctx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager }
    private var focusRequest: AudioFocusRequest? = null

    private val speechAudioAttrs: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()

    private fun requestFocus() {
        val mgr = audioManager ?: return
        val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(speechAudioAttrs)
            .setOnAudioFocusChangeListener { change ->
                if (change == AudioManager.AUDIOFOCUS_LOSS || change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) {
                    pause()
                }
            }
            .build()
        focusRequest = req
        runCatching { mgr.requestAudioFocus(req) }
    }

    private fun abandonFocus() {
        val mgr = audioManager ?: return
        val req = focusRequest ?: return
        runCatching { mgr.abandonAudioFocusRequest(req) }
        focusRequest = null
    }

    private var tts: TextToSpeech? = null
    private var queue: List<Triple<Int, String, Boolean>> = emptyList()
    private var index = 0
    private var source: Source? = null

    private data class Source(val book: BookInfo, val chapter: Int, val zh: List<String>, val en: List<String>, val mode: BibleMode)

    fun isReading(bookId: String, chapter: Int) = playing && this.bookId == bookId && this.chapter == chapter

    fun start(store: Store, book: BookInfo, chapter: Int, mode: BibleMode) {
        quiet()
        val zh = store.verses(book, chapter)
        val en = if (mode.showsEn) store.parallelVerses(book, chapter) else emptyList()
        source = Source(book, chapter, zh, en, mode)
        bookId = book.id
        this.chapter = chapter
        playing = true
        paused = false
        verse = null
        timings = store.timings["${book.id}-$chapter"].orEmpty()

        val url = if (voice == ReadVoice.human && mode != BibleMode.en) humanUrl(book.id, chapter) else null
        if (url != null) {
            human = true
            playHuman(url, "${book.id}-$chapter")
        } else {
            human = false
            speakChapter()
        }
    }

    /** 播放任意 HTTPS 音频流（有声书/讲道/课程音频），支持后台与进度跳转 */
    fun startExternalAudio(url: String, bookIdArg: String? = null, chapterArg: Int = 0, seekSec: Double = 0.0) {
        quiet()
        source = null
        bookId = bookIdArg?.takeIf { it.isNotBlank() }
        chapter = chapterArg
        playing = true
        paused = false
        human = true
        externalMode = true
        verse = null
        timings = emptyList()

        val mp = MediaPlayer().apply { setAudioAttributes(speechAudioAttrs) }
        player = mp
        requestFocus()
        scope.launch {
            val ok = withContext(Dispatchers.IO) {
                runCatching {
                    mp.setDataSource(url)
                    mp.prepare()
                }.isSuccess
            }
            if (!ok || player !== mp) { stop(); return@launch }
            durationSec = runCatching { mp.duration / 1000.0 }.getOrDefault(0.0).coerceAtLeast(0.0)
            if (seekSec > 0) {
                runCatching { mp.seekTo((seekSec * 1000.0).toInt()) }
            }
            mp.setOnCompletionListener { stop() }
            mp.start()
            applySpeed()
            ticker = scope.launch {
                while (playing && human && externalMode) {
                    delay(500)
                    positionSec = runCatching { mp.currentPosition / 1000.0 }.getOrDefault(positionSec).coerceAtLeast(0.0)
                }
            }
        }
    }

    fun seekTo(seconds: Double) {
        val mp = player ?: return
        val targetSec = seconds.coerceAtLeast(0.0)
        runCatching {
            mp.seekTo((targetSec * 1000.0).toInt())
            positionSec = targetSec
        }
    }

    fun toggle() = if (paused) resume() else pause()

    fun pause() {
        if (!playing || paused) return
        paused = true
        waiting?.cancel()
        if (human) runCatching { player?.pause() } else tts?.stop()
        abandonFocus()
    }

    fun resume() {
        if (!playing || !paused) return
        paused = false
        requestFocus()
        if (human) { runCatching { player?.start() }; applySpeed() } else speakFrom(index)
    }

    fun stop() {
        playing = false
        paused = false
        human = false
        verse = null
        pendingNext = false
        source = null
        quiet()
    }

    private fun quiet() {
        waiting?.cancel(); waiting = null
        ticker?.cancel(); ticker = null
        runCatching { player?.stop() }
        runCatching { player?.release() }
        player = null
        tts?.stop()
        abandonFocus()
        queue = emptyList()
        index = 0
        externalMode = false
        positionSec = 0.0
        durationSec = 0.0
    }

    // —— 真人录音 ——

    private fun playHuman(url: String, key: String) {
        val cached = cacheFile(key).takeIf { it.exists() }
        val mp = MediaPlayer().apply { setAudioAttributes(speechAudioAttrs) }
        player = mp
        requestFocus()
        scope.launch {
            val ok = withContext(Dispatchers.IO) {
                runCatching {
                    mp.setDataSource(cached?.absolutePath ?: url)
                    mp.prepare()
                }.isSuccess
            }
            if (!ok) { fallbackToSystem(); return@launch }
            mp.setOnCompletionListener { chapterFinished() }
            mp.start()
            applySpeed()
            if (cached == null) cacheInBackground(url, key)
            ticker = scope.launch {
                while (playing && human) {
                    delay(250)
                    val pos = runCatching { mp.currentPosition / 1000.0 }.getOrNull() ?: continue
                    verseAt(pos)?.let { if (verse != it) verse = it }
                }
            }
        }
    }

    private fun verseAt(seconds: Double): Int? {
        if (timings.isEmpty()) return null
        var lo = 0; var hi = timings.lastIndex; var found = 0
        while (lo <= hi) {
            val mid = (lo + hi) / 2
            if (timings[mid] <= seconds) { found = mid; lo = mid + 1 } else hi = mid - 1
        }
        return minOf(found + 1, timings.size - 1)
    }

    private fun fallbackToSystem() {
        if (!playing) return
        quiet()
        human = false
        speakChapter()
    }

    private fun applySpeed() {
        val mp = player ?: return
        runCatching {
            if (mp.isPlaying) mp.playbackParams = mp.playbackParams.setSpeed(speed)
        }
        tts?.setSpeechRate(speed)
    }

    // —— 听过的章留一份 ——

    private fun cacheDir(): File = File(ctx.cacheDir, "chapter-audio").apply { mkdirs() }
    private fun cacheFile(key: String) = File(cacheDir(), "$key.mp3").also {
        if (it.exists()) it.setLastModified(System.currentTimeMillis())
    }

    private fun cacheInBackground(url: String, key: String) {
        scope.launch(Dispatchers.IO) {
            runCatching {
                val target = File(cacheDir(), "$key.mp3")
                if (target.exists()) return@runCatching
                val tmp = File(cacheDir(), "$key.part")
                (URL(url).openConnection() as HttpURLConnection).run {
                    connectTimeout = 15000; readTimeout = 30000
                    if (responseCode == 200) inputStream.use { ins -> tmp.outputStream().use { ins.copyTo(it) } }
                    disconnect()
                }
                if (tmp.exists() && tmp.length() > 0) tmp.renameTo(target) else tmp.delete()
                prune()
            }
        }
    }

    private fun prune() {
        val files = cacheDir().listFiles().orEmpty().filter { it.name.endsWith(".mp3") }
        var total = files.sumOf { it.length() }
        if (total <= CACHE_LIMIT) return
        for (f in files.sortedBy { it.lastModified() }) {
            total -= f.length(); f.delete()
            if (total <= CACHE_LIMIT) break
        }
    }

    // —— 系统语音 ——

    private fun speakChapter() {
        val s = source ?: return
        val q = mutableListOf<Triple<Int, String, Boolean>>()
        s.zh.forEachIndexed { i, t ->
            if (s.mode.showsZh && t.isNotBlank()) q.add(Triple(i + 1, t, false))
            if (s.mode.showsEn) s.en.getOrNull(i)?.takeIf { it.isNotBlank() }?.let { q.add(Triple(i + 1, it, true)) }
        }
        queue = q
        index = 0
        if (q.isEmpty()) { stop(); return }
        ensureTts { speakFrom(0) }
    }

    private fun ensureTts(then: () -> Unit) {
        if (tts != null) { then(); return }
        tts = TextToSpeech(ctx) { status ->
            if (status != TextToSpeech.SUCCESS) { stop(); return@TextToSpeech }
            tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(id: String?) {}
                override fun onDone(id: String?) {
                    scope.launch {
                        if (!playing || paused) return@launch
                        index += 1
                        if (index < queue.size) speakFrom(index) else chapterFinished()
                    }
                }
                @Deprecated("deprecated") override fun onError(id: String?) {}
            })
            tts?.setSpeechRate(speed)
            then()
        }
    }

    private fun speakFrom(i: Int) {
        val item = queue.getOrNull(i) ?: return
        verse = item.first
        tts?.language = if (item.third) Locale.US else Locale.SIMPLIFIED_CHINESE
        tts?.speak(item.second, TextToSpeech.QUEUE_FLUSH, null, "v$i")
    }

    // —— 一章读完 ——

    private fun chapterFinished() {
        verse = null
        when (finish) {
            ReadFinish.stop -> stop()
            ReadFinish.loop, ReadFinish.next -> {
                waiting = scope.launch {
                    delay(GAP_MS)      // 结束和开始之间空 5 秒
                    if (!playing) return@launch
                    val s = source
                    if (finish == ReadFinish.loop && s != null) {
                        quiet()
                        timings = timings
                        val url = if (voice == ReadVoice.human && s.mode != BibleMode.en) humanUrl(s.book.id, s.chapter) else null
                        if (url != null) { human = true; playHuman(url, "${s.book.id}-${s.chapter}") }
                        else { human = false; speakChapter() }
                    } else {
                        pendingNext = true
                    }
                }
            }
        }
    }
}
