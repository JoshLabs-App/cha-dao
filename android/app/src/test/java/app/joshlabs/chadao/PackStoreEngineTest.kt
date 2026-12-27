package app.joshlabs.chadao

import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.File
import java.io.InputStream
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.Signature
import java.security.spec.ECGenParameterSpec
import java.util.Base64
import java.util.UUID

class PackStoreEngineTest {
    private val testKeyPair = KeyPairGenerator.getInstance("EC").apply {
        initialize(ECGenParameterSpec("secp256r1"))
    }.generateKeyPair()
    private val testPublicKeyB64: String = Base64.getEncoder().encodeToString(testKeyPair.public.encoded)
    private class MemoryKv : PackKvStore {
        private val map = mutableMapOf<String, String>()
        override fun getString(key: String, defaultValue: String?): String? = map[key] ?: defaultValue
        override fun putString(key: String, value: String?) {
            if (value == null) map.remove(key) else map[key] = value
        }
    }

    private class MapBuiltin(
        var fpVersion: String = "23:1000",
        val files: MutableMap<String, ByteArray> = mutableMapOf(),
    ) : BuiltinAssetProvider {
        override fun openAsset(relPath: String): InputStream? =
            files[relPath]?.let { ByteArrayInputStream(it) }

        override fun builtinFingerprint(builtinId: String): String = "$fpVersion:$builtinId"
    }

    private class MockFetcher(
        val routes: MutableMap<String, ByteArray> = mutableMapOf(),
    ) : PackFetcher {
        override fun fetch(url: String, timeoutMs: Int): ByteArray {
            val clean = url.substringBefore('?')
            return routes[clean] ?: throw IllegalStateException("404: $clean")
        }
    }

    private val json = Json { prettyPrint = true; encodeDefaults = true }

