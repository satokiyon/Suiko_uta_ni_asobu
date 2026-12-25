extends Control
## Main screen for 酔虎詩に遊ぶ: Title intro + Serene Poetry Recital Stage.

@onready var ambient_stage: Control = $AmbientStage
@onready var hud_layer: CanvasLayer = $HUDLayer
@onready var modal_layer: CanvasLayer = $ModalLayer
@onready var title_overlay: Control = $TitleLayer/TitleOverlay

var _layout_mode: int = UITheme.LayoutMode.DESKTOP
var _last_vp_size: Vector2 = Vector2.ZERO
var _last_safe_insets: Dictionary = {"left": 0.0, "top": 0.0, "right": 0.0, "bottom": 0.0}

# Title overlay refs
var _title_margin: MarginContainer
var _title_card: PanelContainer
var _title_vbox: VBoxContainer
var _title_emblem: TextureRect
var _title_calligraphy: TextureRect
var _title_lbl: Label
var _title_sub_lbl: Label
var _title_count_lbl: Label
var _title_resume_box: VBoxContainer
var _title_resume_btn: Button
var _title_resume_summary_lbl: Label
var _title_btn_grid: GridContainer
var _title_start_btn: Button
var _title_creative_btn: Button

# Recital HUD refs
var _recital_root: MarginContainer
var _main_v: VBoxContainer
var _top_container: VBoxContainer
var _top_row1: HBoxContainer
var _top_row2: HBoxContainer
var _top_left_pad: Control
var _brand_calligraphy: TextureRect
var _brand_lbl: Label
var _mode_badge_lbl: Label
var _counter_lbl: Label
var _bgm_pill_btn: Button
var _filter_btn: Button
var _settings_btn: Button

var _stage_scroll: ScrollContainer
var _stage_v: VBoxContainer
var _poem_card: PanelContainer
var _card_v: VBoxContainer
var _poem_title_lbl: Label
var _poem_view: CenterContainer
var _poem_meta_lbl: Label
var _progress_bar: ProgressBar
var _phase_lbl: Label

var _meaning_panel: PanelContainer
var _meaning_head_lbl: Label
var _meaning_lbl: Label

var _dock_panel: PanelContainer
var _dock_vbox: VBoxContainer
var _dock_row1: HBoxContainer
var _dock_row2: HBoxContainer
var _dock_row3: HBoxContainer
var _prev_btn: Button
var _play_btn: Button
var _next_btn: Button
var _auto_btn: Button
var _shuffle_btn: Button
var _fav_btn: Button
var _meaning_btn: Button
var _author_btn: Button
var _orient_btn: Button
var _kanshi_mode_btn: Button
var _ai_create_btn: Button

var _toast_panel: PanelContainer
var _toast_lbl: Label
var _toast_tween: Tween
var _poem_fade_tween: Tween

var _modals: Control
var _in_title: bool = true
var _swipe_start: Vector2 = Vector2.ZERO
var _swiping: bool = false


func _ready() -> void:
	_layout_mode = UITheme.get_layout_mode(self)
	_last_vp_size = UITheme.get_viewport_size(self)
	_last_safe_insets = UITheme.get_safe_area_insets(self)
	theme = UITheme.build_theme(_layout_mode, _last_vp_size)
	_build_title_overlay()
	_build_recital_hud()
	_build_modals()
	_apply_responsive_layout(true)

	get_viewport().size_changed.connect(_on_viewport_resized)
	# モバイル端末で起動直後のフレームにビューポートサイズや Safe Area が確定するケースに備えて再評価する
	call_deferred("_on_viewport_resized")

	AppState.current_poem_changed.connect(_on_current_poem_changed)
	AppState.playlist_changed.connect(_update_header_counters)
	AppState.favorites_changed.connect(_update_fav_button)
	AppState.settings_changed.connect(_on_settings_changed)
	AppState.status_message.connect(_show_toast)

	AudioManager.bgm_changed.connect(func(_idx: int, track_name: String) -> void:
		if _bgm_pill_btn != null:
			_bgm_pill_btn.text = "♪ " + track_name
	)

	TTSManager.recital_started.connect(_on_recital_started)
	TTSManager.recital_progress.connect(_on_recital_progress)
	TTSManager.recital_finished.connect(_on_recital_finished)
	TTSManager.realtime_poem_ready.connect(_on_realtime_poem_ready)

	_display_poem(AppState.get_current_poem(), false)
	_update_header_counters()
	_sync_dock_labels()
	_sync_title_resume_ui()

	# Web 版で前回 chibi-tts を選択していた場合は起動時に裏で事前ロードを開始する
	if AppState.get_effective_tts_engine() == "chibi":
		TTSManager.warmup_chibi_tts()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_SIZE_CHANGED:
		call_deferred("_on_viewport_resized")


func _safe_insets_changed(a: Dictionary, b: Dictionary) -> bool:
	for k in ["left", "top", "right", "bottom"]:
		if absf(float(a.get(k, 0.0)) - float(b.get(k, 0.0))) >= 2.0:
			return true
	return false


func _on_viewport_resized() -> void:
	var new_vp := UITheme.get_viewport_size(self)
	var new_mode := UITheme.get_layout_mode(self)
	var new_safe := UITheme.get_safe_area_insets(self)
	var safe_changed := _safe_insets_changed(_last_safe_insets, new_safe)
	if new_mode == _layout_mode and new_vp.distance_to(_last_vp_size) < 4.0 and not safe_changed:
		return
	var old_scale := UITheme.get_ui_scale(_layout_mode, _last_vp_size)
	var new_scale := UITheme.get_ui_scale(new_mode, new_vp)
	var mode_changed := (new_mode != _layout_mode) or (absf(new_scale - old_scale) > 0.02)
	_layout_mode = new_mode
	_last_vp_size = new_vp
	_last_safe_insets = new_safe
	if mode_changed:
		theme = UITheme.build_theme(_layout_mode, _last_vp_size)
		title_overlay.theme = theme
		if _recital_root != null:
			_recital_root.theme = theme
		if _modals != null:
			_modals.theme = theme
	_apply_responsive_layout(mode_changed)
	if _poem_view != null:
		_poem_view.set_layout_metrics(_layout_mode, _last_vp_size)
	_sync_dock_labels()


