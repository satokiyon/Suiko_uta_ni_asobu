#!/usr/bin/env node
/**
 * 酔虎詩に遊ぶ (Suiko_uta_ni_asobu) — Web エクスポート向け chibi-tts アセット配置スクリプト
 *
 * 使い方:
 *   node tools/prepare_web_chibi.mjs [targetDir]
 *   (targetDir 省略時は export/web)
 *
 * 処理内容:
 *   1. npm pack chibi-runtime@0.4.0 で公式パッケージを取得し一時展開
 *   2. tts / yomi に必要な最小ファイルのみを <targetDir>/chibi/runtime/ へコピー (asr / llm は除外)
 *   3. web_chibi/chibi_tts_bridge.js と chibi_tts_worker.mjs を <targetDir>/chibi/ へコピー
 *   4. <targetDir>/index.html が存在すれば <script src="./chibi/chibi_tts_bridge.js" defer></script> の注入を検証・補完
 */

import { execFileSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const CHIBI_RUNTIME_VERSION = "0.4.0";
const SCRIPT_TAG = '<script src="./chibi/chibi_tts_bridge.js" defer></script>';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const REPO_ROOT = path.resolve(__dirname, "..");

const targetArg = process.argv[2] || "export/web";
const targetDir = path.resolve(REPO_ROOT, targetArg);
const outChibiDir = path.join(targetDir, "chibi");
const outRuntimeDir = path.join(outChibiDir, "runtime");

function runCmd(cmd, args, cwd) {
  const isWin = process.platform === "win32";
  if (isWin && cmd === "npm") {
    return execFileSync("cmd.exe", ["/c", "npm", ...args], {
      cwd,
      encoding: "utf8",
      stdio: ["ignore", "pipe", "pipe"],
    });
  }
  return execFileSync(cmd, args, {
    cwd,
    encoding: "utf8",
    stdio: ["ignore", "pipe", "pipe"],
  });
}

function copyFilteredDir(srcDir, dstDir, filterFn = null) {
  fs.mkdirSync(dstDir, { recursive: true });
  for (const entry of fs.readdirSync(srcDir, { withFileTypes: true })) {
    const srcPath = path.join(srcDir, entry.name);
    const dstPath = path.join(dstDir, entry.name);
    if (filterFn && !filterFn(entry.name, srcPath, entry.isDirectory())) {
      continue;
    }
    if (entry.isDirectory()) {
      copyFilteredDir(srcPath, dstPath, filterFn);
    } else if (entry.isFile()) {
      fs.copyFileSync(srcPath, dstPath);
    }
  }
}

function measureDirBytes(dir) {
  let total = 0;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) total += measureDirBytes(full);
    else if (entry.isFile()) total += fs.statSync(full).size;
  }
  return total;
}

function ensureIndexHtmlScriptTag(htmlPath) {
  if (!fs.existsSync(htmlPath)) {
    console.log(`[prepare_web_chibi] index.html が未生成のためスキップ: ${htmlPath}`);
    return;
  }
  const html = fs.readFileSync(htmlPath, "utf8");
  if (html.includes("chibi_tts_bridge.js")) {
    console.log(`[prepare_web_chibi] index.html に chibi_tts_bridge.js 参照を確認済み`);
    return;
  }
  const headCloseIdx = html.indexOf("</head>");
  if (headCloseIdx < 0) {
    throw new Error(`index.html に </head> が見つかりません: ${htmlPath}`);
  }
  const updated = `${html.slice(0, headCloseIdx)}\t${SCRIPT_TAG}\n${html.slice(headCloseIdx)}`;
  fs.writeFileSync(htmlPath, updated, "utf8");
  console.log(`[prepare_web_chibi] index.html へ chibi_tts_bridge.js を自動注入しました`);
}

