// 酔虎詩に遊ぶ (Suiko_uta_ni_asobu) — chibi-tts Web Worker (ES Module)
// chibi-runtime (WASM SIMD) の tts / yomi モジュールをバックグラウンドスレッドで実行し、
// 24 kHz 16-bit mono PCM (Base64) をメインスレッドへ返す。

import { load, limitPeak } from "./runtime/js/tts.mjs";
import { fetchChecked } from "./runtime/js/fetch.mjs";
import { finished, sentences } from "./runtime/js/frontend.js";

const VOICE_FALLBACK_MAP = {
  shizuka: "mio",
  kasumi: "mio",
  genbu: "yamato",
  oboro: "yamato",
};

let speaker = null;
let loadingPromise = null;

/**
 * Float32Array (-1.0..1.0) を 16-bit signed little-endian PCM の Base64 文字列へ変換する
 */
function float32ToPcm16Base64(samples) {
  const len = samples.length;
  const buf = new ArrayBuffer(len * 2);
  const view = new DataView(buf);
  for (let i = 0; i < len; i++) {
    let s = samples[i];
    if (!Number.isFinite(s)) s = 0;
    if (s > 1) s = 1;
    else if (s < -1) s = -1;
    const int16 = s < 0 ? Math.round(s * 0x8000) : Math.round(s * 0x7fff);
    view.setInt16(i * 2, int16, true);
  }
  const bytes = new Uint8Array(buf);
  const CHUNK = 0x8000;
  let binary = "";
  for (let i = 0; i < bytes.length; i += CHUNK) {
    binary += String.fromCharCode.apply(null, bytes.subarray(i, i + CHUNK));
  }
  return btoa(binary);
}

/**
 * カスタム 6 話者モデル（./models/model_manifest.json）が配置されていれば SHA-256 検証付きで読み込み、
 * 未配置または読み込み失敗時は公式 2 話者モデル（chibi-tts）へフォールバックする
 */
async function loadCustomOrOfficialModel(emitProgress) {
  try {
    const manifestUrl = new URL("./models/model_manifest.json", import.meta.url);
    const res = await fetch(manifestUrl, { cache: "no-cache" });
    if (res.ok) {
      const manifest = await res.json();
      if (
        manifest &&
        typeof manifest.file === "string" &&
        Number.isInteger(manifest.size) &&
        /^[0-9a-f]{64}$/i.test(String(manifest.sha256 || ""))
      ) {
        const modelUrl = new URL(`./models/${manifest.file}`, import.meta.url).href;
        const bytes = await fetchChecked(
          modelUrl,
          { size: manifest.size, sha256: String(manifest.sha256).toLowerCase() },
          { progress: emitProgress }
        );
        return await load(bytes);
      }
    }
  } catch (err) {
    console.warn("[chibi-tts] カスタムモデル読み込みをスキップし公式モデルへフォールバック:", err);
  }
  return await load("chibi-tts", { progress: emitProgress });
}

function resolveVoiceIndex(spk, voice) {
  if (typeof voice === "number") {
    return voice >= 0 && voice < spk.voices.length ? voice : 0;
  }
  const name = String(voice || "shizuka");
  let idx = spk.voices.indexOf(name);
  if (idx >= 0) return idx;
  const fallbackName = VOICE_FALLBACK_MAP[name];
  if (fallbackName) {
    idx = spk.voices.indexOf(fallbackName);
    if (idx >= 0) return idx;
  }
  return 0;
}

/**
 * chibi-tts (int4) および chibi-yomi (int4) をロードし、初回コンパイルのウォームアップを行う
 */