# -------------------------------------------------------------------------
# Title Intro Overlay
# -------------------------------------------------------------------------
func _build_title_overlay() -> void:
	title_overlay.theme = theme

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.04, 0.06, 0.56)
	title_overlay.add_child(dim)

	_title_margin = MarginContainer.new()
	_title_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	title_overlay.add_child(_title_margin)

	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_title_margin.add_child(center)

	_title_card = PanelContainer.new()
	_title_card.custom_minimum_size = Vector2(640, 420)
	_title_card.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.05, 0.06, 0.09, 0.84), UITheme.COL_GOLD_BRIGHT, 20, 1, 36, 30))
	center.add_child(_title_card)

	_title_vbox = VBoxContainer.new()
	_title_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_vbox.add_theme_constant_override("separation", 16)
	_title_card.add_child(_title_vbox)

	# Suiko sumi-e emblem
	_title_emblem = TextureRect.new()
	if ResourceLoader.exists("res://assets/sprites/suiko_emblem.png"):
		_title_emblem.texture = load("res://assets/sprites/suiko_emblem.png")
	_title_emblem.custom_minimum_size = Vector2(148, 134)
	_title_emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_title_emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_title_vbox.add_child(_title_emblem)

	var title_tex: Texture2D = null
	if ResourceLoader.exists("res://assets/sprites/title_calligraphy.png"):
		var loaded_tex: Variant = load("res://assets/sprites/title_calligraphy.png")
		if loaded_tex is Texture2D:
			title_tex = loaded_tex

	_title_calligraphy = TextureRect.new()
	_title_calligraphy.texture = title_tex
	_title_calligraphy.custom_minimum_size = Vector2(360, 78)
	_title_calligraphy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_title_calligraphy.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_title_calligraphy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_title_calligraphy.visible = (title_tex != null)
	_title_vbox.add_child(_title_calligraphy)

	_title_lbl = Label.new()
	_title_lbl.text = "酔虎詩に遊ぶ"
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_lbl.add_theme_font_size_override("font_size", 46)
	_title_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_MAIN)
	_title_lbl.add_theme_constant_override("outline_size", 4)
	_title_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.9))
	_title_lbl.visible = (title_tex == null)
	_title_vbox.add_child(_title_lbl)

	_title_sub_lbl = Label.new()
	_title_sub_lbl.text = "古今の漢詩・和歌・川柳・俳句と創作詩を、ゆったりとした調べとともに"
	_title_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_sub_lbl.add_theme_font_size_override("font_size", 16)
	_title_sub_lbl.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
	_title_vbox.add_child(_title_sub_lbl)

	_title_count_lbl = Label.new()
	_title_count_lbl.text = "実在の名作 %d首 ／ AI創作詩 %d首 ／ ゆったりBGM 20曲収録" % [
		AppState.poems_classic.size(), AppState.poems_creative.size()
	]
	_title_count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_count_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_count_lbl.add_theme_font_size_override("font_size", 14)
	_title_count_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_SUB)
	_title_vbox.add_child(_title_count_lbl)

	# 前回のフィルタ・モード設定のまま再開するボタン（保存済みセッションがある場合のみ表示）
	_title_resume_box = VBoxContainer.new()
	_title_resume_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_resume_box.add_theme_constant_override("separation", 6)
	_title_resume_box.visible = false

	var resume_center := CenterContainer.new()
	_title_resume_btn = Button.new()
	_title_resume_btn.text = "前回の設定で続ける"
	_title_resume_btn.custom_minimum_size = Vector2(404, 54)
	_title_resume_btn.add_theme_font_size_override("font_size", 20)
	_title_resume_btn.focus_mode = Control.FOCUS_NONE
	UITheme.style_accent_button(_title_resume_btn, true)
	_title_resume_btn.pressed.connect(func() -> void: _enter_recital(""))
	resume_center.add_child(_title_resume_btn)
	_title_resume_box.add_child(resume_center)

	_title_resume_summary_lbl = Label.new()
	_title_resume_summary_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_resume_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_resume_summary_lbl.add_theme_font_size_override("font_size", 13)
	_title_resume_summary_lbl.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
	_title_resume_box.add_child(_title_resume_summary_lbl)

	_title_vbox.add_child(_title_resume_box)

	var btn_center := CenterContainer.new()
	_title_btn_grid = GridContainer.new()
	_title_btn_grid.columns = 2
	_title_btn_grid.add_theme_constant_override("h_separation", 14)
	_title_btn_grid.add_theme_constant_override("v_separation", 14)
	btn_center.add_child(_title_btn_grid)

	_title_start_btn = Button.new()
	_title_start_btn.text = "名作の朗読を聴く"
	_title_start_btn.custom_minimum_size = Vector2(210, 52)
	_title_start_btn.add_theme_font_size_override("font_size", 19)
	_title_start_btn.focus_mode = Control.FOCUS_NONE
	UITheme.style_accent_button(_title_start_btn, true)
	_title_start_btn.pressed.connect(func() -> void: _enter_recital("classic"))
	_title_btn_grid.add_child(_title_start_btn)

	_title_creative_btn = Button.new()
	_title_creative_btn.text = "創作モードで聴く"
	_title_creative_btn.custom_minimum_size = Vector2(180, 52)
	_title_creative_btn.add_theme_font_size_override("font_size", 17)
	_title_creative_btn.focus_mode = Control.FOCUS_NONE
	UITheme.style_accent_button(_title_creative_btn, false)
	_title_creative_btn.pressed.connect(func() -> void: _enter_recital("creative"))
	_title_btn_grid.add_child(_title_creative_btn)

	_title_vbox.add_child(btn_center)


func _sync_title_resume_ui() -> void:
	if _title_resume_box == null:
		return
	var can_resume := AppState.has_saved_session
	_title_resume_box.visible = can_resume
	if can_resume and _title_resume_summary_lbl != null:
		_title_resume_summary_lbl.text = AppState.get_resume_summary_text()
	var s := UITheme.get_ui_scale(_layout_mode, _last_vp_size)
	if _title_resume_btn != null:
		UITheme.style_accent_button(_title_resume_btn, true, _layout_mode, s)
	if _title_start_btn != null:
		UITheme.style_accent_button(_title_start_btn, not can_resume, _layout_mode, s)
	if _title_creative_btn != null:
		UITheme.style_accent_button(_title_creative_btn, false, _layout_mode, s)


func _enter_recital(mode: String = "") -> void:
	AudioManager.play_sfx("chime")
	_in_title = false
	if not mode.is_empty():
		AppState.set_filter("mode", mode)
	var tw := create_tween()
	tw.tween_property(title_overlay, "modulate:a", 0.0, 0.55).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func() -> void:
		title_overlay.visible = false
		_recital_root.visible = true
		if AppState.is_ai_realtime_every_enabled() and AppState.get_current_poem().is_empty():
			_advance_realtime_every_poem(false)
		else:
			TTSManager.start_recital(AppState.get_current_poem())
		_sync_dock_labels()
	)


