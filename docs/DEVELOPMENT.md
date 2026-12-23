# 開発者向けガイド（Development Guide）

このドキュメントでは、「酔虎詩に遊ぶ (Suiko_uta_ni_asobu)」の開発環境、プロジェクト構成、アーキテクチャ、データ仕様、およびビルド・エクスポート手順について説明します。

利用者向けの概要・操作ガイドは [README.md](../README.md) を参照してください。

---

## 1. 開発環境・前提条件

- **エンジン**: Godot Engine 4.8（`project.godot` の `config/features` に `"4.8"` を指定）
- **レンダラー**: `gl_compatibility`（デスクトップ・モバイル・Web 互換重視）
- **画面ストレッチ設定**:
  - ベース解像度: `1280 x 720`（PC 起動時はウィンドウ最大化、ウィンドウ表示時はモニター有効領域の約 85% サイズへ自動調整）
  - ストレッチモード: `canvas_items` / アスペクト: `expand`（モバイル・Web・PC の縦横あらゆる画面比率に自動適応）
  - 画面サイズに応じて `UITheme.LayoutMode`（`DESKTOP` / `COMPACT_LANDSCAPE` / `PORTRAIT`）が動的に切り替わるレスポンシブ設計
  - PC 版は `F11` / `Alt + Enter` または設定モーダルから「ウィンドウ最大化 / 全画面 / ウィンドウ表示」を切替・永続化可能

### 起動手順
1. Godot 4.8 エディタでリポジトリ直下の `project.godot` を開きます。
2. メインシーン `res://scenes/main.tscn` を実行（`F5`）します。

---

## 2. ディレクトリ構成

