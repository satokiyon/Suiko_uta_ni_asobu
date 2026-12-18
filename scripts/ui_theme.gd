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

static var _poem_font_cache: Dictionary = {}
static var _poem_mat_cache: Dictionary = {}
static var _poem_shader: Shader = null
static var _base_cjk_font: Font = null
static var _fallback_fonts: Array[Font] = []


static func _ensure_base_fonts() -> void:
	if _base_cjk_font == null and ResourceLoader.exists("res://assets/fonts/NotoSansCJK-Regular.otf"):
		var f: Variant = load("res://assets/fonts/NotoSansCJK-Regular.otf")
		if f is Font:
			_base_cjk_font = f
	if _fallback_fonts.is_empty():
		for p in ["res://assets/fonts/NotoSansSymbols2-Regular.ttf", "res://assets/fonts/NotoEmoji-Regular.ttf"]:
			if ResourceLoader.exists(p):
				var fb: Variant = load(p)
				if fb is Font:
					_fallback_fonts.append(fb)
	if _poem_shader == null and ResourceLoader.exists("res://assets/shaders/poem_calligraphy.gdshader"):
		var s: Variant = load("res://assets/shaders/poem_calligraphy.gdshader")
		if s is Shader:
			_poem_shader = s


static func normalize_poem_font_id(font_id: String) -> String:
	match font_id:
		"mincho_classic", "kaisho_brush", "gyosho_flow", "sumi_bold", "kana_delicate", "sekihi_tall":
			return font_id
		"classic_brush":
			return "mincho_classic"
		"bold_sumi":
			return "sumi_bold"
		"delicate_kana":
			return "kana_delicate"
		"scroll_tall":
			return "sekihi_tall"
		"stately_wide":
			return "kaisho_brush"
		_:
			return "mincho_classic"


static func get_poem_font(font_id: String) -> Font:
	var key := normalize_poem_font_id(font_id)
	if _poem_font_cache.has(key):
		return _poem_font_cache[key]
	_ensure_base_fonts()
	if _base_cjk_font == null:
		return null

	var fv := FontVariation.new()
	fv.base_font = _base_cjk_font
	if not _fallback_fonts.is_empty():
		fv.fallbacks = _fallback_fonts

	match key:
		"kaisho_brush":
			fv.variation_embolden = 0.14
			fv.variation_transform = Transform2D(Vector2(1.00, 0.0), Vector2(-0.04, 1.04), Vector2.ZERO)
			fv.spacing_glyph = 2
		"gyosho_flow":
			fv.variation_embolden = 0.10
			fv.variation_transform = Transform2D(Vector2(0.95, 0.0), Vector2(-0.24, 1.06), Vector2.ZERO)
			fv.spacing_glyph = 1
		"sumi_bold":
			fv.variation_embolden = 0.44
			fv.variation_transform = Transform2D(Vector2(1.06, 0.0), Vector2(-0.07, 1.03), Vector2.ZERO)
			fv.spacing_glyph = 2
		"kana_delicate":
			fv.variation_embolden = -0.18
			fv.variation_transform = Transform2D(Vector2(0.94, 0.0), Vector2(-0.09, 1.05), Vector2.ZERO)
			fv.spacing_glyph = 2
		"sekihi_tall":
			fv.variation_embolden = 0.12
			fv.variation_transform = Transform2D(Vector2(0.82, 0.0), Vector2(0.0, 1.14), Vector2.ZERO)
			fv.spacing_glyph = 1
		_:
			# mincho_classic (default)
			fv.variation_embolden = 0.04
			fv.variation_transform = Transform2D(Vector2(0.98, 0.0), Vector2(0.0, 1.03), Vector2.ZERO)
			fv.spacing_glyph = 1

	_poem_font_cache[key] = fv
	return fv


static func get_poem_font_material(font_id: String) -> ShaderMaterial:
	var key := normalize_poem_font_id(font_id)
	if _poem_mat_cache.has(key):
		return _poem_mat_cache[key]
	_ensure_base_fonts()
	if _poem_shader == null:
		return null

	var mode := 0
	match key:
		"mincho_classic":
			mode = 0
		"kaisho_brush":
			mode = 1
		"gyosho_flow":
			mode = 2
		"sumi_bold":
			mode = 3
		"kana_delicate":
			mode = 4
		"sekihi_tall":
			mode = 5

	var mat := ShaderMaterial.new()
	mat.shader = _poem_shader
	mat.set_shader_parameter("style_mode", mode)
	_poem_mat_cache[key] = mat
	return mat


static func apply_poem_style(lbl: Label, font_id: String) -> void:
	if lbl == null:
		return
	var f: Font = get_poem_font(font_id)
	if f != null:
		lbl.add_theme_font_override("font", f)
	var mat: ShaderMaterial = get_poem_font_material(font_id)
	if mat != null:
		lbl.material = mat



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


static func get_ui_scale(layout_mode: int, vp_size: Vector2) -> float:
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return 1.0
	if layout_mode == LayoutMode.PORTRAIT:
		return clampf(vp_size.x / 720.0, 0.75, 2.2)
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