# -------------------------------------------------------------------------
# Main Recital HUD (CanvasLayer layer=10)
# -------------------------------------------------------------------------
func _build_recital_hud() -> void:
	_recital_root = MarginContainer.new()
	_recital_root.name = "RecitalRoot"
	_recital_root.theme = theme
	_recital_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_recital_root.add_theme_constant_override("margin_left", 24)
	_recital_root.add_theme_constant_override("margin_right", 24)
	_recital_root.add_theme_constant_override("margin_top", 10)
	_recital_root.add_theme_constant_override("margin_bottom", 10)
	_recital_root.mouse_filter = Control.MOUSE_FILTER_PASS
	_recital_root.visible = false
	hud_layer.add_child(_recital_root)

	_main_v = VBoxContainer.new()
	_main_v.add_theme_constant_override("separation", 6)
	_main_v.mouse_filter = Control.MOUSE_FILTER_PASS
	_recital_root.add_child(_main_v)

	# --- TOP BAR (clear of top-left host Play menu with left spacer) ---
	_top_container = VBoxContainer.new()
	_top_container.add_theme_constant_override("separation", 8)
	_top_container.mouse_filter = Control.MOUSE_FILTER_PASS
	_main_v.add_child(_top_container)

	_top_row1 = HBoxContainer.new()
	_top_row1.add_theme_constant_override("separation", 10)
	_top_row1.mouse_filter = Control.MOUSE_FILTER_PASS
	_top_container.add_child(_top_row1)

	_top_row2 = HBoxContainer.new()
	_top_row2.add_theme_constant_override("separation", 10)
	_top_row2.mouse_filter = Control.MOUSE_FILTER_PASS
	_top_row2.visible = false
	_top_container.add_child(_top_row2)

	_top_left_pad = Control.new()
	_top_left_pad.custom_minimum_size = Vector2(44, 1)
	_top_left_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_row1.add_child(_top_left_pad)

	var brand_tex: Texture2D = null
	if ResourceLoader.exists("res://assets/sprites/title_calligraphy.png"):
		var loaded_b: Variant = load("res://assets/sprites/title_calligraphy.png")
		if loaded_b is Texture2D:
			brand_tex = loaded_b

	_brand_calligraphy = TextureRect.new()
	_brand_calligraphy.texture = brand_tex
	_brand_calligraphy.custom_minimum_size = Vector2(168, 36)
	_brand_calligraphy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_brand_calligraphy.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_brand_calligraphy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_brand_calligraphy.visible = (brand_tex != null)
	_top_row1.add_child(_brand_calligraphy)

	_brand_lbl = Label.new()
	_brand_lbl.text = "酔虎詩に遊ぶ"
	_brand_lbl.add_theme_font_size_override("font_size", 20)
	_brand_lbl.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
	_brand_lbl.add_theme_constant_override("outline_size", 3)
	_brand_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_brand_lbl.visible = (brand_tex == null)
	_top_row1.add_child(_brand_lbl)

	_mode_badge_lbl = Label.new()
	_mode_badge_lbl.add_theme_font_size_override("font_size", 15)
	_mode_badge_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_SUB)
	_mode_badge_lbl.add_theme_constant_override("outline_size", 2)
	_mode_badge_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_mode_badge_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_top_row1.add_child(_mode_badge_lbl)

	_counter_lbl = Label.new()
	_counter_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_counter_lbl.clip_text = true
	_counter_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_counter_lbl.add_theme_font_size_override("font_size", 15)
	_counter_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM)
	_counter_lbl.add_theme_constant_override("outline_size", 2)
	_counter_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_top_row1.add_child(_counter_lbl)

	_bgm_pill_btn = _make_hud_btn("♪ " + AudioManager.get_current_track_name())
	_bgm_pill_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		_modals.open_bgm()
	)
	_top_row1.add_child(_bgm_pill_btn)

	_filter_btn = _make_hud_btn("絞り込み・一覧")
	_filter_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		_modals.open_filter()
	)
	_top_row1.add_child(_filter_btn)

	_settings_btn = _make_hud_btn("読み上げ・設定")
	_settings_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		_modals.open_settings()
	)
	_top_row1.add_child(_settings_btn)

	# --- CENTER POEM STAGE (ScrollContainer safety net for very tall poems on small screens) ---
	_stage_scroll = ScrollContainer.new()
	_stage_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_stage_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	_main_v.add_child(_stage_scroll)

	_stage_v = VBoxContainer.new()
	_stage_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_v.alignment = BoxContainer.ALIGNMENT_CENTER
	_stage_v.add_theme_constant_override("separation", 8)
	_stage_v.mouse_filter = Control.MOUSE_FILTER_PASS
	_stage_scroll.add_child(_stage_v)

	_poem_card = PanelContainer.new()
	_poem_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_poem_card.custom_minimum_size = Vector2(780, 190)
	_poem_card.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.05, 0.06, 0.09, 0.72), UITheme.COL_GOLD_BORDER, 18, 1, 26, 12))
	_poem_card.mouse_filter = Control.MOUSE_FILTER_PASS
	_stage_v.add_child(_poem_card)

	_card_v = VBoxContainer.new()
	_card_v.alignment = BoxContainer.ALIGNMENT_CENTER
	_card_v.add_theme_constant_override("separation", 6)
	_card_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_poem_card.add_child(_card_v)

	_poem_title_lbl = Label.new()
	_poem_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_poem_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_poem_title_lbl.add_theme_font_size_override("font_size", 16)
	_poem_title_lbl.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
	_poem_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_v.add_child(_poem_title_lbl)

	var PoemViewScript: GDScript = load("res://scripts/vertical_poem_view.gd")
	_poem_view = PoemViewScript.new()
	_poem_view.custom_minimum_size = Vector2(0, 110)
	_card_v.add_child(_poem_view)

	_poem_meta_lbl = Label.new()
	_poem_meta_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_poem_meta_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_poem_meta_lbl.add_theme_font_size_override("font_size", 14)
	_poem_meta_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_SUB)
	_poem_meta_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_v.add_child(_poem_meta_lbl)

	# Gentle reading progress bar + phase label
	var prog_row := HBoxContainer.new()
	prog_row.alignment = BoxContainer.ALIGNMENT_CENTER
	prog_row.add_theme_constant_override("separation", 10)
	prog_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_phase_lbl = Label.new()
	_phase_lbl.text = "朗読待機"
	_phase_lbl.add_theme_font_size_override("font_size", 12)
	_phase_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM)
	prog_row.add_child(_phase_lbl)

	_progress_bar = ProgressBar.new()
	_progress_bar.custom_minimum_size = Vector2(360, 7)
	_progress_bar.max_value = 1.0
	_progress_bar.show_percentage = false
	_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prog_row.add_child(_progress_bar)
	_card_v.add_child(prog_row)

	# --- MODERN MEANING CARD (現代語訳) ---
	_meaning_panel = PanelContainer.new()
	_meaning_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_meaning_panel.custom_minimum_size = Vector2(780, 0)
	_meaning_panel.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.06, 0.065, 0.095, 0.78), Color(0.76, 0.65, 0.44, 0.35), 14, 1, 20, 8))
	_meaning_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_v.add_child(_meaning_panel)

	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 4)
	mv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meaning_panel.add_child(mv)

	_meaning_head_lbl = Label.new()
	_meaning_head_lbl.text = "【現代語訳】"
	_meaning_head_lbl.add_theme_font_size_override("font_size", 12)
	_meaning_head_lbl.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
	mv.add_child(_meaning_head_lbl)

	_meaning_lbl = Label.new()
	_meaning_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_meaning_lbl.custom_minimum_size = Vector2(730, 0)
	_meaning_lbl.add_theme_font_size_override("font_size", 15)
	_meaning_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_MAIN)
	mv.add_child(_meaning_lbl)

	# --- BOTTOM PLAYBACK DOCK ---
	_dock_panel = PanelContainer.new()
	_dock_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_dock_panel.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.05, 0.06, 0.09, 0.84), UITheme.COL_GOLD_BORDER, 16, 1, 16, 10))
	_main_v.add_child(_dock_panel)

	_dock_vbox = VBoxContainer.new()
	_dock_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_dock_vbox.add_theme_constant_override("separation", 8)
	_dock_panel.add_child(_dock_vbox)

	_dock_row1 = HBoxContainer.new()
	_dock_row1.alignment = BoxContainer.ALIGNMENT_CENTER
	_dock_row1.add_theme_constant_override("separation", 10)
	_dock_vbox.add_child(_dock_row1)

	_dock_row2 = HBoxContainer.new()
	_dock_row2.alignment = BoxContainer.ALIGNMENT_CENTER
	_dock_row2.add_theme_constant_override("separation", 10)
	_dock_row2.visible = false
	_dock_vbox.add_child(_dock_row2)

	_dock_row3 = HBoxContainer.new()
	_dock_row3.alignment = BoxContainer.ALIGNMENT_CENTER
	_dock_row3.add_theme_constant_override("separation", 10)
	_dock_row3.visible = false
	_dock_vbox.add_child(_dock_row3)

	_prev_btn = _make_hud_btn("◀ 前の詩")
	_prev_btn.pressed.connect(_on_prev_pressed)
	_dock_row1.add_child(_prev_btn)

	_play_btn = _make_hud_btn("⏸ 一時停止")
	_play_btn.custom_minimum_size = Vector2(138, 44)
	UITheme.style_accent_button(_play_btn, true)
	_play_btn.pressed.connect(_on_play_pause_pressed)
	_dock_row1.add_child(_play_btn)

	_next_btn = _make_hud_btn("次の詩 ▶")
	_next_btn.pressed.connect(_on_next_pressed)
	_dock_row1.add_child(_next_btn)

	_auto_btn = _make_hud_btn("自動送り: ON")
	_auto_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		AppState.update_setting("auto_advance", not bool(AppState.settings.get("auto_advance", true)))
	)
	_dock_row1.add_child(_auto_btn)

	_shuffle_btn = _make_hud_btn("シャッフル: OFF")
	_shuffle_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		AppState.toggle_shuffle_mode()
	)
	_dock_row1.add_child(_shuffle_btn)

	_fav_btn = _make_hud_btn("☆ お気に入り")
	_fav_btn.pressed.connect(_on_fav_pressed)
	_dock_row1.add_child(_fav_btn)

	_meaning_btn = _make_hud_btn("現代語訳")
	_meaning_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		AppState.update_setting("show_meaning", not bool(AppState.settings.get("show_meaning", true)))
	)
	_dock_row1.add_child(_meaning_btn)

	_author_btn = _make_hud_btn("作者解説")
	_author_btn.pressed.connect(func() -> void:
		var p := AppState.get_current_poem()
		if not p.is_empty():
			AudioManager.play_sfx("click")
			_modals.open_author(str(p.get("author", "")))
	)
	_dock_row1.add_child(_author_btn)

	_orient_btn = _make_hud_btn("横書きへ")
	_orient_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		AppState.toggle_vertical_for_poem(AppState.get_current_poem())
	)
	_dock_row1.add_child(_orient_btn)

	_kanshi_mode_btn = _make_hud_btn("書き下し: OFF")
	_kanshi_mode_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		AppState.cycle_kanshi_display_mode()
	)
	_dock_row1.add_child(_kanshi_mode_btn)

	_ai_create_btn = _make_hud_btn("AI創作: OFF")
	_ai_create_btn.pressed.connect(_on_ai_creative_mode_toggled)
	_dock_row1.add_child(_ai_create_btn)

	# --- TOAST NOTIFICATION ---
	_toast_panel = PanelContainer.new()
	_toast_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast_panel.offset_top = 74
	_toast_panel.offset_left = -220
	_toast_panel.offset_right = 220
	_toast_panel.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.08, 0.09, 0.13, 0.94), UITheme.COL_GOLD_BRIGHT, 20, 1, 18, 8))
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.modulate.a = 0.0
	_toast_panel.visible = false
	hud_layer.add_child(_toast_panel)

	_toast_lbl = Label.new()
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
	_toast_panel.add_child(_toast_lbl)


func _make_hud_btn(label: String) -> Button:
	var b := Button.new()
	b.text = label
	b.focus_mode = Control.FOCUS_NONE
	return b


func _build_modals() -> void:
	var ModalScript: GDScript = load("res://scripts/modal_panels.gd")
	_modals = ModalScript.new()
	_modals.theme = theme
	_modals.poem_picked_from_list.connect(func(idx: int) -> void:
		AppState.select_index(idx)
	)
	_modals.tts_settings_changed_on_close.connect(_on_tts_settings_changed_on_close)
	_modals.realtime_create_requested.connect(_on_realtime_create_requested)
	modal_layer.add_child(_modals)


# -------------------------------------------------------------------------
# Responsive Layout Adaptation (Desktop / Compact Landscape / Portrait)
# -------------------------------------------------------------------------
func _reparent_to(node: Control, new_parent: Control) -> void:
	if node.get_parent() == new_parent:
		return
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	new_parent.add_child(node)


