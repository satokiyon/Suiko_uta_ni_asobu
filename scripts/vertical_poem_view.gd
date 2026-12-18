extends CenterContainer
## Renders a poem in either traditional vertical Japanese columns (縦書き) or serene centered horizontal lines (横書き),
## with authentic Kanbun Kaeriten (返り点 / レ点) rendering and optional Kakikudashi-bun display modes for Kanshi.

const COL_KAERITEN := Color(0.96, 0.56, 0.42, 0.98)

var _poem_text: String = ""
var _original_text: String = ""
var _kaeriten_text: String = ""
var _vertical_mode: bool = false
var _is_kanshi: bool = false
var _kanshi_display_mode: String = "original_only" # "original_only", "side_by_side", "replace"
var _highlight_ratio: float = 0.0
var _layout_mode: int = UITheme.LayoutMode.DESKTOP
var _viewport_size: Vector2 = Vector2(1280.0, 720.0)
var _poem_font_id: String = UITheme.DEFAULT_POEM_FONT_ID
var _kanshi_font_id: String = UITheme.DEFAULT_KANSHI_FONT_ID


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func set_poem(
	poem_text: String,
	original_text: String,
	vertical_mode: bool,
	is_kanshi: bool = false,
	kaeriten_text: String = "",
	kanshi_display_mode: String = "original_only",
	layout_mode: int = -1,
	viewport_size: Vector2 = Vector2.ZERO,
	poem_font_id: String = UITheme.DEFAULT_POEM_FONT_ID,
	kanshi_font_id: String = UITheme.DEFAULT_KANSHI_FONT_ID
) -> void:
	_poem_text = poem_text
	_original_text = original_text
	_vertical_mode = vertical_mode
	_is_kanshi = is_kanshi
	_kaeriten_text = kaeriten_text if not kaeriten_text.is_empty() else original_text
	_kanshi_display_mode = kanshi_display_mode
	if layout_mode >= 0:
		_layout_mode = layout_mode
	if viewport_size.x > 0.0 and viewport_size.y > 0.0:
		_viewport_size = viewport_size
	if not poem_font_id.is_empty():
		_poem_font_id = poem_font_id
	if not kanshi_font_id.is_empty():
		_kanshi_font_id = kanshi_font_id
	_rebuild()


func _apply_poem_font(lbl: Label) -> void:
	UITheme.apply_poem_style(lbl, _poem_font_id)


func _apply_kanshi_font(lbl: Label) -> void:
	UITheme.apply_poem_style(lbl, _kanshi_font_id)


func set_layout_metrics(layout_mode: int, viewport_size: Vector2) -> void:
	if _layout_mode == layout_mode and _viewport_size.distance_to(viewport_size) < 2.0:
		return
	_layout_mode = layout_mode
	_viewport_size = viewport_size
	if not _poem_text.is_empty() or not _kaeriten_text.is_empty():
		_rebuild()


func set_highlight_ratio(ratio: float) -> void:
	_highlight_ratio = clampf(ratio, 0.0, 1.0)


func _rebuild() -> void:
	for child in get_children():
		child.queue_free()

	var is_touch := UITheme.is_touch()

	if _is_kanshi and not _kaeriten_text.is_empty() and _kanshi_display_mode != "replace":
		if _vertical_mode:
			_build_kanshi_vertical(is_touch)
		else:
			_build_kanshi_horizontal(is_touch)
		return

	var lines := _poem_text.split("\n", false)
	if lines.is_empty():
		return

	if _vertical_mode:
		_build_plain_vertical(lines)
	else:
		_build_plain_horizontal(lines, is_touch)


# -------------------------------------------------------------------------
# Kaeriten Parser & Character Cell Builder
# -------------------------------------------------------------------------
func _parse_kaeriten_line(line: String) -> Array:
	var tokens: Array = []
	var i := 0
	var n := line.length()
	while i < n:
		var ch := line.substr(i, 1)
		if ch == "[":
			var close_idx := line.find("]", i + 1)
			if close_idx != -1:
				var mark := line.substr(i + 1, close_idx - i - 1)
				if tokens.size() > 0:
					var prev: Dictionary = tokens[tokens.size() - 1]
					prev["mark"] = str(prev["mark"]) + mark
				i = close_idx + 1
				continue
		if ch != " " and ch != "　":
			tokens.append({"ch": ch, "mark": ""})
		i += 1
	return tokens


