class_name UITheme
extends RefCounted
## Shared nocturnal ink-washi, warm parchment, gold, and vermilion UI theme builder.

enum LayoutMode {
	DESKTOP,
	COMPACT_LANDSCAPE,
	PORTRAIT,
}

const COL_INK_BG := Color(0.055, 0.065, 0.095, 0.80)
const COL_INK_MODAL := Color(0.05, 0.06, 0.088, 0.94)
const COL_INK_BTN := Color(0.11, 0.13, 0.18, 0.82)
const COL_INK_BTN_HOVER := Color(0.18, 0.21, 0.28, 0.92)
const COL_INK_BTN_PRESS := Color(0.08, 0.10, 0.14, 0.95)
const COL_GOLD_BORDER := Color(0.76, 0.65, 0.44, 0.45)
const COL_GOLD_BRIGHT := Color(0.92, 0.80, 0.52, 0.95)
const COL_VERMILION := Color(0.74, 0.22, 0.17, 0.92)
const COL_VERMILION_HOVER := Color(0.84, 0.28, 0.22, 0.98)
const COL_JADE := Color(0.14, 0.44, 0.39, 0.94)
const COL_JADE_HOVER := Color(0.19, 0.54, 0.48, 0.98)
const COL_JADE_TEXT := Color(0.56, 0.92, 0.84, 1.0)
const COL_TEXT_MAIN := Color(0.96, 0.93, 0.87, 1.0)
const COL_TEXT_SUB := Color(0.82, 0.77, 0.66, 0.95)
const COL_TEXT_DIM := Color(0.66, 0.63, 0.57, 0.90)

const DEFAULT_POEM_FONT_ID := "shippori_mincho"
const DEFAULT_KANSHI_FONT_ID := "yuji_syuku"

const POEM_FONT_PATHS := {
	"shippori_mincho": "res://assets/fonts/ShipporiMincho-Regular.ttf",
	"kaisei_tokumin": "res://assets/fonts/KaiseiTokumin-Regular.ttf",
	"yuji_syuku": "res://assets/fonts/YujiSyuku-Regular.ttf",
	"yuji_mai": "res://assets/fonts/YujiMai-Regular.ttf",
	"lxgw_wenkai_tc": "res://assets/fonts/LXGWWenKaiTC-Regular.ttf",
	"zhuque_fangsong": "res://assets/fonts/ZhuqueFangsong-Regular.ttf",
}

static var _poem_font_cache: Dictionary = {}
static var _raw_font_cache: Dictionary = {}
static var _symbol_fallback_fonts: Array[Font] = []


static func _ensure_symbol_fallbacks() -> void:
	if _symbol_fallback_fonts.is_empty():
		for p in ["res://assets/fonts/NotoSansSymbols2-Regular.ttf", "res://assets/fonts/NotoEmoji-Regular.ttf"]:
			if ResourceLoader.exists(p):
				var fb: Variant = load(p)
				if fb is Font:
					_symbol_fallback_fonts.append(fb)


static func _load_raw_poem_font(font_id: String) -> Font:
	if _raw_font_cache.has(font_id):
		return _raw_font_cache[font_id]
	var path := str(POEM_FONT_PATHS.get(font_id, ""))
	if not path.is_empty() and ResourceLoader.exists(path):
		var loaded: Variant = load(path)
		if loaded is Font:
			_raw_font_cache[font_id] = loaded
			return loaded
	return null


static func normalize_poem_font_id(font_id: String, default_id: String = DEFAULT_POEM_FONT_ID) -> String:
	if POEM_FONT_PATHS.has(font_id):
		return font_id
	return default_id if POEM_FONT_PATHS.has(default_id) else DEFAULT_POEM_FONT_ID


static func get_poem_font(font_id: String) -> Font:
	var key := normalize_poem_font_id(font_id)
	if _poem_font_cache.has(key):
		return _poem_font_cache[key]
	_ensure_symbol_fallbacks()

	var base_font := _load_raw_poem_font(key)
	if base_font == null:
		base_font = _load_raw_poem_font(DEFAULT_POEM_FONT_ID)
	if base_font == null:
		return null

	var fv := FontVariation.new()
	fv.base_font = base_font

	# 中国語フォント等で仮名や一部日本漢字が欠落してもブロック体に落ちないよう、明朝体を先頭フォールバックにする
	var fallbacks: Array[Font] = []
	if key != DEFAULT_POEM_FONT_ID:
		var mincho_fb := _load_raw_poem_font(DEFAULT_POEM_FONT_ID)
		if mincho_fb != null:
			fallbacks.append(mincho_fb)
	for sym_fb in _symbol_fallback_fonts:
		fallbacks.append(sym_fb)
	if not fallbacks.is_empty():
		fv.fallbacks = fallbacks

	_poem_font_cache[key] = fv
	return fv