func _apply_responsive_layout(_force_rebuild: bool = false) -> void:
	var vp := _last_vp_size
	var m := _layout_mode
	var s := UITheme.get_ui_scale(m, vp)
	var safe := _last_safe_insets
	var safe_l := int(round(float(safe.get("left", 0.0))))
	var safe_t := int(round(float(safe.get("top", 0.0))))
	var safe_r := int(round(float(safe.get("right", 0.0))))
	var safe_b := int(round(float(safe.get("bottom", 0.0))))
	var usable_w := maxf(320.0, vp.x - float(safe_l + safe_r))
	var show_host_pad := UITheme.has_host_top_left_overlay()

	if _title_margin != null:
		_title_margin.add_theme_constant_override("margin_left", safe_l)
		_title_margin.add_theme_constant_override("margin_right", safe_r)
		_title_margin.add_theme_constant_override("margin_top", safe_t)
		_title_margin.add_theme_constant_override("margin_bottom", safe_b)

	# --- 1. Title Overlay ---
	if m == UITheme.LayoutMode.PORTRAIT:
		var card_w := clampf(usable_w - 36.0 * s, 320.0, 684.0 * s)
		_title_card.custom_minimum_size = Vector2(card_w, 0)
		_title_card.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.05, 0.06, 0.09, 0.86), UITheme.COL_GOLD_BRIGHT, int(round(20.0 * s)), maxi(1, int(round(2.0 * s))), int(round(28.0 * s)), int(round(32.0 * s))))
		_title_vbox.add_theme_constant_override("separation", int(round(18.0 * s)))
		_title_emblem.custom_minimum_size = Vector2(180.0 * s, 162.0 * s)
		_title_calligraphy.custom_minimum_size = Vector2(minf(card_w - 56.0 * s, 420.0 * s), 92.0 * s)
		_title_lbl.add_theme_font_size_override("font_size", int(round(52.0 * s)))
		_title_sub_lbl.add_theme_font_size_override("font_size", int(round(24.0 * s)))
		_title_sub_lbl.custom_minimum_size = Vector2(card_w - 64.0 * s, 0)
		_title_count_lbl.add_theme_font_size_override("font_size", int(round(20.0 * s)))
		_title_count_lbl.custom_minimum_size = Vector2(card_w - 64.0 * s, 0)
		if _title_resume_btn != null:
			_title_resume_btn.custom_minimum_size = Vector2(card_w - 84.0 * s, 86.0 * s)
			_title_resume_btn.add_theme_font_size_override("font_size", int(round(28.0 * s)))
		if _title_resume_summary_lbl != null:
			_title_resume_summary_lbl.add_theme_font_size_override("font_size", int(round(19.0 * s)))
			_title_resume_summary_lbl.custom_minimum_size = Vector2(card_w - 64.0 * s, 0)
		_title_btn_grid.columns = 1
		_title_btn_grid.add_theme_constant_override("v_separation", int(round(14.0 * s)))
		_title_start_btn.custom_minimum_size = Vector2(card_w - 84.0 * s, 82.0 * s)
		_title_start_btn.add_theme_font_size_override("font_size", int(round(28.0 * s)))
		_title_creative_btn.custom_minimum_size = Vector2(card_w - 84.0 * s, 76.0 * s)
		_title_creative_btn.add_theme_font_size_override("font_size", int(round(25.0 * s)))
	elif m == UITheme.LayoutMode.COMPACT_LANDSCAPE:
		_title_card.custom_minimum_size = Vector2(minf(usable_w - 40.0 * s, 820.0 * s), 440.0 * s)
		_title_card.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.05, 0.06, 0.09, 0.85), UITheme.COL_GOLD_BRIGHT, int(round(20.0 * s)), maxi(1, int(round(s))), int(round(30.0 * s)), int(round(24.0 * s))))
		_title_vbox.add_theme_constant_override("separation", int(round(14.0 * s)))
		_title_emblem.custom_minimum_size = Vector2(156.0 * s, 140.0 * s)
		_title_calligraphy.custom_minimum_size = Vector2(400.0 * s, 88.0 * s)
		_title_lbl.add_theme_font_size_override("font_size", int(round(52.0 * s)))
		_title_sub_lbl.add_theme_font_size_override("font_size", int(round(20.0 * s)))
		_title_sub_lbl.custom_minimum_size = Vector2(0, 0)
		_title_count_lbl.add_theme_font_size_override("font_size", int(round(17.0 * s)))
		_title_count_lbl.custom_minimum_size = Vector2(0, 0)
		if _title_resume_btn != null:
			_title_resume_btn.custom_minimum_size = Vector2(508.0 * s, 64.0 * s)
			_title_resume_btn.add_theme_font_size_override("font_size", int(round(22.0 * s)))
		if _title_resume_summary_lbl != null:
			_title_resume_summary_lbl.add_theme_font_size_override("font_size", int(round(15.0 * s)))
			_title_resume_summary_lbl.custom_minimum_size = Vector2(0, 0)
		_title_btn_grid.columns = 2
		_title_btn_grid.add_theme_constant_override("h_separation", int(round(18.0 * s)))
		_title_start_btn.custom_minimum_size = Vector2(260.0 * s, 62.0 * s)
		_title_start_btn.add_theme_font_size_override("font_size", int(round(22.0 * s)))
		_title_creative_btn.custom_minimum_size = Vector2(230.0 * s, 62.0 * s)
		_title_creative_btn.add_theme_font_size_override("font_size", int(round(20.0 * s)))
	else:
		_title_card.custom_minimum_size = Vector2(640.0 * s, 420.0 * s)
		_title_card.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.05, 0.06, 0.09, 0.84), UITheme.COL_GOLD_BRIGHT, int(round(20.0 * s)), maxi(1, int(round(s))), int(round(36.0 * s)), int(round(30.0 * s))))
		_title_vbox.add_theme_constant_override("separation", int(round(16.0 * s)))
		_title_emblem.custom_minimum_size = Vector2(148.0 * s, 134.0 * s)
		_title_calligraphy.custom_minimum_size = Vector2(360.0 * s, 78.0 * s)
		_title_lbl.add_theme_font_size_override("font_size", int(round(46.0 * s)))
		_title_sub_lbl.add_theme_font_size_override("font_size", int(round(16.0 * s)))
		_title_sub_lbl.custom_minimum_size = Vector2(0, 0)
		_title_count_lbl.add_theme_font_size_override("font_size", int(round(14.0 * s)))
		_title_count_lbl.custom_minimum_size = Vector2(0, 0)
		if _title_resume_btn != null:
			_title_resume_btn.custom_minimum_size = Vector2(404.0 * s, 54.0 * s)
			_title_resume_btn.add_theme_font_size_override("font_size", int(round(20.0 * s)))
		if _title_resume_summary_lbl != null:
			_title_resume_summary_lbl.add_theme_font_size_override("font_size", int(round(13.0 * s)))
			_title_resume_summary_lbl.custom_minimum_size = Vector2(0, 0)
		_title_btn_grid.columns = 2
		_title_btn_grid.add_theme_constant_override("h_separation", int(round(14.0 * s)))
		_title_start_btn.custom_minimum_size = Vector2(210.0 * s, 52.0 * s)
		_title_start_btn.add_theme_font_size_override("font_size", int(round(19.0 * s)))
		_title_creative_btn.custom_minimum_size = Vector2(180.0 * s, 52.0 * s)
		_title_creative_btn.add_theme_font_size_override("font_size", int(round(17.0 * s)))

	_sync_title_resume_ui()

	# --- 2. Outer Margins & Top Bar ---
	_top_left_pad.visible = show_host_pad
	if m == UITheme.LayoutMode.PORTRAIT:
		_recital_root.add_theme_constant_override("margin_left", int(round(12.0 * s)) + safe_l)
		_recital_root.add_theme_constant_override("margin_right", int(round(12.0 * s)) + safe_r)
		_recital_root.add_theme_constant_override("margin_top", int(round(12.0 * s)) + safe_t)
		_recital_root.add_theme_constant_override("margin_bottom", int(round(12.0 * s)) + safe_b)
		_main_v.add_theme_constant_override("separation", int(round(10.0 * s)))

		_top_left_pad.custom_minimum_size = Vector2(72.0 * s, 1) if show_host_pad else Vector2.ZERO
		_brand_calligraphy.custom_minimum_size = Vector2(184.0 * s, 42.0 * s)
		_brand_lbl.add_theme_font_size_override("font_size", int(round(28.0 * s)))
		_mode_badge_lbl.add_theme_font_size_override("font_size", int(round(20.0 * s)))
		_counter_lbl.add_theme_font_size_override("font_size", int(round(20.0 * s)))
		_counter_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

		_top_row2.visible = true
		_top_row2.add_theme_constant_override("separation", int(round(8.0 * s)))
		for b in [_bgm_pill_btn, _filter_btn, _settings_btn]:
			var btn: Button = b
			_reparent_to(btn, _top_row2)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.custom_minimum_size = Vector2(0, 64.0 * s)
			btn.add_theme_font_size_override("font_size", int(round(22.0 * s)))
	elif m == UITheme.LayoutMode.COMPACT_LANDSCAPE:
		_recital_root.add_theme_constant_override("margin_left", int(round(10.0 * s)) + safe_l)
		_recital_root.add_theme_constant_override("margin_right", int(round(10.0 * s)) + safe_r)
		_recital_root.add_theme_constant_override("margin_top", int(round(6.0 * s)) + safe_t)
		_recital_root.add_theme_constant_override("margin_bottom", int(round(6.0 * s)) + safe_b)
		_main_v.add_theme_constant_override("separation", int(round(6.0 * s)))

		_top_left_pad.custom_minimum_size = Vector2(44.0 * s, 1) if show_host_pad else Vector2.ZERO
		_brand_calligraphy.custom_minimum_size = Vector2(180.0 * s, 40.0 * s)
		_brand_lbl.add_theme_font_size_override("font_size", int(round(22.0 * s)))
		_mode_badge_lbl.add_theme_font_size_override("font_size", int(round(17.0 * s)))
		_counter_lbl.add_theme_font_size_override("font_size", int(round(17.0 * s)))
		_counter_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

		_top_row2.visible = false
		for b in [_bgm_pill_btn, _filter_btn, _settings_btn]:
			var btn: Button = b
			_reparent_to(btn, _top_row1)
			btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			btn.custom_minimum_size = Vector2(0, 42.0 * s)
			btn.add_theme_font_size_override("font_size", int(round(17.0 * s)))
	else:
		var desktop_margin_h: int = int(round(24.0 * s))
		var desktop_avail_w: float = maxf(320.0, usable_w - float(desktop_margin_h * 2))
		_recital_root.add_theme_constant_override("margin_left", desktop_margin_h + safe_l)
		_recital_root.add_theme_constant_override("margin_right", desktop_margin_h + safe_r)
		_recital_root.add_theme_constant_override("margin_top", int(round(10.0 * s)) + safe_t)
		_recital_root.add_theme_constant_override("margin_bottom", int(round(10.0 * s)) + safe_b)
		_main_v.add_theme_constant_override("separation", int(round(6.0 * s)))

		_top_left_pad.custom_minimum_size = Vector2(44.0 * s, 1) if show_host_pad else Vector2.ZERO
		_brand_calligraphy.custom_minimum_size = Vector2(168.0 * s, 36.0 * s)
		_brand_lbl.add_theme_font_size_override("font_size", int(round(20.0 * s)))
		_mode_badge_lbl.add_theme_font_size_override("font_size", int(round(15.0 * s)))
		_counter_lbl.add_theme_font_size_override("font_size", int(round(15.0 * s)))
		_counter_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

		var wrap_top_bar: bool = (desktop_avail_w < 820.0 * s)
		_top_row2.visible = wrap_top_bar
		_top_row2.add_theme_constant_override("separation", int(round(8.0 * s)))
		for b in [_bgm_pill_btn, _filter_btn, _settings_btn]:
			var btn: Button = b
			_reparent_to(btn, _top_row2 if wrap_top_bar else _top_row1)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if wrap_top_bar else Control.SIZE_SHRINK_BEGIN
			btn.custom_minimum_size = Vector2(0, 0)
			btn.remove_theme_font_size_override("font_size")

	# --- 3. Poem Card & Meaning Panel ---
	if m == UITheme.LayoutMode.PORTRAIT:
		_stage_v.add_theme_constant_override("separation", int(round(12.0 * s)))
		_poem_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_poem_card.custom_minimum_size = Vector2(0, 280.0 * s)
		_poem_card.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.05, 0.06, 0.09, 0.74), UITheme.COL_GOLD_BORDER, int(round(18.0 * s)), maxi(1, int(round(2.0 * s))), int(round(14.0 * s)), int(round(18.0 * s))))
		_card_v.add_theme_constant_override("separation", int(round(12.0 * s)))
		_poem_title_lbl.add_theme_font_size_override("font_size", int(round(28.0 * s)))
		_poem_meta_lbl.add_theme_font_size_override("font_size", int(round(22.0 * s)))
		_phase_lbl.add_theme_font_size_override("font_size", int(round(19.0 * s)))
		_progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_progress_bar.custom_minimum_size = Vector2(180.0 * s, 12.0 * s)

		_meaning_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_meaning_panel.custom_minimum_size = Vector2(0, 0)
		_meaning_panel.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.06, 0.065, 0.095, 0.80), Color(0.76, 0.65, 0.44, 0.42), int(round(16.0 * s)), maxi(1, int(round(2.0 * s))), int(round(16.0 * s)), int(round(14.0 * s))))
		_meaning_head_lbl.add_theme_font_size_override("font_size", int(round(21.0 * s)))
		_meaning_lbl.add_theme_font_size_override("font_size", int(round(26.0 * s)))
		_meaning_lbl.custom_minimum_size = Vector2(0, 0)
		_meaning_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	elif m == UITheme.LayoutMode.COMPACT_LANDSCAPE:
		var cw := minf(usable_w - 24.0 * s, 1440.0 * s)
		_stage_v.add_theme_constant_override("separation", int(round(6.0 * s)))
		_poem_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_poem_card.custom_minimum_size = Vector2(cw, 200.0 * s)
		_poem_card.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.05, 0.06, 0.09, 0.72), UITheme.COL_GOLD_BORDER, int(round(16.0 * s)), maxi(1, int(round(s))), int(round(18.0 * s)), int(round(8.0 * s))))
		_card_v.add_theme_constant_override("separation", int(round(5.0 * s)))
		_poem_title_lbl.add_theme_font_size_override("font_size", int(round(20.0 * s)))
		_poem_meta_lbl.add_theme_font_size_override("font_size", int(round(17.0 * s)))
		_phase_lbl.add_theme_font_size_override("font_size", int(round(15.0 * s)))
		_progress_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_progress_bar.custom_minimum_size = Vector2(420.0 * s, 9.0 * s)

		_meaning_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_meaning_panel.custom_minimum_size = Vector2(cw, 0)
		_meaning_panel.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.06, 0.065, 0.095, 0.78), Color(0.76, 0.65, 0.44, 0.35), int(round(14.0 * s)), maxi(1, int(round(s))), int(round(18.0 * s)), int(round(7.0 * s))))
		_meaning_head_lbl.add_theme_font_size_override("font_size", int(round(15.0 * s)))
		_meaning_lbl.add_theme_font_size_override("font_size", int(round(19.0 * s)))
		_meaning_lbl.custom_minimum_size = Vector2(cw - 40.0 * s, 0)
		_meaning_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		var desktop_card_avail_w: float = maxf(320.0, vp.x - float(int(round(24.0 * s)) * 2))
		var desktop_card_w: float = minf(780.0 * s, desktop_card_avail_w)
		var desktop_meaning_w: float = maxf(240.0, desktop_card_w - 50.0 * s)
		_stage_v.add_theme_constant_override("separation", int(round(8.0 * s)))
		_poem_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_poem_card.custom_minimum_size = Vector2(desktop_card_w, 190.0 * s)
		_poem_card.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.05, 0.06, 0.09, 0.72), UITheme.COL_GOLD_BORDER, int(round(18.0 * s)), maxi(1, int(round(s))), int(round(26.0 * s)), int(round(12.0 * s))))
		_card_v.add_theme_constant_override("separation", int(round(6.0 * s)))
		_poem_title_lbl.add_theme_font_size_override("font_size", int(round(16.0 * s)))
		_poem_meta_lbl.add_theme_font_size_override("font_size", int(round(14.0 * s)))
		_phase_lbl.add_theme_font_size_override("font_size", int(round(12.0 * s)))
		_progress_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_progress_bar.custom_minimum_size = Vector2(minf(360.0 * s, desktop_meaning_w * 0.7), 7.0 * s)

		_meaning_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_meaning_panel.custom_minimum_size = Vector2(desktop_card_w, 0)
		_meaning_panel.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.06, 0.065, 0.095, 0.78), Color(0.76, 0.65, 0.44, 0.35), int(round(14.0 * s)), maxi(1, int(round(s))), int(round(20.0 * s)), int(round(8.0 * s))))
		_meaning_head_lbl.add_theme_font_size_override("font_size", int(round(12.0 * s)))
		_meaning_lbl.add_theme_font_size_override("font_size", int(round(15.0 * s)))
		_meaning_lbl.custom_minimum_size = Vector2(desktop_meaning_w, 0)
		_meaning_lbl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

	# --- 4. Bottom Playback Dock ---
	var all_dock_btns := [
		_prev_btn, _play_btn, _next_btn,
		_auto_btn, _shuffle_btn, _fav_btn, _meaning_btn, _author_btn,
		_orient_btn, _kanshi_mode_btn, _ai_create_btn,
	]
	if m == UITheme.LayoutMode.PORTRAIT:
		_dock_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_dock_panel.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.05, 0.06, 0.09, 0.88), UITheme.COL_GOLD_BORDER, int(round(16.0 * s)), maxi(1, int(round(2.0 * s))), int(round(10.0 * s)), int(round(10.0 * s))))
		_dock_vbox.add_theme_constant_override("separation", int(round(8.0 * s)))
		_dock_row1.add_theme_constant_override("separation", int(round(8.0 * s)))
		_dock_row2.add_theme_constant_override("separation", int(round(8.0 * s)))
		_dock_row3.add_theme_constant_override("separation", int(round(8.0 * s)))
		_dock_row2.visible = true
		_dock_row3.visible = true

		for b in [_prev_btn, _play_btn, _next_btn]:
			var btn: Button = b
			_reparent_to(btn, _dock_row1)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.size_flags_stretch_ratio = 1.35 if btn == _play_btn else 1.0
			btn.custom_minimum_size = Vector2(0, 78.0 * s)
			btn.add_theme_font_size_override("font_size", int(round(25.0 * s)))

		for b in [_auto_btn, _shuffle_btn, _fav_btn, _meaning_btn]:
			var btn: Button = b
			_reparent_to(btn, _dock_row2)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.size_flags_stretch_ratio = 1.0
			btn.custom_minimum_size = Vector2(0, 68.0 * s)
			btn.add_theme_font_size_override("font_size", int(round(20.0 * s)))

		for b in [_author_btn, _orient_btn, _kanshi_mode_btn, _ai_create_btn]:
			var btn: Button = b
			_reparent_to(btn, _dock_row3)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.size_flags_stretch_ratio = 1.0
			btn.custom_minimum_size = Vector2(0, 68.0 * s)
			btn.add_theme_font_size_override("font_size", int(round(20.0 * s)))
	elif m == UITheme.LayoutMode.COMPACT_LANDSCAPE:
		_dock_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_dock_panel.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.05, 0.06, 0.09, 0.85), UITheme.COL_GOLD_BORDER, int(round(14.0 * s)), maxi(1, int(round(s))), int(round(10.0 * s)), int(round(6.0 * s))))
		_dock_vbox.add_theme_constant_override("separation", int(round(6.0 * s)))
		_dock_row1.add_theme_constant_override("separation", int(round(8.0 * s)))
		_dock_row2.add_theme_constant_override("separation", int(round(8.0 * s)))
		_dock_row2.visible = true
		_dock_row3.visible = false

		for b in [_prev_btn, _play_btn, _next_btn, _auto_btn, _shuffle_btn, _fav_btn]:
			var btn: Button = b
			_reparent_to(btn, _dock_row1)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.size_flags_stretch_ratio = 1.2 if btn == _play_btn else 1.0
			btn.custom_minimum_size = Vector2(0, 44.0 * s)
			btn.add_theme_font_size_override("font_size", int(round(17.0 * s)))

		for b in [_meaning_btn, _author_btn, _orient_btn, _kanshi_mode_btn, _ai_create_btn]:
			var btn: Button = b
			_reparent_to(btn, _dock_row2)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.size_flags_stretch_ratio = 1.0
			btn.custom_minimum_size = Vector2(0, 42.0 * s)
			btn.add_theme_font_size_override("font_size", int(round(17.0 * s)))
	else:
		var dock_avail_w: float = maxf(320.0, vp.x - float(int(round(24.0 * s)) * 2))
		var single_row_dock: bool = (dock_avail_w >= 1440.0 * s)
		_dock_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_dock_panel.add_theme_stylebox_override(
			"panel",
			UITheme.make_box(
				Color(0.05, 0.06, 0.09, 0.84),
				UITheme.COL_GOLD_BORDER,
				int(round(16.0 * s)),
				maxi(1, int(round(s))),
				int(round(16.0 * s)),
				int(round((10.0 if single_row_dock else 8.0) * s))
			)
		)
		_dock_vbox.add_theme_constant_override("separation", int(round(6.0 * s)))
		_dock_row1.add_theme_constant_override("separation", int(round((10.0 if single_row_dock else 8.0) * s)))
		_dock_row2.add_theme_constant_override("separation", int(round(8.0 * s)))
		_dock_row2.visible = not single_row_dock
		_dock_row3.visible = false

		if single_row_dock:
			for b in all_dock_btns:
				var btn: Button = b
				_reparent_to(btn, _dock_row1)
				btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
				btn.size_flags_stretch_ratio = 1.0
				btn.custom_minimum_size = Vector2(138.0 * s, 44.0 * s) if btn == _play_btn else Vector2(0, 0)
				btn.remove_theme_font_size_override("font_size")
		else:
			for b in [_prev_btn, _play_btn, _next_btn, _auto_btn, _shuffle_btn, _fav_btn]:
				var btn: Button = b
				_reparent_to(btn, _dock_row1)
				btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
				btn.size_flags_stretch_ratio = 1.0
				btn.custom_minimum_size = Vector2(132.0 * s, 40.0 * s) if btn == _play_btn else Vector2(0, 38.0 * s)
				btn.remove_theme_font_size_override("font_size")
			for b in [_meaning_btn, _author_btn, _orient_btn, _kanshi_mode_btn, _ai_create_btn]:
				var btn: Button = b
				_reparent_to(btn, _dock_row2)
				btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
				btn.size_flags_stretch_ratio = 1.0
				btn.custom_minimum_size = Vector2(0, 38.0 * s)
				btn.remove_theme_font_size_override("font_size")

	UITheme.style_accent_button(_play_btn, true, m, s)
	_style_ai_creative_button()

	# --- 5. Toast ---
	if m == UITheme.LayoutMode.PORTRAIT:
		var half_w := minf(usable_w * 0.44, 310.0 * s)
		_toast_panel.offset_top = 136.0 * s + float(safe_t)
		_toast_panel.offset_left = -half_w
		_toast_panel.offset_right = half_w
		_toast_panel.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.08, 0.09, 0.13, 0.94), UITheme.COL_GOLD_BRIGHT, int(round(18.0 * s)), maxi(1, int(round(2.0 * s))), int(round(18.0 * s)), int(round(12.0 * s))))
		_toast_lbl.add_theme_font_size_override("font_size", int(round(23.0 * s)))
	elif m == UITheme.LayoutMode.COMPACT_LANDSCAPE:
		_toast_panel.offset_top = 64.0 * s + float(safe_t)
		_toast_panel.offset_left = -280.0 * s
		_toast_panel.offset_right = 280.0 * s
		_toast_panel.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.08, 0.09, 0.13, 0.94), UITheme.COL_GOLD_BRIGHT, int(round(20.0 * s)), maxi(1, int(round(s))), int(round(20.0 * s)), int(round(10.0 * s))))
		_toast_lbl.add_theme_font_size_override("font_size", int(round(18.0 * s)))
	else:
		_toast_panel.offset_top = 74.0 * s + float(safe_t)
		_toast_panel.offset_left = -220.0 * s
		_toast_panel.offset_right = 220.0 * s
		_toast_panel.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.08, 0.09, 0.13, 0.94), UITheme.COL_GOLD_BRIGHT, int(round(20.0 * s)), maxi(1, int(round(s))), int(round(18.0 * s)), int(round(8.0 * s))))
		_toast_lbl.remove_theme_font_size_override("font_size")

	# --- 6. Modals ---
	if _modals != null and _modals.has_method("apply_responsive_layout"):
		_modals.apply_responsive_layout(m, vp, safe)