func _make_kanbun_char_cell(
	ch: String,
	mark: String,
	char_fs: int,
	cell_w: int,
	cell_h: int,
	main_color: Color
) -> Control:
	var cell := Control.new()
	cell.custom_minimum_size = Vector2(cell_w, cell_h)
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var outline_sz := 5 if _layout_mode == UITheme.LayoutMode.PORTRAIT else 3

	# Main Kanji positioned slightly right so the left lane holds Kaeriten cleanly
	var kanji_lbl := Label.new()
	kanji_lbl.text = ch
	kanji_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kanji_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var left_pad := int(round(float(cell_w) * 0.16))
	kanji_lbl.position = Vector2(left_pad, 0)
	kanji_lbl.size = Vector2(cell_w - left_pad, cell_h)
	kanji_lbl.add_theme_font_size_override("font_size", char_fs)
	_apply_kanshi_font(kanji_lbl)
	kanji_lbl.add_theme_color_override("font_color", main_color)
	kanji_lbl.add_theme_constant_override("outline_size", outline_sz)
	kanji_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.88))
	kanji_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(kanji_lbl)

	if not mark.is_empty():
		var mark_fs := maxi(10, int(round(float(char_fs) * (0.40 if mark.length() > 1 else 0.46))))
		var mark_lbl := Label.new()
		mark_lbl.text = mark
		mark_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		mark_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		mark_lbl.position = Vector2(0, int(round(float(cell_h) * 0.42)))
		mark_lbl.size = Vector2(int(round(float(cell_w) * 0.56)), int(round(float(cell_h) * 0.62)))
		mark_lbl.add_theme_font_size_override("font_size", mark_fs)
		mark_lbl.add_theme_color_override("font_color", COL_KAERITEN)
		mark_lbl.add_theme_constant_override("outline_size", 3 if _layout_mode == UITheme.LayoutMode.PORTRAIT else 2)
		mark_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.92))
		mark_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(mark_lbl)

	return cell


# -------------------------------------------------------------------------
# Helper: Portrait Kakikudashi-bun Stacked Below Original
# -------------------------------------------------------------------------
func _build_portrait_kakikudashi_block() -> VBoxContainer:
	var s := UITheme.get_ui_scale(_layout_mode, _viewport_size)
	var avail_w := maxf(300.0, _viewport_size.x - 72.0 * s)

	var wrap := VBoxContainer.new()
	wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	wrap.add_theme_constant_override("separation", maxi(6, int(round(8.0 * s))))
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var hsep := HSeparator.new()
	hsep.modulate = Color(0.85, 0.74, 0.48, 0.45)
	hsep.custom_minimum_size = Vector2(avail_w * 0.92, maxi(2, int(round(3.0 * s))))
	hsep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(hsep)

	var head := Label.new()
	head.text = "【書き下し文】"
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_theme_font_size_override("font_size", maxi(16, int(round(20.0 * s))))
	head.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(head)

	var kk_lines := _poem_text.split("\n", false)
	var kk_fs := maxi(18, int(round((28.0 if kk_lines.size() <= 4 else 24.0) * s)))
	for line in kk_lines:
		var lbl := Label.new()
		lbl.text = line.strip_edges()
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.custom_minimum_size = Vector2(avail_w, 0)
		lbl.add_theme_font_size_override("font_size", kk_fs)
		_apply_poem_font(lbl)
		lbl.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
		lbl.add_theme_constant_override("outline_size", maxi(2, int(round(3.0 * s))))
		lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.85))
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrap.add_child(lbl)

	return wrap


