extends Control
## Modal overlays for Filtering & Poem List, Author Bio, 20-Track BGM Selector, and TTS/API Settings.

signal modal_closed
signal tts_settings_changed_on_close
signal poem_picked_from_list(index: int)
signal realtime_create_requested

var _layout_mode: int = UITheme.LayoutMode.DESKTOP
var _vp_size: Vector2 = Vector2(1280.0, 720.0)

var _backdrop: ColorRect
var _modal_margin: MarginContainer
var _filter_modal: PanelContainer
var _author_modal: PanelContainer
var _bgm_modal: PanelContainer
var _settings_modal: PanelContainer

var _modal_headers: Array = []
var _modal_close_btns: Array = []

# Filter UI refs
var _filter_grid: GridContainer
var _filter_small_labels: Array = []
var _filter_field_labels: Dictionary = {}
var _logic_lbl: Label
var _logic_buttons: Dictionary = {}
var _logic_hint_lbl: Label
var _mode_lbl: Label
var _type_lbl: Label
var _mode_buttons: Dictionary = {}
var _type_buttons: Dictionary = {}
var _dropdowns: Dictionary = {}
var _search_edit: LineEdit
var _search_lbl: Label
var _active_summary_panel: PanelContainer
var _active_summary_lbl: Label
var _match_label: Label
var _shuffle_start_btn: Button
var _filter_scroll: ScrollContainer
var _poem_list_box: VBoxContainer

# Author UI refs
var _author_title: Label
var _author_meta: Label
var _author_bio: Label
var _author_filter_btn: Button
var _current_author_name: String = ""

# BGM UI refs
var _bgm_vol_grid: GridContainer
var _bgm_grid: GridContainer
var _bgm_buttons: Array = []
var _bgm_vol_slider: HSlider
var _sfx_vol_slider: HSlider
var _bgm_mute_btn: Button

# Settings UI refs
var _setting_rows: Array = []
var _setting_row_labels: Array = []
var _tts_engine_opt: OptionButton
var _kanshi_lang_opt: OptionButton
var _kanshi_display_opt: OptionButton
var _window_mode_row: GridContainer
var _window_mode_opt: OptionButton
var _poem_font_opt: OptionButton
var _kanshi_font_opt: OptionButton
var _poem_font_preview_lbl: Label
var _kanshi_font_preview_lbl: Label
var _read_meaning_chk: CheckButton
var _kanshi_vertical_chk: CheckButton
var _vertical_chk: CheckButton
var _rate_slider: HSlider
var _rate_val_lbl: Label
var _interval_slider: HSlider
var _interval_val_lbl: Label
var _interval_preset_btns: Array = []
var _aivis_url_row: GridContainer
var _aivis_url_edit: LineEdit
var _aivis_spk_row: GridContainer
var _aivis_spk_opt: OptionButton
var _aivis_spk_refresh_btn: Button
var _aivis_speakers_http: HTTPRequest
var _aivis_speakers: Array[Dictionary] = [] # [{"id": int, "label": String}]
var _aivis_speakers_loaded: bool = false
var _aivis_speakers_loading: bool = false
var _aivis_last_fetched_url: String = ""
var _chibi_voice_row: GridContainer
var _chibi_voice_opt: OptionButton
var _chibi_tone_row: GridContainer
var _chibi_tone_opt: OptionButton
var _tts_settings_dirty: bool = false
var _gemini_key_edit: LineEdit
var _gemini_key_save_btn: Button
var _gemini_key_delete_btn: Button
var _gemini_key_status_lbl: Label
var _web_remember_key_chk: CheckButton
var _gemini_key_dirty: bool = false
var _gemini_voice_opt: OptionButton
var _gemini_style_opt: OptionButton
var _gemini_llm_model_opt: OptionButton
var _settings_note_lbl: Label
var _settings_rt_btn: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false

	_backdrop = ColorRect.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.02, 0.02, 0.04, 0.68)
	_backdrop.gui_input.connect(_on_backdrop_input)
	add_child(_backdrop)

	_modal_margin = MarginContainer.new()
	_modal_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_margin.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_modal_margin)

	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	_modal_margin.add_child(center)

	_filter_modal = _build_filter_modal()
	_author_modal = _build_author_modal()
	_bgm_modal = _build_bgm_modal()
	_settings_modal = _build_settings_modal()

	center.add_child(_filter_modal)
	center.add_child(_author_modal)
	center.add_child(_bgm_modal)
	center.add_child(_settings_modal)

	_aivis_speakers_http = HTTPRequest.new()
	_aivis_speakers_http.timeout = 8.0
	_aivis_speakers_http.request_completed.connect(_on_aivis_speakers_completed)
	add_child(_aivis_speakers_http)

	AppState.playlist_changed.connect(_refresh_filter_list)
	AppState.settings_changed.connect(func() -> void:
		if _filter_modal != null and _filter_modal.visible:
			_refresh_filter_controls()
	)
	AppState.api_key_storage_state_changed.connect(_refresh_api_key_storage_ui)
	AudioManager.bgm_changed.connect(func(_idx: int, _n: String) -> void: _refresh_bgm_buttons())