static func apply_poem_style(lbl: Label, font_id: String) -> void:
	if lbl == null:
		return
	var f: Font = get_poem_font(font_id)
	if f != null:
		lbl.add_theme_font_override("font", f)
	lbl.material = null



static func is_touch() -> bool:
	return DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") or OS.has_feature("web_ios")


static func get_viewport_size(node: Node) -> Vector2:
	if node != null and node.is_inside_tree():
		var vp := node.get_viewport()
		if vp != null:
			var r := vp.get_visible_rect().size
			if r.x > 0.0 and r.y > 0.0:
				return r
	return Vector2(720.0, 1280.0)


static func get_css_window_size(node: Node) -> Vector2:
	var win := Vector2(DisplayServer.window_get_size())
	var scale := DisplayServer.screen_get_scale()
	if scale <= 0.0:
		scale = 1.0
	if win.x > 0.0 and win.y > 0.0:
		return win / scale
	return get_viewport_size(node)


static func get_layout_mode(node: Node) -> int:
	var vp := get_viewport_size(node)
	if vp.y > vp.x * 1.02:
		return LayoutMode.PORTRAIT
	var css := get_css_window_size(node)
	if css.x < 1050.0 or css.y < 560.0 or is_touch():
		return LayoutMode.COMPACT_LANDSCAPE
	return LayoutMode.DESKTOP


static func has_host_top_left_overlay() -> bool:
	# Pillowfort Web ホスト環境のみ左上のホストメニュー回避余白を確保する
	if not OS.has_feature("web"):
		return false
	return JavaScriptBridge.get_interface("pillowfortGodotBridge") != null


static func get_safe_area_insets(node: Node) -> Dictionary:
	var zero := {"left": 0.0, "top": 0.0, "right": 0.0, "bottom": 0.0}
	if not (OS.has_feature("android") or OS.has_feature("ios")):
		return zero
	if DisplayServer.get_name() == "headless":
		return zero
	var win_size := Vector2(DisplayServer.window_get_size())
	var vp_size := get_viewport_size(node)
	if win_size.x <= 0.0 or win_size.y <= 0.0 or vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return zero
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return zero
	var left_px := maxf(0.0, float(safe.position.x))
	var top_px := maxf(0.0, float(safe.position.y))
	var right_px := maxf(0.0, win_size.x - float(safe.position.x + safe.size.x))
	var bottom_px := maxf(0.0, win_size.y - float(safe.position.y + safe.size.y))
	var sx := vp_size.x / win_size.x
	var sy := vp_size.y / win_size.y
	return {
		"left": clampf(left_px * sx, 0.0, vp_size.x * 0.2),
		"top": clampf(top_px * sy, 0.0, vp_size.y * 0.2),
		"right": clampf(right_px * sx, 0.0, vp_size.x * 0.2),
		"bottom": clampf(bottom_px * sy, 0.0, vp_size.y * 0.2),
	}


static func get_ui_scale(layout_mode: int, vp_size: Vector2) -> float:
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return 1.0
	if layout_mode == LayoutMode.PORTRAIT:
		# スマホ縦画面の視認性を維持しつつ、タブレット縦画面（3:4等）で高さが窮屈にならないよう両軸を考慮する
		var by_w := vp_size.x / 720.0
		var by_h := vp_size.y / 1180.0
		return clampf(minf(by_w, by_h), 0.75, 2.2)
	return clampf(vp_size.y / 720.0, 0.75, 2.5)


