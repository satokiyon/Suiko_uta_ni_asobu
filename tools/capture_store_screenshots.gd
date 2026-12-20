extends Node
## Google Play ストア掲載用 縦長スクリーンショット（1080x1920）自動撮影スクリプト

const TARGET_SIZE := Vector2i(1080, 1920)
const OUTPUT_DIR := "res://docs/screenshots/store"

var _svp: SubViewport
var _main: Control


func _ready() -> void:
	# 撮影中は音声を完全ミュートし、TTS 発話も抑止する
	AudioServer.set_bus_mute(0, true)

	# 1080x1920 のネイティブ SubViewport を構築
	_svp = SubViewport.new()
	_svp.size = TARGET_SIZE
	_svp.size_2d_override = TARGET_SIZE
	_svp.size_2d_override_stretch = false
	_svp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_svp.transparent_bg = false
	_svp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_svp)

	# SubViewport 内にメインシーンをロード
	var main_scene: PackedScene = load("res://scenes/main.tscn")
	_main = main_scene.instantiate()
	_svp.add_child(_main)

	call_deferred("_run_capture_sequence")


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().process_frame


func _find_poem_by_id(poem_id: String) -> Dictionary:
	var p: Variant = AppState.poems_by_id.get(poem_id, null)
	if p is Dictionary:
		return p
	return {}


func _save_shot(filename: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = _svp.get_texture().get_image()
	var abs_dir: String = ProjectSettings.globalize_path(OUTPUT_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var out_path: String = abs_dir.path_join(filename)
	var err := img.save_png(out_path)
	if err != OK:
		push_error("Failed to save screenshot: %s (err=%d)" % [out_path, err])
	else:
		print("SAVED: %s (%dx%d)" % [out_path, img.get_width(), img.get_height()])


func _apply_display_settings_without_saving() -> void:
	AppState.settings["vertical_mode"] = true
	AppState.settings["kanshi_vertical_mode"] = true
	AppState.settings["kanshi_display_mode"] = "original_only"
	AppState.settings["show_meaning"] = false
	AppState.settings["auto_play"] = false
	AppState.settings["bgm_muted"] = true
	if _main.has_method("_on_settings_changed"):
		_main.call("_on_settings_changed")


func _show_poem_clean(poem_id: String) -> void:
	var poem := _find_poem_by_id(poem_id)
	if poem.is_empty():
		push_error("Poem not found: " + poem_id)
		return
	# 現在のフィルタ済み一覧に合わせるためインデックスも更新
	for i in range(AppState.filtered_poems.size()):
		if str(AppState.filtered_poems[i].get("id", "")) == poem_id:
			AppState.current_index = i
			break
	if TTSManager.has_method("stop"):
		TTSManager.stop()
	_main.call("_display_poem", poem, false)
	if _main.has_method("_update_header_counters"):
		_main.call("_update_header_counters")
	if TTSManager.has_method("stop"):
		TTSManager.stop()
	# 背景クロスフェード・レイアウト再計算が完全に定着するまで待機
	await _wait_frames(45)


func _run_capture_sequence() -> void:
	# 元のユーザー設定を退避（終了時に復元）
	var orig_settings: Dictionary = AppState.settings.duplicate(true)

	# レイアウト初期化と初回描画の安定を待機
	await _wait_frames(30)
	if _main.has_method("_apply_responsive_layout"):
		_main.call("_apply_responsive_layout", true)
	await _wait_frames(20)

	# 1. タイトル画面
	await _save_shot("01_title.png")

	# 朗読画面へ遷移（名作モード）
	_apply_display_settings_without_saving()
	_main.call("_enter_recital", "classic")
	if TTSManager.has_method("stop"):
		TTSManager.stop()
	await _wait_frames(30)

	# 設定再適用（縦書き・現代語訳OFF・返り点付き原文）
	_apply_display_settings_without_saving()
	await _wait_frames(15)

	# 2. 漢詩の画面（静夜思 / 李白 / 月夜の川）
	await _show_poem_clean("c_kan_0001")
	await _save_shot("02_kanshi.png")

	# 3. 和歌の画面（花の色は / 小野小町 / 春の桜）
	await _show_poem_clean("c_wak_0001")
	await _save_shot("03_waka.png")

	# 4. 俳句の画面（夏草や / 松尾芭蕉 / 夏の竹林）
	await _show_poem_clean("c_hai_0004")
	await _save_shot("04_haiku.png")

	# 5. 川柳の画面（泥棒を / 古川柳 / 夕暮れの里）
	await _show_poem_clean("c_sen_0003")
	await _save_shot("05_senryu.png")

	# 6. フィルタ設定の画面（背景が美しい漢詩・静夜思の上で絞り込みモーダルを開く）
	await _show_poem_clean("c_kan_0001")
	var modals: Node = _main.get("_modals")
	if modals != null and modals.has_method("open_filter"):
		modals.call("open_filter")
	await _wait_frames(25)
	await _save_shot("06_filter.png")

	# 退避していた設定をメモリ上で戻して終了
	AppState.settings = orig_settings
	print("ALL_STORE_SCREENSHOTS_DONE")
	get_tree().quit(0)
