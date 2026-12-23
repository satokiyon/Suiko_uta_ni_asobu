// 酔虎詩に遊ぶ (Suiko_uta_ni_asobu) — Chibi-TTS_cpp Android JNI ラッパー
// SPDX-License-Identifier: MIT

#include <jni.h>
#include <android/log.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "chibi/chibi.h"

#define LOG_TAG "SuikoChibiJNI"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

namespace {

std::mutex g_mutex;
std::unique_ptr<chibi::ChibiTTS> g_tts;
std::string g_loaded_path;
std::string g_last_error;

std::string jstring_to_utf8(JNIEnv *env, jstring jstr) {
    if (!jstr) return {};
    const char *chars = env->GetStringUTFChars(jstr, nullptr);
    if (!chars) return {};
    std::string out(chars);
    env->ReleaseStringUTFChars(jstr, chars);
    return out;
}

std::string resolve_voice_name(const chibi::ChibiTTS &tts, const std::string &requested) {
    const auto &voices = tts.voices();
    if (voices.empty()) return requested;
    for (const auto &v : voices) {
        if (v == requested) return v;
    }
    // 未搭載話者指定時は同性の既存話者へ安全にフォールバック
    if (requested == "shizuka" || requested == "kasumi") {
        for (const auto &v : voices) {
            if (v == "mio") return v;
        }
    } else if (requested == "genbu" || requested == "oboro") {
        for (const auto &v : voices) {
            if (v == "yamato") return v;
        }
    }
    return voices.front();
}

} // namespace

extern "C" {

JNIEXPORT jboolean JNICALL
Java_jp_satokiyon_suikonoutaasobi_SuikoChibiTtsPlugin_nativeInit(
    JNIEnv *env, jobject /*thiz*/, jstring jModelPath, jint threads) {
    const std::string model_path = jstring_to_utf8(env, jModelPath);
    const int n_threads = std::max(1, std::min(8, static_cast<int>(threads)));

    std::lock_guard<std::mutex> lock(g_mutex);
    if (g_tts && g_loaded_path == model_path) {
        return JNI_TRUE;
    }

    try {
        g_last_error.clear();
        auto engine = std::make_unique<chibi::ChibiTTS>(model_path, n_threads);
        g_tts = std::move(engine);
        g_loaded_path = model_path;
        LOGI("Loaded chibi model: %s (threads=%d, voices=%zu)",
             model_path.c_str(), n_threads, g_tts->voices().size());
        return JNI_TRUE;
    } catch (const std::exception &e) {
        g_tts.reset();
        g_loaded_path.clear();
        g_last_error = e.what();
        LOGE("nativeInit failed: %s", g_last_error.c_str());
        return JNI_FALSE;
    } catch (...) {
        g_tts.reset();
        g_loaded_path.clear();
        g_last_error = "Unknown C++ error during nativeInit";
        LOGE("nativeInit failed: unknown error");
        return JNI_FALSE;
    }
}

JNIEXPORT jstring JNICALL
Java_jp_satokiyon_suikonoutaasobi_SuikoChibiTtsPlugin_nativeGetVoicesCsv(
    JNIEnv *env, jobject /*thiz*/) {
    std::lock_guard<std::mutex> lock(g_mutex);
    if (!g_tts) {
        return env->NewStringUTF("");
    }
    std::string csv;
    const auto &voices = g_tts->voices();
    for (size_t i = 0; i < voices.size(); ++i) {
        if (i > 0) csv += ',';
        csv += voices[i];
    }
    return env->NewStringUTF(csv.c_str());
}

JNIEXPORT jstring JNICALL
Java_jp_satokiyon_suikonoutaasobi_SuikoChibiTtsPlugin_nativeGetLastError(
    JNIEnv *env, jobject /*thiz*/) {
    std::lock_guard<std::mutex> lock(g_mutex);
    return env->NewStringUTF(g_last_error.c_str());
}

JNIEXPORT jbyteArray JNICALL
Java_jp_satokiyon_suikonoutaasobi_SuikoChibiTtsPlugin_nativeSynthesize(
    JNIEnv *env, jobject /*thiz*/,
    jstring jText, jstring jVoice,
    jfloat speed, jfloat pitchShift, jfloat pitchRange, jint seed) {
    const std::string text = jstring_to_utf8(env, jText);
    const std::string voice_req = jstring_to_utf8(env, jVoice);

    std::lock_guard<std::mutex> lock(g_mutex);
    g_last_error.clear();
    if (!g_tts) {
        g_last_error = "NOT_INITIALIZED";
        return nullptr;
    }

    try {
        chibi::Options opt;
        opt.voice = resolve_voice_name(*g_tts, voice_req);
        opt.speed = std::max(0.5f, std::min(1.6f, static_cast<float>(speed)));
        opt.pitch_shift = std::max(-0.3f, std::min(0.3f, static_cast<float>(pitchShift)));
        opt.pitch_range = std::max(0.4f, std::min(1.8f, static_cast<float>(pitchRange)));
        opt.seed = static_cast<uint32_t>(std::max(0, static_cast<int>(seed)));
        opt.fast_mode = false; // 音質最優先の NORMAL モード

        std::vector<float> wave = g_tts->speak(text, opt);
        if (wave.empty()) {
            g_last_error = "NOTHING_TO_SAY";
            return nullptr;
        }

        // ピークリミット（0.99）を適用して 16-bit signed little-endian PCM へ変換
        float peak = 0.0f;
        for (float s : wave) {
            if (std::isfinite(s)) {
                const float a = std::fabs(s);
                if (a > peak) peak = a;
            }
        }
        const float scale = (peak > 0.99f) ? (0.99f / peak) : 1.0f;

        const size_t n_samples = wave.size();
        std::vector<uint8_t> pcm(n_samples * 2);
        for (size_t i = 0; i < n_samples; ++i) {
            float s = std::isfinite(wave[i]) ? (wave[i] * scale) : 0.0f;
            if (s > 1.0f) s = 1.0f;
            else if (s < -1.0f) s = -1.0f;
            const int32_t v = (s < 0.0f)
                ? static_cast<int32_t>(std::lround(s * 32768.0f))
                : static_cast<int32_t>(std::lround(s * 32767.0f));
            const int16_t sample = static_cast<int16_t>(std::max(-32768, std::min(32767, v)));
            pcm[i * 2] = static_cast<uint8_t>(sample & 0xFF);
            pcm[i * 2 + 1] = static_cast<uint8_t>((sample >> 8) & 0xFF);
        }

        jbyteArray out = env->NewByteArray(static_cast<jsize>(pcm.size()));
        if (!out) {
            g_last_error = "OOM_PCM_ARRAY";
            return nullptr;
        }
        env->SetByteArrayRegion(out, 0, static_cast<jsize>(pcm.size()),
                                reinterpret_cast<const jbyte *>(pcm.data()));
        return out;
    } catch (const chibi::NothingToRead &) {
        g_last_error = "NOTHING_TO_SAY";
        return nullptr;
    } catch (const std::exception &e) {
        g_last_error = std::string("SYNTH_ERROR:") + e.what();
        LOGE("nativeSynthesize failed: %s", e.what());
        return nullptr;
    } catch (...) {
        g_last_error = "SYNTH_ERROR:unknown";
        LOGE("nativeSynthesize failed: unknown error");
        return nullptr;
    }
}

} // extern "C"
