package app.joshlabs.chadao

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*
import java.net.HttpURLConnection
import java.net.URL

// MARK: - 账号与云端同步（和 iOS 的 Account*.swift / Sync.swift 对齐）
//
// 账号层走 AskBible 的 askbible-sync Worker（查到 D-46，2026-12-01 起不再直连 Supabase），和 AskBible 同一套账号。
// 邮箱登录按 JoshLabs 标准：发登录邮件 → 屏幕显示配对数 → 邮件里点「确认登录」再点对数字 → 这里 2 秒轮询自动登进；6 位码兜底。
// 同步的是整份 UserData：先拉下来合并（同条记录取 updated 晚的），再把合并后的整份写回 /v1/sync/chadao。

object Api {
    const val url = "https://sync.askbible.me"
    const val app = "chadao"

    /** 一次 HTTP：返回 (状态码, 响应体)；断网状态码 0 */
    fun request(path: String, method: String = "GET", token: String? = null, body: String? = null): Pair<Int, String> {
        val conn = (URL(url + path).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 15000
            readTimeout = 40000
            setRequestProperty("Accept", "application/json")
            token?.let { setRequestProperty("Authorization", "Bearer $it") }
            if (body != null) {
                setRequestProperty("Content-Type", "application/json")
                doOutput = true
            }
        }
        return runCatching {
            if (body != null) conn.outputStream.use { it.write(body.toByteArray()) }
            val code = conn.responseCode
            val text = (if (code in 200..299) conn.inputStream else conn.errorStream)
                ?.bufferedReader()?.use { it.readText() }.orEmpty()
            conn.disconnect()
            code to text
        }.getOrElse { 0 to "network" }
    }
}

/** 发登录邮件的结果：pendingId / pick 旧服务端没有时为 null（只能填码） */
data class SendResult(val error: String?, val pendingId: String? = null, val pick: Int? = null)

enum class LinkPoll { DONE, PENDING, EXPIRED }

class Account(private val ctx: Context) {
    private val prefs = ctx.getSharedPreferences("settings", Context.MODE_PRIVATE)
    private val KEY = "chadao.member-session.v1"

    var email by androidx.compose.runtime.mutableStateOf<String?>(null); private set
    var name by androidx.compose.runtime.mutableStateOf<String?>(null); private set
    var userId by androidx.compose.runtime.mutableStateOf<String?>(null); private set
    private var token: String? = null

    val signedIn: Boolean get() = userId != null

    private val deviceId: String by lazy {
        prefs.getString("chadao.device-id", null) ?: java.util.UUID.randomUUID().toString().also {
            prefs.edit().putString("chadao.device-id", it).apply()
        }
    }

    init { load() }

    private fun load() {
        val raw = prefs.getString(KEY, null) ?: return
        runCatching {
            val o = Json.parseToJsonElement(raw).jsonObject
            // 旧版存的是 Supabase 会话（带 refreshToken）：askbible-sync 不认，直接清掉让他重登
            if (o["refreshToken"] != null) { prefs.edit().remove(KEY).apply(); return }
            token = o["sessionToken"]?.jsonPrimitive?.contentOrNull
            val u = o["user"]?.jsonObject
            userId = u?.get("id")?.jsonPrimitive?.contentOrNull
            email = u?.get("email")?.jsonPrimitive?.contentOrNull
            name = u?.get("name")?.jsonPrimitive?.contentOrNull
        }
    }

    private fun persist(access: String?, id: String?, mail: String?, displayName: String?, expiresAt: String = "") {
        token = access; userId = id; email = mail
        name = displayName?.takeIf { it.isNotBlank() && it != mail } ?: mail?.substringBefore('@')
        if (access == null || id == null) { prefs.edit().remove(KEY).apply(); return }
        val o = buildJsonObject {
            put("sessionToken", access)
            put("expiresAt", expiresAt)
            putJsonObject("user") {
                put("id", id); put("email", mail ?: ""); put("name", name ?: "")
            }
        }
        prefs.edit().putString(KEY, o.toString()).apply()
    }

    fun accessToken(): String? = token

    fun applyExternalSession(access: String, id: String, mail: String, displayName: String?, expiresAt: String = "") {
        persist(access, id, mail, displayName, expiresAt)
    }

    private fun errCode(text: String): String =
        runCatching { Json.parseToJsonElement(text).jsonObject["code"]?.jsonPrimitive?.contentOrNull }.getOrNull().orEmpty()

    /** 200 { sessionToken, expiresAt, user } → 本机会话 */
    private fun applySession(text: String): Boolean = runCatching {
        val o = Json.parseToJsonElement(text).jsonObject
        val t = o["sessionToken"]?.jsonPrimitive?.contentOrNull ?: return false
        val u = o["user"]?.jsonObject ?: return false
        persist(t, u["id"]?.jsonPrimitive?.contentOrNull, u["email"]?.jsonPrimitive?.contentOrNull,
                u["name"]?.jsonPrimitive?.contentOrNull, o["expiresAt"]?.jsonPrimitive?.contentOrNull ?: "")
        userId != null
    }.getOrDefault(false)