func apply_responsive_layout(layout_mode: int, vp_size: Vector2, safe_insets: Dictionary = {}) -> void:
	_layout_mode = layout_mode
	_vp_size = vp_size
	var m := layout_mode
	var s := UITheme.get_ui_scale(m, vp_size)
	var safe := safe_insets if not safe_insets.is_empty() else UITheme.get_safe_area_insets(self)
	var safe_l := int(round(float(safe.get("left", 0.0))))
	var safe_t := int(round(float(safe.get("top", 0.0))))
	var safe_r := int(round(float(safe.get("right", 0.0))))
	var safe_b := int(round(float(safe.get("bottom", 0.0))))
	if _modal_margin != null:
		_modal_margin.add_theme_constant_override("margin_left", safe_l)
		_modal_margin.add_theme_constant_override("margin_right", safe_r)
		_modal_margin.add_theme_constant_override("margin_top", safe_t)
		_modal_margin.add_theme_constant_override("margin_bottom", safe_b)
	var usable_w := maxf(320.0, vp_size.x - float(safe_l + safe_r))
	var usable_h := maxf(320.0, vp_size.y - float(safe_t + safe_b))

	var is_portrait := (m == UITheme.LayoutMode.PORTRAIT)
	var is_compact := (m == UITheme.LayoutMode.COMPACT_LANDSCAPE)

	var modal_style := UITheme.make_box(
		UITheme.COL_INK_MODAL,
		UITheme.COL_GOLD_BRIGHT,
		maxi(8, int(round((18.0 if is_portrait else 16.0) * s))),
		maxi(1, int(round((2.0 if is_portrait else 1.0) * s))),
		maxi(10, int(round((16.0 if is_portrait else (18.0 if is_compact else 22.0)) * s))),
		maxi(8, int(round((14.0 if is_portrait else (14.0 if is_compact else 18.0)) * s)))
	)
	for p in [_filter_modal, _author_modal, _bgm_modal, _settings_modal]:
		var panel: PanelContainer = p
		panel.add_theme_stylebox_override("panel", modal_style)

	for h in _modal_headers:
		var lbl: Label = h
		lbl.add_theme_font_size_override("font_size", maxi(16, int(round((30.0 if is_portrait else (26.0 if is_compact else 24.0)) * s))))
	for cb in _modal_close_btns:
		var btn: Button = cb
		if is_portrait:
			btn.custom_minimum_size = Vector2(130.0 * s, 66.0 * s)
			btn.add_theme_font_size_override("font_size", maxi(16, int(round(24.0 * s))))
		elif is_compact:
			btn.custom_minimum_size = Vector2(110.0 * s, 44.0 * s)
			btn.add_theme_font_size_override("font_size", maxi(14, int(round(18.0 * s))))
		else:
			btn.custom_minimum_size = Vector2(0, 0)
			btn.remove_theme_font_size_override("font_size")

	# Panel sizes
	if is_portrait:
		var pw := maxf(320.0, usable_w - 24.0 * s)
		var ph_max := maxf(320.0, usable_h - 24.0 * s)
		var ph_tall := clampf(usable_h - 64.0 * s, minf(680.0 * s, ph_max), ph_max)
		var ph_author := clampf(usable_h * 0.44, minf(420.0 * s, ph_max), minf(680.0 * s, ph_max))
		_filter_modal.custom_minimum_size = Vector2(pw, ph_tall)
		_bgm_modal.custom_minimum_size = Vector2(pw, ph_tall)
		_settings_modal.custom_minimum_size = Vector2(pw, ph_tall)
		_author_modal.custom_minimum_size = Vector2(pw, ph_author)
	elif is_compact:
		var max_w := maxf(320.0, usable_w - 36.0 * s)
		var max_h := maxf(280.0, usable_h - 36.0 * s)
		_filter_modal.custom_minimum_size = Vector2(minf(max_w, 1080.0 * s), minf(max_h, 660.0 * s))
		_bgm_modal.custom_minimum_size = Vector2(minf(max_w, 980.0 * s), minf(max_h, 620.0 * s))
		_settings_modal.custom_minimum_size = Vector2(minf(max_w, 900.0 * s), minf(max_h, 620.0 * s))
		_author_modal.custom_minimum_size = Vector2(minf(max_w, 760.0 * s), minf(max_h, 420.0 * s))
	else:
		_filter_modal.custom_minimum_size = Vector2(920.0 * s, 620.0 * s)
		_author_modal.custom_minimum_size = Vector2(620.0 * s, 340.0 * s)
		_bgm_modal.custom_minimum_size = Vector2(820.0 * s, 520.0 * s)
		_settings_modal.custom_minimum_size = Vector2(740.0 * s, 540.0 * s)

	# Filter modal details
	if _filter_grid != null:
		_filter_grid.columns = 2 if is_portrait else 4
		_filter_grid.add_theme_constant_override("h_separation", maxi(6, int(round((10.0 if is_portrait else 10.0) * s))))
		_filter_grid.add_theme_constant_override("v_separation", maxi(4, int(round((10.0 if is_portrait else 6.0) * s))))
	for sl in _filter_small_labels:
		var lbl: Label = sl
		lbl.add_theme_font_size_override("font_size", maxi(12, int(round((20.0 if is_portrait else (14.0 if is_compact else 13.0)) * s))))
	if _logic_hint_lbl != null:
		_logic_hint_lbl.add_theme_font_size_override("font_size", maxi(12, int(round((19.0 if is_portrait else (14.0 if is_compact else 13.0)) * s))))
	if _active_summary_lbl != null:
		_active_summary_lbl.add_theme_font_size_override("font_size", maxi(12, int(round((20.0 if is_portrait else (14.0 if is_compact else 13.0)) * s))))
	if _filter_scroll != null:
		_filter_scroll.custom_minimum_size = Vector2(0, 160.0 * s) if is_portrait else (Vector2(0, 96.0 * s) if is_compact else Vector2(0, 140.0 * s))
	for opt in _dropdowns.values():
		var ob: OptionButton = opt
		ob.custom_minimum_size = Vector2(0, 60.0 * s) if is_portrait else (Vector2(0, 38.0 * s) if is_compact else Vector2(0, 0))
	if _search_edit != null:
		_search_edit.custom_minimum_size = Vector2(0, 60.0 * s) if is_portrait else (Vector2(0, 38.0 * s) if is_compact else Vector2(0, 0))

	# Author modal details
	if _author_title != null:
		_author_title.add_theme_font_size_override("font_size", maxi(18, int(round((34.0 if is_portrait else (32.0 if is_compact else 28.0)) * s))))
		_author_meta.add_theme_font_size_override("font_size", maxi(14, int(round((22.0 if is_portrait else (18.0 if is_compact else 15.0)) * s))))
		_author_bio.add_theme_font_size_override("font_size", maxi(14, int(round((25.0 if is_portrait else (20.0 if is_compact else 17.0)) * s))))
		_author_filter_btn.custom_minimum_size = Vector2(0, 72.0 * s) if is_portrait else (Vector2(0, 48.0 * s) if is_compact else Vector2(0, 0))
		UITheme.style_accent_button(_author_filter_btn, true, m, s)

	# BGM modal details
	if _bgm_vol_grid != null:
		_bgm_vol_grid.columns = 1 if is_portrait else 3
	if _bgm_grid != null:
		_bgm_grid.columns = 1 if is_portrait else 2
		_bgm_grid.add_theme_constant_override("v_separation", maxi(6, int(round((8.0 if is_portrait else 8.0) * s))))
	if _bgm_vol_slider != null:
		_bgm_vol_slider.custom_minimum_size = Vector2(200.0 * s, 36.0 * s) if is_portrait else Vector2(150.0 * s, 24.0 * s)
		_sfx_vol_slider.custom_minimum_size = Vector2(200.0 * s, 36.0 * s) if is_portrait else Vector2(120.0 * s, 24.0 * s)
		_bgm_mute_btn.custom_minimum_size = Vector2(0, 64.0 * s) if is_portrait else Vector2(0, 0)
	for b in _bgm_buttons:
		var btn: Button = b
		btn.custom_minimum_size = Vector2(0, 64.0 * s) if is_portrait else (Vector2(0, 44.0 * s) if is_compact else Vector2(0, 0))

	# Settings modal details
	for r in _setting_rows:
		var g: GridContainer = r
		g.columns = 1 if is_portrait else 2
		g.add_theme_constant_override("h_separation", maxi(6, int(round(12.0 * s))))
		g.add_theme_constant_override("v_separation", maxi(4, int(round((6.0 if is_portrait else 4.0) * s))))
	for rl in _setting_row_labels:
		var lbl: Label = rl
		lbl.custom_minimum_size = Vector2(0, 0) if is_portrait else Vector2((200.0 if is_compact else 180.0) * s, 0)
	if _settings_note_lbl != null:
		_settings_note_lbl.add_theme_font_size_override("font_size", maxi(12, int(round((20.0 if is_portrait else (15.0 if is_compact else 13.0)) * s))))
	if _gemini_key_status_lbl != null:
		_gemini_key_status_lbl.add_theme_font_size_override("font_size", maxi(11, int(round((19.0 if is_portrait else (14.0 if is_compact else 12.0)) * s))))
	var prev_fs := maxi(16, int(round((26.0 if is_portrait else (22.0 if is_compact else 20.0)) * s)))
	if _poem_font_preview_lbl != null:
		_poem_font_preview_lbl.add_theme_font_size_override("font_size", prev_fs)
	if _kanshi_font_preview_lbl != null:
		_kanshi_font_preview_lbl.add_theme_font_size_override("font_size", prev_fs)
	if _settings_rt_btn != null:
		_settings_rt_btn.custom_minimum_size = Vector2(0, 72.0 * s) if is_portrait else (Vector2(0, 48.0 * s) if is_compact else Vector2(0, 0))
		UITheme.style_accent_button(_settings_rt_btn, true, m, s)
	if _interval_slider != null:
		_interval_slider.custom_minimum_size = Vector2(0, 36.0 * s) if is_portrait else Vector2(0, 24.0 * s)
	_refresh_interval_presets(float(AppState.settings.get("poem_interval", 7.0)))

	_refresh_filter_controls()
	_refresh_filter_list()
	_refresh_bgm_buttons()


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		close_all()


func close_all() -> void:
	AppState.flush_pending_save()
	if _gemini_key_dirty and _gemini_key_edit != null:
		_commit_gemini_api_key(false)
	var should_restart_tts := _tts_settings_dirty
	_tts_settings_dirty = false
	visible = false
	_filter_modal.visible = false
	_author_modal.visible = false
	_bgm_modal.visible = false
	_settings_modal.visible = false
	modal_closed.emit()
	if should_restart_tts:
		tts_settings_changed_on_close.emit()


func open_filter() -> void:
	_hide_all_modals()
	_refresh_filter_controls()
	_refresh_filter_list()
	_filter_modal.visible = true
	visible = true


func open_author(author_name: String) -> void:
	_hide_all_modals()
	_current_author_name = author_name
	var info := AppState.get_author_info(author_name)
	_author_title.text = author_name
	_author_meta.text = "時代: %s　／　ゆかりの地: %s" % [str(info.get("era", "古典")), str(info.get("region", "各地"))]
	_author_bio.text = str(info.get("bio", ""))
	_author_modal.visible = true
	visible = true


func open_bgm() -> void:
	_hide_all_modals()
	_refresh_bgm_buttons()
	_bgm_vol_slider.value = float(AppState.settings.get("bgm_volume", 0.5))
	_sfx_vol_slider.value = float(AppState.settings.get("sfx_volume", 0.5))
	_bgm_mute_btn.text = "BGMミュート解除" if AudioManager.bgm_muted else "BGMを一時ミュート"
	_bgm_modal.visible = true
	visible = true


func open_settings() -> void:
	_hide_all_modals()
	_tts_settings_dirty = false
	_gemini_key_dirty = false
	_sync_settings_ui()
	_settings_modal.visible = true
	visible = true
	_fetch_aivis_speakers()


func _hide_all_modals() -> void:
	_filter_modal.visible = false
	_author_modal.visible = false
	_bgm_modal.visible = false
	_settings_modal.visible = false


func _make_modal_shell(title_text: String, min_size: Vector2) -> Dictionary:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = min_size
	panel.add_theme_stylebox_override("panel", UITheme.make_box(UITheme.COL_INK_MODAL, UITheme.COL_GOLD_BRIGHT, 16, 1, 22, 18))

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 12)
	panel.add_child(root_v)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	var title := Label.new()
	title.text = title_text
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_modal_headers.append(title)

	var close_btn := Button.new()
	close_btn.text = "閉じる ✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		close_all()
	)
	header.add_child(close_btn)
	_modal_close_btns.append(close_btn)
	root_v.add_child(header)

	var sep := HSeparator.new()
	sep.modulate = Color(0.8, 0.7, 0.45, 0.4)
	root_v.add_child(sep)

	return {"panel": panel, "body": root_v}


