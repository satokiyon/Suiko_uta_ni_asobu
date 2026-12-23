#!/usr/bin/env node
/**
 * 酔虎詩に遊ぶ (Suiko_uta_ni_asobu) — Android 版 chibi-tts (Chibi-TTS_cpp) 統合スクリプト
 *
 * 使い方:
 *   node tools/setup_android_chibi.mjs [--update-cpp]
 *
 * 処理内容:
 *   1. nnn112358/Chibi-TTS_cpp を android/build/src/main/cpp/chibi_cpp/ へ取得
 *   2. android_chibi_plugin/ 配下の Kotlin / JNI C++ / CMakeLists.txt を android/build/src/main/ へ同期
 *   3. android_chibi_plugin/assets/chibi/model.bin が存在すれば android/build/src/main/assets/chibi/model.bin へコピー
 *   4. android/build/build.gradle に externalNativeBuild (CMake) と noCompress 'bin' を冪等に注入
 *   5. android/build/src/main/AndroidManifest.xml に Godot Plugin v2 メタデータを冪等に注入
 */

import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const REPO_ROOT = path.resolve(__dirname, "..");

const CHIBI_CPP_REPO = "https://github.com/nnn112358/Chibi-TTS_cpp.git";
const PLUGIN_ROOT = path.join(REPO_ROOT, "android_chibi_plugin");
const ANDROID_BUILD_DIR = path.join(REPO_ROOT, "android", "build");
const ANDROID_MAIN_DIR = path.join(ANDROID_BUILD_DIR, "src", "main");
const CHIBI_CPP_DIR = path.join(ANDROID_MAIN_DIR, "cpp", "chibi_cpp");

const updateCpp = process.argv.includes("--update-cpp");

function copyFileEnsuringDir(src, dst) {
  fs.mkdirSync(path.dirname(dst), { recursive: true });
  fs.copyFileSync(src, dst);
}

function ensureChibiCppRepo() {
  if (updateCpp && fs.existsSync(CHIBI_CPP_DIR)) {
    fs.rmSync(CHIBI_CPP_DIR, { recursive: true, force: true });
  }
  if (!fs.existsSync(path.join(CHIBI_CPP_DIR, "include", "chibi", "chibi.h"))) {
    console.log(`[setup_android_chibi] Chibi-TTS_cpp を取得中: ${CHIBI_CPP_REPO}`);
    fs.mkdirSync(path.dirname(CHIBI_CPP_DIR), { recursive: true });
    execFileSync("git", ["clone", "--depth", "1", CHIBI_CPP_REPO, CHIBI_CPP_DIR], {
      stdio: "inherit",
    });
  } else {
    console.log(`[setup_android_chibi] Chibi-TTS_cpp 取得済み: ${CHIBI_CPP_DIR}`);
  }
}

function syncPluginSources() {
  const filesToCopy = [
    ["src/main/cpp/CMakeLists.txt", "cpp/CMakeLists.txt"],
    ["src/main/cpp/chibi_jni.cpp", "cpp/chibi_jni.cpp"],
    [
      "src/main/java/jp/satokiyon/suikonoutaasobi/SuikoChibiTtsPlugin.kt",
      "java/jp/satokiyon/suikonoutaasobi/SuikoChibiTtsPlugin.kt",
    ],
  ];
  for (const [srcRel, dstRel] of filesToCopy) {
    const src = path.join(PLUGIN_ROOT, srcRel);
    const dst = path.join(ANDROID_MAIN_DIR, dstRel);
    if (!fs.existsSync(src)) {
      throw new Error(`プラグインソースが見つかりません: ${src}`);
    }
    copyFileEnsuringDir(src, dst);
  }
  console.log("[setup_android_chibi] Kotlin / JNI C++ / CMakeLists.txt を同期しました");

  const modelSrc = path.join(PLUGIN_ROOT, "assets", "chibi", "model.bin");
  const modelDst = path.join(ANDROID_MAIN_DIR, "assets", "chibi", "model.bin");
  if (fs.existsSync(modelSrc)) {
    copyFileEnsuringDir(modelSrc, modelDst);
    const mb = (fs.statSync(modelDst).size / (1024 * 1024)).toFixed(2);
    console.log(`[setup_android_chibi] 6 話者モデルを同梱しました: ${modelDst} (${mb} MB)`);
  } else {
    console.log(
      `[setup_android_chibi] [WARN] model.bin が未配置です: ${modelSrc}\n` +
        "  Colab ノートブックのセル #8B で生成した model.bin を上記パスへ配置してから再度実行してください。"
    );
  }
}