```text
Suiko_uta_ni_asobu/
├── project.godot            # Godot プロジェクト設定（Autoload・描画・ストレッチ設定）
├── scenes/
│   └── main.tscn            # メインシーン（AmbientStage / HUDLayer / ModalLayer / TitleLayer）
├── scripts/
│   ├── app_state.gd         # Autoload: アプリ状態・詩歌DB・フィルタ・お気に入り・設定永続化
│   ├── secure_secret_store.gd # プラットフォーム別セキュア API キー保存（DPAPI / Keychain / Secret Service / モバイル暗号化 / Web Crypto）
│   ├── audio_manager.gd     # Autoload: BGM 12曲クロスフェード再生・効果音管理
│   ├── tts_manager.gd       # Autoload: マルチエンジン TTS 朗読・リアルタイム創作詩生成
│   ├── tts_reading_normalizer.gd # 朗読用テキスト正規化・句切れ分割補助
│   ├── main.gd              # タイトル画面・朗読HUD・入力ショートカット・画面遷移制御
│   ├── modal_panels.gd      # 絞り込み・一覧／BGM選択／読み上げ・設定／作者解説モーダル
│   ├── vertical_poem_view.gd # 縦書き／横書き描画・返り点（レ点/一二点）・漢詩書き下し表示
│   ├── ambient_stage.gd     # 水墨画風背景 12種クロスフェード・季節パーティクル演出
│   └── ui_theme.gd          # 共通配色・テーマ生成・フォントキャッシュ・レイアウト判定
├── pillowfort/
│   ├── storage.gd           # Autoload: 設定・お気に入りの永続化ラッパー
│   └── gamepad.gd           # Autoload: ゲームパッド入力サポート
├── assets/
│   ├── audio/               # bgm_01.ogg〜bgm_12.ogg（和風・中華・ダンジョンシンセ・クラシック全12曲）、sfx_*.wav (4種)
│   ├── backgrounds/         # 水墨画風背景画像 (12種)
│   ├── data/                # poems_classic.json / poems_creative.json / authors.json
│   ├── fonts/               # 詩歌用フォント 6種・UI/記号フォールバックフォント・ライセンス
│   ├── shaders/             # シェーダー資産
│   └── sprites/             # suiko_emblem.png / title_calligraphy.png
├── docs/
│   ├── .gdignore            # Godot が docs/ 配下の画像をインポートしないための除外ファイル
│   ├── DEVELOPMENT.md       # 本ドキュメント
│   └── screenshots/         # README 用スクリーンショット（1280x720）
├── web_chibi/
│   ├── .gdignore            # Godot が web_chibi/ 配下をインポートしないための除外ファイル
│   ├── chibi_tts_bridge.js  # Web 版 Godot <-> Web Worker 間の chibi-tts ブリッジ
│   ├── chibi_tts_worker.mjs # chibi-runtime (WASM) をバックグラウンド実行する Module Worker
│   └── models/              # カスタム 6 話者 GGUF モデル & model_manifest.json 配置先
├── android_chibi_plugin/
│   ├── .gdignore            # Godot が android_chibi_plugin/ 配下をインポートしないための除外ファイル
│   ├── src/main/java/...    # Godot Android Plugin v2 (SuikoChibiTtsPlugin.kt)
│   ├── src/main/cpp/        # Chibi-TTS_cpp JNI ラッパー (chibi_jni.cpp) & CMakeLists.txt
│   └── assets/chibi/        # Android 版 6 話者モデル (model.bin) 配置先
└── tools/
    ├── .gdignore            # Godot が tools/ 配下をインポートしないための除外ファイル
    ├── prepare_web_chibi.mjs # Web エクスポート先へ chibi-runtime (tts/yomi のみ) とブリッジ・カスタムモデルを配置
    ├── setup_android_chibi.mjs # Android Gradle テンプレートへ Chibi-TTS_cpp JNI プラグインと model.bin を統合
    ├── chibi_voice_training/ # Google Colab 用 chibi-tts 4 話者追加（6 話者モデル化）ノートブック＆ガイド
    ├── diversity_matrix.json # AI 創作詩の多様性マトリクス・仮想詩人定義
    ├── build_creative_poems.py    # ジャンル別ソースから poems_creative.json を統合ビルド
    ├── validate_creative_poems.py # スキーマ・返り点・重複・類似度・分布を自動検証
    ├── audit_tts_readings.py      # TTS 読み辞書の静的 Lint・名作副作用チェック・AivisSpeech 実測監査
    └── creative_sources/    # ジャンル別創作詩ソース（kanshi / waka / senryu / haiku）
```

---

## 3. アーキテクチャ概要

状態管理・音声・朗読・ストレージは `project.godot` の `[autoload]` によりシングルトンとして常駐し、シグナル駆動で `main.tscn` 配下の UI と連携します。

```mermaid
flowchart TD
    subgraph Autoloads["Autoload シングルトン"]
        Storage["PillowfortStorage"]
        Gamepad["PillowfortGamepad"]
        AppState["AppState（DB・フィルタ・設定）"]
        Audio["AudioManager（BGM・SFX）"]
        TTS["TTSManager（TTS・AI創作）"]
    end

    subgraph MainScene["scenes/main.tscn (scripts/main.gd)"]
        Ambient["AmbientStage（背景・季節演出）"]
        Title["TitleLayer（タイトル画面）"]
        HUD["HUDLayer（朗読画面・VerticalPoemView）"]
        Modals["ModalLayer（modal_panels.gd）"]
    end

    Storage <--> AppState
    AppState -- "current_poem_changed / settings_changed" --> MainScene
    AppState -- "settings_changed" --> Audio
    HUD -- "朗読操作・設定変更" --> TTS
    TTS -- "recital_started / progress / finished" --> HUD
    TTS -- "realtime_poem_ready" --> AppState
    Modals -- "フィルタ・設定更新" --> AppState
```

### 主要スクリプトの責務

