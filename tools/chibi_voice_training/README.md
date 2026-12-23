# `chibi-tts` 新規 4 話者追加（6 話者モデル化）ガイド

このフォルダには、Web 版「酔虎詩に遊ぶ」の `chibi-tts` へ以下の 4 話者を追加し、**計 6 話者のカスタム GGUF モデル（`int4` 約 3.2 MB）** を作成するための Google Colab ノートブックが含まれています。

| 内部 ID | 性別 | 声質イメージ | 備考 |
| --- | --- | --- | --- |
| `mio` | 女性 | 若く澄んだ声（標準） | 公式既存 |
| `shizuka` | 女性 | 落ち着いた大人の声（和歌・現代語訳向き） | 新規追加 |
| `kasumi` | 女性 | ささやく柔らかな声（夜更け・入眠向き） | 新規追加 |
| `yamato` | 男性 | 若く明瞭な声 | 公式既存 |
| `genbu` | 男性 | 渋く深みのある声（漢詩・古典朗読向き） | 新規追加 |
| `oboro` | 男性 | ささやく静かな声（夜更け・入眠向き） | 新規追加 |

---

## 1. ライセンス上の前提（教師データの安全性）

公開アプリ用モデル（Apache-2.0 準拠）の教師データとして、以下の方針を厳守します。

- **使用 OK**:
  - **Irodori-TTS Voice Design（MIT License）**: テキストプロンプトから実在の人物を模倣しない架空の声質を生成します（`chibi-tts` 公式の教師モデルそのもの）。
  - **CC0-1.0 音声コーパス**（`CSS10 Japanese`・`Common Voice Japanese` 等）: パブリックドメインのため商用・AI 学習・再配布が可能です。
- **使用しない**:
  - **Gemini TTS**: 利用規約で API 出力を用いた競合・代替モデルの学習が禁止されています。
  - **AivisSpeech / AivisHub モデル**: 既存話者からの蒸留・クローン再配布は話者の権利・個別規約リスクがあるため使用しません。
  - **JVS / JSUT 等**: 非商用・学術研究限定の規約があるため使用しません。

---

## 2. Google Colab での実行手順

1. [suiko_chibi_add_voices.ipynb](suiko_chibi_add_voices.ipynb) を Google Colab にアップロードして開きます。
2. メニュー「ランタイム」→「ランタイムのタイプを変更」から **GPU（T4 または L4）** を選択します。
3. セルを上から順に実行します。中間ファイルはすべて Google Drive（`/MyDrive/suiko_chibi_training/`）へ保存されるため、Colab が切断されても途中から再開できます。
4. **参照音声の選定（最重要）**:
   - `genbu` / `shizuka` は Irodori-TTS 生成案と CC0 コーパス案を聞き比べてベストな 10〜30 秒 WAV を選定します。
   - `oboro` / `kasumi`（ささやき声）は、完全に無声のヒソヒソ声だと音素認識やピッチ追跡で弾かれやすいため、**「息遣いが多く声量を抑えた、輪郭の聞き取れる柔らかなささやき語り」** を選ぶのがコツです。
5. 各話者の学習前に必ず **`--stop-after reference` の 2 文プレビュー** を試聴し、意図どおりの声質であることを確認してから本学習（700 文・1,000 ステップ）へ進みます。
6. 4 話者すべて（または途中の 4 話者時点でも可）の学習完了後、6 話者一括試聴セルで漢詩・和歌・俳句を聴き比べ、必要であれば `--set <voice>=<radians>` で `phase_noise` を微調整します。
7. 最終セルで GGUF (`int4`) 変換を実行すると、Google Drive の `output/` に以下の 2 ファイルが出力されます：
   - `suiko-chibi-tts-int4.gguf`（約 3.2 MB）
   - `model_manifest.json`（サイズ・SHA-256・搭載話者一覧）

---

## 3. 完成モデルの本アプリへの組み込み手順

1. Google Drive からダウンロードした 2 ファイルを、本リポジトリの `web_chibi/models/` フォルダへ配置します：
   ```text
   web_chibi/
   └── models/
       ├── suiko-chibi-tts-int4.gguf
       └── model_manifest.json
   ```
2. Web アセット配置スクリプトを実行し、SHA-256 検証が通ることを確認します：
   ```powershell
   node tools/prepare_web_chibi.mjs export/web
   ```
3. Godot 4.8 で Web プリセットを再エクスポート後、再度 `node tools/prepare_web_chibi.mjs export/web` を実行して動作確認します。
   - アプリの設定モーダルは `model_manifest.json`（およびロード済みモデル）に含まれる話者を自動検知するため、モデルを配置するだけで 6 話者すべてが「chibi-tts 声質」ドロップダウンに自動的に表示されます。
   - モデル未配置の段階では自動的に公式 2 話者（`mio` / `yamato`）として動作します。