# -------------------------------------------------------------------------
# 1. Filter & Playlist Modal
# -------------------------------------------------------------------------
func _build_filter_modal() -> PanelContainer:
	var shell := _make_modal_shell("詩の絞り込み・一覧", Vector2(920, 620))
	var panel: PanelContainer = shell["panel"]
	var body: VBoxContainer = shell["body"]

	# Filter Logic row (AND / OR toggle)
	var logic_row := HFlowContainer.new()
	logic_row.add_theme_constant_override("h_separation", 8)
	logic_row.add_theme_constant_override("v_separation", 6)
	_logic_lbl = Label.new()
	_logic_lbl.text = "条件結合:"
	_logic_lbl.custom_minimum_size = Vector2(82, 0)
	logic_row.add_child(_logic_lbl)
	var logic_defs := [
		["and", "AND（すべて一致）"],
		["or", "OR（いずれか一致・複数選択可）"],
	]
	for ld in logic_defs:
		var l_key: String = str(ld[0])
		var btn := Button.new()
		btn.text = str(ld[1])
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(func() -> void:
			AudioManager.play_sfx("click")
			AppState.set_filter_logic(l_key)
			_refresh_filter_controls()
		)
		_logic_buttons[l_key] = btn
		logic_row.add_child(btn)
	body.add_child(logic_row)

	_logic_hint_lbl = Label.new()
	_logic_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_logic_hint_lbl.add_theme_font_size_override("font_size", 13)
	body.add_child(_logic_hint_lbl)

	# Mode selector row (wrapping HFlowContainer)
	var mode_row := HFlowContainer.new()
	mode_row.add_theme_constant_override("h_separation", 8)
	mode_row.add_theme_constant_override("v_separation", 6)
	_mode_lbl = Label.new()
	_mode_lbl.text = "モード:"
	_mode_lbl.custom_minimum_size = Vector2(82, 0)
	mode_row.add_child(_mode_lbl)
	for m_key in ["classic", "creative", "favorites"]:
		var btn := Button.new()
		btn.text = str(AppState.MODE_LABELS[m_key])
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(func() -> void:
			AudioManager.play_sfx("click")
			AppState.toggle_mode(m_key)
			_refresh_filter_controls()
		)
		_mode_buttons[m_key] = btn
		mode_row.add_child(btn)
	body.add_child(mode_row)

	# Poem type row (wrapping HFlowContainer)
	var type_row := HFlowContainer.new()
	type_row.add_theme_constant_override("h_separation", 8)
	type_row.add_theme_constant_override("v_separation", 6)
	_type_lbl = Label.new()
	_type_lbl.text = "種類:"
	_type_lbl.custom_minimum_size = Vector2(82, 0)
	type_row.add_child(_type_lbl)
	for t_key in ["all", "kanshi", "waka", "senryu", "haiku"]:
		var btn := Button.new()
		btn.text = str(AppState.TYPE_LABELS[t_key])
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(func() -> void:
			AudioManager.play_sfx("click")
			AppState.toggle_type(t_key)
			_refresh_filter_controls()
		)
		_type_buttons[t_key] = btn
		type_row.add_child(btn)
	body.add_child(type_row)

	# Attribute dropdowns grid (季節, テーマ, 動物, 人物, 時代, 地域, 作者)
	_filter_grid = GridContainer.new()
	_filter_grid.columns = 4
	_filter_grid.add_theme_constant_override("h_separation", 10)
	_filter_grid.add_theme_constant_override("v_separation", 6)
	var filter_defs := [
		["season", "季節"], ["theme", "テーマ"], ["animal", "動物"], ["person", "人物"],
		["era", "時代"], ["region", "地域"], ["author", "作者"],
	]
	for fd in filter_defs:
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var f_key: String = str(fd[0])
		var lbl := Label.new()
		lbl.text = str(fd[1])
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_SUB)
		_filter_small_labels.append(lbl)
		_filter_field_labels[f_key] = lbl
		box.add_child(lbl)

		var opt := OptionButton.new()
		opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		opt.focus_mode = Control.FOCUS_NONE
		opt.item_selected.connect(func(idx: int) -> void:
			AudioManager.play_sfx("click")
			AppState.set_filter(f_key, opt.get_item_text(idx))
			_refresh_active_highlights()
		)
		_dropdowns[f_key] = opt
		box.add_child(opt)
		_filter_grid.add_child(box)

	# Search & Reset in 8th grid cell
	var search_box := VBoxContainer.new()
	search_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_lbl = Label.new()
	_search_lbl.text = "キーワード検索"
	_search_lbl.add_theme_font_size_override("font_size", 13)
	_search_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_SUB)
	_filter_small_labels.append(_search_lbl)
	search_box.add_child(_search_lbl)
	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "月、桜、酒、芭蕉..."
	_search_edit.text_changed.connect(func(txt: String) -> void:
		AppState.set_search_query(txt)
		_refresh_active_highlights()
	)
	search_box.add_child(_search_edit)
	_filter_grid.add_child(search_box)
	body.add_child(_filter_grid)

	# Active condition summary banner (clearly shows AND/OR and all active conditions)
	_active_summary_panel = PanelContainer.new()
	_active_summary_lbl = Label.new()
	_active_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_active_summary_lbl.add_theme_font_size_override("font_size", 13)
	_active_summary_panel.add_child(_active_summary_lbl)
	body.add_child(_active_summary_panel)

	# Summary bar + Shuffle & Reset buttons
	var sum_row := HFlowContainer.new()
	sum_row.add_theme_constant_override("h_separation", 10)
	sum_row.add_theme_constant_override("v_separation", 8)
	_match_label = Label.new()
	_match_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_match_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_match_label.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
	sum_row.add_child(_match_label)

	_shuffle_start_btn = Button.new()
	_shuffle_start_btn.text = "シャッフル朗読"
	_shuffle_start_btn.focus_mode = Control.FOCUS_NONE
	_shuffle_start_btn.pressed.connect(func() -> void:
		if AppState.filtered_poems.is_empty():
			return
		AudioManager.play_sfx("chime")
		AppState.shuffle_and_start()
		close_all()
	)
	sum_row.add_child(_shuffle_start_btn)

	var reset_btn := Button.new()
	reset_btn.text = "条件をリセット"
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		_search_edit.text = ""
		AppState.reset_filters()
		_refresh_filter_controls()
	)
	sum_row.add_child(reset_btn)
	body.add_child(sum_row)

	# Scrollable poem list preview
	_filter_scroll = ScrollContainer.new()
	_filter_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_filter_scroll.custom_minimum_size = Vector2(0, 140)
	_poem_list_box = VBoxContainer.new()
	_poem_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_poem_list_box.add_theme_constant_override("separation", 6)
	_filter_scroll.add_child(_poem_list_box)
	body.add_child(_filter_scroll)

	return panel


func _refresh_active_highlights() -> void:
	var is_or := AppState.is_or_logic()
	var active_col := UITheme.COL_JADE_TEXT if is_or else UITheme.COL_GOLD_BRIGHT
	for f_key in _filter_field_labels.keys():
		var lbl: Label = _filter_field_labels[f_key]
		var is_active := not AppState.is_all_filter_value(str(AppState.settings.get(f_key, AppState.ALL_FILTER_LABEL)))
		lbl.add_theme_color_override("font_color", active_col if is_active else UITheme.COL_TEXT_SUB)
	if _search_lbl != null:
		var has_q := not AppState.search_query.is_empty()
		_search_lbl.add_theme_color_override("font_color", active_col if has_q else UITheme.COL_TEXT_SUB)
	if _active_summary_lbl != null:
		_active_summary_lbl.text = AppState.get_filter_summary_text()
		_active_summary_lbl.add_theme_color_override("font_color", UITheme.COL_JADE_TEXT if is_or else UITheme.COL_TEXT_MAIN)
	if _active_summary_panel != null:
		var is_portrait := (_layout_mode == UITheme.LayoutMode.PORTRAIT)
		var s := UITheme.get_ui_scale(_layout_mode, _vp_size)
		var border_col := Color(0.28, 0.72, 0.64, 0.75) if is_or else Color(0.84, 0.62, 0.36, 0.65)
		var bg_col := Color(0.06, 0.14, 0.13, 0.75) if is_or else Color(0.14, 0.08, 0.08, 0.72)
		_active_summary_panel.add_theme_stylebox_override(
			"panel",
			UITheme.make_box(bg_col, border_col, int(round((10.0 if is_portrait else 8.0) * s)), maxi(1, int(round(s))), int(round((10.0 if is_portrait else 10.0) * s)), int(round((6.0 if is_portrait else 5.0) * s)))
		)


func _refresh_filter_controls() -> void:
	var is_or := AppState.is_or_logic()
	var s := UITheme.get_ui_scale(_layout_mode, _vp_size)

	if _logic_buttons.has("and"):
		UITheme.style_chip_button(_logic_buttons["and"], not is_or, _layout_mode, false, s)
	if _logic_buttons.has("or"):
		UITheme.style_chip_button(_logic_buttons["or"], is_or, _layout_mode, true, s)

	if _logic_hint_lbl != null:
		if is_or:
			_logic_hint_lbl.text = "OR条件：選んだ条件のいずれかに一致する詩を表示します（モード・種類は複数選択できます）"
			_logic_hint_lbl.add_theme_color_override("font_color", UITheme.COL_JADE_TEXT)
		else:
			_logic_hint_lbl.text = "AND条件：選んだ条件をすべて満たす詩のみ表示します（複数条件を重ねると0件になる場合があります）"
			_logic_hint_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_SUB)

	var selected_modes := AppState.get_selected_modes()
	var multi_modes := is_or or selected_modes.size() > 1
	if _mode_lbl != null:
		_mode_lbl.text = "モード(複数可):" if is_or else "モード:"
	for k in _mode_buttons.keys():
		var btn: Button = _mode_buttons[k]
		var selected := AppState.has_mode(k)
		var base_txt := str(AppState.MODE_LABELS[k])
		btn.text = ("✓ " + base_txt) if (multi_modes and selected) else base_txt
		UITheme.style_chip_button(btn, selected, _layout_mode, is_or, s)

	if _type_lbl != null:
		_type_lbl.text = "種類(複数可):" if is_or else "種類:"
	for k in _type_buttons.keys():
		var btn: Button = _type_buttons[k]
		var selected := AppState.has_type(k)
		var base_txt := str(AppState.TYPE_LABELS[k])
		btn.text = ("✓ " + base_txt) if (is_or and selected and k != "all") else base_txt
		UITheme.style_chip_button(btn, selected, _layout_mode, is_or, s)

	var opts := AppState.get_filter_options()
	for f_key in _dropdowns.keys():
		var opt: OptionButton = _dropdowns[f_key]
		opt.clear()
		var values: Array = opts.get(f_key, [AppState.ALL_FILTER_LABEL])
		var cur_val := str(AppState.settings.get(f_key, AppState.ALL_FILTER_LABEL))
		var sel_idx := 0
		var found := false
		for i in range(values.size()):
			var v := str(values[i])
			opt.add_item(v)
			if v == cur_val:
				sel_idx = i
				found = true
		if not found and not AppState.is_all_filter_value(cur_val):
			AppState.set_filter(f_key, AppState.ALL_FILTER_LABEL)
			return
		opt.select(sel_idx)

	if _search_edit != null and _search_edit.text != AppState.search_query:
		_search_edit.text = AppState.search_query

	_refresh_active_highlights()