# -------------------------------------------------------------------------
# Kanshi Vertical Layout (縦書き・右から左)
# -------------------------------------------------------------------------
func _build_kanshi_vertical(_is_touch: bool) -> void:
	var k_lines := _kaeriten_text.split("\n", false)
	if k_lines.is_empty():
		return

	var parsed_lines: Array = []
	var max_kanji := 1
	for l in k_lines:
		var tokens := _parse_kaeriten_line(l.strip_edges())
		if not tokens.is_empty():
			parsed_lines.append(tokens)
			max_kanji = maxi(max_kanji, tokens.size())

	var side_by_side := (_kanshi_display_mode == "side_by_side") and not _poem_text.strip_edges().is_empty()
	var s := UITheme.get_ui_scale(_layout_mode, _viewport_size)

	# PORTRAIT: Large full-width Kanbun on top, Kakikudashi-bun stacked vertically below
	if _layout_mode == UITheme.LayoutMode.PORTRAIT:
		var root_v := VBoxContainer.new()
		root_v.alignment = BoxContainer.ALIGNMENT_CENTER
		root_v.add_theme_constant_override("separation", maxi(10, int(round(14.0 * s))))
		root_v.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var col_count := maxi(1, parsed_lines.size())
		var col_sep := maxi(4, int(round((14.0 if col_count <= 4 else (9.0 if col_count <= 6 else 6.0)) * s)))
		var avail_w := maxf(300.0, _viewport_size.x - 68.0 * s)
		var height_ratio := 0.30 if side_by_side else 0.40
		var target_h := clampf(_viewport_size.y * height_ratio, 320.0 * s, 620.0 * s)

		var cell_h_by_h := int(target_h / float(max_kanji))
		var max_cell_w := int((avail_w - float(maxi(0, col_count - 1)) * float(col_sep)) / float(col_count))
		var fs_by_h := int(float(cell_h_by_h) * 0.74)
		var fs_by_w := int(float(max_cell_w) / 1.44)
		var char_fs := clampi(mini(fs_by_h, fs_by_w), int(round(28.0 * s)), int(round(68.0 * s)))
		var cell_w := int(round(float(char_fs) * 1.44))
		var cell_h := int(round(float(char_fs) * 1.32))

		var orig_h := HBoxContainer.new()
		orig_h.alignment = BoxContainer.ALIGNMENT_CENTER
		orig_h.add_theme_constant_override("separation", col_sep)
		orig_h.mouse_filter = Control.MOUSE_FILTER_IGNORE

		for i in range(parsed_lines.size() - 1, -1, -1):
			var tokens: Array = parsed_lines[i]
			var col_v := VBoxContainer.new()
			col_v.alignment = BoxContainer.ALIGNMENT_BEGIN
			col_v.add_theme_constant_override("separation", 0)
			col_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
			for tok in tokens:
				var td: Dictionary = tok
				col_v.add_child(_make_kanbun_char_cell(
					str(td["ch"]),
					str(td["mark"]),
					char_fs,
					cell_w,
					cell_h,
					UITheme.COL_TEXT_MAIN
				))
			orig_h.add_child(col_v)

		root_v.add_child(orig_h)

		if side_by_side:
			root_v.add_child(_build_portrait_kakikudashi_block())

		add_child(root_v)
		return

	# DESKTOP / COMPACT_LANDSCAPE
	var is_compact := (_layout_mode == UITheme.LayoutMode.COMPACT_LANDSCAPE)
	var root_h := HBoxContainer.new()
	root_h.alignment = BoxContainer.ALIGNMENT_CENTER
	root_h.add_theme_constant_override("separation", int(round((20.0 if is_compact else 24.0) * s)) if side_by_side else 0)
	root_h.mouse_filter = Control.MOUSE_FILTER_IGNORE

	if side_by_side:
		var kk_lines := _poem_text.split("\n", false)
		var kk_target_h := (275.0 if is_compact else 255.0) * s
		var kk_max_fs := int(round((24.0 if is_compact else 20.0) * s))
		var kk_box := _build_vertical_text_columns(kk_lines, UITheme.COL_GOLD_BRIGHT, kk_target_h, kk_max_fs, int(round(14.0 * s)))
		root_h.add_child(kk_box)

		var vsep := VSeparator.new()
		vsep.modulate = Color(0.85, 0.74, 0.48, 0.40)
		vsep.custom_minimum_size = Vector2(maxf(2.0, 4.0 * s), (190.0 if is_compact else 180.0) * s)
		vsep.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root_h.add_child(vsep)

	var target_h := ((276.0 if side_by_side else 296.0) if is_compact else (250.0 if side_by_side else 264.0)) * s
	var cell_h := clampi(int(target_h / float(max_kanji)), int(round((34.0 if is_compact else 30.0) * s)), int(round((54.0 if is_compact else 48.0) * s)))
	var char_fs := clampi(int(float(cell_h) * (0.74 if is_compact else 0.72)), int(round((24.0 if is_compact else 20.0) * s)), int(round((40.0 if is_compact else 34.0) * s)))
	var cell_w := int(round(float(char_fs) * 1.48))

	var orig_h := HBoxContainer.new()
	orig_h.alignment = BoxContainer.ALIGNMENT_CENTER
	orig_h.add_theme_constant_override("separation", int(round((14.0 if side_by_side else 20.0) * s)))
	orig_h.mouse_filter = Control.MOUSE_FILTER_IGNORE

	for i in range(parsed_lines.size() - 1, -1, -1):
		var tokens: Array = parsed_lines[i]
		var col_v := VBoxContainer.new()
		col_v.alignment = BoxContainer.ALIGNMENT_BEGIN
		col_v.add_theme_constant_override("separation", 0)
		col_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for tok in tokens:
			var td: Dictionary = tok
			var cell := _make_kanbun_char_cell(
				str(td["ch"]),
				str(td["mark"]),
				char_fs,
				cell_w,
				cell_h,
				UITheme.COL_TEXT_MAIN
			)
			col_v.add_child(cell)
		orig_h.add_child(col_v)

	root_h.add_child(orig_h)
	add_child(root_h)