static func make_box(bg: Color, border: Color = COL_GOLD_BORDER, radius: int = 10, border_w: int = 1, pad_h: int = 14, pad_v: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


static func build_theme(layout_mode: int = -1, vp_size: Vector2 = Vector2.ZERO) -> Theme:
	var theme := Theme.new()
	var mode := layout_mode
	if mode < 0:
		mode = LayoutMode.COMPACT_LANDSCAPE if is_touch() else LayoutMode.DESKTOP
	var s := get_ui_scale(mode, vp_size) if (vp_size.x > 0.0 and vp_size.y > 0.0) else 1.0

	var base_fs := 15
	var btn_pad_h := 14
	var btn_pad_v := 8
	var btn_radius := 10
	var btn_bw := 1
	var panel_pad_h := 18
	var panel_pad_v := 14
	var panel_radius := 14

	if mode == LayoutMode.PORTRAIT:
		base_fs = 24
		btn_pad_h = 12
		btn_pad_v = 10
		btn_radius = 14
		btn_bw = 2
		panel_pad_h = 14
		panel_pad_v = 12
		panel_radius = 18
	elif mode == LayoutMode.COMPACT_LANDSCAPE:
		base_fs = 18
		btn_pad_h = 11
		btn_pad_v = 7
		btn_radius = 10
		btn_bw = 1
		panel_pad_h = 14
		panel_pad_v = 10
		panel_radius = 14

	base_fs = maxi(12, int(round(float(base_fs) * s)))
	btn_pad_h = maxi(6, int(round(float(btn_pad_h) * s)))
	btn_pad_v = maxi(4, int(round(float(btn_pad_v) * s)))
	btn_radius = maxi(4, int(round(float(btn_radius) * s)))
	btn_bw = maxi(1, int(round(float(btn_bw) * s)))
	panel_pad_h = maxi(8, int(round(float(panel_pad_h) * s)))
	panel_pad_v = maxi(6, int(round(float(panel_pad_v) * s)))
	panel_radius = maxi(6, int(round(float(panel_radius) * s)))

	theme.default_font_size = base_fs

	# PanelContainer
	theme.set_stylebox("panel", "PanelContainer", make_box(COL_INK_BG, COL_GOLD_BORDER, panel_radius, btn_bw, panel_pad_h, panel_pad_v))

	# Button
	var btn_n := make_box(COL_INK_BTN, COL_GOLD_BORDER, btn_radius, btn_bw, btn_pad_h, btn_pad_v)
	var btn_h := make_box(COL_INK_BTN_HOVER, COL_GOLD_BRIGHT, btn_radius, btn_bw, btn_pad_h, btn_pad_v)
	var btn_p := make_box(COL_INK_BTN_PRESS, COL_GOLD_BRIGHT, btn_radius, btn_bw, btn_pad_h, btn_pad_v)
	var btn_d := make_box(Color(0.08, 0.09, 0.12, 0.45), Color(0.5, 0.45, 0.35, 0.25), btn_radius, btn_bw, btn_pad_h, btn_pad_v)
	theme.set_stylebox("normal", "Button", btn_n)
	theme.set_stylebox("hover", "Button", btn_h)
	theme.set_stylebox("pressed", "Button", btn_p)
	theme.set_stylebox("focus", "Button", btn_h)
	theme.set_stylebox("disabled", "Button", btn_d)
	theme.set_color("font_color", "Button", COL_TEXT_MAIN)
	theme.set_color("font_hover_color", "Button", Color(1.0, 0.97, 0.90, 1.0))
	theme.set_color("font_pressed_color", "Button", COL_GOLD_BRIGHT)
	theme.set_color("font_disabled_color", "Button", COL_TEXT_DIM)

	# OptionButton
	theme.set_stylebox("normal", "OptionButton", btn_n)
	theme.set_stylebox("hover", "OptionButton", btn_h)
	theme.set_stylebox("pressed", "OptionButton", btn_p)
	theme.set_color("font_color", "OptionButton", COL_TEXT_MAIN)

	# PopupMenu
	var pop_pad := maxi(6, int(round((10.0 if mode == LayoutMode.PORTRAIT else 8.0) * s)))
	var pop_bg := make_box(COL_INK_MODAL, COL_GOLD_BORDER, btn_radius, btn_bw, pop_pad, pop_pad)
	var pop_hov := make_box(Color(0.24, 0.20, 0.16, 0.95), COL_GOLD_BRIGHT, maxi(4, btn_radius - 2), btn_bw, pop_pad, maxi(4, int(round(6.0 * s))))
	theme.set_stylebox("panel", "PopupMenu", pop_bg)
	theme.set_stylebox("hover", "PopupMenu", pop_hov)
	theme.set_color("font_color", "PopupMenu", COL_TEXT_MAIN)
	theme.set_color("font_hover_color", "PopupMenu", COL_GOLD_BRIGHT)
	theme.set_font_size("font_size", "PopupMenu", base_fs)

	# LineEdit
	var le_pad_h := maxi(8, int(round((12.0 if mode == LayoutMode.PORTRAIT else 12.0) * s)))
	var le_pad_v := maxi(6, int(round((10.0 if mode == LayoutMode.PORTRAIT else 8.0) * s)))
	var le_n := make_box(Color(0.09, 0.10, 0.14, 0.92), COL_GOLD_BORDER, btn_radius, btn_bw, le_pad_h, le_pad_v)
	var le_f := make_box(Color(0.11, 0.12, 0.17, 0.96), COL_GOLD_BRIGHT, btn_radius, maxi(2, btn_bw), le_pad_h, le_pad_v)
	theme.set_stylebox("normal", "LineEdit", le_n)
	theme.set_stylebox("focus", "LineEdit", le_f)
	theme.set_color("font_color", "LineEdit", COL_TEXT_MAIN)
	theme.set_color("font_placeholder_color", "LineEdit", COL_TEXT_DIM)

	# Label
	theme.set_color("font_color", "Label", COL_TEXT_MAIN)

	# ProgressBar
	var pb_r := maxi(3, int(round((6.0 if mode == LayoutMode.PORTRAIT else 4.0) * s)))
	var pb_bg := make_box(Color(0.12, 0.13, 0.18, 0.72), Color(0.6, 0.52, 0.36, 0.35), pb_r, 1, 0, 0)
	var pb_fill := make_box(Color(0.84, 0.68, 0.38, 0.92), Color(0.95, 0.84, 0.56, 0.6), pb_r, 0, 0, 0)
	theme.set_stylebox("background", "ProgressBar", pb_bg)
	theme.set_stylebox("fill", "ProgressBar", pb_fill)

	# CheckButton
	theme.set_color("font_color", "CheckButton", COL_TEXT_MAIN)
	theme.set_color("font_pressed_color", "CheckButton", COL_GOLD_BRIGHT)

	return theme


static func style_accent_button(btn: Button, vermilion: bool = true, layout_mode: int = LayoutMode.DESKTOP, ui_scale: float = 1.0) -> void:
	var bg := COL_VERMILION if vermilion else Color(0.24, 0.20, 0.13, 0.90)
	var hov := COL_VERMILION_HOVER if vermilion else Color(0.34, 0.28, 0.17, 0.96)
	var border := Color(0.95, 0.75, 0.55, 0.65) if vermilion else COL_GOLD_BRIGHT
	var r := maxi(6, int(round((14.0 if layout_mode == LayoutMode.PORTRAIT else 12.0) * ui_scale)))
	var bw := maxi(1, int(round((2.0 if layout_mode == LayoutMode.PORTRAIT else 1.0) * ui_scale)))
	var ph := maxi(8, int(round((14.0 if layout_mode == LayoutMode.PORTRAIT else (14.0 if layout_mode == LayoutMode.COMPACT_LANDSCAPE else 18.0)) * ui_scale)))
	var pv := maxi(6, int(round((10.0 if layout_mode == LayoutMode.PORTRAIT else (8.0 if layout_mode == LayoutMode.COMPACT_LANDSCAPE else 10.0)) * ui_scale)))
	btn.add_theme_stylebox_override("normal", make_box(bg, border, r, bw, ph, pv))
	btn.add_theme_stylebox_override("hover", make_box(hov, COL_GOLD_BRIGHT, r, bw, ph, pv))
	btn.add_theme_stylebox_override("pressed", make_box(bg.darkened(0.18), COL_GOLD_BRIGHT, r, bw, ph, pv))
	btn.add_theme_color_override("font_color", Color(1.0, 0.97, 0.92, 1.0))


static func style_chip_button(btn: Button, active: bool, layout_mode: int = LayoutMode.DESKTOP, use_jade: bool = false, ui_scale: float = 1.0) -> void:
	var r := maxi(8, int(round((16.0 if layout_mode == LayoutMode.PORTRAIT else 18.0) * ui_scale)))
	var bw := maxi(1, int(round((2.0 if layout_mode == LayoutMode.PORTRAIT else 1.0) * ui_scale)))
	var ph := maxi(8, int(round((12.0 if layout_mode == LayoutMode.PORTRAIT else 14.0) * ui_scale)))
	var pv := maxi(4, int(round((8.0 if layout_mode == LayoutMode.PORTRAIT else 6.0) * ui_scale)))
	if active:
		var bg := COL_JADE if use_jade else COL_VERMILION
		var hov := COL_JADE_HOVER if use_jade else COL_VERMILION_HOVER
		btn.add_theme_stylebox_override("normal", make_box(bg, COL_GOLD_BRIGHT, r, bw, ph, pv))
		btn.add_theme_stylebox_override("hover", make_box(hov, COL_GOLD_BRIGHT, r, bw, ph, pv))
		btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.93, 1.0))
	else:
		btn.add_theme_stylebox_override("normal", make_box(COL_INK_BTN, COL_GOLD_BORDER, r, bw, ph, pv))
		btn.add_theme_stylebox_override("hover", make_box(COL_INK_BTN_HOVER, COL_GOLD_BRIGHT, r, bw, ph, pv))
		btn.add_theme_color_override("font_color", COL_TEXT_SUB)