func _refresh_filter_list() -> void:
	if _poem_list_box == null:
		return
	_refresh_active_highlights()
	var s := UITheme.get_ui_scale(_layout_mode, _vp_size)
	var total := AppState.filtered_poems.size()
	var shown := mini(total, 60)
	var logic_short := "OR・いずれか一致" if AppState.is_or_logic() else "AND・すべて一致"
	var shuf_short := "・シャッフル中" if AppState.is_shuffle_enabled() else ""
	var list_scope := ("全 %d 首を表示・選択で朗読" % shown) if shown >= total else ("先頭 %d 首を表示・選択で朗読" % shown)
	_match_label.text = "該当する詩: %d 首（%s%s／%s）" % [total, logic_short, shuf_short, list_scope]
	if _shuffle_start_btn != null:
		_shuffle_start_btn.disabled = (total == 0)
		UITheme.style_accent_button(_shuffle_start_btn, false, _layout_mode, s)

	for c in _poem_list_box.get_children():
		c.queue_free()

	var is_portrait := (_layout_mode == UITheme.LayoutMode.PORTRAIT)

	if total == 0:
		var empty_box := VBoxContainer.new()
		empty_box.add_theme_constant_override("separation", int(round((8.0 if is_portrait else 8.0) * s)))
		var empty_lbl := Label.new()
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_SUB)

		var sel_modes := AppState.get_selected_modes()
		var active_parts := AppState.get_active_condition_parts()
		if sel_modes == ["favorites"] and AppState.favorites.is_empty():
			empty_lbl.text = "お気に入りがまだ登録されていないため 0 首です。\n詩の画面で「☆ お気に入り」を押して登録するか、他のモードを選んでください。"
		elif not AppState.is_or_logic() and active_parts.size() >= 2:
			empty_lbl.text = "AND条件（すべて一致）のため、設定中の %d 個の条件をすべて同時に満たす詩が見つかりませんでした。\n条件を減らすか、「OR（いずれか一致）」に切り替えてお試しください。" % active_parts.size()
		else:
			empty_lbl.text = "条件に合う詩が見つかりませんでした。条件を緩めるかリセットをお試しください。"
		empty_box.add_child(empty_lbl)

		if not AppState.is_or_logic() and not (sel_modes == ["favorites"] and AppState.favorites.is_empty()):
			var act_row := HFlowContainer.new()
			act_row.add_theme_constant_override("h_separation", int(round(10.0 * s)))
			act_row.add_theme_constant_override("v_separation", int(round(8.0 * s)))
			var to_or_btn := Button.new()
			to_or_btn.text = "OR（いずれか一致）に切り替えて探す"
			to_or_btn.focus_mode = Control.FOCUS_NONE
			if is_portrait:
				to_or_btn.custom_minimum_size = Vector2(0, 64.0 * s)
			UITheme.style_chip_button(to_or_btn, true, _layout_mode, true, s)
			to_or_btn.pressed.connect(func() -> void:
				AudioManager.play_sfx("click")
				AppState.set_filter_logic("or")
				_refresh_filter_controls()
			)
			act_row.add_child(to_or_btn)
			empty_box.add_child(act_row)

		_poem_list_box.add_child(empty_box)
		return

	var max_preview := 20 if is_portrait else 36

	for i in range(shown):
		var item: Dictionary = AppState.filtered_poems[i]
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		if is_portrait:
			btn.custom_minimum_size = Vector2(0, 62.0 * s)
		var t_lbl: String = str(AppState.TYPE_LABELS.get(str(item.get("type", "")), ""))
		var preview := str(item.get("text", "")).replace("\n", "　")
		if preview.length() > max_preview:
			preview = preview.left(max_preview) + "…"
		var star := "★ " if AppState.is_favorite(str(item.get("id", ""))) else ""
		btn.text = "%s[%s] %s  — %s（%s）" % [star, t_lbl, preview, str(item.get("author", "")), str(item.get("season", ""))]
		var idx := i
		btn.pressed.connect(func() -> void:
			AudioManager.play_sfx("page_turn", 1.0, 0.02)
			poem_picked_from_list.emit(idx)
			close_all()
		)
		_poem_list_box.add_child(btn)


# -------------------------------------------------------------------------
# 2. Author Bio Modal
# -------------------------------------------------------------------------
func _build_author_modal() -> PanelContainer:
	var shell := _make_modal_shell("作者解説", Vector2(620, 340))
	var panel: PanelContainer = shell["panel"]
	var body: VBoxContainer = shell["body"]

	_author_title = Label.new()
	_author_title.add_theme_font_size_override("font_size", 28)
	_author_title.add_theme_color_override("font_color", UITheme.COL_TEXT_MAIN)
	body.add_child(_author_title)

	_author_meta = Label.new()
	_author_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_author_meta.add_theme_font_size_override("font_size", 15)
	_author_meta.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
	body.add_child(_author_meta)

	var bio_scroll := ScrollContainer.new()
	bio_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bio_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_author_bio = Label.new()
	_author_bio.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_author_bio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_author_bio.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_author_bio.add_theme_font_size_override("font_size", 17)
	_author_bio.add_theme_color_override("font_color", UITheme.COL_TEXT_MAIN)
	bio_scroll.add_child(_author_bio)
	body.add_child(bio_scroll)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	_author_filter_btn = Button.new()
	_author_filter_btn.text = "この作者の詩を絞り込んで聴く"
	_author_filter_btn.focus_mode = Control.FOCUS_NONE
	UITheme.style_accent_button(_author_filter_btn, true)
	_author_filter_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		AppState.set_filter("author", _current_author_name)
		close_all()
	)
	btn_row.add_child(_author_filter_btn)
	body.add_child(btn_row)

	return panel


# -------------------------------------------------------------------------
# 3. BGM Selector Modal
# -------------------------------------------------------------------------
func _build_bgm_modal() -> PanelContainer:
	var shell := _make_modal_shell("BGM選択（全%d曲・自然フェードイン／アウト）" % AudioManager.BGM_TRACKS.size(), Vector2(820, 520))
	var panel: PanelContainer = shell["panel"]
	var body: VBoxContainer = shell["body"]

	# Volume controls (3 cols on desktop/compact, 1 col on portrait)
	_bgm_vol_grid = GridContainer.new()
	_bgm_vol_grid.columns = 3
	_bgm_vol_grid.add_theme_constant_override("h_separation", 14)
	_bgm_vol_grid.add_theme_constant_override("v_separation", 10)

	var bgm_v_box := HBoxContainer.new()
	bgm_v_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bgm_v_box.add_theme_constant_override("separation", 10)
	var b_lbl := Label.new()
	b_lbl.text = "BGM音量:"
	bgm_v_box.add_child(b_lbl)
	_bgm_vol_slider = HSlider.new()
	_bgm_vol_slider.min_value = 0.0
	_bgm_vol_slider.max_value = 1.0
	_bgm_vol_slider.step = 0.05
	_bgm_vol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bgm_vol_slider.custom_minimum_size = Vector2(150, 24)
	_bgm_vol_slider.value_changed.connect(func(v: float) -> void:
		AppState.update_setting("bgm_volume", v)
	)
	bgm_v_box.add_child(_bgm_vol_slider)
	_bgm_vol_grid.add_child(bgm_v_box)

	var sfx_v_box := HBoxContainer.new()
	sfx_v_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sfx_v_box.add_theme_constant_override("separation", 10)
	var s_lbl := Label.new()
	s_lbl.text = "効果音:"
	sfx_v_box.add_child(s_lbl)
	_sfx_vol_slider = HSlider.new()
	_sfx_vol_slider.min_value = 0.0
	_sfx_vol_slider.max_value = 1.0
	_sfx_vol_slider.step = 0.05
	_sfx_vol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sfx_vol_slider.custom_minimum_size = Vector2(120, 24)
	_sfx_vol_slider.value_changed.connect(func(v: float) -> void:
		AppState.update_setting("sfx_volume", v)
	)
	sfx_v_box.add_child(_sfx_vol_slider)
	_bgm_vol_grid.add_child(sfx_v_box)

	_bgm_mute_btn = Button.new()
	_bgm_mute_btn.text = "BGMを一時ミュート"
	_bgm_mute_btn.focus_mode = Control.FOCUS_NONE
	_bgm_mute_btn.pressed.connect(func() -> void:
		var muted := AudioManager.toggle_mute()
		_bgm_mute_btn.text = "BGMミュート解除" if muted else "BGMを一時ミュート"
	)
	_bgm_vol_grid.add_child(_bgm_mute_btn)
	body.add_child(_bgm_vol_grid)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bgm_grid = GridContainer.new()
	_bgm_grid.columns = 2
	_bgm_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bgm_grid.add_theme_constant_override("h_separation", 10)
	_bgm_grid.add_theme_constant_override("v_separation", 8)

	_bgm_buttons.clear()
	for info in AudioManager.BGM_TRACKS:
		var idx: int = int(info["id"])
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.focus_mode = Control.FOCUS_NONE
		var genre: String = str(info.get("genre", ""))
		var prefix := "[%s] " % genre if genre != "" else ""
		btn.text = "%02d. %s%s — %s" % [idx + 1, prefix, str(info["name"]), str(info["desc"])]
		btn.pressed.connect(func() -> void:
			AudioManager.play_sfx("click")
			AppState.update_setting("bgm_index", idx)
			_refresh_bgm_buttons()
		)
		_bgm_buttons.append(btn)
		_bgm_grid.add_child(btn)

	scroll.add_child(_bgm_grid)
	body.add_child(scroll)

	return panel