function patchBuildGradle() {
  const gradlePath = path.join(ANDROID_BUILD_DIR, "build.gradle");
  if (!fs.existsSync(gradlePath)) {
    throw new Error(`build.gradle が見つかりません: ${gradlePath}`);
  }
  let content = fs.readFileSync(gradlePath, "utf8");
  const beginMarker = "// SUIKO_CHIBI_TTS_NATIVE_BEGIN";
  const endMarker = "// SUIKO_CHIBI_TTS_NATIVE_END";
  const block = [
    `    ${beginMarker}`,
    `    externalNativeBuild {`,
    `        cmake {`,
    `            path file("src/main/cpp/CMakeLists.txt")`,
    `        }`,
    `    }`,
    `    androidResources {`,
    `        noCompress 'bin'`,
    `    }`,
    `    ${endMarker}`,
  ].join("\n");

  if (content.includes(beginMarker)) {
    const re = new RegExp(`\\s*${beginMarker}[\\s\\S]*?${endMarker}`);
    content = content.replace(re, `\n${block}`);
    fs.writeFileSync(gradlePath, content, "utf8");
    console.log("[setup_android_chibi] build.gradle の externalNativeBuild ブロックを更新しました");
    return;
  }

  const anchor = "    namespace = 'com.godot.game.app'";
  const idx = content.indexOf(anchor);
  if (idx < 0) {
    throw new Error("build.gradle 内に注入アンカー (namespace = 'com.godot.game.app') が見つかりません");
  }
  const insertAt = idx + anchor.length;
  content = `${content.slice(0, insertAt)}\n\n${block}${content.slice(insertAt)}`;
  fs.writeFileSync(gradlePath, content, "utf8");
  console.log("[setup_android_chibi] build.gradle へ externalNativeBuild (CMake) を追記しました");
}

function patchAndroidManifest() {
  const manifestPath = path.join(ANDROID_MAIN_DIR, "AndroidManifest.xml");
  if (!fs.existsSync(manifestPath)) {
    throw new Error(`AndroidManifest.xml が見つかりません: ${manifestPath}`);
  }
  let content = fs.readFileSync(manifestPath, "utf8");
  const pluginMetaName = "org.godotengine.plugin.v2.SuikoChibiTTS";
  if (content.includes(pluginMetaName)) {
    console.log("[setup_android_chibi] AndroidManifest.xml に SuikoChibiTTS プラグイン登録を確認済み");
    return;
  }
  const metaTag =
    '        <meta-data\n' +
    '            android:name="org.godotengine.plugin.v2.SuikoChibiTTS"\n' +
    '            android:value="jp.satokiyon.suikonoutaasobi.SuikoChibiTtsPlugin" />';
  const appClose = "</application>";
  const idx = content.indexOf(appClose);
  if (idx < 0) {
    throw new Error("AndroidManifest.xml に </application> が見つかりません");
  }
  content = `${content.slice(0, idx)}${metaTag}\n\n    ${content.slice(idx)}`;
  fs.writeFileSync(manifestPath, content, "utf8");
  console.log("[setup_android_chibi] AndroidManifest.xml へ SuikoChibiTTS プラグイン登録を追記しました");
}

function main() {
  if (!fs.existsSync(ANDROID_BUILD_DIR)) {
    throw new Error(
      `android/build が見つかりません: ${ANDROID_BUILD_DIR}\n` +
        "Godot エディタの「プロジェクト > Androidビルドテンプレートをインストール」を先に実行してください。"
    );
  }
  ensureChibiCppRepo();
  syncPluginSources();
  patchBuildGradle();
  patchAndroidManifest();
  console.log("[setup_android_chibi] 完了しました");
}

main();