# -------------------------------------------------------------------------
# Kanshi Horizontal Layout (横書き)
# -------------------------------------------------------------------------
func _build_kanshi_horizontal(is_touch: bool) -> void:
	var k_lines := _kaeriten_text.split("\n", false)
	if k_lines.is_empty():
		return

	var parsed_lines: Array = []
	var max_kanji := 1
	for l in k_lines:
		var tokens := _parse_kaeriten_line(l.strip_edges())
		if not tokens.is_empty():
			parsed_lines.append(tokens)
			max_kanji = maxi(max_kanji, tokens.size())

	var side_by_side := (_kanshi_display_mode == "side_by_side") and not _poem_text.strip_edges().is_empty()
	var s := UITheme.get_ui_scale(_layout_mode, _viewport_size)

	# PORTRAIT: Large horizontal rows on top, Kakikudashi-bun stacked below
	if _layout_mode == UITheme.LayoutMode.PORTRAIT:
		var root_v := VBoxContainer.new()
		root_v.alignment = BoxContainer.ALIGNMENT_CENTER
		root_v.add_theme_constant_override("separation", maxi(10, int(round(14.0 * s))))
		root_v.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var orig_v := VBoxContainer.new()
		orig_v.alignment = BoxContainer.ALIGNMENT_CENTER
		orig_v.add_theme_constant_override("separation", maxi(4, int(round(6.0 * s))))
		orig_v.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var avail_w := maxf(300.0, _viewport_size.x - 68.0 * s)
		var sep_x := maxi(4, int(round(6.0 * s)))
		var max_cell_w := int((avail_w - float(maxi(0, max_kanji - 1)) * float(sep_x)) / float(max_kanji))
		var char_fs := clampi(int(float(max_cell_w) / 1.42), int(round(30.0 * s)), int(round(64.0 * s)))
		var cell_w := int(round(float(char_fs) * 1.42))
		var cell_h := int(round(float(char_fs) * 1.30))

		for tokens in parsed_lines:
			var row_h := HBoxContainer.new()
			row_h.alignment = BoxContainer.ALIGNMENT_CENTER
			row_h.add_theme_constant_override("separation", sep_x)
			row_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
			for tok in tokens:
				var td: Dictionary = tok
				row_h.add_child(_make_kanbun_char_cell(
					str(td["ch"]),
					str(td["mark"]),
					char_fs,
					cell_w,
					cell_h,
					UITheme.COL_TEXT_MAIN
				))
			orig_v.add_child(row_h)

		root_v.add_child(orig_v)

		if side_by_side:
			root_v.add_child(_build_portrait_kakikudashi_block())

		add_child(root_v)
		return

	# DESKTOP / COMPACT_LANDSCAPE
	var is_compact := (_layout_mode == UITheme.LayoutMode.COMPACT_LANDSCAPE)
	var root_h := HBoxContainer.new()
	root_h.alignment = BoxContainer.ALIGNMENT_CENTER
	root_h.add_theme_constant_override("separation", int(round((18.0 if is_compact else 22.0) * s)) if side_by_side else 0)
	root_h.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var orig_v := VBoxContainer.new()
	orig_v.alignment = BoxContainer.ALIGNMENT_CENTER
	orig_v.add_theme_constant_override("separation", maxi(2, int(round(4.0 * s))))
	orig_v.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var char_fs_base := 26 if side_by_side else (34 if max_kanji <= 5 else 29)
	if side_by_side and max_kanji > 5:
		char_fs_base = 22
	if is_compact:
		char_fs_base = 30 if side_by_side else (38 if max_kanji <= 5 else 33)
		if side_by_side and max_kanji > 5:
			char_fs_base = 26
	elif is_touch:
		char_fs_base = maxi(char_fs_base, 24)

	var char_fs := int(round(float(char_fs_base) * s))
	var cell_w := int(round(float(char_fs) * 1.44))
	var cell_h := int(round(float(char_fs) * 1.30))

	for tokens in parsed_lines:
		var row_h := HBoxContainer.new()
		row_h.alignment = BoxContainer.ALIGNMENT_CENTER
		row_h.add_theme_constant_override("separation", maxi(4, int(round(6.0 * s))))
		row_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for tok in tokens:
			var td: Dictionary = tok
			var cell := _make_kanbun_char_cell(
				str(td["ch"]),
				str(td["mark"]),
				char_fs,
				cell_w,
				cell_h,
				UITheme.COL_TEXT_MAIN
			)
			row_h.add_child(cell)
		orig_v.add_child(row_h)

	root_h.add_child(orig_v)

	if side_by_side:
		var vsep := VSeparator.new()
		vsep.modulate = Color(0.85, 0.74, 0.48, 0.40)
		vsep.custom_minimum_size = Vector2(maxf(2.0, 4.0 * s), (150.0 if is_compact else 140.0) * s)
		vsep.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root_h.add_child(vsep)

		var kk_v := VBoxContainer.new()
		kk_v.alignment = BoxContainer.ALIGNMENT_CENTER
		kk_v.add_theme_constant_override("separation", maxi(4, int(round(6.0 * s))))
		kk_v.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var kk_lines := _poem_text.split("\n", false)
		var kk_fs_base := (23 if kk_lines.size() <= 4 else 19) if is_compact else (20 if kk_lines.size() <= 4 else 17)
		if is_touch and not is_compact:
			kk_fs_base = maxi(kk_fs_base, 20)
		var kk_fs := int(round(float(kk_fs_base) * s))
		for line in kk_lines:
			var lbl := Label.new()
			lbl.text = line.strip_edges()
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			lbl.add_theme_font_size_override("font_size", kk_fs)
			_apply_poem_font(lbl)
			lbl.add_theme_color_override("font_color", UITheme.COL_GOLD_BRIGHT)
			lbl.add_theme_constant_override("outline_size", maxi(2, int(round(3.0 * s))))
			lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.85))
			lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			kk_v.add_child(lbl)

		root_h.add_child(kk_v)

	add_child(root_h)