func _refresh_bgm_buttons() -> void:
	for i in range(_bgm_buttons.size()):
		var btn: Button = _bgm_buttons[i]
		UITheme.style_chip_button(btn, i == AudioManager.current_bgm_index, _layout_mode)


# -------------------------------------------------------------------------
# 4. TTS & API Settings Modal
# -------------------------------------------------------------------------
func _build_settings_modal() -> PanelContainer:
	var shell := _make_modal_shell("読み上げ・表示・API設定", Vector2(740, 540))
	var panel: PanelContainer = shell["panel"]
	var body: VBoxContainer = shell["body"]

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 14)
	scroll.add_child(v)
	body.add_child(scroll)

	# Window display mode (PC desktop only)
	_window_mode_row = _make_setting_row("画面表示モード:")
	_window_mode_opt = OptionButton.new()
	_window_mode_opt.add_item("ウィンドウ最大化（標準）")
	_window_mode_opt.add_item("全画面（フルスクリーン）")
	_window_mode_opt.add_item("ウィンドウ表示（画面サイズに自動調整）")
	_window_mode_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_window_mode_opt.item_selected.connect(func(idx: int) -> void:
		var vals := ["maximized", "fullscreen", "windowed"]
		AppState.update_setting("window_mode", vals[clampi(idx, 0, 2)])
	)
	_window_mode_row.add_child(_window_mode_opt)
	_window_mode_row.visible = AppState.is_desktop_window_manageable()
	v.add_child(_window_mode_row)

	# TTS Engine
	var r1 := _make_setting_row("読み上げエンジン:")
	_tts_engine_opt = OptionButton.new()
	_tts_engine_opt.add_item("デフォルトTTS（ブラウザ／OS）")
	_tts_engine_opt.set_item_metadata(_tts_engine_opt.item_count - 1, "default")
	if AppState.is_chibi_tts_platform_supported():
		var chibi_label := "chibi-tts（アプリ内蔵・オフライン日本語）" if OS.has_feature("android") else "chibi-tts（ブラウザ内蔵・軽量日本語）"
		_tts_engine_opt.add_item(chibi_label)
		_tts_engine_opt.set_item_metadata(_tts_engine_opt.item_count - 1, "chibi")
	if AppState.is_aivis_tts_platform_supported():
		_tts_engine_opt.add_item("AivisSpeech（ローカルPC実行）")
		_tts_engine_opt.set_item_metadata(_tts_engine_opt.item_count - 1, "aivis")
	_tts_engine_opt.add_item("Gemini TTS（要APIキー）")
	_tts_engine_opt.set_item_metadata(_tts_engine_opt.item_count - 1, "gemini")
	_tts_engine_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tts_engine_opt.item_selected.connect(func(idx: int) -> void:
		var meta: Variant = _tts_engine_opt.get_item_metadata(idx)
		var chosen: String = str(meta) if meta != null else "default"
		AppState.update_setting("tts_engine", chosen)
		_tts_settings_dirty = true
		if chosen == "aivis":
			TTSManager.warmup_aivis_speaker()
		elif chosen == "chibi":
			TTSManager.warmup_chibi_tts()
	)
	r1.add_child(_tts_engine_opt)
	v.add_child(r1)

	# Kanshi reading language
	var r2 := _make_setting_row("漢詩の読み上げ言語:")
	_kanshi_lang_opt = OptionButton.new()
	_kanshi_lang_opt.add_item("日本語書き下し文（標準）")
	_kanshi_lang_opt.add_item("中国語（普通話）")
	_kanshi_lang_opt.add_item("中国語 → 日本語書き下し文")
	_kanshi_lang_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_kanshi_lang_opt.item_selected.connect(func(idx: int) -> void:
		var vals := ["ja", "zh", "zh_ja"]
		AppState.update_setting("kanshi_lang", vals[clampi(idx, 0, 2)])
		_tts_settings_dirty = true
	)
	r2.add_child(_kanshi_lang_opt)
	v.add_child(r2)

	# Speech rate
	var r3 := _make_setting_row("読み上げ速度:")
	var rate_box := HBoxContainer.new()
	rate_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rate_box.add_theme_constant_override("separation", 10)
	_rate_slider = HSlider.new()
	_rate_slider.min_value = 0.6
	_rate_slider.max_value = 1.3
	_rate_slider.step = 0.05
	_rate_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rate_val_lbl = Label.new()
	_rate_val_lbl.custom_minimum_size = Vector2(64, 0)
	_rate_slider.value_changed.connect(func(val: float) -> void:
		_rate_val_lbl.text = "%.2fx" % val
		AppState.update_setting("speech_rate", val)
	)
	rate_box.add_child(_rate_slider)
	rate_box.add_child(_rate_val_lbl)
	r3.add_child(rate_box)
	v.add_child(r3)

	# Inter-poem afterglow interval (詩の間隔・余韻)
	var r_interval := _make_setting_row("詩の間隔（余韻）:")
	var interval_v := VBoxContainer.new()
	interval_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	interval_v.add_theme_constant_override("separation", 6)

	var interval_slider_row := HBoxContainer.new()
	interval_slider_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	interval_slider_row.add_theme_constant_override("separation", 10)
	_interval_slider = HSlider.new()
	_interval_slider.min_value = 2.0
	_interval_slider.max_value = 20.0
	_interval_slider.step = 0.5
	_interval_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_interval_val_lbl = Label.new()
	_interval_val_lbl.custom_minimum_size = Vector2(72, 0)
	_interval_slider.value_changed.connect(func(val: float) -> void:
		_interval_val_lbl.text = "%.1f秒" % val
		AppState.update_setting("poem_interval", val)
		_refresh_interval_presets(val)
	)
	interval_slider_row.add_child(_interval_slider)
	interval_slider_row.add_child(_interval_val_lbl)
	interval_v.add_child(interval_slider_row)

	var preset_row := HFlowContainer.new()
	preset_row.add_theme_constant_override("h_separation", 8)
	preset_row.add_theme_constant_override("v_separation", 6)
	_interval_preset_btns.clear()
	var interval_presets := [
		[4.0, "短め 4秒"],
		[7.0, "ゆったり 7秒"],
		[12.0, "眠り 12秒"],
	]
	for pd in interval_presets:
		var p_val: float = float(pd[0])
		var p_btn := Button.new()
		p_btn.text = str(pd[1])
		p_btn.focus_mode = Control.FOCUS_NONE
		p_btn.pressed.connect(func() -> void:
			AudioManager.play_sfx("click")
			_interval_slider.value = p_val
		)
		_interval_preset_btns.append({"btn": p_btn, "val": p_val})
		preset_row.add_child(p_btn)
	interval_v.add_child(preset_row)

	r_interval.add_child(interval_v)
	v.add_child(r_interval)

	# Kanshi display mode (書き下し文オプション)
	var r_kdisp := _make_setting_row("漢詩の書き下し文:")
	_kanshi_display_opt = OptionButton.new()
	_kanshi_display_opt.add_item("原文のみ（返り点つき・標準）")
	_kanshi_display_opt.add_item("原文と併記（PCは横・スマホ縦は下）")
	_kanshi_display_opt.add_item("原文の代わりに表示")
	_kanshi_display_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_kanshi_display_opt.item_selected.connect(func(idx: int) -> void:
		var vals := ["original_only", "side_by_side", "replace"]
		AppState.update_setting("kanshi_display_mode", vals[clampi(idx, 0, 2)])
	)
	r_kdisp.add_child(_kanshi_display_opt)
	v.add_child(r_kdisp)

	# 和歌・俳句・川柳（および漢詩の書き下し文）用フォント選択
	var r_font := _make_setting_row("和歌・俳句・川柳フォント:")
	_poem_font_opt = OptionButton.new()
	for fopt in AppState.POEM_FONT_OPTIONS:
		_poem_font_opt.add_item(str(fopt.get("label", "")))
	_poem_font_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_poem_font_opt.item_selected.connect(func(idx: int) -> void:
		var safe_idx := clampi(idx, 0, AppState.POEM_FONT_OPTIONS.size() - 1)
		var fid := str(AppState.POEM_FONT_OPTIONS[safe_idx].get("id", UITheme.DEFAULT_POEM_FONT_ID))
		AppState.update_setting("poem_font", fid)
		_refresh_poem_font_preview(fid)
	)
	r_font.add_child(_poem_font_opt)
	v.add_child(r_font)

	# 漢詩（原文・タイトル）用フォント選択
	var r_kfont := _make_setting_row("漢詩フォント:")
	_kanshi_font_opt = OptionButton.new()
	for fopt in AppState.POEM_FONT_OPTIONS:
		_kanshi_font_opt.add_item(str(fopt.get("label", "")))
	_kanshi_font_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_kanshi_font_opt.item_selected.connect(func(idx: int) -> void:
		var safe_idx := clampi(idx, 0, AppState.POEM_FONT_OPTIONS.size() - 1)
		var fid := str(AppState.POEM_FONT_OPTIONS[safe_idx].get("id", UITheme.DEFAULT_KANSHI_FONT_ID))
		AppState.update_setting("kanshi_font", fid)
		_refresh_kanshi_font_preview(fid)
	)
	r_kfont.add_child(_kanshi_font_opt)
	v.add_child(r_kfont)

	# フォントプレビュー（上段：漢詩フォント、下段：和歌・俳句・川柳フォント）
	var font_prev_panel := PanelContainer.new()
	font_prev_panel.add_theme_stylebox_override("panel", UITheme.make_box(Color(0.08, 0.09, 0.13, 0.78), UITheme.COL_GOLD_BORDER, 10, 1, 14, 10))
	var prev_vbox := VBoxContainer.new()
	prev_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	prev_vbox.add_theme_constant_override("separation", 6)

	_kanshi_font_preview_lbl = Label.new()
	_kanshi_font_preview_lbl.text = "春眠不覚暁　処処聞啼鳥"
	_kanshi_font_preview_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_kanshi_font_preview_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_kanshi_font_preview_lbl.add_theme_font_size_override("font_size", 24)
	_kanshi_font_preview_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_MAIN)
	_kanshi_font_preview_lbl.add_theme_constant_override("outline_size", 3)
	_kanshi_font_preview_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.85))
	prev_vbox.add_child(_kanshi_font_preview_lbl)

	_poem_font_preview_lbl = Label.new()
	_poem_font_preview_lbl.text = "古池や蛙飛びこむ水の音"
	_poem_font_preview_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_poem_font_preview_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_poem_font_preview_lbl.add_theme_font_size_override("font_size", 24)
	_poem_font_preview_lbl.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
	_poem_font_preview_lbl.add_theme_constant_override("outline_size", 3)
	_poem_font_preview_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.85))
	prev_vbox.add_child(_poem_font_preview_lbl)

	font_prev_panel.add_child(prev_vbox)
	v.add_child(font_prev_panel)

	# Toggles
	_read_meaning_chk = CheckButton.new()
	_read_meaning_chk.text = "現代語訳も続けてTTSで読み上げる"
	_read_meaning_chk.toggled.connect(func(on: bool) -> void:
		AppState.update_setting("read_meaning_tts", on)
	)
	v.add_child(_read_meaning_chk)

	_kanshi_vertical_chk = CheckButton.new()
	_kanshi_vertical_chk.text = "漢詩を縦書きで表示する（標準ON）"
	_kanshi_vertical_chk.toggled.connect(func(on: bool) -> void:
		AppState.update_setting("kanshi_vertical_mode", on)
	)
	v.add_child(_kanshi_vertical_chk)

	_vertical_chk = CheckButton.new()
	_vertical_chk.text = "和歌・川柳・俳句を縦書きで表示する"
	_vertical_chk.toggled.connect(func(on: bool) -> void:
		AppState.update_setting("vertical_mode", on)
	)
	v.add_child(_vertical_chk)

	var sep := HSeparator.new()
	sep.modulate = Color(0.8, 0.7, 0.45, 0.35)
	v.add_child(sep)

	# chibi-tts 設定（Web 版限定）
	_chibi_voice_row = _make_setting_row("chibi-tts 声質:")
	_chibi_voice_opt = OptionButton.new()
	_chibi_voice_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chibi_voice_opt.item_selected.connect(func(idx: int) -> void:
		var meta: Variant = _chibi_voice_opt.get_item_metadata(idx)
		var vid := str(meta) if meta != null else "shizuka"
		AppState.update_setting("chibi_voice", vid)
		_tts_settings_dirty = true
	)
	_rebuild_chibi_voice_dropdown()
	_chibi_voice_row.add_child(_chibi_voice_opt)
	_chibi_voice_row.visible = AppState.is_chibi_tts_platform_supported()
	v.add_child(_chibi_voice_row)

	_chibi_tone_row = _make_setting_row("chibi-tts 朗読トーン:")
	_chibi_tone_opt = OptionButton.new()
	for topt in AppState.CHIBI_TONE_OPTIONS:
		_chibi_tone_opt.add_item(str(topt.get("label", "")))
	_chibi_tone_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chibi_tone_opt.item_selected.connect(func(idx: int) -> void:
		var safe_idx := clampi(idx, 0, AppState.CHIBI_TONE_OPTIONS.size() - 1)
		var tid := str(AppState.CHIBI_TONE_OPTIONS[safe_idx].get("id", "standard"))
		AppState.update_setting("chibi_tone", tid)
		_tts_settings_dirty = true
	)
	_chibi_tone_row.add_child(_chibi_tone_opt)
	_chibi_tone_row.visible = AppState.is_chibi_tts_platform_supported()
	v.add_child(_chibi_tone_row)

	# AivisSpeech ローカル接続設定（モバイル版では非表示）
	_aivis_url_row = _make_setting_row("AivisSpeech URL:")
	_aivis_url_edit = LineEdit.new()
	_aivis_url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_aivis_url_edit.placeholder_text = "http://127.0.0.1:10101"
	_aivis_url_edit.text_changed.connect(func(txt: String) -> void:
		AppState.update_setting("aivis_url", txt)
		_tts_settings_dirty = true
	)
	_aivis_url_edit.text_submitted.connect(func(_txt: String) -> void:
		_fetch_aivis_speakers()
	)
	_aivis_url_edit.focus_exited.connect(func() -> void:
		var cur_url := _get_normalized_aivis_url()
		if cur_url != _aivis_last_fetched_url:
			_fetch_aivis_speakers()
	)
	_aivis_url_row.add_child(_aivis_url_edit)
	_aivis_url_row.visible = AppState.is_aivis_tts_platform_supported()
	v.add_child(_aivis_url_row)

	_aivis_spk_row = _make_setting_row("Aivis話者スタイル:")
	var spk_box := HBoxContainer.new()
	spk_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spk_box.add_theme_constant_override("separation", 8)

	_aivis_spk_opt = OptionButton.new()
	_aivis_spk_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_aivis_spk_opt.item_selected.connect(func(idx: int) -> void:
		var meta: Variant = _aivis_spk_opt.get_item_metadata(idx)
		if meta is int:
			AppState.update_setting("aivis_speaker", int(meta))
			_tts_settings_dirty = true
			if AppState.get_effective_tts_engine() == "aivis":
				TTSManager.warmup_aivis_speaker()
	)
	spk_box.add_child(_aivis_spk_opt)

	_aivis_spk_refresh_btn = Button.new()
	_aivis_spk_refresh_btn.text = "更新"
	_aivis_spk_refresh_btn.pressed.connect(_fetch_aivis_speakers)
	spk_box.add_child(_aivis_spk_refresh_btn)

	_aivis_spk_row.add_child(spk_box)
	_aivis_spk_row.visible = AppState.is_aivis_tts_platform_supported()
	v.add_child(_aivis_spk_row)

	# Gemini API Key (TTS + Real-time creative generation)
	var r6 := _make_setting_row("Gemini APIキー:")
	var key_v := VBoxContainer.new()
	key_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key_v.add_theme_constant_override("separation", 6)

	var key_row := HBoxContainer.new()
	key_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key_row.add_theme_constant_override("separation", 8)

	_gemini_key_edit = LineEdit.new()
	_gemini_key_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gemini_key_edit.secret = true
	_gemini_key_edit.placeholder_text = "登録するとGemini TTS・AI即時創作が利用可能（未登録時は内蔵創作詩集を使用）"
	_gemini_key_edit.text_changed.connect(func(txt: String) -> void:
		AppState.update_setting("gemini_api_key", txt)
		_gemini_key_dirty = true
		_refresh_api_key_storage_ui()
	)
	_gemini_key_edit.text_submitted.connect(func(_txt: String) -> void:
		_commit_gemini_api_key(true)
	)
	_gemini_key_edit.focus_exited.connect(func() -> void:
		if _gemini_key_dirty:
			_commit_gemini_api_key(false)
	)
	key_row.add_child(_gemini_key_edit)

	_gemini_key_save_btn = Button.new()
	_gemini_key_save_btn.text = "保存"
	_gemini_key_save_btn.focus_mode = Control.FOCUS_NONE
	_gemini_key_save_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		_commit_gemini_api_key(true)
	)
	key_row.add_child(_gemini_key_save_btn)

	_gemini_key_delete_btn = Button.new()
	_gemini_key_delete_btn.text = "削除"
	_gemini_key_delete_btn.focus_mode = Control.FOCUS_NONE
	_gemini_key_delete_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		_gemini_key_dirty = false
		_gemini_key_edit.text = ""
		AppState.delete_gemini_api_key_securely(true)
	)
	key_row.add_child(_gemini_key_delete_btn)
	key_v.add_child(key_row)

	_gemini_key_status_lbl = Label.new()
	_gemini_key_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gemini_key_status_lbl.add_theme_font_size_override("font_size", 12)
	_gemini_key_status_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM)
	key_v.add_child(_gemini_key_status_lbl)

	if OS.has_feature("web"):
		_web_remember_key_chk = CheckButton.new()
		_web_remember_key_chk.text = "このブラウザに API キーを暗号化保存する（共有 PC では OFF 推奨）"
		_web_remember_key_chk.toggled.connect(func(on: bool) -> void:
			AppState.set_web_remember_api_key(on)
		)
		key_v.add_child(_web_remember_key_chk)

	r6.add_child(key_v)
	v.add_child(r6)

	var r7 := _make_setting_row("Gemini 声質:")
	_gemini_voice_opt = OptionButton.new()
	for vopt in AppState.GEMINI_VOICE_OPTIONS:
		_gemini_voice_opt.add_item(str(vopt.get("label", "")))
	_gemini_voice_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gemini_voice_opt.item_selected.connect(func(idx: int) -> void:
		var safe_idx := clampi(idx, 0, AppState.GEMINI_VOICE_OPTIONS.size() - 1)
		var vid := str(AppState.GEMINI_VOICE_OPTIONS[safe_idx].get("id", "Kore"))
		AppState.update_setting("gemini_voice", vid)
		_tts_settings_dirty = true
	)
	r7.add_child(_gemini_voice_opt)
	v.add_child(r7)

	var r8 := _make_setting_row("Gemini 語り口:")
	_gemini_style_opt = OptionButton.new()
	for sopt in AppState.GEMINI_STYLE_OPTIONS:
		_gemini_style_opt.add_item(str(sopt.get("label", "")))
	_gemini_style_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gemini_style_opt.item_selected.connect(func(idx: int) -> void:
		var safe_idx := clampi(idx, 0, AppState.GEMINI_STYLE_OPTIONS.size() - 1)
		var sid := str(AppState.GEMINI_STYLE_OPTIONS[safe_idx].get("id", "calm"))
		AppState.update_setting("gemini_style", sid)
		_tts_settings_dirty = true
	)
	r8.add_child(_gemini_style_opt)
	v.add_child(r8)

	var r9 := _make_setting_row("AI創作モデル:")
	_gemini_llm_model_opt = OptionButton.new()
	for mopt in AppState.GEMINI_LLM_MODEL_OPTIONS:
		_gemini_llm_model_opt.add_item(str(mopt.get("label", "")))
	_gemini_llm_model_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gemini_llm_model_opt.item_selected.connect(func(idx: int) -> void:
		var safe_idx := clampi(idx, 0, AppState.GEMINI_LLM_MODEL_OPTIONS.size() - 1)
		var mid := str(AppState.GEMINI_LLM_MODEL_OPTIONS[safe_idx].get("id", "gemini-4-hydrogen"))
		AppState.update_setting("gemini_llm_model", mid)
	)
	r9.add_child(_gemini_llm_model_opt)
	v.add_child(r9)

	_settings_note_lbl = Label.new()
	var chibi_note := ""
	if AppState.is_chibi_tts_platform_supported():
		if OS.has_feature("android"):
			chibi_note = "chibi-ttsはアプリ内蔵エンジンでオフライン朗読します（日本語専用）。"
		else:
			chibi_note = "chibi-ttsはブラウザ内で音声合成が完結します（初回のみモデルを取得・キャッシュ、日本語専用）。"
	var aivis_note := "AivisSpeechはローカルPCで起動したサーバーに接続します（日本語専用のため「中国語 → 書き下し文」の中国語朗読はスキップされます）。" if AppState.is_aivis_tts_platform_supported() else ""
	_settings_note_lbl.text = "※ %s%s設定値は自動保存され、APIキーはプラットフォームごとの保護領域へ暗号化保存されます（一般設定ファイルやクラウドへは保存されません）。" % [chibi_note, aivis_note]
	_settings_note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_settings_note_lbl.add_theme_font_size_override("font_size", 13)
	_settings_note_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM)
	v.add_child(_settings_note_lbl)

	var rt_row := HBoxContainer.new()
	rt_row.alignment = BoxContainer.ALIGNMENT_END
	_settings_rt_btn = Button.new()
	_settings_rt_btn.text = "✨ AIで新しい詩を即時創作して聴く"
	_settings_rt_btn.focus_mode = Control.FOCUS_NONE
	UITheme.style_accent_button(_settings_rt_btn, true)
	_settings_rt_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("chime")
		close_all()
		realtime_create_requested.emit()
	)
	rt_row.add_child(_settings_rt_btn)
	v.add_child(rt_row)

	return panel


