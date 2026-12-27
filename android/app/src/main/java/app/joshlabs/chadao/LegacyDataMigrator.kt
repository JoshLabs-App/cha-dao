// 用途：旧版原生 Android 用户数据（userdata.json 与偏好设置）一次性无损迁移给轻壳内核。
package app.joshlabs.chadao

import android.content.Context
import org.json.JSONObject
import java.io.File

object LegacyDataMigrator {
    private const val PREF_PACK = "chadao_pack_prefs"
    private const val KEY_MIGRATED_AT = "legacy_migrated_at"

    /**
     * 读取旧版原生 filesDir/userdata.json 及 settings / chadao 偏好设置，
     * 供轻壳内核在首次启动时一次性无损合并进 IndexedDB / localStorage。
     * 原文件保留不删，防止意外回退丢数据。
     */
    fun exportForKernel(context: Context, force: Boolean = false): JSONObject {
        val packPrefs = context.getSharedPreferences(PREF_PACK, Context.MODE_PRIVATE)
        val migratedAt = packPrefs.getLong(KEY_MIGRATED_AT, 0L)
        if (!force && migratedAt > 0L) {
            return JSONObject()
                .put("imported", false)
                .put("alreadyMigrated", true)
                .put("migratedAt", migratedAt)
        }

        val userFile = File(context.filesDir, "userdata.json")
        val userdataJson = if (userFile.isFile) {
            runCatching { JSONObject(userFile.readText()) }.getOrNull()
        } else {
            null
        }

        val settings = context.getSharedPreferences("settings", Context.MODE_PRIVATE)
        val chadaoPrefs = context.getSharedPreferences("chadao", Context.MODE_PRIVATE)
        val settingsObj = JSONObject().apply {
            settings.getString("uiLang", null)?.let { put("uiLang", it) }
            if (settings.contains("textSize")) put("textSize", settings.getInt("textSize", 1))
            if (settings.contains("readSpeed")) put("readSpeed", settings.getFloat("readSpeed", 1f).toDouble())
            settings.getString("readVoice", null)?.let { put("readVoice", it) }
            settings.getString("readFinish", null)?.let { put("readFinish", it) }
            chadaoPrefs.getString("bible.primary", null)?.let { put("biblePrimary", it) }
            chadaoPrefs.getString("bible.parallel", null)?.let { put("bibleParallel", it) }
            chadaoPrefs.getString("bibleMode", null)?.let { put("bibleMode", it) }
        }

        val hasData = userdataJson != null || settingsObj.length() > 0
        val now = System.currentTimeMillis()
        packPrefs.edit().putLong(KEY_MIGRATED_AT, now).apply()

        return if (!hasData) {
            JSONObject()
                .put("imported", false)
                .put("empty", true)
        } else {
            JSONObject()
                .put("imported", true)
                .put("migratedAt", now)
                .put("userdata", userdataJson ?: JSONObject())
                .put("settings", settingsObj)
        }
    }
}
