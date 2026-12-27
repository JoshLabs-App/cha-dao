// 用途：Android 终极不死壳离线内核包状态机（纯 JVM + kotlinx.serialization，零 android.* 依赖，可单测）。
package app.joshlabs.chadao

import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileInputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.Signature
import java.security.spec.X509EncodedKeySpec
import java.time.Instant
import java.util.Base64
import java.util.UUID

interface PackKvStore {
    fun getString(key: String, defaultValue: String? = null): String?
    fun putString(key: String, value: String?)
}

interface BuiltinAssetProvider {
    fun openAsset(relPath: String): InputStream?
    fun builtinFingerprint(builtinId: String): String
}

interface PackFetcher {
    fun fetch(url: String, timeoutMs: Int): ByteArray
}

@Serializable
data class ManifestFileEntry(
    val size: Int,
    val sha256: String,
)

@Serializable
data class PackManifestDoc(
    val schemaVersion: Int = 1,
    val hostProtocol: Int? = null,
    val shellProtocolVersion: Int? = null,
    val bundleId: String = "",
    val builtAt: String? = null,
    val entry: String? = null,
    val files: Map<String, ManifestFileEntry> = emptyMap(),
    val signature: String? = null,
) {
    val effectiveProtocol: Int get() = shellProtocolVersion ?: hostProtocol ?: 1
    val effectiveEntry: String get() = entry?.takeIf { it.isNotBlank() } ?: "index.html"
}

@Serializable
data class ActiveBundleRecord(
    val bundleId: String,
    val builtAt: String = "",
    val installedOnBuiltinId: String = "",
    val verified: Boolean = false,
    val channel: String = "stable",
    val previousBundleId: String? = null,
)

class HttpPackFetcher : PackFetcher {
    override fun fetch(url: String, timeoutMs: Int): ByteArray {
        var lastErr: Exception? = null
        for (attempt in 1..2) {
            var current = url
            try {
                var hops = 0
                while (true) {
                    val conn = URL(current).openConnection() as HttpURLConnection
                    conn.connectTimeout = 15_000
                    conn.readTimeout = timeoutMs
                    conn.useCaches = false
                    conn.instanceFollowRedirects = false
                    conn.setRequestProperty("Cache-Control", "no-cache")
                    val code = conn.responseCode
                    if (code in 300..399) {
                        val loc = conn.getHeaderField("Location")
                        conn.disconnect()
                        if (loc.isNullOrBlank() || hops >= 3) throw IllegalStateException("HTTP $code")
                        val nextUrl = URL(URL(current), loc).toString()
                        if (current.startsWith("https://", ignoreCase = true) && !nextUrl.startsWith("https://", ignoreCase = true)) {
                            throw IllegalStateException("refused_http_downgrade")
                        }
                        current = nextUrl
                        hops++
                        continue
                    }
                    if (code !in 200..299) {
                        conn.disconnect()
                        throw IllegalStateException("HTTP $code")
                    }
                    return conn.inputStream.use { it.readBytes() }.also { conn.disconnect() }
                }
            } catch (e: Exception) {
                lastErr = e
            }
            if (attempt < 2) Thread.sleep(400)
        }
        throw lastErr ?: IllegalStateException("network")
    }
}