func _make_setting_row(label_text: String) -> GridContainer:
	var row := GridContainer.new()
	row.columns = 2
	row.add_theme_constant_override("h_separation", 12)
	row.add_theme_constant_override("v_separation", 4)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(180, 0)
	lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_SUB)
	row.add_child(lbl)
	_setting_rows.append(row)
	_setting_row_labels.append(lbl)
	return row


func _refresh_poem_font_preview(font_id: String) -> void:
	if _poem_font_preview_lbl == null:
		return
	UITheme.apply_poem_style(_poem_font_preview_lbl, font_id)


func _refresh_kanshi_font_preview(font_id: String) -> void:
	if _kanshi_font_preview_lbl == null:
		return
	UITheme.apply_poem_style(_kanshi_font_preview_lbl, font_id)


func _refresh_interval_presets(val: float) -> void:
	var s := UITheme.get_ui_scale(_layout_mode, _vp_size)
	for entry in _interval_preset_btns:
		var d: Dictionary = entry
		var btn: Button = d["btn"]
		var p_val: float = float(d["val"])
		UITheme.style_chip_button(btn, is_equal_approx(p_val, val), _layout_mode, false, s)


func _sync_settings_ui() -> void:
	if _window_mode_row != null:
		_window_mode_row.visible = AppState.is_desktop_window_manageable()
	if _window_mode_opt != null:
		var w_mode := AppState.normalize_window_mode(str(AppState.settings.get("window_mode", "maximized")))
		_window_mode_opt.select(1 if w_mode == "fullscreen" else (2 if w_mode == "windowed" else 0))
	var eng := AppState.get_effective_tts_engine()
	var eng_sel := 0
	for i in range(_tts_engine_opt.item_count):
		if str(_tts_engine_opt.get_item_metadata(i)) == eng:
			eng_sel = i
			break
	_tts_engine_opt.select(eng_sel)
	if _chibi_voice_row != null:
		_chibi_voice_row.visible = AppState.is_chibi_tts_platform_supported()
	if _chibi_tone_row != null:
		_chibi_tone_row.visible = AppState.is_chibi_tts_platform_supported()
	if AppState.is_chibi_tts_platform_supported():
		_rebuild_chibi_voice_dropdown()
	if _chibi_tone_opt != null:
		var cur_chibi_tone := AppState.get_chibi_tone()
		var ct_sel := 0
		for i in range(AppState.CHIBI_TONE_OPTIONS.size()):
			if str(AppState.CHIBI_TONE_OPTIONS[i].get("id", "")) == cur_chibi_tone:
				ct_sel = i
				break
		_chibi_tone_opt.select(ct_sel)
	var k_lang := str(AppState.settings.get("kanshi_lang", "ja"))
	_kanshi_lang_opt.select(1 if k_lang == "zh" else (2 if k_lang == "zh_ja" else 0))
	var k_disp := str(AppState.settings.get("kanshi_display_mode", "original_only"))
	_kanshi_display_opt.select(1 if k_disp == "side_by_side" else (2 if k_disp == "replace" else 0))
	var cur_font := AppState.get_poem_font_id()
	var font_sel := 0
	for i in range(AppState.POEM_FONT_OPTIONS.size()):
		if str(AppState.POEM_FONT_OPTIONS[i].get("id", "")) == cur_font:
			font_sel = i
			break
	if _poem_font_opt != null:
		_poem_font_opt.select(font_sel)
	_refresh_poem_font_preview(cur_font)

	var cur_kfont := AppState.get_kanshi_font_id()
	var kfont_sel := 0
	for i in range(AppState.POEM_FONT_OPTIONS.size()):
		if str(AppState.POEM_FONT_OPTIONS[i].get("id", "")) == cur_kfont:
			kfont_sel = i
			break
	if _kanshi_font_opt != null:
		_kanshi_font_opt.select(kfont_sel)
	_refresh_kanshi_font_preview(cur_kfont)
	var r := float(AppState.settings.get("speech_rate", 0.85))
	_rate_slider.set_value_no_signal(r)
	_rate_val_lbl.text = "%.2fx" % r
	var iv := clampf(float(AppState.settings.get("poem_interval", 7.0)), 2.0, 20.0)
	_interval_slider.set_value_no_signal(iv)
	_interval_val_lbl.text = "%.1f秒" % iv
	_refresh_interval_presets(iv)
	_read_meaning_chk.button_pressed = bool(AppState.settings.get("read_meaning_tts", false))
	_kanshi_vertical_chk.button_pressed = bool(AppState.settings.get("kanshi_vertical_mode", true))
	_vertical_chk.button_pressed = bool(AppState.settings.get("vertical_mode", false))
	if _aivis_url_row != null:
		_aivis_url_row.visible = AppState.is_aivis_tts_platform_supported()
	if _aivis_spk_row != null:
		_aivis_spk_row.visible = AppState.is_aivis_tts_platform_supported()
	if AppState.is_aivis_tts_platform_supported():
		_aivis_url_edit.text = str(AppState.settings.get("aivis_url", "http://127.0.0.1:10101"))
		_rebuild_aivis_speaker_dropdown()
	_gemini_key_edit.text = str(AppState.settings.get("gemini_api_key", ""))
	if _web_remember_key_chk != null:
		_web_remember_key_chk.set_pressed_no_signal(bool(AppState.settings.get("web_remember_api_key", false)))
		_web_remember_key_chk.disabled = not AppState.is_web_api_key_opt_in_available()
	_refresh_api_key_storage_ui()
	if _gemini_voice_opt != null:
		var cur_voice := AppState.get_gemini_voice()
		var voice_sel := 0
		for i in range(AppState.GEMINI_VOICE_OPTIONS.size()):
			if str(AppState.GEMINI_VOICE_OPTIONS[i].get("id", "")) == cur_voice:
				voice_sel = i
				break
		_gemini_voice_opt.select(voice_sel)
	if _gemini_style_opt != null:
		var cur_style := AppState.get_gemini_style()
		var style_sel := 0
		for i in range(AppState.GEMINI_STYLE_OPTIONS.size()):
			if str(AppState.GEMINI_STYLE_OPTIONS[i].get("id", "")) == cur_style:
				style_sel = i
				break
		_gemini_style_opt.select(style_sel)
	if _gemini_llm_model_opt != null:
		var cur_model := AppState.get_gemini_llm_model()
		var model_sel := 0
		for i in range(AppState.GEMINI_LLM_MODEL_OPTIONS.size()):
			if str(AppState.GEMINI_LLM_MODEL_OPTIONS[i].get("id", "")) == cur_model:
				model_sel = i
				break
		_gemini_llm_model_opt.select(model_sel)