# -------------------------------------------------------------------------
# Display & Playback Logic
# -------------------------------------------------------------------------
func _on_current_poem_changed(poem: Dictionary) -> void:
	_display_poem(poem, true)
	if not _in_title:
		TTSManager.start_recital(poem)
		_sync_dock_labels()
		_maybe_prefetch_next_realtime_poem()


func _display_poem(poem: Dictionary, animate: bool) -> void:
	_update_header_counters()
	if poem.is_empty():
		if AppState.is_ai_realtime_every_enabled():
			_poem_title_lbl.text = "AIが新しい詩を創作中…"
			_poem_view.set_poem("酔虎AIが新しい詩を詠んでいます…\nしばらくお待ちください。", "", false, false, "", "original_only", _layout_mode, _last_vp_size, AppState.get_poem_font_id(), AppState.get_kanshi_font_id())
		else:
			_poem_title_lbl.text = "該当する詩がありません"
			_poem_view.set_poem("絞り込み条件を変更するか、\nお気に入りを登録してください。", "", false, false, "", "original_only", _layout_mode, _last_vp_size, AppState.get_poem_font_id(), AppState.get_kanshi_font_id())
		_poem_meta_lbl.text = ""
		_meaning_lbl.text = ""
		_meaning_panel.visible = false
		_sync_dock_labels()
		return

	var bg_key := str(poem.get("bg", "bg_moon_river"))
	var season := str(poem.get("season", "無季"))
	ambient_stage.set_background(bg_key, season, 1.4 if animate else 0.0)

	var apply_content := func() -> void:
		var ptype := str(poem.get("type", ""))
		var is_kanshi := (ptype == "kanshi")
		var t_lbl: String = str(AppState.TYPE_LABELS.get(ptype, ""))
		var title := str(poem.get("title", ""))
		_poem_title_lbl.text = "― %s（%s） ―" % [title, t_lbl]
		var title_font_id := AppState.get_kanshi_font_id() if is_kanshi else AppState.get_poem_font_id()
		UITheme.apply_poem_style(_poem_title_lbl, title_font_id)

		var vertical := AppState.is_vertical_for_poem(poem)
		var k_mode := str(AppState.settings.get("kanshi_display_mode", "original_only"))
		_poem_view.set_poem(
			str(poem.get("text", "")),
			str(poem.get("original", "")),
			vertical,
			is_kanshi,
			str(poem.get("kaeriten", "")),
			k_mode,
			_layout_mode,
			_last_vp_size,
			AppState.get_poem_font_id(),
			AppState.get_kanshi_font_id()
		)

		var author := str(poem.get("author", ""))
		var era := str(poem.get("era", ""))
		var region := str(poem.get("region", ""))
		var theme_tag := str(poem.get("theme", ""))
		var animal := str(poem.get("animal", "なし"))
		var animal_str := (" ・ " + animal) if animal != "なし" and not animal.is_empty() else ""
		_poem_meta_lbl.text = "%s（%s・%s）　｜　季節：%s ・ 題：%s%s" % [author, era, region, season, theme_tag, animal_str]

		_meaning_lbl.text = str(poem.get("meaning", ""))
		_meaning_panel.visible = bool(AppState.settings.get("show_meaning", true))
		_update_fav_button()
		_sync_dock_labels()

	if not animate:
		apply_content.call()
		return

	if _poem_fade_tween != null and _poem_fade_tween.is_valid():
		_poem_fade_tween.kill()
	_poem_fade_tween = create_tween()
	_poem_fade_tween.tween_property(_poem_card, "modulate:a", 0.0, 0.28).set_trans(Tween.TRANS_SINE)
	_poem_fade_tween.tween_callback(apply_content)
	_poem_fade_tween.tween_property(_poem_card, "modulate:a", 1.0, 0.55).set_trans(Tween.TRANS_SINE)