    /** 发登录邮件（确认按钮 + 6 位码；没注册过的邮箱第一次登进就建号） */
    suspend fun sendCode(mail: String): SendResult = withContext(Dispatchers.IO) {
        val (code, text) = Api.request("/v1/auth/otp/send", "POST", body = buildJsonObject {
            put("email", mail.trim().lowercase()); put("app", Api.app); put("locale", Lang.code); put("link", true)
        }.toString())
        when {
            code in 200..299 -> runCatching {
                val o = Json.parseToJsonElement(text).jsonObject
                SendResult(null, o["pendingId"]?.jsonPrimitive?.contentOrNull, o["pick"]?.jsonPrimitive?.intOrNull)
            }.getOrDefault(SendResult(null))
            code == 0 -> SendResult(tr("网络连接失败，请稍后再试。"))
            code == 429 -> SendResult(tr("发得太频繁了，等一分钟再试。"))
            code == 400 -> SendResult(tr("邮箱格式不对"))
            else -> SendResult(tr("发送失败（{0}）", code))
        }
    }

    /** 6 位码兜底 */
    suspend fun signInWithCode(mail: String, code: String): String? = withContext(Dispatchers.IO) {
        val (status, text) = Api.request("/v1/auth/otp/verify", "POST", body = buildJsonObject {
            put("email", mail.trim().lowercase()); put("code", code.trim())
            put("deviceId", deviceId); put("platform", "android"); put("locale", Lang.code)
        }.toString())
        when {
            status in 200..299 && applySession(text) -> null
            status == 0 -> tr("网络连接失败，请稍后再试。")
            status == 401 || errCode(text).startsWith("otp_") -> tr("验证码不对或已过期，重新发一个。")
            else -> tr("登录失败（{0}）", status)
        }
    }

    /** 轮询一次邮件确认（409 等确认 / 401 已失效 / 200 登进；断网当作还在等） */
    suspend fun pollEmailLink(pendingId: String): LinkPoll = withContext(Dispatchers.IO) {
        val (status, text) = Api.request("/v1/auth/otp/verify", "POST", body = buildJsonObject {
            put("pendingId", pendingId); put("deviceId", deviceId); put("platform", "android"); put("locale", Lang.code)
        }.toString())
        when {
            status in 200..299 && applySession(text) -> LinkPoll.DONE
            status == 401 || status == 400 -> LinkPoll.EXPIRED
            else -> LinkPoll.PENDING
        }
    }

    /** 启动后校验：会话作废就清掉；断网保留 */
    suspend fun verifyRemote() = withContext(Dispatchers.IO) {
        val t = token ?: return@withContext
        val (status, text) = Api.request("/v1/auth/session", token = t)
        if (status == 401) { persist(null, null, null, null); return@withContext }
        if (status == 200) runCatching {
            val o = Json.parseToJsonElement(text).jsonObject
            val u = o["user"]!!.jsonObject
            persist(t, u["id"]?.jsonPrimitive?.contentOrNull, u["email"]?.jsonPrimitive?.contentOrNull,
                    u["name"]?.jsonPrimitive?.contentOrNull, o["expiresAt"]?.jsonPrimitive?.contentOrNull ?: "")
        }
    }

    fun signOut() {
        token?.let { t -> Thread { Api.request("/v1/auth/logout", "POST", token = t) }.start() }
        persist(null, null, null, null)
    }

    /** 删除账号：askbible-sync 删账号、会话和查到同步文档（与 AskBible 共用账号，两边一起没了） */
    suspend fun deleteAccount(): String? = withContext(Dispatchers.IO) {
        val t = token ?: return@withContext tr("尚未登录")
        val (status, _) = Api.request("/v1/auth/account", "DELETE", token = t)
        if (status in 200..299) { persist(null, null, null, null); null }
        else if (status == 0) tr("网络连接失败，请稍后再试。") else tr("删除失败（{0}）", status)
    }
}

/** 云端同步：先拉下来合并，再把合并后的整份写回 */
class Sync(private val ctx: Context) {
    var state by androidx.compose.runtime.mutableStateOf("")
    var busy by androidx.compose.runtime.mutableStateOf(false)
    private val prefs = ctx.getSharedPreferences("settings", Context.MODE_PRIVATE)

    val lastSync: Long get() = prefs.getLong("lastSyncAt", 0)