func _rebuild_chibi_voice_dropdown() -> void:
	if _chibi_voice_opt == null:
		return
	var opts := AppState.get_available_chibi_voice_options()
	var cur_voice := AppState.get_chibi_voice()
	_chibi_voice_opt.clear()
	var sel_idx := 0
	for i in range(opts.size()):
		var opt: Dictionary = opts[i]
		var vid := str(opt.get("id", "shizuka"))
		_chibi_voice_opt.add_item(str(opt.get("label", vid)))
		var item_idx := _chibi_voice_opt.item_count - 1
		_chibi_voice_opt.set_item_metadata(item_idx, vid)
		if vid == cur_voice:
			sel_idx = item_idx
	if _chibi_voice_opt.item_count > 0:
		_chibi_voice_opt.select(sel_idx)


func _get_normalized_aivis_url() -> String:
	return str(AppState.settings.get("aivis_url", "http://127.0.0.1:10101")).strip_edges().trim_suffix("/")


func _fetch_aivis_speakers() -> void:
	if not AppState.is_aivis_tts_platform_supported():
		return
	if _aivis_speakers_http == null:
		return
	var base_url := _get_normalized_aivis_url()
	_aivis_speakers_http.cancel_request()
	_aivis_last_fetched_url = base_url

	if base_url.is_empty():
		_aivis_speakers.clear()
		_aivis_speakers_loaded = false
		_aivis_speakers_loading = false
		_rebuild_aivis_speaker_dropdown()
		return

	_aivis_speakers_loading = true
	_rebuild_aivis_speaker_dropdown()

	var url := "%s/speakers" % base_url
	var err := _aivis_speakers_http.request(url, PackedStringArray(), HTTPClient.METHOD_GET)
	if err != OK:
		_aivis_speakers.clear()
		_aivis_speakers_loaded = false
		_aivis_speakers_loading = false
		_rebuild_aivis_speaker_dropdown()