func _update_header_counters() -> void:
	if _mode_badge_lbl == null:
		return
	_mode_badge_lbl.text = AppState.get_mode_badge_text()
	if AppState.is_ai_realtime_every_enabled():
		var hist_total := AppState.ai_realtime_history.size()
		if hist_total > 0 and AppState.ai_realtime_index >= 0:
			_counter_lbl.text = "生成 %d / %d 首" % [AppState.ai_realtime_index + 1, hist_total]
		else:
			_counter_lbl.text = "AI生成中…"
		return
	var total := AppState.filtered_poems.size()
	var shuf_prefix := "シャッフル " if AppState.is_shuffle_enabled() else ""
	if total > 0:
		_counter_lbl.text = "%s%d / %d 首" % [shuf_prefix, AppState.get_display_position(), total]
	else:
		_counter_lbl.text = "0 首"


func _update_fav_button() -> void:
	if _fav_btn == null:
		return
	var p := AppState.get_current_poem()
	var fav := AppState.is_favorite(str(p.get("id", "")))
	_fav_btn.text = "★ お気に入り済" if fav else "☆ お気に入り"
	_fav_btn.add_theme_color_override("font_color", Color(0.98, 0.82, 0.35, 1.0) if fav else UITheme.COL_TEXT_MAIN)