async function ensureLoaded() {
  if (speaker) return speaker;
  if (loadingPromise) return loadingPromise;

  loadingPromise = (async () => {
    let lastPct = -1;
    const emitProgress = (fraction) => {
      const pct = Math.max(0, Math.min(99, Math.round((Number(fraction) || 0) * 100)));
      if (pct !== lastPct) {
        lastPct = pct;
        postMessage({ type: "status", state: "loading", progress: pct });
      }
    };

    postMessage({ type: "status", state: "loading", progress: 0 });
    const loaded = await loadCustomOrOfficialModel(emitProgress);

    // 初回推論時の WASM JIT コンパイル遅延を先に済ませるための軽量ウォームアップ
    try {
      loaded.speak("こんにちは。", { voice: loaded.voices[0] ?? 0, speed: 1.0 });
    } catch (_) {
      // ウォームアップ失敗は致命的ではないため続行
    }

    speaker = loaded;
    postMessage({
      type: "loaded",
      voices: Array.from(speaker.voices || []),
      sampleRate: speaker.sampleRate || 24000,
    });
    return speaker;
  })().catch((err) => {
    loadingPromise = null;
    throw err;
  });

  return loadingPromise;
}

/**
 * 低水準 WASM Synthesizer.synthesize を呼び出し、pitchShift / pitchRange / seed を反映して合成する
 */
async function handleSpeak(msg) {
  const {
    requestId,
    text,
    voice = "shizuka",
    speed = 0.85,
    pitchShift = 0.0,
    pitchRange = 0.95,
    seed = 0,
  } = msg;

  const spk = await ensureLoaded();
  const cleanText = String(text || "").trim();
  if (!cleanText) {
    postMessage({ type: "error", requestId, code: "NOTHING_TO_SAY", message: "空のテキストです" });
    return;
  }

  const voiceIdx = resolveVoiceIndex(spk, voice);

  const clampedSpeed = Math.max(0.5, Math.min(1.6, Number(speed) || 0.85));
  const clampedPitchShift = Math.max(-0.3, Math.min(0.3, Number(pitchShift) || 0.0));
  const clampedPitchRange = Math.max(0.4, Math.min(1.8, Number(pitchRange) || 0.95));
  const baseSeed = Math.max(0, Math.floor(Number(seed) || 0)) >>> 0;
  const emptyNoise = new Float32Array(0);

  const chunks = [];
  let uttCounter = 0;
  for (const sentence of sentences(finished(cleanText))) {
    const utterances = spk.utterances(sentence);
    for (const utt of utterances) {
      const ids = Uint32Array.from(utt.ids);
      const stress = Uint32Array.from(utt.stress);
      const audio = spk.synthesizer.synthesize(
        ids,
        stress,
        voiceIdx,
        clampedSpeed,
        clampedPitchShift,
        clampedPitchRange,
        (baseSeed + uttCounter) >>> 0,
        emptyNoise,
        emptyNoise
      );
      if (audio && audio.length > 0) {
        chunks.push(audio);
      }
      uttCounter += 1;
    }
  }

  if (!chunks.length) {
    postMessage({
      type: "error",
      requestId,
      code: "NOTHING_TO_SAY",
      message: "chibi-tts は日本語の文のみ読み上げられます",
    });
    return;
  }

  const totalLen = chunks.reduce((sum, c) => sum + c.length, 0);
  const merged = new Float32Array(totalLen);
  let offset = 0;
  for (const c of chunks) {
    merged.set(c, offset);
    offset += c.length;
  }
  limitPeak(merged);

  const pcmBase64 = float32ToPcm16Base64(merged);
  postMessage({
    type: "done",
    requestId,
    pcmBase64,
    sampleRate: spk.sampleRate || 24000,
    samples: merged.length,
  });
}

self.onmessage = async (event) => {
  const data = event.data || {};
  try {
    if (data.type === "load") {
      await ensureLoaded();
    } else if (data.type === "speak") {
      await handleSpeak(data);
    }
  } catch (err) {
    const message = String(err && err.message ? err.message : err);
    if (data.type === "load") {
      postMessage({ type: "load_error", message });
    } else {
      postMessage({
        type: "error",
        requestId: data.requestId,
        code: "SYNTH_ERROR",
        message,
      });
    }
  }
};