# -------------------------------------------------------------------------
# Standard Japanese Poem Layouts (和歌・川柳・俳句・書き下し文単独)
# -------------------------------------------------------------------------
func _build_plain_horizontal(lines: PackedStringArray, is_touch: bool) -> void:
	var s := UITheme.get_ui_scale(_layout_mode, _viewport_size)
	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", maxi(4, int(round((10.0 if _layout_mode == UITheme.LayoutMode.PORTRAIT else 5.0) * s))))
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var line_count := lines.size()
	var font_sz_base := 34 if line_count <= 2 else (27 if line_count <= 4 else 23)
	var min_w := 560.0 * s
	var outline_sz := maxi(2, int(round(4.0 * s)))

	if _layout_mode == UITheme.LayoutMode.PORTRAIT:
		font_sz_base = 42 if line_count <= 2 else (35 if line_count <= 4 else 30)
		min_w = maxf(300.0, _viewport_size.x - 76.0 * s)
	elif _layout_mode == UITheme.LayoutMode.COMPACT_LANDSCAPE:
		font_sz_base = 40 if line_count <= 2 else (33 if line_count <= 4 else 28)
		min_w = minf(_viewport_size.x - 120.0 * s, 960.0 * s)
	elif is_touch:
		font_sz_base = maxi(font_sz_base, 26)

	var font_sz := maxi(16, int(round(float(font_sz_base) * s)))

	for line in lines:
		var lbl := Label.new()
		lbl.text = line.strip_edges()
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.custom_minimum_size = Vector2(min_w, 0)
		lbl.add_theme_font_size_override("font_size", font_sz)
		_apply_poem_font(lbl)
		lbl.add_theme_color_override("font_color", UITheme.COL_TEXT_MAIN)
		lbl.add_theme_constant_override("outline_size", outline_sz)
		lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.85))
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(lbl)

	add_child(vbox)