func _sync_dock_labels() -> void:
	if _play_btn == null:
		return
	if TTSManager.is_playing and not TTSManager.is_paused:
		_play_btn.text = "⏸ 一時停止"
	else:
		_play_btn.text = "▶ 朗読再生"
	var auto_on := bool(AppState.settings.get("auto_advance", true))
	_auto_btn.text = "自動送り: ON" if auto_on else "自動送り: OFF"
	if _shuffle_btn != null:
		var shuf_on := AppState.is_shuffle_enabled()
		_shuffle_btn.text = "シャッフル: ON" if shuf_on else "シャッフル: OFF"
		_shuffle_btn.add_theme_color_override("font_color", UITheme.COL_JADE_TEXT if shuf_on else UITheme.COL_TEXT_MAIN)
	var cur_poem := AppState.get_current_poem()
	_meaning_panel.visible = bool(AppState.settings.get("show_meaning", true)) and not cur_poem.is_empty()
	_orient_btn.text = "横書きへ" if AppState.is_vertical_for_poem(cur_poem) else "縦書きへ"

	var is_kanshi := (str(cur_poem.get("type", "")) == "kanshi")
	if _kanshi_mode_btn != null:
		_kanshi_mode_btn.visible = is_kanshi
		var k_mode := str(AppState.settings.get("kanshi_display_mode", "original_only"))
		if k_mode == "side_by_side":
			_kanshi_mode_btn.text = "書き下し: 下併記" if _layout_mode == UITheme.LayoutMode.PORTRAIT else "書き下し: 横併記"
		elif k_mode == "replace":
			_kanshi_mode_btn.text = "書き下し: 切替"
		else:
			_kanshi_mode_btn.text = "書き下し: OFF"

	_ai_create_btn.visible = true
	_style_ai_creative_button()


func _style_ai_creative_button() -> void:
	if _ai_create_btn == null:
		return
	var mode := AppState.get_ai_creative_mode()
	var s := UITheme.get_ui_scale(_layout_mode, _last_vp_size)
	if mode == "off":
		_ai_create_btn.text = "AI創作: OFF"
		_ai_create_btn.remove_theme_stylebox_override("normal")
		_ai_create_btn.remove_theme_stylebox_override("hover")
		_ai_create_btn.remove_theme_stylebox_override("pressed")
		_ai_create_btn.remove_theme_color_override("font_color")
	elif mode == "creative_only":
		_ai_create_btn.text = "✨ AI創作のみ"
		UITheme.style_accent_button(_ai_create_btn, false, _layout_mode, s)
	elif mode == "both":
		_ai_create_btn.text = "✨ AI＋実在"
		UITheme.style_accent_button(_ai_create_btn, false, _layout_mode, s)
	else:
		_ai_create_btn.text = "✨ AI毎回生成"
		var r := maxi(6, int(round((14.0 if _layout_mode == UITheme.LayoutMode.PORTRAIT else 12.0) * s)))
		var bw := maxi(1, int(round((2.0 if _layout_mode == UITheme.LayoutMode.PORTRAIT else 1.0) * s)))
		var ph := maxi(8, int(round((14.0 if _layout_mode == UITheme.LayoutMode.PORTRAIT else (14.0 if _layout_mode == UITheme.LayoutMode.COMPACT_LANDSCAPE else 18.0)) * s)))
		var pv := maxi(6, int(round((10.0 if _layout_mode == UITheme.LayoutMode.PORTRAIT else (8.0 if _layout_mode == UITheme.LayoutMode.COMPACT_LANDSCAPE else 10.0)) * s)))
		_ai_create_btn.add_theme_stylebox_override("normal", UITheme.make_box(UITheme.COL_JADE, UITheme.COL_GOLD_BRIGHT, r, bw, ph, pv))
		_ai_create_btn.add_theme_stylebox_override("hover", UITheme.make_box(UITheme.COL_JADE_HOVER, UITheme.COL_GOLD_BRIGHT, r, bw, ph, pv))
		_ai_create_btn.add_theme_stylebox_override("pressed", UITheme.make_box(UITheme.COL_JADE.darkened(0.18), UITheme.COL_GOLD_BRIGHT, r, bw, ph, pv))
		_ai_create_btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.93, 1.0))


func _on_settings_changed() -> void:
	if not AppState.has_gemini_api_key():
		if TTSManager.is_generating_realtime_poem:
			TTSManager.cancel_realtime_poem_request()
		TTSManager.clear_prefetched_realtime_poem(true)
		TTSManager.cancel_gemini_prefetch()
	elif not AppState.is_ai_realtime_every_enabled():
		TTSManager.clear_prefetched_realtime_poem(true)
	else:
		# 毎回生成モード中に絞り込み条件やモデルが変わった場合は古い先読みを破棄して作り直す
		var cur_cond := _build_realtime_condition_key()
		if (TTSManager.has_prefetched_realtime_poem() or TTSManager.is_prefetching_realtime_poem()) and TTSManager.get_prefetch_condition_key() != cur_cond:
			TTSManager.clear_prefetched_realtime_poem(true)
			_maybe_prefetch_next_realtime_poem()
	_sync_dock_labels()
	_sync_title_resume_ui()
	_display_poem(AppState.get_current_poem(), false)


func _on_tts_settings_changed_on_close() -> void:
	TTSManager.cancel_gemini_prefetch()
	TTSManager.cancel_aivis_prefetch()
	TTSManager.cancel_chibi_prefetch()
	if _in_title:
		return
	var poem := AppState.get_current_poem()
	if poem.is_empty():
		return
	TTSManager.start_recital(poem)
	_sync_dock_labels()


func _on_play_pause_pressed() -> void:
	AudioManager.play_sfx("click")
	if TTSManager.is_playing and not TTSManager.is_paused:
		TTSManager.pause_recital()
		_phase_lbl.text = "一時停止中"
	elif TTSManager.is_playing and TTSManager.is_paused:
		TTSManager.resume_recital()
		_phase_lbl.text = _get_phase_label(TTSManager.current_phase)
	else:
		TTSManager.start_recital(AppState.get_current_poem())
	_sync_dock_labels()


func _on_next_pressed() -> void:
	AudioManager.play_sfx("page_turn", 1.0, 0.02)
	if AppState.is_ai_realtime_every_enabled():
		_advance_realtime_every_poem(true)
		return
	AppState.next_poem()


