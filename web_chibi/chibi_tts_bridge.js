// 酔虎詩に遊ぶ (Suiko_uta_ni_asobu) — chibi-tts ブラウザブリッジ
// Godot Web エクスポートの JavaScriptBridge から window.SuikoChibiTTS 経由で呼び出される。
// GitHub Pages のサブパス（/Suiko_uta_ni_asobu/play/ 等）でも正しく動作するよう、
// 自身のスクリプト URL を基点に相対パスで Web Worker を起動する。
(function () {
  "use strict";

  const SCRIPT_URL = (function resolveScriptUrl() {
    try {
      if (document.currentScript && document.currentScript.src) {
        return document.currentScript.src;
      }
    } catch (_) {
      // ignore
    }
    try {
      return new URL("./chibi/chibi_tts_bridge.js", window.location.href).href;
    } catch (_) {
      return "./chibi/chibi_tts_bridge.js";
    }
  })();

  /**
   * ブラウザが WebAssembly SIMD (v128) をサポートしているかを最小バイト列で判定する
   */
  function hasWasmSimd() {
    try {
      if (typeof WebAssembly !== "object" || typeof WebAssembly.validate !== "function") {
        return false;
      }
      // (module (func (result v128) (v128.const i32x4 0 0 0 0)))
      const simdModule = new Uint8Array([
        0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
        0x01, 0x05, 0x01, 0x60, 0x00, 0x01, 0x7b,
        0x03, 0x02, 0x01, 0x00,
        0x0a, 0x16, 0x01, 0x14, 0x00,
        0xfd, 0x0c,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x0b,
      ]);
      return WebAssembly.validate(simdModule);
    } catch (_) {
      return false;
    }
  }

  const SUPPORTED = (function checkSupported() {
    if (typeof Worker !== "function") return false;
    if (!hasWasmSimd()) return false;
    // chibi-runtime は SHA-256 検証に crypto.subtle（Secure Context: https / localhost）を必要とする
    if (!globalThis.crypto || !globalThis.crypto.subtle) return false;
    return true;
  })();

  let worker = null;
  let state = "idle"; // "idle" | "loading" | "ready" | "error"
  let progress = 0;
  let lastError = "";
  let nextReqId = 1;
  let availableVoices = ["mio", "yamato"];

  // カスタムモデル（./models/model_manifest.json）が配置されていれば起動時に利用可能話者一覧を先読みする
  (function probeCustomManifest() {
    try {
      const manifestUrl = new URL("./models/model_manifest.json", SCRIPT_URL);
      fetch(manifestUrl, { cache: "no-cache" })
        .then((res) => (res.ok ? res.json() : null))
        .then((manifest) => {
          if (manifest && Array.isArray(manifest.voices) && manifest.voices.length > 0) {
            availableVoices = manifest.voices.map((v) => String(v));
          }
        })
        .catch(() => {
          // 未配置時は公式 2 話者（mio, yamato）のまま維持
        });
    } catch (_) {
      // ignore
    }
  })();

  const stateListeners = new Set();
  const pendingRequests = new Map(); // reqId -> { onDone, onError }

  function notifyState() {
    for (const cb of Array.from(stateListeners)) {
      try {
        cb(state, progress, lastError);
      } catch (_) {
        // Godot 側コールバックの例外は隔離する
      }
    }
  }

  function failAllPending(code, message) {
    const entries = Array.from(pendingRequests.entries());
    pendingRequests.clear();
    for (const [reqId, handlers] of entries) {
      try {
        if (handlers.onError) handlers.onError(reqId, code, message);
      } catch (_) {
        // ignore
      }
    }
  }

  function ensureWorker() {
    if (worker) return worker;
    const workerUrl = new URL("./chibi_tts_worker.mjs", SCRIPT_URL);
    worker = new Worker(workerUrl, { type: "module" });

    worker.onmessage = (event) => {
      const msg = event.data || {};
      if (msg.type === "status") {
        state = msg.state || "loading";
        progress = Number(msg.progress) || 0;
        lastError = "";
        notifyState();
        return;
      }
      if (msg.type === "loaded") {
        state = "ready";
        progress = 100;
        lastError = "";
        if (Array.isArray(msg.voices) && msg.voices.length > 0) {
          availableVoices = msg.voices.map((v) => String(v));
        }
        notifyState();
        return;
      }
      if (msg.type === "load_error") {
        state = "error";
        progress = 0;
        lastError = String(msg.message || "モデルの読み込みに失敗しました");
        notifyState();
        failAllPending("LOAD_ERROR", lastError);
        return;
      }
      if (msg.type === "done") {
        const handlers = pendingRequests.get(msg.requestId);
        pendingRequests.delete(msg.requestId);
        if (handlers && handlers.onDone) {
          try {
            handlers.onDone(msg.requestId, msg.pcmBase64, Number(msg.sampleRate) || 24000);
          } catch (_) {
            // ignore
          }
        }
        return;
      }
      if (msg.type === "error") {
        const handlers = pendingRequests.get(msg.requestId);
        pendingRequests.delete(msg.requestId);
        if (handlers && handlers.onError) {
          try {
            handlers.onError(
              msg.requestId,
              String(msg.code || "SYNTH_ERROR"),
              String(msg.message || "音声合成に失敗しました")
            );
          } catch (_) {
            // ignore
          }
        }
      }
    };

    worker.onerror = (err) => {
      state = "error";
      progress = 0;
      lastError = String((err && err.message) || "chibi-tts Worker でエラーが発生しました");
      notifyState();
      failAllPending("WORKER_ERROR", lastError);
      try {
        worker.terminate();
      } catch (_) {
        // ignore
      }
      worker = null;
    };

    return worker;
  }

  const bridge = {
    isSupported: function () {
      return SUPPORTED;
    },

    getState: function () {
      return state;
    },

    getProgress: function () {
      return progress;
    },

    getLastError: function () {
      return lastError;
    },

    getAvailableVoices: function () {
      return availableVoices.slice();
    },

    getAvailableVoicesCsv: function () {
      return availableVoices.join(",");
    },

    addStateListener: function (cb) {
      if (typeof cb === "function") {
        stateListeners.add(cb);
      }
    },

    warmup: function (onStateCb) {
      if (typeof onStateCb === "function") {
        stateListeners.add(onStateCb);
      }
      if (!SUPPORTED) {
        state = "error";
        lastError = "このブラウザ環境は WebAssembly SIMD または暗号化コンテキストに非対応です";
        notifyState();
        return false;
      }
      if (state === "ready") {
        notifyState();
        return true;
      }
      if (state === "loading") {
        notifyState();
        return true;
      }
      try {
        state = "loading";
        progress = 0;
        lastError = "";
        notifyState();
        const w = ensureWorker();
        w.postMessage({ type: "load" });
        return true;
      } catch (err) {
        state = "error";
        lastError = String((err && err.message) || err);
        notifyState();
        return false;
      }
    },

    synthesize: function (text, voice, speed, pitchShift, pitchRange, seed, onDoneCb, onErrorCb) {
      const reqId = nextReqId++;
      if (!SUPPORTED) {
        const msg = "このブラウザ環境は chibi-tts に対応していません";
        if (typeof onErrorCb === "function") {
          setTimeout(() => onErrorCb(reqId, "UNSUPPORTED", msg), 0);
        }
        return reqId;
      }
      if (state === "error") {
        // エラー状態から再試行できるよう Worker をリセットする
        if (worker) {
          try {
            worker.terminate();
          } catch (_) {
            // ignore
          }
          worker = null;
        }
        state = "idle";
        lastError = "";
      }

      pendingRequests.set(reqId, { onDone: onDoneCb, onError: onErrorCb });
      try {
        const w = ensureWorker();
        if (state === "idle") {
          state = "loading";
          progress = 0;
          notifyState();
        }
        w.postMessage({
          type: "speak",
          requestId: reqId,
          text: String(text || ""),
          voice: String(voice || "shizuka"),
          speed: Number(speed) || 0.85,
          pitchShift: Number(pitchShift) || 0.0,
          pitchRange: Number(pitchRange) || 0.95,
          seed: Math.max(0, Math.floor(Number(seed) || 0)),
        });
      } catch (err) {
        pendingRequests.delete(reqId);
        const msg = String((err && err.message) || err);
        if (typeof onErrorCb === "function") {
          setTimeout(() => onErrorCb(reqId, "POST_ERROR", msg), 0);
        }
      }
      return reqId;
    },

    cancel: function (reqId) {
      if (typeof reqId === "number") {
        pendingRequests.delete(reqId);
      }
    },
  };

  window.SuikoChibiTTS = bridge;
})();