func _build_plain_vertical(lines: PackedStringArray) -> void:
	var s := UITheme.get_ui_scale(_layout_mode, _viewport_size)
	var target_h := 260.0 * s
	var max_fs := int(round(22.0 * s))
	var col_sep := int(round(20.0 * s))
	if _layout_mode == UITheme.LayoutMode.PORTRAIT:
		target_h = clampf(_viewport_size.y * 0.40, 360.0 * s, 600.0 * s)
		max_fs = int(round(46.0 * s))
		col_sep = int(round(22.0 * s))
	elif _layout_mode == UITheme.LayoutMode.COMPACT_LANDSCAPE:
		target_h = 296.0 * s
		max_fs = int(round(28.0 * s))
		col_sep = int(round(22.0 * s))
	var hbox := _build_vertical_text_columns(lines, UITheme.COL_TEXT_MAIN, target_h, max_fs, col_sep)
	add_child(hbox)


func _build_vertical_text_columns(
	lines: PackedStringArray,
	font_color: Color,
	target_height: float,
	max_fs: int,
	col_sep: int
) -> HBoxContainer:
	var s := UITheme.get_ui_scale(_layout_mode, _viewport_size)
	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", col_sep)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var cols: Array = []
	for i in range(lines.size() - 1, -1, -1):
		var raw_line := lines[i].strip_edges()
		if lines.size() == 1 and raw_line.find(" ") != -1:
			var parts := raw_line.split(" ", false)
			for j in range(parts.size() - 1, -1, -1):
				cols.append(parts[j])
		else:
			cols.append(raw_line)

	var max_chars := 1
	for c in cols:
		var clean_s := str(c).replace(" ", "")
		max_chars = maxi(max_chars, clean_s.length())

	var min_fs := int(round((22.0 if _layout_mode == UITheme.LayoutMode.PORTRAIT else 12.0) * s))
	var char_fs := clampi(int(target_height / float(max_chars) * 0.62), min_fs, max_fs)

	if _layout_mode == UITheme.LayoutMode.PORTRAIT and cols.size() > 0:
		var avail_w := maxf(300.0, _viewport_size.x - 72.0 * s)
		var max_w_fs := int((avail_w - float(maxi(0, cols.size() - 1)) * float(col_sep)) / (float(cols.size()) * 1.15))
		char_fs = clampi(mini(char_fs, max_w_fs), int(round(20.0 * s)), max_fs)

	var outline_sz := maxi(2, int(round((3.0 if _layout_mode == UITheme.LayoutMode.PORTRAIT else 3.0) * s)))

	for c in cols:
		var s_col := str(c).replace(" ", "")
		var vert_lines := PackedStringArray()
		for idx in range(s_col.length()):
			var ch := s_col.substr(idx, 1)
			if ch == "ー":
				ch = "｜"
			vert_lines.append(ch)

		var col_lbl := Label.new()
		col_lbl.text = "\n".join(vert_lines)
		col_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col_lbl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		col_lbl.add_theme_font_size_override("font_size", char_fs)
		_apply_poem_font(col_lbl)
		col_lbl.add_theme_constant_override("line_spacing", 0)
		col_lbl.add_theme_color_override("font_color", font_color)
		col_lbl.add_theme_constant_override("outline_size", outline_sz)
		col_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.85))
		col_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_child(col_lbl)

	return hbox