func _on_aivis_speakers_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if not _aivis_speakers_loading:
		return
	_aivis_speakers_loading = false

	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_aivis_speakers.clear()
		_aivis_speakers_loaded = false
		_rebuild_aivis_speaker_dropdown()
		return

	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Array):
		_aivis_speakers.clear()
		_aivis_speakers_loaded = false
		_rebuild_aivis_speaker_dropdown()
		return

	var list: Array[Dictionary] = []
	for spk in parsed:
		if not (spk is Dictionary):
			continue
		var spk_name := str(spk.get("name", "")).strip_edges()
		var styles: Variant = spk.get("styles", [])
		if not (styles is Array):
			continue
		for st in styles:
			if not (st is Dictionary):
				continue
			# 読み上げ用（talk）以外のスタイルは除外する
			var st_type := str(st.get("type", "talk"))
			if not st_type.is_empty() and st_type != "talk":
				continue
			if not st.has("id"):
				continue
			var st_id := int(st.get("id", 0))
			var st_name := str(st.get("name", "")).strip_edges()
			var label := ("%s（%s）" % [spk_name, st_name]) if not st_name.is_empty() else spk_name
			if label.is_empty():
				label = "ID: %d" % st_id
			list.append({"id": st_id, "label": label})

	_aivis_speakers = list
	_aivis_speakers_loaded = not list.is_empty()
	_rebuild_aivis_speaker_dropdown()
	# AivisSpeech 選択中であれば話者一覧取得成功時に裏で話者モデルを事前ロードしておく
	if _aivis_speakers_loaded and str(AppState.settings.get("tts_engine", "default")) == "aivis":
		TTSManager.warmup_aivis_speaker()


func _rebuild_aivis_speaker_dropdown() -> void:
	if _aivis_spk_opt == null:
		return
	var cur_id := int(AppState.settings.get("aivis_speaker", 888753760))
	_aivis_spk_opt.clear()

	if _aivis_spk_refresh_btn != null:
		_aivis_spk_refresh_btn.disabled = _aivis_speakers_loading
		_aivis_spk_refresh_btn.text = "取得中..." if _aivis_speakers_loading else "更新"

	if _aivis_speakers_loading and not _aivis_speakers_loaded:
		_aivis_spk_opt.add_item("話者一覧を取得中...")
		_aivis_spk_opt.disabled = true
		return

	if not _aivis_speakers_loaded or _aivis_speakers.is_empty():
		_aivis_spk_opt.add_item("未接続（現在のID: %d）" % cur_id)
		_aivis_spk_opt.disabled = true
		return

	_aivis_spk_opt.disabled = false
	var sel_idx := -1
	for i in range(_aivis_speakers.size()):
		var entry: Dictionary = _aivis_speakers[i]
		var spk_id := int(entry.get("id", 0))
		_aivis_spk_opt.add_item(str(entry.get("label", "")))
		var item_idx := _aivis_spk_opt.item_count - 1
		_aivis_spk_opt.set_item_metadata(item_idx, spk_id)
		if spk_id == cur_id and sel_idx == -1:
			sel_idx = item_idx

	# 保存済みの ID が取得一覧にない場合は、勝手に上書きせず一覧外として先頭へ表示する
	if sel_idx == -1:
		_aivis_spk_opt.add_item("現在の設定（ID: %d / 一覧外）" % cur_id)
		var fallback_idx := _aivis_spk_opt.item_count - 1
		_aivis_spk_opt.set_item_metadata(fallback_idx, cur_id)
		sel_idx = fallback_idx

	_aivis_spk_opt.select(sel_idx)


func _commit_gemini_api_key(notify_toast: bool) -> void:
	if _gemini_key_edit == null:
		return
	_gemini_key_dirty = false
	AppState.save_gemini_api_key_securely(_gemini_key_edit.text, notify_toast)


func _refresh_api_key_storage_ui() -> void:
	if _gemini_key_status_lbl == null:
		return
	# 非同期復元完了時に未編集であれば入力欄にも復元済みのキーを同期する
	if _gemini_key_edit != null and not _gemini_key_dirty:
		var cur_key := str(AppState.settings.get("gemini_api_key", ""))
		if _gemini_key_edit.text != cur_key:
			_gemini_key_edit.text = cur_key

	if _web_remember_key_chk != null:
		_web_remember_key_chk.set_pressed_no_signal(bool(AppState.settings.get("web_remember_api_key", false)))
		_web_remember_key_chk.disabled = AppState.api_key_storage_busy or not AppState.is_web_api_key_opt_in_available()

	var busy := AppState.api_key_storage_busy
	if _gemini_key_save_btn != null:
		_gemini_key_save_btn.disabled = busy
		_gemini_key_save_btn.text = "保存中..." if busy else "保存"
	if _gemini_key_delete_btn != null:
		var can_delete := AppState.has_gemini_api_key() or AppState.api_key_saved_in_secure_store
		_gemini_key_delete_btn.disabled = busy or not can_delete

	if _gemini_key_dirty and not busy:
		_gemini_key_status_lbl.text = "保護状態: 未保存の変更あり（保存ボタンまたはフォーカス離脱で安全保存）"
		_gemini_key_status_lbl.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
		return

	_gemini_key_status_lbl.text = "保護状態: " + AppState.get_api_key_storage_summary()
	if not AppState.api_key_storage_error.is_empty():
		_gemini_key_status_lbl.add_theme_color_override("font_color", Color(0.96, 0.56, 0.45))
	elif AppState.api_key_saved_in_secure_store:
		_gemini_key_status_lbl.add_theme_color_override("font_color", UITheme.COL_JADE_TEXT)
	else:
		_gemini_key_status_lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM)