func _on_prev_pressed() -> void:
	AudioManager.play_sfx("page_turn", 1.0, 0.02)
	if AppState.is_ai_realtime_every_enabled():
		# フォアグラウンド待機中の生成のみキャンセルし、先読み済み／先読み中のキャッシュは保持する
		if TTSManager.is_generating_realtime_poem and not TTSManager.is_prefetching_realtime_poem():
			TTSManager.cancel_realtime_poem_request()
		AppState.prev_realtime_history()
		return
	AppState.prev_poem()


func _on_fav_pressed() -> void:
	var p := AppState.get_current_poem()
	if p.is_empty():
		return
	AudioManager.play_sfx("fav")
	AppState.toggle_favorite(str(p.get("id", "")))


func _on_ai_creative_mode_toggled() -> void:
	AudioManager.play_sfx("click")
	TTSManager.cancel_realtime_poem_request()
	TTSManager.clear_prefetched_realtime_poem(true)
	var next_mode := AppState.cycle_ai_creative_mode()
	if next_mode == "realtime":
		TTSManager.stop_recital()
		_request_realtime_poem(true)
	_sync_dock_labels()


func _on_realtime_create_requested() -> void:
	TTSManager.clear_prefetched_realtime_poem(true)
	_request_realtime_poem(false)


func _build_realtime_condition_key() -> String:
	var types := AppState.get_selected_types()
	var season := str(AppState.settings.get("season", "すべて"))
	var model_id := AppState.get_gemini_llm_model()
	return "%s|%s|%s" % [",".join(types), season, model_id]


func _pick_realtime_type_and_season() -> Dictionary:
	var sel_types: Array = AppState.get_selected_types()
	var ptype: String = ""
	if sel_types.is_empty():
		var types := ["kanshi", "waka", "senryu", "haiku"]
		ptype = types[randi() % types.size()]
	else:
		ptype = str(sel_types[randi() % sel_types.size()])
	var season := str(AppState.settings.get("season", "すべて"))
	if season == "すべて":
		var seasons := ["春", "夏", "秋", "冬"]
		season = seasons[randi() % seasons.size()]
	return {"type": ptype, "season": season}


func _maybe_prefetch_next_realtime_poem() -> void:
	if _in_title or not AppState.is_ai_realtime_every_enabled():
		return
	if AppState.has_next_realtime_history():
		return
	if AppState.get_current_poem().is_empty():
		return
	if TTSManager.has_prefetched_realtime_poem() or TTSManager.is_generating_realtime_poem:
		return
	var picked := _pick_realtime_type_and_season()
	TTSManager.request_realtime_poem(
		str(picked["type"]),
		str(picked["season"]),
		true,
		true,
		_build_realtime_condition_key()
	)


func _advance_realtime_every_poem(stop_current_recital: bool) -> void:
	if AppState.has_next_realtime_history():
		AppState.next_realtime_history()
		return
	# 1. バックグラウンド先読み済みの詩があれば待ち時間 0 秒で即表示・朗読
	if TTSManager.has_prefetched_realtime_poem():
		var prefetched := TTSManager.consume_prefetched_realtime_poem()
		if not prefetched.is_empty():
			AppState.push_realtime_history(prefetched)
			return
	# 2. バックグラウンド先読みが通信中なら二重送信せずフォアグラウンド待機へ昇格
	if TTSManager.is_prefetching_realtime_poem():
		if stop_current_recital:
			TTSManager.stop_recital()
		TTSManager.promote_prefetched_realtime_poem()
		_phase_lbl.text = "AIが新しい詩を創作中…"
		_progress_bar.value = 0.0
		_show_toast("酔虎AIが新しい詩を詠んでいます…")
		return
	# 3. 既にフォアグラウンド生成中なら重複送信を防止
	if TTSManager.is_generating_realtime_poem:
		_show_toast("酔虎AIが新しい詩を詠んでいます…")
		return
	# 4. キャッシュ空・未通信なら通常通り新規生成を開始
	if stop_current_recital:
		TTSManager.stop_recital()
	_request_realtime_poem(true)


func _request_realtime_poem(for_every_mode: bool) -> void:
	var picked := _pick_realtime_type_and_season()
	_phase_lbl.text = "AIが新しい詩を創作中…"
	_progress_bar.value = 0.0
	_show_toast("酔虎AIが新しい詩を詠んでいます…")
	TTSManager.request_realtime_poem(str(picked["type"]), str(picked["season"]), for_every_mode, false, _build_realtime_condition_key())


func _on_realtime_poem_ready(poem: Dictionary, used_api: bool) -> void:
	if AppState.is_ai_realtime_every_enabled():
		# 毎回生成モード中は API 成功・フォールバックいずれもモードを維持し、履歴へ追加して朗読する
		AppState.push_realtime_history(poem)
		return
	if not used_api:
		AppState.set_filter("mode", "creative")
		var idx := AppState.filtered_poems.find(poem)
		if idx >= 0:
			AppState.select_index(idx)
		else:
			AppState.select_random_poem()


func _get_phase_label(phase: String) -> String:
	if phase == "afterglow":
		return "余韻…"
	if phase == "meaning":
		return "現代語訳を朗読中…"
	if phase == "poem_zh":
		return "中国語で朗読中…"
	if phase == "poem_ja":
		return "書き下し文を朗読中…"
	return "朗読中…"


func _on_recital_started(phase: String) -> void:
	_phase_lbl.text = _get_phase_label(phase)
	_sync_dock_labels()


func _on_recital_progress(ratio: float, _phase: String) -> void:
	_progress_bar.value = ratio


func _on_recital_finished() -> void:
	_progress_bar.value = 1.0
	if bool(AppState.settings.get("auto_advance", true)) and not _in_title and not _modals.visible:
		AudioManager.play_sfx("page_turn", 0.65, 0.02)
		if AppState.is_ai_realtime_every_enabled():
			_advance_realtime_every_poem(false)
		else:
			AppState.next_poem()
	else:
		_phase_lbl.text = "朗読完了"
		_sync_dock_labels()


func _show_toast(msg: String) -> void:
	if _toast_panel == null:
		return
	_toast_lbl.text = msg
	_toast_panel.visible = true
	_toast_panel.modulate.a = 0.0
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast_panel, "modulate:a", 1.0, 0.25)
	_toast_tween.tween_interval(2.4)
	_toast_tween.tween_property(_toast_panel, "modulate:a", 0.0, 0.45)
	_toast_tween.tween_callback(func() -> void: _toast_panel.visible = false)


# -------------------------------------------------------------------------
# Direct Touch Swipe & Keyboard Shortcuts
# -------------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	# 全画面切替（F11 / Alt+Enter）はタイトル画面・モーダル表示中を含め常に受け付ける（PCのみ）
	if event is InputEventKey:
		var key_event: InputEventKey = event
		if key_event.pressed and not key_event.echo:
			var is_f11: bool = (key_event.keycode == KEY_F11)
			var is_alt_enter: bool = (key_event.alt_pressed and (key_event.keycode == KEY_ENTER or key_event.keycode == KEY_KP_ENTER))
			if (is_f11 or is_alt_enter) and AppState.is_desktop_window_manageable():
				var next_mode: String = AppState.toggle_fullscreen()
				var label: String = str(AppState.WINDOW_MODE_LABELS.get(next_mode, next_mode))
				_show_toast("%sに切り替えました" % label)
				get_viewport().set_input_as_handled()
				return

	if _in_title:
		if event is InputEventKey and event.pressed and (event.keycode == KEY_SPACE or event.keycode == KEY_ENTER):
			_enter_recital("" if AppState.has_saved_session else "classic")
		return

	if _modals.visible:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_modals.close_all()
		return

	# Swipe left/right on poem stage for Next/Prev poem
	if event is InputEventScreenTouch:
		if event.pressed:
			_swipe_start = event.position
			_swiping = true
		elif _swiping:
			_swiping = false
			var dx: float = event.position.x - _swipe_start.x
			if absf(dx) > 65.0:
				if dx < 0.0:
					_on_next_pressed()
				else:
					_on_prev_pressed()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				_on_play_pause_pressed()
			KEY_RIGHT, KEY_D:
				_on_next_pressed()
			KEY_LEFT, KEY_A:
				_on_prev_pressed()
			KEY_F:
				_on_fav_pressed()
			KEY_S:
				AudioManager.play_sfx("click")
				AppState.toggle_shuffle_mode()
			KEY_M:
				AppState.update_setting("show_meaning", not bool(AppState.settings.get("show_meaning", true)))
			KEY_V:
				AppState.toggle_vertical_for_poem(AppState.get_current_poem())
			KEY_K:
				var pk := AppState.get_current_poem()
				if str(pk.get("type", "")) == "kanshi":
					AppState.cycle_kanshi_display_mode()
			KEY_B:
				var p := AppState.get_current_poem()
				if not p.is_empty():
					_modals.open_author(str(p.get("author", "")))