class PackStoreEngine(
    private val storeRoot: File,
    private val kv: PackKvStore,
    private val builtin: BuiltinAssetProvider,
    private val fetcher: PackFetcher = HttpPackFetcher(),
    private val baseUrls: List<String> = PROD_BASES,
    private val nowMs: () -> Long = { System.currentTimeMillis() },
    private val publicKeySpkiB64: String = DEFAULT_PUBLIC_KEY_SPKI_B64,
) {
    companion object {
        const val SUPPORTED_SHELL_PROTOCOL = 1
        const val DEFAULT_PUBLIC_KEY_SPKI_B64 =
            "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE38zAGG8F4WSf2ATzB7k+YbS7rw4Q/2evzmN+IiZ+4aT7p/TIgotxKl4nujtSgQEPGYlGjoWTHGY2sPSJnn8Y8Q=="
        val PROD_BASES = listOf(
            "https://cd.askbible.me/v2/pack/",
            "https://chadao-media.askbible.me/v2/pack/",
            "https://chadao-4fi.pages.dev/v2/pack/",
            "https://chadao-4fi.pages.dev/v2-static/pack/",
        )
        const val CHECK_EVERY_MS = 30 * 60 * 1000L
        private const val KEY_CHANNEL = "update_channel"
        private const val KEY_BAD_BUNDLES = "bad_bundle_ids"
        private const val KEY_LAST_BUILTIN_FP = "last_builtin_fp"
        private const val KEY_UNVERIFIED_BOOT_BUNDLE = "unverified_boot_bundle"
        private const val KEY_UNVERIFIED_BOOT_COUNT = "unverified_boot_count"
        private val jsonCodec = Json { ignoreUnknownKeys = true; encodeDefaults = true }

        fun canonicalPayload(doc: PackManifestDoc): ByteArray {
            val sb = StringBuilder()
                .append("chadao-pack-v2\n")
                .append("schema=").append(doc.schemaVersion).append('\n')
                .append("proto=").append(doc.effectiveProtocol).append('\n')
                .append("bundle=").append(doc.bundleId).append('\n')
                .append("entry=").append(doc.effectiveEntry).append('\n')
            for (rel in doc.files.keys.sorted()) {
                val item = doc.files[rel] ?: continue
                sb.append(rel).append(':').append(item.size).append(':').append(item.sha256.lowercase()).append('\n')
            }
            return sb.toString().toByteArray(Charsets.UTF_8)
        }

        fun verifySignature(doc: PackManifestDoc, spkiB64: String = DEFAULT_PUBLIC_KEY_SPKI_B64): Boolean {
            val sigB64 = doc.signature?.trim().orEmpty()
            if (sigB64.isEmpty()) return false
            return runCatching {
                val keyBytes = Base64.getDecoder().decode(spkiB64)
                val pubKey = KeyFactory.getInstance("EC").generatePublic(X509EncodedKeySpec(keyBytes))
                val sigBytes = Base64.getDecoder().decode(sigB64)
                val verifier = Signature.getInstance("SHA256withECDSA")
                verifier.initVerify(pubKey)
                verifier.update(canonicalPayload(doc))
                verifier.verify(sigBytes)
            }.getOrDefault(false)
        }
    }

    data class UpdateStatus(
        val ok: Boolean,
        val status: String,
        val bundleId: String,
        val builtinId: String,
        val pendingBundleId: String?,
        val checkedAt: String?,
        val channel: String,
        val verified: Boolean,
        val quarantinedCount: Int,
        val manual: Boolean,
        val readyToSwap: Boolean = false,
        val hostUpgradeNeeded: Boolean = false,
        val quarantinedSkip: Boolean = false,
        val downloadedFiles: Int = 0,
        val reusedFiles: Int = 0,
        val error: String? = null,
    )

    private val lock = Any()
    private val activeDir = File(storeRoot, "active")
    private val previousDir = File(storeRoot, "previous")
    private val stagingDir = File(storeRoot, "staging")
    private val activeFile = File(storeRoot, "active.json")

    var builtinId: String = "builtin"
        private set
    var hasBuiltinPack: Boolean = false
        private set

    @Volatile private var activeRecord: ActiveBundleRecord? = null
    @Volatile private var activeManifest: PackManifestDoc? = null
    @Volatile var pendingBundleId: String? = null
        private set
    @Volatile var lastCheckedIso: String? = null
        private set
    @Volatile private var lastCheckMs: Long = 0L
    @Volatile private var isChecking: Boolean = false

    val currentBundleId: String
        get() = synchronized(lock) { activeRecord?.bundleId ?: if (hasBuiltinPack) builtinId else "remote-fallback" }

    val hasLocalBundle: Boolean
        get() = synchronized(lock) { activeRecord != null || hasBuiltinPack }

    val isVerified: Boolean
        get() = synchronized(lock) { activeRecord?.verified ?: true }

    init {
        storeRoot.mkdirs()
        bootstrap()
    }

    fun getChannel(): String {
        val raw = kv.getString(KEY_CHANNEL, "stable")?.trim()?.lowercase()
        return if (raw == "preview") "preview" else "stable"
    }

    fun setChannel(raw: String): String {
        val norm = if (raw.trim().lowercase() == "preview") "preview" else "stable"
        synchronized(lock) {
            val prev = getChannel()
            kv.putString(KEY_CHANNEL, norm)
            if (prev != norm) {
                lastCheckMs = 0L
                pendingBundleId = null
                stagingDir.deleteRecursively()
            }
        }
        return norm
    }

    fun quarantinedBundleIds(): List<String> {
        val raw = kv.getString(KEY_BAD_BUNDLES, "").orEmpty()
        return raw.split(',').map { it.trim() }.filter { it.isNotEmpty() }
    }

    private fun addQuarantinedBundleId(bundleId: String) {
        val norm = bundleId.trim()
        if (norm.isEmpty()) return
        val list = quarantinedBundleIds().filter { it != norm }.toMutableList()
        list.add(norm)
        val trimmed = if (list.size > 20) list.takeLast(20) else list
        kv.putString(KEY_BAD_BUNDLES, trimmed.joinToString(","))
    }

    fun hasPendingSwap(): Boolean = synchronized(lock) {
        pendingBundleId != null && File(stagingDir, "pack-manifest.json").isFile
    }

    fun needsBootHealthCheck(): Boolean = synchronized(lock) {
        val rec = activeRecord ?: return@synchronized false
        !rec.verified
    }

    fun markCurrentBundleHealthy(): Boolean = synchronized(lock) {
        kv.putString(KEY_UNVERIFIED_BOOT_BUNDLE, null)
        kv.putString(KEY_UNVERIFIED_BOOT_COUNT, null)
        val rec = activeRecord ?: return@synchronized false
        if (rec.verified) return@synchronized true
        val next = rec.copy(verified = true)
        writeAtomicText(activeFile, jsonCodec.encodeToString(next))
        activeRecord = next
        true
    }

    fun rollbackUnhealthyActiveBundle(reason: String, force: Boolean = false): Boolean = synchronized(lock) {
        rollbackUnhealthyActiveBundleLocked(reason, force)
    }

    private fun rollbackUnhealthyActiveBundleLocked(reason: String, force: Boolean = false): Boolean {
        val rec = activeRecord ?: return false
        if (!force && rec.verified) return false

        val badId = rec.bundleId
        addQuarantinedBundleId(badId)
        kv.putString(KEY_UNVERIFIED_BOOT_BUNDLE, null)
        kv.putString(KEY_UNVERIFIED_BOOT_COUNT, null)
        val discard = File(storeRoot, ".bad-${UUID.randomUUID()}")
        if (activeDir.exists()) {
            if (!activeDir.renameTo(discard)) activeDir.deleteRecursively() else discard.deleteRecursively()
        }

        val fp = builtin.builtinFingerprint(builtinId)
        val prevManifest = readManifest(File(previousDir, "pack-manifest.json"))
        if (prevManifest != null &&
            prevManifest.effectiveProtocol <= SUPPORTED_SHELL_PROTOCOL &&
            !quarantinedBundleIds().contains(prevManifest.bundleId) &&
            verifyDirectory(previousDir, prevManifest) &&
            previousDir.renameTo(activeDir)
        ) {
            val restored = ActiveBundleRecord(
                bundleId = prevManifest.bundleId,
                builtAt = prevManifest.builtAt ?: "",
                installedOnBuiltinId = fp,
                verified = true,
                channel = rec.channel,
                previousBundleId = null,
            )
            writeAtomicText(activeFile, jsonCodec.encodeToString(restored))
            activeRecord = restored
            activeManifest = prevManifest
        } else {
            previousDir.deleteRecursively()
            activeFile.delete()
            activeRecord = null
            activeManifest = null
        }

        pendingBundleId = null
        stagingDir.deleteRecursively()
        return true
    }

    private fun bootstrap() {
        synchronized(lock) {
            runCatching {
                val raw = builtin.openAsset("webpack/pack-manifest.json")?.use { it.readBytes().decodeToString() } ?: return@runCatching
                val doc = jsonCodec.decodeFromString<PackManifestDoc>(raw)
                if (isValidId(doc.bundleId)) builtinId = doc.bundleId
                hasBuiltinPack = builtin.openAsset("webpack/${doc.effectiveEntry}")?.use { true } ?: false
            }

            val fp = builtin.builtinFingerprint(builtinId)
            if (kv.getString(KEY_LAST_BUILTIN_FP) != fp) {
                kv.putString(KEY_LAST_BUILTIN_FP, fp)
                kv.putString(KEY_BAD_BUNDLES, null)
                evictSandboxLocked(keepStaging = false)
            }

            if (activeFile.isFile) {
                val rec = runCatching { jsonCodec.decodeFromString<ActiveBundleRecord>(activeFile.readText()) }.getOrNull()
                val am = readManifest(File(activeDir, "pack-manifest.json"))
                if (rec != null &&
                    isValidId(rec.bundleId) &&
                    rec.installedOnBuiltinId == fp &&
                    rec.bundleId != builtinId &&
                    !quarantinedBundleIds().contains(rec.bundleId) &&
                    am != null &&
                    am.bundleId == rec.bundleId &&
                    am.effectiveProtocol <= SUPPORTED_SHELL_PROTOCOL &&
                    allFilesExist(activeDir, am)
                ) {
                    if (!rec.verified) {
                        val prevId = kv.getString(KEY_UNVERIFIED_BOOT_BUNDLE)
                        val prevCount = kv.getString(KEY_UNVERIFIED_BOOT_COUNT)?.toIntOrNull() ?: 0
                        val nextCount = if (prevId == rec.bundleId) prevCount + 1 else 1
                        if (nextCount >= 2) {
                            activeRecord = rec
                            activeManifest = am
                            rollbackUnhealthyActiveBundleLocked("cold_boot_crash_loop_2x", force = true)
                        } else {
                            kv.putString(KEY_UNVERIFIED_BOOT_BUNDLE, rec.bundleId)
                            kv.putString(KEY_UNVERIFIED_BOOT_COUNT, nextCount.toString())
                            activeRecord = rec
                            activeManifest = am
                        }
                    } else {
                        kv.putString(KEY_UNVERIFIED_BOOT_BUNDLE, null)
                        kv.putString(KEY_UNVERIFIED_BOOT_COUNT, null)
                        activeRecord = rec
                        activeManifest = am
                    }
                } else {
                    evictSandboxLocked(keepStaging = true)
                }
            }

            val staged = readManifest(File(stagingDir, "pack-manifest.json"))
            if (staged != null && verifySignature(staged, publicKeySpkiB64) && verifyDirectory(stagingDir, staged)) {
                if (staged.effectiveProtocol > SUPPORTED_SHELL_PROTOCOL || quarantinedBundleIds().contains(staged.bundleId)) {
                    stagingDir.deleteRecursively()
                    pendingBundleId = null
                } else if (staged.bundleId == builtinId) {
                    evictSandboxLocked(keepStaging = false)
                } else {
                    if (runCatching { promoteStagingToActiveLocked(staged, fp, getChannel()) }.isSuccess) {
                        kv.putString(KEY_UNVERIFIED_BOOT_BUNDLE, staged.bundleId)
                        kv.putString(KEY_UNVERIFIED_BOOT_COUNT, "1")
                    }
                    pendingBundleId = null
                }
            } else {
                pendingBundleId = null
            }
        }
    }

    private fun evictSandboxLocked(keepStaging: Boolean) {
        activeDir.deleteRecursively()
        previousDir.deleteRecursively()
        activeFile.delete()
        if (!keepStaging) {
            stagingDir.deleteRecursively()
            pendingBundleId = null
        }
        activeRecord = null
        activeManifest = null
    }

    private fun promoteStagingToActiveLocked(manifest: PackManifestDoc, fp: String, channel: String): ActiveBundleRecord {
        val backupDir = File(storeRoot, ".swap-${UUID.randomUUID()}")
        val prevId = activeRecord?.bundleId
        var movedOld = false
        try {
            if (activeDir.exists()) {
                if (!activeDir.renameTo(backupDir)) {
                    activeDir.copyRecursively(backupDir, overwrite = true)
                    activeDir.deleteRecursively()
                }
                movedOld = true
            }
            if (!stagingDir.renameTo(activeDir)) {
                stagingDir.copyRecursively(activeDir, overwrite = true)
                stagingDir.deleteRecursively()
            }
            val rec = ActiveBundleRecord(
                bundleId = manifest.bundleId,
                builtAt = manifest.builtAt ?: "",
                installedOnBuiltinId = fp,
                verified = false,
                channel = channel,
                previousBundleId = prevId,
            )
            writeAtomicText(activeFile, jsonCodec.encodeToString(rec))

            if (movedOld) {
                if (previousDir.exists()) previousDir.deleteRecursively()
                if (!backupDir.renameTo(previousDir)) {
                    backupDir.copyRecursively(previousDir, overwrite = true)
                    backupDir.deleteRecursively()
                }
            }
            activeRecord = rec
            activeManifest = manifest
            kv.putString(KEY_UNVERIFIED_BOOT_BUNDLE, null)
            kv.putString(KEY_UNVERIFIED_BOOT_COUNT, null)
            return rec
        } catch (e: Exception) {
            if (!activeDir.exists() && movedOld && backupDir.exists()) {
                backupDir.renameTo(activeDir)
            }
            throw e
        }
    }

    fun commitPendingSwap(): UpdateStatus = synchronized(lock) {
        val fp = builtin.builtinFingerprint(builtinId)
        val staged = readManifest(File(stagingDir, "pack-manifest.json"))
        if (staged == null || !verifySignature(staged, publicKeySpkiB64) || !verifyDirectory(stagingDir, staged)) {
            stagingDir.deleteRecursively()
            pendingBundleId = null
            return currentStatus("noop", manual = false, ok = false)
        }
        if (staged.effectiveProtocol > SUPPORTED_SHELL_PROTOCOL || quarantinedBundleIds().contains(staged.bundleId)) {
            stagingDir.deleteRecursively()
            pendingBundleId = null
            return currentStatus("rejected_swap", manual = false, ok = false)
        }
        if (staged.bundleId == builtinId) {
            evictSandboxLocked(keepStaging = false)
            return currentStatus("swapped", manual = false, ok = true)
        }
        promoteStagingToActiveLocked(staged, fp, getChannel())
        pendingBundleId = null
        return currentStatus("swapped", manual = false, ok = true)
    }

    /**
     * 原子加锁打开壳资源文件：active/ -> 非入口懒分包回退 previous/ -> 内置 webpack/ -> SPA 无扩展名回退 index.html
     */
    fun openBundleFile(path: String): Pair<String, InputStream>? {
        var rel = path.trimStart('/')
        if (rel.isEmpty()) rel = "index.html"
        if (!isSafeRelPath(rel)) return null

        synchronized(lock) {
            val hasHot = activeRecord != null
            val entry = activeManifest?.effectiveEntry ?: "index.html"

            if (hasHot) {
                openContainedStream(activeDir, rel)?.let { return rel to it }
                val isCoreEntry = rel == entry || rel == "index.html" || rel == "shell-tabs.json"
                if (!isCoreEntry) {
                    openContainedStream(previousDir, rel)?.let { return rel to it }
                }
            }
            openBuiltinStream(rel)?.let { return rel to it }

            if (!rel.contains('.')) {
                if (hasHot) {
                    openContainedStream(activeDir, entry)?.let { return entry to it }
                }
                openBuiltinStream("index.html")?.let { return "index.html" to it }
            }
            return null
        }
    }

    fun checkSync(manual: Boolean): UpdateStatus {
        val skip = synchronized(lock) {
            if (isChecking || (!manual && lastCheckMs > 0 && nowMs() - lastCheckMs < CHECK_EVERY_MS)) {
                true
            } else {
                isChecking = true
                false
            }
        }
        if (skip) {
            return currentStatus("latest", manual = manual, ok = true)
        }
        return try {
            performUpdate(manual)
        } finally {
            synchronized(lock) { isChecking = false }
        }
    }

    private fun markCheckFinished() {
        lastCheckMs = nowMs()
        lastCheckedIso = Instant.ofEpochMilli(lastCheckMs).toString()
    }

    private fun performUpdate(manual: Boolean): UpdateStatus {
        val channel = getChannel()
        val manifestName = if (channel == "preview") "pack-manifest-preview.json" else "pack-manifest.json"
        val curId = currentBundleId

        return try {
            val (activeBase, manifestBytes, remote) = fetchManifestWithFailover(manifestName)

            if (remote.effectiveProtocol > SUPPORTED_SHELL_PROTOCOL) {
                synchronized(lock) { markCheckFinished() }
                return currentStatus("upgrade_needed", manual = manual, ok = true, hostUpgradeNeeded = true)
            }
            if (quarantinedBundleIds().contains(remote.bundleId)) {
                synchronized(lock) { markCheckFinished() }
                return currentStatus("quarantined", manual = manual, ok = true, quarantinedSkip = true)
            }
            if (remote.bundleId == curId) {
                synchronized(lock) { markCheckFinished() }
                return currentStatus("latest", manual = manual, ok = true)
            }

            val existingStaged = readManifest(File(stagingDir, "pack-manifest.json"))
            if (existingStaged != null && existingStaged.bundleId == remote.bundleId &&
                verifySignature(existingStaged, publicKeySpkiB64) && verifyDirectory(stagingDir, existingStaged)
            ) {
                synchronized(lock) {
                    pendingBundleId = remote.bundleId
                    markCheckFinished()
                }
                return currentStatus("ready", manual = manual, ok = true, readyToSwap = true)
            }

            val tempDir = File(storeRoot, ".dl-${UUID.randomUUID()}")
            tempDir.mkdirs()
            try {
                var downloaded = 0
                var reused = 0
                for ((rel, item) in remote.files) {
                    if (!isSafeRelPath(rel) || item.size < 0) throw IllegalStateException("非法路径: $rel")
                    val expectedSha = item.sha256.lowercase()
                    val dest = File(tempDir, rel)
                    dest.parentFile?.mkdirs()

                    val localBytes = reusableBytes(rel, item.size, expectedSha)
                    if (localBytes != null) {
                        dest.writeBytes(localBytes)
                        reused++
                    } else {
                        val q = expectedSha.take(8)
                        val dl = fetchBytesWithFailover("$rel?v=$q", activeBase, item.size, expectedSha)
                        dest.writeBytes(dl)
                        downloaded++
                    }
                }
                if (!File(tempDir, remote.effectiveEntry).isFile) throw IllegalStateException("缺少入口文件")
                File(tempDir, "pack-manifest.json").writeBytes(manifestBytes)

                synchronized(lock) {
                    if (stagingDir.exists()) stagingDir.deleteRecursively()
                    if (!tempDir.renameTo(stagingDir)) {
                        tempDir.copyRecursively(stagingDir, overwrite = true)
                        tempDir.deleteRecursively()
                    }
                    pendingBundleId = remote.bundleId
                    markCheckFinished()
                }
                currentStatus(
                    "ready",
                    manual = manual,
                    ok = true,
                    readyToSwap = true,
                    downloadedFiles = downloaded,
                    reusedFiles = reused,
                )
            } finally {
                if (tempDir.exists()) tempDir.deleteRecursively()
            }
        } catch (e: Exception) {
            currentStatus("error", manual = manual, ok = false, error = e.message ?: "network")
        }
    }

    fun currentStatus(
        status: String = "status",
        manual: Boolean = false,
        ok: Boolean = true,
        readyToSwap: Boolean = hasPendingSwap(),
        hostUpgradeNeeded: Boolean = false,
        quarantinedSkip: Boolean = false,
        downloadedFiles: Int = 0,
        reusedFiles: Int = 0,
        error: String? = null,
    ): UpdateStatus = synchronized(lock) {
        UpdateStatus(
            ok = ok,
            status = status,
            bundleId = activeRecord?.bundleId ?: if (hasBuiltinPack) builtinId else "remote-fallback",
            builtinId = builtinId,
            pendingBundleId = pendingBundleId,
            checkedAt = lastCheckedIso,
            channel = getChannel(),
            verified = activeRecord?.verified ?: true,
            quarantinedCount = quarantinedBundleIds().size,
            manual = manual,
            readyToSwap = readyToSwap,
            hostUpgradeNeeded = hostUpgradeNeeded,
            quarantinedSkip = quarantinedSkip,
            downloadedFiles = downloadedFiles,
            reusedFiles = reusedFiles,
            error = error,
        )
    }

    private fun fetchManifestWithFailover(manifestName: String): Triple<String, ByteArray, PackManifestDoc> {
        var lastErr: Exception = IllegalStateException("无可用更新源")
        val ts = nowMs() / 1000
        for (rawBase in baseUrls) {
            val base = if (rawBase.endsWith("/")) rawBase else "$rawBase/"
            try {
                val bytes = fetcher.fetch("${base}${manifestName}?t=$ts", 12_000)
                val doc = jsonCodec.decodeFromString<PackManifestDoc>(bytes.decodeToString())
                if (doc.schemaVersion != 1 || !isValidId(doc.bundleId) || doc.files.isEmpty()) {
                    throw IllegalStateException("pack-manifest.json 格式无效")
                }
                if (!verifySignature(doc, publicKeySpkiB64)) {
                    throw IllegalStateException("pack-manifest.json 签名校验失败")
                }
                return Triple(base, bytes, doc)
            } catch (e: Exception) {
                lastErr = e
            }
        }
        throw lastErr
    }

    private fun fetchBytesWithFailover(
        rel: String,
        primaryBase: String,
        expectedSize: Int,
        expectedSha256: String,
    ): ByteArray {
        val normBases = baseUrls.map { if (it.endsWith("/")) it else "$it/" }
        val ordered = listOf(primaryBase) + normBases.filter { it != primaryBase }
        var lastErr: Exception = IllegalStateException("下载失败: $rel")
        for (base in ordered) {
            try {
                val dl = fetcher.fetch("$base$rel", 35_000)
                if (dl.size != expectedSize || sha256Hex(dl) != expectedSha256) {
                    throw IllegalStateException("SHA-256 校验失败: $rel")
                }
                return dl
            } catch (e: Exception) {
                lastErr = e
            }
        }
        throw lastErr
    }

    private fun openContainedStream(dir: File, clean: String): InputStream? {
        if (!dir.isDirectory) return null
        val rootPath = runCatching { dir.canonicalPath }.getOrNull() ?: return null
        val target = File(dir, clean)
        val candPath = runCatching { target.canonicalPath }.getOrNull() ?: return null
        if (!candPath.startsWith("$rootPath${File.separator}") && candPath != rootPath) return null
        if (!target.isFile) return null
        return runCatching { FileInputStream(target) }.getOrNull()
    }

    private fun openBuiltinStream(rel: String): InputStream? {
        val bytes = builtin.openAsset("webpack/$rel")?.use { it.readBytes() } ?: return null
        return ByteArrayInputStream(bytes)
    }

    private fun reusableBytes(rel: String, size: Int, sha256: String): ByteArray? {
        listOf(File(activeDir, rel), File(previousDir, rel), File(stagingDir, rel)).forEach { f ->
            if (f.isFile && f.length() == size.toLong()) {
                val b = runCatching { f.readBytes() }.getOrNull()
                if (b != null && sha256Hex(b) == sha256) return b
            }
        }
        val assetBytes = builtin.openAsset("webpack/$rel")?.use { it.readBytes() }
        return if (assetBytes != null && assetBytes.size == size && sha256Hex(assetBytes) == sha256) assetBytes else null
    }

    private fun readManifest(file: File): PackManifestDoc? {
        if (!file.isFile) return null
        return runCatching { jsonCodec.decodeFromString<PackManifestDoc>(file.readText()) }.getOrNull()
    }

    private fun allFilesExist(root: File, manifest: PackManifestDoc): Boolean {
        for (rel in manifest.files.keys) {
            if (!isSafeRelPath(rel) || !File(root, rel).isFile) return false
        }
        return File(root, manifest.effectiveEntry).isFile
    }

    private fun verifyDirectory(root: File, manifest: PackManifestDoc): Boolean {
        for ((rel, item) in manifest.files) {
            if (!isSafeRelPath(rel)) return false
            val f = File(root, rel)
            if (!f.isFile || f.length() != item.size.toLong()) return false
            val bytes = runCatching { f.readBytes() }.getOrNull() ?: return false
            if (sha256Hex(bytes) != item.sha256.lowercase()) return false
        }
        return File(root, manifest.effectiveEntry).isFile
    }

    private fun writeAtomicText(target: File, text: String) {
        val tmp = File(target.parentFile, "${target.name}.${UUID.randomUUID()}.tmp")
        tmp.writeText(text)
        if (!tmp.renameTo(target)) {
            target.writeText(text)
            tmp.delete()
        }
    }

    private fun isValidId(s: String): Boolean =
        s.length in 4..80 && s.all { it.isLetterOrDigit() || it == '_' || it == '-' }

    private fun isSafeRelPath(p: String): Boolean =
        p.isNotEmpty() && !p.startsWith("/") && !p.contains('\\') && !p.contains('\u0000') &&
            p.split('/').all { it.isNotEmpty() && it != "." && it != ".." }

    private fun sha256Hex(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
}