    suspend fun sync(account: Account, user: UserData) = withContext(Dispatchers.IO) {
        if (account.userId == null) return@withContext
        val token = account.accessToken() ?: return@withContext
        busy = true
        state = tr("正在同步…")

        val (code, text) = Api.request("/v1/sync/chadao", token = token)
        if (code == 401 || code == 403) { state = tr("登录已过期，请重新登录"); busy = false; return@withContext }
        if (code == 0) { state = tr("网络连接失败，请稍后再试。"); busy = false; return@withContext }
        // 云端是 iOS 形状（旧版安卓推的列表形状也认），见 CloudShape.kt。
        // 云端有数据却解不开时**不推**——以前这里静默失败后照推，把 iPhone 那份整份盖掉了（OPEN-ITEMS #46）。
        val pulled = runCatching {
            if (code !in 200..299) error("HTTP $code")
            val doc = Json.parseToJsonElement(text).jsonObject["doc"]
            (doc as? JsonObject)?.get("blobs")?.jsonObject?.get("userdata")?.let { blob ->
                val remote = CloudShape.decode(blob)
                withContext(Dispatchers.Main) { user.merge(remote) }
            }
        }
        if (pulled.isFailure) { state = tr("云端数据读不懂，已暂停同步"); busy = false; return@withContext }

        val payload = buildJsonObject {
            put("revision", java.util.UUID.randomUUID().toString())
            putJsonObject("blobs") {
                put("userdata", CloudShape.encode(user.snapshot()))
            }
        }
        val (up, _) = Api.request("/v1/sync/chadao", "PUT", token = token, body = payload.toString())
        state = if (up in 200..299) {
            prefs.edit().putLong("lastSyncAt", System.currentTimeMillis()).apply()
            tr("同步好了")
        } else if (up == 0) tr("网络连接失败，请稍后再试。") else tr("同步失败（{0}）", up)
        busy = false
    }

    fun forget() {
        prefs.edit().remove("lastSyncAt").apply()
        state = ""
    }
}

// MARK: 账号页