| スクリプト | 主な役割 |
| --- | --- |
| `scripts/app_state.gd` | JSON データの読み込み、モード・ジャンル・属性（季節/テーマ/動物/人物/時代/地域/作者）の AND/OR フィルタ、シャッフル履歴管理、お気に入り・一般設定の永続化（デスクトップ／モバイルは `user://suiko_uta_settings_v1.json` へアトミック保存、単体 Web は `localStorage`、Pillowfort 環境時は `PillowfortStorage`）。 |
| `scripts/secure_secret_store.gd` | API キー専用のプラットフォーム別セキュアストレージ。Windows DPAPI（stdin パイプ経由＋現ユーザー限定 NTFS ACL）、macOS Keychain（`security -i`）、Linux Secret Service（`secret-tool`）、Android/iOS サンドボックス AES 暗号化、Web Crypto（非抽出鍵）＋IndexedDB を統一提供（Fail-Closed）。 |
| `scripts/main.gd` | タイトルオーバーレイと朗読ステージの構築、レスポンシブ再計算、キーボード・タッチスワイプ入力処理、各シグナルの UI 反映。 |
| `scripts/vertical_poem_view.gd` | 縦書き・横書きレイアウト描画。漢詩では `[レ]` `[一]` `[二]` などの返り点タグを解析してルビ状に描画し、`original_only` / `side_by_side` / `replace` の 3 表示モードを切り替え。 |
| `scripts/modal_panels.gd` | 「絞り込み・一覧」「BGM 選択」「読み上げ・設定」「作者解説」の 4 モーダル UI を管理。 |
| `scripts/ambient_stage.gd` | 詩の `bg` キーと `season` に応じて 12 種の水墨画背景をクロスフェードし、季節パーティクルを描画。 |
| `scripts/audio_manager.gd` | 2 基の `AudioStreamPlayer` を交互に使い、BGM 12 曲（和風 4・中華 3・ダンジョンシンセ 2・クラシック 3）を自然なフェードでループ／切替。 |
| `scripts/tts_manager.gd` | ジャンル別の句切れ分割（漢詩の行、和歌 5-7-5-7-7、俳句・川柳 5-7-5）と、OS TTS / Web Speech API / AivisSpeech / Gemini TTS の統一制御、Gemini API による創作詩生成。 |
| `scripts/ui_theme.gd` | 墨・和紙・金・朱を基調としたテーマ生成、`LayoutMode` 判定、フォントおよび記号・絵文字フォールバックのキャッシュ。 |

---

## 4. データファイル仕様

詩歌・作者データは `assets/data/` 配下の UTF-8 JSON ファイルとして管理されています。

### 収録データ規模
- `assets/data/poems_classic.json`: 実在の名作 323 首（`kanshi`: 75, `waka`: 124, `senryu`: 24, `haiku`: 100）
- `assets/data/poems_creative.json`: AI 創作詩 480 首（各ジャンル 120 首・12 名の仮想AI詩人ペルソナによる多彩なテーマ・視点）
- `assets/data/authors.json`: 作者解説 176 名（実在詩人・`酔虎AI詩人` 164 名＋仮想AI詩人ペルソナ 12 名）

### 創作詩データのビルド・検証手順
`tools/creative_sources/` 配下のジャンル別ソース JSON を編集した場合、以下のコマンドで `assets/data/poems_creative.json` を再生成し、形式・返り点・重複・類似度・多様性分布を検証できます。
```powershell
python tools/build_creative_poems.py --strict
python tools/validate_creative_poems.py --strict
# TTS 読み辞書のオフライン静的 Lint（重複・スペース跨ぎ・二次置換衝突検査）
python tools/audit_tts_readings.py --offline-lint
# ローカル AivisSpeech 起動時に全創作詩の実測読みを監査
python tools/audit_tts_readings.py --audit-aivis --include-meaning
```

### 詩歌レコードのスキーマ例（`poems_classic.json` / `poems_creative.json`）