function main() {
  const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), "suiko-chibi-"));
  try {
    console.log(`[prepare_web_chibi] chibi-runtime@${CHIBI_RUNTIME_VERSION} を取得中...`);
    const packOut = runCmd(
      "npm",
      ["pack", `chibi-runtime@${CHIBI_RUNTIME_VERSION}`, "--pack-destination", tmpRoot],
      tmpRoot
    ).trim();
    const tgzName = packOut.split(/\r?\n/).pop()?.trim();
    if (!tgzName) {
      throw new Error("npm pack の出力から tarball 名を取得できませんでした");
    }
    const tgzPath = path.join(tmpRoot, tgzName);
    if (!fs.existsSync(tgzPath)) {
      throw new Error(`tarball が見つかりません: ${tgzPath}`);
    }

    runCmd("tar", ["-xzf", tgzPath, "-C", tmpRoot], tmpRoot);
    const pkgDir = path.join(tmpRoot, "package");
    if (!fs.existsSync(pkgDir)) {
      throw new Error(`展開ディレクトリが見つかりません: ${pkgDir}`);
    }

    // 出力先をクリーンに再構築
    fs.mkdirSync(targetDir, { recursive: true });
    fs.rmSync(outChibiDir, { recursive: true, force: true });
    fs.mkdirSync(outRuntimeDir, { recursive: true });

    // js/ 配下（tts / yomi に不要な asr.mjs, llm.mjs, .d.ts を除外）
    const jsExclude = new Set(["asr.mjs", "llm.mjs"]);
    copyFilteredDir(
      path.join(pkgDir, "js"),
      path.join(outRuntimeDir, "js"),
      (name) => !name.endsWith(".d.ts") && !jsExclude.has(name)
    );

    // dist/tts/web/ と dist/yomi/web/ のみコピー（.d.ts は除外、asr / llm は除外）
    for (const mod of ["tts", "yomi"]) {
      const srcMod = path.join(pkgDir, "dist", mod, "web");
      if (!fs.existsSync(srcMod)) {
        throw new Error(`必須モジュールが見つかりません: ${srcMod}`);
      }
      copyFilteredDir(
        srcMod,
        path.join(outRuntimeDir, "dist", mod, "web"),
        (name) => !name.endsWith(".d.ts")
      );
    }

    // Apache-2.0 ライセンスファイルを同梱
    const licenseSrc = path.join(pkgDir, "LICENSE");
    if (fs.existsSync(licenseSrc)) {
      fs.copyFileSync(licenseSrc, path.join(outRuntimeDir, "LICENSE"));
    }

    // ブリッジと Web Worker をコピー
    for (const file of ["chibi_tts_bridge.js", "chibi_tts_worker.mjs"]) {
      const src = path.join(REPO_ROOT, "web_chibi", file);
      if (!fs.existsSync(src)) {
        throw new Error(`ソースファイルが見つかりません: ${src}`);
      }
      fs.copyFileSync(src, path.join(outChibiDir, file));
    }

    // カスタム 6 話者モデル（web_chibi/models/model_manifest.json）が存在する場合は検証して同梱
    const customModelsSrc = path.join(REPO_ROOT, "web_chibi", "models");
    const customManifestSrc = path.join(customModelsSrc, "model_manifest.json");
    if (fs.existsSync(customManifestSrc)) {
      const manifest = JSON.parse(fs.readFileSync(customManifestSrc, "utf8"));
      const modelFile = String(manifest.file || "");
      const modelSrc = path.join(customModelsSrc, modelFile);
      if (!modelFile || !fs.existsSync(modelSrc)) {
        throw new Error(`model_manifest.json が参照するモデルファイルが見つかりません: ${modelSrc}`);
      }
      const bytes = fs.readFileSync(modelSrc);
      const actualSha = crypto.createHash("sha256").update(bytes).digest("hex");
      if (bytes.length !== manifest.size) {
        throw new Error(`カスタムモデルのサイズ不一致: manifest=${manifest.size}, actual=${bytes.length}`);
      }
      if (actualSha !== String(manifest.sha256 || "").toLowerCase()) {
        throw new Error(`カスタムモデルのSHA-256不一致: manifest=${manifest.sha256}, actual=${actualSha}`);
      }
      const outModelsDir = path.join(outChibiDir, "models");
      fs.mkdirSync(outModelsDir, { recursive: true });
      fs.copyFileSync(customManifestSrc, path.join(outModelsDir, "model_manifest.json"));
      fs.copyFileSync(modelSrc, path.join(outModelsDir, modelFile));
      console.log(
        `[prepare_web_chibi] カスタムモデル検証・同梱完了: ${modelFile} (${(bytes.length / 1024 / 1024).toFixed(2)} MB, voices=${(manifest.voices || []).join(",")})`
      );
    } else {
      console.log("[prepare_web_chibi] カスタムモデル未配置のため公式 2 話者モードで構築します");
    }

    // 必須ファイルの存在チェック
    const requiredFiles = [
      "chibi_tts_bridge.js",
      "chibi_tts_worker.mjs",
      "runtime/js/tts.mjs",
      "runtime/js/yomi.mjs",
      "runtime/js/frontend.js",
      "runtime/dist/tts/web/simd/chibi_tts_bg.wasm",
      "runtime/dist/yomi/web/simd/chibi_yomi_bg.wasm",
    ];
    for (const rel of requiredFiles) {
      const p = path.join(outChibiDir, rel);
      if (!fs.existsSync(p)) {
        throw new Error(`必須ファイルの検証に失敗しました: ${p}`);
      }
    }

    // index.html の <script> 注入を検証・補完
    ensureIndexHtmlScriptTag(path.join(targetDir, "index.html"));

    const totalKB = (measureDirBytes(outChibiDir) / 1024).toFixed(1);
    console.log(`[prepare_web_chibi] 完了: ${outChibiDir} (合計 ${totalKB} KB)`);
  } finally {
    fs.rmSync(tmpRoot, { recursive: true, force: true });
  }
}

main();