@Composable
fun AccountScreen() {
    val user = LocalUser.current
    val nav = LocalNav.current
    val account = LocalAccount.current
    val sync = LocalSync.current
    val scope = rememberCoroutineScope()

    var mail by remember { mutableStateOf(account.email ?: "") }
    var code by remember { mutableStateOf("") }
    var sent by remember { mutableStateOf(false) }
    var pendingId by remember { mutableStateOf<String?>(null) }
    var pick by remember { mutableStateOf<Int?>(null) }
    // 有配对数字 = 只走「确认登录」，邮件里没有验证码（JOSHUA 2026-12-02）；只有审核演示账号才露验证码框
    var linkOnly by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }

    // 原窗口每 2 秒问一次：确认了就登进；链接失效就停，提示填码或重发
    LaunchedEffect(pendingId) {
        val pid = pendingId ?: return@LaunchedEffect
        while (true) {
            kotlinx.coroutines.delay(2000)
            when (account.pollEmailLink(pid)) {
                LinkPoll.PENDING -> continue
                LinkPoll.EXPIRED -> { pendingId = null; pick = null; error = if (linkOnly) tr("确认链接已失效，请重新发一个") else tr("确认链接已失效，请输入验证码或重发"); return@LaunchedEffect }
                LinkPoll.DONE -> { code = ""; sent = false; pendingId = null; pick = null; error = null; sync.sync(account, user); return@LaunchedEffect }
            }
        }
    }

    Column(Modifier.fillMaxSize()) {
        Bar(tr("账号"))
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState())
                   .padding(horizontal = 20.dp).padding(bottom = 100.dp),
               verticalArrangement = Arrangement.spacedBy(Gap.row.dp)) {

            if (account.signedIn) {
                Column(Modifier.card(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(account.name ?: tr("已登录"), fontSize = 18.sp, fontWeight = FontWeight.SemiBold,
                         color = Palette.ink, fontFamily = Song)
                    Text(account.email.orEmpty(), fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
                }
                Column(Modifier.card(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(tr("云端同步"), fontSize = 16.sp, fontWeight = FontWeight.SemiBold,
                             color = Palette.ink, fontFamily = Ming)
                        Spacer(Modifier.weight(1f))
                        Button(onClick = { scope.launch { sync.sync(account, user) } },
                               enabled = !sync.busy,
                               colors = ButtonDefaults.buttonColors(containerColor = Palette.clay)) {
                            Text(if (sync.busy) tr("同步中…") else tr("立即同步"), color = Palette.onClay)
                        }
                    }
                    Text(sync.state.ifEmpty {
                        // 日期格式串是格式不是文案，跟着语言分两套，别进 i18n 表
                        if (sync.lastSync > 0) tr("上次同步：") + java.text.SimpleDateFormat(
                            if (Lang.isEnglish) "MMM d, HH:mm" else "M月d日 HH:mm",
                            if (Lang.isEnglish) java.util.Locale.US else java.util.Locale.CHINA,
                        ).format(java.util.Date(sync.lastSync)) else tr("还没同步过")
                    }, fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
                    Text(tr("收藏、笔记、重点、查经日程、小组名单都在同步范围内。同一条记录以改得晚的那份为准。"),
                         fontSize = 12.sp, color = Palette.ink2, fontFamily = Song)
                }
                Row(Modifier.card(pad = 13).clickable {
                    account.signOut(); sync.forget()
                }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                    Icon(Icons.Filled.Logout, null, tint = Palette.ink)
                    Text(tr("退出登录"), fontSize = 16.sp, color = Palette.ink, fontFamily = Song)
                }
                TextButton(onClick = { confirmDelete = true }) {
                    Text(tr("删除账号"), fontSize = 12.sp, color = Palette.ink2)
                }
            } else {
                Column(Modifier.card(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(tr("登录"), fontSize = 18.sp, fontWeight = FontWeight.SemiBold,
                         color = Palette.ink, fontFamily = Ming)
                    Text(tr("不登录也能用全部功能。登录之后，收藏、笔记、重点、查经日程、小组名单会同步到云端，换设备接着用。"),
                         fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
                }

                Column(Modifier.card(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(if (sent) tr("登录邮件已发到 {0}", mail) else tr("不用设密码，在邮件里点确认就能登录。"),
                         fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
                    OutlinedTextField(mail, { mail = it }, label = { Text(tr("邮箱")) },
                                      enabled = !sent, singleLine = true, modifier = Modifier.fillMaxWidth(),
                                      keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(
                                          keyboardType = KeyboardType.Email))
                    if (sent && pick != null) Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally,
                                                     verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text("%02d".format(pick), fontSize = 44.sp, fontWeight = FontWeight.Bold, color = Palette.ink)
                        Text(tr("在邮件里点「确认登录」，再点这个数字"), fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
                    }
                    if (sent && !linkOnly) {
                        Text(tr("或者输入验证码"), fontSize = 12.sp, color = Palette.ink2, fontFamily = Song)
                        OutlinedTextField(code, { code = it }, label = { Text(tr("6 位验证码")) },
                                          singleLine = true, modifier = Modifier.fillMaxWidth(),
                                          keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(
                                              keyboardType = KeyboardType.NumberPassword))
                    }
                    if (!(sent && linkOnly)) Button(onClick = {
                        scope.launch {
                            busy = true
                            error = null
                            if (!sent) {
                                val r = account.sendCode(mail)
                                error = r.error
                                if (r.error == null) { sent = true; pendingId = r.pendingId; pick = r.pick; linkOnly = r.pick != null }
                            } else {
                                error = account.signInWithCode(mail, code)
                                if (error == null) { code = ""; sent = false; pendingId = null; pick = null; sync.sync(account, user) }
                            }
                            busy = false
                        }
                    }, Modifier.fillMaxWidth().height(48.dp),
                       enabled = !busy && (if (sent) code.length >= 6 else mail.contains("@")),
                       colors = ButtonDefaults.buttonColors(containerColor = Palette.clay)) {
                        Text(if (busy) tr("稍等…") else if (sent) tr("登录") else tr("发送登录邮件"),
                             fontSize = 16.sp, color = Palette.onClay, fontFamily = Song)
                    }
                    if (sent) Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        TextButton(onClick = { sent = false; code = ""; pendingId = null; pick = null; linkOnly = false }) { Text(tr("换个邮箱"), color = Palette.amberD) }
                        TextButton(onClick = {
                            scope.launch {
                                busy = true
                                val r = account.sendCode(mail)
                                error = r.error
                                if (r.error == null) { pendingId = r.pendingId; pick = r.pick; linkOnly = r.pick != null }
                                busy = false
                            }
                        }) { Text(tr("重新发一个"), color = Palette.amberD) }
                    }
                }

                TextButton(onClick = { nav.pop() }, Modifier.fillMaxWidth()) {
                    Text(tr("先不登录，直接用"), fontSize = 14.sp, color = Palette.ink2, fontFamily = Song)
                }
            }

            error?.let { Text(it, fontSize = 14.sp, color = Palette.clayD, fontFamily = Song) }
        }
    }

    if (confirmDelete) AlertDialog(
        onDismissRequest = { confirmDelete = false },
        title = { Text(tr("删除账号？")) },
        text = { Text(tr("删掉之后这个账号就没了，云端数据不能恢复，用同一个账号的其它 App 也会一起登出。这台设备上已有的笔记、收藏不受影响。")) },
        confirmButton = {
            TextButton(onClick = {
                scope.launch { error = account.deleteAccount(); sync.forget(); confirmDelete = false }
            }) { Text(tr("删除"), color = Palette.clayD) }
        },
        dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(tr("取消")) } },
        containerColor = Palette.card,
    )
}