```json
{
  "id": "c_kan_0001",
  "mode": "classic",
  "type": "kanshi",
  "title": "静夜思",
  "text": "牀前 明月を看る\n疑うらくは是れ 地上の霜かと\n頭を挙げて 山月を望み\n頭を低れて 故郷を思う",
  "original": "牀前看月光\n疑是地上霜\n挙頭望山月\n低頭思故郷",
  "chinese": "牀前看月光\n疑是地上霜\n挙頭望山月\n低頭思故郷",
  "meaning": "寝床の前に差し込む明るい月の光を見て、地面に降りた霜かと思った。頭を上げて山の端の月を眺め、頭を垂れて遠い故郷を思い出す。",
  "author": "李白",
  "era": "唐",
  "region": "長安・蜀",
  "season": "秋",
  "theme": "月",
  "animal": "なし",
  "person": "旅人",
  "bg": "bg_moon_river",
  "kaeriten": "牀前看[二]月光[一]\n疑是地上霜\n挙[レ]頭望[二]山月[一]\n低[レ]頭思[二]故郷[一]"
}
```

- `type`: `"kanshi"` / `"waka"` / `"senryu"` / `"haiku"`
- `bg`: `ambient_stage.gd` の `BG_MAP` に定義された背景キー（未定義時は `bg_moon_river` にフォールバック）
- `kaeriten`（漢詩のみ任意）: `[レ]` `[一]` `[二]` などの角括弧記法で返り点を指定

### 作者レコードのスキーマ例（`authors.json`）

```json
{
  "李白": {
    "era": "唐",
    "region": "長安・蜀",
    "bio": "盛唐を代表する詩人（701-762）。..."
  }
}
```

---

## 5. TTS 連携とセキュリティ設計

- **マルチエンジン対応（`scripts/tts_manager.gd`）**:
  - `default`: デスクトップでは OS 標準 TTS、Web エクスポート時はブラウザの Web Speech API を使用します。
  - `chibi`（Web 版限定）: ブラウザ内蔵の `chibi-runtime`（WebAssembly SIMD・Web Worker 実行）により、`chibi-tts`＋`chibi-yomi`（ともに `int4`、合計約 10 MB）で 24 kHz 日本語音声を端末内完結で合成します。未選択時はダウンロードを行わず、初回選択時に SHA-256 検証付きで取得してブラウザの Cache Storage に保存します。標準 2 話者（`mio` / `yamato`）に加え、`web_chibi/models/` にカスタム 6 話者モデル（`shizuka` / `kasumi` / `genbu` / `oboro` 追加）を配置すると自動で 6 話者すべてが選択肢へ反映されます（学習手順は `tools/chibi_voice_training/README.md` を参照）。朗読トーン（`pitch_shift` / `pitch_range`）・24 句 LRU 先読みキャッシュに対応し、非対応ブラウザや障害時は `default` へ自動フォールバックします。
  - `aivis`: ローカルの AivisSpeech API（デフォルト `http://127.0.0.1:10101`）へ `audio_query` → `synthesis` の 2 段階でリクエストします。接続失敗・タイムアウト時は `default` へ自動フォールバックします。
  - `gemini`: 設定された Gemini API キーを用いて Gemini TTS で音声を生成します。また創作モードではリアルタイム詩歌生成にも利用できます。
- **API キーの安全な永続化（Fail-Closed 設計）**:
  - `AppState` の一般設定永続化（`user://suiko_uta_settings_v1.json`・`localStorage`・`PillowfortStorage`）からは `gemini_api_key` を常に除外します。
  - API キー本体は `scripts/secure_secret_store.gd` により各プラットフォームの保護機構へ分離保存します（デスクトップでは `OS.execute_with_pipe` の標準入力パイプ経由で受け渡し、コマンドライン引数への平文露出を防止）。
  - Web ブラウザ版はオプトイン（`web_remember_api_key` デフォルト OFF）とし、ON 時のみ Web Crypto API（`extractable: false`）＋ IndexedDB で暗号化保存します。
  - 保護ストレージが利用不可の環境では平文フォールバックを行わず、セッション中のみメモリ保持します。