    private fun sha256(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    private fun seedManifest(
        bundleId: String,
        files: Map<String, String>,
        shellProtocolVersion: Int = 1,
        omitSignature: Boolean = false,
        tamperSignature: Boolean = false,
    ): Pair<ByteArray, Map<String, ByteArray>> {
        val entries = mutableMapOf<String, ManifestFileEntry>()
        val rawMap = mutableMapOf<String, ByteArray>()
        for ((rel, text) in files) {
            val b = text.toByteArray()
            rawMap[rel] = b
            entries[rel] = ManifestFileEntry(size = b.size, sha256 = sha256(b))
        }
        val baseDoc = PackManifestDoc(
            schemaVersion = 1,
            shellProtocolVersion = shellProtocolVersion,
            hostProtocol = shellProtocolVersion,
            bundleId = bundleId,
            builtAt = "2026-12-09T12:00:00Z",
            entry = "index.html",
            files = entries,
            signature = null,
        )
        val sig = if (omitSignature) {
            null
        } else {
            val signer = Signature.getInstance("SHA256withECDSA")
            signer.initSign(testKeyPair.private)
            signer.update(PackStoreEngine.canonicalPayload(baseDoc))
            val b64 = Base64.getEncoder().encodeToString(signer.sign())
            if (tamperSignature) b64.dropLast(4) + "AAAA" else b64
        }
        val doc = baseDoc.copy(signature = sig)
        return json.encodeToString(doc).toByteArray() to rawMap
    }

    private fun publishToMock(
        fetcher: MockFetcher,
        base: String,
        bundleId: String,
        files: Map<String, String>,
        shellProtocolVersion: Int = 1,
        manifestName: String = "pack-manifest.json",
        omitSignature: Boolean = false,
        tamperSignature: Boolean = false,
    ) {
        val (mBytes, rawMap) = seedManifest(bundleId, files, shellProtocolVersion, omitSignature, tamperSignature)
        fetcher.routes["$base$manifestName"] = mBytes
        for ((rel, b) in rawMap) {
            fetcher.routes["$base$rel"] = b
        }
    }

    private fun seedBuiltin(builtin: MapBuiltin, bundleId: String, files: Map<String, String>) {
        val (mBytes, rawMap) = seedManifest(bundleId, files)
        builtin.files["webpack/pack-manifest.json"] = mBytes
        for ((rel, b) in rawMap) {
            builtin.files["webpack/$rel"] = b
        }
    }

    private fun tempRoot(): File =
        File(System.getProperty("java.io.tmpdir"), "cd-android-pack-${UUID.randomUUID()}").apply { mkdirs() }

    @Test
    fun reuseUnchangedFilesAndKeepPreviousForLazyChunks() {
        val root = tempRoot()
        try {
            val kv = MemoryKv()
            val builtin = MapBuiltin()
            seedBuiltin(
                builtin,
                "builtin_v1",
                mapOf(
                    "index.html" to "<html>v0</html>",
                    "assets/shared-12345678.js" to "shared",
                    "shell-tabs.json" to "{}",
                ),
            )
            val fetcher = MockFetcher()
            val base = "https://cd.askbible.me/v2/pack/"
            publishToMock(
                fetcher,
                base,
                "pack_v1",
                mapOf(
                    "index.html" to "<html>v1</html>",
                    "assets/shared-12345678.js" to "shared",
                    "assets/chunkA-aaaaaaaa.js" to "chunkA",
                    "shell-tabs.json" to "{}",
                ),
            )

            val engine = PackStoreEngine(root, kv, builtin, fetcher, listOf(base), publicKeySpkiB64 = testPublicKeyB64)
            val st1 = engine.checkSync(manual = true)
            assertTrue(st1.readyToSwap)
            assertEquals(2, st1.reusedFiles)
            assertEquals(2, st1.downloadedFiles)
            // 运行中不切包
            assertEquals("builtin_v1", engine.currentBundleId)

            val sw1 = engine.commitPendingSwap()
            assertTrue(sw1.ok)
            assertEquals("pack_v1", engine.currentBundleId)
            assertTrue(engine.needsBootHealthCheck())
            assertTrue(engine.markCurrentBundleHealthy())

            publishToMock(
                fetcher,
                base,
                "pack_v2",
                mapOf(
                    "index.html" to "<html>v2</html>",
                    "assets/shared-12345678.js" to "shared",
                    "assets/chunkB-bbbbbbbb.js" to "chunkB",
                    "shell-tabs.json" to "{}",
                ),
            )
            val st2 = engine.checkSync(manual = true)
            assertTrue(st2.readyToSwap)
            val sw2 = engine.commitPendingSwap()
            assertTrue(sw2.ok)
            assertEquals("pack_v2", engine.currentBundleId)

            // previous/ 兜底保留 chunkA
            val chunkA = engine.openBundleFile("/assets/chunkA-aaaaaaaa.js")
            assertNotNull(chunkA)
            assertEquals("chunkA", chunkA!!.second.readBytes().decodeToString())
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun skipHigherShellProtocolVersionSafely() {
        val root = tempRoot()
        try {
            val kv = MemoryKv()
            val builtin = MapBuiltin()
            seedBuiltin(builtin, "builtin_v1", mapOf("index.html" to "<html>v0</html>", "shell-tabs.json" to "{}"))
            val fetcher = MockFetcher()
            val base = "https://cd.askbible.me/v2/pack/"
            publishToMock(
                fetcher,
                base,
                "pack_future_v99",
                mapOf("index.html" to "<html>v99</html>", "shell-tabs.json" to "{}"),
                shellProtocolVersion = 99,
            )

            val engine = PackStoreEngine(root, kv, builtin, fetcher, listOf(base), publicKeySpkiB64 = testPublicKeyB64)
            val st = engine.checkSync(manual = true)
            assertTrue(st.hostUpgradeNeeded)
            assertFalse(engine.hasPendingSwap())
            assertEquals("builtin_v1", engine.currentBundleId)
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun watchdogRollbackAndQuarantineBadBundle() {
        val root = tempRoot()
        try {
            val kv = MemoryKv()
            val builtin = MapBuiltin()
            seedBuiltin(builtin, "builtin_v1", mapOf("index.html" to "<html>v0</html>", "shell-tabs.json" to "{}"))
            val fetcher = MockFetcher()
            val base = "https://cd.askbible.me/v2/pack/"
            publishToMock(fetcher, base, "pack_good", mapOf("index.html" to "<html>good</html>", "shell-tabs.json" to "{}"))

            val engine = PackStoreEngine(root, kv, builtin, fetcher, listOf(base), publicKeySpkiB64 = testPublicKeyB64)
            engine.checkSync(manual = true)
            engine.commitPendingSwap()
            assertTrue(engine.markCurrentBundleHealthy())

            publishToMock(fetcher, base, "pack_bad", mapOf("index.html" to "<html>bad</html>", "shell-tabs.json" to "{}"))
            engine.checkSync(manual = true)
            engine.commitPendingSwap()
            assertEquals("pack_bad", engine.currentBundleId)
            assertTrue(engine.needsBootHealthCheck())

            assertTrue(engine.rollbackUnhealthyActiveBundle("boot_watchdog_timeout_6s"))
            assertEquals("pack_good", engine.currentBundleId)
            assertTrue(engine.quarantinedBundleIds().contains("pack_bad"))

            val recheck = engine.checkSync(manual = true)
            assertTrue(recheck.quarantinedSkip)
            assertFalse(engine.hasPendingSwap())
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun reinstallNativeAppEvictsSandboxAndQuarantine() {
        val root = tempRoot()
        try {
            val kv = MemoryKv()
            val builtin = MapBuiltin(fpVersion = "23:1000")
            seedBuiltin(builtin, "builtin_v1", mapOf("index.html" to "<html>b1</html>", "shell-tabs.json" to "{}"))
            val fetcher = MockFetcher()
            val base = "https://cd.askbible.me/v2/pack/"
            publishToMock(fetcher, base, "pack_hot", mapOf("index.html" to "<html>hot</html>", "shell-tabs.json" to "{}"))

            val e1 = PackStoreEngine(root, kv, builtin, fetcher, listOf(base), publicKeySpkiB64 = testPublicKeyB64)
            e1.checkSync(manual = true)
            e1.commitPendingSwap()
            e1.rollbackUnhealthyActiveBundle("crash", force = true)
            assertTrue(e1.quarantinedBundleIds().contains("pack_hot"))

            builtin.fpVersion = "24:2000"
            seedBuiltin(builtin, "builtin_v2", mapOf("index.html" to "<html>b2</html>", "shell-tabs.json" to "{}"))
            val e2 = PackStoreEngine(root, kv, builtin, fetcher, listOf(base), publicKeySpkiB64 = testPublicKeyB64)
            assertEquals("builtin_v2", e2.currentBundleId)
            assertTrue(e2.quarantinedBundleIds().isEmpty())
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun previewChannelAndMultiDomainFailover() {
        val root = tempRoot()
        try {
            val kv = MemoryKv()
            val builtin = MapBuiltin()
            seedBuiltin(builtin, "builtin_v1", mapOf("index.html" to "<html>b1</html>", "shell-tabs.json" to "{}"))
            val fetcher = MockFetcher()
            val deadBase = "https://dead.example/pack-v2/"
            val okBase = "https://cd.askbible.me/pack-v2/"
            publishToMock(
                fetcher,
                okBase,
                "pack_preview_1",
                mapOf("index.html" to "<html>preview</html>", "shell-tabs.json" to "{}"),
                manifestName = "pack-manifest-preview.json",
            )

            val engine = PackStoreEngine(root, kv, builtin, fetcher, listOf(deadBase, okBase), publicKeySpkiB64 = testPublicKeyB64)
            assertEquals("preview", engine.setChannel("preview"))
            val st = engine.checkSync(manual = true)
            assertTrue(st.readyToSwap)
            assertEquals("pack_preview_1", st.pendingBundleId)
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun coldBootCrashLoopCircuitBreakerAndProdBases() {
        assertTrue(PackStoreEngine.PROD_BASES.contains("https://chadao-4fi.pages.dev/v2/pack/"))
        assertFalse(PackStoreEngine.PROD_BASES.contains("https://cd.askbible.me/web/"))
        val root = tempRoot()
        try {
            val kv = MemoryKv()
            val builtin = MapBuiltin()
            seedBuiltin(builtin, "builtin_v1", mapOf("index.html" to "<html>b1</html>", "shell-tabs.json" to "{}"))
            val fetcher = MockFetcher()
            val base = "https://cd.askbible.me/v2/pack/"
            publishToMock(fetcher, base, "pack_crash_loop_2x", mapOf("index.html" to "<html>loop</html>", "shell-tabs.json" to "{}"))

            val e0 = PackStoreEngine(root, kv, builtin, fetcher, listOf(base), publicKeySpkiB64 = testPublicKeyB64)
            e0.checkSync(manual = true)
            e0.commitPendingSwap()
            assertEquals("pack_crash_loop_2x", e0.currentBundleId)
            assertTrue(e0.needsBootHealthCheck())

            // 第 1 次冷启动未上报 healthy 仍允许尝试一次
            val e1 = PackStoreEngine(root, kv, builtin, fetcher, listOf(base), publicKeySpkiB64 = testPublicKeyB64)
            assertEquals("pack_crash_loop_2x", e1.currentBundleId)

            // 第 2 次冷启动仍未上报 healthy，触发 cold_boot_crash_loop_2x 熔断回滚与拉黑
            val e2 = PackStoreEngine(root, kv, builtin, fetcher, listOf(base), publicKeySpkiB64 = testPublicKeyB64)
            assertEquals("builtin_v1", e2.currentBundleId)
            assertTrue(e2.quarantinedBundleIds().contains("pack_crash_loop_2x"))
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun rejectTamperedOrMissingSignature() {
        assertTrue(PackStoreEngine.PROD_BASES.contains("https://chadao-4fi.pages.dev/v2-static/pack/"))
        val root = tempRoot()
        try {
            val kv = MemoryKv()
            val builtin = MapBuiltin()
            seedBuiltin(builtin, "builtin_v1", mapOf("index.html" to "<html>b1</html>", "shell-tabs.json" to "{}"))
            val fetcher = MockFetcher()
            val base = "https://cd.askbible.me/v2/pack/"

            publishToMock(fetcher, base, "pack_unsigned", mapOf("index.html" to "<html>u</html>", "shell-tabs.json" to "{}"), omitSignature = true)
            val engine = PackStoreEngine(root, kv, builtin, fetcher, listOf(base), publicKeySpkiB64 = testPublicKeyB64)
            val st1 = engine.checkSync(manual = true)
            assertFalse(st1.ok)
            assertFalse(engine.hasPendingSwap())
            assertEquals("builtin_v1", engine.currentBundleId)

            publishToMock(fetcher, base, "pack_tampered", mapOf("index.html" to "<html>t</html>", "shell-tabs.json" to "{}"), tamperSignature = true)
            val st2 = engine.checkSync(manual = true)
            assertFalse(st2.ok)
            assertFalse(engine.hasPendingSwap())
            assertEquals("builtin_v1", engine.currentBundleId)
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun failoverWhenPrimaryHasBadSignatureOrCorruptedAsset() {
        val root = tempRoot()
        try {
            val kv = MemoryKv()
            val builtin = MapBuiltin()
            seedBuiltin(builtin, "builtin_v1", mapOf("index.html" to "<html>b1</html>", "shell-tabs.json" to "{}"))
            val fetcher = MockFetcher()
            val badBase = "https://bad1.example/v2/pack/"
            val corruptBase = "https://bad2.example/v2/pack/"
            val goodBase = "https://good.example/v2/pack/"

            // 场景 A：源1 篡改签名，源2 正常 -> 自动切源2 成功
            publishToMock(fetcher, badBase, "pack_fo_a", mapOf("index.html" to "<html>ok</html>", "shell-tabs.json" to "{}"), tamperSignature = true)
            publishToMock(fetcher, goodBase, "pack_fo_a", mapOf("index.html" to "<html>ok</html>", "shell-tabs.json" to "{}"))
            val engA = PackStoreEngine(root, kv, builtin, fetcher, listOf(badBase, goodBase), publicKeySpkiB64 = testPublicKeyB64)
            val stA = engA.checkSync(manual = true)
            assertTrue(stA.ok)
            assertTrue(stA.readyToSwap)
            assertEquals("pack_fo_a", stA.pendingBundleId)

            // 场景 B：源1 清单有效但某文件被篡改，源2 该文件完好 -> 自动切源2 补全
            publishToMock(fetcher, corruptBase, "pack_fo_b", mapOf("index.html" to "<html>b</html>", "assets/app-12345678.js" to "real", "shell-tabs.json" to "{}"))
            fetcher.routes["${corruptBase}assets/app-12345678.js"] = "CORRUPT".toByteArray()
            publishToMock(fetcher, goodBase, "pack_fo_b", mapOf("index.html" to "<html>b</html>", "assets/app-12345678.js" to "real", "shell-tabs.json" to "{}"))
            val engB = PackStoreEngine(root, kv, builtin, fetcher, listOf(corruptBase, goodBase), publicKeySpkiB64 = testPublicKeyB64)
            val stB = engB.checkSync(manual = true)
            assertTrue(stB.ok)
            assertTrue(stB.readyToSwap)
            assertEquals("pack_fo_b", stB.pendingBundleId)

            // 场景 C：全源失败后，不刷新 30 分钟冷却，修好后立刻 manual=false 能拉到新包
            val rootC = tempRoot()
            try {
                val fetcherC = MockFetcher()
                val deadBase = "https://dead.example/v2/pack/"
                var clock = 1_000_000L
                val engC = PackStoreEngine(rootC, MemoryKv(), builtin, fetcherC, listOf(deadBase), nowMs = { clock }, publicKeySpkiB64 = testPublicKeyB64)
                val failSt = engC.checkSync(manual = false)
                assertFalse(failSt.ok)
                publishToMock(fetcherC, deadBase, "pack_rec_c", mapOf("index.html" to "<html>rec</html>", "shell-tabs.json" to "{}"))
                clock += 5_000L
                val recSt = engC.checkSync(manual = false)
                assertTrue(recSt.ok)
                assertTrue(recSt.readyToSwap)
                assertEquals("pack_rec_c", recSt.pendingBundleId)
            } finally {
                rootC.deleteRecursively()
            }
        } finally {
            root.deleteRecursively()
        }
    }
}
