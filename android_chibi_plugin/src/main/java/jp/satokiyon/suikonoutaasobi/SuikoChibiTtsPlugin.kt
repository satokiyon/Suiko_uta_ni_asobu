// 酔虎詩に遊ぶ (Suiko_uta_ni_asobu) — Godot Android Plugin v2 (SuikoChibiTTS)
// SPDX-License-Identifier: MIT
package jp.satokiyon.suikonoutaasobi

import android.util.Log
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

class SuikoChibiTtsPlugin(godot: Godot) : GodotPlugin(godot) {

    companion object {
        private const val TAG = "SuikoChibiTtsPlugin"
        private const val ASSET_MODEL_PATH = "chibi/model.bin"
        private const val SAMPLE_RATE = 24000
        private const val DEFAULT_VOICES_CSV = "shizuka,kasumi,mio,genbu,oboro,yamato"

        private val nativeLoaded: Boolean = try {
            System.loadLibrary("suiko_chibi_tts")
            true
        } catch (t: Throwable) {
            Log.e(TAG, "Failed to load libsuiko_chibi_tts.so", t)
            false
        }
    }

    private external fun nativeInit(modelPath: String, threads: Int): Boolean
    private external fun nativeGetVoicesCsv(): String
    private external fun nativeGetLastError(): String
    private external fun nativeSynthesize(
        text: String,
        voice: String,
        speed: Float,
        pitchShift: Float,
        pitchRange: Float,
        seed: Int
    ): ByteArray?

