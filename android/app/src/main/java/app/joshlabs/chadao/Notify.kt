package app.joshlabs.chadao

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat

// MARK: - 查经提醒（和 iOS 的 Notify.swift 对齐）
//
// 每次聚会挂四条：提前 3 天 / 2 天 / 1 天（备课提醒，Josh 2026-09-22 定）+ 当天提前 N 分钟。
// 轮到谁带写进正文，一眼知道这次是不是自己。
//
// 用 AlarmManager 的**非精确**闹钟：提醒早几分钟晚几分钟无所谓，
// 用精确闹钟要额外权限（SCHEDULE_EXACT_ALARM），不值得。

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val title = intent.getStringExtra("title") ?: return
        val body = intent.getStringExtra("body").orEmpty()
        val id = intent.getIntExtra("id", 0)
        PlanNotify.ensureChannel(ctx)
        val open = PendingIntent.getActivity(
            ctx, id, Intent(ctx, MainActivity::class.java).apply {
                val route = intent.getStringExtra("route")
                if (!route.isNullOrBlank()) data = android.net.Uri.parse("chadao://open?route=" + android.net.Uri.encode(route))
            },
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val n = NotificationCompat.Builder(ctx, PlanNotify.CHANNEL)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        runCatching {
            NotificationManagerCompatSafe(ctx).notify(id, n)
        }
    }
}

private fun NotificationManagerCompatSafe(ctx: Context) =
    androidx.core.app.NotificationManagerCompat.from(ctx)

class BootReminderReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        PlanNotify.rescheduleSavedWebNotifications(ctx)
        runCatching { PlanNotify.refresh(ctx, UserData(ctx)) }
    }
}

object PlanNotify {
    const val CHANNEL = "chadao-plan"
    private const val PREF_IDS = "notifyIds"
    /** 一次聚会四条，iOS 那边封顶 56 条；安卓没有硬上限，但也没必要挂太多 */
    private const val PER_PLAN = 6
    private val AHEAD_DAYS = listOf(3, 2, 1)

    fun ensureChannel(ctx: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val mgr = ctx.getSystemService(NotificationManager::class.java)
        if (mgr.getNotificationChannel(CHANNEL) == null) {
            mgr.createNotificationChannel(
                NotificationChannel(CHANNEL, tr("查经提醒"), NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = tr("聚会前的备课提醒和当天提醒")
                })
        }
    }

    /** 按现在的排期重挂全部提醒。改排期、打勾、删排期、App 启动时都调它。 */
    fun refresh(ctx: Context, user: UserData) {
        ensureChannel(ctx)
        val am = ctx.getSystemService(AlarmManager::class.java) ?: return
        val prefs = ctx.getSharedPreferences("settings", Context.MODE_PRIVATE)

        // 先撤掉上一轮挂的
        prefs.getStringSet(PREF_IDS, emptySet()).orEmpty().forEach { s ->
            s.toIntOrNull()?.let { id ->
                am.cancel(PendingIntent.getBroadcast(ctx, id, Intent(ctx, ReminderReceiver::class.java),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            }
        }

        val now = System.currentTimeMillis()
        val ids = mutableSetOf<String>()
        for (p in user.planList.filter { it.remindOn }) {
            val coming = PlanCal.sessions(p).filter { !it.done && it.date > now }.take(PER_PLAN)
            for (s in coming) {
                val who = s.leaderName?.let { tr("，这次 {0} 带", it) } ?: ""
                for (d in AHEAD_DAYS) {
                    val at = s.date - d * 24L * 3600 * 1000
                    if (at <= now) continue
                    schedule(ctx, am, at,
                             if (d == 1) tr("明天查经：{0}", s.chapterLabel) else tr("{0} 天后查经：{1}", d, s.chapterLabel),
                             tr("{0} · 第 {1}/{2} 次 · {3}{4}，该备课了", p.name, s.index, s.total, p.timeRangeLabel, who), ids)
                }
                val dayOf = s.date - p.remindAheadMinutes * 60_000L
                if (dayOf > now) {
                    val label = if (p.remindAheadMinutes % 60 == 0) tr("{0} 小时后", p.remindAheadMinutes / 60)
                                else tr("{0} 分钟后", p.remindAheadMinutes)
                    schedule(ctx, am, dayOf, tr("{0} 查经：{1}", label, s.chapterLabel),
                             tr("{0} · 第 {1}/{2} 次{3}", p.name, s.index, s.total, who), ids)
                }
            }
        }
        prefs.edit().putStringSet(PREF_IDS, ids).apply()
    }

    private fun schedule(ctx: Context, am: AlarmManager, at: Long, title: String, body: String,
                         ids: MutableSet<String>) {
        val id = (title + body + at).hashCode() and 0x7FFFFFFF
        val pi = PendingIntent.getBroadcast(ctx, id,
            Intent(ctx, ReminderReceiver::class.java).apply {
                putExtra("title", title); putExtra("body", body); putExtra("id", id)
            },
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        runCatching { am.set(AlarmManager.RTC_WAKEUP, at, pi) }
        ids += id.toString()
    }

    fun rescheduleSavedWebNotifications(ctx: Context) {
        val nPrefs = ctx.getSharedPreferences("chadao_web_notify_prefs", Context.MODE_PRIVATE)
        val raw = nPrefs.getString("cd_web_notify_payload", null) ?: return
        val items = runCatching { org.json.JSONArray(raw) }.getOrNull() ?: return
        ensureChannel(ctx)
        val am = ctx.getSystemService(AlarmManager::class.java) ?: return
        val now = System.currentTimeMillis()
        val newIds = mutableListOf<Int>()
        for (i in 0 until items.length()) {
            val obj = items.optJSONObject(i) ?: continue
            val title = obj.optString("title", "").trim()
            val body = obj.optString("body", "").trim()
            val at = obj.optLong("timestampMs", 0L)
            if (title.isEmpty() || at <= now) continue
            val route = obj.optString("route", "").takeIf { ChaDaoDeepLinkParser.isSafeRoute(it) }
            val nid = (title + body + at).hashCode() and 0x7FFFFFFF
            val intent = Intent(ctx, ReminderReceiver::class.java).apply {
                putExtra("title", title)
                putExtra("body", body)
                putExtra("id", nid)
                if (route != null) putExtra("route", route)
            }
            val pi = PendingIntent.getBroadcast(
                ctx,
                nid,
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            runCatching { am.set(AlarmManager.RTC_WAKEUP, at, pi) }
            newIds.add(nid)
        }
        nPrefs.edit().putString("cd_web_notify_ids", newIds.joinToString(",")).apply()
    }
}
