#!/usr/bin/env node
/**
 * 酔虎詩に遊ぶ (Suiko_uta_ni_asobu) — ローカル chibi-yomi (WASM int4) バッチ実測ランナー
 *
 * Web 本番 (web_chibi/chibi_tts_worker.mjs) と完全同一の chibi-runtime WASM・int4 モデル・
 * words.tsv を用いて、標準入力 JSON のテキスト一覧を高速に一括推論する。
 *
 * 入出力プロトコル:
 *   stdin : {"texts": ["テキスト1", "テキスト2", ...]}
 *   stdout: {"model": "chibi-yomi:int4", "results": { "<text>": { ... } }}
 *
 * キャッシュ:
 *   OS 一時ディレクトリ (<tmpdir>/suiko-chibi-yomi-cache/) に SHA-256 検証済みモデルと
 *   words.tsv を保存し、リポジトリを汚さずに 2 回目以降をオフライン高速実行する。
 */

import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const REPO_ROOT = path.resolve(__dirname, "..");

const RUNTIME_JS_DIR = path.join(REPO_ROOT, "export", "web", "chibi", "runtime", "js");
const CACHE_DIR = path.join(os.tmpdir(), "suiko-chibi-yomi-cache");

function verifyBytes(bytes, want, label) {
  if (bytes.length !== want.size) {
    throw new Error(`${label} のサイズ不一致: actual=${bytes.length}, expected=${want.size}`);
  }
  const actualSha = crypto.createHash("sha256").update(bytes).digest("hex");
  if (actualSha !== String(want.sha256).toLowerCase()) {
    throw new Error(`${label} の SHA-256 不一致: actual=${actualSha}, expected=${want.sha256}`);
  }
}

/**
 * カタログ定義ファイルをローカルキャッシュから読み込み、未取得時のみダウンロードして検証・保存する
 */
async function loadCachedCatalogAsset(fetchMod, catalogName) {
  const { file } = fetchMod.resolve(catalogName);
  const baseName = path.basename(file.file);
  const cachePath = path.join(CACHE_DIR, `${file.sha256}_${baseName}`);

  if (fs.existsSync(cachePath)) {
    const cached = new Uint8Array(fs.readFileSync(cachePath));
    try {
      verifyBytes(cached, file, cachePath);
      return cached;
    } catch {
      fs.rmSync(cachePath, { force: true });
    }
  }

  const url = fetchMod.urlOf(catalogName);
  if (!url) {
    throw new Error(`カタログ ${catalogName} のダウンロード URL を解決できませんでした`);
  }
  console.error(`[chibi_yomi_batch] 初回キャッシュ取得中: ${catalogName} (${(file.size / 1024 / 1024).toFixed(2)} MB)...`);
  const res = await fetch(url);
  if (!res.ok) {
    throw new Error(`ダウンロード失敗 (${catalogName}): ${res.status} ${res.statusText}`);
  }
  const bytes = new Uint8Array(await res.arrayBuffer());
  verifyBytes(bytes, file, url);

  fs.mkdirSync(CACHE_DIR, { recursive: true });
  fs.writeFileSync(cachePath, bytes);
  return bytes;
}

async function readStdinUtf8() {
  const chunks = [];
  for await (const chunk of process.stdin) {
    chunks.push(typeof chunk === "string" ? Buffer.from(chunk, "utf8") : chunk);
  }
  return Buffer.concat(chunks).toString("utf8");
}

/**
 * 本番 chibi_tts_worker.mjs と同じ前処理・文分割で chibi-yomi 推論を実行する
 */
function inferText(reader, frontendMod, rawText) {
  const cleanText = String(rawText || "").trim();
  if (!cleanText) {
    return {
      tokens: "",
      reading: "",
      mora_count: 0,
      phrase_count: 0,
      sentences: [],
      error: "EMPTY_TEXT",
    };
  }

  const sents = frontendMod.sentences(frontendMod.finished(cleanText));
  if (!sents.length) {
    return {
      tokens: "",
      reading: "",
      mora_count: 0,
      phrase_count: 0,
      sentences: [],
      error: "NOTHING_TO_SAY",
    };
  }

  const sentResults = [];
  const tokenParts = [];
  const readingParts = [];
  let totalMoras = 0;
  let totalPhrases = 0;
  const errors = [];

  for (const s of sents) {
    const normalized = s.normalize("NFKC").trim();
    let parsed;
    try {
      parsed = JSON.parse(reader.read(normalized));
    } catch (err) {
      const msg = String(err && err.message ? err.message : err);
      errors.push(msg);
      sentResults.push({ text: normalized, tokens: "", reading: "", mora_count: 0, error: msg });
      continue;
    }

    const tok = String(parsed.tokens || "");
    const kana = String(parsed.reading || "");
    const longArr = Array.isArray(parsed.long) ? parsed.long : [];
    const errMsg = parsed.error ? String(parsed.error) : "";

    if (errMsg) {
      errors.push(errMsg);
    }
    if (tok) {
      tokenParts.push(tok);
      // アクセント句数は / と _ の区切り数 + 1 で概算
      totalPhrases += tok.split(/[/_]/).filter((p) => p.length > 0).length;
    }
    if (kana) {
      readingParts.push(kana);
    }
    totalMoras += longArr.length;
    sentResults.push({
      text: normalized,
      tokens: tok,
      reading: kana,
      mora_count: longArr.length,
      error: errMsg,
    });
  }

  return {
    tokens: tokenParts.join(" _ "),
    reading: readingParts.join(""),
    mora_count: totalMoras,
    phrase_count: totalPhrases,
    sentences: sentResults,
    error: errors.join("; "),
  };
}

async function main() {
  const yomiJsPath = path.join(RUNTIME_JS_DIR, "yomi.mjs");
  const fetchJsPath = path.join(RUNTIME_JS_DIR, "fetch.mjs");
  const frontendJsPath = path.join(RUNTIME_JS_DIR, "frontend.js");

  if (!fs.existsSync(yomiJsPath) || !fs.existsSync(fetchJsPath) || !fs.existsSync(frontendJsPath)) {
    throw new Error(
      `chibi-runtime が見つかりません: ${RUNTIME_JS_DIR}\n` +
      `先に 'node tools/prepare_web_chibi.mjs' を実行してランタイムを配置してください。`
    );
  }

  const rawInput = await readStdinUtf8();
  const payload = JSON.parse(rawInput || "{}");
  const texts = Array.isArray(payload.texts) ? payload.texts : [];

  const [yomiMod, fetchMod, frontendMod] = await Promise.all([
    import(pathToFileURL(yomiJsPath).href),
    import(pathToFileURL(fetchJsPath).href),
    import(pathToFileURL(frontendJsPath).href),
  ]);

  const [modelBytes, wordsBytes] = await Promise.all([
    loadCachedCatalogAsset(fetchMod, "chibi-yomi"),
    loadCachedCatalogAsset(fetchMod, "chibi-yomi:words"),
  ]);
  const wordsText = new TextDecoder("utf-8").decode(wordsBytes);

  const reader = await yomiMod.load(modelBytes, { words: wordsText });

  const results = {};
  for (const txt of texts) {
    const key = String(txt);
    results[key] = inferText(reader, frontendMod, key);
  }

  process.stdout.write(
    JSON.stringify({
      model: "chibi-yomi:int4",
      count: texts.length,
      results,
    })
  );
}

main().catch((err) => {
  console.error(`[chibi_yomi_batch] エラー: ${err && err.stack ? err.stack : err}`);
  process.exit(1);
});