    private val executor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "SuikoChibiTTS-Worker").apply { isDaemon = true }
    }
    private val nextReqId = AtomicInteger(1)
    private val cancelledIds = ConcurrentHashMap.newKeySet<Int>()

    @Volatile
    private var state: String = "idle" // "idle" | "loading" | "ready" | "error"
    @Volatile
    private var progress: Int = 0
    @Volatile
    private var lastError: String = ""
    @Volatile
    private var availableVoicesCsv: String = DEFAULT_VOICES_CSV
    @Volatile
    private var modelAssetAvailable: Boolean? = null

    override fun getPluginName(): String = "SuikoChibiTTS"

    override fun getPluginSignals(): MutableSet<SignalInfo> = mutableSetOf(
        SignalInfo("state_changed", String::class.java, Integer::class.java, String::class.java),
        SignalInfo("synth_done", Integer::class.java, ByteArray::class.java, Integer::class.java),
        SignalInfo("synth_error", Integer::class.java, String::class.java, String::class.java)
    )

    private fun checkModelAssetExists(): Boolean {
        modelAssetAvailable?.let { return it }
        val ctx = activity ?: return false
        val exists = try {
            ctx.assets.open(ASSET_MODEL_PATH).use { true }
        } catch (_: Throwable) {
            false
        }
        modelAssetAvailable = exists
        return exists
    }

    private fun emitState(newState: String, newProgress: Int, errMsg: String = "") {
        state = newState
        progress = newProgress
        lastError = errMsg
        emitSignal("state_changed", newState, Integer.valueOf(newProgress), errMsg)
    }

    /**
     * APK/AAB の assets/chibi/model.bin をアプリ専用内部ストレージ（filesDir/chibi/model.bin）へ展開する。
     * 既に同一サイズで展開済みならコピーをスキップする。
     */
    private fun extractModelIfNeeded(): File {
        val ctx = activity ?: throw IllegalStateException("Android Activity が利用できません")
        val outDir = File(ctx.filesDir, "chibi")
        if (!outDir.exists()) outDir.mkdirs()
        val outFile = File(outDir, "model.bin")
        val tmpFile = File(outDir, "model.bin.tmp")

        val assetSize = try {
            ctx.assets.openFd(ASSET_MODEL_PATH).use { it.length }
        } catch (_: Throwable) {
            -1L
        }
        if (outFile.exists() && outFile.length() > 1024 * 1024 && (assetSize <= 0L || outFile.length() == assetSize)) {
            return outFile
        }

        ctx.assets.open(ASSET_MODEL_PATH).use { input ->
            FileOutputStream(tmpFile).use { output ->
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val read = input.read(buf)
                    if (read <= 0) break
                    output.write(buf, 0, read)
                }
                output.fd.sync()
            }
        }
        if (outFile.exists()) outFile.delete()
        if (!tmpFile.renameTo(outFile)) {
            throw IllegalStateException("model.bin の配置に失敗しました")
        }
        return outFile
    }

    private fun ensureLoadedBlocking(): Boolean {
        if (state == "ready") return true
        if (!nativeLoaded) {
            emitState("error", 0, "libsuiko_chibi_tts.so の読み込みに失敗しました")
            return false
        }
        if (!checkModelAssetExists()) {
            emitState("error", 0, "内蔵モデル (assets/chibi/model.bin) が見つかりません")
            return false
        }
        return try {
            emitState("loading", 20, "")
            val modelFile = extractModelIfNeeded()
            emitState("loading", 60, "")
            val cores = Runtime.getRuntime().availableProcessors().coerceAtLeast(1)
            val threads = cores.coerceAtMost(4)
            val ok = nativeInit(modelFile.absolutePath, threads)
            if (!ok) {
                val err = nativeGetLastError().ifEmpty { "モデルの初期化に失敗しました" }
                emitState("error", 0, err)
                false
            } else {
                val csv = nativeGetVoicesCsv().trim()
                if (csv.isNotEmpty()) {
                    availableVoicesCsv = csv
                }
                emitState("ready", 100, "")
                true
            }
        } catch (t: Throwable) {
            val msg = t.message ?: t.javaClass.simpleName
            Log.e(TAG, "ensureLoadedBlocking failed", t)
            emitState("error", 0, msg)
            false
        }
    }

    @UsedByGodot
    fun isSupported(): Boolean = nativeLoaded && checkModelAssetExists()

    @UsedByGodot
    fun getState(): String = state

    @UsedByGodot
    fun getProgress(): Int = progress

    @UsedByGodot
    fun getLastError(): String = lastError

    @UsedByGodot
    fun getAvailableVoicesCsv(): String = availableVoicesCsv

    @UsedByGodot
    fun warmup(): Boolean {
        if (!isSupported()) {
            emitState("error", 0, "このビルドには chibi-tts モデルが同梱されていません")
            return false
        }
        if (state == "ready") {
            emitState("ready", 100, "")
            return true
        }
        if (state == "loading") {
            return true
        }
        emitState("loading", 5, "")
        executor.execute {
            ensureLoadedBlocking()
        }
        return true
    }

    @UsedByGodot
    fun synthesize(
        text: String,
        voice: String,
        speed: Float,
        pitchShift: Float,
        pitchRange: Float,
        seed: Int
    ): Int {
        val reqId = nextReqId.getAndIncrement()
        if (!isSupported()) {
            emitSignal("synth_error", Integer.valueOf(reqId), "UNSUPPORTED", "chibi-tts ネイティブモデルが利用できません")
            return reqId
        }
        executor.execute {
            if (cancelledIds.remove(reqId)) {
                return@execute
            }
            if (!ensureLoadedBlocking()) {
                emitSignal("synth_error", Integer.valueOf(reqId), "LOAD_ERROR", lastError.ifEmpty { "モデル読み込み失敗" })
                return@execute
            }
            if (cancelledIds.remove(reqId)) {
                return@execute
            }
            val pcm = nativeSynthesize(text, voice, speed, pitchShift, pitchRange, seed)
            if (cancelledIds.remove(reqId)) {
                return@execute
            }
            if (pcm == null || pcm.isEmpty()) {
                val rawErr = nativeGetLastError()
                val code = if (rawErr == "NOTHING_TO_SAY") "NOTHING_TO_SAY" else "SYNTH_ERROR"
                emitSignal("synth_error", Integer.valueOf(reqId), code, rawErr.ifEmpty { "音声合成に失敗しました" })
            } else {
                emitSignal("synth_done", Integer.valueOf(reqId), pcm, Integer.valueOf(SAMPLE_RATE))
            }
        }
        return reqId
    }

    @UsedByGodot
    fun cancel(reqId: Int) {
        if (reqId > 0) {
            cancelledIds.add(reqId)
        }
    }
}
