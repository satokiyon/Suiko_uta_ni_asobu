# 酔虎詩に遊ぶ (Suiko_uta_ni_asobu)

Godot 4.8 で動作する詩歌鑑賞・朗読アプリケーションです。

## 動作環境
- Godot Engine 4.8

## 実行方法
1. Godot 4.8 で本リポジトリの `project.godot` を開きます。
2. メインシーン（`res://scenes/main.tscn`）を実行します。

## 外部連携・APIキーの取り扱い
- **AivisSpeech 連携**: デフォルトではローカルエンドポイント（`http://127.0.0.1:10101`）に接続します。未起動時はOSのデフォルトTTSへ自動的にフォールバックします。
- **Gemini API 連携（任意）**: アプリ内設定から Gemini API キーを入力すると、Gemini TTS 朗読やリアルタイム創作詩生成を利用できます。入力された API キーは実行時のメモリ上のみで保持され、設定ファイルには保存されません。

## ライセンス
本リポジトリではソースコードとアセットでライセンスが異なります。詳細は各ライセンスファイルを参照してください。

- **ソースコード**: [MIT License](LICENSE)（Copyright (c) 2026 satokiyon）
- **独自アセット**（背景画像・スプライト・BGM/効果音・創作詩データ等）: [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/)（詳細は [LICENSES.txt](LICENSES.txt) を参照）
- **同梱フォント**: SIL Open Font License 1.1（[assets/fonts/FONT_LICENSES.txt](assets/fonts/FONT_LICENSES.txt) および [assets/fonts/OFL.txt](assets/fonts/OFL.txt) を参照）
- **Godot Engine**: MIT License（[LICENSES.txt](LICENSES.txt) を参照）

## セキュリティ
脆弱性やセキュリティ上の問題を発見された場合は、公開 Issue ではなく [SECURITY.md](SECURITY.md) の手順に従って非公開でご報告ください。