---

## 6. ビルド・エクスポートと動作確認

### エクスポート設定と機密情報の分離
- **非機密プリセット（`export_presets.cfg`）**: Windows Desktop / Web / Android 向けの共通設定（出力パス、パッケージID `jp.satokiyon.suikonoutaasobi`、権限、アイコン、バージョン等）を含み、Git で管理されています。
- **機密情報（`.godot/export_credentials.cfg`）**: Godot 4.8 では Android キーストアのパス・エイリアス・パスワード等の認証情報が `.godot/export_credentials.cfg` に自動分離されます（`.godot/` は `.gitignore` 対象のため Git にはコミットされません）。

### Godot GUI からの手動ビルド手順
1. Godot 4.8 エディタで `project.godot` を開き、上部メニューの **「プロジェクト」→「エクスポート...」** を開きます。
2. 対象プリセット（**Windows Desktop** / **Web** / **Android**）を選択します。
   - **Windows Desktop**: `export/windows/酔虎詩に遊ぶ.exe`（`.pck` 埋め込み単一実行ファイル）を出力します。
   - **Web**: `export/web/index.html` 一式（PWA 対応・Thread Support 無効で汎用静的ホスティング対応）を出力します。エクスポート後、以下のコマンドを実行して `chibi-tts` 用の WebAssembly ランタイム（`tts` / `yomi` のみ約 450 KB）およびブリッジ JS を `export/web/chibi/` へ配置してください（GitHub Pages の自動デプロイ `.github/workflows/deploy-pages.yml` でも同じスクリプトが自動実行されます）。
     ```powershell
     node tools/prepare_web_chibi.mjs export/web
     ```
   - **Android**: `export/android/酔虎詩に遊ぶ.aab`（Google Play 提出用 Gradle AAB ビルド・`arm64-v8a` / `x86_64` 対応・署名済み）を出力します。Android ビルドテンプレートの初回セットアップ後、または `android_chibi_plugin/` 更新後に以下を実行して `Chibi-TTS_cpp` JNI プラグインおよび 6 話者 `model.bin` を `android/build/` へ同期してください。
     ```powershell
     node tools/setup_android_chibi.mjs
     ```
3. **「プロジェクトをエクスポート...」** をクリックし、リリースビルドを作成する場合は **「デバッグ付きでエクスポート」のチェックを外して** 保存します。

> [!NOTE]
> **別環境で初めて Android ビルドを行う場合**
> 「プロジェクト > エクスポート > Android」の「キーストア」項目（リリース／デバッグ）に、ローカルのキーストアファイル・エイリアス・パスワードを再設定してください（設定は `.godot/export_credentials.cfg` にローカル保存されます）。
> また、初回エクスポート前に `export/windows`・`export/web`・`export/android` フォルダが存在しない場合は作成してください。

### 次回バージョンアップ時に更新する箇所
- `project.godot`: `application/config/version`
- `export_presets.cfg`（または Godot GUI のエクスポート設定）:
  - **Windows Desktop**: `application/file_version`・`application/product_version`
  - **Android**: `version/code`（整数をインクリメント）・`version/name`

### 任意の解像度での起動確認
- PC 版は通常ウィンドウ最大化（または前回保存した表示モード）で起動しますが、実行ファイルや Godot CLI に `--windowed --resolution 1280x720` や `--windowed --resolution 720x1280` などの CLI 引数を渡すことで自動ウィンドウ調整を上書きし、デスクトップ横長・モバイル縦長レイアウトの動作やスクリーンショット撮影を再現できます。
  ```powershell
  .\酔虎詩に遊ぶ.exe --windowed --resolution 1280x720 --position 60,60
  ```
- **ドキュメント用画像の除外**: `docs/.gdignore` を配置しているため、`docs/screenshots/` に追加した画像は Godot エディタのリソースインポート対象になりません。
